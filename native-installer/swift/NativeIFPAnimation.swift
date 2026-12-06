// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

/// Converts original PC ANP3 pedestrian tracks to the CLP1 representation
/// already sampled by NativeSkeletalAnimationLibrary and the Metal skinning path.
enum NativeIFPAnimation {
    static let locomotion: Set<String> = ["idle_stance", "walk_civi", "walk_player", "run_civi", "run_player", "sprint_civi", "sprint_panic", "roadcross", "walk_start"]
    struct Converted {
        let clp1: Data
        let clips: Set<String>
        let keyCount: Int
        fileprivate let aliasesStart: Int
    }
    enum Failure: LocalizedError {
        case invalid(String)
        var errorDescription: String? { if case .invalid(let text) = self { return text }; return nil }
    }
    private struct Track {
        let bone: Int
        let keys: Int
        let start: Int
        let compressed: Bool
        let positioned: Bool
        let sourceStride: Int
        var encodedSize: Int { 12 + keys * (positioned ? 32 : 20) }
    }
    private struct Clip { let duration: Float; let tracks: [Track] }
    private static let maxBytes = 32 * 1024 * 1024
    private static let maxKeys = 500_000

    private struct Reader {
        let bytes: UnsafeRawBufferPointer
        var offset = 0
        var left: Int { bytes.count - offset }
        mutating func take(_ n: Int) throws -> Int {
            guard n >= 0, n <= left else { throw Failure.invalid("Truncated ANP3 field at byte \(offset).") }
            defer { offset += n }; return offset
        }
        mutating func word() throws -> UInt32 {
            let at = try take(4)
            return UInt32(littleEndian: bytes.loadUnaligned(fromByteOffset: at, as: UInt32.self))
        }
        mutating func name() throws -> String {
            let at = try take(24)
            let value = bytes[at..<(at + 24)].prefix(while: { $0 != 0 })
            guard !value.isEmpty, value.allSatisfy({ (32...126).contains($0) }) else { throw Failure.invalid("Invalid ANP3 name at byte \(at).") }
            return String(decoding: value, as: UTF8.self).lowercased()
        }
        func signedShort(_ at: Int) -> Float {
            Float(Int16(littleEndian: bytes.loadUnaligned(fromByteOffset: at, as: Int16.self)))
        }
        func float(_ at: Int) throws -> Float {
            let value = Float(bitPattern: UInt32(littleEndian: bytes.loadUnaligned(fromByteOffset: at, as: UInt32.self)))
            guard value.isFinite else { throw Failure.invalid("Non-finite ANP3 frame value at byte \(at).") }
            return value
        }
    }

    /// A nil selection converts the whole supplied pedestrian block. A subset
    /// still validates each skipped track's header, size and containing clip.
    static func convert(_ data: Data, selecting requested: Set<String>? = locomotion, additionalAliases: Set<String> = [],
                        maximumConvertedBytes: Int = 32 * 1024 * 1024, cancellation: NativeISOExtraction.Cancellation? = nil) throws -> Converted {
        try encodeBlock(data, group: "ped", selecting: requested, additionalAliases: additionalAliases,
                        maximumConvertedBytes: maximumConvertedBytes, cancellation: cancellation)
    }

    /// CLP1 stores all clip records before the aliases. Keep the original block
    /// names so seated and swimming animations can use the normal runtime lookup.
    static func library(ped: Data, aliases: Set<String>, activityBlocks: [String: Data],
                        selectingActivityClips: [String: Set<String>] = [:], maximumBytes: Int,
                        cancellation: NativeISOExtraction.Cancellation?) throws -> Data {
        let base = try convert(ped, selecting: nil, additionalAliases: aliases, maximumConvertedBytes: maximumBytes, cancellation: cancellation)
        if activityBlocks.isEmpty { return base.clp1 }
        guard activityBlocks.count <= 64 else { throw Failure.invalid("Too many activity animation blocks.") }
        var count = base.clips.count, keys = base.keyCount
        var result = Data(base.clp1.prefix(base.aliasesStart))
        let aliasBytes = base.clp1.count - base.aliasesStart
        for group in activityBlocks.keys.sorted() {
            guard group != "ped", (1...20).contains(group.utf8.count),
                  group.utf8.allSatisfy({ (97...122).contains($0) || (48...57).contains($0) || $0 == 95 }),
                  let data = activityBlocks[group] else { throw Failure.invalid("Invalid activity animation block name.") }
            let remaining = min(maximumBytes, maxBytes) - result.count - aliasBytes
            let block = try encodeBlock(data, group: group, selecting: selectingActivityClips[group], additionalAliases: [],
                                        maximumConvertedBytes: remaining + 16, cancellation: cancellation)
            keys += block.keyCount
            count += block.clips.count
            guard keys <= maxKeys, count <= 20_000 else { throw Failure.invalid("Combined animation track or clip limit.") }
            result.append(contentsOf: block.clp1[16..<block.aliasesStart])
        }
        result.append(contentsOf: base.clp1.suffix(aliasBytes))
        withUnsafeBytes(of: UInt32(count).littleEndian) { result.replaceSubrange(4..<8, with: $0) }
        return result
    }

