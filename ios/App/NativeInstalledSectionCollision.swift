// SPDX-License-Identifier: AGPL-3.0-only
import simd

/// An installed IPL placement may straddle several sectors or have its origin
/// far from the road beneath the player. Measure to its transformed footprint.
struct NativeInstalledFootprint {
    let low: SIMD2<Float>
    let high: SIMD2<Float>

    func distanceSquared(to point: SIMD3<Float>) -> Float {
        let xy = SIMD2(point.x, point.y)
        let outside = simd_max(.zero, simd_max(low - xy, xy - high))
        return simd_length_squared(outside)
    }
}

/// Index conservative admission bounds once. Roads that cross a sector edge
/// are discoverable from both sides, and distant proxies use coarser sectors.
struct NativeInstalledSectorIndex {
    private struct Sector: Hashable { let level: Int; let x: Int32; let y: Int32 }
    private static let widths: [Double] = [128, 512, 2048, 8192]
    private var entries: [Sector: [Int]] = [:]
    private var unbounded: [Int] = []

    private static func coordinate(_ value: Double, width: Double) -> Int32? {
        Int32(exactly: floor(value / width))
    }

    mutating func add(_ index: Int, footprint: NativeInstalledFootprint, radius: Float) {
        let pad = Double(radius.nextUp)
        // Round outwards across a Float boundary so the exact narrow-phase
        // comparison remains authoritative for contacts on a sector seam.
        let lowX = Double(footprint.low.x.nextDown) - pad
        let lowY = Double(footprint.low.y.nextDown) - pad
        let highX = Double(footprint.high.x.nextUp) + pad
        let highY = Double(footprint.high.y.nextUp) + pad
        for (level, width) in Self.widths.enumerated() {
            guard highX >= lowX, highY >= lowY,
                  highX - lowX <= 2 * width, highY - lowY <= 2 * width,
                  let x0 = Self.coordinate(lowX, width: width), let x1 = Self.coordinate(highX, width: width),
                  let y0 = Self.coordinate(lowY, width: width), let y1 = Self.coordinate(highY, width: width) else { continue }
            for x in x0...x1 {
                for y in y0...y1 { entries[Sector(level: level, x: x, y: y), default: []].append(index) }
            }
            return
        }
        unbounded.append(index)
    }

    func candidates(near point: SIMD3<Float>) -> Set<Int> {
        var found = Set(unbounded)
        for (level, width) in Self.widths.enumerated() {
            guard let x = Self.coordinate(Double(point.x), width: width),
                  let y = Self.coordinate(Double(point.y), width: width) else { continue }
            if let rows = entries[Sector(level: level, x: x, y: y)] { found.formUnion(rows) }
        }
        return found
    }
}

/// Owns a section's IPL bodies in the same Rapier world used for normal gameplay.
/// Destruction or an incomplete registration removes only this section's bodies.
final class NativeInstalledSectionCollision {
    private static let admissionRadius: Float = 96
    let owner: NativeRenderWareCollisionWorld
    private let world: SwiftRapierWorld
    private let instances: [NativeWorldPlacement.Instance]
    typealias SpawnArea = (center: SIMD3<Float>, radius: Float)
    private let walkingAreas: [SpawnArea]
    private let walkingAreaSectors: NativeInstalledSectorIndex
    private let usesAuthoredFootprintCoverage: Bool
    private var bottom = Float.infinity, top = -Float.infinity
    private let collisionModels: [Int: NativeRenderWareCollision.Model]
    private let collisionPages: [Int: NativeISORegionInstallation.CollisionPage]

    private struct Placement {
        let sourceIndex: Int
        let entityID: UInt64
        let transform: NativeRenderWareCollisionWorld.Transform
        let footprint: NativeInstalledFootprint
    }
    // The original LAe road meshes use DEFAULT for the carriageway and
    // PAVEMENT on its raised edges. Do not classify unlabelled rooftops as roads.
    private var originalDefaultRoadOwners: Set<UInt64> = []
    private var placements: [Placement] = []
    private var sectors = NativeInstalledSectorIndex()
    private var active: [Int: NativeRenderWareCollisionWorld.Handle] = [:]
    private var lastFocus: SIMD3<Float>?
    private var admittedFocus: SIMD3<Float>?
    private let streamsCollision: Bool
    var activeOccurrences: Set<UInt64> { Set(active.values.map(\.entityID)) }
    var activeColliderIDs: Set<SwiftRapierWorld.ColliderID> {
        Set(active.values.flatMap { owner.colliderIDs(for: $0) ?? [] })
    }

