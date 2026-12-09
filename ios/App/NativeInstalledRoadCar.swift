// SPDX-License-Identifier: AGPL-3.0-only
import Metal
import simd

/// One original road car. A legacy visual installation can draw the same
/// model while a fresh installation also supplies its physics and seat data.
final class NativeInstalledRoadCar {
    struct HeadlightSocket {
        let lens: Int
        let position: SIMD3<Float>
    }

    let source: NativeISOVehicleInstallation.Asset
    let physics: NativeGroundVehicle.Definition?
    let lightingSuspension: NativeRemoteSuspension.Configuration?
    let rig: NativeInstalledVehicleRig?
    let seats: [SIMD3<Float>]
    let doors: [SIMD3<Float>]
    let shotTyres: [NativeLocalShots.Tyre]
    let warning: String?
    let shotGeometry: NativeInstalledVehicleShotGeometry?
    let headlights: [HeadlightSocket]
    private(set) var shotMesh: NativeLocalShotMesh?
    private var requestedShotGeometry = false
    private static let shotPreparation = DispatchQueue(label: "com.zema.zgtasa.installed-vehicle-shot-mesh", qos: .utility)
    private let car: NativeRenderWareModel.Uploaded
    private let litCarTexture: MTLTexture?
    private let carDrawOrder: [Int]

