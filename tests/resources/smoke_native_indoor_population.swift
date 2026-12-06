// SPDX-License-Identifier: AGPL-3.0-only
// Authored routing/density fixtures; no original resource bytes.
import Foundation
import simd

@main enum IndoorPopulationRegression {
    static func put16(_ data: inout Data, _ at: Int, _ value: UInt16) {
        data[at] = UInt8(truncatingIfNeeded:value); data[at+1] = UInt8(truncatingIfNeeded:value >> 8)
    }
    static func put32(_ data: inout Data, _ at: Int, _ value: UInt32) {
        for i in 0..<4 { data[at+i] = UInt8(truncatingIfNeeded:value >> (i*8)) }
    }
    static func graph(segments: [Int] = [30]) throws -> NativeOriginalPathGraph {
        let points = segments.flatMap { [SIMD2($0, 0), SIMD2($0 + 10, 0)] }
        return try graph(points: points, links: points.indices.map { [$0 ^ 1] })
    }

    static func graph(points: [SIMD2<Int>], links: [[Int]]) throws -> NativeOriginalPathGraph {
        let nodes = points.count
        let edges = links.reduce(0) { $0 + $1.count }
        let addresses = 20 + nodes * 28
        let packed = addresses + (edges + 192) * 4
        let lengths = packed + edges * 2
        var data = Data(count: lengths + (edges + 192) * 2)
        for (i, value) in [nodes, 0, nodes, 0, edges].enumerated() {
            put32(&data, i * 4, UInt32(value))
        }
        var edge = 0
        for (i, point) in points.enumerated() {
            let at = 20 + i * 28
            put16(&data, at + 8, UInt16(bitPattern: Int16(point.x * 8)))
            put16(&data, at + 10, UInt16(bitPattern: Int16(point.y * 8)))
            put16(&data, at + 12, 8000)
            put16(&data, at + 16, UInt16(edge))
            put16(&data, at + 18, 36)
            put16(&data, at + 20, UInt16(i))
            data[at + 22] = 8
            put32(&data, at + 24, UInt32(links[i].count))
            for next in links[i] {
                put16(&data, addresses + edge * 4, 36)
                put16(&data, addresses + edge * 4 + 2, UInt16(next))
                put16(&data, packed + edge * 2, 36 << 10)
                data[lengths + edge] = 10
                edge += 1
            }
        }
        return try NativeOriginalPathGraph(areas:[.init(data:data,expectedArea:36)])
    }
    static func tables(model: String, police: Int = 0, cityLevel: Int = 1) throws -> NativeOriginalPopulationTables {
        let world: [String:Any] = ["key":"SAN_AND","minimum":[-3000,-3000,-2000],"maximum":[3000,3000,2000],"populationType":0,"level":0]
        let room: [String:Any] = ["key":"ROOM","minimum":[-100,-100,900],"maximum":[100,100,1100],"populationType":0,"level":0]
        let city: [String:Any] = ["key":"CITY","minimum":[-3000,-3000,-2000],"maximum":[3000,3000,2000],"populationType":0,"level":cityLevel]
        var row=[Int](repeating:0,count:24);row[0]=5;row[4]=police;row[5]=100;row[6]=100
        let value:[String:Any] = ["pedestrianGroups":Array(repeating:[model],count:57),
            "vehicleGroups":Array(repeating:["fixture"],count:34),"cycleRows":Array(repeating:row,count:480),
            "zones":[world,room],"mapZones":[city]]
        let result=try JSONDecoder().decode(NativeOriginalPopulationTables.self,from:JSONSerialization.data(withJSONObject:value))
        try result.validate();return result
    }

