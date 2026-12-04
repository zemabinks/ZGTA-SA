// SPDX-License-Identifier: AGPL-3.0-only
import CryptoKit
import Darwin
import Foundation

/// A typed, partial installation in the same resource store as the playable world.
/// Source clumps retain their frames and material slots. Texture mips are converted
/// once during import and reopened as tightly packed RGBA8 for the game renderer.
enum NativeISOModelInstallation {
    struct Asset {
        let manifest: Manifest
        let manifestDigest: String
        let dff: Data
        let txd: Data
        let model: NativeRenderWareDFF
        let textures: NativeRenderWareTXD.TextureDictionary
        let plan: NativeRenderWareModel.Plan
    }

    /// Pages always read by position. The replaceable root receipt stays
    /// pinned; immutable linked receipts can be reopened on demand.
    final class ReceiptFile {
        private enum Backing {
            case pinned(Int32)
            case linked([URL], signature: Data, digest: Data, headerOffset: UInt64)
        }
        private let backing: Backing
        private let length: Int64
        private let sectorRange: Range<UInt64>?

        init(file: FileHandle, length: Int64, sectorRange: Range<UInt64>? = nil) throws {
            let descriptor = fcntl(file.fileDescriptor, F_DUPFD_CLOEXEC, 0)
            guard descriptor >= 0 else { throw NativeISOModelInstallation.posixError() }
            backing = .pinned(descriptor)
            self.length = length
            self.sectorRange = sectorRange
        }

        init(linked locations: [URL], length: Int64, signature: Data, digest: Data, headerOffset: UInt64 = 0,
             sectorRange: Range<UInt64>? = nil) {
            backing = .linked(locations, signature: signature, digest: digest, headerOffset: headerOffset)
            self.length = length
            self.sectorRange = sectorRange
        }

        deinit { if case .pinned(let descriptor) = backing { Darwin.close(descriptor) } }

        func read(_ count: Int, at offset: UInt64) throws -> Data {
            try withWindow(count, at: offset) { read in try read(count) }
        }

        /// Keep one validated generation open for a whole model page. Positional
        /// reads leave a shared pinned descriptor's cursor untouched.
        func withWindow<T>(_ count: Int, at offset: UInt64, _ consume: ((Int) throws -> Data) throws -> T) throws -> T {
            guard length >= 0, count > 0, offset <= UInt64(length), Int64(count) <= length - Int64(offset) else {
                throw invalid("Invalid installed model window.")
            }
            if let sectorRange, (!sectorRange.contains(offset) || UInt64(count) > sectorRange.upperBound - offset) {
                throw invalid("Installed model range crosses its world sector.")
            }
            func consumeWindow(_ descriptor: Int32) throws -> T {
                var remaining = count
                let value = try consume { amount in
                    guard amount >= 0, amount <= remaining else { throw invalid("Read crosses the installed model window.") }
                    guard amount > 0 else { return Data() }
                    let position = offset + UInt64(count - remaining)
                    let result = try self.read(amount, at: position, from: descriptor)
                    remaining -= amount
                    return result
                }
                guard remaining == 0 else { throw invalid("Incomplete installed model window.") }
                return value
            }
            switch backing {
            case .pinned(let descriptor):
                return try consumeWindow(descriptor)
            case .linked(let locations, let signature, let digest, let headerOffset):
                for url in locations {
                    let descriptor = Darwin.open(url.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
                    guard descriptor >= 0 else { continue }
                    defer { Darwin.close(descriptor) }
                    var status = stat()
                    let prefixBytes = signature.count + MemoryLayout<UInt32>.size + digest.count
                    guard headerOffset <= UInt64(length), UInt64(prefixBytes) <= UInt64(length) - headerOffset,
                          fstat(descriptor, &status) == 0, status.st_mode & S_IFMT == S_IFREG, status.st_size == length,
                          let prefix = try? read(prefixBytes, at: headerOffset, from: descriptor),
                          prefix.starts(with: signature), prefix.suffix(digest.count) == digest else { continue }
                    // The resource itself is checked against its manifest SHA
                    // by the texture, model or collision page that requested it.
                    return try consumeWindow(descriptor)
                }
                throw invalid("An installed world sector is missing or no longer matches its receipt.")
            }
        }

        private func read(_ count: Int, at offset: UInt64, from descriptor: Int32) throws -> Data {
            var data = Data(count: count)
            try data.withUnsafeMutableBytes { buffer in
                guard let start = buffer.baseAddress else { throw invalid("Empty installed model window.") }
                var received = 0
                while received < count {
                    let amount = Darwin.pread(descriptor, start.advanced(by: received), count - received, Int64(offset) + Int64(received))
                    if amount < 0 {
                        if errno == EINTR { continue }
                        throw posixError()
                    }
                    guard amount > 0 else { throw invalid("Truncated installed model window.") }
                    received += amount
                }
            }
            return data
        }
    }

    struct DictionaryPage {
        let modelID: Int
        let file: ReceiptFile
        let offset: UInt64
        let bytes: Int
        let manifest: Manifest

        private func source() throws -> PairSource {
            let pair = try file.withWindow(bytes, at: offset) { read in
                try readPair(fileSize: Int64(bytes), modelPath: manifest.modelPath, texturePath: manifest.texturePath,
                             cancellation: nil, read: read)
            }
            guard pair.manifest == manifest else {
                throw invalid("Installed dictionary generation changed during gameplay.")
            }
            return pair
        }

