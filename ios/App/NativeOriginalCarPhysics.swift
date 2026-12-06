// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import simd

/// Assemble a vehicle solver from the installed PC files. The game uses
/// Z-up model space; the wheel solver and its rigid-body shapes use Y-up body space.
enum NativeOriginalCarPhysics {
    enum ModelOrigin: Equatable { case installed, personalReplacement }
    enum Failure: Error { case vehicleIDE, invalidHandling, missingFrame(String), collision, dimensions }

    private typealias Point = SIMD3<Double>
    private typealias Row = [String: Any]
    private static func vector(_ point: Point) -> [Double] { [point.x, point.y, point.z] }
    private static func body(_ point: Point, origin: Double) -> [Double] { [point.x, origin + point.z, -point.y] }

    static func isRemoteControlled(_ modelID: Int) -> Bool {
        [441, 464, 465, 501, 564, 594].contains(modelID)
    }

    static func carriageModel(for locomotive: Int) -> Int? {
        switch locomotive {
        case 537: 569
        case 538: 570
        default: nil
        }
    }

    // Passenger capacity follows the multiplayer vehicle model. The original
    // aircraft clumps carry the first row locator and physical entrance pivots.
    static func cabinCapacity(modelID: Int) -> Int? {
        switch modelID {
        case 460: 4
        case 511: 6
        case 519: 8
        case 553, 577: 9
        default: nil
        }
    }

    private struct Descriptor {
        let name: String
        let sourceClass: String
        let handling: String
        let diameters: SIMD2<Double>
        let forkAngle: Double?
        let pedalled: Bool
    }

    private static func descriptor(in data: Data, modelID: Int, twoWheels: Bool, boat: Bool, aircraft: Bool) throws -> Descriptor {
        guard (1...2_097_152).contains(data.count), let text = String(data: data, encoding: .ascii) else { throw Failure.vehicleIDE }
        var result: Descriptor?, inCars = false
        for line in text.split(whereSeparator: \.isNewline) {
            let line = line.prefix(while: { $0 != "#" }).trimmingCharacters(in: .whitespaces)
            if line.lowercased() == "cars" { inCars = true; continue }
            if line.lowercased() == "end" { inCars = false; continue }
            guard inCars else { continue }
            // The PC Dodo record separates model from TXD with tabs only.
            let f = line.split { $0 == "," || $0.isWhitespace }.map { $0.lowercased() }
            guard f.first == String(modelID) else { continue }
            let types = boat ? ["boat"] : aircraft ? ["plane", "heli"] : twoWheels ? ["bmx", "bike"] : ["car", "mtruck", "quad", "train", "trailer"]
            // The Skimmer has contact points on its floats and omits the
            // wheel section of vehicles.ide. Other aircraft still require it.
            let floats = modelID == 460 && aircraft && f.count == 11 && f[3] == "plane"
            guard result == nil, f.count >= (boat || floats ? 11 : 15), types.contains(f[3]),
                  !f[1].isEmpty, f[1].utf8.count <= 24, !f[4].isEmpty, f[4].utf8.count <= 32 else { throw Failure.vehicleIDE }
            var diameters = SIMD2<Double>.zero
            if floats {
                diameters = SIMD2(repeating: 0.7)
            } else if !boat {
                guard let front = Double(f[12]), let rear = Double(f[13]),
                      (0.05...8).contains(front), (0.05...8).contains(rear) else { throw Failure.vehicleIDE }
                diameters = SIMD2(front, rear)
            }
            let pedalled = f[3] == "bmx"
            var forkAngle: Double?
            if twoWheels {
                guard !pedalled || f[7] == "bicycle" else { throw Failure.vehicleIDE }
                guard let angle = Double(f[11]), (-75...75).contains(angle) else { throw Failure.vehicleIDE }
                forkAngle = angle
            }
            result = Descriptor(name: f[1], sourceClass: f[3], handling: f[4], diameters: diameters, forkAngle: forkAngle, pedalled: pedalled)
        }
        guard let result else { throw Failure.vehicleIDE }
        return result
    }

