// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import simd

/// Uses the tester's own ISO and its extracted GTA3 IMG. The output directory
/// is temporary and contains only the catalogue prepared during this run.
@main enum OriginalVehicleCatalogueSmoke {
    static func checkModelOverrides(_ installed: NativeISOVehicleInstallation.Installed, archive: NativeISOArchiveModel,
                                    cancellation: NativeISOExtraction.Cancellation) throws {
        let stock = installed.resident[411]!
        let donor = try archive.sourcePair(modelName: "cheetah", textureName: "cheetah", cancellation: cancellation)
        let mod = try stock.replacingModel(donor.dff, dictionary: donor.txd)!
        let source = mod.physicsInputs!
        precondition(mod.isPersonalReplacement && !stock.isPersonalReplacement && mod.modelID == stock.modelID && mod.modelName == stock.modelName)
        precondition(source.dff == donor.dff && source.dff != stock.physicsInputs!.dff)
        let mass = source.handling.values["mass"] as? Double
        precondition(source.ide == stock.physicsInputs!.ide && mass != nil && mass == stock.physicsInputs!.handling.values["mass"] as? Double)
        let dff = try NativeRenderWareDFF.decode(source.dff)
        do {
            _ = try NativeOriginalCarPhysics.make(ide: source.ide, dff: source.dff, handling: source.handling,
                                                  decodedModel: dff, modelID: mod.modelID)
            fatalError("Original vehicle inputs accepted a different collision identity")
        } catch NativeOriginalCarPhysics.Failure.collision {}
        let physical = try NativeOriginalCarPhysics.make(ide: source.ide, dff: source.dff, handling: source.handling,
                                                         decodedModel: dff, modelID: mod.modelID, modelOrigin: .personalReplacement)
        let rig = try NativeInstalledVehicleRig(model: dff, plan: mod.plan, modelID: mod.modelID)
        precondition(rig.rig.document.joints.wheels.count == 4 && (physical["seatPositions"] as? [SIMD3<Float>])?.count == 2)
        precondition(mod.plan.geometries.map(\.indices) != stock.plan.geometries.map(\.indices))

        let page = installed.pages[400]!
        let landstalker = try page.load()
        let dffOnly = try landstalker.replacingModel(landstalker.physicsInputs!.dff, dictionary: nil)!
        precondition(dffOnly.plan.textures == landstalker.plan.textures && dffOnly.modelID == 400)
        do {
            _ = try stock.replacingModel(Data([0]), dictionary: donor.txd)
            fatalError("A malformed replacement vehicle was accepted")
        } catch NativeRenderWareDFF.Failure.malformed {}
        print("PASS alternate original vehicle mesh, stock handling and replacement rig; paged DFF-only original texture dependencies")

        let dinghy = try installed.resident[473] ?? installed.pages[473]!.load()
        let squalo = try archive.sourcePair(modelName: "squalo", textureName: "squalo", cancellation: cancellation)
        let boat = try dinghy.replacingModel(squalo.dff, dictionary: squalo.txd)!
        let boatSource = boat.physicsInputs!
        let boatModel = try NativeRenderWareDFF.decode(boatSource.dff)
        let hull = try NativeOriginalCarPhysics.make(ide: boatSource.ide, dff: boatSource.dff, handling: boatSource.handling,
            decodedModel: boatModel, modelID: boat.modelID, boatParameters: boat.boatParameters, modelOrigin: .personalReplacement)
        precondition(boat.isPersonalReplacement && boat.modelID == 473 && boatSource.dff == squalo.dff)
        precondition(boat.plan.geometries.map(\.indices) != dinghy.plan.geometries.map(\.indices))
        precondition(hull["kind"] as? String == "boat" && (hull["wheels"] as? [[String: Any]])?.isEmpty == true)
        let seat = boatModel.frames.first { $0.name == "ped_frontseat" }!.worldTransform.columns.3
        precondition(hull["seatPositions"] as? [SIMD3<Float>] == [SIMD3(seat.x, seat.y, seat.z)])
        precondition((hull["boat"] as? [String: Any])?["moveRes"] as? [Double] == dinghy.boatParameters!["moveRes"] as? [Double])
        print("PASS original replacement boat hull, driver seat and buoyancy handling")

        var fields = source.handling.row.split(separator: " ").map(String.init)
        fields[13] = "45"
        fields[31] = "0"
        fields[35] = "99"
        let handling = try NativeOriginalVehicleHandling.personalBaseRows(Data(fields.joined(separator: " ").utf8))
        let tuned = mod.applyingHandling(handling[mod.handlingIdentifier.lowercased()]!)!
        let tunedSource = tuned.physicsInputs!
        let tunedPhysics = try NativeOriginalCarPhysics.make(ide: tunedSource.ide, dff: tunedSource.dff, handling: tunedSource.handling,
            decodedModel: dff, modelID: tuned.modelID, modelOrigin: .personalReplacement)
        let tunedTable = tunedPhysics["table"] as! [String: Any]
        precondition(tunedTable["acceleration"] as? Double == 45 && mass == tunedTable["mass"] as? Double)
        precondition(physical["seatPositions"] as? [SIMD3<Float>] == tunedPhysics["seatPositions"] as? [SIMD3<Float>])
        precondition(tunedSource.handling.animationGroup == source.handling.animationGroup &&
                     tunedSource.handling.values["modelFlags"] as? Int == source.handling.values["modelFlags"] as? Int)
        precondition(stock.physicsInputs!.handling.values["acceleration"] as? Double != 45)
        print("PASS handled vehicle pack changes solver parameters with original animation binding and immutable stock source")
    }

