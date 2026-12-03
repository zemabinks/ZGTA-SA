import Foundation
import simd

/// The water polygons in world/index.json use the game's native x/y/z axes.
struct NativeWorldWater {
    static let coastBoundary: Float = 3000
    static let oceanBoundary: Float = 40000

    struct SurfaceTexture: Codable {
        let sourceSHA256: String
        let width: Int
        let height: Int
        let rgba8: Data

        var hasValidLayout: Bool {
            (1...256).contains(width) && (1...256).contains(height) && rgba8.count == width * height * 4
        }
    }

    struct Surface {
        let height: Float
        /// Large and small wave amplitudes authored for this position.
        let waves: SIMD2<Float>?
    }

    private struct SourceVertex {
        let point: SIMD3<Float>
        let waves: SIMD2<Float>
    }

    let polygons: [[SIMD3<Float>]]
    private let flags: [UInt8]?
    private let sourceWaves: [[SIMD2<Float>]]?
    var hasOriginalSurface: Bool { sourceWaves != nil }
    func isVisibleOutside(_ index: Int) -> Bool {
        guard let flags else { return true }
        return flags[index] & 1 != 0 && polygons[index][0].z <= 950
    }

    /// Original PC water.dat stores position, flow and two wave coefficients
    /// for every vertex. Keep its complete bytes in the installation receipt.
    init(original: Data) throws {
        func invalid(_ detail: String) -> NSError {
            NSError(domain: "ZGTA.Water", code: 1,
                    userInfo: [NSLocalizedDescriptionKey: "Invalid original water.dat. \(detail)"])
        }
        guard (1...262_144).contains(original.count), let text = String(data: original, encoding: .ascii) else {
            throw invalid("Expected bounded ASCII data.")
        }
        var rows: [[SIMD3<Float>]] = [], waves: [[SIMD2<Float>]] = [], modes: [UInt8] = []
        var sawHeader = false
        for (lineIndex, line) in text.split(whereSeparator: \.isNewline).enumerated() {
            let fields = line.prefix(while: { $0 != "#" && $0 != ";" }).split(whereSeparator: \.isWhitespace)
            if fields.isEmpty { continue }
            if !sawHeader, rows.isEmpty, fields == ["processed"] { sawHeader = true; continue }
            let vertices = fields.count / 7
            guard (3...4).contains(vertices), fields.count % 7 <= 1, rows.count < 4096 else {
                throw invalid("Unexpected polygon at line \(lineIndex + 1).")
            }
            let hasFlags = fields.count % 7 == 1
            guard let mode = hasFlags ? UInt8(fields.last!) : UInt8(0), mode <= 3 else {
                throw invalid("Unsupported flags at line \(lineIndex + 1).")
            }
            let numbers = fields.prefix(7 * vertices).compactMap { Float($0) }
            guard numbers.count == 7 * vertices, numbers.allSatisfy(\.isFinite) else {
                throw invalid("Invalid vertex at line \(lineIndex + 1).")
            }
            var points: [SourceVertex] = []
            for start in stride(from: 0, to: numbers.count, by: 7) {
                let x = numbers[start].rounded(.towardZero), y = numbers[start + 1].rounded(.towardZero)
                guard abs(x) <= 32767, abs(y) <= 32767, abs(numbers[start + 2]) <= 32767 else {
                    throw invalid("Water vertex exceeds supported world bounds.")
                }
                let amplitude = SIMD2(numbers[start + 5], numbers[start + 6])
                guard (0...8).contains(amplitude.x), (0...8).contains(amplitude.y) else {
                    throw invalid("Water amplitude exceeds supported bounds.")
                }
                points.append(.init(point: SIMD3(x, y, numbers[start + 2]), waves: amplitude))
            }
            if points.count == 4 {
                points.sort { $0.point.y == $1.point.y ? $0.point.x < $1.point.x : $0.point.y < $1.point.y }
                let a = points[0].point, b = points[1].point, c = points[2].point, d = points[3].point
                guard a.x < b.x, a.y < c.y, a.y == b.y, c.y == d.y, a.x == c.x, b.x == d.x else {
                    throw invalid("Expected a rectangular water quad at line \(lineIndex + 1).")
                }
            } else {
                let ab = points[1].point - points[0].point, ac = points[2].point - points[0].point
                guard ab.x * ac.y != ab.y * ac.x else { throw invalid("Degenerate water triangle.") }
            }
            rows.append(points.map(\.point))
            waves.append(points.map(\.waves))
            modes.append(mode)
        }
        guard !rows.isEmpty else { throw invalid("The table contains no polygons.") }
        self.init(polygons: rows, flags: modes, sourceWaves: waves)
    }