    static func policeResponse() throws {
        let officerModels = ["fixture": 7, "lapd1": 280, "sfpd1": 281, "lvpd1": 282]
        let types = [7: "CIVMALE", 280: "COP", 281: "COP", 282: "COP"]
        let focus = SIMD3<Double>(0, 0, 1000)
        func step(_ population: NativeInstalledCivilianPopulation, at time: Double, suspect: SIMD3<Double>?,
                  area: Int = 0, active: Bool = true, seen: Bool = true, blocked: Bool = false) {
            population.step(time: time, focus: focus, hour: 12, weekend: false, area: area, active: active,
                ground: { $0 }, displaced: { feet, motion, _ in .init(feet: blocked ? feet : feet + motion) },
                policeSuspect: suspect, policeModelLoaded: { _ in true }, policeSight: { _, _ in seen },
                walkSpeed: { _ in 1.25 }, runSpeed: { _ in 3 }, lookDuration: { _ in 0 })
        }
        for city in 1...3 {
            let population = try NativeInstalledCivilianPopulation(graph: graph(), tables: tables(model: "fixture", police: 70, cityLevel: city),
                                                                  models: officerModels, pedestrianTypes: types)
            step(population, at: 0, suspect: focus)
            precondition(population.walkers.first?.model == 279 + city, "The patrol ignored the installed regional model")
        }
        for area in [0, 18] {
            let disabled = try NativeInstalledCivilianPopulation(graph: graph(), tables: tables(model: "fixture", police: area == 0 ? 0 : 70),
                                                                models: officerModels, pedestrianTypes: types)
            step(disabled, at: 0, suspect: focus, area: area)
            precondition(disabled.walkers.first?.model == 7, "Police were admitted outside the active population policy")
        }
        let external = try NativeInstalledCivilianPopulation(graph: graph(), tables: tables(model: "fixture", police: 70),
                                                            models: officerModels, pedestrianTypes: types)
        step(external, at: 0, suspect: nil)
        precondition(external.walkers.first?.model == 7, "An external population acquired a native patrol")

        for hz in [15, 30, 60, 120] {
            let rate = Double(hz)
            let local = try NativeInstalledCivilianPopulation(graph: graph(), tables: tables(model: "fixture", police: 70),
                                                             models: officerModels, pedestrianTypes: types)
            step(local, at: 0, suspect: focus)
            let patrol = local.walkers[0]
            let suspect = patrol.feet - SIMD3(8, 0, 0)
            let arrestDuration: (Int, String) -> Double? = { model, clip in
                model == patrol.model && clip == "ped/arrestgun" ? 2.0 / 3.0 : nil
            }
            precondition(!local.beginArrest(near: patrol.feet, at: 0, visible: { _, _ in true }, clipDuration: arrestDuration))
            local.reportPlayerGunfire(suspect, at: 0, loaded: { _ in true }, visible: { _, _ in false })
            local.reportPlayerGunfire(suspect, at: 0, loaded: { _ in false }, visible: { _, _ in true })
            step(local, at: 0.6, suspect: suspect)
            precondition(local.wantedLevel == 0, "A world obstruction or an unloaded officer raised wanted")

            local.reportPlayerGunfire(suspect, at: 1, loaded: { _ in true }, visible: { _, _ in true })
            step(local, at: 1.49, suspect: suspect)
            precondition(local.wantedLevel == 0, "The report took effect before the delay")
            step(local, at: 1.5, suspect: suspect, blocked: true)
            precondition(local.wantedLevel == 1, "The witnessed event did not raise wanted")
            let blockedFeet = local.walkers.first { $0.id == patrol.id }!.feet
            for frame in 1...hz {
                step(local, at: 1.5 + Double(frame) / rate, suspect: suspect, blocked: true)
            }
            precondition(local.walkers.first { $0.id == patrol.id }!.feet == blockedFeet,
                         "The pursuit crossed a blocked walking capsule")
            for frame in 1...(2 * hz) {
                step(local, at: 2.5 + Double(frame) / rate, suspect: suspect)
            }
            let pursuing = local.walkers.first { $0.id == patrol.id }!
            precondition(pursuing.feet.x < blockedFeet.x - 4 && pursuing.runBlend > 0.8 &&
                         simd_distance(pursuing.feet, suspect) >= 1.399, "The officer did not run toward the last seen player")
            precondition(!local.beginArrest(near: pursuing.feet + SIMD3(4, 0, 0), at: 4.5,
                                           visible: { _, _ in true }, clipDuration: arrestDuration))
            precondition(!local.beginArrest(near: suspect, at: 4.5, visible: { _, _ in false }, clipDuration: arrestDuration))
            precondition(!local.beginArrest(near: suspect, at: 4.5, visible: { _, _ in true }, clipDuration: { _, _ in nil }))
            precondition(local.beginArrest(near: suspect, at: 4.5, visible: { _, _ in true }, clipDuration: arrestDuration))
            precondition(local.arrestingOfficer == patrol.id && local.hasActiveArrest)
            precondition(!local.beginArrest(near: suspect, at: 4.5, visible: { _, _ in true }, clipDuration: arrestDuration))
            for frame in 1...hz { step(local, at: 4.5 + Double(frame) / rate, suspect: suspect, seen: false) }
            let holding = local.walkers.first { $0.id == patrol.id }!
            precondition(holding.feet == pursuing.feet && holding.reaction?.elapsed == 2.0 / 3.0 && local.hasActiveArrest)
            precondition(local.receiveDamage(id: patrol.id, from: suspect, damage: 100, at: 5.5, duration: { _ in 1 }))
            precondition(!local.hasActiveArrest, "A killed officer kept custody of the player")
            local.releaseArrest()
            precondition(local.arrestingOfficer == nil && local.walkers.first { $0.id == patrol.id }?.health == 0)
            step(local, at: 35, suspect: suspect, active: false, seen: false)
            precondition(local.wantedLevel == 1, "Pausing advanced the wanted timer")
            step(local, at: 35, suspect: suspect, seen: false)
            precondition(local.wantedLevel == 0, "Thirty seconds out of sight failed to clear wanted")
        }
        print("PASS regional patrol, witnessed offence, pursuit, arrest availability, pose hold and evasion at 15/30/60/120 Hz")

        for hz in [15, 30, 60, 120] {
            let local = try NativeInstalledCivilianPopulation(graph: graph(), tables: tables(model: "fixture", police: 70),
                                                              models: officerModels, pedestrianTypes: types)
            step(local, at: 0, suspect: focus)
            let officer = local.walkers[0]
            let at = officer.feet - SIMD3(1.5, 0, 0)
            let target = NativeMeleeTargeting.Candidate(id: "offline-player", feet: SIMD3<Float>(at))
            local.reportPlayerGunfire(at, at: 0, loaded: { _ in true }, visible: { _, _ in true })
            var hits: [NativeInstalledCivilianPopulation.NightstickImpact] = []
            var arrestStarted = false
            for frame in 0...(3 * hz) {
                let time = 0.5 + Double(frame) / Double(hz)
                step(local, at: time, suspect: at, blocked: true)
                let impacts = local.advancePoliceNightsticks(at: time, target: target, strike: { model, index in
                    guard model == 280, index < 3 else { return nil }
                    return .init(clip: "fixture/swing\(index)", contact: 0.2, finish: 0.5,
                                 reach: 1.5, radius: 0.3, damage: Double(index + 1), finishesCombo: index == 2)
                }, visible: { _, _ in time < 0.65 || time > 0.85 })
                hits.append(contentsOf: impacts)
                if impacts.contains(where: \.knockdown) {
                    arrestStarted = local.beginArrest(near: at, at: time, visible: { _, _ in true },
                                                      clipDuration: { _, _ in 2.0 / 3.0 })
                    break
                }
            }
            precondition(hits.map(\.damage) == [2, 3], "Blocked contact was deferred or a swing fired twice at \(hz) Hz")
            precondition(hits.map(\.knockdown) == [false, true] && arrestStarted && local.hasActiveArrest)
            precondition(local.walkers.first { $0.id == officer.id }?.nightstickStrike == nil)
        }
        print("PASS visible nightstick combo, blocked marker consumption and capture from the last strike at 15/30/60/120 Hz")

        for hz in [15, 30, 60, 120] {
            let local = try NativeInstalledCivilianPopulation(graph: graph(), tables: tables(model: "fixture", police: 70),
                                                              models: officerModels, pedestrianTypes: types)
            step(local, at: 0, suspect: focus)
            let officer = local.walkers[0]
            let at = officer.feet - SIMD3(9, 0, 0)
            let target = NativeMeleeTargeting.Candidate(id: "offline-player", feet: SIMD3<Float>(at))
            let profile: (Int) -> NativeInstalledCivilianPopulation.PoliceSidearm? = { model in
                guard model == officer.model else { return nil }
                return .init(fireClip: "fixture/aimFire", loopStart: 0.1, fireTime: 0.2, loopEnd: 0.5,
                             reloadClip: "fixture/reload", reloadDuration: 0.8, capacity: 2, targetRange: 25)
            }
            local.reportPlayerGunfire(at, at: 0, loaded: { _ in true }, visible: { _, _ in true })
            step(local, at: 0.5, suspect: at, blocked: true)
            precondition(local.advancePoliceSidearms(at: 0.5, target: target, profile: { _ in nil },
                                                     visible: { _, _ in true }).isEmpty)
            precondition(local.advancePoliceSidearms(at: 0.5,
                target: .init(id: target.id, feet: target.feet - SIMD3(70, 0, 0)),
                profile: profile, visible: { _, _ in true }).isEmpty)
            precondition(!local.walkers[0].hasSidearmVisible, "Unsupported or out-of-range target entered aim")
            var fired: [Double] = []
            var reloading = false
            for frame in 0...(3 * hz) {
                let time = 0.5 + Double(frame) / Double(hz)
                step(local, at: time, suspect: at, blocked: true)
                let shots = local.advancePoliceSidearms(at: time, target: target, profile: profile,
                                                       visible: { _, _ in time < 0.6 || time >= 0.95 })
                if local.walkers[0].reaction?.clip == "fixture/reload" { reloading = true }
                precondition(shots.count <= 1 && shots.allSatisfy { $0.officer == officer.id && $0.target.id == target.id })
                if !shots.isEmpty { fired.append(time) }
            }
            precondition(fired.count >= 3 && fired[0] >= 1.15 - 1e-8 && reloading,
                         "Cover replayed a canceled gunshot or the original magazine did not refill at \(hz) Hz")
            precondition(fired[2] - fired[1] > 0.9, "Reload did not separate the two magazines")
            let downed = officer.feet - SIMD3(1, 0, 0)
            precondition(local.beginArrest(near: downed, at: 3.5, visible: { _, _ in true },
                                           clipDuration: { _, _ in 2.0 / 3.0 }))
            precondition(local.hasActiveArrest && !local.walkers[0].hasSidearmVisible)
            precondition(local.advancePoliceSidearms(at: 3.5, target: target, profile: profile,
                                                     visible: { _, _ in true }).isEmpty)
            precondition(local.hasActiveArrest, "Weapon switch cleared the custody pose")
        }
        print("PASS police sidearm admission, cover, magazines and custody handoff at 15/30/60/120 Hz")

        // Vision and gun range are three-dimensional. The ground pursuit's
        // floor-height restriction must not grant immunity above/below a cop.
        for hz in [15,30,60,120] {
            for height:Double in [-6,6,30] {
                let local=try NativeInstalledCivilianPopulation(graph:graph(),tables:tables(model:"fixture",police:70),
                                                                 models:officerModels,pedestrianTypes:types)
                step(local,at:0,suspect:focus)
                let officer=local.walkers[0],at=officer.feet+SIMD3(-9,0,height)
                let target=NativeMeleeTargeting.Candidate(id:"offline-player",feet:SIMD3<Float>(at))
                local.reportPlayerGunfire(at,at:0,loaded:{_ in true},visible:{_,_ in true})
                var rounds=0
                for frame in 0...hz {
                    let time=0.5+Double(frame)/Double(hz)
                    step(local,at:time,suspect:at,blocked:true)
                    rounds += local.advancePoliceSidearms(at:time,target:target,profile:{_ in
                        .init(fireClip:"fixture/fire",loopStart:0.1,fireTime:0.2,loopEnd:0.5,
                              reloadClip:"fixture/reload",reloadDuration:0.8,capacity:17,targetRange:25)
                    },visible:{_,_ in true}).count
                }
                precondition(height==30 ? rounds==0 && local.wantedLevel==0 : rounds>0 && local.wantedLevel==1,
                             "Vertical visibility/weapon range was replaced by a walking-floor cutoff")
            }
        }
        print("PASS above/below police vision and full3D weapon range at15/30/60/120 Hz")

        // The two nearest endpoint candidates form their own disconnected link.
        // The direct shortcut on the connected graph goes through a wall.
        let street = try graph(points: [SIMD2(29, 0), SIMD2(39, 0), SIMD2(39, 6), SIMD2(26, 6), SIMD2(26, 0),
                                        SIMD2(28, -1), SIMD2(28, 1)],
                               links: [[1, 4], [0, 2], [1, 3], [2, 4], [3, 0], [6], [5]])
        let lastSeen = SIMD3<Double>(24, 0, 1000)
        let hidden = SIMD3<Double>(23, -10, 1000)
        func crossesWall(_ from: SIMD3<Double>, _ to: SIMD3<Double>) -> Bool {
            let wall = 27.5
            guard (from.x > wall) != (to.x > wall) else { return false }
            let crossing = (wall - from.x) / (to.x - from.x)
            return from.y + (to.y - from.y) * crossing < 4
        }
        for hz in [15, 30, 60, 120] {
            let local = try NativeInstalledCivilianPopulation(graph: street, tables: tables(model: "fixture", police: 70),
                                                              models: officerModels, pedestrianTypes: types)
            var rejected = 0
            func update(_ time: Double, suspect: SIMD3<Double>, seen: Bool, seedOfficer: Bool = false) {
                local.step(time: time, focus: focus, hour: 12, weekend: false, area: 0, active: true,
                    ground: { point in !seedOfficer || (point.x >= 29 && point.y == 0) ? point : nil },
                    displaced: { feet, motion, _ in
                        let proposed = feet + motion
                        if crossesWall(feet, proposed) {
                            rejected += 1
                            return .init(feet: feet)
                        }
                        return .init(feet: proposed)
                    }, policeSuspect: suspect, policeModelLoaded: { _ in true }, policeSight: { _, _ in seen },
                    walkSpeed: { _ in 1.25 }, runSpeed: { _ in 3 }, lookDuration: { _ in 0 })
            }
            update(0, suspect: lastSeen, seen: true, seedOfficer: true)
            let patrol = local.walkers[0]
            precondition(patrol.model == 280 && patrol.feet == SIMD3(34, 0, 1000))
            local.reportPlayerGunfire(lastSeen, at: 0, loaded: { _ in true }, visible: { _, _ in true })
            update(0.5, suspect: lastSeen, seen: true)
            precondition(local.wantedLevel == 1)
            var previous = patrol.feet
            var furthestY = 0.0
            for frame in 1...(22 * hz) {
                update(0.5 + Double(frame) / Double(hz), suspect: hidden, seen: false)
                let feet = local.walkers.first { $0.id == patrol.id }!.feet
                precondition(!crossesWall(previous, feet), "The pursuing officer crossed a wall at \(hz) Hz")
                precondition(simd_distance(previous, feet) < 0.23, "An officer jumped to a path node")
                furthestY = max(furthestY, feet.y)
                previous = feet
            }
            precondition(rejected > 0 && furthestY > 4 && simd_distance(previous, lastSeen) < 1.45 &&
                         simd_distance(previous, hidden) > 8,
                         "The officer at \(previous) failed to reach the last known point via the detour at \(hz) Hz")
        }
        print("PASS obstacle-aware officer pursuit of the last known position at 15/30/60/120 Hz")
    }

