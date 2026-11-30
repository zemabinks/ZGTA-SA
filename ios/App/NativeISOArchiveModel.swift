// SPDX-License-Identifier: AGPL-3.0-only
import Darwin
import Foundation
import CryptoKit

/// Resolves exact DFF/TXD identifiers in a single VER2 image. Builds the index
/// once per archive and reads only requested members. Source-sector allocation
/// and RenderWare stream size intentionally have separate bounds.
final class NativeISOArchiveModel {
    struct Asset {
        let dff: Data
        let txd: Data
        let model: NativeRenderWareDFF
        let textures: NativeRenderWareTXD.TextureDictionary
        let plan: NativeRenderWareModel.Plan
    }

    enum Failure: LocalizedError {
        case invalid(String)
        var errorDescription: String? { if case .invalid(let reason) = self { return reason }; return nil }
    }

    private let entries: [String: [NativeVER2Archive.Entry]]
    private let read: (Int64, Int) throws -> Data
    private let maxZeroPadding: Int
    private static let memberLimit = 32 * 1024 * 1024
    private static let encodedLimit = 64 * 1024 * 1024
    private static let decodedLimit = 64 * 1024 * 1024

    /// For normal resource-store access the captured lease pins its verified generation.
    convenience init(lease: NativeRawResourceLease) throws {
        try self.init(byteCount: lease.binding.bytes, read: { try lease.read(atOffset: $0, maximumBytes: $1) })
    }

