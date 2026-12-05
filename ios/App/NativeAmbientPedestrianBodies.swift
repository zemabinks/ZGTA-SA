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
        let approach: SIMD3<Double>
        let betweenSteps: Bool
    }

    struct DisplacedPosition {
        let feet: SIMD3<Float>
        var supported = true
    }

    private struct Pair: Hashable {
        let pedestrian: UInt64
        let body: UInt64
    }

    private struct Chassis {
        let shapes: Set<UInt64>
        let pose: SwiftRapierWorld.BodyState
    }

    private let world: SwiftRapierWorld
    private let capsule: UInt64
    private let slideCapsule: UInt64
    private let ignoreSensors: UInt32 = 8 // Rapier QueryFilterFlags::EXCLUDE_SENSORS
    private let ignoreFixed: UInt32 = 1 // Rapier QueryFilterFlags::EXCLUDE_FIXED
    private var damaged: Set<Pair> = []
    private var previousChassis: [UInt64: Chassis] = [:]
    private var previousCenters: [UInt64: SIMD3<Float>] = [:]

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
            previousChassis.removeAll(keepingCapacity: true)
            previousCenters.removeAll(keepingCapacity: true)
            return []
        }
        var frames: [UInt64: Chassis] = [:]
        for (body, shapes) in chassisByBody where !shapes.isEmpty {
            if let pose = world.bodyState(body) { frames[body] = Chassis(shapes: shapes, pose: pose) }
        }
        var centers: [UInt64: SIMD3<Float>] = [:]
        var overlapping: Set<Pair> = []
        var hits: [Impact] = []
        for pedestrian in pedestrians {
            let center = SwiftRapierWorld.gtaToRapier(SIMD3<Float>(pedestrian.feet) + SIMD3(0, 0, 0.85))
            let pedestrianVelocity = SwiftRapierWorld.gtaToRapier(SIMD3<Float>(pedestrian.velocity))
            centers[pedestrian.id] = center
            let nearby = frames.filter { simd_distance_squared($0.value.pose.position, center) < 20 * 20 }
            guard !nearby.isEmpty,
                  world.setColliderTranslation(capsule, position: center) else { continue }
            let candidates = world.intersections(center: center, halfHeight: 0.53, radius: 0.26,
                                                 flags: ignoreSensors | ignoreFixed)
            var strongest: Impact?
            var measured: Set<UInt64> = []
            for candidate in candidates {
                guard let body = candidate.body, chassisByBody[body]?.contains(candidate.id) == true,
                      let contact = world.contact(capsule, candidate.id, prediction: 0), contact.distance < 0 else { continue }
                let pair = Pair(pedestrian: pedestrian.id, body: body)
                overlapping.insert(pair)
                guard !damaged.contains(pair),
                      let impact = impact(pedestrian, velocity: pedestrianVelocity, body: body, contact: contact) else { continue }
                measured.insert(body)
                if Self.prefer(impact, over: strongest) { strongest = impact }
            }
            if let earlier = previousCenters[pedestrian.id], simd_distance_squared(earlier, center) <= 0.75 * 0.75 {
                for (body, frame) in nearby where !measured.contains(body) {
                    guard !damaged.contains(Pair(pedestrian: pedestrian.id, body: body)),
                          let previous = previousChassis[body], previous.shapes == frame.shapes,
                          let origin = Self.sweepOrigin(for: earlier, previous: previous.pose, current: frame.pose),
                          simd_distance_squared(origin, center) >= 0.13 * 0.13 else { continue }
                    for shape in frame.shapes.sorted() {
                        guard let contact = sweptContact(from: origin, to: center, shape: shape),
                              let impact = impact(pedestrian, velocity: pedestrianVelocity, body: body,
                                                  contact: contact, betweenSteps: true) else { continue }
                        if Self.prefer(impact, over: strongest) { strongest = impact }
                    }
                }
            }
            if let strongest {
                damaged.insert(Pair(pedestrian: strongest.id, body: strongest.body))
                hits.append(strongest)
            }
        }
        previousChassis = frames
        previousCenters = centers
        damaged.formIntersection(overlapping)
        return hits
    }

    private static func prefer(_ impact: Impact, over earlier: Impact?) -> Bool {
        guard let earlier else { return true }
        return impact.speed > earlier.speed || (impact.speed == earlier.speed && impact.body < earlier.body)
    }

    private func impact(_ pedestrian: Pedestrian, velocity: SIMD3<Float>, body: UInt64,
                        contact: SwiftRapierWorld.Contact, betweenSteps: Bool = false) -> Impact? {
        guard abs(contact.normal2.y) <= 0.8, let bodyVelocity = world.velocity(at: contact.point2, of: body) else { return nil }
        let speed = Double(simd_dot(bodyVelocity - velocity, contact.normal2))
        guard speed.isFinite, speed >= 3 else { return nil }
        let direction = SIMD3<Double>(SwiftRapierWorld.rapierToGTA(contact.normal2))
        return Impact(id: pedestrian.id, body: body, speed: speed, direction: direction,
                      approach: pedestrian.feet - direction, betweenSteps: betweenSteps)
    }

    private static func sweepOrigin(for center: SIMD3<Float>, previous: SwiftRapierWorld.BodyState,
                                    current: SwiftRapierWorld.BodyState) -> SIMD3<Float>? {
        // Discontinuous placements or replaced chassis do not sweep a path.
        let speed = max(simd_length(previous.linearVelocity), simd_length(current.linearVelocity))
        guard simd_distance(previous.position, current.position) <= speed * SwiftRapierWorld.timestep + 0.12,
              abs(simd_dot(previous.rotation.vector, current.rotation.vector)) >= 0.96 else { return nil }
        // Express both ends of the relative motion in the current hull pose.
        return current.position + current.rotation.act(previous.rotation.inverse.act(center - previous.position))
    }

    private func sweptContact(from origin: SIMD3<Float>, to center: SIMD3<Float>, shape: UInt64) -> SwiftRapierWorld.Contact? {
        let motion = center - origin
        let length = simd_length(motion)
        guard length.isFinite, length >= 0.13 else { return nil }
        let direction = motion / length
        let tolerance: Float = 0.001
        var travel: Float = 0
        for _ in 0..<12 {
            guard world.setColliderTranslation(capsule, position: origin + direction * travel),
                  let contact = world.contact(capsule, shape, prediction: length - travel + tolerance) else { return nil }
            // Separation is a lower bound on distance to first touch.
            if contact.distance <= tolerance { return travel > 0 ? contact : nil }
            travel += contact.distance
            if travel > length { return nil }
        }
        return nil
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
        var settings = SwiftRapierWorld.CharacterSettings()
        settings.queryFlags = ignoreSensors
        if simd_length_squared(desired) > 0.00000001 {
            guard let motion = world.characterMovement(collider: probe, desired: desired, settings: settings,
                                                       excludingColliders: excluded) else { return nil }
            destination += SwiftRapierWorld.rapierToGTA(motion.translation)
        }
        guard let ordinary = placement(destination) else { return nil }
        func standingStep() -> DisplacedPosition? {
            let horizontal = SIMD3(offset.x, offset.y, 0)
            let distance = simd_length(horizontal)
            guard distance > 0.0001 else { return nil }
            let direction = horizontal / distance
            let stopped = simd_dot(destination - feet, direction) < distance - 0.001
            guard stopped || ordinary.feet.z < feet.z - 0.025,
                  let top = placement(destination + direction * radius), top.supported,
                  top.feet.z > ordinary.feet.z + 0.025 else { return nil }

            // The standing footprint reaches a curb before the center ray
            // does. Sweep upward for headroom and then apply the same stride.
            let lift = top.feet.z - feet.z
            let vertical = SIMD3<Float>(0, lift, 0)
            guard (-0.025...0.3).contains(lift),
                  let rise = world.characterMovement(collider: probe, desired: vertical,
                                                     settings: settings, excludingColliders: excluded),
                  abs(rise.translation.y - lift) <= 0.002,
                  world.setColliderTranslation(probe, position: center + vertical),
                  let crossed = world.characterMovement(collider: probe, desired: desired,
                                                        settings: settings, excludingColliders: excluded) else { return nil }
            let raisedFeet = feet + SwiftRapierWorld.rapierToGTA(vertical + crossed.translation)
            guard simd_dot(raisedFeet - feet, direction) >= distance - 0.002,
                  let under = placement(raisedFeet + direction * radius), under.supported,
                  abs(under.feet.z - raisedFeet.z) <= 0.025 else { return nil }
            return .init(feet: SIMD3(raisedFeet.x, raisedFeet.y, under.feet.z))
        }
        let next = (source == nil ? standingStep() : nil) ?? ordinary
        func fits(_ point: SIMD3<Float>) -> Bool {
            let end = SwiftRapierWorld.gtaToRapier(point + centerOffset)
            return world.intersections(center: end, halfHeight: halfHeight, radius: radius, flags: ignoreSensors,
                                       excludingColliders: excluded).isEmpty
        }
        if fits(next.feet) { return next }

        // The center ray can leave a low curb while the capsule still rests
        // above its edge. Finish the horizontal stride before taking the drop.
        let travel = SIMD3(destination.x - feet.x, destination.y - feet.y, 0)
        let distance = simd_length(travel)
        guard source == nil, ordinary.supported, (0.025...0.3).contains(feet.z - ordinary.feet.z),
              distance > 0.0001 else { return nil }
        let supportedFeet = SIMD3(destination.x, destination.y, feet.z)
        guard fits(supportedFeet) else { return nil }
        let back = -travel / distance
        let side = SIMD3(-back.y, back.x, 0)
        // A diagonal crossing can leave the curb under the side of the
        // capsule even after the point directly behind it has lost support.
        let rim = [back, side, -side, simd_normalize(back + side), simd_normalize(back - side)]
        let stillOnCurb = rim.contains { direction in
            guard let edge = placement(destination + direction * radius), edge.supported else { return false }
            return abs(edge.feet.z - feet.z) <= 0.025
        }
        return stillOnCurb ? .init(feet: supportedFeet) : nil
    }
}