    private struct Bounds { let minX: Float; let maxX: Float; let minY: Float; let maxY: Float; let shallow: Bool }
    private let bounds: [Bounds]
    private let grid: [Int:[Int]]
    private static func cell(_ coordinate: Float) -> Int { Int(min(23, max(0, floor((coordinate + 3000) / 250)))) }
    init(rows: [[Float]]) {
        let polygons: [[SIMD3<Float>]] = rows.compactMap { row in
            guard row.count == 9 || row.count == 12, row.allSatisfy(\.isFinite) else { return nil }
            return stride(from: 0, to: row.count, by: 3).map { SIMD3(row[$0], row[$0 + 1], row[$0 + 2]) }
        }
        self.init(polygons: polygons, flags: nil, sourceWaves: nil)
    }
    private init(polygons: [[SIMD3<Float>]], flags: [UInt8]?, sourceWaves: [[SIMD2<Float>]]?) {
        self.polygons = polygons
        self.flags = flags
        self.sourceWaves = sourceWaves
        bounds = polygons.enumerated().map { index, p in
            let minX = p.map(\.x).min()!,maxX = p.map(\.x).max()!,minY = p.map(\.y).min()!,maxY = p.map(\.y).max()!
            return Bounds(minX: minX,maxX: maxX,minY: minY,maxY: maxY,
                          shallow: flags.map { $0[index] & 2 != 0 } ?? (p.map(\.z).min()! > 1 && maxX-minX <= 40 && maxY-minY <= 40))
        }
        var grid: [Int:[Int]] = [:]
        for (index,b) in bounds.enumerated() {
            for x in Self.cell(b.minX)...Self.cell(b.maxX) {
                for y in Self.cell(b.minY)...Self.cell(b.maxY) { grid[y*24+x,default: []].append(index) }
            }
        }
        self.grid = grid
    }
    func height(x: Float, y: Float, z: Float) -> Float? {
        guard x.isFinite, y.isFinite, z.isFinite else { return nil }
        if max(abs(x), abs(y)) > Self.coastBoundary { return 0 }
        return polygonSurface(x: x, y: y, z: z, outsideOnly: false)?.height
    }

    func hasSourceWaves(_ index: Int) -> Bool {
        sourceWaves?[index].contains(where: { $0 != .zero }) == true
    }

    func hasSourceWaves(near point: SIMD2<Float>, radius: Float) -> Bool {
        bounds.indices.contains { index in
            let bounds = bounds[index]
            return bounds.minX <= point.x + radius && bounds.maxX >= point.x - radius &&
                bounds.minY <= point.y + radius && bounds.maxY >= point.y - radius &&
                isVisibleOutside(index) && hasSourceWaves(index)
        }
    }

    /// A partial install still limits water to its local coverage. The complete
    /// exterior can also use water cells without any terrain or seabed geometry.
    func exteriorHeight(at point: SIMD3<Float>, fullWorld: Bool = false,
                        within contains: (SIMD3<Float>) -> Bool) -> Float? {
        exteriorSurface(at: point, fullWorld: fullWorld, within: contains)?.height
    }

    func exteriorSurface(at point: SIMD3<Float>, fullWorld: Bool = false,
                         within contains: (SIMD3<Float>) -> Bool) -> Surface? {
        guard point.x.isFinite, point.y.isFinite, point.z.isFinite else { return nil }
        if fullWorld {
            let extent = max(abs(point.x), abs(point.y))
            guard extent <= Self.oceanBoundary else { return nil }
            if extent > Self.coastBoundary { return .init(height: 0, waves: nil) }
        } else if !contains(point) { return nil }
        return polygonSurface(x: point.x, y: point.y, z: point.z, outsideOnly: true)
    }

    private func polygonSurface(x: Float, y: Float, z: Float, outsideOnly: Bool) -> Surface? {
        var best: Surface?
        for index in grid[Self.cell(y)*24+Self.cell(x)] ?? [] {
            if outsideOnly && !isVisibleOutside(index) { continue }
            let p = polygons[index],b = bounds[index]
            let minX = b.minX,maxX = b.maxX,minY = b.minY,maxY = b.maxY
            guard x >= minX, x <= maxX, y >= minY, y <= maxY else { continue }
            let weight: SIMD4<Double>
            if p.count == 4 {
                let width = Double(p[1].x)-Double(p[0].x),height = Double(p[2].y)-Double(p[0].y)
                let u = width == 0 ? 0 : min(1,max(0,(Double(x)-Double(p[0].x))/width))
                let v = height == 0 ? 0 : min(1,max(0,(Double(y)-Double(p[0].y))/height))
                weight = SIMD4((1-u)*(1-v), u*(1-v), (1-u)*v, u*v)
            } else {
                let a = p[0],b = p[1],c = p[2]
                let ax = Double(a.x),ay = Double(a.y),bx = Double(b.x),by = Double(b.y),cx = Double(c.x),cy = Double(c.y)
                let d = (by-cy)*(ax-cx)+(cx-bx)*(ay-cy)
                guard abs(d) >= 1e-9 else { continue }
                let u = ((by-cy)*(Double(x)-cx)+(cx-bx)*(Double(y)-cy))/d
                let v = ((cy-ay)*(Double(x)-cx)+(ax-cx)*(Double(y)-cy))/d
                let w = 1-u-v
                guard u >= -1e-6, v >= -1e-6, w >= -1e-6 else { continue }
                weight = SIMD4(u,v,w,0)
            }
            var height = 0.0
            for i in p.indices { height += Double(p[i].z) * weight[i] }
            guard height.isFinite, height - Double(z) <= (b.shallow ? 6 : 200), Float(height) > (best?.height ?? -.infinity) else { continue }
            let waves = sourceWaves.flatMap { rows -> SIMD2<Float>? in
                guard hasSourceWaves(index) else { return nil }
                var waves = SIMD2<Float>.zero
                for i in p.indices { waves += rows[index][i] * Float(weight[i]) }
                return simd_max(.zero, waves)
            }
            best = .init(height: Float(height), waves: waves)
        }
        return best
    }
}
