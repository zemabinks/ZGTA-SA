// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import simd

@main enum TrafficTransitionTests {
    typealias P=NativeAmbientTrafficProtocol
    static var checks=0
    static func check(_ value:Bool,_ message:String)throws{checks+=1;if !value{throw NSError(domain:message,code:1)}}
    static func bytes<T:FixedWidthInteger>(_ values:[T])->Data {
        var result=Data();for value in values{var v=value.littleEndian;withUnsafeBytes(of:&v){result.append(contentsOf:$0)}};return result
    }
    // Independently authored graph bytes and traffic records. No original
    // game resources, private captures or measurements are embedded here.
    static func graph()throws->NativeAmbientTrafficRoads {
        var data=bytes([UInt32(0x44524453),1,2,2,1,0,0,0])
        let parts:[Data]=[bytes([Int16(0),0,0,80,0,0]),bytes([UInt32(0),2,2]),bytes([UInt32(0),0]),Data([0,0]),
            bytes([UInt32(1),1]),bytes([UInt32(0),0]),bytes([Int16(40),0]),bytes([UInt32(1)]),Data([100,0]),bytes([UInt32(1<<8|1<<11)])]
        for part in parts{data.append(part);data.append(Data(count:(4-part.count%4)%4))}
        return try .init(data:data,expectedCRC:NativeAmbientPedestrianPaths.crc32(data))
    }
    static func base(model:UInt16=420)->P.Base {
        .init(identity:.init(id:17,model:model,first:6,second:1),first:.init(link:0,lane:0),second:.init(link:1,lane:0),
            next:nil,nextLane:0,progress:0.5,speed:2,wanted:2,rate:1)
    }
    static func receive(_ scene:NativeAmbientTrafficScene,model:UInt16=420,at:Double=1_000_000,local:Double=100) {
        scene.receive(.base(atServerMilliseconds:at,[base(model:model)]),serverNow:at,received:local)
        scene.receive(.free(atServerMilliseconds:at,[.init(id:17,position:SIMD3(10,20,3),headingWire:0,speed:2,wanted:2,rate:1,turn:0)]),serverNow:at,received:local)
    }
    static func frames(_ scene:NativeAmbientTrafficScene,_ time:Double,promoted:Set<UInt16>=[],ready:Bool=true,active:Bool=true)->[NativeAmbientTrafficScene.Frame] {
        scene.frames(at:time,near:SIMD3(10,20,3),active:active,promoted:promoted,length:{_ in ready ? 4:nil},ray:{origin,maximum in
            let distance=origin.z-3;return distance>=0 && distance<=maximum ? distance:nil
        })
    }
    static func presented(_ scene:NativeAmbientTrafficScene,_ frame:NativeAmbientTrafficScene.Frame){scene.didPresent(frame.identity.id,generation:frame.generation)}
    static func main(){do{try run()}catch{print("FAIL \(error)");exit(1)}}

    #if !HISTORICAL_TRAFFIC_SCENE
    static func checkInstalledDriverSelection() throws {
        let groups: [(models: [String], weight: UInt8)] = [
            (["missing"], 50), (["a", "b"], 4), (["c"], 2), (["b"], 0)
        ]
        let available = ["a": 21, "b": 37, "c": 55]
        typealias Drivers = NativeInstalledTrafficPopulation
        var drawLimits: [Int] = []
        let sameGroup = Drivers.chooseDriver(from: groups, available: available) { bound in
            drawLimits.append(bound)
            return bound == 6 ? 3 : 1
        }
        try check(sameGroup == 37 && drawLimits == [6, 2], "Choose an available skin inside the weighted population group")
        let nextGroup = Drivers.chooseDriver(from: groups, available: available) { $0 == 6 ? 4 : 0 }
        try check(nextGroup == 55, "Select the second supported population group at the weight boundary")
        try check(Drivers.chooseDriver(from: groups, available: [:]) == nil, "Missing driver model pages cannot introduce a fallback character")
    }

