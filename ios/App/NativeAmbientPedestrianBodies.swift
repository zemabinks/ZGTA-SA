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
        var velocity = SIMD3<Double>.zero
    }

    struct Impact {
        let id: UInt64
        let body: UInt64
        let speed: Double
        let direction: SIMD3<Double>
    }

    struct DisplacedPosition {
        let feet: SIMD3<Float>
        var supported = true
    }

    private struct Pair: Hashable {
        let pedestrian: UInt64
        let body: UInt64
    }

    private let world: SwiftRapierWorld
    private let capsule: UInt64
    private let slideCapsule: UInt64
    private let ignoreSensors: UInt32 = 8 // Rapier QueryFilterFlags::EXCLUDE_SENSORS
    private let ignoreFixed: UInt32 = 1 // Rapier QueryFilterFlags::EXCLUDE_FIXED
    private var damaged: Set<Pair> = []

    init?(world: SwiftRapierWorld) {
        guard let capsule = world.addCapsule(halfHeight: 0.53, radius: 0.26) else { return nil }
        guard world.setCollider(capsule, enabled: false),
              let slide = world.addCapsule(halfHeight: 0.06, radius: 0.20) else {
            world.removeCollider(capsule)
            return nil
        }
        guard world.setCollider(slide, enabled: false) else {
            world.removeCollider(capsule)
            world.removeCollider(slide)
            return nil
        }
        self.world = world
        self.capsule = capsule
        slideCapsule = slide
    }

    deinit {
        world.removeCollider(capsule)
        world.removeCollider(slideCapsule)
    }

    func impacts(chassisByBody: [UInt64: Set<UInt64>], pedestrians: [Pedestrian]) -> [Impact] {
        guard !chassisByBody.isEmpty, !pedestrians.isEmpty else {
            damaged.removeAll(keepingCapacity: true)
            return []
        }
        let vehicleCenters = chassisByBody.keys.compactMap { world.bodyState($0)?.position }
        var overlapping: Set<Pair> = []
        var hits: [Impact] = []
        for pedestrian in pedestrians {
            let center = SwiftRapierWorld.gtaToRapier(SIMD3<Float>(pedestrian.feet) + SIMD3(0, 0, 0.85))
            let pedestrianVelocity = SwiftRapierWorld.gtaToRapier(SIMD3<Float>(pedestrian.velocity))
            guard vehicleCenters.contains(where: { simd_distance_squared($0, center) < 20 * 20 }),
                  world.setColliderTranslation(capsule, position: center) else { continue }
            let candidates = world.intersections(center: center, halfHeight: 0.53, radius: 0.26,
                                                 flags: ignoreSensors | ignoreFixed)
            var strongest: Impact?
            for candidate in candidates {
                guard let body = candidate.body, chassisByBody[body]?.contains(candidate.id) == true,
                      let contact = world.contact(capsule, candidate.id, prediction: 0), contact.distance < 0 else { continue }
                let pair = Pair(pedestrian: pedestrian.id, body: body)
                overlapping.insert(pair)
                guard !damaged.contains(pair), abs(contact.normal2.y) <= 0.8,
                      let velocity = world.velocity(at: contact.point2, of: body) else { continue }
                let speed = Double(simd_dot(velocity - pedestrianVelocity, contact.normal2))
                guard speed.isFinite, speed >= 3 else { continue }
                if let strongest, speed < strongest.speed || (speed == strongest.speed && body >= strongest.body) { continue }
                let direction = SIMD3<Double>(SwiftRapierWorld.rapierToGTA(contact.normal2))
                strongest = Impact(id: pedestrian.id, body: body, speed: speed, direction: direction)
            }
            if let strongest {
                damaged.insert(Pair(pedestrian: strongest.id, body: strongest.body))
                hits.append(strongest)
            }
        }
        damaged.formIntersection(overlapping)
        return hits
    }

    /// Sweep the lowered contact shape along installed geometry. The struck
    /// vehicle's overlapping shapes are ignored only while moving out of them.
    /// The standing check includes all chassis shapes, including that vehicle.
    func displacedFeet(from feet: SIMD3<Float>, by offset: SIMD3<Float>, awayFrom source: UInt64?,
                       excluding: Set<UInt64>, placement: (SIMD3<Float>) -> DisplacedPosition?) -> DisplacedPosition? {
        let probe = source == nil ? capsule : slideCapsule
        let halfHeight: Float = source == nil ? 0.53 : 0.06
        let radius: Float = source == nil ? 0.26 : 0.20
        let centerOffset = SIMD3<Float>(0, 0, halfHeight + radius + 0.06)
        let center = SwiftRapierWorld.gtaToRapier(feet + centerOffset)
        let desired = SwiftRapierWorld.gtaToRapier(offset)
        guard world.setColliderTranslation(probe, position: center) else { return nil }
        var excluded = excluding
        if let source {
            for hit in world.intersections(center: center, halfHeight: halfHeight, radius: radius,
                                           flags: ignoreSensors, excludingColliders: excluded) where hit.body == source {
                if let contact = world.contact(probe, hit.id, prediction: 0), contact.distance < 0,
                   simd_dot(desired, contact.normal2) > 0 {
                    excluded.insert(hit.id)
                }
            }
        }
        var destination = feet
        if simd_length_squared(desired) > 0.00000001 {
            var settings = SwiftRapierWorld.CharacterSettings()
            settings.queryFlags = ignoreSensors
            guard let motion = world.characterMovement(collider: probe, desired: desired, settings: settings,
                                                       excludingColliders: excluded) else { return nil }
            destination += SwiftRapierWorld.rapierToGTA(motion.translation)
        }
        guard let next = placement(destination) else { return nil }
        let end = SwiftRapierWorld.gtaToRapier(next.feet + centerOffset)
        guard world.intersections(center: end, halfHeight: halfHeight, radius: radius, flags: ignoreSensors,
                                  excludingColliders: excluded).isEmpty else { return nil }
        return next
    }
}