    static func wantedEscalation() throws {
        var wanted = NativeOfflineWanted()
        wanted.record(.gunfire, at: 0, witnessed: true, immediate: false)
        wanted.advance(to: 0.49, policeNearby: false, sheltered: false)
        precondition(wanted.level == 0)
        wanted.advance(to: 0.5, policeNearby: false, sheltered: false)
        precondition(wanted.level == 1 && wanted.score == 70)
        wanted.record(.injury, actor: 1, at: 1, witnessed: false, immediate: false)
        wanted.record(.injury, actor: 1, at: 1.2, witnessed: true, immediate: true)
        wanted.record(.injury, actor: 1, at: 1.3, witnessed: true, immediate: true)
        wanted.advance(to: 1.5, policeNearby: true, sheltered: false)
        precondition(wanted.score == 75, "An upgraded report was counted again at its original deadline")
        for id: UInt64 in 2...4 { wanted.record(.officerInjury, actor: id, at: 2, witnessed: true, immediate: true) }
        precondition(wanted.level == 2 && wanted.score == 210 && wanted.pursuitLimit == 3)
        wanted.advance(to: 30, policeNearby: true, sheltered: false)
        precondition(wanted.score == 210, "Nearby police allowed the wanted score to decay")
        wanted.advance(to: 31, policeNearby: false, sheltered: false)
        precondition(wanted.score == 209)
        wanted.advance(to: 60, policeNearby: false, sheltered: true)
        precondition(wanted.level == 1 && wanted.score == 151)
        wanted.advance(to: 111, policeNearby: false, sheltered: true)
        precondition(wanted.level == 0)

        for hz in [15, 30, 60, 120] {
            let local = try NativeInstalledCivilianPopulation(graph: graph(segments: [24, 35, 46]),
                tables: tables(model: "fixture", police: 70), models: ["lapd1": 280, "fixture": 7],
                pedestrianTypes: [280: "COP", 7: "CIVMALE"])
            let focus = SIMD3<Double>(0, 0, 1000)
            func tick(_ time: Double, suspect: SIMD3<Double>, area: Int = 0, vehicleDoor: SIMD3<Double>? = nil) {
                local.step(time: time, focus: focus, hour: 12, weekend: false, area: area, active: true,
                    ground: { $0 }, displaced: { feet, motion, _ in .init(feet: vehicleDoor == nil ? feet : feet + motion) },
                    policeSuspect: suspect, policeVehicleDoor: vehicleDoor,
                    policeModelLoaded: { _ in true }, policeSight: { _, _ in true },
                    walkSpeed: { _ in 1.25 }, lookDuration: { _ in 0 })
            }
            tick(0, suspect: focus)
            let officer = local.walkers[0]
            let at = officer.feet - SIMD3(1, 0, 0)
            let knife = NativeMeleeEvent(weapon: 4, attack: 1, aside: nil, feet: SIMD3<Float>(at),
                                        heading: .pi / 2, range: 1.5, radius: 0.3, simulationTime: 0)
            precondition(local.strike(knife, damage: 20, at: 0, loaded: { _ in true }, visible: { _, _ in true },
                                      reportOffence: true, duration: { _ in 0.4 }))
            precondition(local.wantedLevel == 2)
            let target = NativeMeleeTargeting.Candidate(id: "offline-player", feet: SIMD3<Float>(at))
            var firingOfficers = Set<UInt64>()
            for frame in 1...(4 * hz) {
                let time = Double(frame) / Double(hz)
                tick(time, suspect: at)
                let shots = local.advancePoliceSidearms(at: time, target: target, profile: { _ in
                    .init(fireClip: "fixture/pistol", loopStart: 0.1, fireTime: 0.2, loopEnd: 0.5,
                          reloadClip: "fixture/reload", reloadDuration: 0.8, capacity: 7, targetRange: 30)
                }, visible: { _, _ in true })
                firingOfficers.formUnion(shots.map(\.officer))
            }
            precondition(firingOfficers.count == 3, "Two stars did not admit its available foot reinforcement at \(hz) Hz")
            _ = local.advancePoliceSidearms(at: 4, target: nil, profile: { _ in nil }, visible: { _, _ in true })
            let access = at
            let initialDistance = simd_distance(local.walkers[0].feet, access)
            for frame in 1...(2 * hz) {
                tick(4 + Double(frame) / Double(hz), suspect: at, vehicleDoor: access)
            }
            precondition(initialDistance > 0.8 && simd_distance(local.walkers[0].feet, access) < 0.45,
                         "The officer stopped at foot-pursuit distance from the vehicle door")
            precondition(!local.beginVehicleCapture(near: access, facing: officer.feet, landing: access, at: 6,
                clip: "fixture/door", pullClip: "fixture/pull", clipDuration: { _, _ in 1 }, visible: { _, _ in false }))
            precondition(!local.beginVehicleCapture(near: access, facing: officer.feet, landing: access, at: 6,
                clip: "fixture/door", pullClip: "fixture/pull", clipDuration: { _, name in name == "fixture/door" ? 0.5 : nil },
                visible: { _, _ in true }))
            precondition(local.beginVehicleCapture(near: access, facing: officer.feet, landing: access, at: 6,
                clip: "fixture/door", pullClip: "fixture/pull", clipDuration: { _, _ in 1 }, visible: { _, _ in true }))
            precondition(local.arrestingOfficer == officer.id && local.hasActiveArrest && !local.officerHoldingArrestAim)
            precondition(local.continueVehicleCapture(at: 6.5, clip: "fixture/pull", clipDuration: { _, _ in 1.2 }))
            precondition(local.walkers[0].reaction?.clip == "fixture/pull" && local.hasActiveArrest)
            local.releaseArrest()
            precondition(local.beginArrest(near: access, at: 6.8, visible: { _, _ in true }, clipDuration: { _, _ in 2.0 / 3.0 }))
            precondition(local.officerHoldingArrestAim)
            tick(6.9, suspect: at, area: 18)
            precondition(local.walkers.allSatisfy { !local.isPolice($0) } && local.wantedLevel == 2)
            local.clearWantedLevel()
            precondition(local.wantedLevel == 0)
        }
        print("PASS deduplicated incidents, gradual evasion, and live two-star reinforcements at 15/30/60/120 Hz")
    }