    static func pursuitRoads(roadblock: Bool = false) throws -> NativeOriginalPathGraph {
        let points = roadblock
            ? [SIMD2(75, 100), SIMD2(100, 100), SIMD2(125, 100), SIMD2(155, 100), SIMD2(185, 100), SIMD2(215, 100),
               SIMD2(125, 112), SIMD2(155, 112), SIMD2(185, 112)]
            : [SIMD2(38, 100), SIMD2(58, 100), SIMD2(80, 100), SIMD2(100, 100),
               SIMD2(117, 100), SIMD2(80, 118), SIMD2(103, 118)]
        let adjacencies = roadblock ? [[1], [2], [3], [4], [5], [], [7], [8], []]
            : [[1], [2], [3, 5], [4], [], [6], []]
        let edges = adjacencies.reduce(0) { $0 + $1.count }
        let navis = 20 + points.count * 28
        let addresses = navis + edges * 14
        let packed = addresses + (edges + 192) * 4
        let lengths = packed + edges * 2
        var data = Data(count: lengths + (edges + 192) * 2)
        func put16(_ offset: Int, _ value: Int) {
            data.replaceSubrange(offset..<offset + 2, with: bytes([UInt16(truncatingIfNeeded: value)]))
        }
        func put32(_ offset: Int, _ value: Int) {
            data.replaceSubrange(offset..<offset + 4, with: bytes([UInt32(value)]))
        }
        for (index, count) in [points.count, points.count, 0, edges, edges].enumerated() {
            put32(index * 4, count)
        }
        var edge = 0
        for (index, point) in points.enumerated() {
            let node = 20 + index * 28
            put16(node + 8, point.x * 8)
            put16(node + 10, point.y * 8)
            put16(node + 16, edge)
            put16(node + 18, 36)
            put16(node + 20, index)
            put32(node + 24, adjacencies[index].count)
            for destination in adjacencies[index] {
                let navi = navis + edge * 14
                put16(navi + 4, 36)
                put16(navi + 6, destination)
                data[navi + 8] = points[destination].x == point.x ? 0 : 100
                data[navi + 9] = points[destination].y == point.y ? 0 : 100
                put32(navi + 10, 1 << 11)
                put16(addresses + edge * 4, 36)
                put16(addresses + edge * 4 + 2, destination)
                put16(packed + edge * 2, 36 << 10 | edge)
                data[lengths + edge] = 20
                edge += 1
            }
        }
        return try .init(areas: [.init(data: data, expectedArea: 36)])
    }

