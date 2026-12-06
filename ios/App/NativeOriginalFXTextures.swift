// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

/// Prepares original decoded effect images for the native particle renderer.
/// Dimensions and RGBA bytes remain unchanged; each image owns one array layer.
enum NativeOriginalFXTextures {
    enum Failure: LocalizedError {
        case invalid(String)
        var errorDescription: String? { if case let .invalid(text) = self { return text }; return nil }
    }
    struct Sampling {
        var colorSpace = "srgb"
        var magFilter = 1006
        var minFilter = 1008
        var generateMipmaps = true
        var anisotropy = 4
    }
    struct Sheet: Codable {
        let width: Int, height: Int, colorSpace: String, layers: Int, file: String
        let magFilter: Int, minFilter: Int, generateMipmaps: Bool, anisotropy: Int
    }
    struct Sprite: Codable { let sheet: Int, layer: Int }
    struct Metadata: Codable { let sheets: [Sheet], sprites: [String: Sprite] }
    struct Plan {
        let metadata: Metadata
        let pixels: [Data]
        func encodedMetadata() throws -> Data {
            let encoder = JSONEncoder(); encoder.outputFormatting = .sortedKeys
            return try encoder.encode(metadata)
        }
    }
    private struct Dimensions: Hashable { let width: Int, height: Int }

    static func prepare(document: NativeFXP.Document,
                        particle: NativeRenderWareTXD.TextureDictionary?,
                        effects: NativeRenderWareTXD.TextureDictionary,
                        sampling: Sampling = .init()) throws -> Plan {
        guard ["srgb", ""].contains(sampling.colorSpace), [1003, 1006].contains(sampling.magFilter),
              (1003...1008).contains(sampling.minFilter), (1...16).contains(sampling.anisotropy) else {
            throw Failure.invalid("Unsupported native effect sampling configuration.")
        }
        let required = Set(document.systems.values.flatMap { system in
            system.emitters.flatMap { $0.textures.filter { $0 != "null" } }
        })
        guard !required.isEmpty, required.count <= 256 else { throw Failure.invalid("Original effect texture count exceeds its budget.") }
        var sources: [String: NativeRenderWareTXD.Texture] = [:]
        // The effect-specific dictionary takes precedence for shared names.
        for dictionary in [particle, effects].compactMap({ $0 }) {
            for texture in dictionary.textures where required.contains(texture.lookupName) {
                sources[texture.lookupName] = texture
            }
        }
        let missing = required.subtracting(sources.keys)
        guard missing.isEmpty else {
            throw Failure.invalid("Missing original effect images: " + missing.sorted().joined(separator: ", "))
        }
        var groups: [Dimensions: [(String, Data)]] = [:], total = 0
        for name in required.sorted() {
            guard let texture = sources[name], texture.mipLevels.count == 1,
                  let image = texture.mipLevels.first, let pixels = image.rgba8 else {
                throw Failure.invalid("Original effect mip chains require explicit mip-array installation.")
            }
            guard (1...4096).contains(image.width), (1...4096).contains(image.height),
                  pixels.count == image.width * image.height * 4,
                  pixels.count <= (64 << 20) - total else {
                throw Failure.invalid("Invalid original effect image dimensions or pixel budget.")
            }
            total += pixels.count
            groups[Dimensions(width: image.width, height: image.height), default: []].append((name, pixels))
        }
        guard groups.count <= 8 else { throw Failure.invalid("Original effects need more than eight native texture arrays.") }
        var sheets: [Sheet] = [], sprites: [String: Sprite] = [:], pixels: [Data] = []
        let dimensions = groups.keys.sorted { $0.width == $1.width ? $0.height < $1.height : $0.width < $1.width }
        for size in dimensions {
            let layers = groups[size]!
            guard layers.count <= 256 else { throw Failure.invalid("Original effect array layer budget exceeded.") }
            var bytes = Data()
            for (layer, value) in layers.enumerated() {
                sprites[value.0] = .init(sheet: sheets.count, layer: layer)
                bytes.append(value.1)
            }
            sheets.append(.init(width: size.width, height: size.height, colorSpace: sampling.colorSpace,
                layers: layers.count, file: "original-fx-\(sheets.count).rgba", magFilter: sampling.magFilter,
                minFilter: sampling.minFilter, generateMipmaps: sampling.generateMipmaps, anisotropy: sampling.anisotropy))
            pixels.append(bytes)
        }
        return .init(metadata: .init(sheets: sheets, sprites: sprites), pixels: pixels)
    }
}