    static func checkTextureOverrides(_ installed: NativeISOVehicleInstallation.Installed) throws {
        func swatch(_ source: NativeRenderWareTXD.Texture, rgb: [UInt8]) -> NativeRenderWareTXD.Texture {
            let pixel = rgb + [255]
            let mip = NativeRenderWareTXD.MipLevel(width: 1, height: 1, encodedByteCount: 4,
                                                   rgba8: Data(pixel), containsTransparentPixels: false)
            return .init(name: source.name, maskName: "", filterAddressing: source.filterAddressing,
                         rasterFormat: 0x500, d3dFormat: 21, depth: 32, nativeFlags: 1, mipLevels: [mip])
        }
        for id in [411, 400] {
            let stock = try installed.resident[id] ?? installed.pages[id]!.load()
            let names = stock.plan.textures
            let shared = names.first { stock.sharedTextureNames.contains($0.lookupName) }!
            let dedicated = names.first { !stock.sharedTextureNames.contains($0.lookupName) }!
            let paint = swatch(dedicated, rgb: [255, 16, 215])
            let wrongDictionary = swatch(shared, rgb: [1, 2, 3])
            let own = [dedicated.lookupName: paint, shared.lookupName: wrongDictionary]
            let ownOnly = stock.replacingTextures(own: own, shared: [:], maximumTextureBytes: Int.max)!
            precondition(ownOnly.plan.textures.first { $0.lookupName == shared.lookupName } == shared)
            precondition(stock.replacingTextures(own: [:], shared: [dedicated.lookupName: paint], maximumTextureBytes: Int.max) == nil)
            precondition(stock.replacingTextures(own: own, shared: [:], maximumTextureBytes: 0) == nil)
            let commonPaint = swatch(shared, rgb: [8, 198, 229])
            let modified = stock.replacingTextures(own: own, shared: [shared.lookupName: commonPaint], maximumTextureBytes: Int.max)!
            precondition(modified.plan.textures.first { $0.lookupName == dedicated.lookupName }?.mipLevels == paint.mipLevels)
            precondition(modified.plan.textures.first { $0.lookupName == shared.lookupName }?.mipLevels == commonPaint.mipLevels)
            precondition(modified.plan.geometries.map(\.indices) == stock.plan.geometries.map(\.indices))
            precondition(modified.plan.instances.map(\.frameTransform) == stock.plan.instances.map(\.frameTransform))
            precondition(modified.bodyOrigin == stock.bodyOrigin && modified.physicsInputs?.dff == stock.physicsInputs?.dff)
        }
        print("PASS original resident and paged vehicles use their matching TXD layers without changing mesh, pivots or physics inputs")
    }

