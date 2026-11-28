// SPDX-License-Identifier: AGPL-3.0-only
import CryptoKit
import Darwin
import Foundation

/// Private user-selected SA-MP files. The committed receipt identifies a
/// complete generation; either all three files are usable or none are mounted.
enum NativeSAMPInstalledAddOn {
    struct Asset {
        let plan: NativeRenderWareModel.Plan
        let collisions: [NativeRenderWareCollision.Model]
        var inventoryAbsent: Bool { collisions.isEmpty }
    }

    private enum Member: String, CaseIterable, Codable {
        case definitions = "samp.ide"
        case models = "samp.img"
        case collision = "sampcol.img"

        var budget: Int64 {
            switch self {
            case .definitions: return 2 * 1024 * 1024
            case .models: return 128 * 1024 * 1024
            case .collision: return 32 * 1024 * 1024
            }
        }
    }

    private struct FileIdentity: Codable, Equatable {
        let member: Member
        let bytes: Int64
        let sha256: String
    }

    private struct Receipt: Codable {
        let version: Int
        let generation: UUID
        let files: [FileIdentity]
    }

    final class Library {
        private let models: NativeISOArchiveModel
        private let definitions: [Int: NativeWorldPlacement.Definition]
        private let parents: [String: String]
        private let collisions: [String: NativeISOArchiveModel.CollisionRecord]
        private let ambiguous: Set<String>
        private let localPairs: Set<Int>
        private let folder: URL
        private lazy var retail = Result { try NativeSAMPRetailTexturePack.load(in: folder) }
        var completePairs: Int { localPairs.count }

        fileprivate init(folder: URL, cancellation: NativeISOExtraction.Cancellation?) throws {
            var rows: [Int: NativeWorldPlacement.Definition] = [:]
            var parents: [String: String] = [:]
            let ide = try Data(contentsOf: folder.appendingPathComponent(Member.definitions.rawValue))
            try NativeWorldPlacement.readDefinitions(ide, path: "SAMP.ide", into: &rows, parents: &parents)
            let models = try NativeISOArchiveModel(archive: folder.appendingPathComponent(Member.models.rawValue),
                                                   maximumBytes: Member.models.budget, allowsExtendedZeroPadding: true)
            let collision = try NativeISOArchiveModel(archive: folder.appendingPathComponent(Member.collision.rawValue),
                                                      maximumBytes: Member.collision.budget)
            var staticRows: [Int: NativeWorldPlacement.Definition] = [:]
            var localPairs: Set<Int> = []
            for (id, row) in rows where row.animation == nil && row.timeOn == nil {
                try check(cancellation)
                guard try models.containsSourceClump(row.modelName) else { continue }
                staticRows[id] = row
                if try models.containsSourceDictionary(row.textureName) { localPairs.insert(id) }
            }
            guard !localPairs.isEmpty, staticRows.count <= 4096 else {
                throw invalid("The selected SA-MP files have no supported static model inventory.")
            }
            let matches = try collision.collisionMatches(
                for: Set(staticRows.values.map { $0.modelName.lowercased() }), cancellation: cancellation,
                laterRecordWinsWithinCollection: true)
            definitions = staticRows
            self.parents = parents
            self.models = models
            collisions = matches.records
            ambiguous = matches.ambiguous
            self.localPairs = localPairs
            self.folder = folder
        }

