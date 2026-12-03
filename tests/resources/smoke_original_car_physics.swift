// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import CryptoKit
import simd

@main
enum OriginalCarPhysicsTest {
    typealias Row = [String: Any]
    typealias V = SIMD3<Double>
    struct Failure: Error, CustomStringConvertible { let description: String; init(_ description: String) { self.description = description } }

    static func compare(_ actual: Any?, to expected: Any, path: String, error: inout Double) throws {
        if let value = expected as? Row {
            guard let actual = actual as? Row else { throw Failure("missing \(path)") }
            for (key, target) in value where key != "width" || !path.hasPrefix("wheels") {
                try compare(actual[key], to: target, path: path + "." + key, error: &error)
            }
        } else if let value = expected as? [Any] {
            guard let actual = actual as? [Any], actual.count == value.count else { throw Failure("count \(path)") }
            for index in value.indices { try compare(actual[index], to: value[index], path: "\(path)[\(index)]", error: &error) }
        } else if let number = expected as? NSNumber {
            guard let measured = actual as? NSNumber else { throw Failure("missing \(path)") }
            let delta = abs(number.doubleValue - measured.doubleValue)
            guard delta < max(0.000002, abs(number.doubleValue) * 0.0000001) else {
                throw Failure("\(path): actual \(measured), reference \(number), delta \(delta)")
            }
            error = max(delta, error)
        } else if let value = expected as? String, actual as? String != value { throw Failure("value \(path)") }
    }

    static func configuration(_ row: Row) -> NativeVehicleDynamics.Configuration {
        let wheels = (row["wheels"] as! [Row]).map { wheel -> NativeVehicleDynamics.WheelSpecification in
            let c = wheel["centre"] as! [Double]
            return .init(centre: .init(c[0], c[1], c[2]), radius: wheel["radius"] as! Double,
                         front: wheel["front"] as! Bool, left: wheel["left"] as! Bool)
        }
        return .init(table: .init(model: 411, values: row["table"] as! Row), origin: row["origin"] as! Double, wheels: wheels)
    }

