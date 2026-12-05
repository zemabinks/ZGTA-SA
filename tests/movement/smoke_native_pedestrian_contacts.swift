// SPDX-License-Identifier: AGPL-3.0-only
import simd

@main enum PedestrianContactTest {
    static func main() {
        let world = SwiftRapierWorld()!
        let bodies = NativeAmbientPedestrianBodies(world: world)
        let walkerID = UInt64(UInt16.max) + 1
        let near = SIMD3<Double>(3, 0, 0)
        let remote = SIMD3<Double>(0, 40, 0)
        func contact(at feet: SIMD3<Double>) -> Set<UInt64> {
            let center = SwiftRapierWorld.gtaToRapier(SIMD3<Float>(feet) + SIMD3(0, 0, 0.9))
            return Set(world.intersections(center: center, halfHeight: 0.4, radius: 0.2).map(\.id))
        }

        bodies.synchronizeInstalled([(walkerID, near), (walkerID + 1, remote)], near: .zero, enabled: true)
        precondition(world.step())
        let initial = bodies.colliders
        precondition(initial.count == 1 && contact(at: near) == initial && contact(at: remote).isEmpty)

        let moved = SIMD3<Double>(4, 0, 0)
        bodies.synchronizeInstalled([(walkerID, moved)], near: .zero, enabled: true)
        precondition(world.step())
        precondition(contact(at: near).isEmpty && contact(at: moved) == initial && bodies.colliders == initial)

        let playerQuery = NativeRapierCharacterQueries(world: world)!
        let crossed = playerQuery.movement(center: SIMD3(2, 0.9, 0), desired: SIMD3(4, 0, 0),
                                           excludingColliders: [playerQuery.walker], excludingBodies: [])
        precondition(crossed.translation.x < 2 && crossed.normals.contains { $0.x < -0.5 })
        bodies.synchronizeInstalled([(walkerID, moved)], near: .zero, enabled: false)
        precondition(world.step())
        let cleared = playerQuery.movement(center: SIMD3(2, 0.9, 0), desired: SIMD3(4, 0, 0),
                                           excludingColliders: [playerQuery.walker], excludingBodies: [])
        precondition(bodies.colliders.isEmpty && contact(at: moved).isEmpty && cleared.translation.x > 3.9)

        let hosted = NativeAmbientPedestrians.Frame(id: 1, skin: 10, seed: 2, flags: 0,
                                                    position: moved, velocity: .zero, heading: 0, state: nil)
        bodies.synchronize([hosted], near: .zero, enabled: true)
        precondition(world.step())
        let first = bodies.colliders
        var next = hosted
        next.generation += 1
        bodies.synchronize([next], near: .zero, enabled: true)
        precondition(world.step())
        precondition(first.count == 1 && bodies.colliders.count == 1 && first.isDisjoint(with: bodies.colliders))
        bodies.removeAll()
        precondition(world.step() && contact(at: moved).isEmpty)
        print("PASS offline Rapier pedestrian contact, motion, removal and hosted generation replacement")

        testVehicleContact()
        testBetweenStepVehicleContact()
        testLedgeSweep()
        testStandingCurb()
        testInstalledTrafficContact()
        testClosingTrafficChassis()
    }