    init(world: SwiftRapierWorld, instances: [NativeWorldPlacement.Instance], sourceSlots: [Int],
         collisions: [Int: NativeRenderWareCollision.Model], collisionPages: [Int: NativeISORegionInstallation.CollisionPage] = [:],
         overrides: [String: NativeRenderWareCollision.Model] = [:],
         walkingAreas: [SpawnArea] = [], usesAuthoredFootprintCoverage: Bool = false,
         streamingNear focus: SIMD3<Float>? = nil, acceptsVisualOnlyPlacements: Bool = false) throws {
        let failure = NativeRenderWareCollisionWorld.Failure.invalid("IPL slot or original collision model mismatch")
        guard instances.count == sourceSlots.count, Set(sourceSlots).count == sourceSlots.count else { throw failure }
        guard walkingAreas.allSatisfy({ $0.radius.isFinite && $0.radius > 0 && $0.center.x.isFinite && $0.center.y.isFinite && $0.center.z.isFinite }) else { throw failure }
        streamsCollision = focus != nil
        self.usesAuthoredFootprintCoverage = usesAuthoredFootprintCoverage && streamsCollision
        self.walkingAreas = walkingAreas
        var areaSectors = NativeInstalledSectorIndex()
        for (index, area) in walkingAreas.enumerated() {
            let point = SIMD2(area.center.x, area.center.y)
            areaSectors.add(index, footprint: .init(low: point, high: point), radius: area.radius)
        }
        walkingAreaSectors = areaSectors
        self.world = world
        self.instances = instances
        var collisions = collisions
        var collisionPages = collisionPages
        if !overrides.isEmpty {
            var applied: Set<Int> = []
            for instance in instances where applied.insert(instance.modelID).inserted {
                let id = instance.modelID
                guard collisions[id] != nil || collisionPages[id] != nil,
                      let name = instance.modelName?.lowercased(), let model = overrides[name],
                      (collisions[id]?.name ?? collisionPages[id]?.name)?.lowercased() == name,
                      model.name?.lowercased() == name,
                      model.isAuthoredNonSolid || NativeWorldFootprint.physicalBounds(of: model) != nil else { continue }
                collisions[id] = model
                collisionPages.removeValue(forKey: id)
            }
        }
        collisionModels = collisions
        self.collisionPages = collisionPages
        owner = try .init(world: world)
        var residentBounds: [Int: NativeWorldFootprint.Bounds] = [:]
        do {
            for index in instances.indices {
                let instance = instances[index], modelID = instance.modelID
                let model = collisions[modelID], page = collisionPages[modelID]
                guard let id = UInt64(exactly: sourceSlots[index]), let name = instance.modelName else { throw failure }
                // Verified indoor decorations can lack an authored COL.
                if acceptsVisualOnlyPlacements, model == nil, page == nil { continue }
                guard (model?.name ?? page?.name)?.lowercased() == name.lowercased() else { throw failure }
                if model?.isAuthoredNonSolid == true || (model == nil && page?.bounds == nil) { continue }
                if residentBounds[modelID] == nil, let model {
                    residentBounds[modelID] = NativeWorldFootprint.physicalBounds(of: model)
                }
                guard let bounds = page?.bounds ?? residentBounds[modelID] else { throw failure }
                switch (instance.modelID, name.lowercased()) {
                case (5504, "laeroad39"), (5391, "laeroad01"), (4108, "roads01b_lan"), (11308, "roadssfse41"):
                    originalDefaultRoadOwners.insert(id)
                default: break
                }
                let matrix = try instance.worldTransform()
                let axes = simd_float3x3(SIMD3(matrix.columns.0.x, matrix.columns.0.y, matrix.columns.0.z),
                                         SIMD3(matrix.columns.1.x, matrix.columns.1.y, matrix.columns.1.z),
                                         SIMD3(matrix.columns.2.x, matrix.columns.2.y, matrix.columns.2.z))
                let center = axes * ((bounds.minimum + bounds.maximum) * 0.5) + instance.position
                let half = (bounds.maximum - bounds.minimum) * 0.5
                let extent = abs(axes.columns.0) * half.x + abs(axes.columns.1) * half.y + abs(axes.columns.2) * half.z
                let low = center - extent, high = center + extent
                guard low.x.isFinite, low.y.isFinite, low.z.isFinite, high.x.isFinite, high.y.isFinite, high.z.isFinite else { throw failure }
                bottom = min(bottom, low.z)
                top = max(top, high.z)
                let footprint = NativeInstalledFootprint(low: SIMD2(low.x, low.y), high: SIMD2(high.x, high.y))
                if streamsCollision { sectors.add(placements.count, footprint: footprint, radius: Self.admissionRadius) }
                let transform = NativeRenderWareCollisionWorld.Transform(position: instance.position, rotation: simd_quatf(axes))
                placements.append(.init(sourceIndex: index, entityID: id, transform: transform, footprint: footprint))
            }
            if let focus { try stream(near: focus, force: true) }
            else {
                var decoded: [Int: NativeRenderWareCollision.Model] = [:]
                for (i, placement) in placements.enumerated() { active[i] = try insert(placement, decoded: &decoded) }
            }
        } catch {
            owner.removeAll()
            throw error
        }
    }