    #if INSTALLED_CAR_RAPIER
    static func checkRapier(generated: Row, original: Row, road: NativeRenderWareCollision.Model) throws {
        let origin = SIMD3<Float>(2046, -1613, 12) // Authored exterior LAe.ipl slot 64.
        let a = NativeGroundVehicle()!, b = NativeGroundVehicle()!
        let worlds = [a, b]
        let owners = try worlds.map { try NativeRenderWareCollisionWorld(world: $0.world) }
        var starts: [SIMD3<Float>] = []
        for (index, ground) in worlds.enumerated() {
            _ = try owners[index].insert(.init(id: 64, model: road, transform: .init(position: origin)))
            _ = ground.world.step()
            guard let definition = NativeGroundVehicle.Definition(index == 0 ? generated : original) else { throw Failure("physical definition rejected") }
            ground.setInstalledRoadVehicle(definition)
            guard !ground.isCellLoaded("unavailable"), ground.supports("411") else { throw Failure("fresh physical admission") }
            func floor(_ point: SIMD3<Float>) -> SIMD3<Float>? {
                let start = SwiftRapierWorld.gtaToRapier(SIMD3(point.x,point.y,origin.z + road.bounds.maximum.z + 5))
                let exclude = ground.otherColliders.union(ground.chassisColliders)
                guard let hit = ground.world.raycast(origin: start, direction: .init(0,-1,0), distance: 100, excludingColliders: exclude),
                      owners[index].metadata(collider: hit.collider, triangle: hit.triangle)?.entityID == 64,
                      hit.normal.y > 0.94 else { return nil }
                return SwiftRapierWorld.rapierToGTA(hit.point)
            }
            var lane: SIMD3<Float>?
            for f in road.mesh.faces {
                let center = (road.mesh.vertices[Int(f.a)]+road.mesh.vertices[Int(f.b)]+road.mesh.vertices[Int(f.c)])/3 + origin
                if [-1.2,0.0,1.2].allSatisfy({ x in [-2.5,0.0,3.0,7.0,12.0,17.0,22.0].allSatisfy({ y in
                    floor(center + SIMD3(Float(y),Float(x),0)) != nil
                }) }), let found = floor(center) { lane = found; break }
            }
            guard let lane else { throw Failure("no continuous authored roadway under the four wheels") }
            starts.append(lane)
            ground.installedDrivingCoverage = { point in floor(point) != nil && point.x <= lane.x + 12 }
            let modelStart = lane + SIMD3(0,0,Float(definition.configuration.origin) + 0.05)
            guard ground.enter(model: "411", modelPosition: modelStart, heading: .pi / 2), ground.chassisColliders.count == 20 else { throw Failure("20 physical source shapes") }
        }
        var maxPose: Float = 0, maxSpeed: Float = 0, coveredTicks = 0, furthest: Float = 0
        for tick in 0..<228 {
            for ground in worlds {
                var input = NativeVehicleDynamics.Input()
                input.throttle = tick < 48 ? 0 : tick < 190 ? 1 : -1
                ground.update(delta: 1/60, input: input, currentCell: "unavailable")
            }
            maxPose = max(maxPose, simd_distance(a.modelPosition,b.modelPosition))
            maxSpeed = max(maxSpeed, abs(a.speed-b.speed))
            furthest = max(furthest,a.modelPosition.x-starts[0].x)
            if a.output?.wheels.allSatisfy({ $0.counts > 0 }) == true { coveredTicks += 1 }
        }
        guard furthest > 10, furthest <= 12.001, maxPose < 0.02, maxSpeed < 0.02, coveredTicks > 100,
              a.modelPosition.x < starts[0].x + furthest - 0.1 else {
            throw Failure("actual road: travel \(furthest), end \(a.modelPosition.x-starts[0].x), grounded \(coveredTicks), pose \(maxPose), speed \(maxSpeed)")
        }
        for ground in worlds {
            ground.parkCurrentVehicle(id: "installed", code: "411", health: 1000, damage: "", work: 0)
            let parked = ground.otherVehicle("installed")
            guard !ground.active, parked != nil, ground.otherColliders.count == 20 else { throw Failure("parked ownership") }
            let pose = NativeOtherVehicles.Pose(id:"installed",code:"411",position:parked!.position,heading:0,pitch:0,roll:0)
            ground.synchronizeOtherVehicles([pose], excluding:"installed", near:parked!.position)
            guard ground.otherColliders.isEmpty else { throw Failure("parked duplicate after driver ownership") }
            ground.setInstalledRoadVehicle(nil)
            guard !ground.supports("411") else { throw Failure("obsolete vehicle retained") }
            ground.installedDrivingCoverage = nil
        }
        print("PASS real laeroad39 COL: 228 live Rapier ticks, travel \(furthest) m, grounded ticks \(coveredTicks), max source-vs-browser pose delta \(maxPose) m, speed delta \(maxSpeed); partial-map boundary, reversing, parked hull ownership and revocation verified.")
    }
    #endif