    /// For a private file freshly extracted into the installer's owned staging directory.
    convenience init(archive: URL, maximumBytes: Int64 = 8 * 1024 * 1024 * 1024,
                     allowsExtendedZeroPadding: Bool = false,
                     matchingFileStamp: NativeRawResourceFileStamp? = nil) throws {
        guard archive.isFileURL else { throw Failure.invalid("Choose a local game archive.") }
        let fd = Darwin.open(archive.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        let stamp = try NativeRawResourceFileStamp.read(fd)
        guard stamp.size <= maximumBytes else { throw Failure.invalid("The original image exceeds its installation budget.") }
        if let matchingFileStamp, stamp != matchingFileStamp {
            throw Failure.invalid("The staged original image changed before it was opened.")
        }
        try self.init(byteCount: stamp.size, maxZeroPadding: allowsExtendedZeroPadding ? 64 * 1024 : 2047) { offset, count in
            guard (0...NativeRawResourceLease.maximumReadBytes).contains(count), offset >= 0, offset <= stamp.size,
                  Int64(count) <= stamp.size - offset, try NativeRawResourceFileStamp.read(file.fileDescriptor) == stamp else {
                throw Failure.invalid("The local image changed or the requested byte range is invalid.")
            }
            var data = Data(count: count)
            try data.withUnsafeMutableBytes { (buffer: UnsafeMutableRawBufferPointer) in
                var done = 0
                while done < count {
                    let n = Darwin.pread(file.fileDescriptor, buffer.baseAddress!.advanced(by: done), count - done, offset + Int64(done))
                    if n < 0 { if errno == EINTR { continue }; throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
                    guard n > 0 else { throw Failure.invalid("Unexpected end of the local image.") }
                    done += n
                }
            }
            guard try NativeRawResourceFileStamp.read(file.fileDescriptor) == stamp else { throw Failure.invalid("The local image changed while reading it.") }
            return data
        }
    }

    private convenience init(byteCount: Int64, maxZeroPadding: Int = 2047, read: @escaping (Int64, Int) throws -> Data) throws {
        let rows = try NativeVER2Archive.scan(byteCount: byteCount, read: read)
        self.init(rows: rows, maxZeroPadding: maxZeroPadding, read: read)
    }

    private init(rows: [NativeVER2Archive.Entry], maxZeroPadding: Int = 2047, read: @escaping (Int64, Int) throws -> Data) {
        self.read = read
        self.maxZeroPadding = maxZeroPadding
        entries = Dictionary(grouping: rows, by: \.name)
    }

    enum WorldImage: String {
        case exterior = "models/gta3.img"
        case interiors = "models/gta_int.img"
        case cutscenes = "models/cutscene.img"
    }

    /// Reads the installer archive once for a group of conversions. A caller
    /// with a verified raw generation should open its lease instead.
    static func withExtractedArchive<T>(from iso: URL, image: WorldImage = .exterior,
                                        stagingParent: URL, cancellation: NativeISOExtraction.Cancellation,
                                        progress: ((NativeISOExtraction.Progress) -> Void)? = nil,
                                        _ convert: (NativeISOArchiveModel) throws -> T) throws -> T {
        let stage = stagingParent.appendingPathComponent("world-image-\(UUID())", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: stage) }
        let archive = try extractArchive(from: iso, image: image, into: stage, cancellation: cancellation, progress: progress)
        return try convert(archive)
    }

    /// The caller owns this scratch directory and keeps it through all reads.
    static func extractArchive(from iso: URL, image: WorldImage, into stage: URL,
                               cancellation: NativeISOExtraction.Cancellation,
                               progress: ((NativeISOExtraction.Progress) -> Void)? = nil) throws -> NativeISOArchiveModel {
        let file = try extractArchiveFile(from: iso, image: image, into: stage, cancellation: cancellation, progress: progress)
        return try NativeISOArchiveModel(archive: file)
    }

    static func extractArchiveFile(from iso: URL, image: WorldImage, into stage: URL,
                                   cancellation: NativeISOExtraction.Cancellation,
                                   progress: ((NativeISOExtraction.Progress) -> Void)? = nil) throws -> URL {
        let member = try NativeISOExtraction.withCoordinatedRead(of: iso) { file in
            let extractor = try NativeISOExtraction(source: file, cancellation: cancellation)
            let member = try cabinetMember(image, in: extractor)
            try extractor.extract(indices: [member.index], to: stage, progress: progress)
            return member
        }
        if cancellation.isCancelled { throw NativeISOExtraction.Failure.cancelled }
        return stage.appendingPathComponent(member.path)
    }

    private static func cabinetMember(_ image: WorldImage, in extractor: NativeISOExtraction) throws -> NativeISOExtraction.Entry {
        let matches = extractor.entries.filter { $0.path.lowercased() == image.rawValue }
        guard matches.count == 1, let member = matches.first, member.source == .cabinet,
              member.bytes >= 2048, member.bytes <= 8 * 1024 * 1024 * 1024, member.bytes.isMultiple(of: 2048) else {
            throw Failure.invalid("Expected a compatible original \(image.rawValue) in the installer cabinet.")
        }
        return member
    }

    /// Keep the bounded directory prefix and selected allocations. The CAB
    /// decoder must consume and verify the tail before these bytes are used.
    private final class SelectedMembers {
        enum Failure: Error { case budget }
        let size: Int64
        let names: Set<String>
        private var directory = Data()
        private var directoryBytes: Int?
        private(set) var entries: [NativeVER2Archive.Entry] = []
        private var payloads: [Data] = []
        private var offset: Int64 = 0
        private var next = 0

        init(size: Int64, names: Set<String>) {
            self.size = size
            self.names = names
        }

        func receive(_ chunk: UnsafeRawBufferPointer) throws {
            var remaining = chunk[...]
            if directoryBytes == nil {
                let count = min(remaining.count, NativeVER2Archive.headerBytes - directory.count)
                directory.append(contentsOf: remaining.prefix(count))
                remaining = remaining.dropFirst(count)
                guard directory.count == NativeVER2Archive.headerBytes else { return }
                directoryBytes = try NativeVER2Archive.directoryByteCount(header: directory, byteCount: size)
            }
            if offset == 0, let directoryBytes {
                let count = min(remaining.count, directoryBytes - directory.count)
                directory.append(contentsOf: remaining.prefix(count))
                remaining = remaining.dropFirst(count)
                guard directory.count == directoryBytes else { return }
                entries = try NativeVER2Archive.scan(byteCount: size) { offset, count in
                    self.directory.subdata(in: Int(offset)..<(Int(offset) + count))
                }.filter { names.contains($0.name) }.sorted { $0.offset < $1.offset }
                guard entries.reduce(Int64(0), { $0 + $1.allocatedBytes }) <= 32 << 20 else { throw Failure.budget }
                payloads = entries.map { _ in Data() }
                offset = Int64(directoryBytes)
                directory = Data()
            }
            collect(UnsafeRawBufferPointer(rebasing: remaining))
        }

        private func collect(_ chunk: UnsafeRawBufferPointer) {
            let end = offset + Int64(chunk.count)
            defer { offset = end }
            while next < entries.count {
                let entry = entries[next]
                let entryEnd = entry.offset + entry.allocatedBytes
                guard entry.offset < end else { break }
                let start = Int(max(offset, entry.offset) - offset)
                let stop = Int(min(end, entryEnd) - offset)
                payloads[next].append(contentsOf: chunk[start..<stop])
                if end < entryEnd { break }
                next += 1
            }
        }

        func read(_ offset: Int64, _ count: Int) throws -> Data {
            guard let index = entries.firstIndex(where: {
                offset >= $0.offset && offset + Int64(count) <= $0.offset + $0.allocatedBytes
            }) else { throw NativeISOArchiveModel.Failure.invalid("The requested original member was not retained.") }
            let start = Int(offset - entries[index].offset)
            return payloads[index].subdata(in: start..<(start + count))
        }
    }

    static func withSelectedAnimationBlocks<T>(from iso: URL, groups: [String], stagingParent: URL,
                                                cancellation: NativeISOExtraction.Cancellation,
                                                _ convert: (NativeISOArchiveModel) throws -> T) throws -> T {
        let names = Set(groups.map { $0.lowercased() + ".ifp" })
        let capture: SelectedMembers
        do {
            capture = try NativeISOExtraction.withCoordinatedRead(of: iso) { file in
                let extractor = try NativeISOExtraction(source: file, cancellation: cancellation)
                let member = try cabinetMember(.exterior, in: extractor)
                let capture = SelectedMembers(size: Int64(member.bytes), names: names)
                try extractor.streamCabinetMember(member, receive: capture.receive)
                return capture
            }
        } catch SelectedMembers.Failure.budget {
            return try withExtractedArchive(from: iso, stagingParent: stagingParent, cancellation: cancellation, convert)
        }
        try cancellation.check()
        return try convert(NativeISOArchiveModel(rows: capture.entries, read: capture.read))
    }

    /// Names in numeric stream order. Only the exact region basename followed
    /// by _stream and a decimal number matches. The archive may also hold unrelated IPLs.
    func streamedPlacementNames(for region: String) -> [String] {
        let prefix = region.lowercased() + "_stream"
        guard !region.isEmpty else { return [] }
        return entries.keys.filter { name in
            guard name.hasPrefix(prefix), name.hasSuffix(".ipl"), name.utf8.count > prefix.utf8.count + 4 else { return false }
            return name.utf8.dropFirst(prefix.utf8.count).dropLast(4).allSatisfy { (48...57).contains($0) }
        }.sorted { left, right in
            let l = left.utf8.dropFirst(prefix.utf8.count).dropLast(4), r = right.utf8.dropFirst(prefix.utf8.count).dropLast(4)
            return l.count == r.count ? l.lexicographicallyPrecedes(r) : l.count < r.count
        }
    }

    /// The binary IPL reader owns the logical table extents. Preserve the
    /// allocation tail here and never strip possibly significant zero bytes.
    func readPlacement(named name: String, cancellation: NativeISOExtraction.Cancellation? = nil) throws -> Data {
        let key = name.lowercased()
        guard key.hasSuffix(".ipl"), !key.contains("/"), !key.contains("\\") else { throw Failure.invalid("Expected a binary IPL member name.") }
        return try allocatedMember(key, limit: Self.memberLimit) {
            if cancellation?.isCancelled == true { throw NativeISOExtraction.Failure.cancelled }
        }
    }

    func textureDictionary(named base: String, cancellation: NativeISOExtraction.Cancellation?) throws -> Data? {
        let name = try memberName(base, suffix: ".txd")
        guard entries[name] != nil else { return nil }
        return try member(name, rootKind: 0x16, limit: Self.memberLimit) {
            if cancellation?.isCancelled == true { throw NativeISOExtraction.Failure.cancelled }
        }
    }

    /// A VER2 entry is sector-aligned. The ANP3 header gives the logical
    /// length, including frame bytes whose final values may genuinely be zero.
    func animationBlock(named group: String, cancellation: NativeISOExtraction.Cancellation?) throws -> Data? {
        let name = try memberName(group, suffix: ".ifp")
        guard entries[name] != nil else { return nil }
        let bytes = try allocatedMember(name, limit: 2 * 1024 * 1024) {
            if cancellation?.isCancelled == true { throw NativeISOExtraction.Failure.cancelled }
        }
        guard bytes.starts(with: "ANP3".utf8), bytes.count >= 36 else { throw Failure.invalid("Invalid original animation block \(name).") }
        let body = bytes.withUnsafeBytes { Int(UInt32(littleEndian: $0.loadUnaligned(fromByteOffset: 4, as: UInt32.self))) }
        let end = body + 8
        guard (36...bytes.count).contains(end), bytes.count - end < 2048, bytes[end...].allSatisfy({ $0 == 0 }) else {
            throw Failure.invalid("Invalid original animation extent in \(name).")
        }
        return Data(bytes.prefix(end))
    }

    struct CollisionRecord {
        let collection: String
        let byteCount: Int
        let header: Data
        fileprivate let offset: Int64
        fileprivate let identity: SHA256.Digest
        fileprivate let read: (Int64, Int) throws -> Data

        func load() throws -> Data {
            var bytes = Data()
            bytes.reserveCapacity(byteCount)
            while bytes.count < byteCount {
                let count = min(NativeRawResourceLease.maximumReadBytes, byteCount - bytes.count)
                let part = try read(offset + Int64(bytes.count), count)
                guard part.count == count else { throw Failure.invalid("Truncated original collision record in \(collection).") }
                bytes.append(part)
            }
            guard SHA256.hash(data: bytes) == identity else { throw Failure.invalid("Original collision data changed in \(collection).") }
            return bytes
        }
    }

    /// Regional collision collections contain named records with independent
    /// lengths. The original header ID is a hint; exact IDE model names bind COLs.
    func collisionRecords(for names: Set<String>, region: String, cancellation: NativeISOExtraction.Cancellation?) throws -> [String: CollisionRecord] {
        let found = try collisionMatches(for: names, region: region, cancellation: cancellation)
        guard found.ambiguous.isEmpty else { throw Failure.invalid("Conflicting authored collisions for \(found.ambiguous.sorted().joined(separator: ", ")).") }
        return found.records
    }

    /// A bounded directory-wide search also finds shared authored collections
    /// (for example furniture and vegetation). Conflicting names are not bound.
    func collisionMatches(for names: Set<String>, region: String? = nil, cancellation: NativeISOExtraction.Cancellation?,
                          laterRecordWinsWithinCollection: Bool = false,
                          include: ((String, Data) throws -> Bool)? = nil) throws -> (records: [String: CollisionRecord], ambiguous: Set<String>) {
        let requested = Set(names.map { $0.lowercased() })
        let identityLimit = include == nil ? 4_096 : 20_000
        guard !requested.isEmpty, requested.count <= identityLimit else { throw Failure.invalid("Invalid collision identity set.") }
        let collections = entries.keys.filter { name in
            guard name.hasSuffix(".col") else { return false }
            guard let region else { return true }
            let prefix = region.lowercased() + "_"
            guard name.hasPrefix(prefix), name.utf8.count > prefix.utf8.count + 4 else { return false }
            return name.utf8.dropFirst(prefix.utf8.count).dropLast(4).allSatisfy { (48...57).contains($0) }
        }.sorted()
        guard collections.count <= 512 else { throw Failure.invalid("Too many original collision collections.") }
        var result: [String: CollisionRecord] = [:], ambiguous = Set<String>(), remaining = 64 * 1024 * 1024
        var identities: [String: SHA256.Digest] = [:]
        func check() throws { if cancellation?.isCancelled == true { throw NativeISOExtraction.Failure.cancelled } }
        for collection in collections {
            let bytes = try allocatedMember(collection, limit: min(Self.memberLimit, remaining), check: check)
            guard let source = entries[collection]?.first else { throw Failure.invalid("Missing original collision collection \(collection).") }
            remaining -= bytes.count
            var offset = 0
            while offset < bytes.count {
                try check()
                let available = bytes.count - offset
                if available < 32 || bytes[offset] == 0 {
                    guard available < 2048, bytes[offset...].allSatisfy({ $0 == 0 }) else { throw Failure.invalid("Invalid COL sector tail in \(collection).") }
                    break
                }
                let kind = bytes[offset..<(offset + 4)]
                guard kind.elementsEqual("COLL".utf8) || kind.elementsEqual("COL2".utf8) || kind.elementsEqual("COL3".utf8) else { throw Failure.invalid("Unknown record in \(collection).") }
                let declared = bytes.withUnsafeBytes { Int(UInt32(littleEndian: $0.loadUnaligned(fromByteOffset: offset + 4, as: UInt32.self))) }
                guard declared >= 24, declared <= available - 8 else { throw Failure.invalid("Invalid record length in \(collection).") }
                let end = offset + 8 + declared
                let ascii = bytes[(offset + 8)..<(offset + 30)].prefix(while: { $0 != 0 })
                guard !ascii.isEmpty, ascii.allSatisfy({ (32...126).contains($0) }) else { throw Failure.invalid("Invalid model name in \(collection).") }
                let name = String(decoding: ascii, as: UTF8.self).lowercased()
                if requested.contains(name), !ambiguous.contains(name) {
                    let data = bytes.subdata(in: offset..<end)
                    let identity = SHA256.hash(data: data)
                    let priorRecord = result[name]
                    // Ordered entries within a single add-on collection can
                    // replace the collision model. Sources in different
                    // collections still require an unambiguous identity.
                    let replacesPrior = laterRecordWinsWithinCollection &&
                        priorRecord?.collection == collection &&
                        priorRecord?.header[30..<32] == data[30..<32]
                    if let previous = identities[name], !replacesPrior {
                        if previous != identity {
                            ambiguous.insert(name)
                            result.removeValue(forKey: name)
                        }
                    } else {
                        identities[name] = identity
                        if try include?(name, data) ?? true {
                            result[name] = CollisionRecord(collection: collection, byteCount: data.count, header: Data(data.prefix(72)),
                                                           offset: source.offset + Int64(offset), identity: identity, read: read)
                        }
                    }
                }
                offset = end
            }
        }
        return (result, ambiguous)
    }

    /// Logical unpadded source streams for the durable on-device converter.
    func containsSourcePair(modelName: String, textureName: String) throws -> Bool {
        let clump = try containsUniqueMember(memberName(modelName, suffix: ".dff"))
        let dictionary = try containsUniqueMember(memberName(textureName, suffix: ".txd"))
        return clump && dictionary
    }

    func containsSourceClump(_ modelName: String) throws -> Bool {
        try containsUniqueMember(memberName(modelName, suffix: ".dff"))
    }

    func containsSourceDictionary(_ textureName: String) throws -> Bool {
        try containsUniqueMember(memberName(textureName, suffix: ".txd"))
    }

    private func containsUniqueMember(_ name: String) throws -> Bool {
        let count = entries[name]?.count ?? 0
        guard count <= 1 else { throw Failure.invalid("Ambiguous original archive entry \(name).") }
        return count == 1
    }

    func sourcePair(modelName: String, textureName: String, cancellation: NativeISOExtraction.Cancellation?) throws -> (dff: Data, txd: Data) {
        func check() throws { if cancellation?.isCancelled == true { throw NativeISOExtraction.Failure.cancelled } }
        try check()
        let dff = try sourceClump(named: modelName, cancellation: cancellation)
        let txd = try member(memberName(textureName, suffix: ".txd"), rootKind: 0x16, limit: Self.memberLimit, check: check)
        return (dff, txd)
    }

    func sourceClump(named model: String, cancellation: NativeISOExtraction.Cancellation?) throws -> Data {
        try member(memberName(model, suffix: ".dff"), rootKind: 0x10, limit: Self.memberLimit) {
            if cancellation?.isCancelled == true { throw NativeISOExtraction.Failure.cancelled }
        }
    }

    /// A wardrobe model contains three clumps in one IMG allocation. Keep the
    /// source bytes intact for the clothing parser, including the final sector.
    func appearanceMember(named name: String, maximumBytes: Int,
                          cancellation: NativeISOExtraction.Cancellation) throws -> Data {
        let suffix = String(name.suffix(4))
        guard [".dff", ".txd"].contains(suffix), (12...4 * 1024 * 1024).contains(maximumBytes),
              try memberName(String(name.dropLast(4)), suffix: suffix) == name else {
            throw Failure.invalid("Invalid original player resource name or budget.")
        }
        return try allocatedMember(name, limit: maximumBytes) {
            if cancellation.isCancelled { throw NativeISOExtraction.Failure.cancelled }
        }
    }

    /// Expects IDE basenames and explicit TXDP ancestors nearest-first. Child
    /// textures take precedence. Duplicate archive rows cannot select arbitrarily.
    func prepare(modelName: String, textureName: String, parentTextureNames: [String] = [],
                 supplementalTexture: ((String) throws -> Data?)? = nil,
                 cancellation: NativeISOExtraction.Cancellation? = nil) throws -> Asset {
        func check() throws { if cancellation?.isCancelled == true { throw NativeISOExtraction.Failure.cancelled } }
        try check()
        let dffName = try memberName(modelName, suffix: ".dff")
        guard parentTextureNames.count < 32 else { throw Failure.invalid("Texture dictionary ancestry is too deep.") }
        let dictionaries = try ([textureName] + parentTextureNames).map { try memberName($0, suffix: ".txd") }
        guard Set(dictionaries).count == dictionaries.count else { throw Failure.invalid("Cyclic texture dictionary ancestry.") }
        let source = try member(dffName, rootKind: 0x10, limit: Self.memberLimit, check: check)
        var encodedBytes = source.count, decodedBytes = 0, textureCount = 0
        var textures: [NativeRenderWareTXD.Texture] = [], names = Set<String>()
        var firstTXD = Data(), version: UInt32 = 0, deviceID: UInt16 = 0
        do {
            let model = try NativeRenderWareDFF.decode(source)
            for (index, name) in dictionaries.enumerated() {
                try check()
                let limit = min(Self.memberLimit, Self.encodedLimit - encodedBytes)
                let bytes: Data
                if entries[name] == nil, let external = try supplementalTexture?(name) {
                    guard (12...max(12, limit)).contains(external.count), limit >= 12 else {
                        throw Failure.invalid("Supplemental dictionary exceeds its model budget.")
                    }
                    bytes = external
                } else {
                    bytes = try member(name, rootKind: 0x16, limit: limit, check: check)
                }
                encodedBytes += bytes.count
                var limits = NativeRenderWareTXD.Limits.default
                limits.maximumDecodedBytes = Self.decodedLimit - decodedBytes
                limits.maximumTextureCount -= textureCount
                guard limits.maximumDecodedBytes > 0, limits.maximumTextureCount > 0 else { throw Failure.invalid("Texture dictionary budget exceeded.") }
                let dictionary = try NativeRenderWareTXD.decode(bytes, limits: limits)
                if index == 0 { firstTXD = bytes; version = dictionary.version; deviceID = dictionary.deviceID }
                decodedBytes += dictionary.decodedByteCount; textureCount += dictionary.textures.count
                for texture in dictionary.textures where names.insert(texture.lookupName).inserted { textures.append(texture) }
            }
            try check()
            let dictionary = NativeRenderWareTXD.TextureDictionary(version: version, deviceID: deviceID, textures: textures, decodedByteCount: decodedBytes)
            let plan = try NativeRenderWareModel.prepare(dff: model, txd: dictionary)
            guard !plan.draws.isEmpty else { throw Failure.invalid("The selected model has no compatible static draws.") }
            for issue in plan.diagnostics {
                if case .missingTexture(_, _, let name) = issue { throw Failure.invalid("Missing material texture \(name) for \(modelName).") }
            }
            try check()
            return Asset(dff: source, txd: firstTXD, model: model, textures: dictionary, plan: plan)
        } catch let error as NativeISOExtraction.Failure { throw error }
        catch let error as LocalizedError { throw error }
        catch { throw Failure.invalid(String(describing: error)) }
    }

    private func memberName(_ base: String, suffix: String) throws -> String {
        let lower = base.lowercased()
        guard !base.isEmpty, base.utf8.count + suffix.utf8.count <= 24,
              lower.utf8.allSatisfy({ (97...122).contains($0) || (48...57).contains($0) || [35, 40, 41, 43, 45, 95].contains($0) }) else {
            throw Failure.invalid("Invalid model or texture dictionary identifier.")
        }
        return lower + suffix
    }

    private func allocatedMember(_ name: String, limit: Int, check: () throws -> Void) throws -> Data {
        guard let matches = entries[name], matches.count == 1, let row = matches.first else {
            throw Failure.invalid("Missing or ambiguous archive member \(name).")
        }
        guard row.allocatedBytes >= 12, row.allocatedBytes <= limit else { throw Failure.invalid("Archive member \(name) exceeds the byte budget.") }
        let total = Int(row.allocatedBytes)
        var bytes = Data()
        bytes.reserveCapacity(total)
        while bytes.count < total {
            try check()
            let count = min(NativeRawResourceLease.maximumReadBytes, total - bytes.count)
            let part = try read(row.offset + Int64(bytes.count), count)
            guard part.count == count else { throw Failure.invalid("Truncated member \(name).") }
            bytes.append(part)
        }
        return bytes
    }

    private func member(_ name: String, rootKind: UInt32, limit: Int, check: () throws -> Void) throws -> Data {
        let bytes = try allocatedMember(name, limit: limit, check: check)
        let total = bytes.count
        func word(_ offset: Int) -> UInt32 {
            bytes.withUnsafeBytes { UInt32(littleEndian: $0.loadUnaligned(fromByteOffset: offset, as: UInt32.self)) }
        }
        var root = 0
        if rootKind == 0x10, word(0) == 0x2b {
            let dictionaryBytes = Int(word(4))
            guard dictionaryBytes <= total - 24 else { throw Failure.invalid("Truncated UV animation dictionary in \(name).") }
            root = 12 + dictionaryBytes
        }
        guard word(root) == rootKind else { throw Failure.invalid("Wrong RenderWare root in \(name).") }
        let rootBytes = Int(word(root + 4))
        guard rootBytes <= total - root - 12 else { throw Failure.invalid("Truncated RenderWare root in \(name).") }
        var end = root + rootBytes + 12
        // A DFF may carry one top-level extension after the clump. Its payload
        // can genuinely end in zeros. Consume only declared lengths.
        if rootKind == 0x10, total - end >= 12, bytes[end..<(end + 12)].contains(where: { $0 != 0 }) {
            let length = Int(word(end + 4))
            guard word(end) == 3, length <= total - end - 12 else { throw Failure.invalid("Invalid trailing clump extension in \(name).") }
            end += 12 + length
        }
        guard total - end <= maxZeroPadding, bytes[end...].allSatisfy({ $0 == 0 }) else { throw Failure.invalid("Invalid sector tail in \(name).") }
        return Data(bytes.prefix(end))
    }
}