    private func collisionModel(_ modelID: Int, decoded: inout [Int: NativeRenderWareCollision.Model]) throws -> NativeRenderWareCollision.Model? {
        if let model = collisionModels[modelID] ?? decoded[modelID] { return model }
        guard let page = collisionPages[modelID] else { return nil }
        let model = try page.model()
        decoded[modelID] = model
        return model
    }

    private func insert(_ placement: Placement, decoded: inout [Int: NativeRenderWareCollision.Model]) throws -> NativeRenderWareCollisionWorld.Handle {
        let modelID = instances[placement.sourceIndex].modelID
        guard let model = try collisionModel(modelID, decoded: &decoded) else {
            throw NativeRenderWareCollisionWorld.Failure.invalid("missing original collision page")
        }
        let handle = try owner.insert(.init(id: placement.entityID, model: model, transform: placement.transform))
        // Placement bodies carry model-local transforms, but map collision
        // belongs to the same static query group as the other terrain loader.
        guard let colliders = owner.colliderIDs(for: handle),
              colliders.allSatisfy({ world.setColliderGroups($0, collision: 0x0001ffff, solver: 0xffffffff) }) else {
            _ = owner.remove(handle)
            throw NativeRenderWareCollisionWorld.Failure.bridge("static original world collision groups")
        }
        return handle
    }

    /// Admit all newly required shapes before retiring any old support. If
    /// insertion fails, remove the new shapes and preserve the previous set.
    func stream(near point: SIMD3<Float>, retaining oldPoint: SIMD3<Float>? = nil, force: Bool = false) throws {
        guard streamsCollision else { return }
        guard point.x.isFinite, point.y.isFinite, point.z.isFinite else {
            throw NativeRenderWareCollisionWorld.Failure.invalid("nonfinite streaming position")
        }
        if !force, let lastFocus, simd_length_squared(point - lastFocus) < 12 * 12 { return }
        var added: [(Int, NativeRenderWareCollisionWorld.Handle)] = []
        var retired: [Int] = []
        var decoded: [Int: NativeRenderWareCollision.Model] = [:]
        do {
            let candidates = sectors.candidates(near: point).union(active.keys)
            for index in candidates.sorted() {
                let placement = placements[index]
                let distance = placement.footprint.distanceSquared(to: point)
                if active[index] != nil {
                    if distance > 128 * 128, oldPoint.map({ placement.footprint.distanceSquared(to: $0) > 128 * 128 }) ?? true {
                        retired.append(index)
                    }
                } else if distance <= Self.admissionRadius * Self.admissionRadius {
                    added.append((index, try insert(placement, decoded: &decoded)))
                }
            }
        } catch {
            for (_, handle) in added { _ = owner.remove(handle) }
            throw error
        }
        for (index, handle) in added { active[index] = handle }
        for index in retired {
            if let handle = active.removeValue(forKey: index) { _ = owner.remove(handle) }
        }
        // Retention spans the admission/ground-query transaction. Revisit
        // the old support on the first ordinary tick, even while stationary.
        admittedFocus = point
        lastFocus = oldPoint == nil ? point : nil
    }

