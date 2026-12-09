// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import Metal
import simd

/// Owns the resident original IPL geometry, its Metal allocations and draw ordering.
final class NativeInstalledWorldGeometry {
    struct SignalLamp {
        let center: SIMD3<Float>
        let right: SIMD3<Float>
        let up: SIMD3<Float>
        let color: SIMD3<Float>
    }
    private struct TrafficSignal {
        typealias Cycle = NativeOriginalPathGraph.VehicleLink.Signal
        // Original dynamic traffic-light models, identified by their IDE names.
        static let models: Set<String> = [
            "trafficlight1", "mtraffic1", "mtraffic2", "mtraffic4", "vgsstriptlights1",
            "cj_traffic_light3", "cj_traffic_light4", "cj_traffic_light5", "gay_traffic_light"
        ]
        static let smallModels: Set<String> = [
            "mtraffic1", "cj_traffic_light3", "cj_traffic_light4", "cj_traffic_light5", "gay_traffic_light"
        ]

        let placement: Int
        let forward: SIMD3<Float>
        let axis: Int
        let lamps: [(positiveSide: Bool, aspect: Cycle.Aspect, lamp: SignalLamp)]

        init?(placement: Int, row: Placement, plan: NativeRenderWareModel.Plan) {
            guard let name = row.signalModel, row.transform.columns.2.z >= 0.96 else { return nil }
            let matrix = row.transform
            let facing = SIMD3(matrix.columns.1.x, matrix.columns.1.y, matrix.columns.1.z)
            forward = facing
            axis = Cycle.axis(facing: facing)
            let radius: Float = Self.smallModels.contains(name) ? 0.11 : 0.17
            let right = SIMD3(matrix.columns.0.x, matrix.columns.0.y, matrix.columns.0.z) * radius
            let up = SIMD3(matrix.columns.2.x, matrix.columns.2.y, matrix.columns.2.z) * radius
            self.placement = placement
            lamps = plan.instances.flatMap { instance in
                plan.geometries[instance.geometry].lights.compactMap { light in
                    let local = instance.frameTransform * SIMD4(light.position, 1)
                    // Skip auxiliary lights such as the pedestrian housing's white light.
                    guard light.color.z < 100, light.color.x > 200 || light.color.y > 200 else { return nil }
                    let world = matrix * local
                    let side: Float = local.y > 0 ? 1 : -1
                    let center = SIMD3(world.x, world.y, world.z) + facing * (0.018 * side)
                    let color = SIMD3(Float(light.color.x), Float(light.color.y), Float(light.color.z)) / 255
                    return (side > 0, Cycle.Aspect(color: light.color), SignalLamp(center: center, right: right, up: up, color: color))
                }
            }
            if lamps.isEmpty { return nil }
        }
    }

    private struct Draw {
        let model: NativeRenderWareModel.Uploaded
        let index: Int
        let transform: simd_float4x4
        let center: SIMD3<Float>
        let placement: Int
    }
    private struct PointEmitter {
        let placement: Int
        let instance: Int
        let light: NativeRenderWareDFF.Light
        let transform: simd_float4x4
        let frameTransform: simd_float4x4
        let seed: UInt16
    }
    private struct NearDetail {
        let placement: Int
        let origin: SIMD3<Float>
        let distance: Float
        let hours: NativeISORegionInstallation.Hours?
    }
    private enum Detail {
        case ordinary
        case near(distance: Float, proxy: Int)
        case proxy(children: [NearDetail], origin: SIMD3<Float>, far: Float)
    }
    private struct Placement {
        let model: Int
        let transform: simd_float4x4
        let center: SIMD3<Float>
        let halfExtent: SIMD3<Float>
        let signalModel: String?
        let hours: NativeISORegionInstallation.Hours?
        var detail: Detail = .ordinary
        var admissionRadius: Float {
            switch detail {
            case .ordinary: return 160
            case .near(let limit, _): return max(160, limit + 32)
            case .proxy(_, _, let limit): return limit + 32
            }
        }
        var footprint: NativeInstalledFootprint {
            .init(low: SIMD2(center.x - halfExtent.x, center.y - halfExtent.y),
                  high: SIMD2(center.x + halfExtent.x, center.y + halfExtent.y))
        }
    }
    private struct Scene {
        var indices: Set<Int> = []
        var models: [Int: NativeRenderWareModel.Uploaded] = [:]
        var distantAnimations: [Int: NativeISORegionInstallation.RigidAnimation] = [:]
        var solid: [Draw] = []
        var transparent: [Draw] = []
        var trafficSignals: [TrafficSignal] = []
        var pointEmitters: [PointEmitter] = []
        var replacements: [Int: AppliedReplacement] = [:]
        var textureOverlays: [Int: AppliedTextures] = [:]
        var replacementPlacementBounds: [Int: NativeRenderWareModel.Bounds] = [:]
    }