    init(source: NativeISOVehicleInstallation.Asset, device: MTLDevice) throws {
        self.source = source
        let plan = source.plan
        shotGeometry = NativeInstalledVehicleShotGeometry(plan: plan)
        headlights = Self.headlightSockets(plan)
        let uploaded = try NativeRenderWareModel.Uploaded(plan: plan, device: device)
        car = uploaded
        litCarTexture = plan.textures.firstIndex { $0.lookupName == "vehiclelightson128" }.map { uploaded.textures[$0] }
        var opaque: [Int] = [], blended: [Int] = []
        for (i, draw) in plan.draws.enumerated() {
            let geometry = plan.geometries[plan.instances[draw.instance].geometry]
            if geometry.materials[geometry.parts[draw.part].material].usesBlending { blended.append(i) }
            else { opaque.append(i) }
        }
        carDrawOrder = opaque + blended
        var definition: NativeGroundVehicle.Definition?
        var modelRig: NativeInstalledVehicleRig?
        var seatPositions: [SIMD3<Float>] = [], hinges: [SIMD3<Float>] = []
        var tyres: [NativeLocalShots.Tyre] = []
        var issue: String?
        var lightingProbe: NativeRemoteSuspension.Configuration?
        if let inputs = source.physicsInputs {
            do {
                let model = try NativeRenderWareDFF.decode(inputs.dff)
                let row = try NativeOriginalCarPhysics.make(ide: inputs.ide, dff: inputs.dff, handling: inputs.handling,
                                                            decodedModel: model, modelID: source.modelID,
                                                            bicycleParameters: source.bicycleParameters,
                                                            boatParameters: source.boatParameters,
                                                            flightParameters: source.flightParameters,
                                                            modelOrigin: source.isPersonalReplacement ? .personalReplacement : .installed)
                lightingProbe = NativeRemoteSuspension.Configuration(row, lightingOnly: true)
                guard let vehicle = NativeGroundVehicle.Definition(row), let positions = row["seatPositions"] as? [SIMD3<Float>],
                      let doors = row["doorPositions"] as? [SIMD3<Float>] else {
                    throw NativeRenderWareModel.Failure.malformed("installed vehicle physics")
                }
                seatPositions = positions
                hinges = doors
                tyres = NativeLocalShots.carTyres(row)
                if let bike = vehicle.bikeConfiguration {
                    guard positions.count == 1 || (!bike.pedalled && positions.count == 2), doors.isEmpty else {
                        throw NativeRenderWareModel.Failure.malformed("installed two-wheel vehicle seats")
                    }
                    let table = bike.table
                    let restDrop = table.upper - (table.upper - table.lower) * (1 - 0.25 / table.springs)
                    let bicycle = NativeInstalledVehicleRig.Bicycle(
                        parameters: bike.parameters,
                        front: .init(at: [bike.front.at.x, bike.front.at.y, bike.front.at.z], radius: bike.front.radius),
                        rear: .init(at: [bike.rear.at.x, bike.rear.at.y, bike.rear.at.z], radius: bike.rear.radius),
                        restDrop: restDrop, minimumZ: Double(vehicle.bounds.minimum.z), pedalled: bike.pedalled)
                    modelRig = try NativeInstalledVehicleRig(model: model, plan: plan, modelID: source.modelID, bicycle: bicycle)
                    definition = vehicle
                } else if vehicle.configuration.kind == "boat" {
                    guard positions.count == 1, doors.isEmpty, vehicle.boatParameters != nil else {
                        throw NativeRenderWareModel.Failure.malformed("installed boat seat or buoyancy")
                    }
                    definition = vehicle
                } else if vehicle.configuration.kind == "trailer" {
                    guard positions.isEmpty, doors.isEmpty, vehicle.installedCoupling?.trailerAnchor != nil else {
                        throw NativeRenderWareModel.Failure.malformed("installed trailer hitch")
                    }
                    definition = vehicle
                    modelRig = try NativeInstalledVehicleRig(model: model, plan: plan, modelID: source.modelID)
                } else if vehicle.trainConfiguration != nil {
                    guard positions.count <= 1, positions.count == doors.count else {
                        throw NativeRenderWareModel.Failure.malformed("installed train seats")
                    }
                    definition = vehicle
                    modelRig = try NativeInstalledVehicleRig(model: model, plan: plan, modelID: source.modelID, train: true)
                } else {
                    let openCab = (vehicle.configuration.kind == "car" || (source.modelID == 539 && vehicle.flightParameters != nil)) && NativeInstalledCarRider.isOpenCab(seats: positions, doors: doors)
                    let quad = source.riderAnimationGroup == "quad" && positions.count == 2 && doors.isEmpty
                    let singleDoorCab = doors.count == 1 && ((vehicle.configuration.kind == "car" && (1...2).contains(positions.count)) ||
                        (vehicle.flightParameters != nil && positions.count == 1))
                    let aircraftCabin = vehicle.flightParameters != nil &&
                        NativeOriginalCarPhysics.cabinCapacity(modelID: source.modelID) == positions.count &&
                        (1...2).contains(doors.count)
                    let remote = NativeOriginalCarPhysics.isRemoteControlled(source.modelID) && positions.isEmpty && doors.isEmpty
                    guard remote || openCab || quad || singleDoorCab || aircraftCabin || ([2, 4].contains(positions.count) && positions.count == doors.count) else {
                        throw NativeRenderWareModel.Failure.malformed("installed car seats or doors")
                    }
                    definition = vehicle
                    let working = vehicle.installedCoupling?.working.flatMap { spec in
                        spec.frame.map { NativeInstalledVehicleRig.WorkingAttachment(frame: $0, lift: spec.lift ?? 0, turn: spec.turn ?? 0, tow: spec.tow) }
                    }
                    modelRig = try NativeInstalledVehicleRig(model: model, plan: plan, modelID: source.modelID,
                                                                aircraft: vehicle.configuration.kind == "plane",
                                                                helicopter: vehicle.configuration.kind == "heli",
                                                                rearSteerOnly: vehicle.configuration.table.flags & 32 != 0, working: working)
                }
            } catch {
                let feature = definition == nil ? "handling" : "wheel and door animation"
                issue = "\(source.modelName) \(feature) unavailable (\(error))."
            }
        } else { issue = "Reimport the ISO to enable original vehicle handling." }
        physics = definition
        lightingSuspension = lightingProbe
        seats = seatPositions
        doors = hinges
        shotTyres = tyres
        rig = modelRig
        warning = issue
    }