        func textures() throws -> NativeRenderWareTXD.TextureDictionary {
            // The owning receipt already verified the original DFF, TXD and
            // any supplement. Shared models need only the authenticated pixels.
            let count = manifest.rgbaBytes
            guard (0...rgbaLimit).contains(count), count <= bytes else {
                throw invalid("Invalid installed texture page size.")
            }
            let (start, overflow) = offset.addingReportingOverflow(UInt64(bytes - count))
            guard !overflow else { throw invalid("Invalid installed texture page offset.") }
            let rgba = count == 0 ? Data() : try file.read(count, at: start)
            guard digest(rgba) == manifest.rgbaSHA256 else {
                throw invalid("Installed texture page checksum mismatch.")
            }
            return try restoreTextures(manifest, rgba: rgba)
        }

        func originalTXD() throws -> Data {
            let count = manifest.textureBytes
            let relative = bytes - manifest.rgbaBytes - (manifest.supplement?.bytes ?? 0) - count
            guard (12...sourceLimit).contains(count), relative >= 0 else {
                throw invalid("Invalid original texture dictionary extent.")
            }
            let (start, overflow) = offset.addingReportingOverflow(UInt64(relative))
            guard !overflow else { throw invalid("Invalid original texture dictionary offset.") }
            let data = try file.read(count, at: start)
            guard digest(data) == manifest.textureSHA256 else {
                throw invalid("Original texture dictionary checksum mismatch.")
            }
            return data
        }

        func plan() throws -> NativeRenderWareModel.Plan {
            let pair = try source()
            let textures = try restoreTextures(pair)
            return try prepareStatic(pair.dff, textures: textures).1
        }
    }

    /// Only byte-identical original dictionaries can share a basename.
    struct ExactDictionaryIndex {
        private var pages: [String: DictionaryPage] = [:]
        private var ambiguous: Set<String> = []

        mutating func include(_ page: DictionaryPage) {
            let path = page.manifest.texturePath
            guard path.hasSuffix(".txd"), !path.contains("/"), !ambiguous.contains(path) else { return }
            if let previous = pages[path], previous.manifest.textureSHA256 != page.manifest.textureSHA256 {
                pages.removeValue(forKey: path)
                ambiguous.insert(path)
            } else {
                pages[path] = page
            }
        }

        func data(named path: String) throws -> Data? {
            try pages[path]?.originalTXD()
        }
    }

    struct DictionaryCache {
        private var digest: String?
        private var textures: NativeRenderWareTXD.TextureDictionary?

        mutating func remember(_ textures: NativeRenderWareTXD.TextureDictionary, for digest: String) {
            self.digest = digest
            self.textures = textures
        }

        mutating func resolve(_ page: DictionaryPage) throws -> NativeRenderWareTXD.TextureDictionary {
            try resolve(page.manifest.dictionaryID, loading: page.textures)
        }

        mutating func resolve(_ key: String, loading: () throws -> NativeRenderWareTXD.TextureDictionary) rethrows -> NativeRenderWareTXD.TextureDictionary {
            if digest == key, let textures { return textures }
            let loaded = try loading()
            remember(loaded, for: key)
            return loaded
        }
    }

    struct ModelPage {
        struct SharedClump {
            let file: ReceiptFile
            let offset: UInt64
            let bytes: Int
            let sha256: String
        }

        let dictionary: DictionaryPage
        let texturePath: String
        let clump: SharedClump?
        let bounds: NativeRenderWareModel.Bounds

        func plan(textures: () throws -> NativeRenderWareTXD.TextureDictionary) throws -> NativeRenderWareModel.Plan {
            let plan: NativeRenderWareModel.Plan
            if let clump {
                let raw = try clump.file.read(clump.bytes, at: clump.offset)
                guard digest(raw) == clump.sha256 else { throw invalid("Installed shared-dictionary clump checksum mismatch.") }
                plan = try prepareStatic(raw, textures: textures()).1
            } else {
                plan = try dictionary.plan()
            }
            guard try NativeRenderWareModel.Bounds(plan: plan).matchesStreamingBounds(bounds) else {
                throw invalid("Original model bounds changed during gameplay.")
            }
            return plan
        }
    }

    struct SourceSupplement {
        let source: Data
        let dictionary: String
        let names: [String]

        var record: SupplementRecord {
            .init(dictionary: dictionary, names: names, bytes: source.count, sha256: digest(source))
        }
    }

    struct SupplementRecord: Codable, Equatable {
        let dictionary: String
        let names: [String]
        let bytes: Int
        let sha256: String

        func validate() -> Bool {
            let basename = dictionary.dropLast(4)
            return dictionary.hasSuffix(".txd") && (1...23).contains(basename.utf8.count)
                && basename.utf8.allSatisfy { byte in (97...122).contains(byte) || (48...57).contains(byte) || byte == 95 }
                && (1...4).contains(names.count) && names == names.sorted() && Set(names).count == names.count
                && names.allSatisfy { !$0.isEmpty && $0 == $0.lowercased() && $0.utf8.count < 32 }
                && (1...sourceLimit).contains(bytes) && NativeResourceManifest.validDigest(sha256)
        }
    }