        func prepare(_ id: Int, retailDictionary: ((String) throws -> Data?)? = nil,
                     cancellation: NativeISOExtraction.Cancellation? = nil) throws -> Asset? {
            guard let row = definitions[id] else { return nil }
            if !localPairs.contains(id), retailDictionary == nil, try retail.get() == nil { return nil }
            let name = row.modelName.lowercased()
            guard !ambiguous.contains(name) else { throw invalid("Ambiguous SA-MP collision for \(name).") }
            var visited = Set([row.textureName.lowercased()]), ancestors: [String] = []
            var next = parents[row.textureName.lowercased()]
            while let parent = next {
                guard visited.insert(parent).inserted, ancestors.count < 31 else {
                    throw invalid("Invalid SA-MP texture dictionary ancestry.")
                }
                ancestors.append(parent)
                next = parents[parent]
            }
            let asset = try models.prepare(modelName: name, textureName: row.textureName, parentTextureNames: ancestors,
                                           supplementalTexture: { name in
                if let data = try retailDictionary?(name) { return data }
                return try self.retail.get()?.dictionary(named: name)
            }, cancellation: cancellation)
            let authored: [NativeRenderWareCollision.Model]
            if let record = collisions[name] {
                authored = try NativeRenderWareCollision.decode(record.load())
                guard authored.count == 1, authored.first?.name?.lowercased() == name else {
                    throw invalid("The SA-MP collision identity differs from its IDE model.")
                }
            } else {
                authored = try NativeRenderWareCollision.embedded(inDFF: asset.dff).flatMap(\.models)
                guard authored.allSatisfy({ $0.name == nil || $0.name?.lowercased() == name }) else {
                    throw invalid("The SA-MP embedded collision identity differs from its IDE model.")
                }
            }
            return Asset(plan: asset.plan, collisions: authored)
        }

        fileprivate func verifyExample(cancellation: NativeISOExtraction.Cancellation) throws {
            for id in localPairs.sorted().prefix(64) {
                try check(cancellation)
                if let asset = try? prepare(id, cancellation: cancellation), !asset.plan.draws.isEmpty { return }
            }
            throw invalid("The SA-MP add-on could not prepare a static model with its original materials.")
        }

        fileprivate func importRetailTextures(from source: URL, cancellation: NativeISOExtraction.Cancellation,
                                              progress: (Int, String) -> Void) throws -> Int {
            let needed = Set(definitions.values.map { $0.textureName.lowercased() } + Array(parents.values))
            let missing = try needed.filter { try !models.containsSourceDictionary($0) }
            return try NativeSAMPRetailTexturePack.install(from: source, into: folder,
                expecting: Set(missing.map { $0 + ".txd" }), cancellation: cancellation, progress: progress)
        }
    }

    private static let activeName = "active.json"
    private static let bufferSize = 1024 * 1024
    static var root: URL { NativeResourceProfile.current.root(.samp) }
    static var hasSavedAddOn: Bool {
        FileManager.default.fileExists(atPath: root.appendingPathComponent(activeName).path)
    }

    static func installRetailTextures(from source: URL, into root: URL, cancellation: NativeISOExtraction.Cancellation,
                                      progress: (Int, String) -> Void) throws -> Int {
        guard let library = try open(in: root, cancellation: cancellation) else {
            throw invalid("Install the SA-MP add-on before importing its retail textures.")
        }
        return try library.importRetailTextures(from: source, cancellation: cancellation, progress: progress)
    }

    static func install(from selected: URL, into root: URL, cancellation: NativeISOExtraction.Cancellation,
                        progress: (Int, String) -> Void) throws -> Int {
        let files = FileManager.default
        try files.createDirectory(at: root, withIntermediateDirectories: true)
        try requireDirectory(root)
        var privateRoot = root
        var backup = URLResourceValues()
        backup.isExcludedFromBackup = true
        try? privateRoot.setResourceValues(backup)

        let id = UUID(), stage = root.appendingPathComponent(id.uuidString, isDirectory: true)
        try files.createDirectory(at: stage, withIntermediateDirectories: false)
        var committed = false
        defer { if !committed { try? files.removeItem(at: stage) } }
        let identities = try NativeISOExtraction.withCoordinatedRead(of: selected) { folder in
            try requireDirectory(folder)
            let contents = try files.contentsOfDirectory(atPath: folder.path)
            let names = Dictionary(grouping: contents, by: { $0.lowercased() })
            return try Member.allCases.enumerated().map { index, member in
                guard let matches = names[member.rawValue], matches.count == 1, let name = matches.first else {
                    throw invalid("Select a folder containing exactly one \(member.rawValue.uppercased()).")
                }
                progress(index, member.rawValue.uppercased())
                return try checkFile(folder.appendingPathComponent(name), member: member,
                                     copyTo: stage.appendingPathComponent(member.rawValue), cancellation: cancellation)
            }
        }
        progress(3, "Checking model, texture and collision data")
        let library = try Library(folder: stage, cancellation: cancellation)
        try library.verifyExample(cancellation: cancellation)
        try check(cancellation)
        if let current = try? receipt(in: root), current.files == identities,
           let saved = try? open(in: root, cancellation: cancellation) {
            try check(cancellation)
            return saved.completePairs
        }
        let receipt = Receipt(version: 1, generation: id, files: identities)
        try JSONEncoder().encode(receipt).write(to: root.appendingPathComponent(activeName), options: .atomic)
        committed = true
        return library.completePairs
    }