    private static func headlightSockets(_ plan: NativeRenderWareModel.Plan) -> [HeadlightSocket] {
        var bounds: [Int: (minimum: SIMD3<Float>, maximum: SIMD3<Float>)] = [:]
        for draw in plan.draws {
            let instance = plan.instances[draw.instance]
            if instance.frameName?.hasSuffix("_dam") == true { continue }
            let geometry = plan.geometries[instance.geometry]
            let part = geometry.parts[draw.part]
            guard let slot = NativeRenderWareVehicle.lightSlot(geometry.materials[part.material].source), slot < 2 else { continue }
            for index in part.indexStart..<(part.indexStart + part.indexCount) {
                let vertex = geometry.vertices[Int(geometry.indices[index])].position
                let transformed = instance.frameTransform * SIMD4(vertex, 1)
                let point = SIMD3(transformed.x, transformed.y, transformed.z)
                if let previous = bounds[slot] {
                    bounds[slot] = (simd_min(previous.minimum, point), simd_max(previous.maximum, point))
                } else {
                    bounds[slot] = (point, point)
                }
            }
        }
        return (0..<2).compactMap { lens in
            bounds[lens].map { .init(lens: lens, position: ($0.minimum + $0.maximum) * 0.5) }
        }
    }

    func rider(library: NativeSkeletalAnimationLibrary?) -> NativeRiderDefinitions.Definition? {
        guard let physics else { return nil }
        if let bike = physics.bikeConfiguration, let name = source.riderAnimationGroup {
            return NativeInstalledCarRider.twoWheeler(model: source.modelName, animationGroup: name, seats: seats,
                                                     pedalled: bike.pedalled, origin: bike.origin,
                                                     parameters: bike.parameters, library: library,
                                                     originalVehicleAnimationGroup:source.physicsInputs?.handling.animationGroup)
        }
        if source.riderAnimationGroup == "quad" {
            return NativeInstalledCarRider.twoWheeler(model: source.modelName, animationGroup: "quad", seats: seats,
                pedalled: false, origin: Double(source.bodyOrigin), parameters: [:], library: library,
                originalVehicleAnimationGroup:source.physicsInputs?.handling.animationGroup)
        }
        if physics.trainConfiguration != nil {
            return NativeInstalledCarRider.rail(model: source.modelName, seats: seats, origin: source.bodyOrigin,
                                                library: library)
        }
        let handling = source.physicsInputs?.handling
        guard var rider = NativeInstalledCarRider.definition(
            seats: seats, doors: doors, origin: source.bodyOrigin,
            modelFlags: physics.configuration.table.modelFlags, library: library, modelName: source.modelName,
            animationGroup: handling?.animationGroup, special: handling?.doorTiming?.flags ?? 0,
            afloat: physics.configuration.kind == "boat",
            aircraftCabin: physics.flightParameters != nil && NativeOriginalCarPhysics.cabinCapacity(modelID: source.modelID) != nil
        ) else { return nil }
        if let timing = handling?.doorTiming {
            rider.group?.getInTime = timing.getIn
            rider.group?.getOutTime = timing.getOut
            rider.group?.doorOpenOut = timing.openOut
            rider.group?.doorCloseIn = timing.closeIn
            rider.group?.doorOpenIn = timing.openIn
            rider.group?.doorCloseOut = timing.closeOut
            rider.group?.special = timing.flags
        }
        return rider
    }

