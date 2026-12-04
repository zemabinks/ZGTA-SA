// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import simd

/// Nearby NPC contact bodies share the character/vehicle Rapier world. They
/// follow the feet published by their offline or hosted population owner.
final class NativeAmbientPedestrianBodies {
    private enum Actor: Hashable {
        case hosted(id: UInt16, skin: UInt16, seed: UInt8, generation: UInt64)
        case installed(id: UInt64)
    }

    private struct Body { let body: UInt64, collider: UInt64 }
    private let world:SwiftRapierWorld
    private var bodies: [Actor: Body] = [:]
    var colliders:Set<UInt64>{Set(bodies.values.map(\.collider))}
    init(world:SwiftRapierWorld){self.world=world}
    deinit{removeAll()}
    func removeAll(){for value in bodies.values{world.removeBody(value.body)};bodies.removeAll()}
    func synchronize(_ frames:[NativeAmbientPedestrians.Frame],near origin:SIMD3<Float>,enabled:Bool) {
        let wanted = frames.filter { !$0.dead && !$0.down }.map { frame in
            (Actor.hosted(id: frame.id, skin: frame.skin, seed: frame.seed, generation: frame.generation), frame.position)
        }
        synchronize(wanted, near: origin, enabled: enabled)
    }

    func synchronizeInstalled(_ actors: [(id: UInt64, feet: SIMD3<Double>)], near origin: SIMD3<Float>, enabled: Bool) {
        synchronize(actors.map { (.installed(id: $0.id), $0.feet) }, near: origin, enabled: enabled)
    }

    private func synchronize(_ actors: [(id: Actor, feet: SIMD3<Double>)], near origin: SIMD3<Float>, enabled: Bool) {
        let wanted = enabled ? actors.filter { simd_distance_squared(SIMD3<Float>($0.feet), origin) < 30 * 30 } : []
        let ids = Set(wanted.map(\.id))
        for(id,value)in bodies where !ids.contains(id){world.removeBody(value.body);bodies[id]=nil}
        for frame in wanted {
            let center=SwiftRapierWorld.gtaToRapier(SIMD3<Float>(frame.feet)+SIMD3(0,0,0.9))
            if bodies[frame.id]==nil {
                guard let body=world.addBody(kind:.kinematicPosition,position:center)else{continue}
                guard let collider=world.addCapsule(halfHeight:0.55,radius:0.3,body:body)else{world.removeBody(body);continue}
                // Same parked/contact category used by replicated vehicles.
                guard world.setColliderGroups(collider,collision:8454127,solver:0xffffffff)else{world.removeBody(body);continue}
                bodies[frame.id]=Body(body:body,collider:collider)
            }
            if let value=bodies[frame.id]{world.setNextKinematicPose(value.body,position:center)}
        }
    }
}

/// Check the actual moving hull against a pedestrian capsule without putting
/// an immovable kinematic body in the driving solver. Rapier supplies the
/// contact normal and the body's velocity at that exact point.
final class NativePedestrianVehicleContact {
    struct Pedestrian {
        let id: UInt64
        let feet: SIMD3<Double>
    }

    struct Impact {
        let id: UInt64
        let speed: Double
    }

    private let world: SwiftRapierWorld
    private let capsule: UInt64
    private var vehicle: UInt64?
    private var damaged: Set<UInt64> = []

    init?(world: SwiftRapierWorld) {
        guard let capsule = world.addCapsule(halfHeight: 0.53, radius: 0.26) else { return nil }
        guard world.setCollider(capsule, enabled: false) else {
            world.removeCollider(capsule)
            return nil
        }
        self.world = world
        self.capsule = capsule
    }

    deinit { world.removeCollider(capsule) }

    func impacts(body: UInt64, chassis: Set<UInt64>, pedestrians: [Pedestrian]) -> [Impact] {
        if vehicle != body {
            damaged.removeAll()
            vehicle = body
        }
        guard let state = world.bodyState(body), !chassis.isEmpty else { return [] }
        var overlapping: Set<UInt64> = []
        var hits: [Impact] = []
        for pedestrian in pedestrians {
            let center = SwiftRapierWorld.gtaToRapier(SIMD3<Float>(pedestrian.feet) + SIMD3(0, 0, 0.85))
            guard simd_distance_squared(state.position, center) < 20 * 20,
                  world.setColliderTranslation(capsule, position: center) else { continue }
            let candidates = world.intersections(center: center, halfHeight: 0.53, radius: 0.26, groups: 0xffff0082)
            var closingSpeed: Float = 0
            for candidate in candidates where candidate.body == body && chassis.contains(candidate.id) {
                guard let contact = world.contact(capsule, candidate.id, prediction: 0), contact.distance < 0 else { continue }
                overlapping.insert(pedestrian.id)
                guard abs(contact.normal2.y) <= 0.8,
                      let velocity = world.velocity(at: contact.point2, of: body) else { continue }
                closingSpeed = max(closingSpeed, simd_dot(velocity, contact.normal2))
            }
            guard closingSpeed >= 3, closingSpeed.isFinite, damaged.insert(pedestrian.id).inserted else { continue }
            hits.append(Impact(id: pedestrian.id, speed: Double(closingSpeed)))
        }
        damaged.formIntersection(overlapping)
        return hits
    }
}