    static func checkRoadPursuit() throws {
        typealias Drivers = NativeInstalledTrafficPopulation
        let roads = try pursuitRoads()
        let tables = try JSONDecoder().decode(NativeOriginalPopulationTables.self, from: Data("""
            {"pedestrianGroups":[],"vehicleGroups":[],"cycleRows":[],"zones":[],"mapZones":[
              {"key":"CITY","minimum":[0,0,-10],"maximum":[500,500,10],"populationType":0,"level":1}
            ]}
            """.utf8))
        let viewer = SIMD3<Double>(100, 100, 0)
        let suspect = SIMD3<Double>(103, 118, 0)
        let dispatch = Drivers.Pursuit(lastSeen: suspect, level: 2)
        for hz in [15, 30, 60, 120] {
            let population = Drivers(graph: roads, tables: tables, models: ["copcarla": 596], driverModels: ["lapd1": 280])
            func tick(_ time: Double, pursuit: Drivers.Pursuit? = dispatch, ready: Bool = true,
                      displaced: [Int] = [], obstacles: [SIMD3<Double>] = []) -> [NativeAmbientTrafficScene.Frame] {
                population.advance(at: time, near: viewer, hour: 12, weekend: false, active: true,
                    obstacles: obstacles, pedestrians: [], pursuit: pursuit, otherPatrols: displaced,
                    policeReady: { _, _ in ready }, length: { _ in 4 },
                    ground: { $0 }, ray: { origin, _ in origin.z })
            }
            try check(tick(0, pursuit: nil).isEmpty, "A session without a dispatch cannot create a police car")
            try check(tick(0.1, displaced: [280]).isEmpty, "A physically displaced patrol still occupies the wanted-level quota")
            try check(tick(2.7, obstacles: [SIMD3(48, 100, 0)]).isEmpty, "A unit cannot spawn on an occupied road")
            try check(tick(5.3, ready: false).isEmpty && population.cars.count == 1,
                      "A dispatched car must wait for both installed meshes before appearing")
            var north: NativeAmbientTrafficScene.Frame?
            var elapsed = 5.3
            for frame in 1...(13 * hz) {
                elapsed = 5.3 + Double(frame) / Double(hz)
                let result = tick(elapsed, obstacles: [suspect])
                if let unit = result.first, unit.body.position.y > 112 {
                    north = unit
                    break
                }
            }
            guard let unit = north else { throw NSError(domain: "Police failed to follow the connected turn toward the observation", code: hz) }
            try check(unit.police && unit.identity.model == 596 && unit.driverSkin == 280,
                      "Road pursuit lost its regional vehicle and driver pairing")
            try check(unit.flags & 2 != 0, "An active pursuit must request the installed siren")
            try check(population.cars.count == 1 && population.collisionRoute(id: unit.identity.id, generation: unit.generation)?.police == true,
                      "The street unit and physics handoff must share its one pursuit role")
            try check(population.collisionRoute(id: unit.identity.id, generation: unit.generation + 1) == nil,
                      "A stale traffic frame cannot acquire the pursuit")
            var stopping = dispatch
            stopping.stopNear = suspect
            var stopped: NativeAmbientTrafficScene.Frame?
            for frame in 1...(8 * hz) {
                let result = tick(elapsed + Double(frame) / Double(hz), pursuit: stopping)
                if let car = result.first, Drivers.isReadyToDismount(from: car.body.position, speed: car.speed, near: suspect) {
                    stopped = car
                    elapsed += Double(frame) / Double(hz)
                    break
                }
            }
            guard let stopped else { throw NSError(domain: "Police failed to stop at the sighted pursuit target", code: hz) }
            try check(stopped.identity.id == unit.identity.id && (8.5...10).contains(simd_distance(stopped.body.position, suspect)),
                      "The same cruiser must stop with room for its officer and the target")
            try check(!Drivers.isReadyToDismount(from: stopped.body.position, speed: 5, near: suspect)
                      && !Drivers.isReadyToDismount(from: stopped.body.position, speed: 0, near: nil)
                      && Drivers.pursuitStopClearance(from: stopped.body.position, along: .init(1, 0), near: suspect + .init(0, 0, 5)) == nil,
                      "An active driver cannot leave a moving car or respond across floors")
            try check(Drivers.pursuitStopClearance(from: .zero, along: .init(1, 0), near: .init(18, 5.4, 0)) == 9
                      && Drivers.isReadyToDismount(from: .zero, speed: 0, near: .init(18, 5.4, 0))
                      && !Drivers.isReadyToDismount(from: .zero, speed: 0, near: .init(24, 5.4, 0)),
                      "A stationary cruiser can respond across an adjacent lane without dismounting at a distant sighting")
            let cleared = tick(elapsed + 0.05, pursuit: nil).first
            try check(cleared?.identity.id == unit.identity.id && cleared?.flags == 0,
                      "Ending the dispatch before the officer exits must release the stationary command and siren")
            try check((cleared?.speed ?? 0) > stopped.speed,
                      "The police unit failed to resume its road assignment after the target left")
        }
    }