    func containsMappedPosition(_ point: SIMD3<Float>) -> Bool {
        guard point.x.isFinite, point.y.isFinite else { return false }
        let inside = walkingAreaSectors.candidates(near: point).contains { index in
            let area = walkingAreas[index]
            let offset = point - area.center
            return offset.x * offset.x + offset.y * offset.y <= area.radius * area.radius
        }
        return inside || (usesAuthoredFootprintCoverage && sectors.candidates(near: point).contains {
            placements[$0].footprint.distanceSquared(to: point) == 0
        })
    }

    /// Queries against the live Rapier world can only certify a clear ray
    /// where every original collider has been registered.
    func residentCoveredDistance(from origin: SIMD3<Float>, direction: SIMD3<Float>, distance: Float, radius queryRadius: Float = 0) -> Float {
        guard distance.isFinite, distance > 0, queryRadius.isFinite, queryRadius >= 0 else { return 0 }
        var limit = distance
        if streamsCollision {
            guard let focus = admittedFocus else { return 0 }
            let offset = SIMD2(Double(origin.x) - Double(focus.x), Double(origin.y) - Double(focus.y))
            let horizontal = SIMD2(Double(direction.x), Double(direction.y))
            let a = simd_length_squared(horizontal)
            let radius = Double(Self.admissionRadius-queryRadius)
            guard radius > 0 else { return 0 }
            let c = simd_length_squared(offset) - radius * radius
            guard c.isFinite, c <= 0, a.isFinite else { return 0 }
            if a >= 1e-16 {
                let b = simd_dot(offset, horizontal)
                let exit = (-b + sqrt(max(0, b * b - a * c))) / a
                limit = Float(min(Double(distance), exit))
            }
        }
        return coveredDistance(from: origin, direction: direction, distance: limit, radius: queryRadius)
    }

    /// Continuous horizontal coverage of a ray by the installed circular cells.
    /// Return the first gap, even when a farther cell contains the endpoint.
    func coveredDistance(from origin: SIMD3<Float>, direction: SIMD3<Float>, distance: Float, radius queryRadius: Float = 0) -> Float {
        guard distance.isFinite, distance > 0, queryRadius.isFinite, queryRadius >= 0, containsMappedPosition(origin) else { return 0 }
        let horizontal = SIMD2<Double>(Double(direction.x), Double(direction.y))
        let a = simd_length_squared(horizontal)
        guard a.isFinite else { return 0 }
        if a < 1e-16 {
            if queryRadius == 0 { return distance }
            let covered = walkingAreaSectors.candidates(near: origin).contains { index in
                let area=walkingAreas[index],radius=area.radius-queryRadius
                return radius>0 && simd_length_squared(SIMD2(origin.x-area.center.x,origin.y-area.center.y))<=radius*radius
            } || (usesAuthoredFootprintCoverage && sectors.candidates(near: origin).contains { index in
                let footprint=placements[index].footprint
                return (0..<2).allSatisfy{origin[$0]>=footprint.low[$0]+queryRadius && origin[$0]<=footprint.high[$0]-queryRadius}
            })
            return covered ? distance:0
        }
        func interval(in area: SpawnArea) -> (Double, Double)? {
            let radius=Double(area.radius-queryRadius)
            guard radius>0 else{return nil}
            let offset = SIMD2<Double>(Double(origin.x-area.center.x), Double(origin.y-area.center.y))
            let b = simd_dot(offset, horizontal)
            let discriminant = b*b - a*(simd_length_squared(offset) - radius*radius)
            guard discriminant >= 0 else { return nil }
            let span = sqrt(discriminant)
            return ((-b-span)/a, (-b+span)/a)
        }
        // A circular cell is convex. An interval containing both ends
        // certifies this ray without scanning every installed world cell.
        for index in walkingAreaSectors.candidates(near: origin) {
            if let (start, end) = interval(in: walkingAreas[index]), start <= 0, end >= Double(distance) {
                return distance
            }
        }
        var intervals = walkingAreas.compactMap(interval(in:))
        func mergedDistance(_ ranges: [(Double, Double)]) -> Float {
            var end = 0.0
            for interval in ranges.sorted(by: { $0.0 < $1.0 }) {
                if interval.0 > end + 1e-6 { break }
                end = max(end, interval.1)
            }
            return min(distance, Float(end))
        }
        let firstGap = mergedDistance(intervals)
        guard usesAuthoredFootprintCoverage, firstGap < distance else { return firstGap }
        // The physical-sector index is padded by 96 m, so these samples also
        // find narrow transformed footprints between two sample points.
        let horizontalSpeed = sqrt(a)
        let strideLength = Float(64 / horizontalSpeed)
        let collectedEnd = min(distance, 10_000 / Float(horizontalSpeed))
        var candidates = Set<Int>()
        for value in stride(from: 0, through: collectedEnd, by: strideLength) {
            candidates.formUnion(sectors.candidates(near: origin + direction * value))
        }
        for index in candidates {
            let footprint = placements[index].footprint
            var start = 0.0, end = Double(distance)
            for axis in 0..<2 {
                let low = Double(footprint.low[axis]+queryRadius) - Double(origin[axis])
                let high = Double(footprint.high[axis]-queryRadius) - Double(origin[axis])
                if low>high {end = -1;break}
                let speed = horizontal[axis]
                if abs(speed) < 1e-10 {
                    if low > 0 || high < 0 { end = -1; break }
                    continue
                }
                start = max(start, min(low / speed, high / speed))
                end = min(end, max(low / speed, high / speed))
            }
            if start <= end { intervals.append((start, end)) }
        }
        return mergedDistance(intervals)
    }