    static func testBetweenStepVehicleContact() {
        let world = SwiftRapierWorld(gravity: .zero)!
        let probe = NativePedestrianVehicleContact(world: world)!
        let body = world.addBody(kind: .dynamic, position: SIMD3(-0.4, 0.6, 0))!
        let hull = world.addBox(halfExtents: SIMD3(0.08, 0.45, 0.7), body: body)!
        let pedestrian = NativePedestrianVehicleContact.Pedestrian(id: 1, feet: .zero)
        func hits() -> [NativePedestrianVehicleContact.Impact] {
            probe.impacts(chassisByBody: [body: [hull]], pedestrians: [pedestrian])
        }
        func intersectsPedestrian() -> Bool {
            world.intersections(center: SIMD3(0, 0.85, 0), halfHeight: 0.53, radius: 0.26)
                .contains { $0.id == hull }
        }
        precondition(world.step() && !intersectsPedestrian() && hits().isEmpty)
        precondition(world.setVelocities(body, linear: SIMD3(48, 0, 0), angular: .zero))
        precondition(world.step() && !intersectsPedestrian())
        let crossing = hits()
        precondition(crossing.count == 1 && crossing[0].betweenSteps &&
                     crossing[0].direction.x > 0.99 && crossing[0].approach.x < -0.99 &&
                     abs(crossing[0].speed - 48) < 0.01,
                     "A moving chassis crossed the standing capsule between two clear physics samples")
        precondition(world.step() && hits().isEmpty, "A swept impact repeated after separation")

        var moved = world.bodyState(body)!
        moved.position.x = -0.4
        moved.linearVelocity = .zero
        precondition(world.setBodyState(moved, for: body) && world.step())
        precondition(hits().isEmpty, "A body placement produced an impact along its former path")
        moved.position.z = 1.1
        precondition(world.setBodyState(moved, for: body) && world.step() && hits().isEmpty)
        precondition(world.setVelocities(body, linear: SIMD3(48, 0, 0), angular: .zero))
        precondition(world.step() && hits().isEmpty, "A fast near miss was mistaken for a hit")
        print("PASS between-step hull impact, one report, teleport and near-miss rejection")
    }

    static func testVehicleContact() {
        let world = SwiftRapierWorld(gravity: .zero)!
        let probe = NativePedestrianVehicleContact(world: world)!
        let body = world.addBody(kind: .dynamic, position: SIMD3(0, 0.6, 0))!
        let hull = world.addBox(halfExtents: SIMD3(1, 0.45, 0.7), body: body)!
        precondition(world.setColliderGroups(hull, collision: 0x0004_ffef, solver: 0xfdff_ffff))
        let pedestrian = NativePedestrianVehicleContact.Pedestrian(id: 1, feet: SIMD3(1.16, 0, 0))
        func impact(_ speed: Float, pedestrians: [NativePedestrianVehicleContact.Pedestrian]) -> [NativePedestrianVehicleContact.Impact] {
            var state = world.bodyState(body)!
            state.position = SIMD3(0, 0.6, 0)
            state.linearVelocity = SIMD3(speed, 0, 0)
            precondition(world.setBodyState(state, for: body))
            precondition(world.step())
            return probe.impacts(chassisByBody: [body: [hull]], pedestrians: pedestrians)
        }
        precondition(impact(-3, pedestrians: [pedestrian]).isEmpty)
        precondition(impact(1, pedestrians: [pedestrian]).isEmpty)
        precondition(probe.impacts(chassisByBody: [body: []], pedestrians: [pedestrian]).isEmpty)
        let hits = impact(8, pedestrians: [pedestrian])
        precondition(hits.count == 1 && hits[0].id == 1 && hits[0].body == body &&
                     abs(hits[0].speed - 8) < 0.01 && hits[0].direction.x > 0.99)
        precondition(impact(8, pedestrians: [pedestrian]).isEmpty, "A sustained overlap counted as a second hit")
        precondition(impact(8, pedestrians: []).isEmpty)
        precondition(impact(8, pedestrians: [pedestrian]).count == 1, "Contact after separation was ignored")
        precondition(abs(world.bodyState(body)!.linearVelocity.x - 8) < 0.01, "The observation capsule imparted an impulse")
        func floor(_ point: SIMD3<Float>) -> NativePedestrianVehicleContact.DisplacedPosition? {
            .init(feet: SIMD3(point.x, point.y, 0))
        }
        let feet = SIMD3<Float>(pedestrian.feet)
        precondition(probe.displacedFeet(from: feet, by: .zero, awayFrom: nil, excluding: [], placement: floor) == nil,
                     "Standing clearance missed the production-group chassis")
        let outbound = SIMD3<Float>(0.95, 0, 0)
        precondition(probe.displacedFeet(from: feet, by: outbound, awayFrom: body, excluding: [],
                                        placement: { _ in nil }) == nil, "The slide crossed an unavailable surface")
        let free = probe.displacedFeet(from: feet, by: outbound, awayFrom: body, excluding: [], placement: floor)!.feet
        precondition(free.x > 2.05, "An initial chassis overlap prevented outward movement")
        let wall = world.addBox(halfExtents: SIMD3(0.06, 1, 1), position: SIMD3(1.85, 0.9, 0))!
        let blocked = probe.displacedFeet(from: feet, by: outbound, awayFrom: body, excluding: [], placement: floor)!.feet
        precondition(blocked.x < 1.61 && blocked.x > 1.3, "The swept slide crossed the wall or stopped at the initial chassis overlap")
        let walker = probe.displacedFeet(from: SIMD3(2.5, 0, 0), by: -outbound, awayFrom: nil,
                                         excluding: [], placement: floor)!.feet
        precondition(walker.x > 2.16 && walker.x < 2.23, "An ordinary step crossed the wall despite valid floor beyond it")
        world.removeCollider(wall)
        precondition(probe.displacedFeet(from: free, by: .zero, awayFrom: nil, excluding: [], placement: floor)?.feet == free)

        precondition(probe.impacts(chassisByBody: [:], pedestrians: [pedestrian]).isEmpty)
        let opposing = world.addBody(kind: .dynamic, position: SIMD3(2.2, 0.6, 0))!
        let otherHull = world.addBox(halfExtents: SIMD3(1, 0.45, 0.7), body: opposing)!
        precondition(world.setVelocities(opposing, linear: SIMD3(-11, 0, 0), angular: .zero))
        let strongest = probe.impacts(chassisByBody: [body: [hull], opposing: [otherHull]], pedestrians: [pedestrian])
        precondition(strongest.count == 1 && strongest[0].body == opposing && strongest[0].direction.x < -0.99,
                     "A stronger second chassis was ignored while the player chassis overlapped")

        world.removeBody(opposing)
        precondition(impact(8, pedestrians: []).isEmpty)
        var running = pedestrian
        running.velocity = SIMD3(6, 0, 0)
        precondition(impact(8, pedestrians: [running]).isEmpty, "A pedestrian moving with traffic exaggerated the contact")
        running.velocity = SIMD3(-2, 0, 0)
        let headOn = impact(8, pedestrians: [running])
        precondition(headOn.count == 1 && abs(headOn[0].speed - 10) < 0.01,
                     "Contact failed to include the approaching pedestrian's velocity")

        print("PASS actual hull speed and direction, separated contact, outward displacement, wall sweep, ground and standing clearance")
    }

