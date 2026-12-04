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
    }
}