    struct FloorHit {
        let point: SIMD3<Float>
        let walkable: Bool
        let validParkingSurface: Bool
        let drivingSurface: Bool
    }

    private func hitBelow(_ origin: SIMD3<Float>, distance: Float, excluding: Set<SwiftRapierWorld.ColliderID>) -> FloorHit? {
        guard distance.isFinite, distance > 0, walkingAreas.isEmpty || containsMappedPosition(origin) else { return nil }
        let start = SwiftRapierWorld.gtaToRapier(origin)
        var ignored = excluding
        while let hit = world.raycast(origin: start, direction: SIMD3(0, -1, 0),
                                      distance: distance, excludingColliders: ignored) {
            // A car can cover the static floor query without belonging to the
            // installed world. Keep looking for the authored surface below it.
            guard let metadata = owner.metadata(collider: hit.collider, triangle: hit.triangle) else {
                guard ignored.insert(hit.collider).inserted else { return nil }
                continue
            }
            let material = metadata.surface.map { Int($0.material) }
            let originalDefaultRoad = material == 0 && originalDefaultRoadOwners.contains(metadata.entityID)
            let parking = material.map { (1...8).contains($0) } == true || originalDefaultRoad
            let lane = material.map { (1...3).contains($0) } == true || originalDefaultRoad
            return FloorHit(point: SwiftRapierWorld.rapierToGTA(hit.point), walkable: SwiftRapierWorld.rapierToGTA(hit.normal).z >= 0.65,
                            validParkingSurface: parking, drivingSurface: lane)
        }
        return nil
    }

    /// A walk off a high ledge remains in the simulation if this installation
    /// contains geometry beneath it. The ray spans at most the physical bounds.
    func floorBelow(_ feet: SIMD3<Float>, excluding: Set<SwiftRapierWorld.ColliderID>) -> FloorHit? {
        guard bottom.isFinite, top.isFinite else { return nil }
        var start = feet
        start.z = min(feet.z + 0.45, top + 0.45)
        return hitBelow(start, distance: start.z - bottom + 0.05, excluding: excluding)
    }