    static func testLedgeSweep() {
        let world = SwiftRapierWorld(gravity: .zero)!
        let probe = NativePedestrianVehicleContact(world: world)!
        precondition(world.addBox(halfExtents: SIMD3(1, 0.1, 1), position: SIMD3(-1, 2.9, 0)) != nil)
        precondition(world.addBox(halfExtents: SIMD3(6, 0.1, 3), position: SIMD3(0, -0.1, 0)) != nil)
        precondition(world.step())
        func floor(_ point: SIMD3<Float>) -> NativePedestrianVehicleContact.DisplacedPosition? {
            let ray = SwiftRapierWorld.gtaToRapier(point + SIMD3(0, 0, 0.08))
            guard let floor = world.queryRay(origin: ray, direction: SIMD3(0,-1,0), distance: 4) else { return nil }
            if floor.distance <= 0.105 { return .init(feet: SwiftRapierWorld.rapierToGTA(floor.point)) }
            return .init(feet: point, supported: false)
        }
        let start = SIMD3<Float>(-0.6, 0, 3)
        let airborne = probe.displacedFeet(from: start, by: SIMD3(1.2,0,0), awayFrom: 1, excluding: [], placement: floor)!
        precondition(!airborne.supported && airborne.feet.x > 0.5 && abs(airborne.feet.z - 3) < 0.001)
        let landed = probe.displacedFeet(from: airborne.feet, by: SIMD3(0,0,-4), awayFrom: 1, excluding: [], placement: floor)!
        precondition(landed.supported && abs(landed.feet.z) < 0.001, "A swept downed actor penetrated the floor below the ledge")
        print("PASS actual Rapier ledge sweep and lower-floor contact")
    }