    static func explosiveWanted() throws {
        let player = SIMD3<Double>(20, 1, 1000)
        let blast = SIMD3<Float>(28, 1, 1000.9)
        func population(officerPositions: [Double] = [24, 27, 30]) throws -> NativeInstalledCivilianPopulation {
            let value = try NativeInstalledCivilianPopulation(graph: graph(segments: [22, 38, 51]),
                tables: tables(model: "missing", police: 0), models: ["lapd1": 280, "fixture": 7],
                pedestrianTypes: [280: "COP", 7: "CIVMALE"])
            value.enterArea(0, at: 0)
            for (index, x) in officerPositions.enumerated() {
                precondition(value.adoptPatrolDriver(generation: UInt64(index + 1), model: 280,
                    feet: SIMD3(x, 1, 1000), heading: 0, at: 0, ground: { $0 }) != nil)
            }
            return value
        }
        func explode(_ world: NativeInstalledCivilianPopulation, owner: SIMD3<Double>?, time: Double,
                     sees: Bool = false, damage: (SIMD3<Float>) -> Float) {
            world.applyExplosion(at: blast, player: owner, time: time, damage: damage, loaded: { _ in true },
                visible: { _, _ in sees }, duration: { _ in 0.3 })
        }

        let unrelated = try population()
        explode(unrelated, owner: nil, time: 0, sees: true) { _ in 20 }
        precondition(unrelated.walkers.allSatisfy { $0.health == 80 } && unrelated.wantedLevel == 0,
                     "An unrelated explosion must retain world damage without assigning a player offence")
        explode(unrelated, owner: player, time: 0.1, sees: true) { _ in 0 }
        precondition(unrelated.wantedLevel == 0, "A blast behind cover or outside its victim range should not be credited")

        let covert = try population()
        for index in 0..<4 {
            explode(covert, owner: player, time: Double(index) * 0.1) { $0.x == 24 ? 15 : 0 }
        }
        precondition(covert.walkers[0].health == 40 && covert.wantedLevel == 2 && covert.roadPursuitObservation == nil,
                     "Repeated injury must keep one offence and an unseen player must not be tracked from the blast")
        explode(covert, owner: player, time: 0.4) { $0.x == 27 ? 105 : 0 }
        precondition(covert.wantedLevel == 2 && covert.walkers[1].health == 0, "A distinct fatal offence should count after damage")
        explode(covert, owner: player, time: 0.5) { $0.x == 30 ? 105 : 0 }
        precondition(covert.wantedLevel == 3 && covert.roadPursuitObservation == nil,
                     "Distinct explosive offences should escalate without inventing a sighting")

        let witnessed = try population()
        explode(witnessed, owner: player, time: 0, sees: true) { $0.x == 27 ? 20 : 0 }
        precondition(witnessed.wantedLevel == 2 && witnessed.roadPursuitObservation == player,
                     "Dispatch should use the observed thrower position instead of the detonation location")
        print("PASS explosive damage ownership, cover, distinct offences, deduplication and separate suspect position")

        let localOwner = NativeInstalledCivilianPopulation.playerAttackOwner
        for hz in [15, 30, 60, 120] {
            for source in ["molotov", "stream", "ambient"] {
                let world = try population()
                let victim = world.walkers[0].id
                if source == "molotov" {
                    explode(world, owner: player, time: 0) { $0.x == 24 ? 15 : 0 }
                }
                func tick(_ frame: Int, flame: Bool = false, owner: String? = nil, submerged: Bool = false) {
                    world.step(time: Double(frame) / Double(hz), focus: player, hour: 12, weekend: false,
                        active: true, ground: { _ in nil }, policeSuspect: player, policeModelLoaded: { _ in true },
                        policeSight: { _, _ in false }, walkSpeed: { _ in nil }, lookDuration: { _ in 0 },
                        hazardContact: { feet in
                            .init(flame: flame && feet.x == 24, gas: false, submerged: submerged, flameSource: owner)
                        }, reactionDuration: { _, _ in 0.3 })
                }
                tick(0)
                if source == "stream" {
                    world.applyFireStream(weapon: 37, elapsed: 0.05, source: localOwner) { $0.id == victim }
                    precondition(world.wantedScore == 0, "Ignition alone must not count as an injury")
                } else {
                    tick(1, flame: true, owner: source == "molotov" ? localOwner : "third-party")
                    if source == "ambient" {
                        world.applyFireStream(weapon: 37, elapsed: 0.05, source: localOwner) { $0.id == victim }
                    }
                }
                for frame in 2...(hz / 2) { tick(frame) }
                let expectedInjury = source == "ambient" ? 0 : 180
                precondition(world.walkers[0].health < 100 && world.wantedScore == expectedInjury,
                             "Burn injury was double-counted, lost its owner, or was wrongly credited at \(hz) Hz")
                for frame in (hz / 2 + 1)...(hz * 5) { tick(frame) }
                let expectedFatality = source == "ambient" ? 0 : 400
                precondition(world.walkers[0].health == 0 && world.wantedScore == expectedFatality,
                             "Fatal burn did not preserve its source after leaving the flame")
                precondition(world.roadPursuitObservation == nil, "An unseen thrower was tracked from a burn location")
            }
        }
        print("PASS ground and stream ignition ownership, delayed lethal damage, no duplicate impact credit and no takeover of existing fire at 15/30/60/120 Hz")

        let injured = try population(officerPositions: [24])
        let unseen = try population(officerPositions: [45])
        explode(injured, owner: player, time: 0) { _ in 15 }
        explode(unseen, owner: player, time: 0) { _ in 15 }
        injured.applyFireStream(weapon: 37, elapsed: 0.1, source: localOwner) { _ in true }
        for tick in 0...180 {
            let time = Double(tick) / 60
            for scene in [injured, unseen] {
                scene.step(time: time, focus: player, hour: 12, weekend: false, active: true, ground: { _ in nil },
                    policeSuspect: player, roadPolice: .init(nearby: scene === unseen && time < 2),
                    policeModelLoaded: { _ in true }, policeSight: { _, _ in false }, walkSpeed: { _ in 0 },
                    runSpeed: { _ in 0 }, lookDuration: { _ in nil },
                    hazardContact: { _ in .init(flame: false, gas: false, submerged: false) })
            }
            if tick == 105 {
                precondition(injured.walkers[0].burning && injured.wantedScore == 180,
                             "A nearby living officer must prevent decay while occupied by a fire reaction")
                precondition(unseen.wantedScore == 180 && unseen.roadPursuitObservation == nil,
                             "An occluded cruiser must prevent decay without giving away the player's position")
            }
        }
        precondition(injured.wantedScore == 180 && unseen.wantedScore < 180,
                     "Wanted decay should resume when the last nearby officer or cruiser leaves")
        print("PASS nearby living officers and occluded cruisers stop decay without creating a sighting")
    }