    /// Resolves only authored triangles/spheres/boxes owned by this installation.
    /// An empty area between loaded pieces never becomes an implicit floor.
    func support(near feet: SIMD3<Float>, above: Float, below: Float,
                 excluding: Set<SwiftRapierWorld.ColliderID>, requiresDrivingSurface: Bool = false) -> SIMD3<Float>? {
        let start = feet + SIMD3(0, 0, above)
        guard let hit = hitBelow(start, distance: above + below, excluding: excluding), hit.walkable,
              !requiresDrivingSurface || hit.drivingSurface else { return nil }
        return hit.point
    }

    /// Validate the mounted wheels and body against original collision before
    /// creating a free-roam car. Input and output are GTA positions.
    func parkedRoadSupport(near point: SIMD3<Float>, wheelOffsets: [SIMD3<Float>], forward: SIMD3<Float>,
                           width: Float, length: Float, height: Float, excluding: Set<SwiftRapierWorld.ColliderID>,
                           requiresDrivingSurface: Bool = false) -> SIMD3<Float>? {
        guard (4...8).contains(wheelOffsets.count), (0.5...4).contains(width), (1...10).contains(length),
              (0.6...5).contains(height), containsMappedPosition(point) else { return nil }
        var low = Float.infinity, high = -Float.infinity
        for offset in [SIMD3<Float>.zero] + wheelOffsets {
            let location = point + SIMD3(offset.x, offset.y, 1.3)
            guard let hit = hitBelow(location, distance: 2.6, excluding: excluding), hit.walkable,
                  requiresDrivingSurface ? hit.drivingSurface : hit.validParkingSurface else { return nil }
            low = min(low, hit.point.z); high = max(high, hit.point.z)
        }
        // Avoid unstable parking across a high kerb or between two levels.
        guard high - low <= 0.45 else { return nil }
        let floor = SIMD3(point.x, point.y, high)
        let side = SIMD3(forward.y, -forward.x, 0)
        let radius = min(width * 0.31, height * 0.38)
        for across: Float in [-0.24, 0.24] {
            for along: Float in [-0.36, 0, 0.36] {
                let center = floor + side * (across * width) + forward * (along * length) + SIMD3(0,0,radius + 0.18)
                guard world.sphereIntersections(center: SwiftRapierWorld.gtaToRapier(center), radius: radius,
                                                excludingColliders: excluding).isEmpty else { return nil }
            }
        }
        return floor
    }

    /// Prefer the original street axis, validating the initial footprint and both
    /// ends of the first car length of travel. Older receipts supply only a heading.
    func parkedCarPlacement(near feet: SIMD3<Float>, heading: Float,
                            road: (center: SIMD3<Float>, forward: SIMD2<Float>, permitsReverse: Bool)?,
                            width: Float, length: Float, height: Float,
                            excluding: Set<SwiftRapierWorld.ColliderID>,
                            avoiding: [SIMD3<Float>] = [],
                            wheelOffsets: (Float) -> [SIMD3<Float>]) -> (floor: SIMD3<Float>, heading: Float)? {
        guard heading.isFinite else { return nil }
        func placement(angle: Float, center: SIMD3<Float>?, requiresDrivingSurface: Bool = false) -> (SIMD3<Float>, Float)? {
            let forward = SIMD3<Float>(sin(angle), cos(angle), 0), side = SIMD3(forward.y, -forward.x, 0)
            let wheels = wheelOffsets(angle)
            func support(_ at: SIMD3<Float>) -> SIMD3<Float>? {
                parkedRoadSupport(near: at, wheelOffsets: wheels, forward: forward,
                                  width: width, length: length, height: height, excluding: excluding,
                                  requiresDrivingSurface: requiresDrivingSurface)
            }
            let offsets: [SIMD2<Float>] = [.init(4,3),.init(-4,3),.init(4,-3),.init(-4,-3),.init(0,6),.init(0,-6)]
            var positions = offsets.map { feet + side * $0.x + forward * $0.y }
            if let center {
                let center = SIMD3(center.x, center.y, feet.z)
                // Original path links can be offset from the driveable
                // collision. Sample both sides, including the projection itself.
                let lanes: [Float] = requiresDrivingSurface ? [0,2,-2,4,-4,6,-6] : [width]
                let along: [Float] = requiresDrivingSurface ? [0,3,-3] : [3,-3]
                let nearby = lanes.flatMap { lane in
                    along.map { center + side * lane + forward * $0 }
                }.filter {
                    (9...64).contains(simd_length_squared($0 - feet))
                }.sorted {
                    simd_distance_squared($0, feet) < simd_distance_squared($1, feet)
                }
                positions.insert(contentsOf: nearby, at: 0)
            }
            for position in positions {
                if avoiding.contains(where: { simd_distance_squared(position, $0) < 16 }) { continue }
                guard let floor = support(position) else { continue }
                if center != nil {
                    guard let next = support(floor + forward * 3), support(next + forward * 3) != nil else { continue }
                }
                return (floor, angle)
            }
            return nil
        }
        if let road {
            let angle = atan2(road.forward.x, road.forward.y)
            let directions = road.permitsReverse ? [angle, angle + .pi] : [angle]
            for requiresRoad in [true, false] {
                for direction in directions {
                    if let result = placement(angle: direction, center: road.center, requiresDrivingSurface: requiresRoad) {
                        return result
                    }
                }
            }
        }
        return placement(angle: heading, center: nil)
    }