    static func main() throws {
        guard (3...4).contains(CommandLine.arguments.count) else { throw Failure("Expected owner-local vehicle source directory and independent browser physics JSON") }
        let dir = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        func bytes(_ path: String) throws -> Data { try Data(contentsOf: dir.appendingPathComponent(path)) }
        let ide = try bytes("data/vehicles.ide"), dff = try bytes("infernus.dff")
        let handling = try NativeOriginalVehicleHandling(table: bytes("data/handling.cfg"), identifier: "INFERNUS")
        let generated = try NativeOriginalCarPhysics.make(ide: ide, dff: dff, handling: handling)
        let reference = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[2]))) as! Row
        let original = (reference["models"] as! [String: Row])["411"]!
        let sourceHash = SHA256.hash(data: dff).map { String(format: "%02x", $0) }.joined()
        guard sourceHash == original["dffSHA256"] as? String else { throw Failure("browser and ISO vehicle source differ") }
        var maximumGeometryDifference = 0.0
        for key in ["id","model","type","kind","width","height","length","origin","table","driverEye","visualBounds","bounds",
                    "collision","chassis","wheels","massProperties","solverSupported"] {
            try compare(generated[key], to: original[key]!, path: key, error: &maximumGeometryDifference)
        }
        for invalid in [Data(), Data(dff.dropLast(512))] {
            do { _ = try NativeOriginalCarPhysics.make(ide: ide, dff: invalid, handling: handling); throw Failure("invalid DFF admitted") }
            catch let e as Failure { throw e } catch { }
        }
        let vehicleDirectory = URL(fileURLWithPath: CommandLine.arguments[2]).deletingLastPathComponent()
        let riders = try JSONSerialization.jsonObject(with: Data(contentsOf: vehicleDirectory.appendingPathComponent("riders.json"))) as! Row
        if let path = ProcessInfo.processInfo.environment["ZGTA_PHYSICS_CAB_DIRECTORY"] {
            let models = reference["models"] as! [String: Row], seatsByModel = riders["models"] as! [String: Row]
            for (id, name) in [(420, "taxi"), (438, "cabbie")] {
                let file = URL(fileURLWithPath: path).appendingPathComponent(name + ".dff")
                let clump = try Data(contentsOf: file), expected = models[String(id)]!
                let hash = SHA256.hash(data: clump).map { String(format: "%02x", $0) }.joined()
                guard hash == expected["dffSHA256"] as? String else { throw Failure("Cab fixture has a different original DFF") }
                let handling = try NativeOriginalVehicleHandling(table: bytes("data/handling.cfg"), identifier: name.uppercased())
                let actual = try NativeOriginalCarPhysics.make(ide: ide, dff: clump, handling: handling, modelID: id)
                var error = 0.0
                for key in ["id", "model", "type", "kind", "width", "height", "length", "origin", "table", "driverEye",
                            "visualBounds", "bounds", "collision", "chassis", "wheels", "massProperties", "solverSupported"] {
                    try compare(actual[key], to: expected[key]!, path: key, error: &error)
                }
                let sourceSeats = (seatsByModel[String(id)]!["seats"] as! [Row]).map { $0["at"] as! [Double] }
                let seats = actual["seatPositions"] as! [SIMD3<Float>], doors = actual["doorPositions"] as! [SIMD3<Float>]
                guard sourceSeats.count == 4, seats.count == 4, doors.count == 4 else { throw Failure("Missing cab passenger seats") }
                for (seat, expected) in zip(seats, sourceSeats) {
                    guard simd_distance(V(seat), V(expected[0], expected[1], expected[2])) < 0.00001 else { throw Failure("Original cab rider anchor changed") }
                }
                print("PASS original \(id) \(name) hull, wheels, handling, four door hinges and all four passenger/driver seat anchors; largest geometry delta \(error)")
            }
        }
        let referenceSeats = ((riders["models"] as! [String: Row])["411"]!["seats"] as! [Row]).map { $0["at"] as! [Double] }
        let seats = generated["frontSeats"] as! [SIMD3<Float>], doors = generated["frontDoors"] as! [SIMD3<Float>]
        guard seats.count == 2 && doors.count == 2 else { throw Failure("two front seats and hinges required") }
        for (p, r) in zip(seats, referenceSeats) {
            guard simd_distance(V(p), V(r[0],r[1],r[2])) < 1e-6 else { throw Failure("DFF seat disagrees with independent rider definition") }
        }
        let rig = try JSONSerialization.jsonObject(with: Data(contentsOf: vehicleDirectory.appendingPathComponent("models/infernus.parts.json"))) as! Row
        let hinge = rig["driverDoor"] as! [Double]
        guard simd_distance(V(doors[0]), V(hinge[0],hinge[1],hinge[2])) < 1e-6, doors[1].x > 0 else { throw Failure("door pivot") }
        #if INSTALLED_CAR_RAPIER
        let road = try NativeRenderWareCollision.decode(Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[3])))
        guard road.count == 1, road[0].name?.lowercased() == "laeroad39" else { throw Failure("expected original laeroad39 COL") }
        try checkRapier(generated: generated, original: original, road: road[0])
        #endif
        let first = configuration(generated), second = configuration(original)
        let gearbox = NativeVehicleDynamics.transmissionSnapshot(table: first.table)
        let baseline = NativeVehicleDynamics.transmissionSnapshot(table: second.table)
        guard gearbox.count == baseline.count, gearbox.max == baseline.max, gearbox.reverse == baseline.reverse,
              gearbox.gears.count == baseline.gears.count,
              zip(gearbox.gears,baseline.gears).allSatisfy({ $0.max == $1.max && $0.up == $1.up && $0.down == $1.down }) else {
            throw Failure("Original gearbox changes")
        }
        let a = NativeVehicleDynamics(configuration: first, random: { 0.37 })!
        let b = NativeVehicleDynamics(configuration: second, random: { 0.37 })!
        var maxMotorDelta = 0.0, contactFrames = 0, gasFrames = 0, brakeFrames = 0, gearStates = Set<Int>()
        for tick in 0..<600 {
            var input = NativeVehicleDynamics.Input()
            input.throttle = tick < 480 ? 1 : -1
            input.steer = tick % 120 < 60 ? 0.32 : -0.18
            input.handbrake = (520..<550).contains(tick)
            let speed = min(Double(tick) * 0.15, Double(600 - tick) * 0.45)
            let body = NativeVehicleDynamics.BodyState(position: V(0,-0.05,0), rotation: .init(real: 1, imag: .zero),
                                                       linearVelocity: V(0,0,-speed), angularVelocity: .zero)
            func plane(_ point: V, _ dir: V, _ distance: Double) -> NativeVehicleDynamics.RayHit? {
                guard dir.y < 0 else { return nil }
                let length = -point.y / dir.y
                return (0...distance).contains(length) ? .init(distance: length, normal: V(0,1,0), surface: 2, material: 1) : nil
            }
            let lhs = a.step(delta: 1/60, input: input, body: body, raycast: plane)
            let rhs = b.step(delta: 1/60, input: input, body: body, raycast: plane)
            gearStates.insert(lhs.gear)
            if lhs.wheels.allSatisfy({ $0.counts > 0 }) { contactFrames += 1 }
            if abs(lhs.gas) > 0 { gasFrames += 1 }
            if lhs.brake > 0 { brakeFrames += 1 }
            guard lhs.gear == rhs.gear, lhs.wheels.count == 4 else { throw Failure("shift or wheel count at \(tick)") }
            maxMotorDelta = max(maxMotorDelta, simd_length(lhs.linearVelocity-rhs.linearVelocity), simd_length(lhs.angularVelocity-rhs.angularVelocity))
            for (left,right) in zip(lhs.wheels,rhs.wheels) {
                maxMotorDelta = max(maxMotorDelta, abs(left.compression-right.compression), abs(left.spin-right.spin))
            }
        }
        guard maxMotorDelta < 0.00001, contactFrames > 0, gasFrames > 0, brakeFrames > 0, gearStates.count >= 3 else {
            throw Failure("motor max=\(maxMotorDelta), grounded=\(contactFrames), gas=\(gasFrames), brake=\(brakeFrames), gears=\(gearStates.sorted())")
        }
        print("Original Infernus 411: 20 embedded hull spheres, four original wheel hubs and suspension rays; mass, whole clump bounds, seated driver, materials and damage pieces matched.")
        print("All \(gearbox.count) forward gears matched, plus neutral/reverse. 600 native solver steps: grounded \(contactFrames), gas \(gasFrames), braking \(brakeFrames), gears \(gearStates.sorted()); max motor delta \(maxMotorDelta), max geometry/mass delta \(maximumGeometryDifference). Truncated source rejected.")
    }
}