    static func rigidObjectClip(_ data: Data, group: String, model: String, frameSlots: [String:Int],
                                cancellation: NativeISOExtraction.Cancellation?) throws -> Converted {
        guard group != "ped", !frameSlots.isEmpty else { throw Failure.invalid("Missing original object animation binding.") }
        return try encodeBlock(data, group: group, selecting: [model], additionalAliases: [],
                               maximumConvertedBytes: 128 * 1024, cancellation: cancellation, frameSlots: frameSlots)
    }

    static let personalByteLimit = 8 * 1024 * 1024

    static func isPersonalName(_ name: String) -> Bool {
        (1...24).contains(name.utf8.count) &&
            name.utf8.allSatisfy { (97...122).contains($0) || (48...57).contains($0) || $0 == 95 }
    }

    static func personalBlock(_ data: Data, group: String, selecting names: Set<String>? = nil,
                              maximumConvertedBytes: Int = personalByteLimit,
                              cancellation: NativeISOExtraction.Cancellation? = nil) throws -> Converted {
        guard data.count <= personalByteLimit, isPersonalName(group) else {
            throw Failure.invalid("Invalid personal ANP3 block name or size.")
        }
        return try encodeBlock(data, group: group, selecting: names, additionalAliases: [],
                               maximumConvertedBytes: maximumConvertedBytes, cancellation: cancellation,
                               personal: true)
    }