    static func testStandingCurb() {
        let world = SwiftRapierWorld(gravity: .zero)!
        let probe = NativePedestrianVehicleContact(world: world)!
        precondition(world.addBox(halfExtents: SIMD3(3, 0.1, 2), position: SIMD3(-3, -0.1, 0)) != nil)
        precondition(world.addBox(halfExtents: SIMD3(3, 0.2, 2), position: SIMD3(3, -0.05, 0)) != nil)
        precondition(world.step())
        func floor(_ point: SIMD3<Float>) -> NativePedestrianVehicleContact.DisplacedPosition? {
            let ray = SwiftRapierWorld.gtaToRapier(point + SIMD3(0, 0, 0.3))
            guard let hit = world.queryRay(origin: ray, direction: SIMD3(0, -1, 0), distance: 0.75) else { return nil }
            return .init(feet: SwiftRapierWorld.rapierToGTA(hit.point))
        }
        for rate in [15, 30, 60, 120] {
            var feet = SIMD3<Float>(-0.8, 0, 0)
            let advance = 1.8 / Float(rate)
            for _ in 0..<rate {
                let next = probe.displacedFeet(from: feet, by: SIMD3(advance, 0, 0), awayFrom: nil,
                                               excluding: [], placement: floor)?.feet ?? feet
                precondition(next.x - feet.x <= advance + 0.005, "A curb must not increase horizontal speed")
                feet = next
            }
            precondition(feet.x > 0.75 && abs(feet.z - 0.15) < 0.001,
                         "The standing capsule stalled at a walkable curb at \(rate) Hz: \(feet)")
            feet = SIMD3(0.8, 0, 0.15)
            for _ in 0..<rate {
                let next = probe.displacedFeet(from: feet, by: SIMD3(-advance, 0, 0), awayFrom: nil,
                                               excluding: [], placement: floor)?.feet ?? feet
                precondition(feet.x - next.x <= advance + 0.005, "A curb must not increase horizontal speed")
                feet = next
            }
            precondition(feet.x < -0.75 && abs(feet.z) < 0.001,
                         "The standing capsule stalled on the way down a curb at \(rate) Hz: \(feet)")
            feet = SIMD3(0.5, -0.75, 0.15)
            let diagonal = SIMD3<Float>(-0.5, 0.8660254, 0) * advance
            for _ in 0..<rate {
                feet = probe.displacedFeet(from: feet, by: diagonal, awayFrom: nil,
                                           excluding: [], placement: floor)?.feet ?? feet
            }
            precondition(feet.x < -0.3 && abs(feet.z) < 0.001,
                         "The standing capsule stalled on a diagonal curb descent at \(rate) Hz: \(feet)")
        }
        precondition(world.addBox(halfExtents: SIMD3(1.3, 0.1, 2), position: SIMD3(0, 1.78, 0)) != nil)
        precondition(world.step())
        var blocked = SIMD3<Float>(-0.8, 0, 0)
        for _ in 0..<60 {
            blocked = probe.displacedFeet(from: blocked, by: SIMD3(0.03, 0, 0), awayFrom: nil,
                                          excluding: [], placement: floor)?.feet ?? blocked
        }
        precondition(blocked.x < 0 && abs(blocked.z) < 0.001, "A curb step crossed an overhead obstruction")
        print("PASS curb ascent, straight and diagonal descent, stride bounds, and overhead clearance at 15/30/60/120 Hz")
    }

