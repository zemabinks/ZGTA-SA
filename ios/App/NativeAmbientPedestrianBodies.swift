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
