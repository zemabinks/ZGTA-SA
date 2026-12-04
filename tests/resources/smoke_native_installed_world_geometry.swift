// SPDX-License-Identifier: AGPL-3.0-only
import CryptoKit
import Foundation
import Metal
import simd

private enum Failure: Error { case check(String) }
private func require(_ condition: Bool, _ message: String) throws {
    guard condition else { throw Failure.check(message) }
}

private func orderedDetailParents(_ region: NativeISORegionInstallation.Region) -> [(child: Int, asset: NativeISOLODInstallation.Asset)] {
    var seen = Set<NativeISORegionInstallation.Source>()
    return region.sources.enumerated().compactMap { child, source in
        guard let asset = region.lodBySource[source], seen.insert(asset.source).inserted else { return nil }
        return (child, asset)
    }
}

private func orderedStandaloneDetails(_ region: NativeISORegionInstallation.Region) -> [NativeISOLODInstallation.Asset] {
    region.lodBySource.values.filter { $0.nearModelID == nil }.sorted {
        ($0.source.sourcePath, $0.source.originalSlot) < ($1.source.sourcePath, $1.source.originalSlot)
    }
}

/// Brute-force the original transformed footprints for an independent narrow
/// phase. This deliberately never asks the production index for its bounds.
private struct FootprintOracle {
    struct Row {
        let low: SIMD2<Float>
        let high: SIMD2<Float>
        let radius: Float

        func covers(_ point: SIMD3<Float>, wasResident: Bool) -> Bool {
            let dx = max(0, max(low.x - point.x, point.x - high.x))
            let dy = max(0, max(low.y - point.y, point.y - high.y))
            let distance = radius + (wasResident ? 32 : 0)
            return dx*dx + dy*dy <= distance*distance
        }
    }
    let rows: [Row]

    init(_ region: NativeISORegionInstallation.Region) throws {
        var rows: [Row] = []
        var bounds: [Int:NativeRenderWareModel.Bounds] = [:]
        var cache = NativeISOModelInstallation.DictionaryCache()
        func append(_ instance: NativeWorldPlacement.Instance, _ radius: Float,
                    plan: () throws -> NativeRenderWareModel.Plan) throws {
            if bounds[instance.modelID] == nil { bounds[instance.modelID] = try .init(plan: plan()) }
            guard let local = bounds[instance.modelID] else { throw Failure.check("Original model bounds missing") }
            var box = NativeRenderWareModel.Bounds()
            box.extend(to: local, transformedBy: try instance.worldTransform())
            let half = (box.high - box.low) * 0.5
            rows.append(.init(low: SIMD2(box.center.x-half.x, box.center.y-half.y),
                              high: SIMD2(box.center.x+half.x, box.center.y+half.y), radius: radius))
        }
        for (index, instance) in region.instances.enumerated() {
            try append(instance, region.lodBySource[region.sources[index]].map { max(160, $0.nearDistance + 32) } ?? 160) {
                if let page = region.modelPages[instance.modelID] { return try page.plan { try cache.resolve(page.dictionary) } }
                guard let plan = region.models[instance.modelID] else { throw Failure.check("Original near mesh missing") }
                return plan
            }
        }
        for link in orderedDetailParents(region).map(\.asset) + orderedStandaloneDetails(region) {
            try append(link.instance, link.farDistance + 32) { try link.mesh.plan(using: &cache) }
        }
        self.rows = rows
    }

    func expected(at point: SIMD3<Float>, previous: Set<Int>) -> Set<Int> {
        Set(rows.indices.filter { rows[$0].covers(point, wasResident: previous.contains($0)) })
    }

