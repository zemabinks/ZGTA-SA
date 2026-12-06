// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import simd

/// Thread-confined owner of authored COL instances in an existing Rapier world.
/// It does not install world step callbacks or change collision/solver groups.
final class NativeRenderWareCollisionWorld {
    typealias EntityID = UInt64
    typealias COL = NativeRenderWareCollision
    struct Limits {
        var instances = 2_048
        var colliders = 65_536
        var shapesPerInstance = 4_096
        var meshFaces = 1_000_000
        var meshVertices = 1_000_000
        var coordinateMagnitude: Float = 1_000_000
    }
    enum Failure: LocalizedError, CustomStringConvertible {
        case invalid(String), limit(String), duplicateID, staleHandle, bridge(String)
        var errorDescription: String? { description }
        var description: String {
            switch self {
            case .invalid(let s): return "Invalid authored collision instance: \(s)"
            case .limit(let s): return "Authored collision limit: \(s)"
            case .duplicateID: return "Authored collision entity ID already registered"
            case .staleHandle: return "Stale or foreign authored collision handle"
            case .bridge(let s): return "Authored collision native bridge failure: \(s)"
            }
        }
    }
    struct Transform {
        var position: SIMD3<Float> = .zero
        var rotation = simd_quatf(ix: 0,iy: 0,iz: 0,r: 1)
    }
    struct Instance {
        let id: EntityID
        let model: COL.Model
        var transform = Transform()
        var cameraCollision = true
        /// Explicit Rapier coefficients; no GTA surface coefficient is inferred.
        var friction: Float = 0.8
        var restitution: Float = 0
    }
    struct Handle: Hashable {
        let entityID: EntityID
        let generation: UInt64
        fileprivate let owner: UUID
    }
    enum Primitive: Equatable { case sphere(Int), box(Int), triangles }
    struct Metadata {
        let entityID: EntityID
        let bodyID: SwiftRapierWorld.BodyID
        let primitive: Primitive
        let triangle: Int?
        let surface: COL.Surface?
        var piece: Int? { surface?.flags.map(Int.init) }
    }
    struct Motion {
        let entityID: EntityID
        let bodyID: SwiftRapierWorld.BodyID
        let transform: Transform
        let linearVelocity: SIMD3<Float>
        let angularVelocity: SIMD3<Float>
        func velocity(at point: SIMD3<Float>) -> SIMD3<Float> {
            linearVelocity + simd_cross(angularVelocity,point-transform.position)
        }
    }
    private struct Entry {
        let handle: Handle
        var instance: Instance
        let body: SwiftRapierWorld.BodyID
        let colliders: [SwiftRapierWorld.ColliderID]
        let faces: Int
        let vertices: Int
    }
    private let world: SwiftRapierWorld
    private let limits: Limits
    /// COL has a raw material ID, not the browser's normalized query class.
    /// A caller may supply that classification explicitly; nil stays -1.
    private let surfaceClass: (COL.Surface) -> Int32?
    private let owner = UUID()
    private var nextGeneration: UInt64 = 1
    private var entries: [EntityID: Entry] = [:]
    private var shadowIndices: [EntityID: ShadowIndex] = [:]
    private var byCollider: [SwiftRapierWorld.ColliderID: (EntityID,Primitive)] = [:]
    private var byBody: [SwiftRapierWorld.BodyID: EntityID] = [:]
    private(set) var colliderCount = 0
    private(set) var meshFaceCount = 0
    private(set) var meshVertexCount = 0
    var instanceCount: Int { entries.count }

    init(world: SwiftRapierWorld, limits: Limits = .init(), surfaceClass: @escaping (COL.Surface)->Int32? = { _ in nil }) throws {
        guard limits.instances > 0, limits.colliders > 0, limits.shapesPerInstance > 0,
              limits.meshFaces > 0, limits.meshVertices > 0,
              limits.coordinateMagnitude.isFinite, limits.coordinateMagnitude > 0,
              limits.coordinateMagnitude <= 1_000_000 else { throw Failure.limit("invalid budgets") }
        self.world = world; self.limits = limits; self.surfaceClass = surfaceClass
    }
    deinit { removeAll() }