    struct Manifest: Codable, Equatable {
        let schema: Int
        let modelPath: String
        let texturePath: String
        let modelBytes: Int
        let textureBytes: Int
        let rgbaBytes: Int
        let modelSHA256: String
        let textureSHA256: String
        let rgbaSHA256: String
        let dictionaryVersion: UInt32
        let deviceID: UInt16
        fileprivate let textures: [TextureRecord]
        var supplement: SupplementRecord? = nil
        var dictionaryID: String { dictionaryIdentity(textureSHA256, supplement: supplement?.sha256) }
    }

    fileprivate struct TextureRecord: Codable, Equatable {
        let name: String
        let maskName: String
        let filterAddressing: UInt32
        let rasterFormat: UInt32
        let d3dFormat: UInt32
        let depth: UInt8
        let nativeFlags: UInt8
        let levels: [MipRecord]
    }

    fileprivate struct MipRecord: Codable, Equatable {
        let width: Int
        let height: Int
        let encodedBytes: Int
        let containsTransparentPixels: Bool
    }

    private static let modelPath = "models/grass/plant1.dff"
    private static let texturePath = "models/grass/plant1.txd"
    private static let receiptName = "installed-static-model-v1.zgta"
    private static let magic = Data("ZGTA-RW1".utf8)
    private static let headerLimit = 128 * 1024
    private static let sourceLimit = 4 * 1024 * 1024
    // Several original desert and Las Venturas dictionaries expand past
    // 16 MiB. The largest verified PC dictionary is under 20 MiB.
    static let rgbaLimit = 24 * 1024 * 1024
    // Original PC map atlases contain up to 165 small textures. Encoded size,
    // decoded RGBA, dimensions, mip levels and receipt header have separate caps.
    private static let maxTextures = 192
    private static let maxDimension = 2048

    private static func invalid(_ reason: String) -> NativeISOExtraction.Failure { .invalid(reason) }

    private static func check(_ cancellation: NativeISOExtraction.Cancellation?) throws {
        if cancellation?.isCancelled == true { throw NativeISOExtraction.Failure.cancelled }
    }

