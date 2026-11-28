// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import simd

/// Arguments are an original LAe text IPL and the two name-matched original COL
/// records from its GTA3.IMG. All inputs stay in the owner's local workspace.
@main struct WorldSectionCollisionSmoke {
    static func main() throws {
        guard [4, 7, 8].contains(CommandLine.arguments.count) else { throw CocoaError(.fileNoSuchFile) }
        func file(_ index: Int) throws -> Data { try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[index])) }
        let slots = [62, 64]
        let text = try NativeWorldPlacement.readInstances(file(1), path: "LAe.ipl")
        var models: [Int: NativeRenderWareCollision.Model] = [:]
        for (i, slot) in slots.enumerated() {
            let records = try NativeRenderWareCollision.decode(file(i + 2))
            guard records.count == 1, let model = records.first, text.indices.contains(slot) else { throw CocoaError(.fileReadCorruptFile) }
            models[text[slot].modelID] = model
        }
        guard let world = SwiftRapierWorld(gravity: .zero) else { fatalError("Could not initialize Rapier") }
        let positions = slots.map { text[$0] }
        var section: NativeInstalledSectionCollision? = try .init(world: world, instances: positions, sourceSlots: slots, collisions: models)
        precondition(section?.owner.instanceCount == 2 && world.step())
        func ray(_ point: SIMD3<Float>) -> SwiftRapierWorld.Hit? {
            world.raycast(origin: SwiftRapierWorld.gtaToRapier(point + SIMD3(0, 0, 0.2)),
                          direction: SIMD3(0, -1, 0), distance: 0.4)
        }
        var samples: [SIMD3<Float>] = []
        for (index, instance) in positions.enumerated() {
            let matrix = try instance.worldTransform(), model = models[instance.modelID]!
            func placed(_ index: UInt32) -> SIMD3<Float> {
                let v = matrix * SIMD4(model.mesh.vertices[Int(index)], 1)
                return SIMD3(v.x, v.y, v.z)
            }
            // A vertical segment 20 cm above/below a walkable triangle's centroid
            // has a known geometric intersection in world space on the original face.
            for face in model.mesh.faces {
                let a = placed(face.a), b = placed(face.b), c = placed(face.c)
                let normal = simd_cross(b - a, c - a)
                guard simd_length_squared(normal) > 1, abs(simd_normalize(normal).z) > 0.8 else { continue }
                let centroid = (a + b + c) / 3
                guard let hit = ray(centroid), abs(hit.distance - 0.2) < 0.005,
                      let metadata = section?.owner.metadata(collider: hit.collider, triangle: hit.triangle),
                      metadata.entityID == UInt64(slots[index]), metadata.surface?.material == face.surface.material else { continue }
                samples.append(centroid)
                print("PASS IPL slot \(slots[index]) · \(model.mesh.faces.count) authored faces · vertical support \(hit.distance) m · material \(face.surface.material)")
                break
            }
        }
        precondition(samples.count == positions.count, "Missing authored support contact")
        for (index, point) in samples.enumerated() {
            guard let capsule = world.addCapsule(halfHeight: 0.3, radius: 0.15,
                    position: SwiftRapierWorld.gtaToRapier(point + SIMD3(0, 0, 1))), world.step(),
                  let contact = world.characterMovement(collider: capsule, desired: SIMD3(0, -1.5, 0)) else {
                fatalError("Character support query could not start")
            }
            let slot = UInt64(slots[index])
            precondition(contact.grounded && contact.translation.y < 0 && contact.translation.y > -1 &&
                         contact.collisions.contains { section?.owner.metadata(collider: $0.collider)?.entityID == slot },
                         "The native character did not land on its original IPL collider")
            precondition(world.removeCollider(capsule))
            print("PASS character capsule grounded on IPL slot \(slot)")
        }
        let outside = samples[0] + SIMD3<Float>(1000, 1000, 0)
        precondition(ray(outside) == nil, "Unexpected collision outside section")
        do {
            guard let controller = NativeCharacterController(world: world), let collision = section else {
                fatalError("Could not initialize the production on-foot controller")
            }
            let excluded: Set<UInt64> = [controller.queries.walker,controller.queries.probe]
            let anchor = SIMD3<Float>(2046, -1613, 12.3828125)
            guard let anchorSupport = collision.restoredFeet(near: anchor, excluding: excluded) else {
                fatalError("Original road anchor has no standing clearance")
            }
            precondition(simd_distance(anchor, anchorSupport) < 0.02)
            let drop = anchor + SIMD3(0, 0, 8)
            guard let landing = collision.floorBelow(drop, excluding: excluded) else { fatalError("Lost the lower original road") }
            precondition(landing.walkable && simd_distance(landing.point, anchor) < 0.02)
            controller.reset(feet: drop, grounded: false)
            var fallSteps = 0
            while !controller.state.grounded && fallSteps < 180 {
                let state = controller.update(delta: 1.0 / 60, displacement: .zero, geometryReady: true)
                precondition(collision.floorBelow(state.feet, excluding: excluded) != nil, "A valid fall became an unloaded hole")
                fallSteps += 1
            }
            precondition(fallSteps > 10 && controller.state.grounded && simd_distance(controller.state.feet, anchor) < 0.15,
                         "The character failed to land on the original road after an eight-meter drop")
            precondition(collision.floorBelow(outside + SIMD3(0,0,8), excluding: excluded) == nil)
            print("PASS original road spawn (2046, -1613, 12.3828125) and 8 m unsupported descent to lower original geometry in \(fallSteps) ticks")
            let spawn = try collision.walkingSpawn(excluding: excluded)
            let closeSpawn = try collision.walkingSpawn(excluding: excluded, within: (spawn + SIMD3(0, 0, 0.2), 0.25))
            precondition(simd_distance(spawn, closeSpawn) < 0.05)
            do {
                _ = try collision.walkingSpawn(excluding: excluded, within: (outside, 2))
                fatalError("Spawn escaped an unsupported geographic cell")
            } catch NativeRenderWareCollisionWorld.Failure.invalid { }
            guard let resume = collision.restoredFeet(near: spawn + SIMD3(0, 0, 0.08), excluding: excluded) else {
                fatalError("Could not resume on a previously supported original surface")
            }
            precondition(simd_distance(spawn, resume) < 0.05)
            precondition(collision.restoredFeet(near: outside, excluding: excluded) == nil)
            precondition(collision.restoredFeet(near: spawn + SIMD3(0, 0, 5), excluding: excluded) == nil)
            let directions: [SIMD3<Float>] = [SIMD3(0,1,0), SIMD3(1,0,0), SIMD3(0,-1,0), SIMD3(-1,0,0)]
            guard let direction = directions.first(where: { direction in
                [Float(0.5), 1.0, 1.5].allSatisfy {
                    collision.support(near: spawn + direction * $0, above: 0.45, below: 0.6, excluding: excluded) != nil
                }
            }) else { fatalError("No supported path near the verified spawn") }
            controller.reset(feet: spawn, grounded: true)
            for _ in 0..<60 {
                controller.update(delta: 1.0 / 60, displacement: direction * (1.4 / 60), geometryReady: true)
            }
            let travel = simd_dot(controller.state.feet - spawn, direction)
            precondition(controller.movementAvailable && controller.state.grounded && travel > 0.8 && travel < 1.6,
                         "Production motor failed to advance across the original section")
            precondition(collision.support(near: outside, above: 0.45, below: 3, excluding: excluded) == nil)
            print("PASS production on-foot motor moved \(travel) m from a collision-verified spawn and remained grounded")
            controller.setActive(false)
        }
        section = nil
        precondition(world.step() && samples.allSatisfy { ray($0) == nil }, "Section teardown left colliders in the world")
        print("PASS empty-space control and section removal")
        if CommandLine.arguments.count == 8 { try verifyAuthoredWater(NativeWorldWater(original: file(7))) }
        if CommandLine.arguments.count >= 7 {
            let stream = try NativeWorldStreamIPL.decode(file(5))
            var definitions: [Int: NativeWorldPlacement.Definition] = [:], parents: [String: String] = [:]
            try NativeWorldPlacement.readDefinitions(file(4), path: "LAe.ide", into: &definitions, parents: &parents)
            let textRegion = NativeWorldPlacement.Region(placementPath: "data/maps/la/lae.ipl", definitions: definitions,
                                                        instances: text, textureParents: parents)
            let other = try textRegion.resolvedStream(named: "lae_stream4.ipl", instances: [stream.instances[160]])[0]
            guard other.modelName?.lowercased() == "laeroad01", let neighbour = try NativeRenderWareCollision.decode(file(6)).first,
                  let original = models[text[64].modelID] else { throw CocoaError(.fileReadCorruptFile) }
            try crossBoundary(road: text[64], geometry: original, neighbour: other, nextGeometry: neighbour)
        }
    }

    private struct Edge: Hashable {
        let first: SIMD3<Int32>, second: SIMD3<Int32>
        init(_ a: SIMD3<Float>, _ b: SIMD3<Float>) {
            func key(_ p: SIMD3<Float>) -> SIMD3<Int32> { SIMD3<Int32>((p * 64).rounded(.toNearestOrEven)) }
            let l = key(a), r = key(b)
            let ordered = l.x == r.x ? (l.y == r.y ? l.z < r.z : l.y < r.y) : l.x < r.x
            first = ordered ? l : r
            second = ordered ? r : l
        }
    }
    private static func verifyAuthoredWater(_ water: NativeWorldWater) throws {
        // An original outdoor pool east of the two road cells is a small,
        // isolated test footprint. No seabed or substitute collider is loaded.
        let center = SIMD3<Float>(2310, -1416, 22.165)
        guard let world = SwiftRapierWorld(gravity: .zero) else { fatalError("Could not create water test world") }
        let disjoint = try NativeInstalledSectionCollision(world: world, instances: [], sourceSlots: [], collisions: [:],
            walkingAreas: [(.zero,10), (SIMD3(16,0,0),10), (SIMD3(40,0,0),6)])
        precondition(disjoint.coveredDistance(from: SIMD3(-5,0,4), direction: SIMD3(1,0,0), distance: 50) == 31)
        precondition(disjoint.coveredDistance(from: SIMD3(40,0,4), direction: SIMD3(-1,0,0), distance: 50) == 6)
        precondition(disjoint.coveredDistance(from: SIMD3(42,0,4), direction: SIMD3(0,0,-1), distance: 80) == 80)
        precondition(disjoint.coveredDistance(from: SIMD3(31,0,4), direction: SIMD3(1,0,0), distance: 30) == 0)
        print("PASS installed car exit rays stay in contiguous original-map coverage and stop at the first gap")
        let coverage = try NativeInstalledSectionCollision(world: world, instances: [], sourceSlots: [],
            collisions: [:], walkingAreas: [(center, 40)])
        let level: (SIMD3<Float>) -> Float? = { water.exteriorHeight(at: $0, within: coverage.containsMappedPosition) }
        let high = center + SIMD3(0, 0, 8), submerged = center - SIMD3(0, 0, 2)
        let dry = center + SIMD3(0, 25, 0)
        guard let surface = level(submerged) else { fatalError("Original water-only column was rejected") }
        precondition(abs(surface - center.z) < 0.001 && level(high) == surface)
        precondition(coverage.floorBelow(high, excluding: []) == nil && coverage.restoredFeet(near: submerged, excluding: []) == nil)
        precondition(coverage.containsMappedPosition(dry) && level(dry) == nil)
        let swimmer = NativeSwimController()
        let depth = Double(surface - submerged.z)
        precondition(!swimmer.enters(Double(surface - high.z)) && swimmer.enters(depth))
        swimmer.enter(velocity: .zero, rising: -2, depth: depth)
        precondition(swimmer.on && swimmer.consumeSplash() && swimmer.step(delta: 1.0 / 60, depth: depth) != nil)
        precondition(swimmer.completeIfWaterMissing(delta: 1.0 / 60, depth: level(dry).map(Double.init)) && !swimmer.on)
        let dryRoads = try NativeInstalledSectionCollision(world: world, instances: [], sourceSlots: [],
            collisions: [:], walkingAreas: [(SIMD3(2046, -1613, 12),108), (SIMD3(2148.8, -1627, 13.4),108)])
        precondition(water.exteriorHeight(at: center, within: dryRoads.containsMappedPosition) == nil)
        precondition(water.exteriorHeight(at: SIMD3(2046, -1613, 12), within: dryRoads.containsMappedPosition) == nil)
        print("PASS original exterior pool: airborne entry, water-only swim, dry exit, no ground or false water beyond the loaded cells")
    }

    private struct Side { let start: SIMD3<Float>, end: SIMD3<Float>, opposite: SIMD3<Float> }

    private static func boundaries(_ instance: NativeWorldPlacement.Instance,
                                   _ mesh: NativeRenderWareCollision.Mesh) throws -> [Edge: Side] {
        let matrix = try instance.worldTransform()
        let points = mesh.vertices.map { p in
            let v = matrix * SIMD4(p, 1)
            return SIMD3(v.x, v.y, v.z)
        }
        var sides: [Edge: [Side]] = [:]
        for face in mesh.faces {
            let tri = [points[Int(face.a)], points[Int(face.b)], points[Int(face.c)]]
            let normal = simd_cross(tri[1] - tri[0], tri[2] - tri[0])
            guard abs(normal.z) >= 0.85 * simd_length(normal) else { continue }
            for i in 0..<3 {
                let p = tri[i], q = tri[(i + 1) % 3]
                guard simd_distance(p, q) > 1 else { continue }
                sides[Edge(p, q), default: []].append(.init(start: p, end: q, opposite: tri[(i + 2) % 3]))
            }
        }
        return sides.compactMapValues { $0.count == 1 ? $0[0] : nil }
    }

    private static func crossBoundary(road: NativeWorldPlacement.Instance, geometry: NativeRenderWareCollision.Model,
                                      neighbour: NativeWorldPlacement.Instance, nextGeometry: NativeRenderWareCollision.Model) throws {
        let left = try boundaries(road, geometry.mesh), right = try boundaries(neighbour, nextGeometry.mesh)
        let shared = Set(left.keys).intersection(right.keys).sorted {
            simd_distance(left[$0]!.start,left[$0]!.end) > simd_distance(left[$1]!.start,left[$1]!.end)
        }
        guard let world = SwiftRapierWorld(gravity: SIMD3(0,-18,0)), let controller = NativeCharacterController(world: world) else {
            throw CocoaError(.featureUnsupported)
        }
        let section = try NativeInstalledSectionCollision(world: world, instances: [road, neighbour], sourceSlots: [0, 1],
                                                           collisions: [road.modelID: geometry, neighbour.modelID: nextGeometry],
                                                           walkingAreas: [(road.position, 108), (neighbour.position, 108)])
        precondition(section.owner.instanceCount == 2 && world.step())
        let excluded: Set<UInt64> = [controller.queries.walker, controller.queries.probe]
        // Four original Infernus wheel dummy positions in the facing-zero GTA plane.
        let wheelOffsets: [SIMD3<Float>] = [-0.955, 0.955].flatMap { x in
            [-1.7132179, 1.7133152].map { y in SIMD3(x,y,0) }
        }
        let nearbyCarCenters: [SIMD3<Float>] = [SIMD3(4,3,0), SIMD3(-4,3,0), SIMD3(4,-3,0), SIMD3(-4,-3,0), SIMD3(0,6,0), SIMD3(0,-6,0)]
        let originalFeet = SIMD3<Float>(2046,-1613,12.3828125)
        let parking = nearbyCarCenters.compactMap {
            section.parkedRoadSupport(near: originalFeet + $0, wheelOffsets: wheelOffsets, forward: SIMD3(0,1,0),
                                       width: 2, length: 5, height: 1.4, excluding: excluded)
        }
        guard !parking.isEmpty, section.parkedRoadSupport(near: originalFeet + SIMD3(500,0,0), wheelOffsets: wheelOffsets,
            forward: SIMD3(0,1,0), width: 2, length: 5, height: 1.4, excluding: excluded) == nil else {
            fatalError("A four-wheel clear parking point on the original road is required")
        }
        print("PASS offline parking on original road under all four wheels, rejected outside coverage")
        // The original nodes14 segment at this location runs east/west.
        let roadCenter = SIMD3<Float>(2046,-1612.25,12.375)
        func rotatedWheels(_ angle: Float) -> [SIMD3<Float>] {
            wheelOffsets.map { SIMD3(cos(angle)*$0.x + sin(angle)*$0.y, -sin(angle)*$0.x + cos(angle)*$0.y, $0.z) }
        }
        guard let aligned = section.parkedCarPlacement(near: originalFeet, heading: 0, road: (roadCenter, SIMD2(1,0)),
                    width: 2, length: 5, height: 1.4, excluding: excluded, wheelOffsets: rotatedWheels),
              abs(abs(sin(aligned.heading)) - 1) < 0.001,
              let legacy = section.parkedCarPlacement(near: originalFeet, heading: 0, road: nil,
                    width: 2, length: 5, height: 1.4, excluding: excluded, wheelOffsets: rotatedWheels),
              legacy.heading == 0 else { fatalError("Road alignment or earlier receipt parking failed") }
        let direction = SIMD3<Float>(sin(aligned.heading), cos(aligned.heading), 0)
        for metres in [3, 6, 9, 12] {
            guard section.parkedRoadSupport(near: aligned.floor + direction * Float(metres),
                    wheelOffsets: rotatedWheels(aligned.heading), forward: direction, width: 2, length: 5,
                    height: 1.4, excluding: excluded) != nil else { fatalError("Original road blocked the aligned approach") }
        }
        print("PASS source-aligned starter footprint on original COL, 12 m forward clearance and older-receipt fallback")

        let raised = originalFeet + SIMD3<Float>(0, 0, 1.00625)
        guard let inAir = section.networkPlacement(at: raised, excluding: excluded),
              !inAir.grounded, inAir.feet == raised, simd_distance(inAir.safeGround, originalFeet) < 0.02,
              section.networkPlacement(at: originalFeet, excluding: excluded)?.grounded == true,
              section.networkPlacement(at: originalFeet - SIMD3(0,0,2), excluding: excluded) == nil,
              section.networkPlacement(at: originalFeet + SIMD3(500,0,1), excluding: excluded) == nil else {
            fatalError("Authoritative placements must retain airborne height only over supported original ground")
        }
        print("PASS grounded and elevated server placements preserve the correct road height and reject missing support")


        func support(_ point: SIMD3<Float>) -> (point: SIMD3<Float>, id: UInt64)? {
            guard let hit = world.raycast(origin: SwiftRapierWorld.gtaToRapier(point + SIMD3(0,0,0.5)),
                                          direction: SIMD3(0,-1,0), distance: 1, excludingColliders: excluded),
                  let source = section.owner.metadata(collider: hit.collider, triangle: hit.triangle) else { return nil }
            return (SwiftRapierWorld.rapierToGTA(hit.point), source.entityID)
        }
        try crossCellRadius(road: road, neighbour: neighbour, model: nextGeometry, section: section, controller: controller, excluded: excluded)
        for edge in shared {
            let a = left[edge]!, b = right[edge]!, mid = (a.start + a.end) * 0.5
            let line = a.end - a.start
            var direction = simd_normalize(SIMD3<Float>(-line.y, line.x, 0))
            if simd_dot(b.opposite - mid, direction) < 0 { direction = -direction }
            guard simd_dot(a.opposite - mid, direction) < 0,
                  let start = support(mid - direction * 0.7), start.id == 0,
                  let end = support(mid + direction * 0.7), end.id == 1 else { continue }
            controller.reset(feet: start.point, grounded: true)
            var observed = Set<UInt64>(), groundedTicks = 0
            for _ in 0..<60 {
                let state = controller.update(delta: 1.0 / 60, displacement: direction * (1.4 / 60), geometryReady: true)
                guard let sample = support(state.feet) else { fatalError("Lost original collision at the road boundary") }
                observed.insert(sample.id)
                if state.grounded { groundedTicks += 1 }
            }
            let feet = controller.state.feet
            precondition(observed == [0, 1] && support(feet)?.id == 1 && groundedTicks >= 58 && simd_distance(feet, end.point) < 0.2,
                         "The production on-foot motor failed to traverse the original road boundary")
            print("PASS native character crossed from original \(road.modelName!) onto \(neighbour.modelName!), \(groundedTicks)/60 grounded ticks")
            return
        }
        fatalError("Could not validate a common walkable edge in both original collision models")
    }
    /// Find a supported segment on the actual second road that leaves the
    /// first cell's 108 m radius. Both sides must use the same original COL.
    private static func crossCellRadius(road: NativeWorldPlacement.Instance, neighbour: NativeWorldPlacement.Instance,
                                        model: NativeRenderWareCollision.Model, section: NativeInstalledSectionCollision,
                                        controller: NativeCharacterController, excluded: Set<UInt64>) throws {
        let matrix = try neighbour.worldTransform()
        let vertices = model.mesh.vertices.map { p -> SIMD3<Float> in
            let v = matrix * SIMD4(p, 1)
            return SIMD3(v.x, v.y, v.z)
        }
        func radius(_ p: SIMD3<Float>, from center: SIMD3<Float>) -> Float { hypot(p.x - center.x, p.y - center.y) }
        for face in model.mesh.faces {
            let points = [vertices[Int(face.a)], vertices[Int(face.b)], vertices[Int(face.c)]]
            let normal = simd_cross(points[1] - points[0], points[2] - points[0])
            guard simd_length(normal) > 1, abs(simd_normalize(normal).z) >= 0.9 else { continue }
            let centroid = (points[0] + points[1] + points[2]) / 3
            let interior = points.map { $0 * 0.90 + centroid * 0.10 }
            guard let begin = interior.first(where: { radius($0, from: road.position) < 107 }),
                  let end = interior.first(where: { radius($0, from: road.position) > 109 }) else { continue }
            var lo = begin, hi = end
            for _ in 0..<20 {
                let middle = (lo + hi) * 0.5
                if radius(middle, from: road.position) < 108 { lo = middle } else { hi = middle }
            }
            let middle = (lo + hi) * 0.5, direction = simd_normalize(end - begin)
            let horizontal = simd_normalize(SIMD3(direction.x, direction.y, 0))
            guard let start = section.restoredFeet(near: middle - direction * 0.7, excluding: excluded),
                  let finish = section.restoredFeet(near: middle + direction * 0.7, excluding: excluded),
                  radius(start, from: road.position) < 108, radius(finish, from: road.position) > 108,
                  radius(finish, from: neighbour.position) < 108 else { continue }
            controller.reset(feet: start, grounded: true)
            var grounded = 0
            for _ in 0..<60 {
                let state = controller.update(delta: 1.0 / 60, displacement: horizontal * (1.4 / 60), geometryReady: true)
                guard section.floorBelow(state.feet, excluding: excluded) != nil else { fatalError("Lost support at the cell radius") }
                if state.grounded { grounded += 1 }
            }
            let final = controller.state.feet
            precondition(grounded >= 58 && radius(final, from: road.position) > 108 && simd_distance(final, finish) < 0.2)
            precondition(section.restoredFeet(near: final, excluding: excluded) != nil)
            precondition(section.floorBelow(road.position + SIMD3(0,1000,8), excluding: excluded) == nil)
            print("PASS original road leaves primary cell into adjacent-only coverage, \(grounded)/60 grounded ticks and saved-position restore")
            return
        }
        fatalError("No usable original road segment spanning the two cell ranges")
    }

}
