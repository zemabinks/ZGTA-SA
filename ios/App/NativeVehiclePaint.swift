// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import simd

/// Browser wire colours are palette indices or tagged 24-bit RGB values.
/// The palette itself is imported from the owner's pinned browser catalogue.
struct NativeVehiclePaint {
    struct Metadata: Decodable {
        let version: Int
        let vertexRGB: String
        let palette: [[Int]]
        let defaults: [Int]
        let colorVariants: [[Int]]
        let customFlag: Int
        let customLimit: Int
    }
    let metadata: Metadata
    private let palette: [SIMD3<Float>]

    init?(_ metadata: Metadata) {
        guard metadata.version == 1, metadata.vertexRGB == "neutral-paint-slot-rgb",
              (1...1024).contains(metadata.palette.count), metadata.defaults.count == 2,
              metadata.customFlag == 0x1000000, metadata.customLimit == 0x2000000,
              metadata.palette.allSatisfy({ $0.count == 3 && $0.allSatisfy { (0...255).contains($0) } }),
              metadata.defaults.allSatisfy({ Self.valid($0, count: metadata.palette.count) }),
              metadata.colorVariants.count <= 256, metadata.colorVariants.allSatisfy({
                  $0.count == 4 && $0.allSatisfy { Self.valid($0, count: metadata.palette.count) }
              }) else { return nil }
        self.metadata = metadata
        palette = metadata.palette.map { Self.linear(SIMD3($0[0], $0[1], $0[2])) }
    }

    /// Original disc colour table. Keep palette indices stable even on the
    /// US disc where entry 98 uses a period between its first two components.
    init?(original data: Data, modelName: String, allowUnlistedModel: Bool = false) {
        guard (1...256 * 1024).contains(data.count), let text = String(data: data, encoding: .ascii) else { return nil }
        var section = "", palette: [[Int]] = [], variants: [[Int]] = []
        var found = false
        for line in text.split(whereSeparator: \.isNewline) {
            let fields = line.prefix(while: { $0 != "#" }).split { $0 == "," || $0.isWhitespace }
            guard let head = fields.first else { continue }
            if fields.count == 1 && ["col", "car", "car4", "end"].contains(String(head)) {
                section = String(head)
                continue
            }
            if section == "col" {
                let values: [Int]
                if fields.count == 2, palette.count == 98, fields[0] == "77.93", fields[1] == "96" {
                    values = [77, 93, 96]
                } else {
                    guard fields.count == 3 else { return nil }
                    values = fields.compactMap { Int($0) }
                }
                guard values.count == 3, values.allSatisfy({ (0...255).contains($0) }), palette.count < 1024 else { return nil }
                palette.append(values)
            } else if (section == "car" || section == "car4") && head.lowercased() == modelName.lowercased() {
                let width = section == "car" ? 2 : 4
                let count = fields.count - 1
                guard !found, count >= width, count <= width * 256, count.isMultiple(of: width) else { return nil }
                found = true
                let values = fields.dropFirst().compactMap { Int($0) }
                guard values.count == count else { return nil }
                for i in stride(from: 0, to: count, by: width) {
                    let source = Array(values[i..<(i + width)])
                    variants.append(width == 4 ? source : source + source)
                }
            }
        }
        guard !palette.isEmpty else { return nil }
        // Keep valid authored rows even when the original table has an
        // individual index outside the available palette (Moonbeam 227).
        variants.removeAll { row in row.contains { !palette.indices.contains($0) } }
        if !found, allowUnlistedModel { variants = [[0, 0, 0, 0]] }
        guard let first = variants.first else { return nil }
        self.init(.init(version: 1, vertexRGB: "neutral-paint-slot-rgb", palette: palette,
                        defaults: Array(first.prefix(2)), colorVariants: variants, customFlag: 0x1000000, customLimit: 0x2000000))
    }

    private static func valid(_ value: Int, count: Int) -> Bool {
        (0..<count).contains(value) || (0x1000000..<0x2000000).contains(value)
    }
    private static func linear(_ rgb: SIMD3<Int>) -> SIMD3<Float> {
        func component(_ byte: Int) -> Float {
            let value = Double(byte) / 255
            return Float(value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4))
        }
        return SIMD3(component(rgb.x), component(rgb.y), component(rgb.z))
    }

    // Match the numeric tokens accepted by the original code normalizer.
    // Empty tokens are zero; absent tokens use the model's own defaults.
    private static func integer(_ token: Substring) -> Int? {
        guard token.utf8.count <= 64 else { return nil }
        let whitespace = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\u{FEFF}"))
        let text = String(token).trimmingCharacters(in: whitespace)
        if text.isEmpty { return 0 }
        let lower = text.lowercased()
        if lower.hasPrefix("0x") || lower.hasPrefix("0b") || lower.hasPrefix("0o") {
            let radix = lower.hasPrefix("0x") ? 16 : lower.hasPrefix("0b") ? 2 : 8
            return Int(lower.dropFirst(2), radix: radix)
        }
        guard let number = Double(text), number.isFinite else { return nil }
        return Int(exactly: number)
    }

    func colors(code: String?, model: Int) -> [Int] {
        guard let code, code.utf8.count <= 512 else { return metadata.defaults }
        let tokens = code.split(separator: ".", omittingEmptySubsequences: false)
        guard let first = tokens.first, Self.integer(first) == model else { return metadata.defaults }
        return (0..<2).map { index in
            let field = index + 1
            guard tokens.indices.contains(field), let value = Self.integer(tokens[field]),
                  Self.valid(value, count: palette.count) else { return metadata.defaults[index] }
            return value
        }
    }

    func parkedCode(model: Int, primary: Int, secondary: Int) -> String {
        let colors = zip([primary, secondary], metadata.defaults).map { authored, standard in
            palette.indices.contains(authored) ? authored : standard
        }
        guard colors != metadata.defaults else { return String(model) }
        return "\(model).\(colors[0]).\(colors[1])."
    }

    private func selected(slot: Int, colors: [Int]) -> Int? {
        guard (0...3).contains(slot), colors.count == 2 else { return nil }
        let variant = metadata.colorVariants.first { $0[0] == colors[0] && $0[1] == colors[1] } ?? metadata.colorVariants.first
        return slot < 2 ? colors[slot] : variant.map { $0[slot] } ?? colors[slot - 2]
    }

    /// The static RenderWare shader multiplies encoded texture and material RGB
    /// into an unorm framebuffer. Its material override takes encoded RGB.
    func encodedColor(slot: Int, colors: [Int]) -> SIMD3<Float>? {
        guard let value = selected(slot: slot, colors: colors) else { return nil }
        if metadata.palette.indices.contains(value) {
            let rgb = metadata.palette[value]
            return SIMD3(Float(rgb[0]), Float(rgb[1]), Float(rgb[2])) / 255
        }
        guard (0x1000000..<0x2000000).contains(value) else { return nil }
        return SIMD3(Float((value >> 16) & 255), Float((value >> 8) & 255), Float(value & 255)) / 255
    }

    func color(slot: Int, colors: [Int]) -> SIMD3<Float>? {
        guard let value = selected(slot: slot, colors: colors) else { return nil }
        if palette.indices.contains(value) { return palette[value] }
        guard (0x1000000..<0x2000000).contains(value) else { return nil }
        return Self.linear(SIMD3((value >> 16) & 255, (value >> 8) & 255, value & 255))
    }
}