    @discardableResult
    func insert(_ instance: Instance) throws -> Handle {
        guard entries[instance.id] == nil else { throw Failure.duplicateID }
        let transform = try validated(instance.transform)
        let flatBoxes = try validate(instance.model)
        let model = instance.model
        let faceCount = model.mesh.faces.count + flatBoxes * 2
        let vertexCount = model.mesh.vertices.count + flatBoxes * 4
        let shapeCount = model.spheres.count+model.boxes.count+(model.mesh.faces.isEmpty ? 0 : 1)
        guard model.hasCollisionVolumes else { throw Failure.invalid("model has no authored physical volumes") }
        guard instance.friction.isFinite, instance.friction >= 0, instance.restitution.isFinite,
              (0...1).contains(instance.restitution) else { throw Failure.invalid("contact coefficients") }
        guard entries.count < limits.instances, shapeCount <= limits.shapesPerInstance,
              shapeCount <= limits.colliders-colliderCount,
              faceCount <= limits.meshFaces-meshFaceCount,
              vertexCount <= limits.meshVertices-meshVertexCount else { throw Failure.limit("instance resources") }
        guard nextGeneration < UInt64.max else { throw Failure.limit("generation counter exhausted") }
        guard let body = world.addBody(kind: .kinematicPosition,position: Self.toRapier(transform.position),
            rotation: Self.toRapier(transform.rotation)) else { throw Failure.bridge("kinematic body") }
        var colliders: [SwiftRapierWorld.ColliderID] = [], kinds: [Primitive] = []
        var committed = false
        defer { if !committed { _ = world.removeBody(body) } }
        func add(_ id: SwiftRapierWorld.ColliderID?, kind: Primitive, surface: COL.Surface?) throws {
            guard let id else { throw Failure.bridge("collider creation") }
            colliders.append(id); kinds.append(kind)
            if let surface {
                guard world.setColliderSurface(id,surface: surfaceClass(surface) ?? -1,material: Int32(surface.material)),
                      world.setColliderPiece(id,piece: surface.flags.map(Int32.init) ?? -1) else {
                    throw Failure.bridge("primitive metadata")
                }
            }
            guard world.setColliderFrictionCombine(id,.average) else { throw Failure.bridge("friction rule") }
        }
        for (index,sphere) in model.spheres.enumerated() {
            try add(world.addSphere(radius: sphere.radius,body: body,position: Self.toRapier(sphere.center),
                friction: instance.friction,restitution: instance.restitution),kind: .sphere(index),surface: sphere.surface)
        }
        for (index,box) in model.boxes.enumerated() {
            let widths = box.maximum - box.minimum
            let collider: SwiftRapierWorld.ColliderID?
            if widths.x > 0, widths.y > 0, widths.z > 0 {
                let half = widths * 0.5
                let center = (box.maximum + box.minimum) * 0.5
                collider = world.addBox(halfExtents: SIMD3(half.x, half.z, half.y), body: body,
                    position: Self.toRapier(center), friction: instance.friction, restitution: instance.restitution)
            } else {
                // Preserve the original rectangle and its material metadata
                // when an authored COL box has two nonzero dimensions.
                let axes = (0..<3).filter { widths[$0] > 0 }
                var a = box.minimum, b = box.minimum
                a[axes[0]] = box.maximum[axes[0]]
                b[axes[1]] = box.maximum[axes[1]]
                let mesh = SwiftRapierWorld.TriangleMesh(vertices: [box.minimum, a, box.maximum, b].map(Self.toRapier),
                    indices: [0, 1, 2, 0, 2, 3], surfaces: Array(repeating: surfaceClass(box.surface) ?? -1, count: 2),
                    materials: Array(repeating: Int32(box.surface.material), count: 2))
                collider = world.addTriangleMesh(mesh, body: body, friction: instance.friction, restitution: instance.restitution)
            }
            try add(collider, kind: .box(index), surface: box.surface)
        }
        if !model.mesh.faces.isEmpty {
            let mesh = SwiftRapierWorld.TriangleMesh(vertices: model.mesh.vertices.map(Self.toRapier),
                indices: model.mesh.faces.flatMap { [$0.a,$0.b,$0.c] },
                surfaces: model.mesh.faces.map { surfaceClass($0.surface) ?? -1 },
                materials: model.mesh.faces.map { Int32($0.surface.material) })
            try add(world.addTriangleMesh(mesh,body: body,friction: instance.friction,restitution: instance.restitution),
                kind: .triangles,surface: nil)
        }
        let handle = Handle(entityID: instance.id,generation: nextGeneration,owner: owner)
        nextGeneration += 1
        var stored = instance; stored.transform = transform
        entries[instance.id] = Entry(handle: handle,instance: stored,body: body,colliders: colliders,
            faces: faceCount,vertices: vertexCount)
        byBody[body] = instance.id
        for (collider,kind) in zip(colliders,kinds) { byCollider[collider] = (instance.id,kind) }
        colliderCount += colliders.count; meshFaceCount += faceCount; meshVertexCount += vertexCount
        committed = true
        return handle
    }
    func move(_ handle: Handle, to target: Transform) throws {
        let entry = try require(handle), pose = try validated(target)
        guard world.setNextKinematicPose(entry.body,position: Self.toRapier(pose.position),rotation: Self.toRapier(pose.rotation)) else {
            throw Failure.bridge("next kinematic pose")
        }
        entries[handle.entityID]?.instance.transform = pose
    }
    func setCameraCollision(_ handle: Handle, enabled: Bool) throws {
        _ = try require(handle); entries[handle.entityID]?.instance.cameraCollision = enabled
    }
    /// Query exclusions only. These shapes retain their physical groups and
    /// continue colliding with pedestrian and vehicle bodies.
    var cameraExcludedColliderIDs: Set<SwiftRapierWorld.ColliderID> {
        var result = Set<SwiftRapierWorld.ColliderID>()
        for entry in entries.values where !entry.instance.cameraCollision {
            for id in entry.colliders where world.colliderInfo(id)?.body == entry.body { result.insert(id) }
        }
        return result
    }
    func colliderIDs(for handle: Handle) -> [SwiftRapierWorld.ColliderID]? {
        guard let entry = try? require(handle) else { return nil }; return entry.colliders
    }
    func bodyID(for entityID: EntityID) -> SwiftRapierWorld.BodyID? {
        guard let entry = entries[entityID], world.bodyState(entry.body) != nil else { return nil }; return entry.body
    }
    func entityID(forBody body: SwiftRapierWorld.BodyID) -> EntityID? {
        guard world.bodyState(body) != nil else { return nil }; return byBody[body]
    }
    func metadata(collider: SwiftRapierWorld.ColliderID, triangle: Int? = nil) -> Metadata? {
        guard let (entityID,kind) = byCollider[collider], let entry = entries[entityID],
              world.colliderInfo(collider)?.body == entry.body else { return nil }
        let surface: COL.Surface?, face: Int?
        switch kind {
        case .sphere(let index): surface = entry.instance.model.spheres[index].surface; face = nil
        case .box(let index): surface = entry.instance.model.boxes[index].surface; face = nil
        case .triangles:
            if let triangle {
                guard entry.instance.model.mesh.faces.indices.contains(triangle) else { return nil }
                surface = entry.instance.model.mesh.faces[triangle].surface; face = triangle
            } else { surface = nil; face = nil }
        }
        return Metadata(entityID: entityID,bodyID: entry.body,primitive: kind,triangle: face,surface: surface)
    }
    /// Actual post-step native pose/velocities in GTA axes, suitable for moving
    /// support registration. move() stages a target; the owner still calls step().
    func motion(entityID: EntityID) -> Motion? {
        guard let entry = entries[entityID], let state = world.bodyState(entry.body) else { return nil }
        return Motion(entityID: entityID,bodyID: entry.body,
            transform: Transform(position: Self.toGTA(state.position),rotation: Self.toGTA(state.rotation)),
            linearVelocity: Self.toGTA(state.linearVelocity),angularVelocity: Self.toGTA(state.angularVelocity))
    }
    struct ShadowTriangle {
        let a: SIMD3<Float>, b: SIMD3<Float>, c: SIMD3<Float>
        let lighting: UInt8
    }
    /// Original collision receivers in their actual post-step GTA pose. The
    /// index is presentation-only and never installs extra physical shapes.
    func shadowTriangles(minimum: SIMD3<Float>, maximum: SIMD3<Float>, limit: Int = 512) -> [ShadowTriangle] {
        guard point(minimum), point(maximum), (0..<3).allSatisfy({ maximum[$0] >= minimum[$0] }),
              (0..<3).allSatisfy({ maximum[$0]-minimum[$0] <= 512 }), (1...2048).contains(limit) else { return [] }
        var result: [ShadowTriangle] = []
        for id in entries.keys.sorted() {
            guard let entry = entries[id], let motion = motion(entityID: id) else { continue }
            let pose = motion.transform, model = entry.instance.model
            let localBounds = (model.bounds.minimum+model.bounds.maximum)*0.5
            let center = pose.position+pose.rotation.act(localBounds)
            let half = (model.bounds.maximum-model.bounds.minimum)*0.5
            let radius = max(model.bounds.radius,simd_length(half))
            guard center.x+radius >= minimum.x, center.x-radius <= maximum.x,
                  center.y+radius >= minimum.y, center.y-radius <= maximum.y,
                  center.z+radius >= minimum.z, center.z-radius <= maximum.z else { continue }
            let inverse = pose.rotation.inverse
            var low = SIMD3<Float>(repeating: .greatestFiniteMagnitude), high = -low
            for corner in 0..<8 {
                let world = SIMD3(corner&1 == 0 ? minimum.x : maximum.x,
                                  corner&2 == 0 ? minimum.y : maximum.y, corner&4 == 0 ? minimum.z : maximum.z)
                let local = inverse.act(world-pose.position)
                low = simd_min(low,local); high = simd_max(high,local)
            }
            let index: ShadowIndex
            if let cached = shadowIndices[id] { index = cached }
            else { index = ShadowIndex(model); shadowIndices[id] = index }
            for candidate in index.candidates(minimum: low, maximum: high) {
                guard let triangle = ShadowIndex.triangle(candidate, model: model) else { continue }
                let a = pose.position+pose.rotation.act(triangle.a)
                let b = pose.position+pose.rotation.act(triangle.b)
                let c = pose.position+pose.rotation.act(triangle.c)
                let lower = simd_min(a,simd_min(b,c)), upper = simd_max(a,simd_max(b,c))
                guard (0..<3).allSatisfy({ upper[$0] >= minimum[$0] && lower[$0] <= maximum[$0] }) else { continue }
                result.append(.init(a: a,b: b,c: c,lighting: triangle.lighting))
                if result.count == limit { return result }
            }
        }
        return result
    }
    private final class ShadowIndex {
        private let cellSize: Float = 8
        private var cells: [SIMD2<Int32>:[Int]] = [:]
        private var large: [Int] = []
        init(_ model: COL.Model) {
            var references = 0
            for index in 0..<(model.mesh.faces.count+model.boxes.count*12) {
                guard let t = Self.triangle(index,model: model) else { continue }
                let low = simd_min(t.a,simd_min(t.b,t.c)), high = simd_max(t.a,simd_max(t.b,t.c))
                let x0 = Int32(floor(low.x/cellSize)), x1 = Int32(floor(high.x/cellSize))
                let y0 = Int32(floor(low.y/cellSize)), y1 = Int32(floor(high.y/cellSize))
                let count = Int(x1-x0+1)*Int(y1-y0+1)
                if count > 16 || references+count > 262_144 { large.append(index); continue }
                for x in x0...x1 { for y in y0...y1 { cells[SIMD2(x,y),default:[]].append(index) } }
                references += count
            }
        }
        func candidates(minimum: SIMD3<Float>, maximum: SIMD3<Float>) -> [Int] {
            let x0 = Int32(floor(minimum.x/cellSize)), x1 = Int32(floor(maximum.x/cellSize))
            let y0 = Int32(floor(minimum.y/cellSize)), y1 = Int32(floor(maximum.y/cellSize))
            var found = Set(large)
            for x in x0...x1 { for y in y0...y1 { if let indices = cells[SIMD2(x,y)] { found.formUnion(indices) } } }
            return found.sorted()
        }
        static func triangle(_ index: Int, model: COL.Model) -> ShadowTriangle? {
            if index < model.mesh.faces.count {
                let face = model.mesh.faces[index]
                return .init(a: model.mesh.vertices[Int(face.a)],b: model.mesh.vertices[Int(face.b)],
                             c: model.mesh.vertices[Int(face.c)],lighting: face.surface.lighting)
            }
            let local = index-model.mesh.faces.count, box = model.boxes[local/12]
            let face = local%12/2, axis = face/2, other = [(axis+1)%3,(axis+2)%3]
            let widths = box.maximum-box.minimum
            guard widths[other[0]] > 0, widths[other[1]] > 0,
                  widths[axis] > 0 || face%2 == 0 else { return nil }
            var a = box.minimum
            if face%2 == 1 { a[axis] = box.maximum[axis] }
            var b = a, c = a, d = a
            b[other[0]] = box.maximum[other[0]]
            c[other[0]] = box.maximum[other[0]]; c[other[1]] = box.maximum[other[1]]
            d[other[1]] = box.maximum[other[1]]
            return local%2 == 0 ? .init(a: a,b: b,c: c,lighting: box.surface.lighting) :
                                 .init(a: a,b: c,c: d,lighting: box.surface.lighting)
        }
    }
    @discardableResult
    func remove(_ handle: Handle) -> Bool {
        guard handle.owner == owner, let entry = entries[handle.entityID], entry.handle == handle else { return false }
        _ = world.removeBody(entry.body) // Native removal also drops attached meshes/tags.
        entries.removeValue(forKey: handle.entityID); byBody.removeValue(forKey: entry.body)
        shadowIndices.removeValue(forKey: handle.entityID)
        for id in entry.colliders { byCollider.removeValue(forKey: id) }
        colliderCount -= entry.colliders.count; meshFaceCount -= entry.faces; meshVertexCount -= entry.vertices
        return true
    }
    func removeAll() { for handle in entries.values.map(\.handle) { _ = remove(handle) } }
    private func require(_ handle: Handle) throws -> Entry {
        guard handle.owner == owner, let entry = entries[handle.entityID], entry.handle == handle,
              world.bodyState(entry.body) != nil else { throw Failure.staleHandle }
        return entry
    }
    private func point(_ p: SIMD3<Float>) -> Bool {
        (0..<3).allSatisfy { p[$0].isFinite && abs(p[$0]) <= limits.coordinateMagnitude }
    }
    private func validated(_ transform: Transform) throws -> Transform {
        let q = transform.rotation.vector, norm = simd_length_squared(q)
        guard point(transform.position), (0..<4).allSatisfy({ q[$0].isFinite }), norm.isFinite,
              abs(norm-1) <= 0.001 else { throw Failure.invalid("non-finite/non-unit GTA pose") }
        return Transform(position: transform.position,rotation: simd_quatf(vector: simd_normalize(q)))
    }
    private func validate(_ model: COL.Model) throws -> Int {
        guard model.spheres.count <= limits.shapesPerInstance, model.boxes.count <= limits.shapesPerInstance,
              model.mesh.vertices.count <= limits.meshVertices, model.mesh.faces.count <= limits.meshFaces else { throw Failure.limit("model geometry") }
        guard point(model.bounds.minimum), point(model.bounds.maximum), point(model.bounds.center),
              model.bounds.radius.isFinite, model.bounds.radius >= 0, model.bounds.radius <= limits.coordinateMagnitude else { throw Failure.invalid("model bounds") }
        for s in model.spheres {
            guard point(s.center), s.radius.isFinite, s.radius > 0, s.radius <= limits.coordinateMagnitude else { throw Failure.invalid("sphere") }
        }
        var flatBoxes = 0
        for b in model.boxes {
            let widths = b.maximum - b.minimum
            let positive = (0..<3).filter { widths[$0] > 0 }.count
            guard point(b.minimum), point(b.maximum), (0..<3).allSatisfy({ widths[$0] >= 0 }), positive >= 2 else {
                throw Failure.invalid("box")
            }
            if positive == 2 { flatBoxes += 1 }
        }
        guard model.mesh.vertices.allSatisfy(point), model.mesh.faces.allSatisfy({ face in
            Int(face.a) < model.mesh.vertices.count && Int(face.b) < model.mesh.vertices.count && Int(face.c) < model.mesh.vertices.count
        }) else { throw Failure.invalid("main mesh") }
        return flatBoxes
    }
    // Proper GTA Z-up -> Rapier Y-up basis. Quaternion vector permutation is
    // exactly C*R*C^-1 for every axis, not just yaw; no Euler reinterpretation.
    static func toRapier(_ p: SIMD3<Float>) -> SIMD3<Float> { SwiftRapierWorld.gtaToRapier(p) }
    static func toGTA(_ p: SIMD3<Float>) -> SIMD3<Float> { SwiftRapierWorld.rapierToGTA(p) }
    static func toRapier(_ q: simd_quatf) -> simd_quatf { simd_quatf(ix: q.imag.x,iy: q.imag.z,iz: -q.imag.y,r: q.real) }
    static func toGTA(_ q: simd_quatf) -> simd_quatf { simd_quatf(ix: q.imag.x,iy: -q.imag.z,iz: q.imag.y,r: q.real) }
}
