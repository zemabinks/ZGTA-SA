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
            return probe.impacts(body: body, chassis: [hull], pedestrians: pedestrians)
        }
        precondition(impact(-3, pedestrians: [pedestrian]).isEmpty)
        precondition(impact(1, pedestrians: [pedestrian]).isEmpty)
        precondition(probe.impacts(body: body, chassis: [], pedestrians: [pedestrian]).isEmpty)
        let hits = impact(8, pedestrians: [pedestrian])
        precondition(hits.count == 1 && hits[0].id == 1 && abs(hits[0].speed - 8) < 0.01 && hits[0].direction.x > 0.99)
        precondition(impact(8, pedestrians: [pedestrian]).isEmpty, "A sustained overlap counted as a second hit")
        precondition(impact(8, pedestrians: []).isEmpty)
        precondition(impact(8, pedestrians: [pedestrian]).count == 1, "Contact after separation was ignored")
        precondition(abs(world.bodyState(body)!.linearVelocity.x - 8) < 0.01, "The observation capsule imparted an impulse")
        func floor(_ point: SIMD3<Float>) -> SIMD3<Float>? { SIMD3(point.x, point.y, 0) }
        let feet = SIMD3<Float>(pedestrian.feet)
        precondition(probe.displacedFeet(from: feet, by: .zero, awayFrom: nil, excluding: [], support: floor) == nil,
                     "Standing clearance missed the production-group chassis")
        let outbound = SIMD3<Float>(0.95, 0, 0)
        precondition(probe.displacedFeet(from: feet, by: outbound, awayFrom: body, excluding: [],
                                        support: { _ in nil }) == nil, "The slide crossed an unsupported surface")
        let free = probe.displacedFeet(from: feet, by: outbound, awayFrom: body, excluding: [], support: floor)!
        precondition(free.x > 2.05, "An initial chassis overlap prevented outward movement")
        let wall = world.addBox(halfExtents: SIMD3(0.06, 1, 1), position: SIMD3(1.85, 0.9, 0))!
        let blocked = probe.displacedFeet(from: feet, by: outbound, awayFrom: body, excluding: [], support: floor)!
        precondition(blocked.x < 1.61 && blocked.x > 1.3, "The swept slide crossed the wall or stopped at the initial chassis overlap")
        world.removeCollider(wall)
        precondition(probe.displacedFeet(from: free, by: .zero, awayFrom: nil, excluding: [], support: floor) == free)
        print("PASS actual hull speed and direction, separated contact, outward displacement, wall sweep, ground and standing clearance")
    }
}