    private struct Replacement {
        let source: NativePersonalModLibrary.ModelSource
        let originalBounds: NativeRenderWareModel.Bounds
    }

    private struct AppliedReplacement {
        let bounds: NativeRenderWareModel.Bounds
        let bytes: Int
    }

    private struct AppliedTextures {
        let source: UUID
        let bytesByName: [String: Int]
    }

    private let placements: [Placement]
    private let sectors: NativeInstalledSectorIndex
    private let lodPages: [Int: NativeISOLODInstallation.MeshPage]
    private let textureIDs: [Int: String]
    private let replacements: [Int: Replacement]
    private let personalResources: NativePersonalModLibrary.OfflineResources
    private static let replacementBudget = 48 * 1024 * 1024
    let lodPlacementCount: Int
    private let streaming: Bool
    private let device: MTLDevice
    private static let uploadQueue = DispatchQueue(label: "org.zgtasa.installed-world.upload", qos: .userInitiated)
    private var scene: Scene
    var preparing: Bool { upload != nil }
    private var upload: NativeISOExtraction.Cancellation?
    private var lastFocus: SIMD3<Float>?
    private var sceneFocus: SIMD3<Float>?
    private var queuedFocus: SIMD3<Float>?
    private var retryAfter: TimeInterval = 0
    private(set) var streamIssue: String?
    var residentModelCount: Int { scene.models.count }
    var residentPlacementCount: Int { scene.indices.count }
    var residentIndices: Set<Int> { scene.indices }
    private(set) var submittedPersonalModelIDs: Set<Int> = []

    func hasScene(near point: SIMD3<Float>, waterDrawnAtFocus: Bool) -> Bool {
        guard !scene.indices.isEmpty || waterDrawnAtFocus else { return false }
        guard streaming else { return true }
        guard let sceneFocus else { return false }
        return simd_length_squared(sceneFocus - point) < 16 * 16
    }

    /// Observe existing GPU owners without prolonging the previous scene's lifetime.
    func visitResidentModels(_ observe: (Int, NativeRenderWareModel.Uploaded) -> Void) {
        for (id, model) in scene.models { observe(id, model) }
    }


    let center: SIMD3<Float>
    let radius: Float
    let totalModelCount: Int
    private let region: NativeISORegionInstallation.Region
    let pipelines: NativeRenderWareModel.Pipelines