    static func checkReinforcementDispatch() throws {
        typealias Drivers = NativeInstalledTrafficPopulation
        let graph = try pursuitRoads()
        let tables = try JSONDecoder().decode(NativeOriginalPopulationTables.self, from: Data("""
            {"pedestrianGroups":[],"vehicleGroups":[],"cycleRows":[],"zones":[],"mapZones":[
              {"key":"CITY","minimum":[0,0,-10],"maximum":[500,500,10],"populationType":0,"level":1}
            ]}
            """.utf8))
        let models: [String: UInt16] = ["copcarla": 596, "enforcer": 427, "fbiranch": 490, "barracks": 433]
        let skins = ["lapd1": 280, "swat": 285, "fbi": 286, "army": 287]
        let viewer = SIMD3<Double>(100, 100, 0)
        let sighting = SIMD3<Double>(103, 118, 0)
        let population = Drivers(graph: graph, tables: tables, models: models, driverModels: skins)
        func tick(_ time: Double, _ level: Int, _ assigned: [Int], ready: Bool = true) -> [NativeAmbientTrafficScene.Frame] {
            population.advance(at: time, near: viewer, hour: 12, weekend: false, active: true,
                obstacles: [], pedestrians: [], pursuit: .init(lastSeen: sighting, level: level),
                otherPatrols: assigned, policeReady: { _, _ in ready }, length: { _ in 5 },
                ground: { $0 }, ray: { origin, _ in origin.z })
        }

        try check(tick(0, 1, []).isEmpty, "A one-star response dispatched a pursuit vehicle")
        try check(tick(0, 2, [280]).isEmpty, "A regional response duplicated its existing patrol")
        let second = tick(2.6, 3, [280]).first!
        try check(second.identity.model == 596, "Three stars should add a regional cruiser")
        try check(population.removeForPhysics(id: second.identity.id, generation: second.generation),
                  "Regional transfer failed before escalation")

        var assigned = [280, 280]
        for (index, pair) in [(427, 285), (490, 286), (433, 287)].enumerated() {
            let (model, driver) = pair
            let level = index + 4
            let time = 5.2 + Double(index) * 2.6
            try check(tick(time, level, assigned, ready: false).isEmpty && population.cars.count == 1,
                      "A reinforcement must wait for its vehicle and driver assets")
            let unit = tick(time + 0.02, level, assigned).first!
            try check(Int(unit.identity.model) == model && unit.driverSkin == driver && unit.flags & 2 != 0,
                      "Reinforcement model, crew or response state disagreed with the current tier")
            let relaxed = tick(time + 0.04, level - 1, assigned).first!
            try check(relaxed.generation == unit.generation && relaxed.flags & 2 == 0,
                      "A lower wanted level should stop the assignment without replacing its hull")
            let route = population.collisionRoute(id: unit.identity.id, generation: unit.generation)
            try check(route?.police == true && route?.minimumWantedLevel == level,
                      "The physical route did not retain the dispatch tier")
            try check(population.removeForPhysics(id: unit.identity.id, generation: unit.generation),
                      "An escalated unit could not leave the compact traffic owner")
            assigned.append(driver)
        }
        try check(tick(13.1, 6, assigned).isEmpty, "An off-road or dismounted reinforcement opened a duplicate dispatch slot")
        let legacy = Drivers(graph: graph, tables: tables, models: ["copcarla": 596], driverModels: ["lapd1": 280])
        let ordinary = legacy.advance(at: 0, near: viewer, hour: 12, weekend: false, active: true,
            obstacles: [], pedestrians: [], pursuit: .init(lastSeen: sighting, level: 6),
            otherPatrols: [280], length: { _ in 5 }, ground: { $0 }, ray: { origin, _ in origin.z })
        try check(ordinary.map(\.identity.model) == [596], "An older install without specialist resources lost its regional response")
    }

