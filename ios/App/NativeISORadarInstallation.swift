// SPDX-License-Identifier: AGPL-3.0-only
import CoreGraphics
import Foundation
import ImageIO

/// Converts the original PC radar tiles at their native resolution. The section
/// header identifies each original TXD and the independently encoded PNG payload.
enum NativeISORadarInstallation {
    struct Tile: Codable {
        let id: Int
        let bytes: Int
        let sourceSHA256: String
        let pngSHA256: String
    }
    static let stagedName = "original-radar.tiles"
    private static let side = 128
    private static let gridTiles = 144
    private static let tileLimit = 96 * 1024
    private static func fail(_ message: String) -> NativeISOExtraction.Failure { .invalid(message) }

    static func payloadSize(_ rows: [Tile]) throws -> Int {
        guard (1...gridTiles).contains(rows.count) else { throw fail("Invalid original radar tile count.") }
        var total = 0, previous = -1
        for row in rows {
            guard row.id > previous, row.id < gridTiles, (33...tileLimit).contains(row.bytes),
                  NativeResourceManifest.validDigest(row.sourceSHA256), NativeResourceManifest.validDigest(row.pngSHA256) else {
                throw fail("Invalid original radar tile index.")
            }
            total += row.bytes
            previous = row.id
        }
        return total
    }

    static func stage(archive: NativeISOArchiveModel, directory: URL, cancellation: NativeISOExtraction.Cancellation) throws -> [Tile]? {
        let path = directory.appendingPathComponent(stagedName)
        try Data().write(to: path, options: .withoutOverwriting)
        let file = try FileHandle(forWritingTo: path)
        defer { try? file.close() }
        var rows: [Tile] = []
        for id in 0..<gridTiles {
            if cancellation.isCancelled { throw NativeISOExtraction.Failure.cancelled }
            let name = String(format: "radar%02d", id)
            guard let source = try archive.textureDictionary(named: name, cancellation: cancellation) else { continue }
            let png: Data = try autoreleasepool {
                var limits = NativeRenderWareTXD.Limits.default
                limits.maximumDecodedBytes = side * side * 8
                let dictionary = try NativeRenderWareTXD.decode(source, limits: limits)
                guard dictionary.textures.count == 1, let texture = dictionary.textures.first, texture.lookupName == name,
                      let base = texture.mipLevels.first, base.width == side, base.height == side, let rgba = base.rgba8,
                      let provider = CGDataProvider(data: rgba as CFData), let color = CGColorSpace(name: CGColorSpace.sRGB),
                      let image = CGImage(width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: side * 4,
                                          space: color, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
                                          provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent) else {
                    throw fail("Invalid original radar texture " + name + ".")
                }
                let buffer = NSMutableData()
                guard let destination = CGImageDestinationCreateWithData(buffer, "public.png" as CFString, 1, nil) else { throw fail("Radar PNG encoder unavailable.") }
                CGImageDestinationAddImage(destination, image, nil)
                guard CGImageDestinationFinalize(destination), (33...tileLimit).contains(buffer.length) else { throw fail("The converted radar tile exceeds its size limit.") }
                return buffer as Data
            }
            try file.write(contentsOf: png)
            rows.append(.init(id: id, bytes: png.count, sourceSHA256: NativeISORegionInstallation.digest(source), pngSHA256: NativeISORegionInstallation.digest(png)))
        }
        try file.synchronize()
        return rows.isEmpty ? nil : rows
    }

    static func restore(_ rows: [Tile], from file: FileHandle, cancellation: NativeISOExtraction.Cancellation?) throws -> [Int: Data] {
        _ = try payloadSize(rows)
        var result: [Int: Data] = [:]
        for row in rows {
            if cancellation?.isCancelled == true { throw NativeISOExtraction.Failure.cancelled }
            let bytes = try NativeISORegionInstallation.exact(row.bytes, from: file)
            guard NativeISORegionInstallation.digest(bytes) == row.pngSHA256,
                  bytes.starts(with: [137, 80, 78, 71, 13, 10, 26, 10]),
                  let image = CGImageSourceCreateWithData(bytes as CFData, nil), CGImageSourceGetCount(image) == 1,
                  let info = CGImageSourceCopyPropertiesAtIndex(image, 0, nil) as? [CFString: Any],
                  info[kCGImagePropertyPixelWidth] as? Int == side, info[kCGImagePropertyPixelHeight] as? Int == side else {
                throw fail("Installed radar tile checksum or dimensions differ.")
            }
            result[row.id] = bytes
        }
        return result
    }
}