    init(region: NativeISORegionInstallation.Region, device: MTLDevice, pipelines: NativeRenderWareModel.Pipelines,
         streaming: Bool, deferInitialUpload: Bool = false,
         personalResources: NativePersonalModLibrary.OfflineResources = .empty,
         cancellation: NativeISOExtraction.Cancellation? = nil) throws {
        try cancellation?.check()
        self.region = region
        self.device = device
        self.pipelines = pipelines
        self.streaming = streaming
        var localBounds: [Int: NativeRenderWareModel.Bounds] = [:]
        var box = NativeRenderWareModel.Bounds()
        var placements: [Placement] = []
        var lodPages: [Int: NativeISOLODInstallation.MeshPage] = [:]
        var textureIDs = region.textureDictionaryIDs
        func append(_ row: NativeWorldPlacement.Instance, detail: Detail = .ordinary,
                    hours: NativeISORegionInstallation.Hours? = nil) throws {
            try cancellation?.check()
            let transform = try row.worldTransform()
            if localBounds[row.modelID] == nil {
                if let page = region.modelPages[row.modelID] {
                    localBounds[row.modelID] = page.bounds
                } else if let page = lodPages[row.modelID] {
                    localBounds[row.modelID] = page.bounds
                } else {
                    guard let plan = region.models[row.modelID], !plan.draws.isEmpty else {
                        throw NativeRenderWareModel.Failure.malformed("missing installed geometry for IPL model " + String(row.modelID))
                    }
                    localBounds[row.modelID] = try .init(plan: plan)
                }
            }
            guard var bounds = localBounds[row.modelID] else { throw NativeRenderWareModel.Failure.malformed("missing model bounds") }
            if let sweep = region.rigidAnimations[row.modelID]?.sweepRadius ?? lodPages[row.modelID]?.animation?.sweepRadius {
                bounds.includeRotationSweep(radius: sweep)
            }
            var transformed = NativeRenderWareModel.Bounds()
            transformed.extend(to: bounds, transformedBy: transform)
            box.extend(to: transformed)
            let name = row.modelName?.lowercased()
            let signalModel = name.flatMap { TrafficSignal.models.contains($0) ? $0 : nil }
            placements.append(.init(model: row.modelID, transform: transform,
                                    center: transformed.center, halfExtent: (transformed.high - transformed.low) * 0.5,
                                    signalModel: signalModel, hours: hours, detail: detail))
        }
        for row in region.instances { try append(row) }
        totalModelCount = localBounds.count
        var replacements: [Int: Replacement] = [:]
        if personalResources.hasModels {
            let proxyModels = Set(region.lodBySource.values.map(\.modelID))
            var seen = Set<Int>()
            for row in region.instances where seen.insert(row.modelID).inserted {
                let id = row.modelID
                guard !proxyModels.contains(id), !region.tagModelIDs.contains(id), region.rigidAnimations[id] == nil,
                      let name = row.modelName?.lowercased(), !TrafficSignal.models.contains(name),
                      let bounds = localBounds[id], let source = personalResources.source(named: name) else { continue }
                replacements[id] = Replacement(source: source, originalBounds: bounds)
            }
        }
        self.replacements = replacements
        self.personalResources = personalResources
        if streaming {
            var geometryIDs = region.geometryIDs
            func appendDistant(_ asset: NativeISOLODInstallation.Asset, children: [NearDetail]) throws -> Int {
                // The same original model can be a separate occurrence or the far
                // representation of a nearby placement with its own transform.
                if region.models[asset.modelID] != nil || region.modelPages[asset.modelID] != nil || lodPages[asset.modelID] != nil {
                    let sweep = region.rigidAnimations[asset.modelID]?.sweepRadius ?? lodPages[asset.modelID]?.animation?.sweepRadius
                    guard geometryIDs[asset.modelID] == asset.geometryID, textureIDs[asset.modelID] == asset.textureCacheKey,
                          sweep == asset.mesh.animation?.sweepRadius else {
                        throw NativeRenderWareModel.Failure.malformed("conflicting source geometry or texture for installed LOD model " + String(asset.modelID))
                    }
                } else {
                    lodPages[asset.modelID] = asset.mesh
                    geometryIDs[asset.modelID] = asset.geometryID
                    textureIDs[asset.modelID] = asset.textureCacheKey
                }
                let index = placements.count
                try append(asset.instance, detail: .proxy(children: children, origin: asset.instance.position, far: asset.farDistance),
                           hours: asset.hours)
                return index
            }
            var groups: [NativeISORegionInstallation.Source: [(NearDetail, NativeISOLODInstallation.Asset)]] = [:]
            var parentOrder: [NativeISORegionInstallation.Source] = []
            for (child, source) in region.sources.enumerated() {
                guard let asset = region.lodBySource[source] else { continue }
                let row = region.instances[child]
                guard let nearModel = asset.nearModelID, row.modelID == nearModel, asset.modelID == asset.instance.modelID else {
                    throw NativeRenderWareModel.Failure.malformed("conflicting installed LOD placement")
                }
                if groups[asset.source] == nil { parentOrder.append(asset.source) }
                groups[asset.source, default: []].append((.init(placement: child, origin: row.position, distance: asset.nearDistance,
                                                                hours: region.visibilityHours[row.modelID]), asset))
            }
            for parent in parentOrder {
                guard let group = groups[parent], let asset = group.first?.1,
                      group.allSatisfy({ $0.1.instance == asset.instance && $0.1.farDistance == asset.farDistance && $0.1.hours == asset.hours &&
                          $0.1.geometryID == asset.geometryID && $0.1.textureCacheKey == asset.textureCacheKey }) else {
                    throw NativeRenderWareModel.Failure.malformed("conflicting source data for an installed LOD group")
                }
                let children = group.map(\.0)
                let proxy = try appendDistant(asset, children: children)
                for child in children {
                    placements[child.placement].detail = .near(distance: child.distance, proxy: proxy)
                }
            }
            let standalone = region.lodBySource.values.filter { $0.nearModelID == nil }.sorted {
                ($0.source.sourcePath, $0.source.originalSlot) < ($1.source.sourcePath, $1.source.originalSlot)
            }
            for asset in standalone {
                _ = try appendDistant(asset, children: [])
            }
        }
        self.lodPages = lodPages
        self.textureIDs = textureIDs
        lodPlacementCount = placements.count - region.instances.count
        self.placements = placements
        var sectors = NativeInstalledSectorIndex()
        if streaming {
            for (index, placement) in placements.enumerated() {
                try cancellation?.check()
                sectors.add(index, footprint: placement.footprint, radius: placement.admissionRadius)
            }
        }
        self.sectors = sectors
        radius = box.radius
        guard radius.isFinite, radius > 0 else { throw NativeRenderWareModel.Failure.malformed("empty or invalid IPL bounds") }
        center = box.center
        if streaming && deferInitialUpload {
            scene = Scene()
        } else {
            let focus = streaming ? region.cells.first?.center : nil
            let initial = focus.map { Self.select(placements, sectors: sectors, near: $0, resident: []) } ?? Set(placements.indices)
            scene = try Self.prepare(initial, reusing: Scene(), placements: placements, region: region,
                                     lodPages: lodPages, textureIDs: textureIDs, replacements: replacements,
                                     personalResources: personalResources,
                                     device: device, cancellation: cancellation)
            lastFocus = focus
            sceneFocus = focus
        }
    }