    static func checkRoadblock() throws {
        typealias Drivers = NativeInstalledTrafficPopulation
        let roads = try pursuitRoads(roadblock: true)
        let tables = try JSONDecoder().decode(NativeOriginalPopulationTables.self, from: Data("""
            {"pedestrianGroups":[],"vehicleGroups":[],"cycleRows":[],"zones":[],"mapZones":[
              {"key":"CITY","minimum":[0,0,-10],"maximum":[500,500,10],"populationType":0,"level":1}
            ]}
            """.utf8))
        for hz in [30, 60, 120] {
            var sighting = SIMD3<Double>(101, 100, 0)
            let drivers = Drivers(graph: roads, tables: tables, models: ["copcarla": 596], driverModels: ["lapd1": 280])
            func tick(_ time: Double, level: Int = 3, heading: SIMD2<Double>? = SIMD2(1, 0), speed: Double = 10,
                      clear: Bool = true, occupied: [SIMD3<Double>] = [],
                      supported: Bool = true) -> [NativeAmbientTrafficScene.Frame] {
                drivers.advance(at: time, near: sighting, hour: 12, weekend: false, active: true,
                    obstacles: occupied, pedestrians: [],
                    pursuit: .init(lastSeen: sighting, level: level, roadblockApproach: heading.map { .init(heading: $0, speed: speed) }),
                    otherPatrols: [280, 280], length: { _ in 5.5 },
                    ground: { supported || abs($0.x - 164) > 4 ? $0 : nil },
                    roadblockClear: { start, end in clear && start.y == 100 && end.y == 100 },
                    ray: { start, _ in start.z })
            }
            try check(tick(0, level: 2).isEmpty, "A low wanted tier should not reserve a roadblock")
            try check(tick(0.1, heading: nil).isEmpty, "An old sighting without a driving heading should not close a lane")
            try check(tick(0.2, heading: SIMD2(-1, 0)).isEmpty, "The roadblock cannot select a wrong-way lane")
            try check(tick(2.8, clear: false).isEmpty, "Unavailable swept clearance must veto the roadblock")
            try check(tick(5.4, occupied: [SIMD3(164, 100, 0)]).isEmpty, "A roadblock cannot overlap another vehicle")
            try check(tick(8.0, supported: false).isEmpty, "Missing ground on the approach must veto the roadblock")
            guard let approaching = tick(10.6, speed: hz == 120 ? 27 : 10).first else {
                throw NSError(domain: "A clear directed lane ahead of the sighting was not reserved", code: hz)
            }
            try check(approaching.roadblock && approaching.police && approaching.identity.model == 596
                        && approaching.driverSkin == 280 && approaching.flags & 2 != 0
                        && approaching.body.position.x > 150 && approaching.body.position.y == 100,
                      "The blockade did not enter the connected, occupied direction of the road")
            if hz == 120 {
                try check(approaching.body.position.x >= 169, "A faster observed approach should stage the roadblock farther ahead")
            }
            var stationary = approaching
            for step in 1...(7 * hz) {
                let frames = tick(10.6 + Double(step) / Double(hz))
                try check(frames.count == 1, "The roadblock duplicated a traffic actor")
                if let frame = frames.first { stationary = frame }
            }
            try check(stationary.generation == approaching.generation && stationary.roadblock && stationary.braking
                        && stationary.speed < 0.05 && stationary.body.position.x - approaching.body.position.x > 7,
                      "The response vehicle did not drive to the reserved point and hold its lane")
            try check(drivers.collisionRoute(id: stationary.identity.id, generation: stationary.generation)?.police == true
                        && drivers.collisionRoute(id: stationary.identity.id, generation: stationary.generation + 1) == nil,
                      "A hit on the roadblock must transfer the correct physical car")
            let release = hz == 120 ? tick(25.65).first : tick(17.65, level: 2).first
            try check(release?.generation == stationary.generation && release?.roadblock == false && release?.flags == 0
                        && (release?.speed ?? 0) > stationary.speed,
                      "Expiry or de-escalation must let the same vehicle drive away")

            sighting = SIMD3<Double>(132, 100, 0)
            let cooldown = tick(32.59)
            try check(cooldown.map(\.generation) == [stationary.generation] && !cooldown[0].roadblock,
                      "The released cruiser must remain present, and its replacement must wait out the cooldown")
            let replacements = tick(32.65)
            let active = replacements.filter(\.roadblock)
            try check(replacements.contains { $0.generation == stationary.generation && !$0.roadblock },
                      "A new blockade must not remove the released cruiser")
            try check(active.count == 1 && active[0].generation != stationary.generation
                        && active[0].body.position.x > stationary.body.position.x + 10,
                      "A released cruiser still in view prevented a new blockade farther along the pursuit")
        }
    }