    static func checkOpenVehicles(_ installed: NativeISOVehicleInstallation.Installed,
                                  clips: NativeSkeletalAnimationLibrary? = nil) throws {
        for id in [424, 457, 552, 583] {
            let car = try installed.resident[id] ?? installed.pages[id]!.load()
            let input = car.physicsInputs!
            let model = try NativeRenderWareDFF.decode(input.dff)
            let physics = try NativeOriginalCarPhysics.make(ide: input.ide, dff: input.dff, handling: input.handling,
                                                            decodedModel: model, modelID: id)
            let assembly = try NativeInstalledVehicleRig(model: model, plan: car.plan, modelID: id)
            if id == 424 || id == 457 {
                let seats = physics["seatPositions"] as! [SIMD3<Float>], doors = physics["doorPositions"] as! [SIMD3<Float>]
                let marker = model.frames.first { $0.name == "ped_frontseat" }!.worldTransform.columns.3
                precondition(seats == [SIMD3(-abs(marker.x), marker.y, marker.z), SIMD3(abs(marker.x), marker.y, marker.z)])
                precondition(NativeInstalledCarRider.isOpenCab(seats: seats, doors: doors))
                if let clips {
                    let rider = NativeInstalledCarRider.definition(seats: seats, doors: doors, origin: car.bodyOrigin,
                        modelFlags: input.handling.values["modelFlags"] as! Int, library: clips, modelName: car.modelName,
                        animationGroup: input.handling.animationGroup)!
                    precondition(rider.seats.map(\.side) == [-1, 1])
                    precondition(rider.seats.allSatisfy { !$0.opens && $0.door == nil && !$0.rear })
                    precondition(rider.configuration(seat: 1).passenger)
                    precondition(rider.group!.getIn.count == 2 && rider.group!.getOut.count == 2)
                }
            } else if id == 552 {
                precondition(model.frames.filter { $0.name == "windscreen_dummy" }.count == 2)
                var state = NativeVehicleRig.State()
                for (level, good, broken) in [(0, true, false), (1, false, true), (2, false, false)] {
                    var input = NativeVehicleRig.Input()
                    input.looks = Array(repeating: 0, count: 11)
                    input.looks[8] = level
                    let frame = assembly.rig.pose(input, state: &state, delta: 1.0 / 60.0)
                    for (node, visible) in [("windscreen_ok", good), ("windscreen_dam", broken)] {
                        let draws = car.plan.instances.indices.filter { car.plan.instances[$0].frameName == node }
                        precondition(!draws.isEmpty && draws.allSatisfy { assembly.pose(instance: $0, frame: frame)?.visible == visible })
                    }
                }
            } else {
                let engines = model.frames.filter { $0.name == "engine" }
                let point = engines.last!.worldTransform.columns.3
                let locator = assembly.rig.document.frames!.filter { $0.name == "engine" }
                precondition(engines.count == 2 && engines[0].worldTransform.columns.3 != point)
                precondition(locator.count == 1 && Array(locator[0].matrix[12...14]) == [Double(point.x), Double(point.y), Double(point.z)])
            }
            print("Verified original", car.modelName, "seats and drawable joints")
        }
    }
    static func checkRadioControlledVehicles(_ installed: NativeISOVehicleInstallation.Installed) throws {
        for (id, kind) in [(441, "car"), (464, "plane"), (465, "heli"), (501, "heli"), (564, "car"), (594, "car")] {
            let asset = try installed.resident[id] ?? installed.pages[id]!.load()
            let raw = asset.physicsInputs!
            let model = try NativeRenderWareDFF.decode(raw.dff)
            let row = try NativeOriginalCarPhysics.make(ide: raw.ide, dff: raw.dff, handling: raw.handling,
                decodedModel: model, modelID: id, flightParameters: asset.flightParameters)
            precondition(row["kind"] as? String == kind && !asset.plan.draws.isEmpty)
            precondition((row["seatPositions"] as! [SIMD3<Float>]).isEmpty && (row["doorPositions"] as! [SIMD3<Float>]).isEmpty)
            precondition((row["wheels"] as! [[String: Any]]).count == 4)
            let binding = try NativeInstalledVehicleRig(model: model, plan: asset.plan, modelID: id, aircraft: kind == "plane", helicopter: kind == "heli")
            precondition(binding.rig.document.joints.wheels.count == (kind == "car" ? 4 : 0))
            if id == 594 {
                let plugins = try NativeRenderWareCollision.embedded(inDFF: raw.dff)
                precondition(plugins.count == 1 && plugins[0].headerlessLegacy && plugins[0].models[0].spheres.count == 5)
                precondition((row["chassis"] as! [[String: Any]]).count == 5)
            }
        }
    }