    static func open(in root: URL, cancellation: NativeISOExtraction.Cancellation? = nil) throws -> Library? {
        let active = root.appendingPathComponent(activeName)
        guard FileManager.default.fileExists(atPath: active.path) else { return nil }
        try requireDirectory(root)
        let receipt = try receipt(in: root)
        let generation = root.appendingPathComponent(receipt.generation.uuidString, isDirectory: true)
        try requireDirectory(generation)
        for item in receipt.files {
            let actual = try checkFile(generation.appendingPathComponent(item.member.rawValue), member: item.member,
                                       copyTo: nil, cancellation: cancellation)
            guard actual == item else { throw invalid("Saved \(item.member.rawValue.uppercased()) failed verification.") }
        }
        return try Library(folder: generation, cancellation: cancellation)
    }

    private static func receipt(in root: URL) throws -> Receipt {
        let file = try readOnly(root.appendingPathComponent(activeName))
        defer { try? file.close() }
        let stamp = try NativeRawResourceFileStamp.read(file.fileDescriptor)
        guard (1...4096).contains(stamp.size) else { throw invalid("Invalid SA-MP add-on receipt size.") }
        let data = try file.readToEnd() ?? Data()
        guard data.count == stamp.size, try NativeRawResourceFileStamp.read(file.fileDescriptor) == stamp else {
            throw invalid("The SA-MP add-on receipt changed.")
        }
        let result = try JSONDecoder().decode(Receipt.self, from: data)
        guard result.version == 1, result.files.map(\.member) == Member.allCases else {
            throw invalid("Invalid SA-MP add-on receipt.")
        }
        return result
    }

    private static func checkFile(_ source: URL, member: Member, copyTo: URL?,
                                  cancellation: NativeISOExtraction.Cancellation?) throws -> FileIdentity {
        let file = try readOnly(source)
        defer { try? file.close() }
        let stamp = try NativeRawResourceFileStamp.read(file.fileDescriptor)
        guard (1...member.budget).contains(stamp.size) else {
            throw invalid("The selected \(member.rawValue.uppercased()) exceeds its byte limit.")
        }
        var destination: FileHandle?
        defer { try? destination?.close() }
        if let copyTo {
            guard FileManager.default.createFile(atPath: copyTo.path, contents: nil) else {
                throw invalid("Could not create private add-on storage.")
            }
            destination = try FileHandle(forWritingTo: copyTo)
        }
        var digest = SHA256(), remaining = stamp.size
        while remaining > 0 {
            try check(cancellation)
            guard let data = try file.read(upToCount: min(bufferSize, Int(remaining))), !data.isEmpty else {
                throw invalid("The selected SA-MP file was truncated.")
            }
            digest.update(data: data)
            try destination?.write(contentsOf: data)
            remaining -= Int64(data.count)
        }
        try destination?.synchronize()
        guard try NativeRawResourceFileStamp.read(file.fileDescriptor) == stamp else {
            throw invalid("A selected SA-MP file changed while reading it.")
        }
        return FileIdentity(member: member, bytes: stamp.size,
                            sha256: digest.finalize().map { String(format: "%02x", $0) }.joined())
    }

    private static func readOnly(_ url: URL) throws -> FileHandle {
        let descriptor = Darwin.open(url.path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)
        guard descriptor >= 0 else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
        return FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
    }

    private static func requireDirectory(_ url: URL) throws {
        let info = try url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard info.isDirectory == true, info.isSymbolicLink != true else { throw invalid("Select a local SA-MP folder.") }
    }

    private static func check(_ cancellation: NativeISOExtraction.Cancellation?) throws {
        if cancellation?.isCancelled == true { throw NativeISOExtraction.Failure.cancelled }
    }

    private static func invalid(_ reason: String) -> NativeISOExtraction.Failure { .invalid(reason) }
}