    private static func encodeBlock(_ data: Data, group: String, selecting requested: Set<String>?,
                                    additionalAliases: Set<String>, maximumConvertedBytes: Int,
                                    cancellation: NativeISOExtraction.Cancellation?, frameSlots: [String:Int]? = nil,
                                    personal: Bool = false) throws -> Converted {
        guard (36...maxBytes).contains(data.count) else { throw Failure.invalid("ANP3 archive size limit.") }
        if !personal, group == "ped", let requested, requested.isEmpty || !requested.contains("idle_stance") {
            throw Failure.invalid("An animation library requires the original idle stance.")
        }
        func check() throws { if cancellation?.isCancelled == true { throw NativeISOExtraction.Failure.cancelled } }
        try check()
        let parsed: ([String: Clip], Int) = try data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            var reader = Reader(bytes: raw)
            guard try reader.word() == 0x33504e41, try reader.word() == data.count - 8, try reader.name() == group else {
                throw Failure.invalid("Expected a complete original PC ANP3 archive for \(group).")
            }
            let count = Int(try reader.word()); guard (1...4096).contains(count) else { throw Failure.invalid("ANP3 clip count limit.") }
            var clips: [String: Clip] = [:], names = Set<String>(), keyCount = 0
            for _ in 0..<count {
                try check()
                let name = try reader.name(), trackCount = Int(try reader.word()), frameBytes = Int(try reader.word())
                _ = try reader.word() // original clip flags
                guard names.insert(name).inserted, trackCount <= 512, frameBytes <= reader.left else { throw Failure.invalid("Invalid or duplicate ANP3 clip \(name).") }
                let keep = requested?.contains(name) ?? true
                var tracks: [Track] = [], boneIDs = Set<Int>(), duration: Float = 0, consumed = 0
                for _ in 0..<trackCount {
                    let frameName: String?
                    if keep, frameSlots != nil { frameName = try reader.name() }
                    else { _ = try reader.take(24); frameName = nil }
                    let kind = try reader.word(), keys = Int(try reader.word()), hierarchyID = Int(Int32(bitPattern: try reader.word()))
                    let stride: Int
                    switch kind {
                    case 1: stride = 20
                    case 2: stride = 32
                    case 3: stride = 10
                    case 4: stride = 16
                    default: throw Failure.invalid("Unsupported ANP3 track type \(kind) in \(name).")
                    }
                    guard keys <= 100_000, keys <= (frameBytes - consumed) / stride else { throw Failure.invalid("ANP3 track exceeds its clip extent.") }
                    let span = keys * stride, start = try reader.take(span)
                    consumed += span
                    guard keep, keys > 0 else { continue }
                    let bone: Int
                    if let frameSlots {
                        guard hierarchyID == -1, let frameName, let frame = frameSlots[frameName], frame >= 0 else {
                            throw Failure.invalid("ANP3 object track has no exact original frame in \(name).")
                        }
                        bone = frame
                    } else {
                        guard hierarchyID >= 0 else { continue }
                        bone = hierarchyID
                    }
                    guard bone <= 10_000, boneIDs.insert(bone).inserted, keys <= maxKeys - keyCount else { throw Failure.invalid("Invalid or repeated ANP3 bone or excessive key count in \(name).") }
                    keyCount += keys
                    let compressed = kind == 3 || kind == 4, positioned = kind == 2 || kind == 4
                    let last = start + (keys - 1) * stride
                    let endTime = compressed ? reader.signedShort(last + 8) / 60 : try reader.float(last + 16)
                    guard endTime >= 0, endTime < 3600 else { throw Failure.invalid("Invalid ANP3 clip duration in \(name).") }
                    duration = max(duration, endTime)
                    tracks.append(Track(bone: bone, keys: keys, start: start, compressed: compressed, positioned: positioned, sourceStride: stride))
                }
                guard consumed == frameBytes else { throw Failure.invalid("ANP3 animation byte count mismatch in \(name).") }
                if keep {
                    if personal {
                        guard isPersonalName(name) else { throw Failure.invalid("Invalid personal animation \(name).") }
                        // Retail blocks can include named placeholders without keyframes.
                        guard !tracks.isEmpty else { continue }
                    }
                    if frameSlots != nil, tracks.isEmpty || duration <= 0 { throw Failure.invalid("Empty original object animation \(name).") }
                    clips[name] = Clip(duration: duration, tracks: tracks)
                }
            }
            guard reader.left == 0, requested?.isSubset(of: names) ?? true, additionalAliases.isSubset(of: clips.keys),
                  personal || group != "ped" || clips["idle_stance"]?.tracks.contains(where: { $0.bone == 0 }) == true else { throw Failure.invalid("The requested pedestrian animations are incomplete.") }
            if personal, clips.isEmpty { throw Failure.invalid("No animation tracks in the selected PC block.") }
            return (clips, keyCount)
        }
        let clips = parsed.0, sorted = clips.keys.sorted()
        // Wire aliases preserve the original gait group. Action clips keep their
        // canonical names so the controller can select each animation explicitly.
        let aliases = group == "ped" && !personal ? sorted.filter { requested != nil || locomotion.contains($0) || additionalAliases.contains($0) } : []
        var length = 16
        for (name, clip) in clips { length += 11 + group.utf8.count + name.utf8.count + clip.tracks.reduce(0) { $0 + $1.encodedSize } }
        for name in aliases { length += 10 + 2 * name.utf8.count }
        guard length <= min(maximumConvertedBytes, maxBytes) else { throw Failure.invalid("Converted animation library exceeds the byte limit.") }
        var result = Data()
        result.reserveCapacity(length)
        result.append(contentsOf: "CLP1".utf8)
        for count in [sorted.count, aliases.count, 1] { append(UInt32(count), to: &result) }
        // Track ranges point into the input for the duration of this conversion.
        // Emit directly into the final buffer to avoid a second full animation block.
        try data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            let reader = Reader(bytes: raw)
            for name in sorted {
                try check()
                let clip = clips[name]!
                string(group + "/" + name, to: &result); append(clip.duration.bitPattern, to: &result); append(UInt32(clip.tracks.count), to: &result)
                for track in clip.tracks.sorted(by: { $0.bone < $1.bone }) {
                    append(UInt32(track.bone), to: &result); append(UInt32(track.keys), to: &result); append(track.positioned ? 1 : 0, to: &result)
                    var previous: Float = 0
                    for i in 0..<track.keys {
                        if i.isMultiple(of: 1024) { try check() }
                        let at = track.start + i * track.sourceStride
                        let time = track.compressed ? reader.signedShort(at + 8) / 60 : try reader.float(at + 16)
                        guard time >= previous, time < 3600 else { throw Failure.invalid("Invalid ANP3 key time in \(name).") }
                        previous = time
                        append(time.bitPattern, to: &result)
                        var norm: Float = 0
                        for axis in 0..<4 {
                            let value = track.compressed ? reader.signedShort(at + axis * 2) / 4096 : try reader.float(at + axis * 4)
                            norm += value * value
                            append(value.bitPattern, to: &result)
                        }
                        guard norm.isFinite, norm > 0.000001 else { throw Failure.invalid("Invalid ANP3 orientation in \(name).") }
                        if personal, !(0.25...4).contains(norm) {
                            throw Failure.invalid("Personal animation orientation exceeds the supported range in \(name).")
                        }
                        if track.positioned {
                            for axis in 0..<3 {
                                let value = track.compressed ? reader.signedShort(at + 10 + axis * 2) / 1024 : try reader.float(at + 20 + axis * 4)
                                if personal, abs(value) > 100 {
                                    throw Failure.invalid("Personal animation translation exceeds the supported range in \(name).")
                                }
                                append(value.bitPattern, to: &result)
                            }
                        }
                    }
                }
            }
        }
        let aliasesStart = result.count
        for name in aliases { string(name, to: &result); string("ped/" + name, to: &result); string("", to: &result) }
        guard result.count == length else { throw Failure.invalid("Converted animation size disagrees with its validated tracks.") }
        return Converted(clp1: result, clips: Set(sorted), keyCount: parsed.1, aliasesStart: aliasesStart)
    }

    private static func append(_ value: UInt32, to data: inout Data) {
        withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
    }
    private static func string(_ value: String, to data: inout Data) {
        withUnsafeBytes(of: UInt16(value.utf8.count).littleEndian) { data.append(contentsOf: $0) }
        data.append(contentsOf: value.utf8)
    }
}