    static func checkBoats(_ installed: NativeISOVehicleInstallation.Installed) throws {
        for id in [430, 446, 452, 453, 454, 472, 473, 484, 493, 595] {
            let car = try installed.resident[id] ?? installed.pages[id]!.load()
            let source = car.physicsInputs!
            let row = try NativeOriginalCarPhysics.make(ide: source.ide, dff: source.dff, handling: source.handling,
                                                        modelID: id, boatParameters: car.boatParameters)
            let table = row["table"] as! [String: Any]
            precondition(row["kind"] as? String == "boat" && (row["wheels"] as! [[String: Any]]).isEmpty)
            precondition((row["seatPositions"] as! [SIMD3<Float>]).count == 1)
            for key in ["upper", "lower", "springs"] {
                precondition((table[key] as! Double) == (source.handling.values[key] as! Double))
            }
            precondition((row["boat"] as? [String: Any])?["moveRes"] as? [Double] == car.boatParameters!["moveRes"] as? [Double])
        }
    }
    static func checkLandingGear(_ installed: NativeISOVehicleInstallation.Installed) throws {
        for (id, count) in [(476, 2), (519, 3), (520, 4), (553, 2), (577, 3), (592, 3)] {
            let asset = try installed.resident[id] ?? installed.pages[id]!.load()
            let model = try NativeRenderWareDFF.decode(asset.physicsInputs!.dff)
            let binding = try NativeInstalledVehicleRig(model: model, plan: asset.plan, modelID: id, aircraft: true)
            let rig = binding.rig, joints = rig.document.joints.gear
            precondition(joints.count == count)
            var input = NativeVehicleRig.Input(), state = NativeVehicleRig.State()
            let down = rig.pose(input, state: &state, delta: 0)
            input.gearUp = true
            for _ in 0..<10 { _ = rig.pose(input, state: &state, delta: 0.1) }
            let raised = rig.pose(input, state: &state, delta: 0)
            for joint in joints {
                let distance = (0..<3).map { simd_length(down.matrices[joint.node][$0] - raised.matrices[joint.node][$0]) }.max()!
                precondition(distance > 0.1)
                precondition(asset.plan.instances.contains { $0.frameName == joint.frame })
            }
            guard id == 520 else { continue }
            precondition(rig.document.joints.nozzles.count == 2)
            for joint in rig.document.joints.nozzles {
                let name = rig.document.nodes[joint.node].name
                let indices = asset.plan.instances.indices.filter { asset.plan.instances[$0].frameName == name }
                precondition(indices.count == 2)
                let authored = indices.filter { model.frames[model.atomics[asset.plan.instances[$0].sourceAtomic].frame].name == name }
                precondition(authored.count == 1)
                let other = indices.first { $0 != authored[0] }!
                input.nozzle = 0
                let start = rig.pose(input, state: &state, delta: 0)
                input.nozzle = 5000
                let end = rig.pose(input, state: &state, delta: 0)
                for index in indices {
                    let a = binding.pose(instance: index, frame: start)!.transform
                    let b = binding.pose(instance: index, frame: end)!.transform
                    let change = simd_length(a.columns.1 - b.columns.1)
                    precondition(index == other ? change < 0.00001 : change > 1)
                }
            }
        }
    }

    static func checkAircraftCabins(_ installed: NativeISOVehicleInstallation.Installed) throws {
        for (id, capacity, entrances) in [(460, 4, 2), (511, 6, 2), (519, 8, 1), (539, 1, 0), (553, 9, 1), (577, 9, 2)] {
            let asset = try installed.resident[id] ?? installed.pages[id]!.load()
            let raw = asset.physicsInputs!
            let row = try NativeOriginalCarPhysics.make(ide: raw.ide, dff: raw.dff, handling: raw.handling,
                modelID: id, boatParameters: asset.boatParameters, flightParameters: asset.flightParameters)
            let seats = row["seatPositions"] as! [SIMD3<Float>], doors = row["doorPositions"] as! [SIMD3<Float>]
            precondition(seats.count == capacity && doors.count == entrances)
            precondition(row["kind"] as? String == "plane" && row["flying"] != nil)
            if capacity > 1 {
                for (index, seat) in seats.enumerated() {
                    precondition(abs(seat.x - (index.isMultiple(of: 2) ? seats[0].x : -seats[0].x)) < 0.00001)
                    precondition(abs(seat.y - (seats[0].y - 0.9 * Float(index / 2))) < 0.00001)
                }
            }
            if id == 460 || id == 539 {
                let model = try NativeRenderWareDFF.decode(raw.dff)
                let assembly = try NativeInstalledVehicleRig(model: model, plan: asset.plan, modelID: id, aircraft: true)
                precondition(assembly.rig.document.joints.wheels.isEmpty)
                precondition((row["wheels"] as! [[String: Any]]).count == 4 && (row["boat"] != nil) == (id == 460))
            }
        }
    }

