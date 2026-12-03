// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import simd

/// Horizontal gameplay coverage is independent of a clump's origin. Use the
/// original COL bounds for broad phase, then its transformed physical shapes.
enum NativeWorldFootprint {
    struct Bounds: Codable, Equatable {
        let minimum: SIMD3<Float>
        let maximum: SIMD3<Float>
        var isValid: Bool {
            (0..<3).allSatisfy { minimum[$0].isFinite && maximum[$0].isFinite && minimum[$0] <= maximum[$0] }
        }
    }

    static func physicalBounds(of model: NativeRenderWareCollision.Model) -> Bounds? {
        guard model.hasCollisionVolumes else { return nil }
        var low = SIMD3<Float>(repeating: .infinity), high = -low
        func extend(_ minimum: SIMD3<Float>, _ maximum: SIMD3<Float>) {
            low = simd_min(low, minimum)
            high = simd_max(high, maximum)
        }
        for vertex in model.mesh.vertices { extend(vertex, vertex) }
        for box in model.boxes { extend(box.minimum, box.maximum) }
        for sphere in model.spheres { extend(sphere.center - sphere.radius, sphere.center + sphere.radius) }
        guard (0..<3).allSatisfy({ low[$0].isFinite && high[$0].isFinite }) else { return nil }
        return Bounds(minimum: low, maximum: high)
    }
    static func bounds(_ record: Data, recordByteCount: Int? = nil) throws -> Bounds {
        guard record.count >= 72 else { throw NativeISOExtraction.Failure.invalid("Truncated COL bounds.") }
        return try record.withUnsafeBytes { (data: UnsafeRawBufferPointer) in
            func word(_ at: Int) -> UInt32 { UInt32(littleEndian: data.loadUnaligned(fromByteOffset: at, as: UInt32.self)) }
            let version = word(0)
            guard [0x4c4c4f43, 0x324c4f43, 0x334c4f43].contains(version),
                  Int(word(4)) + 8 == (recordByteCount ?? data.count) else { throw NativeISOExtraction.Failure.invalid("Invalid original model bounds header.") }
            let start = version == 0x4c4c4f43 ? 48 : 32
            func vector(_ at: Int) -> SIMD3<Float> { SIMD3(Float(bitPattern: word(at)), Float(bitPattern: word(at + 4)), Float(bitPattern: word(at + 8))) }
            let a = vector(start), b = vector(start + 12)
            guard (0..<3).allSatisfy({ a[$0].isFinite && b[$0].isFinite && a[$0] <= b[$0] }) else { throw NativeISOExtraction.Failure.invalid("Invalid original model extents.") }
            return Bounds(minimum: a, maximum: b)
        }
    }

    static func overlaps(bounds: Bounds, transform: simd_float4x4, cell: NativeISORegionInstallation.Cell) -> Bool {
        let center = (bounds.minimum + bounds.maximum) * 0.5, half = (bounds.maximum - bounds.minimum) * 0.5
        let world = transform * SIMD4(center, 1)
        let x = abs(transform.columns.0.x) * half.x + abs(transform.columns.1.x) * half.y + abs(transform.columns.2.x) * half.z
        let y = abs(transform.columns.0.y) * half.x + abs(transform.columns.1.y) * half.y + abs(transform.columns.2.y) * half.z
        let distance = SIMD2(max(0, abs(world.x - cell.center.x) - x), max(0, abs(world.y - cell.center.y) - y))
        return simd_length_squared(distance) <= cell.radius * cell.radius
    }

    /// The original route table stores a point close to the road surface.
    /// Confirm it against a walkable, solid triangle at the same height.
    static func supportsRoadNode(_ point: SIMD3<Float>, model: NativeRenderWareCollision.Model,
                                 transform: simd_float4x4) -> Bool {
        let local = transform.inverse * SIMD4(point, 1)
        let bounds = model.bounds
        guard (0..<2).allSatisfy({ local[$0] >= bounds.minimum[$0] - 1.1 && local[$0] <= bounds.maximum[$0] + 1.1 }) else {
            return false
        }
        let vertices = model.mesh.vertices
        func world(_ index: UInt32) -> SIMD3<Float> {
            let value = transform * SIMD4(vertices[Int(index)], 1)
            return SIMD3(value.x, value.y, value.z)
        }
        for face in model.mesh.faces {
            let a = world(face.a), b = world(face.b) - a, c = world(face.c) - a
            let normal = simd_cross(b, c), area = normal.z
            guard abs(area) > 0.00001, abs(area) >= 0.65 * simd_length(normal) else { continue }
            let offset = point - a
            let u = (offset.x * c.y - offset.y * c.x) / area
            let v = (b.x * offset.y - b.y * offset.x) / area
            guard u >= -0.00001, v >= -0.00001, u + v <= 1.00001 else { continue }
            let heightError = abs(offset.z - u * b.z - v * c.z)
            if heightError <= 1.1 { return true }
            // Original vehicle navigation is coarser than the collision mesh.
            // Retain a nearby authored road surface without treating a raised
            // roof or arbitrary collision primitive as a road anchor.
            if heightError <= 3 && (1...8).contains(face.surface.material) { return true }
        }
        return false
    }

    static func overlaps(model: NativeRenderWareCollision.Model, transform: simd_float4x4, cell: NativeISORegionInstallation.Cell) -> Bool {
        let radius2 = cell.radius * cell.radius
        func xy(_ local: SIMD3<Float>) -> SIMD2<Float> {
            let world = transform * SIMD4(local, 1)
            return SIMD2(world.x - cell.center.x, world.y - cell.center.y)
        }
        func cross(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Float { a.x * b.y - a.y * b.x }
        func edge(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Bool {
            let line = b - a, length = simd_length_squared(line)
            if length == 0 { return simd_length_squared(a) <= radius2 }
            let t = max(0, min(1, -simd_dot(a, line) / length))
            return simd_length_squared(a + t * line) <= radius2
        }
        func triangle(_ a: SIMD2<Float>, _ b: SIMD2<Float>, _ c: SIMD2<Float>) -> Bool {
            let ab = cross(a,b), bc = cross(b,c), ca = cross(c,a)
            if abs(cross(b-a,c-a)) > 0.000001, (min(ab,bc,ca) >= 0 || max(ab,bc,ca) <= 0) { return true }
            return edge(a,b) || edge(b,c) || edge(c,a)
        }
        for s in model.spheres where simd_length_squared(xy(s.center)) <= (cell.radius+s.radius)*(cell.radius+s.radius) { return true }
        for b in model.boxes {
            let points = (0..<8).map { i in xy(SIMD3(i & 1 == 0 ? b.minimum.x : b.maximum.x, i & 2 == 0 ? b.minimum.y : b.maximum.y, i & 4 == 0 ? b.minimum.z : b.maximum.z)) }
            for face in [(0,1,3,2),(4,5,7,6),(0,1,5,4),(2,3,7,6),(0,2,6,4),(1,3,7,5)] {
                if triangle(points[face.0],points[face.1],points[face.2]) || triangle(points[face.0],points[face.2],points[face.3]) { return true }
            }
        }
        let vertices = model.mesh.vertices.map(xy)
        for f in model.mesh.faces where triangle(vertices[Int(f.a)],vertices[Int(f.b)],vertices[Int(f.c)]) { return true }
        return false
    }
}