    static func patrolHandoff() throws {
        let population = try NativeInstalledCivilianPopulation(graph: graph(segments: [22, 38]),
            tables: tables(model: "fixture", police: 70), models: ["lapd1": 280, "swat": 285, "fixture": 7],
            pedestrianTypes: [280: "COP", 285: "COP", 7: "CIVMALE"])
        let focus = SIMD3<Double>(0, 0, 1000)
        func step(_ time: Double, area: Int = 0) {
            population.step(time: time, focus: focus, hour: 12, weekend: false, area: area, active: true,
                ground: { $0 }, displaced: { feet, motion, _ in .init(feet: feet + motion) },
                policeSuspect: focus, policeModelLoaded: { _ in true }, policeSight: { _, _ in true },
                walkSpeed: { _ in 1.25 }, runSpeed: { _ in 3 }, lookDuration: { _ in 0 })
        }
        step(0)
        let doorway = SIMD3<Double>(23, 1, 1000)
        precondition(!population.canAdoptPatrolDriver(generation: 12, model: 280, feet: doorway, heading: -.pi / 2,
            at: 0, ground: { _ in nil }), "A missing sidewalk cannot admit an officer")
        precondition(population.adoptPatrolDriver(generation: 12, model: 7, feet: doorway, heading: -.pi / 2,
            at: 0, ground: { $0 }) == nil, "A civilian cannot take the police handoff")
        let before = population.walkers.count
        precondition(population.canAdoptPatrolDriver(generation: 12, model: 280, feet: doorway, heading: -.pi / 2,
            at: 0, ground: { $0 }) && population.walkers.count == before, "Preflight cannot create a pedestrian")
        let id = population.adoptPatrolDriver(generation: 12, model: 280, feet: doorway, heading: -.pi / 2, at: 0, ground: { $0 })!
        precondition(population.adoptPatrolDriver(generation: 12, model: 280, feet: doorway, heading: -.pi / 2,
            at: 0, ground: { $0 }) == nil && population.dismountedPatrolSkins == [280], "The same unit dismounted twice")
        let joined = population.walkers.first { $0.id == id }!
        precondition(joined.feet == doorway && joined.threat == nil && !joined.escapedVehicle,
                     "Dismount snapped the officer to a path or gave the officer a fleeing task")
        population.reportPlayerGunfire(focus, at: 0, loaded: { _ in true }, visible: { _, _ in true })
        for frame in 1...120 { step(Double(frame) / 60) }
        let pursuing = population.walkers.first { $0.id == id }!
        precondition(simd_distance(pursuing.feet, focus) < simd_distance(doorway, focus) - 2,
                     "A dismounted officer did not join the normal foot pursuit")
        let specialist = population.adoptPatrolDriver(generation: 13, model: 285, feet: doorway, heading: -.pi / 2,
            at: 2, minimumWantedLevel: 4, ground: { $0 })!
        precondition(population.dismountedPatrolSkins.contains(285), "The specialist lost its dispatch identity on foot")
        precondition(!population.beginArrest(near: doorway, at: 2, visible: { _, _ in true },
            clipDuration: { model, _ in model == 285 ? 1 : nil }), "A specialist arrested below the assigned tier")
        precondition(population.walkers.contains { $0.id == specialist && $0.feet == doorway },
                     "Reducing the response removed the existing officer")
        step(2.1, area: 18)
        precondition(population.dismountedPatrolSkins.isEmpty, "Leaving the exterior kept the old scene's officer")
        print("PASS one supported mounted-to-foot patrol handoff, pursuit and area retirement")
    }