    static func checkCollisionRecovery() throws {
        typealias Drivers = NativeInstalledTrafficPopulation
        typealias Link = NativeOriginalPathGraph.VehicleLink
        let empty = Data("""
            {"pedestrianGroups":[],"vehicleGroups":[],"cycleRows":[],"zones":[],"mapZones":[]}
            """.utf8)
        let tables = try JSONDecoder().decode(NativeOriginalPopulationTables.self, from: empty)
        let population = Drivers(graph: try .init(areas: []), tables: tables, models: [:])
        let link = Link(from: .init(area: 0, node: 1), to: .init(area: 0, node: 2), start: .zero,
                        end: SIMD3(50, 0, 0), signal: .init(axis: 1, position: SIMD2(12, 0)), highway: false)
        for rate in [15, 30, 60, 120] {
            var route = Drivers.CollisionRoute(link: link)
            let delta = 1 / Double(rate)
            func tick(stable: Bool = true, time: Double = 4, room: Double = 30,
                      floor: Bool = true, speed: Double = 0) -> Drivers.RoadControls? {
                population.collisionControls(route: &route, position: SIMD3(9.9, -1.2, 0), forward: SIMD2(1, 0),
                    speed: speed, stable: stable, time: time, delta: delta, length: 4,
                    ground: { floor ? $0 : nil }, clearance: { _, _ in room })
            }
            try check(tick(stable: false) == nil, "An unsettled body keeps its collision response at \(rate) Hz")
            try check(tick()?.pedals.x == 0, "A fresh road owner waits for stable wheel contact at \(rate) Hz")
            for _ in 0..<rate { _ = tick() }
            let recovered = tick()
            try check(recovered?.pedals.x ?? 0 > 0.3 && (recovered?.steer ?? 0) < -0.3,
                      "Resume the original lane with throttle and the correct corrective steer at \(rate) Hz")
            try check(tick(time: 11)?.pedals == SIMD2(0, 0.75) && tick(room: 0)?.pedals == SIMD2(0, 0.75),
                      "The recovered driver stops at signals and physical obstructions at \(rate) Hz")
            try check(tick(floor: false)?.pedals.x == 0 && tick(speed: -1)?.pedals == SIMD2(0, 0.5),
                      "Keep braking with missing road collision or backwards momentum at \(rate) Hz")
        }
        func lane(_ y: Double, _ height: Double, reversed: Bool = false) -> Link {
            .init(from: .init(area: 0, node: 1), to: .init(area: 0, node: 2), start: SIMD3(reversed ? 50 : 0, y, height),
                  end: SIMD3(reversed ? 0 : 50, y, height), signal: nil, highway: false)
        }
        let east = SIMD2<Double>(1, 0)
        let alternatives = [lane(0, 0, reversed: true), lane(0, 6), lane(1, 0), lane(-3, 0)]
        let available = Drivers.reachableCollisionLink(from: alternatives, position: SIMD3(13, 0, 0),
            forward: east, prior: east, length: 4, ground: { $0 },
            clearance: { direction, _ in direction.y > 0 ? 0 : 30 })
        try check(available?.start.y == -3 && available?.start.z == 0,
                  "A displaced car finds reachable road at its level, and rejects wrong-way lanes and blocked approaches")
        try check(Drivers.reachableCollisionLink(from: alternatives, position: SIMD3(13, 0, 0),
            forward: east, prior: east, length: 4, ground: { _ in nil }, clearance: { _, _ in 30 }) == nil,
                  "Recovery needs resident road support")
    }

