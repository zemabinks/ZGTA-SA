// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

/// A textured triangle mesh independent of OBJ source names and metadata.
struct NativeOBJMesh: Codable, Equatable, Sendable {
    struct Vertex: Codable, Equatable, Sendable {
        let x: Float
        let y: Float
        let z: Float
        let u: Float
        let v: Float
    }

    enum Failure: LocalizedError {
        case invalidSource
        case invalidLine(Int, String)
        case invalidMesh

        var errorDescription: String? {
            switch self {
            case .invalidSource:
                return "Choose a nonempty UTF-8 OBJ no larger than 1 MiB."
            case let .invalidLine(line, reason):
                return "OBJ line \(line) is invalid. \(reason)"
            case .invalidMesh:
                return "The mesh must contain valid vertices and indexed triangles."
            }
        }
    }

    static let maximumSourceBytes = 1_048_576
    private static let maximumLineBytes = 4_096
    private static let maximumVertices = 16_384
    private static let maximumIndices = 49_152
    private static let maximumCoordinate: Float = 1_000_000

    let vertices: [Vertex]
    let indices: [UInt32]

    private struct VertexReference: Hashable {
        let position: Int
        let texture: Int
    }

    /// Supports v, vt and triangular f v/vt entries. OBJ texture coordinates
    /// retain their original orientation so the renderer can choose its own.
    static func decode(_ data: Data) throws -> NativeOBJMesh {
        guard !data.isEmpty, data.count <= maximumSourceBytes,
              let source = String(data: data, encoding: .utf8) else {
            throw Failure.invalidSource
        }
        let contents = source.first == "\u{feff}" ? source.dropFirst() : source[...]
        var positions: [SIMD3<Float>] = []
        var textureCoordinates: [SIMD2<Float>] = []
        var vertices: [Vertex] = []
        var indices: [UInt32] = []
        var vertexIndices: [VertexReference: UInt32] = [:]

        for (lineIndex, line) in contents.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).enumerated() {
            let lineNumber = lineIndex + 1
            guard line.utf8.count <= maximumLineBytes else {
                throw Failure.invalidLine(lineNumber, "The line exceeds the size limit.")
            }
            let fields = line.prefix { $0 != "#" }.split(whereSeparator: \.isWhitespace)
            guard let directive = fields.first else { continue }
            switch directive {
            case "v":
                guard positions.count < maximumVertices, fields.count == 4,
                      let x = coordinate(fields[1]), let y = coordinate(fields[2]), let z = coordinate(fields[3]) else {
                    throw Failure.invalidLine(lineNumber, "Expected three bounded position coordinates.")
                }
                positions.append(SIMD3(x, y, z))
            case "vt":
                guard textureCoordinates.count < maximumVertices, fields.count == 3,
                      let u = coordinate(fields[1]), let v = coordinate(fields[2]) else {
                    throw Failure.invalidLine(lineNumber, "Expected two bounded texture coordinates.")
                }
                textureCoordinates.append(SIMD2(u, v))
            case "f":
                guard fields.count == 4, indices.count <= maximumIndices - 3 else {
                    throw Failure.invalidLine(lineNumber, "Expected one face with three vertices within the mesh limits.")
                }
                for field in fields.dropFirst() {
                    let parts = field.split(separator: "/", omittingEmptySubsequences: false)
                    guard parts.count == 2,
                          let positionIndex = index(parts[0], count: positions.count),
                          let textureIndex = index(parts[1], count: textureCoordinates.count) else {
                        throw Failure.invalidLine(lineNumber, "Each face vertex must reference a defined position and texture coordinate.")
                    }
                    let reference = VertexReference(position: positionIndex, texture: textureIndex)
                    if let existing = vertexIndices[reference] {
                        indices.append(existing)
                    } else {
                        guard vertices.count < maximumVertices else {
                            throw Failure.invalidLine(lineNumber, "The mesh exceeds the vertex limit.")
                        }
                        let position = positions[positionIndex]
                        let texture = textureCoordinates[textureIndex]
                        let newIndex = UInt32(vertices.count)
                        vertexIndices[reference] = newIndex
                        vertices.append(Vertex(x: position.x, y: position.y, z: position.z, u: texture.x, v: texture.y))
                        indices.append(newIndex)
                    }
                }
            case "o", "g", "s":
                continue
            default:
                throw Failure.invalidLine(lineNumber, "Unsupported directive. Material libraries and external references are disallowed.")
            }
        }

        let mesh = NativeOBJMesh(vertices: vertices, indices: indices)
        try mesh.validate()
        return mesh
    }

    /// Also used after decoding a persisted mesh receipt.
    func validate() throws {
        guard (3...Self.maximumVertices).contains(vertices.count),
              (3...Self.maximumIndices).contains(indices.count), indices.count.isMultiple(of: 3),
              vertices.allSatisfy({ vertex in
                  Self.isCoordinate(vertex.x) && Self.isCoordinate(vertex.y) && Self.isCoordinate(vertex.z)
                      && Self.isCoordinate(vertex.u) && Self.isCoordinate(vertex.v)
              }),
              indices.allSatisfy({ $0 < UInt32(vertices.count) }) else {
            throw Failure.invalidMesh
        }
        for offset in stride(from: 0, to: indices.count, by: 3) {
            let a = indices[offset]
            let b = indices[offset + 1]
            let c = indices[offset + 2]
            guard a != b, a != c, b != c else { throw Failure.invalidMesh }
        }
    }

    private static func coordinate(_ token: Substring) -> Float? {
        guard let value = Float(token), isCoordinate(value) else { return nil }
        return value
    }

    private static func isCoordinate(_ value: Float) -> Bool {
        value.isFinite && abs(value) <= maximumCoordinate
    }

    private static func index(_ token: Substring, count: Int) -> Int? {
        guard let value = Int(token), value != 0 else { return nil }
        let resolved = value > 0 ? value - 1 : count + value
        guard (0..<count).contains(resolved) else { return nil }
        return resolved
    }
}