    static func make(ide: Data, dff: Data, handling: NativeOriginalVehicleHandling, decodedModel: NativeRenderWareDFF? = nil,
                     modelID: Int = 411, bicycleParameters: [String: Double]? = nil,
                     boatParameters: [String: Any]? = nil, flightParameters: [String: Any]? = nil,
                     modelOrigin: ModelOrigin = .installed) throws -> [String: Any] {
        let aircraft = flightParameters != nil, boat = boatParameters != nil && !aircraft
        let vehicle = try descriptor(in: ide, modelID: modelID, twoWheels: bicycleParameters != nil, boat: boat, aircraft: aircraft)
        let train = vehicle.sourceClass == "train"
        let wheelDiameter = vehicle.diameters
        guard handling.row.split(separator: " ").first?.lowercased() == vehicle.handling else { throw Failure.invalidHandling }
        var table = handling.values
        table["model"] = modelID
        func number(_ key: String) throws -> Double {
            guard let value = table[key] as? Double, value.isFinite else { throw Failure.invalidHandling }
            return value
        }
        let mass = try number("mass"), inertia = try number("turnMass"), springs = try number("springs")
        let upper = try number("upper"), lower = try number("lower")
        // Boats have no suspension contacts. Some original boat rows deliberately
        // use equal or reversed upper/lower values in their water handling.
        guard mass > 0, inertia > 0, boat || (springs > 0 && upper > lower), let flags = table["modelFlags"] as? Int else { throw Failure.invalidHandling }
        let model = try decodedModel ?? NativeRenderWareDFF.decode(dff)
        let embedded = try NativeRenderWareCollision.embedded(inDFF: dff)
        guard embedded.count == 1, embedded[0].models.count == 1, let col = embedded[0].models.first,
              !col.spheres.isEmpty || !col.boxes.isEmpty else { throw Failure.collision }
        // The PC RC Cam stores a headerless COLL inside its own DFF plugin.
        // The verified archive entry supplies the identity for that asset.
        let embeddedRCCam = modelID == 594 && vehicle.name == "rccam" &&
            embedded[0].headerlessLegacy && col.name == nil
        // A personal replacement is bound to the vehicle by its verified mod
        // record. The embedded COL stays subject to the same shape validation.
        let matchesVehicle = col.name?.lowercased() == vehicle.name + "_col"
        let namedReplacement = modelOrigin == .personalReplacement && col.name?.isEmpty == false
        guard embeddedRCCam || matchesVehicle || namedReplacement else { throw Failure.collision }
        let extent = try model.visibleClumpBounds(replicatingRoadWheels: true)
        let lo = Point(extent.minimum), hi = Point(extent.maximum)
        let origin = -lo.z
        guard origin.isFinite, abs(origin) <= 100 else { throw Failure.dimensions }

        func frame(_ name: String) throws -> Point {
            let frames = model.frames.filter { $0.name?.lowercased() == name }
            guard frames.count == 1, let value = frames.first?.worldTransform.columns.3 else { throw Failure.missingFrame(name) }
            return Point(Double(value.x), Double(value.y), Double(value.z))
        }
        var wheels: [Row] = []
        if bicycleParameters == nil && !boat && !train {
            var wheelFrames = aircraft
                ? [("wheel_lf_dummy", true, true), ("wheel_lb_dummy", false, true),
                   ("wheel_rf_dummy", true, false), ("wheel_rb_dummy", false, false)]
                : [("wheel_rf_dummy", true, false), ("wheel_lf_dummy", true, true),
                   ("wheel_lb_dummy", false, true), ("wheel_rb_dummy", false, false)]
            if !aircraft {
                let names = Set(model.frames.compactMap { $0.name?.lowercased() })
                for (name, left) in [("wheel_lm_dummy", true), ("wheel_rm_dummy", false)] where names.contains(name) {
                    wheelFrames.append((name, false, left))
                }
            }
            for (name, frontHub, left) in wheelFrames {
                let point = try frame(name)
                // On a semi-trailer even the forward pair is behind the body's origin.
                let front = frontHub && (vehicle.sourceClass != "trailer" || point.y > 0)
                let wheel: Row = ["centre": body(point, origin: origin), "radius": (frontHub ? wheelDiameter.x : wheelDiameter.y) / 2,
                                  "front": front, "left": left]
                wheels.append(wheel)
                if !aircraft && !frontHub && flags & 0x2000_0000 != 0 { wheels.append(wheel) }
            }
        }
        let frontHub: Point? = boat || train ? nil : try frame(bicycleParameters == nil ? "wheel_lf_dummy" : "wheel_front")
        let restClearance = frontHub.map { hub in
            let loadedCompression = (upper - lower) * (1 - 0.25 / springs)
            return loadedCompression + wheelDiameter.x / 2 - hub.z - upper
        }
        // The axle-clearance flag lifts low hull spheres relative to the loaded
        // suspension. Keep the source primitives separately for exit/blast queries.
        let minimumSphereBottom = restClearance.map { 0.25 - $0 }
        var rawSpheres: [Row] = [], rawBoxes: [Row] = [], chassis: [Row] = []
        var hullLow = Point(repeating: .infinity), hullHigh = Point(repeating: -.infinity)
        func shape(_ piece: UInt8?) -> Row {
            ["piece": Int(piece ?? 0), "friction": min(0.8, 450 / mass), "restitution": 0.05,
             "collisionGroups": 0x4ffef, "solverGroups": 0xfdff_ffff]
        }
        for s in col.spheres {
            var point = Point(s.center), radius = Double(s.radius)
            guard radius > 0 else { throw Failure.collision }
            rawSpheres.append(["center": vector(point), "radius": radius, "piece": Int(s.surface.flags ?? 0), "material": Int(s.surface.material)])
            hullLow = simd_min(hullLow, point - Point(repeating: radius))
            hullHigh = simd_max(hullHigh, point + Point(repeating: radius))
            if flags & 0x4000_0000 != 0, let minimumSphereBottom, point.z - radius < minimumSphereBottom {
                if radius > 0.4 { radius = max(0.4, point.z - minimumSphereBottom) }
                point.z = minimumSphereBottom + radius
            }
            var row = shape(s.surface.flags)
            row["kind"] = "sphere"; row["centre"] = body(point, origin: origin); row["radius"] = radius
            chassis.append(row)
        }
        for box in col.boxes {
            let low = Point(box.minimum), high = Point(box.maximum), half = (high - low) / 2
            guard half.x > 0, half.y > 0, half.z > 0 else { throw Failure.collision }
            rawBoxes.append(["min": vector(low), "max": vector(high), "piece": Int(box.surface.flags ?? 0), "material": Int(box.surface.material)])
            hullLow = simd_min(hullLow, low); hullHigh = simd_max(hullHigh, high)
            var row = shape(box.surface.flags)
            row["kind"] = "box"; row["centre"] = body((high + low) / 2, origin: origin); row["halfExtents"] = [half.x, half.z, half.y]
            chassis.append(row)
        }
        let bounds: Row = ["box": ["min": vector(hullLow), "max": vector(hullHigh)], "maxX": max(abs(hullLow.x), abs(hullHigh.x)),
                           "minY": hullLow.y, "maxZ": hullHigh.z]
        let sourceCollision: Row = ["spheres": rawSpheres, "boxes": rawBoxes,
                                    "box": ["min": vector(Point(col.bounds.minimum)), "max": vector(Point(col.bounds.maximum))]]
        var row: Row = ["id": modelID, "model": vehicle.name, "solverSupported": true,
                        "width": hi.x-lo.x, "height": hi.z-lo.z, "length": hi.y-lo.y, "origin": origin, "table": table,
                        "visualBounds": ["min": [lo.x,lo.z,-hi.y], "max": [hi.x,hi.z,-lo.y]], "bounds": bounds,
                        "wheels": wheels, "chassis": chassis, "collision": sourceCollision]
        if !train && !boat && bicycleParameters == nil {
            let centre = try Point(number("comX"), number("comY"), number("comZ"))
            row["massProperties"] = ["mass": mass, "centre": body(centre, origin: origin), "principalInertia": [inertia,inertia,inertia]] as Row
        }
        let frameNames = Set(model.frames.compactMap { $0.name?.lowercased() })
        if ["car", "mtruck", "quad", "trailer"].contains(vehicle.sourceClass) {
            let trailer = vehicle.sourceClass == "trailer"
            let targets: [Int]
            switch modelID {
            case 403, 514, 515, 591: targets = [435, 450, 584, 591]
            case 485, 583, 606, 607: targets = [606, 607, 608]
            case 531: targets = [610]
            case 552: targets = [611]
            default: targets = []
            }
            var coupling: Row = ["id": modelID, "kind": trailer ? "trailer" : "car", "origin": origin,
                                 "minimum": vector(hullLow), "maximum": vector(hullHigh),
                                 "frontAnchor": [0.0, 0.5, 0.5 - hullHigh.y], "targets": targets]
            if modelID == 525, frameNames.isSuperset(of: ["misc_a", "misc_b"]) {
                coupling["working"] = ["tow": true, "available": true, "frame": "misc_a"] as Row
            }
            if trailer {
                coupling["trailerAnchor"] = try body(frame("hookup"), origin: origin)
            }
            if modelID == 531 {
                coupling["rearAnchor"] = [0.0, 0.5, 0.6 - hullLow.y]
            } else if !targets.isEmpty {
                let rearFrame = modelID == 591 ? "misc_b" : "misc_a"
                if frameNames.contains(rearFrame) { coupling["rearAnchor"] = try body(frame(rearFrame), origin: origin) }
            }
            row["coupling"] = coupling
            if trailer {
                row["kind"] = "trailer"
                row["type"] = "trailer"
                row["seatPositions"] = [SIMD3<Float>]()
                row["doorPositions"] = [SIMD3<Float>]()
                return row
            }
        }
        if train {
            row["kind"] = "train"
            row["carriages"] = carriageModel(for: modelID).map { Array(repeating: $0, count: 3) } ?? []
            var seats: [SIMD3<Float>] = [], doors: [SIMD3<Float>] = []
            if [449, 537, 538].contains(modelID) {
                var seat = try frame("ped_frontseat")
                seat.x = -abs(seat.x)
                let door = try frame("door_lf_dummy")
                guard seat.x < 0, door.x < 0 else { throw Failure.missingFrame("left rail cab seat or door") }
                row["driverEye"] = vector(seat)
                seats.append(SIMD3<Float>(seat))
                doors.append(SIMD3<Float>(door))
            }
            row["seatPositions"] = seats
            row["doorPositions"] = doors
            return row
        }
        var seat = try frame("ped_frontseat")
        if let boatParameters { row["boat"] = boatParameters }
        if boat {
            row["kind"] = "boat"
            row["type"] = "boat"
            row["driverEye"] = vector(seat)
            row["seatPositions"] = [SIMD3<Float>(seat)]
            row["doorPositions"] = [SIMD3<Float>]()
            return row
        }
        if var parameters = bicycleParameters, let forkAngle = vehicle.forkAngle, let frontHub {
            let rearHub = try frame("wheel_rear")
            guard frontHub.y > rearHub.y else { throw Failure.dimensions }
            parameters["forkAngle"] = forkAngle
            let hubs: [String: Row] = [
                "front": ["at": vector(frontHub), "radius": wheelDiameter.x / 2],
                "rear": ["at": vector(rearHub), "radius": wheelDiameter.y / 2],
            ]
            row["kind"] = "bike"
            row["type"] = vehicle.pedalled ? "bicycle" : "bike"
            row["bike"] = parameters
            row["hubs"] = hubs
            row["pedalled"] = vehicle.pedalled
            row["driverEye"] = vector(seat)
            var seats = [SIMD3<Float>(seat)]
            if !vehicle.pedalled && model.frames.contains(where: { $0.name?.lowercased() == "ped_backseat" }) {
                seats.append(SIMD3<Float>(try frame("ped_backseat")))
            }
            row["seatPositions"] = seats
            row["doorPositions"] = [SIMD3<Float>]()
            return row
        }
        var seats: [SIMD3<Float>], doors: [SIMD3<Float>]
        let remoteControl = isRemoteControlled(modelID)
        let openCab = (vehicle.sourceClass == "car" || (aircraft && modelID == 539)) && !remoteControl &&
            frameNames.isDisjoint(with: ["door_lf_dummy", "door_rf_dummy", "door_lr_dummy", "door_rr_dummy", "ped_backseat"])
        let singleCockpit = aircraft && abs(seat.x) < 0.15 && frameNames.contains("door_lf_dummy") &&
            frameNames.isDisjoint(with: ["door_rf_dummy", "door_lr_dummy", "door_rr_dummy", "ped_backseat"])
        if remoteControl {
            // RC vehicles have a camera locator but no seats or boarding hinges.
            seats = []
            doors = []
        } else if vehicle.sourceClass == "quad" {
            let rear = try frame("ped_backseat")
            guard abs(seat.x) < 0.15, abs(rear.x) < 0.15, seat.y > rear.y else {
                throw Failure.missingFrame("quad saddle positions")
            }
            seats = [SIMD3<Float>(seat), SIMD3<Float>(rear)]
            doors = []
        } else if aircraft, let capacity = cabinCapacity(modelID: modelID) {
            let left = try frame("door_lf_dummy")
            guard abs(seat.x) >= 0.15, left.x < 0 else { throw Failure.missingFrame("aircraft cabin entrance") }
            seat.x = -abs(seat.x)
            doors = [SIMD3<Float>(left)]
            if frameNames.contains("door_rf_dummy") {
                let right = try frame("door_rf_dummy")
                guard right.x > 0 else { throw Failure.missingFrame("right aircraft entrance") }
                doors.append(SIMD3<Float>(right))
            }
            seats = (0..<capacity).map { index in
                SIMD3(Float(index.isMultiple(of: 2) ? seat.x : -seat.x),
                      Float(seat.y - 0.9 * Double(index / 2)), Float(seat.z))
            }
        } else if singleCockpit || modelID == 432 || modelID == 583 {
            if abs(seat.x) >= 0.15 { seat.x = -abs(seat.x) }
            seats = [SIMD3<Float>(seat)]
            doors = [SIMD3<Float>(try frame("door_lf_dummy"))]
        } else if openCab {
            if abs(seat.x) < 0.15 {
                seats = [SIMD3<Float>(seat)]
            } else {
                // The Caddy and BF Injection mirror one off-centre front seat locator.
                seat.x = -abs(seat.x)
                seats = [SIMD3<Float>(seat), SIMD3<Float>(Point(-seat.x, seat.y, seat.z))]
            }
            doors = []
        } else {
            if abs(seat.x) >= 0.15 { seat.x = -abs(seat.x) }
            let passenger = Point(-seat.x, seat.y, seat.z)
            let doorLeft = try frame("door_lf_dummy")
            guard seat.x < 0, doorLeft.x < 0 else { throw Failure.missingFrame("left cab seat or door") }
            seats = [SIMD3<Float>(seat), SIMD3<Float>(passenger)]
            doors = [SIMD3<Float>(doorLeft)]
            let singleDoorModel = modelID == 406 || modelID == 532
            if !singleDoorModel || frameNames.contains("door_rf_dummy") {
                let doorRight = try frame("door_rf_dummy")
                guard doorRight.x > 0 else { throw Failure.missingFrame("right cab door") }
                doors.append(SIMD3<Float>(doorRight))
            }
            if doors.count == 2 && frameNames.contains("door_lr_dummy") && frameNames.contains("door_rr_dummy") && frameNames.contains("ped_backseat") {
                var back = try frame("ped_backseat")
                back.x = -abs(back.x)
                let left = try frame("door_lr_dummy"), right = try frame("door_rr_dummy")
                guard back.x < 0, left.x < 0, right.x > 0 else { throw Failure.missingFrame("rear seats or doors") }
                seats += [SIMD3<Float>(back), SIMD3<Float>(Point(-back.x, back.y, back.z))]
                doors += [SIMD3<Float>(left), SIMD3<Float>(right)]
            }
        }
        if [406, 443, 486, 530].contains(modelID), frameNames.contains("misc_a") {
            let pivot = try frame("misc_a")
            var working: Row = ["frame": "misc_a", "available": true, "pivot": body(pivot, origin: origin)]
            if modelID == 530 {
                working["lift"] = 0.0006
                working["up"] = 10.0
                working["down"] = 20.0
                working["plates"] = [[0.0, 1.58, -0.56, 0.4, 0.54, 0.04], [0.0, 1.04, -0.095, 0.4, 0.04, 0.465]]
            } else {
                working["turn"] = modelID == 443 ? -0.0001 : 0.0002
            }
            // Moving collision components carry the original vehicle's moving-part surface material.
            let materials = col.spheres.map { $0.surface.material } + col.boxes.map { $0.surface.material }
            working["movingShapes"] = materials.indices.compactMap { i -> Row? in
                guard materials[i] == 65, let at = chassis[i]["centre"] as? [Double] else { return nil }
                return ["index": i, "at": at]
            }
            var coupling = row["coupling"] as? Row
            coupling?["working"] = working
            row["coupling"] = coupling
        }
        let fourWheelRoad = vehicle.sourceClass == "quad" || vehicle.sourceClass == "mtruck"
        row["kind"] = fourWheelRoad ? "car" : vehicle.sourceClass
        switch vehicle.sourceClass {
        case "heli": row["type"] = "helicopter"
        case "mtruck": row["type"] = "car"
        default: row["type"] = vehicle.sourceClass
        }
        if let flightParameters { row["flying"] = flightParameters }
        row["driverEye"] = vector(seat)
        row["frontSeats"] = Array(seats.prefix(2))
        row["frontDoors"] = Array(doors.prefix(2))
        row["seatPositions"] = seats
        row["doorPositions"] = doors
        return row
    }
}