    static func checkPedestrianBraking() throws {
        typealias Drivers = NativeInstalledTrafficPopulation
        let forward = SIMD2<Double>(1, 0)
        let gap = 3.35
        let outsideLane = [SIMD3<Double>(2, 2.4, 0), SIMD3(3, 0, 3), SIMD3(-2, 0, 0)]
        try check(Drivers.clearance(aheadOf: .zero, along: forward, points: outsideLane, gap: gap).isInfinite,
                  "Nearby nonblocking pedestrians do not slow traffic")
        for fps in [15, 30, 60, 120] {
            let delta = 1.0 / Double(fps)
            let earlyPedestrian = SIMD3<Double>(24, 0, 0)
            var origin = SIMD3<Double>.zero
            var speed = 9.0
            for _ in 0..<(5 * fps) {
                let gapAhead = Drivers.clearance(aheadOf: origin, along: forward, points: [earlyPedestrian], gap: gap)
                let step = Drivers.travel(speed: speed, delta: delta, limit: 9, laneClearance: 100,
                                          pedestrianClearance: gapAhead)
                speed = step.speed
                origin.x += step.distance
            }
            try check(speed < 0.08 && (3...4).contains(earlyPedestrian.x - origin.x),
                      "Early pedestrian detection should bring the car to a safe stop at \(fps) Hz")
            let released = Drivers.travel(speed: speed, delta: delta, limit: 9, laneClearance: 100,
                                          pedestrianClearance: .infinity)
            try check(released.speed > speed && released.distance > 0 && !released.braking,
                      "Clearing the lane should release the brakes at \(fps) Hz")

            let latePedestrian = SIMD3<Double>(3, 0, 0)
            let lateClearance = Drivers.clearance(aheadOf: .zero, along: forward, points: [latePedestrian], gap: gap)
            try check(lateClearance == 0, "Late pedestrian must be inside the stopping margin")
            let late = Drivers.travel(speed: 9, delta: delta, limit: 9, laneClearance: 100,
                                      pedestrianClearance: lateClearance)
            try check(late.braking && late.distance > 0 && abs(late.speed - (9 - 3.5 * delta)) < 1e-8,
                      "Late crossing preserves residual chassis motion at \(fps) Hz")

            let hardStop = Drivers.travel(speed: 9, delta: delta, limit: 9, laneClearance: 0.01,
                                          pedestrianClearance: lateClearance)
            try check(hardStop.distance == 0.01 && abs(hardStop.speed * delta - 0.01) < 1e-8,
                      "Lane boundaries still limit travel and collision speed at \(fps) Hz")
        }
    }
    #endif

    static func run()throws {
        let geometry=try graph(),scene=NativeAmbientTrafficScene()
        _=scene.configure(level:1,roads:geometry.crc32,source:"lane");_=scene.install(geometry)
        let row=P.Base(identity:.init(id:17,model:420,first:6,second:1),first:.init(link:0,lane:1),second:.init(link:1,lane:0),next:.init(link:0,lane:1),nextLane:1,progress:1,speed:2,wanted:2,rate:1)
        scene.receive(.base(atServerMilliseconds:1_000_000,[row]),serverNow:1_000_000,received:100)
        var predicted=scene.traffic.actors[17]!.road
        try NativeAmbientTrafficMotion.advance(&predicted,seconds:0.05,geometry:geometry)
        try check(predicted.flags==4 && predicted.side == -5.4,"Authored road did not exercise predicted lane state")
        try check(scene.traffic.actors[17]!.flags==0,"Prediction mutated authoritative metadata")
        let result=frames(scene,100.05)
        try check(result.count==1,"Lane-transition scene admission")
        try check(result[0].flags==0,"Presentation changed authoritative metadata flags")
        let expected=try NativeAmbientTrafficMotion.position(predicted,geometry:geometry).heading+atan(0.15)
        try check(abs(atan2(sin(result[0].body.heading-expected),cos(result[0].body.heading-expected)))<1e-8,"Lane body used authoritative flags instead of predicted lane flags")
        #if !HISTORICAL_TRAFFIC_SCENE
        try checkPedestrianBraking()
        try checkInstalledDriverSelection()
        try checkRoadPursuit()
        try checkReinforcementDispatch()
        try checkRoadblock()
        try checkCollisionRecovery()
        try check(result[0].driverSkin == nil, "A hosted traffic row must not acquire an offline driver")
        #endif
        print("PASS native traffic scene: \(checks) checks; no UI or retail acceptance")
    }
}
