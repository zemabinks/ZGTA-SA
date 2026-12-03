// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Converts a source texture authored for an unprotected ISO9660 volume.
enum NativeISOTextureImport {
    enum Failure: LocalizedError {
        case missingTexture, invalidBMP, dimensions, encoding
        var errorDescription: String? {
            switch self {
            case .missingTexture: return "Put one file named TEXTURE.BMP at the root of a standard ISO9660 disc image."
            case .invalidBMP: return "TEXTURE.BMP is not a readable bitmap."
            case .dimensions: return "Choose a bitmap between 1 × 1 and 2048 × 2048 pixels."
            case .encoding: return "Could not convert the bitmap to PNG."
            }
        }
    }

    static func install(from url: URL, store: NativeResourceStore,
                        cancellation: NativeISOExtraction.Cancellation,
                        progress: (String) -> Void = { _ in }) throws -> Data {
        try NativeISOExtraction.withCoordinatedRead(of: url) { file in
            try convert(file, store: store, cancellation: cancellation, progress: progress)
        }
    }

    private static func convert(_ file: URL, store: NativeResourceStore,
                                cancellation: NativeISOExtraction.Cancellation,
                                progress: (String) -> Void) throws -> Data {
        func checkCancellation() throws {
            if cancellation.isCancelled { throw NativeISOExtraction.Failure.cancelled }
        }
        try checkCancellation()
        progress("Checking the disc image…")
        let extraction = try NativeISOExtraction(source: file, contents: .volume, cancellation: cancellation)
        guard let entry = extraction.entries.first(where: { $0.path.lowercased() == "texture.bmp" }) else {
            throw Failure.missingTexture
        }
        guard (1...17 * 1_024 * 1_024).contains(entry.bytes) else { throw Failure.invalidBMP }
        let stage = store.root.appendingPathComponent("staging/texture-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: stage) }
        progress("Extracting the bitmap…")
        try extraction.extract(indices: [entry.index], to: stage)
        try checkCancellation()

        progress("Converting to PNG…")
        let sourceURL = stage.appendingPathComponent(entry.path)
        guard let source = CGImageSourceCreateWithURL(sourceURL as CFURL, nil),
              CGImageSourceGetType(source) as String? == UTType.bmp.identifier else { throw Failure.invalidBMP }
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              (1...2048).contains(width), (1...2048).contains(height) else { throw Failure.dimensions }
        guard let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { throw Failure.invalidBMP }
        let png = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(png, UTType.png.identifier as CFString, 1, nil) else {
            throw Failure.encoding
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw Failure.encoding }
        let data = png as Data
        try checkCancellation()
        progress("Saving the local texture…")
        try checkCancellation()
        try store.saveTexturePreview(data)
        guard let saved = try store.readTexturePreview() else { throw Failure.encoding }
        return saved
    }
}