    @discardableResult func encode(appearance: String, transform: simd_float4x4, matrix: simd_float4x4,
                           encoder: MTLRenderCommandEncoder, pipelines: NativeRenderWareModel.Pipelines, frame: NativeVehicleRig.Frame?,
                           scorched: Bool = false,
                           lighting: NativeWorldEnvironment.ModelLighting = .init(),
                           scene: NativeRenderWareModel.Environment = .init()) throws -> Bool {
        let paint = source.paint
        let colors = paint?.colors(code: appearance, model: source.modelID)
        var materialScene = scene
        // The original scorched entity path replaces ambient with 0.18 grey
        // and returns before directional/generated point-light additions.
        if scorched { materialScene.setHeadlights([]) }
        var submitted = false
        for i in carDrawOrder {
            let draw = car.plan.draws[i]
            let geometry = car.plan.geometries[car.plan.instances[draw.instance].geometry]
            let material = geometry.materials[geometry.parts[draw.part].material].source
            var state = NativeRenderWareModel.DrawOverrides()
            let pose = drawPose(instance: draw.instance, frame: frame)
            if !pose.visible { continue }
            state.transform = pose.transform
            state.ambient = lighting.ambient
            state.diffuse = lighting.diffuse
            state.ambientColor = lighting.ambientColor
            state.lightDirection = lighting.direction
            state.extraLights = lighting.extraLights
            let alpha = Float(material.color.w) / 255
            if material.textureName?.lowercased() == "vehiclelights128" {
                // Lamp material RGB identifies the lens. The unlit dictionary
                // texture already carries the authored lens colour.
                state.materialColorOverride = SIMD4(1, 1, 1, alpha)
                if let light = NativeRenderWareVehicle.lightSlot(material), let frame, frame.litLenses & (1 << light) != 0,
                   let litCarTexture {
                    state.textureOverride = litCarTexture
                    state.ignoreVertexColor = true
                    state.ambient = 1
                    state.diffuse = 0
                    state.ambientColor = SIMD3(repeating: 1)
                    state.extraLights = []
                }
            } else if let paint, let colors, let slot = NativeRenderWareVehicle.paintSlot(material.color),
                      let rgb = paint.encodedColor(slot: slot, colors: colors) {
                state.materialColorOverride = SIMD4(rgb, alpha)
            }
            if scorched {
                state.ambient = 0.18
                state.diffuse = 0
                state.ambientColor = SIMD3(repeating: 1)
                state.extraLights = []
            }
            try car.encode(drawIndex: i, encoder: encoder, pipelines: pipelines, viewProjection: matrix,
                           modelTransform: transform, overrides: state, environment: materialScene)
            submitted = true
        }
        return submitted
    }

    func drawPose(instance: Int, frame: NativeVehicleRig.Frame?) -> (transform: simd_float4x4, visible: Bool) {
        if let frame, let pose = rig?.pose(instance: instance, frame: frame) { return pose }
        return (matrix_identity_float4x4, car.plan.instances[instance].frameName?.hasSuffix("_dam") != true)
    }

    /// Called by the drawing thread once a targetable original was submitted.
    /// Keep geometry preparation off initial world installation and the render loop.
    func shotMeshForDraw() -> NativeLocalShotMesh? {
        if !requestedShotGeometry {
            requestedShotGeometry = true
            Self.shotPreparation.async { [weak self] in
                guard let self else { return }
                let prepared = NativeInstalledVehicleShotGeometry.makeMesh(plan: self.source.plan)
                DispatchQueue.main.async { [weak self] in self?.shotMesh = prepared }
            }
        }
        return shotMesh
    }
}

/// Local hit geometry for an installed vehicle's actual DFF draws. Rigid mesh
/// vertices are shared across replicated wheel instances. Only pose matrices
/// and the bounds covering visible instances change between submitted frames.
struct NativeInstalledVehicleShotGeometry {
    typealias V = SIMD3<Double>
    struct Frame {
        let matrices: [simd_double4x4]
        let visible: [Bool]
        let low: V, high: V
    }
    private struct Instance {
        let transform: simd_float4x4
        let center: V
        let extent: V
    }
    private let instances: [Instance]