    private func hasClearance(_ feet: SIMD3<Float>, excluding: Set<SwiftRapierWorld.ColliderID>) -> Bool {
        let center = SwiftRapierWorld.gtaToRapier(feet + SIMD3(0, 0, 0.95))
        return world.intersections(center: center, halfHeight: 0.52, radius: 0.32,
                                   flags: 1 << 3, excludingColliders: excluding).isEmpty
    }

    enum FootRecovery {
        case ground(SIMD3<Float>)
        case water(SIMD3<Float>)

        var point: SIMD3<Float> {
            switch self {
            case .ground(let feet), .water(let feet): return feet
            }
        }

        var grounded: Bool {
            if case .ground = self { return true }
            return false
        }
    }

    struct NetworkPlacement {
        let feet: SIMD3<Float>
        let recovery: FootRecovery
        let grounded: Bool
    }

    /// A normal placement preserves an airborne or submerged position. Find-Z
    /// requires solid support. A verified exterior water surface can support a
    /// fall or a swim even when the disc has no collision mesh for its seabed.
    func networkPlacement(at feet: SIMD3<Float>, excluding: Set<SwiftRapierWorld.ColliderID>,
                          ground: Bool = false, waterLevel: Float? = nil) -> NetworkPlacement? {
        guard feet.x.isFinite, feet.y.isFinite, feet.z.isFinite,
              abs(feet.z) <= NativeRenderWareCollisionWorld.Limits().coordinateMagnitude else { return nil }
        if containsMappedPosition(feet) {
            if let floor = restoredFeet(near: feet, excluding: excluding) {
                // Spawn/save recovery tolerates a small gap. A server may place
                // the actor intentionally above the floor, even within that gap.
                let contactTolerance = 4 * max(floor.z.ulp, feet.z.ulp)
                if !ground && feet.z - floor.z > contactTolerance {
                    guard hasClearance(feet, excluding: excluding) else { return nil }
                    return .init(feet: feet, recovery: .ground(floor), grounded: false)
                }
                return .init(feet: floor, recovery: .ground(floor), grounded: true)
            }
            if let floor = floorBelow(feet, excluding: excluding) {
                if floor.walkable, hasClearance(floor.point, excluding: excluding) {
                    if ground { return .init(feet: floor.point, recovery: .ground(floor.point), grounded: true) }
                    guard feet.z > floor.point.z, hasClearance(feet, excluding: excluding) else { return nil }
                    return .init(feet: feet, recovery: .ground(floor.point), grounded: false)
                }
                // A wall or an obstructed floor is no substitute for a clear
                // water column. Only allow water above that obstruction.
                guard let waterLevel, waterLevel > floor.point.z, feet.z > floor.point.z else { return nil }
            }
        }
        guard !ground, let waterLevel, waterLevel.isFinite,
              hasClearance(feet, excluding: excluding) else { return nil }
        let surface = SIMD3(feet.x, feet.y, waterLevel)
        guard hasClearance(surface, excluding: excluding) else { return nil }
        return .init(feet: feet, recovery: .water(surface), grounded: false)
    }