    static func install(from url: URL, store: NativeResourceStore, cancellation: NativeISOExtraction.Cancellation,
                        progress: (String) -> Void = { _ in }) throws -> Asset {
        try check(cancellation)
        let stage = store.root.appendingPathComponent("staging/model-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: stage) }
        let paths = try NativeISOExtraction.withCoordinatedRead(of: url) { file in
            progress("Locating the model and texture dictionary in the installer…")
            let extractor = try NativeISOExtraction(source: file, contents: .installer, cancellation: cancellation)
            func entry(_ path: String) throws -> NativeISOExtraction.Entry {
                let matches = extractor.entries.filter { $0.path.lowercased() == path }
                guard matches.count == 1, let match = matches.first, match.source == .cabinet else {
                    throw invalid("Expected one installer cabinet member named \(path). Select a compatible PC disc image.")
                }
                guard match.bytes > 0, match.bytes <= UInt64(sourceLimit) else { throw invalid("Unsupported size for \(path).") }
                return match
            }
            let model = try entry(modelPath), texture = try entry(texturePath)
            progress("Extracting the original model and textures…")
            try extractor.extract(indices: [model.index, texture.index], to: stage)
            return (model, texture)
        }
        try check(cancellation)
        progress("Converting the texture mipmaps for Metal…")
        let dff = try readMember(paths.0, in: stage), txd = try readMember(paths.1, in: stage)
        let stagedReceipt = stage.appendingPathComponent(receiptName)
        try writeReceipt(dff: dff, txd: txd, to: stagedReceipt, cancellation: cancellation)
        try check(cancellation)
        progress("Verifying the installed geometry and its material textures…")
        guard let verified = try readReceipt(stagedReceipt, cancellation: cancellation) else { throw invalid("The staged installation is missing.") }
        try check(cancellation)
        let destination = store.root.appendingPathComponent(receiptName)
        guard Darwin.rename(stagedReceipt.path, destination.path) == 0 else { throw posixError() }
        return verified
    }

    /// Reads from one open descriptor so an overlapping replacement cannot mix generations.
    static func load(from store: NativeResourceStore) throws -> Asset? {
        try readReceipt(store.root.appendingPathComponent(receiptName), cancellation: nil)
    }

    private static func readMember(_ entry: NativeISOExtraction.Entry, in stage: URL) throws -> Data {
        let url = stage.appendingPathComponent(entry.path)
        guard let (file, size) = try openRegular(url) else { throw invalid("Missing extracted resource \(entry.path).") }
        defer { try? file.close() }
        guard size == Int64(entry.bytes), size > 0, size <= sourceLimit else { throw invalid("Size mismatch for \(entry.path).") }
        return try readExactly(Int(size), from: file)
    }

    private static func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func dictionaryIdentity(_ textureDigest: String, supplement: String?) -> String {
        guard let supplement else { return textureDigest }
        return digest(Data((textureDigest + supplement).utf8))
    }

    @discardableResult
    static func writeReceipt(dff: Data, txd: Data, to url: URL, modelPath: String = NativeISOModelInstallation.modelPath,
                             texturePath: String = NativeISOModelInstallation.texturePath, supplement: SourceSupplement? = nil,
                             cancellation: NativeISOExtraction.Cancellation, standalone: Bool = true) throws -> (textures: NativeRenderWareTXD.TextureDictionary, manifestDigest: String) {
        guard (1...sourceLimit).contains(dff.count), (1...sourceLimit).contains(txd.count) else {
            throw invalid("The original model or texture dictionary exceeds the partial-install size limit.")
        }
        var limits = NativeRenderWareTXD.Limits.default
        limits.maximumFileBytes = sourceLimit; limits.maximumDecodedBytes = rgbaLimit
        limits.maximumTextureCount = maxTextures; limits.maximumDimension = maxDimension
        let dictionary: NativeRenderWareTXD.TextureDictionary
        let supplementRecord = supplement?.record
        do {
            let base = try NativeRenderWareTXD.decode(txd, limits: limits)
            if let supplement, let record = supplementRecord {
                let extra = try selectSupplement(record, from: supplement.source)
                let charge = extra.flatMap(\.mipLevels).reduce(0) { $0 + ($1.rgba8?.count ?? 0) }
                guard base.textures.count <= maxTextures - extra.count, charge <= rgbaLimit - base.decodedByteCount,
                      Set(base.textures.map(\.lookupName)).isDisjoint(with: record.names) else {
                    throw invalid("The installed supplemental textures overlap the primary dictionary or exceed its budget.")
                }
                dictionary = .init(version: base.version, deviceID: base.deviceID, textures: base.textures + extra,
                                   decodedByteCount: base.decodedByteCount + charge)
            } else { dictionary = base }
        } catch { throw invalid(String(describing: error)) }
        var rgba = Data()
        rgba.reserveCapacity(dictionary.decodedByteCount)
        let records = try dictionary.textures.map { texture in
            try check(cancellation)
            let levels = texture.mipLevels.map { level in
                if let bytes = level.rgba8 { rgba.append(bytes) }
                return MipRecord(width: level.width, height: level.height, encodedBytes: level.encodedByteCount,
                                 containsTransparentPixels: level.containsTransparentPixels)
            }
            return TextureRecord(name: texture.name, maskName: texture.maskName, filterAddressing: texture.filterAddressing,
                                 rasterFormat: texture.rasterFormat, d3dFormat: texture.d3dFormat, depth: texture.depth,
                                 nativeFlags: texture.nativeFlags, levels: levels)
        }
        let manifest = Manifest(schema: supplementRecord == nil ? 1 : 2, modelPath: modelPath, texturePath: texturePath, modelBytes: dff.count,
                                textureBytes: txd.count, rgbaBytes: rgba.count, modelSHA256: digest(dff), textureSHA256: digest(txd),
                                rgbaSHA256: digest(rgba), dictionaryVersion: dictionary.version, deviceID: dictionary.deviceID, textures: records, supplement: supplementRecord)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let header = try encoder.encode(manifest)
        guard header.count <= headerLimit else { throw invalid("Installed texture metadata is too large.") }
        let headerDigest = SHA256.hash(data: header)
        let fd = Darwin.open(url.path, O_CREAT | O_EXCL | O_WRONLY | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard fd >= 0 else { throw posixError() }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? file.close() }
        let headerSize = withUnsafeBytes(of: UInt32(header.count).littleEndian) { Data($0) }
        for section in [magic, headerSize, Data(headerDigest), header, dff, txd, supplement?.source ?? Data(), rgba] {
            try check(cancellation)
            try file.write(contentsOf: section)
        }
        // The geographic writer synchronizes and rereads the enclosing receipt
        // before publishing it. Its intermediate model file is only scratch.
        if standalone { try file.synchronize() }
        return (dictionary, headerDigest.map { String(format: "%02x", $0) }.joined())
    }

    static func readReceipt(_ url: URL, modelPath: String = NativeISOModelInstallation.modelPath, texturePath: String = NativeISOModelInstallation.texturePath,
                            cancellation: NativeISOExtraction.Cancellation?) throws -> Asset? {
        guard let (file, fileSize) = try openRegular(url) else { return nil }
        defer { try? file.close() }
        return try readReceipt(from: file, fileSize: fileSize, modelPath: modelPath, texturePath: texturePath, cancellation: cancellation)
    }

    static func readStagedTextures(at url: URL, modelPath: String, texturePath: String,
                                   modelDigest: String, textureDigest: String, supplementDigest: String?,
                                   cancellation: NativeISOExtraction.Cancellation) throws -> NativeRenderWareTXD.TextureDictionary {
        guard let (file, size) = try openRegular(url) else { throw CocoaError(.fileNoSuchFile) }
        defer { try? file.close() }
        let pair = try readPair(fileSize: size, modelPath: modelPath, texturePath: texturePath, cancellation: cancellation) {
            try readExactly($0, from: file)
        }
        guard pair.manifest.modelSHA256 == modelDigest, pair.manifest.textureSHA256 == textureDigest,
              pair.manifest.supplement?.sha256 == supplementDigest else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return try restoreTextures(pair)
    }

    /// Reads exactly one verified pair, including when embedded in an atomic region installation.
    static func readReceipt(from file: FileHandle, fileSize: Int64, modelPath: String, texturePath: String,
                            cancellation: NativeISOExtraction.Cancellation?,
                            excludeFlashFrames: Bool = false) throws -> Asset {
        let pair = try readPair(fileSize: fileSize, modelPath: modelPath, texturePath: texturePath, cancellation: cancellation) {
            try readExactly($0, from: file)
        }
        let textures = try restoreTextures(pair)
        let (model, plan) = try prepareStatic(pair.dff, textures: textures, excludeFlashFrames: excludeFlashFrames)
        return Asset(manifest: pair.manifest, manifestDigest: pair.manifestDigest, dff: pair.dff, txd: pair.txd, model: model, textures: textures, plan: plan)
    }

    private struct PairSource {
        let manifest: Manifest
        let manifestDigest: String
        let dff: Data
        let txd: Data
        let rgba: Data
        let supplement: [NativeRenderWareTXD.Texture]
    }

    private static func selectSupplement(_ record: SupplementRecord, from data: Data) throws -> [NativeRenderWareTXD.Texture] {
        guard record.validate(), data.count == record.bytes, digest(data) == record.sha256 else {
            throw invalid("Installed supplemental texture source failed its checksum or metadata validation.")
        }
        var limits = NativeRenderWareTXD.Limits.default
        limits.maximumFileBytes = sourceLimit
        limits.maximumDecodedBytes = rgbaLimit
        let dictionary = try NativeRenderWareTXD.decode(data, limits: limits)
        return try record.names.map { name in
            guard let texture = dictionary.textures.first(where: { $0.lookupName == name }), texture.mipLevels.first?.rgba8 != nil else {
                throw invalid("Missing exact supplemental texture " + name)
            }
            return texture
        }
    }

    private static func restoreTextures(_ pair: PairSource) throws -> NativeRenderWareTXD.TextureDictionary {
        let textures = try restoreTextures(pair.manifest, rgba: pair.rgba)
        for original in pair.supplement {
            guard textures.textures.contains(original) else { throw invalid("Stored supplemental texture differs from its original source.") }
        }
        return textures
    }

    /// A published pack interleaves its geographic and model manifests with much larger game payloads.
    /// Keep each set of verified headers separately for that exact open-file generation.
    final class PackManifestCache {
        enum Kind {
            case pairs, sectors
            var directory: String { self == .pairs ? "ZGTA-WorldPairHeaders-v1" : "ZGTA-WorldSectorHeaders-v1" }
            var rowLimit: Int { self == .pairs ? 2048 : 32 }
            var rowBytes: Int { self == .pairs ? 44 + headerLimit : PackManifestCache.maximumBytes }
        }
        private struct Generation: Equatable {
            let device: dev_t, inode: ino_t, bytes: Int64
            let modifiedSeconds: Int, modifiedNanos: Int, changedSeconds: Int, changedNanos: Int

            init?(_ descriptor: Int32) {
                var info = stat()
                guard fstat(descriptor, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_size > 0 else { return nil }
                device = info.st_dev; inode = info.st_ino; bytes = info.st_size
                modifiedSeconds = info.st_mtimespec.tv_sec; modifiedNanos = info.st_mtimespec.tv_nsec
                changedSeconds = info.st_ctimespec.tv_sec; changedNanos = info.st_ctimespec.tv_nsec
            }
        }

        // One replaceable slot per pack ordinal. A different world using this ordinal must verify its own catalog and bytes.
        private static let maximumSlots = 96
        private static let maximumBytes = 4 * 1024 * 1024
        private let kind: Kind
        private let source: FileHandle
        private let generation: Generation
        private let url: URL
        private let prefix: Data
        private var headers: [UInt64: Data] = [:]
        private var storedBytes: Int
        private var dirty = false

        init?(source: FileHandle, packDigest: String, slot: Int, kind: Kind = .pairs,
              directory: URL? = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first) {
            guard let directory, (0..<Self.maximumSlots).contains(slot), NativeResourceManifest.validDigest(packDigest),
                  let g = Generation(source.fileDescriptor) else { return nil }
            self.source = source; self.kind = kind; generation = g
            url = directory.appendingPathComponent(kind.directory, isDirectory: true).appendingPathComponent("pack-" + String(slot))
            prefix = Data("ZGTA-PH1\n\(packDigest)\n\(g.device):\(g.inode):\(g.bytes):\(g.modifiedSeconds):\(g.modifiedNanos):\(g.changedSeconds):\(g.changedNanos)\n".utf8)
            storedBytes = prefix.count
            restore()
        }

        private func restore() {
            guard let opened = try? openRegular(url), opened.1 >= prefix.count, opened.1 <= Self.maximumBytes,
                  let data = try? readExactly(Int(opened.1), from: opened.0), data.starts(with: prefix) else { return }
            var index = prefix.count
            var rows: [UInt64: Data] = [:]
            while index < data.count {
                guard rows.count < kind.rowLimit, data.count - index >= 12 else { return }
                let (offset, count) = data.withUnsafeBytes { raw in
                    (UInt64(littleEndian: raw.loadUnaligned(fromByteOffset: index, as: UInt64.self)),
                     Int(UInt32(littleEndian: raw.loadUnaligned(fromByteOffset: index + 8, as: UInt32.self))))
                }
                index += 12
                guard (45...kind.rowBytes).contains(count), count <= data.count - index,
                      offset <= UInt64(generation.bytes), UInt64(count) <= UInt64(generation.bytes) - offset,
                      rows[offset] == nil else { return }
                rows[offset] = data.subdata(in: index..<(index + count))
                index += count
            }
            headers = rows; storedBytes = data.count
        }

        func containsHeader(at offset: UInt64) -> Bool { headers[offset] != nil }

        func resolve<T>(from file: FileHandle, offset: UInt64, fileSize: Int64,
                        readSource: @escaping (Int) throws -> Data, validate: ((Int) throws -> Data) throws -> T) throws -> T {
            guard source === file, (try? file.offset()) == offset, fileSize > 0, offset <= UInt64(generation.bytes),
                  UInt64(fileSize) <= UInt64(generation.bytes) - offset,
                  Generation(file.fileDescriptor) == generation else { return try validate(readSource) }
            if let bytes = headers[offset], bytes.count <= fileSize {
                var cursor = 0
                let decoded = try? validate { count in
                    guard count >= 0, count <= bytes.count - cursor else { throw invalid("Truncated cached model header.") }
                    defer { cursor += count }
                    return bytes.subdata(in: cursor..<(cursor + count))
                }
                if let decoded, cursor == bytes.count, Generation(file.fileDescriptor) == generation {
                    try file.seek(toOffset: offset + UInt64(cursor))
                    return decoded
                }
            }
            var fresh = Data()
            let value = try validate { count in
                let part = try readSource(count)
                fresh.append(part)
                return part
            }
            let prior = headers[offset]?.count
            let added = fresh.count + (prior == nil ? 12 : 0) - (prior ?? 0)
            if (prior != nil || headers.count < kind.rowLimit), fresh.count <= kind.rowBytes,
               storedBytes + added <= Self.maximumBytes {
                headers[offset] = fresh; storedBytes += added; dirty = true
            }
            return value
        }

        func persist() {
            guard dirty, Generation(source.fileDescriptor) == generation else { return }
            var data = prefix
            data.reserveCapacity(storedBytes)
            for (offset, bytes) in headers.sorted(by: { $0.key < $1.key }) {
                withUnsafeBytes(of: offset.littleEndian) { data.append(contentsOf: $0) }
                withUnsafeBytes(of: UInt32(bytes.count).littleEndian) { data.append(contentsOf: $0) }
                data.append(bytes)
            }
            do {
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true,
                                                       attributes: [.posixPermissions: 0o700])
                try data.write(to: url, options: .atomic)
                dirty = false
            } catch { /* The installed pack remains sufficient for every read. */ }
        }
    }

    static func readManifest(from file: FileHandle, fileSize: Int64, modelPath: String, texturePath: String,
                             expectedDigest: String, cache: PackManifestCache? = nil, offset: UInt64? = nil) throws -> Manifest {
        func validate(_ read: (Int) throws -> Data) throws -> Manifest {
            let header = try readManifest(fileSize: fileSize, modelPath: modelPath, texturePath: texturePath, read: read)
            guard header.digest == expectedDigest else { throw invalid("Installed pair differs from the verified geographic manifest.") }
            return header.manifest
        }
        if let cache, let offset {
            return try cache.resolve(from: file, offset: offset, fileSize: fileSize,
                                     readSource: { try readExactly($0, from: file) }, validate: validate)
        }
        return try validate { try readExactly($0, from: file) }
    }

    private static func readManifest(fileSize: Int64, modelPath: String, texturePath: String,
                                     read: (Int) throws -> Data) throws -> (manifest: Manifest, digest: String) {
        let prefixSize = magic.count + 4 + SHA256.Digest.byteCount
        guard fileSize >= Int64(prefixSize) else { throw invalid("Truncated installed model header.") }
        let prefix = try read(prefixSize)
        guard prefix.count == prefixSize, prefix.starts(with: magic) else { throw invalid("Unknown installed model format.") }
        let headerBytes = prefix.dropFirst(magic.count).prefix(4).enumerated().reduce(0) { $0 | (Int($1.element) << (8 * $1.offset)) }
        guard (1...headerLimit).contains(headerBytes), Int64(headerBytes) <= fileSize - Int64(prefixSize) else {
            throw invalid("Invalid installed model header size.")
        }
        let headerDigest = prefix.suffix(SHA256.Digest.byteCount)
        let header = try read(headerBytes)
        guard headerDigest.elementsEqual(SHA256.hash(data: header)) else { throw invalid("Installed model manifest checksum mismatch.") }
        let manifest = try JSONDecoder().decode(Manifest.self, from: header)
        let record = manifest.supplement
        guard manifest.schema == (record == nil ? 1 : 2), record?.validate() ?? true,
              manifest.modelPath == modelPath, manifest.texturePath == texturePath,
              (1...sourceLimit).contains(manifest.modelBytes), (1...sourceLimit).contains(manifest.textureBytes),
              (0...rgbaLimit).contains(manifest.rgbaBytes), manifest.textures.count <= maxTextures,
              manifest.textures.isEmpty == (manifest.rgbaBytes == 0),
              manifest.deviceID == 0 || manifest.deviceID == 2 ||
                  (manifest.deviceID == 6 && manifest.textures.isEmpty && record == nil),
              Int64(magic.count + 4 + headerDigest.count + headerBytes + manifest.modelBytes + manifest.textureBytes
                    + (record?.bytes ?? 0) + manifest.rgbaBytes) == fileSize else {
            throw invalid("Invalid installed model manifest or payload sizes.")
        }
        return (manifest, headerDigest.map { String(format: "%02x", $0) }.joined())
    }

    private static func readPair(fileSize: Int64, modelPath: String, texturePath: String,
                                 cancellation: NativeISOExtraction.Cancellation?, read: (Int) throws -> Data) throws -> PairSource {
        let (manifest, manifestDigest) = try readManifest(fileSize: fileSize, modelPath: modelPath, texturePath: texturePath, read: read)
        let record = manifest.supplement
        let dff = try read(manifest.modelBytes), txd = try read(manifest.textureBytes)
        let extra = try record.map { try selectSupplement($0, from: read($0.bytes)) } ?? []
        let rgba = try read(manifest.rgbaBytes)
        try check(cancellation)
        guard digest(dff) == manifest.modelSHA256, digest(txd) == manifest.textureSHA256, digest(rgba) == manifest.rgbaSHA256 else {
            throw invalid("Installed model or texture checksum mismatch.")
        }
        if manifest.textures.isEmpty {
            guard record == nil, let original = try? NativeRenderWareTXD.decode(txd), original.textures.isEmpty,
                  original.version == manifest.dictionaryVersion, original.deviceID == manifest.deviceID else {
                throw invalid("The original texture dictionary is inconsistent with the empty receipt.")
            }
        }
        return PairSource(manifest: manifest, manifestDigest: manifestDigest, dff: dff, txd: txd, rgba: rgba, supplement: extra)
    }

    // These PC clumps refer to a raster absent from their original dictionary
    // and its ancestors. Retail leaves that material's texture unset.
    private static let untexturedSourceMaterials = [
        "759917488d0d6893ad09dd63942c91e5254c661f8c0bc5256994b6fc5142e1d3": "striplights02", // sub_floodlite
        "85e5f93b39dd2c956c09be570731e37ba17e901725c2dd8dd3519d7b93593b82": "striplights02", // cxrf_floodlite_
        "d98737a0c979fc3fe31b075c276ffbfc2fb2a1935ff1db8006a359949524dab6": "striplights02", // Airport_14_SFSe01
        "32fecaad94bad73481739f81a1b343af2f45d76203d9972c698d9e5350d0f370": "striplights02", // corvinsign_SFSe
        "50485e6460073d21088a06b659ca3a10af91c433f4d40ee2e508dcdb85543e7f": "kb_canopy128", // kb_canopy_test
        "c275784ec16260223469d22d466d4efd74d0eeff36ade8a34f64828673896855": "bumpplat64", // wastebin
        "b28d4f4131d6f5673bea30e74605880d4cda562391c76926a9387316ec0970fd": "noodcart2", // noodlecart_prop
        "e03d0eef0a820604c9c9a2f9199072851ce92f6f2e04fffc8b295b6f7146482b": "blackdrum128", // bollard
        "5eda04e48daf01158a60a99dce3b8bde53af9caff98f909d1ed323d0d7e8cb56": "chrome", // bussign1
        "39454af6616bca2aed135e5083b4e59d5599ae5532d164858274b8f9287af19c": "whitewall1", // hosbibal_sfw
        "79dab43a34f758277d7c6cef15fc1399520b9cfbc18f11af03277fe0014b7c33": "whitewall1", // copshop_sfe
        "8e2ea3798f6c104fb6b597d5466eab83f319ffacd1f07d7a25be0a2709c2c699": "dockwall3", // sanpdmdock3_las2
        "b2edae6882241ffd185fb96cdfd44401e3e250b531727181e9c7d245419934a0": "nitwin01_la_m", // nitelites_lae2
        "518284e6850388804bc01be17ba8f3042cd09f928c123c1a94185ab26f303c5f": "chtown_tomorrowpersondepartment", // chinatown_sfe20
        "549dab4d6914ec325fd63f625a3624e67134850cfed98e09eb1ec71c78e78379": "aascaff64", // mich_int_sfe
        "9a8b9d42cc4ad227d2fc31df9f768b314f75d43e73d234c3ff7e5c9c6c4c8fa5": "vgssmetalgate02", // vgsselecfence15
        "8696c0e071b1f35443056608aec9fc232a663a6795b054975b2efbdd52bea06c": "heliconcrete", // road_sfw46
        "77a8b6bbe3b1a4d2642252a757e64930d10efb367ef1523536392068775583d2": "heliconcrete", // road_sfw55
        "642c74dcc833b62d9929affc178bc088cf9fc12b43354c92b3c4a2498cf81b0d": "hiwayinside_256", // lodasnroad242
        "63d4cb759a8d26fe9414f8fe6245a77149db0de56b04325ad4f6ba8aae5ced60": "cs_rockdetail2" // CEgroundT205A
    ]

    static func hasVerifiedUntexturedMaterial(in dff: Data, named missing: Set<String>) -> Bool {
        guard missing.count == 1, let original = untexturedSourceMaterials[digest(dff)] else { return false }
        return missing.contains(original)
    }

    /// Select embedded muzzle geometry from an already verified original clump.
    /// The body and flash share the retained original texture dictionary.
    static func prepareWeaponFlash(_ model: NativeRenderWareDFF,
                                   textures: NativeRenderWareTXD.TextureDictionary) throws -> NativeRenderWareModel.Plan? {
        var atomics: [NativeRenderWareDFF.Atomic] = []
        for atomic in model.atomics {
            var frame = atomic.frame, visited = 0
            while frame >= 0 {
                guard model.frames.indices.contains(frame), visited < model.frames.count else {
                    throw invalid("Invalid original weapon flash frame hierarchy.")
                }
                let node = model.frames[frame]
                if node.name?.lowercased().contains("flash") == true {
                    atomics.append(atomic)
                    break
                }
                frame = node.parent; visited += 1
            }
        }
        guard !atomics.isEmpty else { return nil }
        let flash = NativeRenderWareDFF(version: model.version, frames: model.frames,
                                       geometries: model.geometries, atomics: atomics)
        let plan = try NativeRenderWareModel.prepare(dff: flash, txd: textures)
        guard plan.isComplete else { throw invalid("Original weapon flash has incomplete geometry or textures.") }
        return plan
    }

    static func prepareStatic(_ dff: Data, textures: NativeRenderWareTXD.TextureDictionary,
                              excludeFlashFrames: Bool = false) throws -> (NativeRenderWareDFF, NativeRenderWareModel.Plan) {
        do {
            let model = try NativeRenderWareDFF.decode(dff)
            let visible: NativeRenderWareDFF
            if excludeFlashFrames {
                let atomics = model.atomics.filter { atomic in
                    var index = atomic.frame
                    while index >= 0 {
                        let frame = model.frames[index]
                        if frame.name?.lowercased().contains("flash") == true { return false }
                        index = frame.parent
                    }
                    return true
                }
                visible = .init(version: model.version, frames: model.frames, geometries: model.geometries, atomics: atomics)
            } else { visible = model }
            let plan = try NativeRenderWareModel.prepare(dff: visible, txd: textures)
            guard !plan.draws.isEmpty else { throw invalid("The original clump has no supported draws.") }
            let missing = Set(plan.diagnostics.compactMap { issue -> String? in
                if case .missingTexture(_, _, let name) = issue { return name.lowercased() }
                return nil
            })
            if !missing.isEmpty && !hasVerifiedUntexturedMaterial(in: dff, named: missing) {
                throw invalid("Original texture dictionary lacks material: " + missing.sorted().joined(separator: ", "))
            }
            return (model, plan)
        } catch let error as NativeISOExtraction.Failure { throw error }
        catch { throw invalid(String(describing: error)) }
    }

    private static func restoreTextures(_ manifest: Manifest, rgba: Data) throws -> NativeRenderWareTXD.TextureDictionary {
        var offset = 0
        let supplementalNames = Set(manifest.supplement?.names ?? [])
        let textures: [NativeRenderWareTXD.Texture] = try manifest.textures.map { texture in
            guard (1...13).contains(texture.levels.count), let base = texture.levels.first,
                  (1...maxDimension).contains(base.width), (1...maxDimension).contains(base.height), base.encodedBytes > 0 else {
                throw invalid("Invalid installed mip chain.")
            }
            let encodedLimit = supplementalNames.contains(texture.name.lowercased())
                ? manifest.supplement?.bytes ?? 0 : manifest.textureBytes
            let levels: [NativeRenderWareTXD.MipLevel] = try texture.levels.enumerated().map { index, mip in
                guard mip.width == max(1, base.width >> index), mip.height == max(1, base.height >> index),
                      (0...encodedLimit).contains(mip.encodedBytes) else { throw invalid("Invalid installed mip dimensions.") }
                let size = mip.encodedBytes == 0 ? 0 : mip.width * mip.height * 4
                guard size <= rgba.count - offset else { throw invalid("Installed mip exceeds the converted texture payload.") }
                let pixels = size == 0 ? nil : rgba.subdata(in: offset..<(offset + size))
                offset += size
                return .init(width: mip.width, height: mip.height, encodedByteCount: mip.encodedBytes,
                             rgba8: pixels, containsTransparentPixels: mip.containsTransparentPixels)
            }
            return .init(name: texture.name, maskName: texture.maskName, filterAddressing: texture.filterAddressing,
                         rasterFormat: texture.rasterFormat, d3dFormat: texture.d3dFormat, depth: texture.depth,
                         nativeFlags: texture.nativeFlags, mipLevels: levels)
        }
        guard offset == rgba.count else { throw invalid("Unexpected trailing converted texture data.") }
        return .init(version: manifest.dictionaryVersion, deviceID: manifest.deviceID, textures: textures, decodedByteCount: offset)
    }

    private static func openRegular(_ url: URL) throws -> (FileHandle, Int64)? {
        let fd = Darwin.open(url.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else { if errno == ENOENT { return nil }; throw posixError() }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        var info = stat()
        guard Darwin.fstat(fd, &info) == 0 else { throw posixError() }
        guard info.st_mode & S_IFMT == S_IFREG else { throw invalid("Expected a regular local resource file.") }
        return (file, info.st_size)
    }

    private static func readExactly(_ count: Int, from file: FileHandle) throws -> Data {
        var result = Data()
        while result.count < count {
            guard let chunk = try file.read(upToCount: count - result.count), !chunk.isEmpty else { throw invalid("Truncated installed resource.") }
            result.append(chunk)
        }
        return result
    }

    private static func posixError() -> NSError { NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
}
