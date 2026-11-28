// SPDX-License-Identifier: AGPL-3.0-only
import Metal
import simd

/// One original road car. A legacy visual installation can draw the same
/// model while a fresh installation also supplies its physics and seat data.
final class NativeInstalledRoadCar {
    let source: NativeISOVehicleInstallation.Asset
    let physics: NativeGroundVehicle.Definition?
    let rig: NativeInstalledVehicleRig?
    let seats: [SIMD3<Float>]
    let doors: [SIMD3<Float>]
    let warning: String?
    private let car: NativeRenderWareModel.Uploaded
    private let litCarTexture: MTLTexture?
    private let carDrawOrder: [Int]

    init(source: NativeISOVehicleInstallation.Asset, device: MTLDevice) throws {
        self.source = source
        let plan = source.plan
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
        var issue: String?
        if let inputs = source.physicsInputs {
            do {
                let model = try NativeRenderWareDFF.decode(inputs.dff)
                let row = try NativeOriginalCarPhysics.make(ide: inputs.ide, dff: inputs.dff, handling: inputs.handling,
                                                            decodedModel: model, modelID: source.modelID,
                                                            bicycleParameters: source.bicycleParameters,
                                                            boatParameters: source.boatParameters,
                                                            flightParameters: source.flightParameters)
                guard let vehicle = NativeGroundVehicle.Definition(row), let positions = row["seatPositions"] as? [SIMD3<Float>],
                      let doors = row["doorPositions"] as? [SIMD3<Float>] else {
                    throw NativeRenderWareModel.Failure.malformed("installed vehicle physics")
                }
                seatPositions = positions
                hinges = doors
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
        seats = seatPositions
        doors = hinges
        rig = modelRig
        warning = issue
    }

    func rider(library: NativeSkeletalAnimationLibrary?) -> NativeRiderDefinitions.Definition? {
        guard let physics else { return nil }
        if let bike = physics.bikeConfiguration, let name = source.riderAnimationGroup {
            return NativeInstalledCarRider.twoWheeler(model: source.modelName, animationGroup: name, seats: seats,
                                                     pedalled: bike.pedalled, origin: bike.origin,
                                                     parameters: bike.parameters, library: library)
        }
        if source.riderAnimationGroup == "quad" {
            return NativeInstalledCarRider.twoWheeler(model: source.modelName, animationGroup: "quad", seats: seats,
                pedalled: false, origin: Double(source.bodyOrigin), parameters: [:], library: library)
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
                           encoder: MTLRenderCommandEncoder, pipelines: NativeRenderWareModel.Pipelines, frame: NativeVehicleRig.Frame?) throws -> Bool {
        let paint = source.paint
        let colors = paint?.colors(code: appearance, model: source.modelID)
        var submitted = false
        for i in carDrawOrder {
            let draw = car.plan.draws[i]
            let geometry = car.plan.geometries[car.plan.instances[draw.instance].geometry]
            let material = geometry.materials[geometry.parts[draw.part].material].source
            var state = NativeRenderWareModel.DrawOverrides()
            if let frame, let pose = rig?.pose(instance: draw.instance, frame: frame) {
                if !pose.visible { continue }
                state.transform = pose.transform
            } else if car.plan.instances[draw.instance].frameName?.hasSuffix("_dam") == true {
                continue
            }
            let alpha = Float(material.color.w) / 255
            if material.textureName?.lowercased() == "vehiclelights128" {
                // Lamp material RGB identifies the lens. The unlit dictionary
                // texture already carries the authored lens colour.
                state.materialColorOverride = SIMD4(1, 1, 1, alpha)
                if let light = NativeRenderWareVehicle.lightSlot(material), let frame, frame.litLenses & (1 << light) != 0,
                   let litCarTexture {
                    state.textureOverride = litCarTexture
                    state.ignoreVertexColor = true
                }
            } else if let paint, let colors, let slot = NativeRenderWareVehicle.paintSlot(material.color),
                      let rgb = paint.encodedColor(slot: slot, colors: colors) {
                state.materialColorOverride = SIMD4(rgb, alpha)
            }
            try car.encode(drawIndex: i, encoder: encoder, pipelines: pipelines, viewProjection: matrix,
                           modelTransform: transform, overrides: state)
            submitted = true
        }
        return submitted
    }

}
