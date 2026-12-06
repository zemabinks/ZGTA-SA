// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

/// Local original files, never a URL or an executable. Retaining source FXP
/// preserves metadata beyond the current billboard runtime's capabilities.
enum NativeOriginalParticleResources {
    static let filename = "original-particle-effects"
    static let maximumBytes = 12 << 20
    static let sourceFiles = [("models/effects.fxp", 4 << 20),
                              ("models/particle.txd", 4 << 20),
                              ("models/effectspc.txd", 4 << 20)]
    enum Failure: LocalizedError {
        case invalid
        var errorDescription: String? { "Invalid or unsupported original particle resources." }
    }
    struct Assets {
        let document: NativeFXP.Document
        let textures: NativeOriginalFXTextures.Plan
        let runtimeDefinitions: Data
        var shadowTextures: [String: NativeRenderWareTXD.Texture] = [:]
    }
    static let missingSourcesMessage = "The selected disc lacks original particle definitions or textures."

    enum Preparation {
        case ready(Data)
        case unavailable(String)
    }

    /// Format incompatibility affects this optional family only. Disc I/O,
    /// cancellation and installation failures remain with the transaction.
    static func prepareOptional(fxp: Data, particle: Data, effects: Data) -> Preparation {
        do { return .ready(try prepare(fxp: fxp, particle: particle, effects: effects)) }
        catch { return .unavailable("Unsupported original particle definitions or textures: " + String(error.localizedDescription.prefix(180))) }
    }

    static func prepare(fxp: Data, particle: Data, effects: Data) throws -> Data {
        let files = [fxp, particle, effects]
        guard zip(files, sourceFiles).allSatisfy({ (1...$0.1.1).contains($0.0.count) }),
              files.reduce(16, { $0 + $1.count }) <= maximumBytes else { throw Failure.invalid }
        var bytes = Data("FXR1".utf8)
        for file in files {
            var size = UInt32(file.count).littleEndian
            withUnsafeBytes(of: &size) { bytes.append(contentsOf: $0) }
        }
        for file in files { bytes.append(file) }
        _ = try decode(bytes)
        return bytes
    }
    static func decode(_ bytes: Data) throws -> Assets {
        guard (16...maximumBytes).contains(bytes.count), bytes.starts(with: Data("FXR1".utf8)) else { throw Failure.invalid }
        var offset = 16, files: [Data] = []
        for (index, source) in sourceFiles.enumerated() {
            let size = bytes.withUnsafeBytes { Int(UInt32(littleEndian: $0.loadUnaligned(fromByteOffset: 4 + index * 4, as: UInt32.self))) }
            guard (1...source.1).contains(size), size <= bytes.count - offset else { throw Failure.invalid }
            files.append(bytes.subdata(in: offset..<offset + size)); offset += size
        }
        guard offset == bytes.count else { throw Failure.invalid }
        let document = try NativeFXP.decode(files[0])
        var limits = NativeRenderWareTXD.Limits.default
        limits.maximumFileBytes = 4 << 20; limits.maximumTextureCount = 256
        limits.maximumDecodedBytes = 64 << 20
        let particle = try NativeRenderWareTXD.decode(files[1], limits: limits)
        let textures = try NativeOriginalFXTextures.prepare(document: document,
            particle: particle,
            effects: NativeRenderWareTXD.decode(files[2], limits: limits))
        let names: Set<String> = ["shad_ped", "shad_car", "shad_bike", "shad_heli", "shad_rcbaron"]
        let shadows = particle.textures.filter { names.contains($0.lookupName) && $0.mipLevels.first?.rgba8 != nil }
        return Assets(document: document, textures: textures, runtimeDefinitions: try runtimeDefinitions(document),
                      shadowTextures: Dictionary(shadows.map { ($0.lookupName, $0) }, uniquingKeysWith: { first, _ in first }))
    }

    /// Adapt the original channel tables to the existing native FX core.
    /// Repeated setters use their last source value (for example EMSPEED).
    /// Matrices, loop flags, extra texture slots and playback metadata remain
    /// in `document`; this adapter alone does not establish retail FX parity.
    static func runtimeDefinitions(_ document: NativeFXP.Document) throws -> Data {
        var systems: [String: Any] = [:]
        for (name, system) in document.systems {
            let emitters: [[String: Any]] = system.emitters.map { emitter in
                var infos: [String: Any] = [:]
                for block in emitter.infos {
                    var fields: [String: Any] = block.value.curves.mapValues(\.keys)
                    if let mode = block.value.timeMode { fields["timemode"] = mode }
                    infos[block.name] = fields
                }
                return ["name": emitter.name, "texture": emitter.textures[0],
                        "blend": emitter.blend, "infos": infos]
            }
            systems[name] = ["length": system.length, "cullDistance": system.cullDistance, "emitters": emitters]
        }
        return try JSONSerialization.data(withJSONObject: ["systems": systems], options: [.sortedKeys])
    }
}