    init?(plan: NativeRenderWareModel.Plan) {
        guard !plan.draws.isEmpty else { return nil }
        var groups: [(low: V, high: V)] = []
        for geometry in plan.geometries {
            guard !geometry.vertices.isEmpty else { return nil }
            var low = V(repeating: .infinity), high = V(repeating: -.infinity)
            for vertex in geometry.vertices {
                let point = V(vertex.position)
                guard NativeLocalShots.finite(point) else { return nil }
                low = simd_min(low, point); high = simd_max(high, point)
            }
            groups.append((low, high))
        }
        var instances: [Instance] = []
        for item in plan.instances {
            guard groups.indices.contains(item.geometry) else { return nil }
            let group = groups[item.geometry]
            instances.append(Instance(transform: item.frameTransform,
                center: (group.high + group.low) * 0.5, extent: (group.high - group.low) * 0.5))
        }
        self.instances = instances
    }

    static func makeMesh(plan: NativeRenderWareModel.Plan) -> NativeLocalShotMesh? {
        var vertices: [SIMD3<Float>] = [], indices: [UInt32] = [], starts: [Int] = []
        for geometry in plan.geometries {
            guard !geometry.vertices.isEmpty, geometry.vertices.count < 1_000_000 - vertices.count,
                  geometry.indices.count < 3_000_000 - indices.count else { return nil }
            let base = UInt32(vertices.count)
            starts.append(indices.count)
            vertices.append(contentsOf: geometry.vertices.map(\.position))
            for index in geometry.indices {
                guard Int(index) < geometry.vertices.count else { return nil }
                indices.append(base + index)
            }
        }
        var surfaces: [NativeLocalShotMesh.Surface] = []
        for draw in plan.draws {
            guard plan.instances.indices.contains(draw.instance) else { return nil }
            let index = plan.instances[draw.instance].geometry
            guard plan.geometries.indices.contains(index) else { return nil }
            let geometry = plan.geometries[index]
            guard geometry.parts.indices.contains(draw.part) else { return nil }
            let part = geometry.parts[draw.part]
            guard geometry.materials.indices.contains(part.material), part.indexStart >= 0, part.indexCount > 0,
                  part.indexCount <= geometry.indices.count, part.indexStart <= geometry.indices.count - part.indexCount else { return nil }
            let material = geometry.materials[part.material]
            let alpha = material.modulatesMaterial ? Double(material.source.color.w) / 255 : 1
            surfaces.append(.init(node: draw.instance, start: starts[index] + part.indexStart,
                count: part.indexCount, side: 2, transparent: material.usesBlending, opacity: alpha, additive: false))
        }
        return NativeLocalShotMesh(positions: vertices, indices: indices, surfaces: surfaces)
    }

    func frame(pose: (Int) -> (transform: simd_float4x4, visible: Bool)) -> Frame? {
        var matrices: [simd_double4x4] = [], visible: [Bool] = []
        var low = V(repeating: .infinity), high = V(repeating: -.infinity)
        matrices.reserveCapacity(instances.count); visible.reserveCapacity(instances.count)
        for (i, instance) in instances.enumerated() {
            let state = pose(i), transform = state.transform * instance.transform
            let m = simd_double4x4(columns: (SIMD4<Double>(transform[0]), SIMD4<Double>(transform[1]),
                                              SIMD4<Double>(transform[2]), SIMD4<Double>(transform[3])))
            matrices.append(m); visible.append(state.visible)
            guard state.visible else { continue }
            let center = m * SIMD4(instance.center, 1)
            let c = V(center.x, center.y, center.z)
            let d = abs(m[0]) * instance.extent.x + abs(m[1]) * instance.extent.y + abs(m[2]) * instance.extent.z
            let radius = V(d.x, d.y, d.z)
            guard NativeLocalShots.finite(c), NativeLocalShots.finite(radius) else { return nil }
            low = simd_min(low, c - radius); high = simd_max(high, c + radius)
        }
        guard NativeLocalShots.finite(low), NativeLocalShots.finite(high) else { return nil }
        return Frame(matrices: matrices, visible: visible, low: low, high: high)
    }
}
