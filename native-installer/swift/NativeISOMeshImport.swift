// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

/// Prepares independently authored geometry from an ordinary ISO9660 volume.
/// Its output has no game catalogue identity and does not activate an installation.
enum NativeISOMeshImport {
    static func prepare(from url: URL, stagingRoot: URL,
                        cancellation: NativeISOExtraction.Cancellation) throws -> NativeOBJMesh {
        try NativeISOExtraction.withCoordinatedRead(of: url) { file in
            let extraction = try NativeISOExtraction(source: file, contents: .volume, cancellation: cancellation)
            guard let entry = extraction.entries.first(where: { $0.path.lowercased() == "mesh.obj" }) else {
                throw NativeISOExtraction.Failure.invalid("Put one MESH.OBJ at the root of the disc image.")
            }
            guard entry.bytes > 0, entry.bytes <= UInt64(NativeOBJMesh.maximumSourceBytes) else {
                throw NativeISOExtraction.Failure.invalid("MESH.OBJ exceeds the supported mesh size.")
            }
            let stage = stagingRoot.appendingPathComponent("mesh-\(UUID())", isDirectory: true)
            defer { try? FileManager.default.removeItem(at: stage) }
            try extraction.extract(indices: [entry.index], to: stage)
            if cancellation.isCancelled { throw NativeISOExtraction.Failure.cancelled }
            let source = try Data(contentsOf: stage.appendingPathComponent(entry.path))
            let mesh = try NativeOBJMesh.decode(source)
            if cancellation.isCancelled { throw NativeISOExtraction.Failure.cancelled }
            return mesh
        }
    }
}