    static func checkCockpits(_ installed: NativeISOVehicleInstallation.Installed) throws {
        for id in [425, 476, 512, 513, 520, 577, 592] {
            let asset = try installed.resident[id] ?? installed.pages[id]!.load()
            let raw = asset.physicsInputs!
            let model = try NativeRenderWareDFF.decode(raw.dff)
            let profile = try NativeOriginalCarPhysics.make(ide: raw.ide, dff: raw.dff, handling: raw.handling,
                decodedModel: model, modelID: id, flightParameters: asset.flightParameters)
            if [425, 476, 512, 513, 520].contains(id) {
                let seats = profile["seatPositions"] as! [SIMD3<Float>], doors = profile["doorPositions"] as! [SIMD3<Float>]
                let marker = model.frames.first { $0.name == "ped_frontseat" }!.worldTransform.columns.3
                precondition(seats == [SIMD3(marker.x, marker.y, marker.z)] && doors.count == 1)
            }
            let binding = try NativeInstalledVehicleRig(model: model, plan: asset.plan, modelID: id, aircraft: id != 425, helicopter: id == 425)
            let rotors = Set(binding.rig.document.joints.rotors.map(\.name))
            let expected = id == 425 ? ["static_rotor","static_rotor2","moving_rotor","moving_rotor2"] :
                [476,512,513].contains(id) ? ["static_prop","moving_prop"] : []
            precondition(rotors == Set(expected))
            print("Verified original cockpit and propulsion joints", id, asset.modelName)
        }
    }
    static func main() throws {
        let args = CommandLine.arguments.dropFirst().map { URL(fileURLWithPath: $0) }
        precondition(args.count == 3, "Supply the original ISO, its GTA3 IMG and a scratch directory.")
        let scratch = args[2].appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: scratch) }
        let archive = try NativeISOArchiveModel(archive: args[1])
        let cancellation = NativeISOExtraction.Cancellation()
        guard let catalogue = try NativeISOVehicleInstallation.stageCatalog(from: args[0], archive: archive, into: scratch, cancellation: cancellation) else {
            fatalError("Missing original vehicle catalogue.")
        }
        let url = scratch.appendingPathComponent(NativeISOVehicleInstallation.catalogStagedName)
        let size = try catalogue.validatedSize()
        let roundTrip = try JSONDecoder().decode(NativeISOVehicleInstallation.Catalog.self, from: JSONEncoder().encode(catalogue))
        let decodedSize = try roundTrip.validatedSize()
        precondition(decodedSize == size)
        precondition(Set(roundTrip.cars.map(\.modelID)) == Set(400...611))
        precondition(roundTrip.displayNames == catalogue.displayNames && roundTrip.displayNames?[400] == "Landstalker")
        let input = try FileHandle(forReadingFrom: url)
        let fileSize = try input.seekToEnd()
        precondition(fileSize == UInt64(size))
        try input.seek(toOffset: 0)
        let receipt = try NativeISOModelInstallation.ReceiptFile(file: input, length: Int64(size))
        let installed = try NativeISOVehicleInstallation.restoreCatalog(roundTrip, from: input, receipt: receipt, verifyAllSources: true, cancellation: cancellation)
        precondition(installed.resident.count == 18 && installed.pages.count == 194)
        try checkTextureOverrides(installed)
        try checkModelOverrides(installed, archive: archive, cancellation: cancellation)
        let originalSUV = try installed.pages[400]?.load()
        precondition(originalSUV?.displayName == "Landstalker" && installed.resident[411]?.displayName == roundTrip.displayNames?[411])
        try checkOpenVehicles(installed)
        try checkBoats(installed)
        try checkRadioControlledVehicles(installed)
        try checkCockpits(installed)
        try checkAircraftCabins(installed)
        try checkLandingGear(installed)
        let position = try input.offset()
        precondition(position == fileSize)
        try input.close()

        guard let towTruck = try installed.pages[525]?.load(), let source = towTruck.physicsInputs else {
            fatalError("Missing original tow truck.")
        }
        let model = try NativeRenderWareDFF.decode(source.dff)
        let profile = try NativeOriginalCarPhysics.make(ide: source.ide, dff: source.dff, handling: source.handling,
                                                       decodedModel: model, modelID: 525)
        guard let coupling = profile["coupling"] as? [String: Any],
              let working = coupling["working"] as? [String: Any], working["tow"] as? Bool == true,
              let boomName = working["frame"] as? String else { fatalError("Missing tow controls.") }
        let assembly = try NativeInstalledVehicleRig(model: model, plan: towTruck.plan, modelID: 525,
                                                     working: .init(frame: boomName, lift: 0, turn: 0, tow: true))
        let rig = assembly.rig
        guard let parts = rig.document.joints.working?.parts,
              let boom = parts.first(where: { $0.role == "misc_a" }),
              let hook = parts.first(where: { $0.role == "misc_b" }) else { fatalError("Incomplete tow bar.") }
        precondition(rig.document.nodes[hook.node].parent == boom.node)
        var state = NativeVehicleRig.State()
        let rest = rig.pose(.init(), state: &state, delta: 0)
        var control = NativeVehicleRig.Input()
        control.work = 2500
        let lowered = rig.pose(control, state: &state, delta: 0)
        let hookRest = rest.matrices[hook.node], hookLow = lowered.matrices[hook.node]
        precondition(abs(hookRest.columns.3.z - hookLow.columns.3.z) > 0.1)
        // The second hinge counter-rotates. Its world-space axes keep their
        // rest directions even while its pivot follows the moving boom.
        precondition((0..<3).allSatisfy { simd_distance(hookRest[$0], hookLow[$0]) < 0.0001 })
        for part in [boom, hook] {
            let expected = lowered.matrices[part.node] * simd_inverse(rest.matrices[part.node])
            precondition(towTruck.plan.instances.indices.contains { index in
                guard let pose = assembly.pose(instance: index, frame: lowered), pose.visible else { return false }
                return (0..<4).allSatisfy { simd_distance(SIMD4<Double>(pose.transform[$0]), expected[$0]) < 0.0001 }
            })
        }

        guard let forklift = try installed.pages[530]?.load(), let original = forklift.physicsInputs?.dff,
              var index = roundTrip.cars.first(where: { $0.modelID == 530 }) else {
            fatalError("The original forklift is missing from the installation.")
        }
        let rawFloor = try NativeRenderWareVehicle.bodyOrigin(model: NativeRenderWareDFF.decode(original),
                                                               replicatingRoadWheels: false)
        precondition(index.bodyOriginVersion == 2 && abs(rawFloor - 0.608612) < 0.00001)
        precondition(abs(forklift.bodyOrigin - 0.639424) < 0.00001)
        index.bodyOrigin = rawFloor
        func mustReject(_ entry: NativeISOVehicleInstallation.CarIndex) throws {
            do {
                try entry.verifyBodyOrigin(forklift.bodyOrigin, dff: original)
                fatalError("A mismatched original vehicle origin was accepted.")
            } catch let NativeISOExtraction.Failure.invalid(reason) {
                precondition(reason.contains("Mismatched original vehicle origin"))
            }
        }
        try mustReject(index)
        index.bodyOriginVersion = nil
        try index.verifyBodyOrigin(forklift.bodyOrigin, dff: original)
        index.bodyOrigin = rawFloor + 0.1
        try mustReject(index)

        for (id, expectedFloor): (Int, Float) in [(527, 0.7044622), (556, 1.201783), (557, 1.201783)] {
            guard let car = try installed.pages[id]?.load(), let input = car.physicsInputs else {
                fatalError("Missing original road model with an offset wheel template.")
            }
            let model = try NativeRenderWareDFF.decode(input.dff)
            guard let wheel = car.plan.instances.first(where: { $0.frameName == "wheel" }),
                  let hub = model.frames.first(where: { $0.name == "wheel_rf_dummy" }) else {
                fatalError("Missing assembled wheel or hub.")
            }
            precondition(abs(car.bodyOrigin - expectedFloor) < 0.00001)
            precondition(simd_length(wheel.frameTransform.columns.3 - hub.worldTransform.columns.3) < 0.00001)
        }

        for (id, contacts) in [(435, 6), (450, 6), (584, 6), (591, 6), (606, 4), (607, 4), (608, 4), (610, 4), (611, 4)] {
            guard let asset = try installed.pages[id]?.load(), let input = asset.physicsInputs else {
                fatalError("Missing original trailer.")
            }
            let row = try NativeOriginalCarPhysics.make(ide: input.ide, dff: input.dff, handling: input.handling, modelID: id)
            let coupling = row["coupling"] as? [String: Any]
            precondition(row["kind"] as? String == "trailer" && row["driverEye"] == nil)
            precondition((row["seatPositions"] as? [SIMD3<Float>])?.isEmpty == true)
            precondition((row["wheels"] as? [[String: Any]])?.count == contacts)
            precondition((coupling?["trailerAnchor"] as? [Double])?.count == 3)
        }

        var failures: [(Int, String)] = []
        var converted = 0, textured = 0, handling = 0
        for (id, page) in installed.pages.sorted(by: { $0.key < $1.key }) {
            autoreleasepool {
                do {
                    let asset = try page.load()
                    precondition(asset.modelID == id && asset.modelName == page.descriptor.model && !asset.plan.draws.isEmpty)
                    converted += 1
                    if !asset.plan.textures.isEmpty, !asset.plan.diagnostics.contains(where: {
                        if case .missingTexture = $0 { return true }
                        return false
                    }) { textured += 1 }
                    if let source = asset.physicsInputs, (try? NativeOriginalCarPhysics.make(ide: source.ide, dff: source.dff,
                            handling: source.handling, modelID: id, bicycleParameters: asset.bicycleParameters,
                            boatParameters: asset.boatParameters, flightParameters: asset.flightParameters)) != nil {
                        handling += 1
                    }
                } catch { failures.append((id, String(describing: error))) }
            }
        }
        for (id, failure) in failures { print("Conversion unavailable", id, failure) }
        print("Verified original catalog bytes", size, "resident", installed.resident.count, "paged", installed.pages.count,
              "convertible", converted, "fully textured", textured, "additional native physics configurations", handling)
        for id in [400, 401, 402, 518] {
            guard let page = installed.pages[id] else { fatalError("Missing expected original road model.") }
            let asset = try page.load()
            let names = Set(asset.plan.instances.compactMap(\.frameName))
            precondition(names.isSuperset(of: ["door_lf_ok", "door_lf_dam", "door_rf_ok", "door_rf_dam"]))
            precondition(asset.plan.textures.contains { $0.lookupName == "vehiclelightson128" })
        }
        for id in [406, 444, 471, 556, 557, 573] {
            guard let asset = try installed.pages[id]?.load(), let inputs = asset.physicsInputs else {
                fatalError("Missing heavy truck or quad in the original catalog")
            }
            let model = try NativeRenderWareDFF.decode(inputs.dff)
            let rig = try NativeInstalledVehicleRig(model: model, plan: asset.plan, modelID: id)
            precondition(rig.rig.document.joints.wheels.count == 4)
            if id == 471 { precondition(asset.riderAnimationGroup == "quad" && asset.bicycleParameters == nil) }
        }
        for id in [403, 406, 443, 486, 530, 532] {
            let asset = try installed.resident[id] ?? installed.pages[id]!.load()
            let input = asset.physicsInputs!
            let model = try NativeRenderWareDFF.decode(input.dff)
            let row = try NativeOriginalCarPhysics.make(ide: input.ide, dff: input.dff, handling: input.handling,
                decodedModel: model, modelID: id)
            let working = (row["coupling"] as? [String: Any])?["working"] as? [String: Any]
            let attachment = working.flatMap { data in
                (data["frame"] as? String).map { NativeInstalledVehicleRig.WorkingAttachment(frame: $0,
                    lift: data["lift"] as? Double ?? 0, turn: data["turn"] as? Double ?? 0) }
            }
            let rearSteering = (input.handling.values["flags"] as? Int ?? 0) & 32 != 0
            let rig = try NativeInstalledVehicleRig(model: model, plan: asset.plan, modelID: id,
                rearSteerOnly: rearSteering, working: attachment).rig
            precondition(rig.document.joints.rearSteerOnly == [486, 530, 532].contains(id))
            precondition(rig.document.joints.wheels.count == ([403, 443, 532].contains(id) ? 6 : 4))
            precondition((rig.document.joints.working != nil) == [406, 443, 486, 530].contains(id))
        }
        precondition(failures.isEmpty && textured == 194 && handling >= 130)

        guard let helicopter = try installed.pages[487]?.load(), let inputs = helicopter.physicsInputs,
              let flight = helicopter.flightParameters else {
            fatalError("Original Maverick is missing its helicopter handling.")
        }
        let heliModel = try NativeRenderWareDFF.decode(inputs.dff)
        let heli = try NativeOriginalCarPhysics.make(ide: inputs.ide, dff: inputs.dff, handling: inputs.handling,
            decodedModel: heliModel, modelID: 487, flightParameters: flight)
        precondition(heli["kind"] as? String == "heli" && heli["type"] as? String == "helicopter")
        precondition((flight["thrust"] as? Double) == 0.6)
        let bind = try NativeInstalledVehicleRig(model: heliModel, plan: helicopter.plan, modelID: 487, helicopter: true)
        var stoppedState = NativeVehicleRig.State()
        var movingState = NativeVehicleRig.State()
        let stopped = bind.rig.pose(.init(), state: &stoppedState, delta: 0.02)
        let moving = bind.rig.pose(.init(rotor: 0.18), state: &movingState, delta: 0.02)
        let nodes = bind.rig.document.nodes
        guard let rotor = nodes.firstIndex(where: { $0.name == "static_rotor" }) else { fatalError("Original rotor frame missing.") }
        precondition(stopped.visible[rotor] && moving.visible[rotor])
        precondition(simd_distance(stopped.matrices[rotor].columns.0, moving.matrices[rotor].columns.0) > 0.01)
        precondition(simd_distance(stopped.matrices[rotor].columns.3, moving.matrices[rotor].columns.3) < 0.0001)
        print("Verified original Maverick struts, cockpit seat data and moving rotor about its authored pivot")

        for (id, wheelCount) in [(449, 8), (537, 12), (538, 8), (569, 12), (570, 8), (590, 8)] {
            guard let stock = try installed.pages[id]?.load(), let inputs = stock.physicsInputs else {
                fatalError("Original rail stock \(id) is missing.")
            }
            let original = try NativeRenderWareDFF.decode(inputs.dff)
            let row = try NativeOriginalCarPhysics.make(ide: inputs.ide, dff: inputs.dff, handling: inputs.handling,
                                                      decodedModel: original, modelID: id)
            let rig = try NativeInstalledVehicleRig(model: original, plan: stock.plan, modelID: id, train: true).rig
            precondition(row["kind"] as? String == "train" && rig.document.joints.wheels.count == wheelCount)
            precondition((row["seatPositions"] as? [SIMD3<Float>])?.count == (id < 569 ? 1 : 0))
            precondition(stock.plan.instances.contains { $0.frameName == "bogie_rear" })
            let expectedCarriages = id == 537 ? [569, 569, 569] : id == 538 ? [570, 570, 570] : []
            precondition(row["carriages"] as? [Int] == expectedCarriages)
        }
        print("Verified six original rail models, both bogies, their wheel pivots, cab seats and consist data")

        // Published installs can open without reading every vehicle again.
        // The requested page must still authenticate both parts before decoding.
        let update = try FileHandle(forUpdating: url)
        defer { try? update.close() }
        let reopened = try NativeISOVehicleInstallation.restoreCatalog(roundTrip, from: update, receipt: receipt, verifyAllSources: false, cancellation: cancellation)
        let verifiedFirst = try reopened.pages[400]?.load()
        precondition(verifiedFirst?.modelID == 400)
        try update.seek(toOffset: UInt64(roundTrip.common.reduce(0) { $0 + $1.bytes }))
        try update.write(contentsOf: Data([0xff]))
        do {
            _ = try reopened.pages[400]?.load()
            fatalError("Demand-loaded original vehicle accepted changed bytes.")
        } catch let NativeISOExtraction.Failure.invalid(reason) {
            precondition(reason.contains("checksum mismatch"))
        }
        print("Verified published vehicle page rejects changed bytes before decoding")
    }
}