    func checkBoundaries() throws {
        // Add deterministic edge witnesses alongside every original footprint.
        // The last deliberately exceeds the widest grid tier.
        let cases = rows + [Row(low: SIMD2(-260,-130), high: SIMD2(-256,-128), radius: 96),
                            Row(low: SIMD2(3200,510), high: SIMD2(3260,550), radius: 1532),
                            Row(low: SIMD2(-12000,-8), high: SIMD2(12000,8), radius: 96)]
        var index = NativeInstalledSectorIndex()
        for (i,row) in cases.enumerated() {
            index.add(i, footprint: .init(low: row.low, high: row.high), radius: row.radius)
        }
        var points = [SIMD3<Float>(2046,-1613,0), SIMD3(2046,-1470,0), SIMD3(2146,-1756,0),
                      SIMD3(-256,-128,0), SIMD3(-130,-128,0), SIMD3(2000,520,0), SIMD3(11500,-4,0)]
        for boundary: Float in [-8192,-2048,-512,-128,0,128,512,2048,8192] {
            for x in [boundary.nextDown,boundary,boundary.nextUp] {
                for y in [-x,-128,x] { points.append(SIMD3(x,y,0)) }
            }
        }
        for row in cases {
            let y = (row.high.y + row.low.y) / 2
            for distance in [row.radius,(row.radius+32).nextDown,row.radius+32,(row.radius+32).nextUp] {
                points.append(SIMD3(row.high.x+distance,y,0))
            }
        }
        var previous = Set<Int>()
        for point in points {
            let scanned = Set(cases.indices.filter { cases[$0].covers(point, wasResident: previous.contains($0)) })
            let indexed = index.candidates(near: point).union(previous).filter { cases[$0].covers(point, wasResident: previous.contains($0)) }
            try require(indexed == scanned, "Sector traversal differed from exhaustive original-footprint scan at " + String(describing: point))
            previous = scanned
        }
        print("PASS " + String(points.count) + " exhaustive sector-index comparisons over " + String(cases.count) + " original and edge-case footprints")
    }
}

private final class ModelOwner {
    weak var model: NativeRenderWareModel.Uploaded?
    init(_ model: NativeRenderWareModel.Uploaded) { self.model = model }
}

private struct TextureKey: Hashable {
    let dictionary: String
    let name: String
}

private struct Residency {
    let placements: Set<Int>
    var models: [Int: ModelOwner] = [:]
    var textures: [TextureKey: ObjectIdentifier] = [:]
    var shared = 0

    init(geometry: NativeInstalledWorldGeometry, region: NativeISORegionInstallation.Region) throws {
        placements = geometry.residentIndices
        let parents = orderedDetailParents(region).map(\.asset) + orderedStandaloneDetails(region)
        let rows = region.instances.map(\.modelID) + parents.map(\.modelID)
        var dictionaries = region.textureDictionaryIDs
        for parent in parents { dictionaries[parent.modelID] = parent.textureCacheKey }
        var inconsistent = false
        geometry.visitResidentModels { id, model in
            models[id] = ModelOwner(model)
            guard let dictionary = dictionaries[id] else { inconsistent = true; return }
            for (source, texture) in zip(model.plan.textures, model.textures) {
                let key = TextureKey(dictionary: dictionary, name: source.lookupName)
                let owner = ObjectIdentifier(texture)
                if let previous = textures[key] {
                    inconsistent = inconsistent || previous != owner
                    shared += 1
                }
                textures[key] = owner
            }
        }
        try require(!inconsistent && shared > 0, "Original material textures did not share their dictionary owner")
        try require(Set(models.keys) == Set(placements.map { rows[$0] }), "Resident model has no live placement")
    }

    func compare(with next: Self) throws -> (added: Int, retired: Int) {
        let previous = Set(models.keys), current = Set(next.models.keys)
        let overlap = previous.intersection(current)
        let sharedTextures = Set(textures.keys).intersection(next.textures.keys)
        let retired = previous.subtracting(current)
        try require(!overlap.isEmpty && !sharedTextures.isEmpty, "No resources to compare across these original cells")
        for id in overlap {
            guard let retained = models[id]?.model, let live = next.models[id]?.model, retained === live else {
                throw Failure.check("Shared model was uploaded again, ID " + String(id))
            }
        }
        for key in sharedTextures { try require(textures[key] == next.textures[key], "Live dictionary texture was uploaded again") }
        let deadline = Date().addingTimeInterval(5)
        while retired.contains(where: { models[$0]?.model != nil }) && Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
        try require(retired.allSatisfy { models[$0]?.model == nil }, "Retired original model still has a Swift owner")
        return (current.subtracting(previous).count, retired.count)
    }
}

private struct EncodedFrame {
    let commands: MTLCommandBuffer
    let pixels: MTLBuffer
    let side = 128
    let submitted: Set<Int>