    private static func select(_ placements: [Placement], sectors: NativeInstalledSectorIndex,
                               near point: SIMD3<Float>, resident: Set<Int>) -> Set<Int> {
        sectors.candidates(near: point).union(resident).filter { index in
            let placement = placements[index]
            let radius = placement.admissionRadius + (resident.contains(index) ? 32 : 0)
            return placement.footprint.distanceSquared(to: point) <= radius * radius
        }
    }

    private static func prepare(_ indices: Set<Int>, reusing previous: Scene,
                                placements: [Placement], region: NativeISORegionInstallation.Region, lodPages: [Int: NativeISOLODInstallation.MeshPage],
                                textureIDs: [Int: String], replacements: [Int: Replacement],
                                personalResources: NativePersonalModLibrary.OfflineResources,
                                device: MTLDevice, cancellation: NativeISOExtraction.Cancellation? = nil) throws -> Scene {
        try cancellation?.check()
        var next = Scene(indices: indices)
        let required = Set(indices.map { placements[$0].model })
        next.models = previous.models.filter { required.contains($0.key) }
        next.distantAnimations = previous.distantAnimations.filter { required.contains($0.key) }
        next.replacements = previous.replacements.filter { required.contains($0.key) }
        next.textureOverlays = previous.textureOverlays.filter { required.contains($0.key) }
        var replacementBytes = next.replacements.values.reduce(0) { $0 + $1.bytes }
        var residentOverrides: [UUID: [String: Int]] = [:]
        for overlay in next.textureOverlays.values {
            residentOverrides[overlay.source, default: [:]].merge(overlay.bytesByName) { first, _ in first }
        }
        replacementBytes += residentOverrides.values.reduce(0) { $0 + $1.values.reduce(0, +) }
        var dictionaries: [String: [String: MTLTexture]] = [:]
        var personalTextures: [UUID: [String: MTLTexture]] = [:]
        func remember(_ model: NativeRenderWareModel.Uploaded, id: Int, overlay: AppliedTextures?) {
            for (source, texture) in zip(model.plan.textures, model.textures) {
                let name = source.lookupName
                if let overlay, overlay.bytesByName[name] != nil {
                    personalTextures[overlay.source, default: [:]][name] = texture
                } else if let digest = textureIDs[id] {
                    dictionaries[digest, default: [:]][name] = texture
                }
            }
        }
        for (id, model) in previous.models where previous.replacements[id] == nil {
            remember(model, id: id, overlay: previous.textureOverlays[id])
        }
        var dictionaryCache = NativeISOModelInstallation.DictionaryCache()
        var decodedOverride: (id: UUID, textures: [String: NativeRenderWareTXD.Texture])?
        for index in indices.sorted() {
            try cancellation?.check()
            let row = placements[index]
            let model: NativeRenderWareModel.Uploaded
            if let reused = next.models[row.model] { model = reused }
            else if let replacement = replacements[row.model],
                    let (uploaded, applied) = uploadReplacement(replacement, device: device, availableBytes: replacementBudget - replacementBytes) {
                try cancellation?.check()
                model = uploaded
                next.models[row.model] = uploaded
                next.replacements[row.model] = applied
                replacementBytes += applied.bytes
            }
            else {
                let plan: NativeRenderWareModel.Plan
                var overrideSource: NativePersonalModLibrary.TextureSource?
                var excluded: Set<String> = []
                if let page = region.modelPages[row.model] {
                    plan = try page.plan { try dictionaryCache.resolve(page.dictionary) }
                    overrideSource = personalResources.textureSource(for: page.texturePath)
                    if overrideSource != nil { excluded = Set(page.dictionary.manifest.supplement?.names ?? []) }
                } else if let page = lodPages[row.model] {
                    overrideSource = page.textureName.flatMap { personalResources.textureSource(for: $0 + ".txd") }
                    let prepared = try page.renderData(using: &dictionaryCache, includeTextureBindings: overrideSource != nil)
                    plan = prepared.plan
                    excluded = prepared.supplementalTextures
                    next.distantAnimations[row.model] = prepared.rig
                } else {
                    guard let installed = region.models[row.model] else {
                        throw NativeRenderWareModel.Failure.malformed("missing verified model during streaming")
                    }
                    plan = installed
                }
                try cancellation?.check()
                let resident = textureIDs[row.model].flatMap { dictionaries[$0] } ?? [:]
                var uploaded: NativeRenderWareModel.Uploaded?
                if let source = overrideSource {
                    if decodedOverride?.id != source.id {
                        decodedOverride = (source.id, (try? source.textures()) ?? [:])
                    }
                    if let overlay = plan.replacingRasters(decodedOverride?.textures ?? [:], excluding: excluded) {
                        let allocated = residentOverrides[source.id] ?? [:]
                        let bytes = overlay.bytesByName.reduce(0) { $0 + ($1.value - (allocated[$1.key] ?? 0)) }
                        if bytes <= replacementBudget - replacementBytes {
                            var reused = resident
                            for name in overlay.bytesByName.keys { reused[name] = personalTextures[source.id]?[name] }
                            uploaded = try? .init(plan: overlay.plan, device: device, reusingTextures: reused)
                            if uploaded != nil {
                                next.textureOverlays[row.model] = .init(source: source.id, bytesByName: overlay.bytesByName)
                                residentOverrides[source.id, default: [:]].merge(overlay.bytesByName) { first, _ in first }
                                replacementBytes += bytes
                            }
                        }
                    }
                }
                model = try uploaded ?? .init(plan: plan, device: device, reusingTextures: resident)
                next.models[row.model] = model
                remember(model, id: row.model, overlay: next.textureOverlays[row.model])
            }
            let plan = model.plan
            let modified = next.replacements[row.model]
            if let modified {
                var worldBounds = NativeRenderWareModel.Bounds()
                worldBounds.extend(to: modified.bounds, transformedBy: row.transform)
                next.replacementPlacementBounds[index] = worldBounds
            }
            if let signal = TrafficSignal(placement: index, row: row, plan: plan) {
                next.trafficSignals.append(signal)
            }
            if row.transform.columns.2.z >= 0.96 {
                var seed = UInt32(truncatingIfNeeded: row.model) ^ 2166136261
                for value in [row.transform.columns.3.x, row.transform.columns.3.y, row.transform.columns.3.z] {
                    seed = (seed ^ value.bitPattern) &* 16777619
                }
                for (instanceIndex, instance) in plan.instances.enumerated() {
                    for light in plan.geometries[instance.geometry].lights where (light.configuration?.pointRange ?? 0) > 0 {
                        next.pointEmitters.append(.init(placement: index, instance: instanceIndex, light: light,
                            transform: row.transform * instance.frameTransform, frameTransform: instance.frameTransform,
                            seed: UInt16(truncatingIfNeeded: seed ^ (seed >> 16))))
                    }
                }
            }
            for (partIndex, part) in plan.draws.enumerated() {
                let geometry = plan.geometries[plan.instances[part.instance].geometry]
                let material = geometry.parts[part.part].material
                guard region.showsInitialMaterial(material, of: row.model) else { continue }
                let center = next.replacementPlacementBounds[index]?.center ?? row.center
                let draw = Draw(model: model, index: partIndex, transform: row.transform, center: center, placement: index)
                if geometry.materials[material].usesBlending { next.transparent.append(draw) }
                else { next.solid.append(draw) }
            }
        }
        return next
    }