    static func testInstalledTrafficContact() {
        let world = SwiftRapierWorld(gravity: .zero)!
        let traffic = NativeAmbientTrafficBodies(world: world)
        let probe = NativePedestrianVehicleContact(world: world)!
        let observer = NativePedestrianVehicleContact.Pedestrian(id: 10, feet: SIMD3(1.17, 0, 0))
        let dt = Double(SwiftRapierWorld.timestep)
        func update(_ x: Double, time: Double?, generation: UInt64 = 1) {
            let frame = NativeAmbientTrafficBodies.Snapshot(id: 3, generation: generation, model: 411,
                position: SIMD3(x, 0, 0.6), heading: 0, pitch: 0)
            traffic.synchronize([frame], near: .zero, enabled: true, installedTime: time) { _ in
                [.init(kind: "box", centre: .zero, halfExtents: SIMD3(1, 0.45, 0.7), radius: 0,
                       friction: 0.5, restitution: 0, piece: 1)]
            }
            traffic.advanceInstalled(by: dt)
            precondition(world.step())
        }
        func hits() -> [NativePedestrianVehicleContact.Impact] {
            probe.impacts(chassisByBody: traffic.installedChassisByBody, pedestrians: [observer])
        }
        update(0, time: nil)
        precondition(traffic.colliders.count == 1 && traffic.installedChassisByBody.isEmpty && hits().isEmpty,
                     "Hosted visuals could participate in offline traffic damage")
        update(-0.2, time: 0)
        precondition(hits().isEmpty)
        update(-0.2 + 8 * dt, time: dt)
        let hit = hits()
        precondition(hit.count == 1 && hit[0].id == observer.id && hit[0].direction.x > 0.99 && abs(hit[0].speed - 8) < 0.01,
                     "An installed traffic chassis must use its actual kinematic point velocity")
        precondition(hits().isEmpty, "A continuing traffic overlap repeated damage")
        update(-0.3, time: 2 * dt, generation: 2)
        precondition(hits().isEmpty && !traffic.installedChassisByBody.keys.contains(hit[0].body),
                     "A retired traffic generation remained a collision source")
        traffic.removeAll()
        precondition(traffic.installedChassisByBody.isEmpty && world.step())
        print("PASS installed traffic point velocity, contact deduplication, generation removal and hosted isolation")
    }

    static func testClosingTrafficChassis() {
        let world = SwiftRapierWorld(gravity: .zero)!
        let traffic = NativeAmbientTrafficBodies(world: world)
        let dt = Double(SwiftRapierWorld.timestep)
        let half = SIMD3<Float>(repeating: 0.5)
        let mass = SwiftRapierWorld.Mass(value: 1000, turnMass: 1000)
        let player = world.addBody(position: .zero, mass: mass)!
        let chassis = world.addBox(halfExtents: half, body: player, friction: 0, restitution: 0)!
        func stage(_ x: Double, time: Double?) {
            traffic.synchronize([.init(id: 3, generation: 7, model: 411, position: SIMD3(x, 0, 0), heading: 0, pitch: 0)],
                                near: .zero, enabled: true, installedTime: time) { _ in
                [.init(kind: "box", centre: .zero, halfExtents: half, radius: 0, friction: 0, restitution: 0, piece: 1)]
            }
            traffic.advanceInstalled(by: dt)
        }
        func contacts() -> [NativeAmbientTrafficBodies.ClosingContact] {
            traffic.closingContacts(with: player, chassis: [chassis], radius: simd_length(half), delta: dt)
        }
        stage(1.32, time: 0)
        precondition(world.step())
        stage(1.18, time: dt)
        precondition(world.setVelocities(player, linear: SIMD3(-12, 0, 0), angular: .zero))
        precondition(contacts().isEmpty, "A separating car acquired local physics")
        precondition(world.setVelocities(player, linear: SIMD3(12, 0, 0), angular: .zero))
        let hits = contacts()
        precondition(hits.count == 1, "The approaching hulls should transfer before the contact step")
        let transfer = hits[0]
        precondition(transfer.id == 3 && transfer.generation == 7 &&
                     abs(transfer.body.position.x - 1.32) < 0.001 && abs(transfer.body.linearVelocity.x + 8.4) < 0.001)
        let replacement = world.addBody(position: transfer.body.position, rotation: transfer.body.rotation, mass: mass)!
        precondition(world.addBox(halfExtents: half, body: replacement, friction: 0, restitution: 0) != nil)
        precondition(world.setVelocities(replacement, linear: transfer.body.linearVelocity, angular: transfer.body.angularVelocity))
        precondition(traffic.remove(id: transfer.id, generation: transfer.generation).count == 1 && contacts().isEmpty)
        for _ in 0..<4 { precondition(world.step()) }
        let playerSpeed = world.bodyState(player)!.linearVelocity.x
        let trafficSpeed = world.bodyState(replacement)!.linearVelocity.x
        precondition(playerSpeed < 8 && trafficSpeed > -5 && abs(playerSpeed + trafficSpeed - 3.6) < 0.05,
                     "Two finite chassis should receive reciprocal momentum after the handoff")
        stage(1.18, time: nil)
        precondition(contacts().isEmpty, "Hosted traffic may not be handed to the offline solver")
        print("PASS offline closing chassis, pose and motion transfer, two-body momentum, and hosted isolation")
    }
}