    init(geometry: NativeInstalledWorldGeometry, focus: SIMD3<Float>, device: MTLDevice, queue: MTLCommandQueue, cameraHeight: Float = 180) throws {
        let color = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: side, height: side, mipmapped: false)
        color.usage = .renderTarget
        color.storageMode = .private
        let depth = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .depth32Float, width: side, height: side, mipmapped: false)
        depth.usage = .renderTarget
        depth.storageMode = .private
        guard let target = device.makeTexture(descriptor: color), let z = device.makeTexture(descriptor: depth),
              let buffer = queue.makeCommandBuffer(), let out = device.makeBuffer(length: side * side * 4, options: .storageModeShared) else {
            throw Failure.check("No offscreen Metal render target or readback")
        }
        commands = buffer
        pixels = out
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColorMake(0,0,0,0)
        pass.depthAttachment.texture = z
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.clearDepth = 1
        guard let render = buffer.makeRenderCommandEncoder(descriptor: pass) else { throw Failure.check("No Metal street encoder") }
        let eye = focus + SIMD3(0,0,cameraHeight)
        // A fixed 100m by 100m GTA footprint inside the admitted distance.
        // Readback therefore stays comparable on re-entry through hysteresis.
        let view = simd_float4x4(SIMD4(0.02,0,0,0), SIMD4(0,0.02,0,0), SIMD4(0,0,-0.0025,0),
                                 SIMD4(-focus.x*0.02,-focus.y*0.02,eye.z*0.0025,1))
        var draws = Set<Int>()
        try geometry.encode(encoder: render, matrix: view, eye: eye, hour: 12) { draws.insert($0) }
        submitted = draws
        render.endEncoding()
        guard let blit = buffer.makeBlitCommandEncoder() else { throw Failure.check("No Metal readback encoder") }
        blit.copy(from: target, sourceSlice: 0, sourceLevel: 0, sourceOrigin: .init(x: 0, y: 0, z: 0),
                  sourceSize: .init(width: side, height: side, depth: 1), to: out,
                  destinationOffset: 0, destinationBytesPerRow: side*4, destinationBytesPerImage: side*side*4)
        blit.endEncoding()
    }

    func finish() throws -> String {
        commands.commit()
        commands.waitUntilCompleted()
        try require(commands.status == .completed, "Metal command buffer failed: " + String(describing: commands.error))
        let data = Data(bytes: pixels.contents(), count: side * side * 4)
        let covered = stride(from: 3, to: data.count, by: 4).filter { data[$0] != 0 }.count
        try require(covered > side * side / 10, "The source district produced too few visible original pixels")
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

@main private struct WorldGeometrySmoke {
    static func checkStockSpawnJump(_ region: NativeISORegionInstallation.Region) throws {
        let start = SIMD3<Float>(1958.378, 1343.157, 14.387187)
        guard let physics = SwiftRapierWorld(gravity: SIMD3(0,-20,0)),
              let actor = NativeCharacterController(world: physics) else { throw Failure.check("No walking physics") }
        let section = try NativeInstalledSectionCollision(world: physics, instances: region.instances,
            sourceSlots: region.sourceSlots, collisions: region.collisions, collisionPages: region.collisionPages,
            walkingAreas: region.cells.map { ($0.center, $0.radius) },
            usesAuthoredFootprintCoverage: region.hasCompleteExteriorReceipts, streamingNear: start)
        let excluded: Set<UInt64> = [actor.queries.walker, actor.queries.probe]
        try require(physics.step() && section.floorBelow(start, excluding: excluded) != nil,
                    "Requires the installed original Las Venturas stock spawn")
        actor.motor.usesClassicJumpCollision = true
        // Walk up to the actual low collider on model 8393. Starting a few
        // millimetres clear of it can make the original failing sweep pass.
        for stride: Float in [0.04, 0.05, 0.06, 0.07] {
            actor.reset(feet: start, grounded: true)
            for _ in 0..<150 {
                let frame = actor.update(delta: 1.0/60, displacement: SIMD3(0,-stride,0), geometryReady: true)
                if !frame.grounded || frame.feet.y < 1339.5 { break }
            }
            let feet = actor.state.feet
            try require(actor.state.grounded && abs(feet.y - 1339.607) < 0.02 &&
                        actor.hasJumpClearance(feet: feet), "Original launch position or clearance changed")
            let jump = actor.update(delta: 1.0/60, displacement: SIMD3(0,-5.0/60,0), jump: 6.07, geometryReady: true)
            try require(!jump.grounded && jump.feet.z > feet.z + 0.05, "Low side contact cancelled upward takeoff")
        }
        let launch = SIMD3<Float>(1958.454, 1339.605, 14.387188)
        var baseline: (peak: Float, end: SIMD3<Float>)?
        for rate in [60, 30, 120] {
            actor.reset(feet: launch, grounded: true)
            let dt = 1.0 / Double(rate)
            var peak = launch.z
            for tick in 0..<(2 * rate) {
                let frame = actor.update(delta: dt, displacement: SIMD3(0, -5 * Float(dt), 0),
                                         jump: tick == 0 ? 6.07 : 0, geometryReady: true)
                peak = max(peak, frame.feet.z)
            }
            try require(peak > launch.z + 0.5 && actor.state.grounded, "Jump or landing lost at \(rate) Hz")
            if let baseline {
                try require(abs(peak - baseline.peak) < 0.02 && simd_distance(actor.state.feet, baseline.end) < 0.02,
                            "Changing display rate changed the stock spawn jump trajectory")
            } else { baseline = (peak, actor.state.feet) }
        }
        // Repeat under an actual solid ceiling. No upward sweep may go through it.
        actor.reset(feet: start, grounded: true)
        let ceiling = SwiftRapierWorld.gtaToRapier(start) + SIMD3(0,1.88,0)
        guard let box = physics.addBox(halfExtents: SIMD3(2,0.06,2), position: ceiling) else {
            throw Failure.check("Ceiling fixture")
        }
        defer { physics.removeCollider(box) }
        try require(physics.step() && !actor.hasJumpClearance(feet: start), "Overhead clearance admitted a solid ceiling")
        for tick in 0..<60 {
            let frame = actor.update(delta: 1.0/60, displacement: SIMD3(0,-0.01,0), jump: tick == 0 ? 6.07 : 0, geometryReady: true)
            try require(frame.feet.z < start.z + 0.12, "Walker passed through the ceiling")
        }
    }

    static func checkRayCoverage(_ region: NativeISORegionInstallation.Region) throws {
        guard let physics = SwiftRapierWorld(gravity: .zero) else { throw Failure.check("No Rapier world") }
        func coverage(_ areas: [NativeInstalledSectionCollision.SpawnArea]) throws -> NativeInstalledSectionCollision {
            try .init(world: physics, instances: [], sourceSlots: [], collisions: [:], walkingAreas: areas)
        }
        let authored = try coverage(region.cells.map { ($0.center, $0.radius) })
        for cell in region.cells {
            let distance = cell.radius * 0.75
            try require(authored.coveredDistance(from: cell.center, direction: SIMD3(1,0,0), distance: distance) == distance,
                        "A short ray inside an original cell lost coverage")
        }
        // A ray may finish in a mapped cell beyond a gap, or cross a seam
        // between overlapping cells. The first uncovered point decides it.
        let fixture = try coverage([(.zero, 6), (SIMD3(10,0,0), 6), (SIMD3(30,0,0), 4)])
        try require(fixture.coveredDistance(from: .zero, direction: SIMD3(1,0,0), distance: 30) == 16,
                    "Ray skipped the first gap between cells")
        try require(fixture.coveredDistance(from: SIMD3(16,0,0), direction: SIMD3(1,0,0), distance: 20) == 0,
                    "Ray crossed a gap starting on a circular boundary")
    }

    static func checkCollisionPack(_ region: NativeISORegionInstallation.Region, from url: URL, store: URL) throws {
        guard let placement = region.instances.first(where: { $0.modelName?.lowercased() == "laeroad39" }) else {
            throw Failure.check("Requires the installed original LAe road placement")
        }
        let id = placement.modelID
        let mods = NativePersonalModLibrary(root: store.appendingPathComponent("collision-test-mods", isDirectory: true))
        let package = try mods.install(url)
        try mods.setOfflineEnabled(true, for: package.id)
        func floor(_ resources: NativePersonalModLibrary.OfflineResources) throws -> [Float?] {
            guard let world = SwiftRapierWorld(gravity: .zero) else { throw Failure.check("No Rapier world") }
            let collision = try NativeInstalledSectionCollision(world: world, instances: [placement], sourceSlots: [0],
                collisions: region.collisions.filter { $0.key == id }, collisionPages: region.collisionPages.filter { $0.key == id },
                overrides: resources.collisionModels(occurrences: ["laeroad39": 1]), streamingNear: placement.position)
            try require(world.step() && collision.activeOccurrences == [0], "The original street occurrence was not admitted")
            return [-1.0, 0, 1.0].flatMap { x in
                [-1.0, 0, 1.0].map { y in
                    collision.floorBelow(placement.position + SIMD3<Float>(Float(x), Float(y), 20), excluding: [])?.point.z
                }
            }
        }
        let baseline = try floor(.empty)
        let changed = try floor(mods.offlineResources())
        try require(zip(changed, baseline).contains { a, b in
            guard let a, let b else { return false }
            return abs(a - b) > 0.5
        }, "The imported COL did not change a real floor query at the original road placement")
        try mods.setOfflineSafeMode(true)
        let safe = try floor(mods.offlineResources())
        try require(safe == baseline, "Safe mode did not restore original collision")
        try mods.remove(package.id)
        try mods.setOfflineSafeMode(false)
        let removed = try floor(mods.offlineResources())
        try require(removed == baseline, "Removing the COL did not restore original collision")
        print("PASS original paged road collision replaced with an authored COL in Rapier, and restored by safe mode and removal")
    }

    static func main() throws {
        let store = NativeResourceStore(root: URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true))
        let paging = CommandLine.arguments.contains("--paged")
        if let index = CommandLine.arguments.firstIndex(of: "--collision-pack"), CommandLine.arguments.indices.contains(index + 1) {
            guard let region = try NativeISORegionInstallation.loadWalkingCoverage(from: store, pagingGeometry: true) else {
                throw Failure.check("Requires an installed original region")
            }
            try checkCollisionPack(region, from: URL(fileURLWithPath: CommandLine.arguments[index + 1]), store: store.root)
            return
        }
        guard let region = try NativeISORegionInstallation.loadWalkingCoverage(from: store, pagingGeometry: paging), region.cells.count >= 3,
              let origin = region.cells.first?.center, let north = region.cells.max(by: { $0.center.y < $1.center.y })?.center,
              let south = region.cells.min(by: { $0.center.y < $1.center.y })?.center else {
            throw Failure.check("Requires reopened authentic original cells")
        }
        if CommandLine.arguments.contains("--stock-spawn-jump") {
            try checkStockSpawnJump(region)
            print("PASS original stock spawn takeoff and solid ceiling")
            return
        }
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else {
            throw Failure.check("Requires a working Metal device")
        }
        try checkRayCoverage(region)
        if paging {
            try require(region.models.isEmpty && region.dictionaryPages.isEmpty &&
                        Set(region.modelPages.keys) == Set(region.instances.map(\.modelID)),
                        "Paged walk retained eager models, staged owners, or omitted an original model")
        }
        let shader = try String(contentsOfFile: "ios/App/NativeRenderWareModel.metal", encoding: .utf8)
        let library = try device.makeLibrary(source: shader, options: nil)
        let pipelines = try NativeRenderWareModel.Pipelines(device: device, library: library, color: .bgra8Unorm)
        let cancelled = NativeISOExtraction.Cancellation()
        cancelled.cancel()
        do {
            _ = try NativeInstalledWorldGeometry(region: region, device: device, pipelines: pipelines,
                                                 streaming: true, cancellation: cancelled)
            throw Failure.check("Cancelled scene preparation admitted a Metal scene")
        } catch NativeISOExtraction.Failure.cancelled {}
        if CommandLine.arguments.contains("--cancel-only") {
            let scene = try NativeInstalledWorldGeometry(region: region, device: device, pipelines: pipelines,
                                                         streaming: true, deferInitialUpload: true)
            let far = simd_length_squared(north - origin) >= simd_length_squared(south - origin) ? north : south
            try require(simd_length_squared(far - origin) >= 96 * 96, "Requires a distant original cell")
            func waitForOrigin() throws {
                let deadline = Date().addingTimeInterval(45)
                while scene.preparing && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
                try require(!scene.preparing && scene.streamIssue == nil && scene.hasScene(near: origin, waterDrawnAtFocus: false),
                            "A superseded original upload lost or delayed the requested scene")
            }
            scene.stream(near: origin)
            try require(scene.preparing, "First original scene did not schedule its model upload")
            scene.stream(near: far)
            scene.stream(near: origin)
            try waitForOrigin()
            scene.stream(near: far)
            try require(scene.preparing, "Distant original scene did not schedule its model upload")
            scene.evictScene()
            scene.stream(near: origin)
            try waitForOrigin()
            _ = try EncodedFrame(geometry: scene, focus: origin, device: device, queue: queue).finish()
            print("PASS cancelled startup, superseded and evicted original uploads, then rendered the requested Metal scene")
            return
        }
        let scene = try NativeInstalledWorldGeometry(region: region, device: device, pipelines: pipelines, streaming: true)
        let footprints = try FootprintOracle(region)
        try footprints.checkBoundaries()
        var before = try Residency(geometry: scene, region: region)
        try require(before.placements == footprints.expected(at: origin, previous: []), "Starting GPU scene diverged from exhaustive original admission")
        try require(before.placements.count < region.instances.count + region.lodBySource.count, "All source placements were admitted at startup")
        let initial = try autoreleasepool { try EncodedFrame(geometry: scene, focus: origin, device: device, queue: queue).finish() }
        // Encode the original view before its owners retire, then submit it after
        // the residency transition to exercise command-buffer resource retention.
        if paging {
            // Detach the primary and final linked cell from the private view.
            // Both near and distant pages must retain the open generation.
            let primary = store.root.appendingPathComponent(NativeISORegionInstallation.receiptName)
            try FileManager.default.moveItem(at: primary, to: store.root.appendingPathComponent("detached-primary.zgta"))
            if let finalPack = region.sectorPacks?.last {
                let final = store.root.appendingPathComponent("walking-world-" + finalPack.digest + ".zgtapack")
                try FileManager.default.moveItem(at: final, to: store.root.appendingPathComponent("detached-final.zgtapack"))
            } else if let finalID = region.additionalReceiptIDs.last ?? region.adjacentReceiptID {
                let final = store.root.appendingPathComponent("walking-east-" + finalID + ".zgta")
                try FileManager.default.moveItem(at: final, to: store.root.appendingPathComponent("detached-final.zgta"))
            }
        }
        let deferred = try EncodedFrame(geometry: scene, focus: origin, device: device, queue: queue)
        let initialIndices = before.placements
        var totalAdded = 0, totalRetired = 0, hashes = Set<String>(), retiredOriginalRows = Set<Int>()
        for (index, focus) in [north,south,origin].enumerated() {
            scene.stream(near: focus)
            let deadline = Date().addingTimeInterval(45)
            while scene.preparing && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
            try require(!scene.preparing && scene.streamIssue == nil, "The real Metal residency swap failed")
            let next = try Residency(geometry: scene, region: region)
            try require(next.placements == footprints.expected(at: focus, previous: before.placements), "Traversed GPU scene diverged from exhaustive original admission")
            let change = try before.compare(with: next)
            totalAdded += change.added
            totalRetired += change.retired
            retiredOriginalRows.formUnion(initialIndices.subtracting(next.placements))
            let hash = try autoreleasepool { try EncodedFrame(geometry: scene, focus: focus, device: device, queue: queue).finish() }
            hashes.insert(hash)
            if index == 0 { try require(try deferred.finish() == initial, "Queued original frame lost GPU resources while streaming") }
            if index == 2 {
                try require(hash == initial, "Re-entry did not reproduce the same authored street pixels")
                try require(!next.placements.intersection(retiredOriginalRows).isEmpty, "No original placement retired and returned")
            }
            print("PASS GPU position " + String(index + 1) + ": " + String(next.placements.count) + " placements, " + String(next.models.count)
                  + " models, " + String(next.shared) + " shared texture references, " + String(change.added) + " admitted, " + String(change.retired) + " retired")
            before = next
        }
        try require(totalAdded > 0 && totalRetired > 0 && hashes.count >= 2, "The installed cells did not change the rendered original world")
        if CommandLine.arguments.contains("--require-lod") {
            try require(!region.lodBySource.isEmpty, "This original receipt contains no verified LOD links")
        }
        if !region.lodBySource.isEmpty {
            let shared = region.lodBySource.values.filter { region.models[$0.modelID] != nil || region.modelPages[$0.modelID] != nil }
            try require(shared.contains { $0.modelID == 3662 },
                        "Missing the original two-role mesh in the four-cell district")
            for asset in shared {
                try require(region.geometryIDs[asset.modelID] == asset.geometryID
                            && region.textureDictionaryIDs[asset.modelID] == asset.textureID,
                            "Near and far occurrences of a shared original model disagree on source identity")
            }
            let parents = orderedDetailParents(region)
            try require(scene.lodPlacementCount == parents.count + orderedStandaloneDetails(region).count,
                        "Shared far placement submitted more than once")
            let targets = parents.indices.filter { parents[$0].1.nearModelID == 5504 || parents[$0].1.nearModelID == 5472 }
            try require(!targets.isEmpty, "Missing the original linked LAe road and bridge")
            let westTarget = parents.indices.first { slot in
                let (child, asset) = parents[slot]
                let relative = asset.instance.position - region.instances[child].position
                return asset.source.sourcePath == "data/maps/la/law.ipl" && asset.modelID == 6082 &&
                    abs(relative.x) < 40 && abs(relative.y) < 40
            }
            for slot in targets + [westTarget].compactMap({ $0 }) {
                let (child, asset) = parents[slot]
                let proxy = region.instances.count + slot
                let focus = region.instances[child].position
                scene.stream(near: focus)
                let deadline = Date().addingTimeInterval(40)
                while scene.preparing && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
                try require(scene.residentIndices.isSuperset(of: [child,proxy]), "Near/far original pair not resident at its source origin")
                for (delta, expectNear) in [(Float(-2),true),(Float(2),false)] {
                    let frame = try EncodedFrame(geometry: scene, focus: focus, device: device, queue: queue, cameraHeight: asset.nearDistance + delta)
                    try require(frame.submitted.contains(child) == expectNear && frame.submitted.contains(proxy) != expectNear,
                                "Drawn near/proxy pair disagrees with original distance")
                    _ = try frame.finish()
                }
                guard let nearID = asset.nearModelID else { throw Failure.check("Missing detail child model") }
                print("PASS source-matched detail " + String(nearID) + " to proxy " + String(asset.modelID)
                      + " at " + String(asset.nearDistance) + " GTA units, actual near/far Metal submissions")
            }
            if let slot = parents.firstIndex(where: { $0.asset.source.originalSlot == 71 && $0.asset.modelID == 3662 }) {
                let parent = parents[slot], proxy = region.instances.count + slot
                let children = Set(region.sources.indices.filter { region.lodBySource[region.sources[$0]]?.source == parent.asset.source })
                let focus = region.instances[parent.child].position
                try require(children.count == 2, "Expected the two original project placements")
                scene.stream(near: focus)
                let deadline = Date().addingTimeInterval(40)
                while scene.preparing && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
                try require(scene.residentIndices.isSuperset(of: children.union([proxy])), "Shared detail group did not become resident")
                for (height, near) in [(Float(79), true), (Float(82), false)] {
                    let frame = try EncodedFrame(geometry: scene, focus: focus, device: device, queue: queue, cameraHeight: height)
                    try require(near ? frame.submitted.isSuperset(of: children) && !frame.submitted.contains(proxy)
                        : frame.submitted.isDisjoint(with: children) && frame.submitted.contains(proxy),
                        "Shared source proxy and near children overlapped or disappeared")
                    _ = try frame.finish()
                }
                print("PASS two original project placements switch to one textured shared Metal proxy")
            }
        }
        print("Original Metal pixel digests: " + hashes.sorted().joined(separator: " "))
        print("PASS actual district Metal retirement, in-flight source frame, dictionary reuse and original street re-entry")
    }
}