    private static func uploadReplacement(_ replacement: Replacement, device: MTLDevice,
                                          availableBytes: Int) -> (NativeRenderWareModel.Uploaded, AppliedReplacement)? {
        guard availableBytes > 0, let plan = try? replacement.source.plan() else { return nil }
        let bytes = plan.meshByteCount + plan.textureByteCount
        // The original placement drives sector admission and collision.
        // A visual replacement must stay near that placement.
        let original = replacement.originalBounds
        guard bytes <= availableBytes, let bounds = try? NativeRenderWareModel.Bounds(plan: plan),
              bounds.radius <= max(2, original.radius * 4),
              simd_distance(bounds.center, original.center) <= max(2, original.radius * 2),
              let uploaded = try? NativeRenderWareModel.Uploaded(plan: plan, device: device) else { return nil }
        return (uploaded, AppliedReplacement(bounds: bounds, bytes: bytes))
    }

    /// Keep the current scene drawable while the next neighborhood uploads.
    /// Coalesce rapid moves into one pending position. Old GPU objects are
    /// released after a successful swap and Metal retains in-flight resources.
    func stream(near point: SIMD3<Float>) {
        guard streaming, point.x.isFinite, point.y.isFinite, point.z.isFinite else { return }
        if let upload {
            let distance = lastFocus.map { simd_length_squared($0 - point) } ?? .infinity
            if distance >= 96 * 96 { upload.cancel() }
            queuedFocus = distance < 16 * 16 && !upload.isCancelled ? nil : point
            return
        }
        if let lastFocus, simd_length_squared(lastFocus - point) < 16 * 16 { return }
        guard ProcessInfo.processInfo.systemUptime >= retryAfter else { return }
        lastFocus = point
        let wanted = Self.select(placements, sectors: sectors, near: point, resident: scene.indices)
        guard wanted != scene.indices else {
            sceneFocus = point
            streamIssue = nil
            return
        }
        let operation = NativeISOExtraction.Cancellation()
        upload = operation
        Self.uploadQueue.async { [weak self, placements, region, lodPages, textureIDs, replacements, personalResources, device, previous = scene] in
            let result = Result {
                try Self.prepare(wanted, reusing: previous, placements: placements, region: region,
                                 lodPages: lodPages, textureIDs: textureIDs, replacements: replacements,
                                 personalResources: personalResources,
                                 device: device, cancellation: operation)
            }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.upload === operation else { return }
                self.upload = nil
                let pending = self.queuedFocus
                self.queuedFocus = nil
                if operation.isCancelled {
                    self.lastFocus = nil
                } else {
                    switch result {
                    case .success(let loaded):
                        self.scene = loaded
                        self.sceneFocus = point
                        self.streamIssue = nil
                    case .failure(let error):
                        self.streamIssue = String(describing: error)
                        self.lastFocus = nil
                        self.retryAfter = ProcessInfo.processInfo.systemUptime + 2
                    }
                }
                if let pending { self.stream(near: pending) }
            }
        }
    }

    /// Retire an inactive room and prevent a queued upload from restoring it.
    func evictScene() {
        upload?.cancel()
        upload = nil
        scene = Scene()
        lastFocus = nil
        sceneFocus = nil
        queuedFocus = nil
        retryAfter = 0
        streamIssue = nil
        submittedPersonalModelIDs.removeAll()
    }

    deinit { upload?.cancel() }

    /// Read only the resident scene. Original model bytes are decoded on the
    /// upload queue, rather than reopening IMG or TXD files every frame.
    func pointLights(context: NativeOriginalPointLights.Context, hour: Float) -> NativeOriginalPointLights.Frame {
        var frame = NativeOriginalPointLights.Frame(camera: context.camera)
        let distant = distantPlacements(eye: context.camera, hour: hour)
        var poses: [Int: [simd_float4x4]] = [:]
        for emitter in scene.pointEmitters {
            if frame.sources.count == 32 { break }
            let row = placements[emitter.placement]
            guard row.hours?.contains(hour) ?? true, region.isVisible(modelID: row.model, atHour: hour) else { continue }
            switch row.detail {
            case .ordinary: break
            case .near(_, let proxy): if distant.contains(proxy) { continue }
            case .proxy(_, let origin, let far):
                if !distant.contains(emitter.placement) || simd_distance_squared(context.camera, origin) > far * far { continue }
            }
            var sample = context
            // An entity keeps its seed across streaming swaps. This native
            // seed is stable, but does not claim the PC loader's RNG phase.
            sample.seed = emitter.seed
            sample.randomNumber = (((context.randomNumber ^ UInt32(emitter.seed)) &* 214013 &+ 2531011) >> 16) & 0x7fff
            var transform = emitter.transform
            if let rig = region.rigidAnimations[row.model] ?? scene.distantAnimations[row.model] {
                if poses[row.model] == nil { poses[row.model] = rig.localOverrides(at: Float(context.milliseconds) / 1000) }
                guard let transforms = poses[row.model], transforms.indices.contains(emitter.instance) else { continue }
                transform = row.transform * transforms[emitter.instance] * emitter.frameTransform
            }
            let origin = SIMD3(row.transform.columns.3.x, row.transform.columns.3.y, row.transform.columns.3.z)
            if let source = NativeOriginalPointLights.source(emitter.light, transform: transform,
                entityOrigin: origin, context: sample, entityTransform: row.transform) {
                frame.register(source)
            }
        }
        return frame
    }

    private func distantPlacements(eye: SIMD3<Float>, hour: Float) -> Set<Int> {
        Set(scene.indices.filter { index in
            guard case .proxy(let children, _, _) = placements[index].detail else { return false }
            return children.allSatisfy { child in
                child.hours?.contains(hour) == false || !scene.indices.contains(child.placement) ||
                    simd_distance_squared(eye, child.origin) >= child.distance * child.distance
            }
        })
    }

    func trafficSignalLamps(eye: SIMD3<Float>, forward: SIMD3<Float>, matrix: simd_float4x4,
                            hour: Float, time: TimeInterval) -> [SignalLamp] {
        guard !scene.trafficSignals.isEmpty else { return [] }
        let frustum = NativeRenderWareModel.Frustum(matrix)
        return scene.trafficSignals.flatMap { signal -> [SignalLamp] in
            let row = placements[signal.placement]
            guard row.footprint.distanceSquared(to: eye) <= 50 * 50,
                  region.isVisible(modelID: row.model, atHour: hour),
                  frustum.intersects(center: row.center, halfExtent: row.halfExtent) else { return [] }
            let facingPositive = simd_dot(forward, signal.forward) <= 0
            let aspect = TrafficSignal.Cycle.aspect(axis: signal.axis, at: time)
            return signal.lamps.compactMap { side, color, lamp in
                guard side == facingPositive, color == aspect,
                      simd_distance_squared(lamp.center, eye) <= 50 * 50 else { return nil }
                return lamp
            }
        }
    }

    func encode(encoder: MTLRenderCommandEncoder, matrix: simd_float4x4, eye: SIMD3<Float>, hour: Float,
                textureAnimationSeconds: Float = 0,
                environment: NativeRenderWareModel.Environment = .init(),
                submitted: ((Int) -> Void)? = nil) throws {
        submittedPersonalModelIDs.removeAll(keepingCapacity: true)
        var poses: [Int:[simd_float4x4]] = [:]
        let nightShare = NativeWorldEnvironment.nightShare(hour: hour)
        func encode(_ draw: Draw) throws {
            let id = placements[draw.placement].model
            var overrides = NativeRenderWareModel.DrawOverrides(writesOpaqueDepth: true, textureAnimationSeconds: textureAnimationSeconds,
                                                                nightShare: nightShare)
            if let rig = region.rigidAnimations[id] ?? scene.distantAnimations[id] {
                if poses[id] == nil { poses[id] = rig.localOverrides(at: textureAnimationSeconds) }
                let instance = draw.model.plan.draws[draw.index].instance
                guard let transforms = poses[id], transforms.indices.contains(instance) else {
                    throw NativeRenderWareModel.Failure.malformed("installed original object animation draw binding")
                }
                overrides.transform = transforms[instance]
            }
            try draw.model.encode(drawIndex: draw.index, encoder: encoder, pipelines: pipelines,
                                  viewProjection: matrix, modelTransform: draw.transform, overrides: overrides, environment: environment)
            if scene.replacements[id] != nil { submittedPersonalModelIDs.insert(id) }
            if let overlay = scene.textureOverlays[id] {
                let plan = draw.model.plan
                let part = plan.draws[draw.index]
                let geometry = plan.geometries[plan.instances[part.instance].geometry]
                let material = geometry.materials[geometry.parts[part.part].material]
                if let texture = material.textureIndex, overlay.bytesByName[plan.textures[texture].lookupName] != nil {
                    submittedPersonalModelIDs.insert(id)
                }
            }
            submitted?(draw.placement)
        }
        let frustum = NativeRenderWareModel.Frustum(matrix)
        var visible = [Bool](repeating: false, count: placements.count)
        let distant = distantPlacements(eye: eye, hour: hour)
        for i in scene.indices {
            let placement = placements[i]
            let replacementBounds = scene.replacementPlacementBounds[i]
            let center = replacementBounds?.center ?? placement.center
            let halfExtent = replacementBounds.map { ($0.high - $0.low) * 0.5 } ?? placement.halfExtent
            guard placement.hours?.contains(hour) ?? true, region.isVisible(modelID: placement.model, atHour: hour),
                  frustum.intersects(center: center, halfExtent: halfExtent) else { continue }
            switch placement.detail {
            case .ordinary: visible[i] = true
            case .near(_, let proxy): visible[i] = !distant.contains(proxy)
            case .proxy(_, let origin, let far):
                visible[i] = distant.contains(i) && simd_distance_squared(eye, origin) <= far * far
            }
        }
        for draw in scene.solid where visible[draw.placement] { try encode(draw) }
        for draw in scene.transparent.filter({ visible[$0.placement] }).sorted(by: { simd_distance_squared(eye, $0.center) > simd_distance_squared(eye, $1.center) }) {
            try encode(draw)
        }
    }
}