    /// An ENEX arrival may be obstructed. Probe the original two rings only
    /// for local doorway transitions, with supported feet and a clear route.
    func doorwayPlacement(at feet: SIMD3<Float>, excluding: Set<SwiftRapierWorld.ColliderID>) -> NetworkPlacement? {
        func supported(_ point: SIMD3<Float>) -> SIMD3<Float>? {
            guard let floor = support(near: point, above: 0.65, below: 1.25, excluding: excluding),
                  hasClearance(floor, excluding: excluding) else { return nil }
            return floor
        }
        func placement(_ point: SIMD3<Float>) -> NetworkPlacement {
            .init(feet: point, recovery: .ground(point), grounded: true)
        }
        if let floor = supported(feet) { return placement(floor) }
        let origin = SwiftRapierWorld.gtaToRapier(feet + SIMD3(0, 0, 1))
        for radius: Float in [1.25, 2] {
            for index in 0..<8 {
                let angle = Float(index) * (.pi / 4)
                let point = feet + radius * SIMD3(cos(angle), sin(angle), 0)
                guard let floor = supported(point) else { continue }
                let target = SwiftRapierWorld.gtaToRapier(floor + SIMD3(0, 0, 1))
                let offset = target - origin
                let distance = simd_length(offset)
                guard distance > 0, world.raycast(origin: origin, direction: offset / distance, distance: distance,
                                                  excludingColliders: excluding) == nil else { continue }
                return placement(floor)
            }
        }
        return nil
    }

    func restoredFeet(near feet: SIMD3<Float>, excluding: Set<SwiftRapierWorld.ColliderID>) -> SIMD3<Float>? {
        guard let floor = support(near: feet, above: 0.34, below: 0.34, excluding: excluding),
              hasClearance(floor, excluding: excluding) else { return nil }
        return floor
    }

    func walkingSpawn(excluding: Set<SwiftRapierWorld.ColliderID>, within area: SpawnArea? = nil) throws -> SIMD3<Float> {
        let area = area ?? walkingAreas.first
        if let area {
            guard area.radius.isFinite, area.radius > 0, area.center.x.isFinite, area.center.y.isFinite, area.center.z.isFinite else {
                throw NativeRenderWareCollisionWorld.Failure.invalid("invalid walking cell")
            }
            if let feet = support(near: area.center, above: 1.5, below: 2, excluding: excluding), hasClearance(feet, excluding: excluding) {
                return feet
            }
        }
        var best: (area: Float, distance: Float, feet: SIMD3<Float>)?
        var decoded: [Int: NativeRenderWareCollision.Model] = [:]
        let sourceIndices = collisionPages.isEmpty ? Array(instances.indices) : active.keys.sorted().map { placements[$0].sourceIndex }
        for index in sourceIndices {
            let instance = instances[index]
            guard let mesh = try collisionModel(instance.modelID, decoded: &decoded)?.mesh else { continue }
            let matrix = try instance.worldTransform()
            func placed(_ index: UInt32) -> SIMD3<Float> {
                let p = matrix * SIMD4(mesh.vertices[Int(index)], 1)
                return SIMD3(p.x, p.y, p.z)
            }
            for face in mesh.faces {
                let a = placed(face.a), b = placed(face.b), c = placed(face.c)
                let normal = simd_cross(b - a, c - a), faceArea = simd_length(normal)
                guard faceArea > 0, abs(normal.z) >= 0.85 * faceArea else { continue }
                let centroid = (a + b + c) / 3
                var distance: Float = 0
                if let area {
                    let offset = centroid - area.center
                    guard offset.x * offset.x + offset.y * offset.y <= area.radius * area.radius else { continue }
                    distance = simd_length_squared(offset)
                }
                if let best, distance > best.distance || (distance == best.distance && faceArea <= best.area) { continue }
                guard let feet = support(near: centroid, above: 0.4, below: 0.4, excluding: excluding),
                      abs(feet.z - centroid.z) < 0.05 else { continue }
                guard hasClearance(feet, excluding: excluding) else { continue }
                best = (faceArea, distance, feet)
            }
        }
        guard let best else { throw NativeRenderWareCollisionWorld.Failure.invalid("no clear walkable original surface") }
        return best.feet
    }
}