    static func main() throws {
        // PC hostile-pedestrian damage is adjusted for the player before
        // armour; the saved native vitals must retain its fractional loss.
        let pistol=NativeInstalledCivilianPopulation.damageToPlayer(25)
        precondition(pistol==8.25)
        var unarmoured=NativeInstalledWalkResume.Vitals(health:100,armour:0,damageRemainder:0)
        var armoured=NativeInstalledWalkResume.Vitals(health:100,armour:10,damageRemainder:0)
        for _ in 0..<4 {
            unarmoured=unarmoured.damaging(pistol,bypassArmour:false)
            armoured=armoured.damaging(pistol,bypassArmour:false)
        }
        precondition(unarmoured.health==67 && unarmoured.damageRemainder==0)
        precondition(armoured.health==77 && armoured.armour==0 && armoured.damageRemainder==0)
        precondition(abs(NativeInstalledCivilianPopulation.damageToPlayer(20)-6.6)<0.000001)
        for value in [Double.nan,.infinity,-.infinity,-1,0,Double.greatestFiniteMagnitude] {
            precondition(NativeInstalledCivilianPopulation.damageToPlayer(value)==0)
        }
        print("PASS original player pedestrian-damage factor, Float boundary, health and armour accumulation")
        try explosiveWanted()
        try patrolHandoff()
        try policeResponse()
        try wantedEscalation()
        // Population.cpp at community reference353a8eee: interior eligibility,
        // not retail execution, shop staffing or the complete population AI.
        let denied=["cop","gang1","gang2","gang3","gang4","gang5","gang6","gang7","gang8","gang9","gang10","dealer","medic","fireman","criminal","bum","prostitute"]
        func population(_ type:String?) throws -> NativeInstalledCivilianPopulation {
            try .init(graph:graph(),tables:tables(model:"fixture"),models:["fixture":7],pedestrianTypes:type.map{[7:$0]} ?? [:])
        }
        func step(_ pop:NativeInstalledCivilianPopulation,time:Double=0,area:Int,active:Bool=true,
                  running:Bool=true, floor: (SIMD3<Double>) -> SIMD3<Double>? = { $0 },
                  displaced: NativeInstalledCivilianPopulation.Displacement? = nil) {
            pop.step(time:time,focus:SIMD3(0,0,1000),hour:23,weekend:false,area:area,active:active,
                     ground:floor,displaced:displaced,walkSpeed:{_ in 1},runSpeed:{_ in running ? 3 : nil},lookDuration:{_ in 0})
        }
        for type in denied {
            let inside=try population(type);step(inside,area:18)
            precondition(inside.walkers.isEmpty,"Denied type admitted indoors: \(type)")
            let outside=try population(type);step(outside,area:0)
            precondition(outside.walkers.count==1,"Indoor policy incorrectly changed outdoor admission: \(type)")
        }
        let escape = try population("civmale")
        escape.enterArea(0, at: 0)
        let doorway = SIMD3<Double>(34, 0.6, 1000)
        let danger = SIMD3<Double>(29, 0.6, 1000)
        let pulled = try population("civmale")
        pulled.enterArea(0, at: 0)
        precondition(!pulled.canAdoptPulledDriver(model: 37, feet: doorway, heading: 0, at: 0, ground: { _ in nil }))
        precondition(pulled.canAdoptPulledDriver(model: 37, feet: doorway, heading: 0, at: 0, ground: { $0 }))
        precondition(pulled.walkers.isEmpty, "A clearance probe must not create a pedestrian")
        let wounded = pulled.adoptPulledDriver(model: 37, feet: doorway, heading: 0, danger: danger,
            health: 48, clip: "fixture/pulled", length: 1, at: 0, ground: { $0 }, duration: { _ in 0.6 })!
        let corpsePosition = doorway + SIMD3(0, 0.6, 0)
        let corpse = pulled.adoptPulledDriver(model: 37, feet: corpsePosition, heading: 0, danger: danger,
            health: 0, clip: "fixture/pulled", length: 1, at: 0, ground: { $0 }, duration: { _ in 0.6 })!
        let woundedAtDoor = pulled.walkers.first { $0.id == wounded }!
        precondition(woundedAtDoor.feet == doorway && woundedAtDoor.health == 48 &&
                     woundedAtDoor.isDown && woundedAtDoor.reaction?.elapsed == 1)
        for frame in 1...198 {
            step(pulled, time: Double(frame) / 60, area: 0, displaced: { feet, motion, _ in .init(feet: feet + motion) })
        }
        let fleeing = pulled.walkers.first { $0.id == wounded }!
        let dead = pulled.walkers.first { $0.id == corpse }!
        precondition(fleeing.feet.x > doorway.x && fleeing.reaction == nil && fleeing.health == 48,
                     "A wounded driver should recover and flee without resetting health")
        precondition(dead.feet == corpsePosition && dead.health == 0 && dead.reaction?.clip == "fixture/pulled",
                     "A pulled-out corpse must remain at the door with no get-up")
        let reported = try population("cop")
        reported.enterArea(0, at: 0)
        reported.reportSeatedDriverShot(generation: 17, officer: true, from: danger, at: 0, loaded: { _ in true },
                                         visible: { _, _ in false })
        let score = reported.wantedScore
        precondition(score > 0, "A seated officer hit should be reported immediately")
        reported.reportSeatedDriverShot(generation: 17, officer: true, from: danger, at: 0.1, loaded: { _ in true },
                                         visible: { _, _ in false })
        precondition(reported.wantedScore == score, "One road driver should not report the same offence again")
        reported.reportSeatedDriverShot(generation: 18, officer: true, from: danger, at: 0.2, loaded: { _ in true },
                                         visible: { _, _ in false })
        precondition(reported.wantedScore > score, "A different road driver should retain a distinct offence")
        precondition(escape.adoptEscapedDriver(model: 37, feet: doorway, heading: .pi / 2, danger: danger, at: 0, ground: { _ in nil }) == nil,
                     "Missing verified geometry must leave the driver with the vehicle")
        precondition(escape.adoptEscapedDriver(model: 37, feet: doorway, heading: .pi / 2, danger: danger, at: 0,
            ground: { SIMD3($0.x, $0.y, $0.z - 4) }) == nil, "A lower floor is not the escape route")
        let escapedID = escape.adoptEscapedDriver(model: 37, feet: doorway, heading: .pi / 2, danger: danger,
                                                  health: 48, at: 0, ground: { $0 })!
        let adopted = escape.walkers.first { $0.id == escapedID }!
        let transferredDemand = escape.pedestrianPageDemand(near: doorway)
        precondition(transferredDemand.escaping == [37], "The driver must keep its model page after leaving its seat")
        precondition(adopted.model == 37 && adopted.feet == doorway && adopted.heading == .pi / 2 &&
                     adopted.threat?.origin == danger && adopted.health == 48,
                     "Preserve the model, health, and real door landing through ownership transfer")
        for frame in 1...120 {
            step(escape, time: Double(frame) / 60, area: 0, displaced: { feet, motion, _ in .init(feet: feet + motion) })
        }
        let fled = escape.walkers.first { $0.id == escapedID }!
        precondition(fled.feet.x > doorway.x + 2 && fled.runBlend > 0.7, "An escaped driver must flee through the pedestrian simulation")
        step(escape, time: 5.01, area: 0)
        let ordinaryDemand = escape.pedestrianPageDemand(near: fled.feet)
        precondition(ordinaryDemand.escaping.isEmpty && ordinaryDemand.nearby.first == 37,
                     "A finished escape returns to ordinary distance-ordered streaming")
        escape.enterArea(3, at: 6)
        precondition(escape.walkers.isEmpty && escape.adoptEscapedDriver(model: 37, feet: doorway, heading: 0,
            danger: danger, at: 6, ground: { $0 }) == nil, "An exterior exit must not populate the active interior")
        let unknown=try population(nil);step(unknown,area:18);precondition(unknown.walkers.isEmpty)
        step(unknown,time:1,area:0);precondition(unknown.walkers.count==1)
        for hz in [15,30,60,120] {
            let blockedEscape = try NativeInstalledCivilianPopulation(graph: graph(segments: [30, 45]),
                tables: tables(model: "fixture"), models: ["fixture": 7])
            blockedEscape.enterArea(0, at: 0)
            let driver = blockedEscape.adoptEscapedDriver(model: 37, feet: doorway, heading: -.pi,
                danger: danger, at: 0, ground: { $0 })!
            for frame in 0...(3 * hz) {
                step(blockedEscape, time: Double(frame) / Double(hz), area: 0, displaced: { feet, motion, _ in
                    let proposed = feet + motion
                    if feet.x >= 33, proposed.x < 34.12, proposed.y < 0.54 { return .init(feet: feet) }
                    return .init(feet: proposed)
                })
            }
            let rerouted = blockedEscape.walkers.first { $0.id == driver }!
            precondition(rerouted.feet.x > 36 && rerouted.link.start.x >= 45,
                         "A blocked door-to-pavement path needs a reachable alternate link at \(hz) Hz: \(rerouted.feet)")

            let pop=try population("civmale");step(pop,area:18)
            precondition(pop.walkers.count==1);let first=pop.walkers[0].id
            // No simulation step: this is the renderer's area-change notification.
            pop.enterArea(15,at:1/Double(hz));precondition(pop.walkers.isEmpty)
            step(pop,time:2/Double(hz),area:15);precondition(pop.walkers.count==1 && pop.walkers[0].id>first)
            let second=pop.walkers[0].id
            step(pop,time:3/Double(hz),area:15,active:false);precondition(pop.walkers.count==1)
            pop.enterArea(15,at:4/Double(hz));precondition(pop.walkers[0].id==second)
            step(pop,time:5/Double(hz),area:18,active:false);precondition(pop.walkers.isEmpty)
            step(pop,time:6/Double(hz),area:18);precondition(pop.walkers.count==1 && pop.walkers[0].id>second)
        }
        let invalid=try population("civmale");step(invalid,time:.nan,area:18);step(invalid,area:18)
        precondition(invalid.walkers.count==1)
        for hz in [15,30,60,120] {
            let rate=Double(hz), pop=try population("civmale")
            step(pop,area:0)
            let before=pop.walkers[0]
            pop.hearGunfire(from:before.feet+SIMD3(36,0,0),at:0)
            pop.hearGunfire(from:before.feet+SIMD3(0,0,9),at:0)
            pop.hearGunfire(from:SIMD3(.infinity,0,1000),at:0)
            precondition(pop.walkers[0].threat==nil,"Distant, different-floor or invalid shot alerted the actor")
            let shot=before.feet+SIMD3(8,0,0)
            pop.hearGunfire(from:shot,at:0)
            step(pop,time:1/rate,area:0)
            let turning=pop.walkers[0]
            precondition(turning.link.to==before.link.from && turning.feet==before.feet,
                         "The actor must turn without teleporting when a shot comes from ahead")
            precondition(abs(turning.heading-before.heading)<=4/rate+1e-8,"The heading changed instantaneously")
            for frame in 2...(hz*2) { step(pop,time:Double(frame)/rate,area:0) }
            let running=pop.walkers[0]
            precondition(running.feet.x<before.feet.x-3 && running.runBlend>0.9,
                         "A nearby shot must cause a sustained run away along the loaded path")
            let beforeBlocked=running.feet
            step(pop,time:2+1/rate,area:0,floor:{_ in nil})
            precondition(pop.walkers[0].feet==beforeBlocked,"Fleeing crossed an unavailable floor")
            pop.hearGunfire(from:shot,at:2.1)
            step(pop,time:5.2,area:0)
            precondition(pop.walkers[0].threat != nil,"A later accepted shot did not refresh the reaction")
            step(pop,time:7.2,area:0)
            precondition(pop.walkers[0].threat==nil,"The civilian did not return to ordinary routing")
            precondition(pop.receiveDamage(id:before.id,from:shot,damage:30,at:7.2,duration:{_ in nil}),
                         "An unavailable clip suppressed a confirmed civilian hit")
            precondition(pop.walkers[0].health==70 && pop.walkers[0].threat != nil)
            precondition(pop.receiveDamage(id:before.id,from:shot,damage:70,at:7.3,duration:{_ in nil}))
            precondition(pop.walkers[0].health==0 && pop.walkers[0].threat==nil)
            let corpse=pop.walkers[0].feet
            step(pop,time:8,area:0)
            precondition(pop.walkers.first { $0.id==before.id }?.feet==corpse,"A civilian without a death clip kept walking")
            step(pop,time:20,area:0)
            precondition(!pop.walkers.contains { $0.id==before.id },"An unavailable clip prevented timely body retirement")
        }
        for hz in [15, 30, 60, 120] {
            let pop = try population("civmale")
            step(pop, area: 0, displaced: { _, _, _ in nil })
            precondition(pop.walkers.isEmpty, "A pedestrian spawned where the standing capsule did not fit")
            step(pop, time: 1.5, area: 0)
            let start = pop.walkers[0]
            let direction = start.link.end.x > start.link.start.x ? 1.0 : -1.0
            let wall = start.feet.x + direction * 0.27
            let sweep: NativeInstalledCivilianPopulation.Displacement = { feet, motion, stance in
                guard case .standing = stance else { preconditionFailure("An ordinary walker used the downed capsule") }
                var accepted = feet + motion
                accepted.x = direction > 0 ? min(wall, accepted.x) : max(wall, accepted.x)
                return .init(feet: accepted)
            }
            for frame in 1...hz {
                step(pop, time: 1.5 + Double(frame) / Double(hz), area: 0, displaced: sweep)
            }
            let stopped = pop.walkers[0]
            precondition(abs(stopped.feet.x - wall) < 1e-8 && abs(stopped.travelled - start.travelled - 0.27) < 1e-8)
            precondition(abs(stopped.animationTime - start.animationTime - 0.27) < 1e-8 && stopped.walkingVelocity == .zero)
            precondition(stopped.walkBlend < 0.02, "The stopped pedestrian kept its walking blend")
            for frame in (hz + 1)...(2 * hz) {
                step(pop, time: 1.5 + Double(frame) / Double(hz), area: 0,
                     displaced: { feet, motion, _ in .init(feet: feet + motion) })
            }
            let resumed = pop.walkers[0]
            precondition(abs(resumed.feet.x - wall - direction) < 1e-8 &&
                         abs(resumed.animationTime - start.animationTime - 1.27) < 1e-8)
        }
        print("PASS standing clearance, partial path travel, stopped gait and resumed walking at 15/30/60/120 Hz")
        let fallback=try population("civmale");step(fallback,area:0)
        let seed=fallback.walkers[0].feet
        fallback.hearGunfire(from:seed+SIMD3(8,0,0),at:0)
        for frame in 1...120 {
            step(fallback,time:Double(frame)/60,area:0,running:false)
        }
        precondition(fallback.walkers[0].feet.x<seed.x-1 && fallback.walkers[0].runBlend==0,
                     "A missing run clip should preserve safe movement with the actor's walking gait")
        print("PASS indoor admission, area lifetime, and civilian gunfire reactions at 15/30/60/120 Hz")

        for hz in [15, 30, 60, 120] {
            let pop = try population("civilian")
            func advance(_ tick: Int, flame: Bool = false, gas: Bool = false, submerged: Bool = false) {
                pop.step(time: Double(tick) / Double(hz), focus: SIMD3(0, 0, 1000), hour: 23, weekend: false,
                         active: true, ground: { $0 }, walkSpeed: { _ in 1 }, runSpeed: { _ in 3 },
                         lookDuration: { _ in nil }, hazardContact: { _ in .init(flame: flame, gas: gas, submerged: submerged) },
                         reactionDuration: { _, name in ["ped/gas_cwr": 0.8, "ped/ko_shot_front": 0.9][name] })
            }
            advance(0)
            let id = pop.walkers[0].id
            func walker() -> NativeInstalledCivilianPopulation.Walker { pop.walkers.first { $0.id == id }! }
            let start = walker().feet
            for tick in 1...hz { advance(tick, gas: true) }
            precondition(walker().reaction?.clip == "ped/gas_cwr" && walker().health < 100)
            precondition(simd_distance(start, walker().feet) <= 1 / Double(hz))
            advance(hz + 1, flame: true, gas: true)
            precondition(walker().burning && walker().reaction == nil)
            let beforeFire = walker().health
            for tick in (hz + 2)...(2 * hz) { advance(tick) }
            precondition(walker().burning && walker().runBlend > 0.5)
            precondition((beforeFire - walker().health) > 18)
            let beforeWater = walker().health
            for tick in (2 * hz + 1)...(3 * hz) { advance(tick, flame: true, gas: true, submerged: true) }
            precondition(!walker().burning && walker().reaction == nil && walker().health == beforeWater)
            for tick in (3 * hz + 1)...(8 * hz) { advance(tick, flame: true) }
            precondition(walker().health == 0 && !walker().burning && walker().isDown)
            precondition(walker().reaction?.clip == "ped/ko_shot_front" && walker().threat == nil)
        }
        print("PASS civilian choking, moving fire damage, water extinguishing and death at 15/30/60/120 Hz")

        for hz in [15, 30, 60, 120] {
            let pop = try population("civilian")
            step(pop, area: 0)
            let id = pop.walkers[0].id
            pop.applyFireStream(weapon: 37, elapsed: 1 / Double(hz), reaches: { _ in false })
            precondition(!pop.walkers[0].burning)
            pop.applyFireStream(weapon: 37, elapsed: 1 / Double(hz), reaches: { $0.id == id })
            precondition(pop.walkers[0].burning && pop.walkers[0].health == 100)
            for tick in 1...hz {
                pop.step(time: Double(tick) / Double(hz), focus: SIMD3(0, 0, 1000), hour: 23, weekend: false,
                         active: true, ground: { $0 }, walkSpeed: { _ in 1 }, runSpeed: { _ in 3 },
                         lookDuration: { _ in nil }, hazardContact: { _ in .init(flame: false, gas: false, submerged: false) })
            }
            precondition(pop.walkers[0].health < 82 && pop.walkers[0].runBlend > 0.5)
            let elapsed = 1 / Double(hz)
            for _ in 0..<hz { pop.applyFireStream(weapon: 42, elapsed: elapsed, reaches: { _ in false }) }
            precondition(pop.walkers[0].burning)
            for _ in 0..<(hz / 2 - 1) { pop.applyFireStream(weapon: 42, elapsed: elapsed, reaches: { $0.id == id }) }
            precondition(pop.walkers[0].burning)
            for _ in 0..<3 { pop.applyFireStream(weapon: 42, elapsed: elapsed, reaches: { $0.id == id }) }
            precondition(!pop.walkers[0].burning)
        }
        print("PASS civilian stream ignition, sustained burn, and accumulated extinguishing at 15/30/60/120 Hz")

        let witnesses = try NativeInstalledCivilianPopulation(graph: graph(segments: [24, 34, 44, 56]),
            tables: tables(model: "fixture"), models: ["fixture": 7])
        for time in [0.0, 1.5, 3.0, 4.5] {
            witnesses.step(time: time, focus: SIMD3(0, 0, 1000), hour: 23, weekend: false, active: true,
                           ground: { $0 }, walkSpeed: { _ in nil }, lookDuration: { _ in 0 })
        }
        let actors = witnesses.walkers.sorted { $0.feet.x < $1.feet.x }
        precondition(actors.count == 4)
        let victim = actors[1]
        let attack = NativeMeleeEvent(weapon: 0, attack: 1, aside: nil, feet: SIMD3<Float>(victim.feet) - SIMD3(0, 0.8, 0),
                                     heading: 0, range: 1.5, radius: 0.3, simulationTime: 4.5)
        precondition(!witnesses.strike(attack, damage: 25, at: 4.5, loaded: { _ in true },
                                       visible: { _, _ in false }, duration: { _ in nil }))
        precondition(witnesses.walkers.allSatisfy { $0.health == 100 && $0.threat == nil })
        precondition(witnesses.strike(attack, damage: 25, at: 4.5, loaded: { _ in true },
                                      visible: { from, _ in from.x < 45 }, duration: { _ in 0.5 }))
        let affected = witnesses.walkers.sorted { $0.feet.x < $1.feet.x }
        precondition(affected[0].health == 100 && affected[0].threat?.expires == 9.5)
        precondition(affected[1].health == 75 && affected[1].reaction != nil)
        precondition(affected[2].threat == nil && affected[3].threat == nil)
        print("PASS confirmed melee witnesses, intervening cover and distance")

        func poseDuration(_ name: String) -> Double? {
            if name == "ped/ko_skid_front" { return 0.3 }
            if name == "ped/getup" { return 0.4 }
            return nil
        }
        var restingDistances: [Double] = []
        for hz in [15,30,60,120] {
            let rate = Double(hz), vehicleHit = try population("civmale")
            step(vehicleHit, area: 0)
            let struck = vehicleHit.walkers[0]
            let impactSource = struck.feet + SIMD3(sin(struck.heading) * 2, cos(struck.heading) * 2, 0)
            let impact = NativeInstalledCivilianPopulation.VehicleImpact(body: 42, speed: 9, direction: SIMD3(0, 1, 0.3))
            var clear = false
            let move: NativeInstalledCivilianPopulation.Displacement = { feet, motion, stance in
                switch stance {
                case .down(let source, let falling): precondition(source == 42 && !falling)
                case .standing: if !clear { return nil }
                }
                return .init(feet: feet + motion)
            }
            precondition(vehicleHit.receiveDamage(id: struck.id, from: impactSource, damage: 70, at: 0.01,
                                                 vehicleImpact: impact, duration: poseDuration))
            precondition(vehicleHit.walkers[0].reaction?.clip == "ped/ko_skid_front" && vehicleHit.walkers[0].isDown)
            for frame in 1...(hz * 2 / 5) { step(vehicleHit, time: Double(frame) / rate, area: 0, displaced: move) }
            let resting = vehicleHit.walkers[0]
            let distance = resting.feet.y - struck.feet.y
            restingDistances.append(distance)
            precondition(abs(distance - 5.4 * (1 - exp(-1.5)) / 5) < 1e-8 && resting.feet.z == struck.feet.z)
            precondition(resting.reaction?.clip == "ped/ko_skid_front" && resting.isDown,
                         "The actor started getting up without clearance")
            precondition(vehicleHit.receiveDamage(id: struck.id, from: impactSource, damage: 1, at: 0.4,
                                                 duration: { _ in 0.5 }))
            precondition(vehicleHit.walkers[0].isDown && vehicleHit.walkers[0].reaction?.clip == "ped/ko_skid_front",
                         "An ordinary follow-up hit replaced the down pose with an upright flinch")
            clear = true
            let nextFrame = hz * 2 / 5 + 1
            step(vehicleHit, time: Double(nextFrame) / rate, area: 0, displaced: move)
            let recovery = vehicleHit.walkers[0]
            precondition(recovery.reaction?.clip == "ped/getup" && recovery.reaction?.priorPose?.clip == "ped/ko_skid_front")
            precondition(recovery.feet == resting.feet, "Getting up teleported the displaced actor")
            clear = false
            let blockedFrame = nextFrame + hz / 2
            for frame in (nextFrame + 1)...blockedFrame {
                step(vehicleHit, time: Double(frame) / rate, area: 0, displaced: move)
            }
            precondition(vehicleHit.walkers[0].isDown && vehicleHit.walkers[0].reaction?.clip == "ped/ko_skid_front",
                         "The actor finished getting up under a newly arrived chassis")
            clear = true
            for frame in (blockedFrame + 1)...(hz * 3) {
                let before = vehicleHit.walkers[0].feet
                step(vehicleHit, time: Double(frame) / rate, area: 0, displaced: move)
                precondition(simd_distance(vehicleHit.walkers[0].feet, before) <= 3 / rate + 0.020001,
                             "Returning to the path exceeded animation speed")
            }
            let recovered = vehicleHit.walkers[0]
            precondition(!recovered.isDown && recovered.reaction == nil && recovered.health == 29)
            precondition(!recovered.displacedFromRoute && abs(recovered.feet.y - struck.feet.y) <= 0.02)
            let source = recovered.feet + SIMD3(sin(recovered.heading) * 2, cos(recovered.heading) * 2, 0)
            precondition(vehicleHit.receiveDamage(id: struck.id, from: source, damage: 50, at: 3,
                                                 vehicleImpact: impact, duration: poseDuration))
            for frame in (hz * 3 + 1)...(hz * 4) { step(vehicleHit, time: Double(frame) / rate, area: 0, displaced: move) }
            let corpse = vehicleHit.walkers[0]
            precondition(corpse.reaction?.clip == "ped/ko_skid_front" && corpse.health == 0)
            precondition(corpse.feet.y > recovered.feet.y + 0.8 && corpse.slide == nil)
        }
        precondition(restingDistances.max()! - restingDistances.min()! < 1e-8)
        print("PASS vehicle knockdown travel at 15/30/60/120 Hz, blocked recovery, gait-limited path return and fatal contact")

        for hz in [15,30,60,120] {
            let rate = Double(hz), pop = try population("civmale")
            step(pop, area: 0)
            let struck = pop.walkers[0]
            let lower = struck.feet.z - 10
            let front = struck.feet + SIMD3(sin(struck.heading), cos(struck.heading), 0)
            let impact = NativeInstalledCivilianPopulation.VehicleImpact(body: 42, speed: 9, direction: SIMD3(0, 1, 0))
            let move: NativeInstalledCivilianPopulation.Displacement = { feet, motion, stance in
                let next = feet + motion
                switch stance {
                case .down:
                    if next.z <= lower { return .init(feet: SIMD3(next.x, next.y, lower)) }
                    return .init(feet: next, supported: next.y - struck.feet.y < 0.2)
                case .standing:
                    return next.z == lower ? .init(feet: next) : nil
                }
            }
            precondition(pop.receiveDamage(id: struck.id, from: front, damage: 35, at: 0, vehicleImpact: impact, duration: poseDuration))
            var wasAirborne = false
            var landed: Double?
            for frame in 1...(2 * hz) {
                let time = Double(frame) / rate
                step(pop, time: time, area: 0, displaced: move)
                let walker = pop.walkers[0]
                if walker.slide?.verticalSpeed != nil {
                    wasAirborne = true
                    precondition(walker.isDown && walker.reaction?.clip == "ped/ko_skid_front")
                    precondition(walker.health == 65 && walker.feet.z > lower)
                } else if wasAirborne && landed == nil {
                    landed = time
                    precondition(walker.feet.z == lower && walker.health < 65 && walker.health > 30)
                }
            }
            let recovered = pop.walkers[0]
            precondition(landed.map { (1.0...1.19).contains($0) } == true && !recovered.isDown)
            precondition(recovered.feet.z == lower && recovered.displacedFromRoute,
                         "Recovery must not snap back onto the elevated old route")
        }
        print("PASS ledge fall, landing damage, knockdown held in air and lower-floor recovery at 15/30/60/120 Hz")
    }
}
