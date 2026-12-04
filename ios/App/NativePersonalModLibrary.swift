// SPDX-License-Identifier: AGPL-3.0-only
import CryptoKit
import Foundation

/// A separate, local library for personal model packages. Call on the same
/// serial worker. A package becomes visible only after its catalogue is saved.
final class NativePersonalModLibrary {
    struct Member: Codable {
        let byteCount: Int
        let sha256: Data
    }

    struct Pair: Codable {
        let id: UUID
        let path: String
        let model, dictionary: Member

        var targetName: String { NativePersonalModLibrary.basename(path) }
    }

    struct TextureOverride: Codable {
        let id: UUID
        let path: String
        let dictionary: Member

        var targetName: String { NativePersonalModLibrary.basename(path) }
    }

    struct Package: Codable {
        let id: UUID
        let generation: UUID
        let name: String
        let pairs: [Pair]
        let skippedFiles: Int
        // Existing catalogues predate standalone dictionaries.
        fileprivate var textureOverrides: [TextureOverride]? = nil
        var dictionaries: [TextureOverride] { textureOverrides ?? [] }
        var byteCount: Int {
            pairs.reduce(0) { $0 + $1.model.byteCount + $1.dictionary.byteCount }
                + dictionaries.reduce(0) { $0 + $1.dictionary.byteCount }
        }
    }

    struct OfflineProfile: Codable, Equatable {
        var priority: [UUID] = []
        var safeMode = false
    }

    struct ModelSource {
        fileprivate let folder: URL
        fileprivate let pair: Pair

        func plan() throws -> NativeRenderWareModel.Plan {
            try NativePersonalModLibrary.readModel(pair, in: folder)
        }
    }

    /// One immutable selection per world session. Inactive and ambiguous
    /// entries never reach the world renderer.
    struct TextureSource {
        fileprivate let folder: URL
        fileprivate let resource: TextureOverride
        var id: UUID { resource.id }

        func textures() throws -> [String: NativeRenderWareTXD.Texture] {
            try NativePersonalModLibrary.checkFolder(folder)
            let data = try NativePersonalModLibrary.readMember(resource.dictionary,
                at: NativePersonalModLibrary.memberURL(resource.id, "txd", in: folder))
            return try NativePersonalModLibrary.readTextures(data)
        }
    }

    struct OfflineResources {
        private let models: [String: ModelSource]
        private let textures: [String: TextureSource]
        let conflicts: Set<String>

        static let empty = OfflineResources(models: [:], textures: [:], conflicts: [])

        fileprivate init(models: [String: ModelSource], textures: [String: TextureSource], conflicts: Set<String>) {
            self.models = models
            self.textures = textures
            self.conflicts = conflicts
        }

        func source(named name: String) -> ModelSource? { models[name.lowercased()] }
        func textureSource(for path: String) -> TextureSource? { textures[NativePersonalModLibrary.basename(path)] }
        var hasModels: Bool { !models.isEmpty }
        var hasTextures: Bool { !textures.isEmpty }
    }

    enum Failure: LocalizedError {
        case noPairs, missingPackage, damaged, libraryLimit, incompatible(String, String), cancelled

        var errorDescription: String? {
            switch self {
            case .noPairs: return "Include a TXD, or a static DFF with its same-named TXD in the same folder."
            case .missingPackage: return "That package is no longer installed."
            case .damaged: return "The mod library could not verify an installed file or its catalogue."
            case .libraryLimit: return "This import exceeds the mod library’s package or storage limit."
            case .incompatible(let path, let reason): return "\(path): \(reason)"
            case .cancelled: return "Import cancelled."
            }
        }
    }

    private struct Catalogue: Codable {
        let version: Int
        var packages: [Package]
        var offline: OfflineProfile? = nil
    }

    private static let maximumPackages = 32
    private static let maximumPairs = 128
    private static let maximumLibraryBytes = 512 * 1024 * 1024
    private let root: URL
    private let files = FileManager.default
    private var recovered = false
    private var catalogueURL: URL { root.appendingPathComponent("catalogue.json") }

    init(root: URL) { self.root = root }

    func packages() throws -> [Package] {
        try prepare()
        return try readCatalogue().packages
    }

    func setOfflineEnabled(_ enabled: Bool, for id: UUID) throws {
        var catalogue = try readCatalogue()
        guard catalogue.packages.contains(where: { $0.id == id }) else { throw Failure.missingPackage }
        var profile = catalogue.offline ?? .init()
        if enabled {
            if !profile.priority.contains(id) { profile.priority.append(id) }
        } else {
            profile.priority.removeAll { $0 == id }
        }
        catalogue.offline = profile
        try write(catalogue)
    }

    func moveToHighestOfflinePriority(_ id: UUID) throws {
        var catalogue = try readCatalogue()
        guard var profile = catalogue.offline, let old = profile.priority.firstIndex(of: id) else {
            throw Failure.missingPackage
        }
        profile.priority.remove(at: old)
        profile.priority.insert(id, at: 0)
        catalogue.offline = profile
        try write(catalogue)
    }

    func setOfflineSafeMode(_ enabled: Bool) throws {
        try prepare()
        var catalogue = try readCatalogue()
        var profile = catalogue.offline ?? .init()
        profile.safeMode = enabled
        catalogue.offline = profile
        try write(catalogue)
    }

    func offlineResources() throws -> OfflineResources {
        try offlineResources(in: readCatalogue())
    }

    struct Overview {
        let packages: [Package]
        let offline: OfflineProfile
        let conflicts: Set<String>
    }

    func overview() throws -> Overview {
        try prepare()
        let catalogue = try readCatalogue()
        return Overview(packages: catalogue.packages, offline: catalogue.offline ?? .init(), conflicts: offlineResources(in: catalogue).conflicts)
    }

    private func offlineResources(in catalogue: Catalogue) -> OfflineResources {
        guard let profile = catalogue.offline, !profile.safeMode else { return .empty }
        let packages = Dictionary(uniqueKeysWithValues: catalogue.packages.map { ($0.id, $0) })
        var models: [String: ModelSource] = [:]
        var textures: [String: TextureSource] = [:]
        var conflicts: Set<String> = []
        for id in profile.priority {
            guard let package = packages[id] else { continue }
            for (name, pairs) in Dictionary(grouping: package.pairs, by: \.targetName) where !name.isEmpty {
                guard pairs.count == 1, models[name] == nil else {
                    conflicts.insert(name)
                    continue
                }
                models[name] = ModelSource(folder: folder(package.generation), pair: pairs[0])
            }
            for (name, dictionaries) in Dictionary(grouping: package.dictionaries, by: \.targetName) {
                guard dictionaries.count == 1, textures[name] == nil else {
                    conflicts.insert(name + ".txd")
                    continue
                }
                textures[name] = TextureSource(folder: folder(package.generation), resource: dictionaries[0])
            }
        }
        return OfflineResources(models: models, textures: textures, conflicts: conflicts)
    }

    @discardableResult
    func install(_ source: URL, replacing id: UUID? = nil,
                 isCancelled: () -> Bool = { false }, progress: (Int, Int) -> Void = { _, _ in }) throws -> Package {
        try prepare()
        var catalogue = try readCatalogue()
        let oldIndex = id.flatMap { wanted in catalogue.packages.firstIndex { $0.id == wanted } }
        if id != nil && oldIndex == nil { throw Failure.missingPackage }
        if oldIndex == nil && catalogue.packages.count >= Self.maximumPackages { throw Failure.libraryLimit }
        let old = oldIndex.map { catalogue.packages[$0] }

        let zip = try NativeModZIP(url: source)
        let candidates = zip.entries.filter { !$0.isDirectory && !$0.path.hasPrefix("__macosx/") }
        let entries = Dictionary(uniqueKeysWithValues: candidates.map { ($0.path, $0) })
        let models = candidates.filter { $0.path.hasSuffix(".dff") }.sorted { $0.path < $1.path }
        let pairs = models.compactMap { model -> (NativeModZIP.Entry, NativeModZIP.Entry)? in
            guard let dictionary = entries[String(model.path.dropLast(4)) + ".txd"] else { return nil }
            return (model, dictionary)
        }
        let pairedTXDs = Set(pairs.map { $0.1.path })
        let dictionaries = candidates.filter {
            $0.path.hasSuffix(".txd") && !Self.basename($0.path).isEmpty && !pairedTXDs.contains($0.path)
        }
            .sorted { $0.path < $1.path }
        let resourceCount = pairs.count + dictionaries.count
        guard resourceCount > 0 else { throw Failure.noPairs }
        guard resourceCount <= Self.maximumPairs else { throw Failure.libraryLimit }
        let total = pairs.reduce(0) { $0 + $1.0.size + $1.1.size } + dictionaries.reduce(0) { $0 + $1.size }
        let remaining = Self.maximumLibraryBytes - catalogue.packages.reduce(0) { $0 + $1.byteCount } + (old?.byteCount ?? 0)
        guard total <= remaining else { throw Failure.libraryLimit }

        let generation = UUID()
        let folder = self.folder(generation)
        try files.createDirectory(at: folder, withIntermediateDirectories: false)
        var saved = false
        defer { if !saved { try? files.removeItem(at: folder) } }
        var records: [Pair] = []
        progress(0, resourceCount)
        for (index, pair) in pairs.enumerated() {
            if isCancelled() { throw Failure.cancelled }
            let model = try zip.contents(of: pair.0)
            let dictionary = try zip.contents(of: pair.1)
            do { _ = try Self.prepareModel(model, dictionary) }
            catch { throw Failure.incompatible(pair.0.path, String(describing: error)) }
            let pairID = UUID()
            let record = Pair(id: pairID, path: pair.0.path, model: Self.record(model), dictionary: Self.record(dictionary))
            try model.write(to: Self.memberURL(pairID, "dff", in: folder), options: .withoutOverwriting)
            try dictionary.write(to: Self.memberURL(pairID, "txd", in: folder), options: .withoutOverwriting)
            records.append(record)
            progress(index + 1, resourceCount)
        }
        var textureRecords: [TextureOverride] = []
        for (index, entry) in dictionaries.enumerated() {
            if isCancelled() { throw Failure.cancelled }
            let data = try zip.contents(of: entry)
            do { _ = try Self.readTextures(data) }
            catch { throw Failure.incompatible(entry.path, error.localizedDescription) }
            let resource = TextureOverride(id: UUID(), path: entry.path, dictionary: Self.record(data))
            try data.write(to: Self.memberURL(resource.id, "txd", in: folder), options: .withoutOverwriting)
            textureRecords.append(resource)
            progress(pairs.count + index + 1, resourceCount)
        }
        if isCancelled() { throw Failure.cancelled }
        let name = String(source.deletingPathExtension().lastPathComponent.prefix(160))
        let package = Package(id: id ?? UUID(), generation: generation, name: name, pairs: records,
                              skippedFiles: candidates.count - pairs.count * 2 - dictionaries.count,
                              textureOverrides: textureRecords.isEmpty ? nil : textureRecords)
        if let oldIndex { catalogue.packages[oldIndex] = package }
        else { catalogue.packages.append(package) }
        try write(catalogue)
        saved = true
        if let old { try? files.removeItem(at: self.folder(old.generation)) }
        return package
    }

    func remove(_ id: UUID) throws {
        var catalogue = try readCatalogue()
        guard let index = catalogue.packages.firstIndex(where: { $0.id == id }) else { throw Failure.missingPackage }
        let package = catalogue.packages.remove(at: index)
        catalogue.offline?.priority.removeAll { $0 == id }
        try write(catalogue)
        try? files.removeItem(at: folder(package.generation))
    }

    func model(package id: UUID, pair pairID: UUID) throws -> NativeRenderWareModel.Plan {
        guard let package = try readCatalogue().packages.first(where: { $0.id == id }),
              let pair = package.pairs.first(where: { $0.id == pairID }) else { throw Failure.missingPackage }
        return try Self.readModel(pair, in: folder(package.generation))
    }

    private static func readModel(_ pair: Pair, in folder: URL) throws -> NativeRenderWareModel.Plan {
        try checkFolder(folder)
        let model = try readMember(pair.model, at: memberURL(pair.id, "dff", in: folder))
        let dictionary = try readMember(pair.dictionary, at: memberURL(pair.id, "txd", in: folder))
        return try Self.prepareModel(model, dictionary)
    }

    private static func readTextures(_ bytes: Data) throws -> [String: NativeRenderWareTXD.Texture] {
        var limits = NativeRenderWareTXD.Limits.default
        limits.maximumDecodedBytes = 32 * 1024 * 1024
        let dictionary = try NativeRenderWareTXD.decode(bytes, limits: limits)
        guard !dictionary.textures.isEmpty, dictionary.textures.allSatisfy({ $0.mipLevels.first?.rgba8 != nil }) else {
            throw NativeRenderWareModel.Failure.unsupported("the texture dictionary requires textures that cannot be loaded")
        }
        return Dictionary(uniqueKeysWithValues: dictionary.textures.map { ($0.lookupName, $0) })
    }

    private static func checkFolder(_ folder: URL) throws {
        let values = try folder.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard values.isDirectory == true, values.isSymbolicLink != true else { throw Failure.damaged }
    }

    private static func basename(_ path: String) -> String {
        String((path.split(separator: "/").last ?? "").dropLast(4)).lowercased()
    }

    private static func prepareModel(_ model: Data, _ dictionary: Data) throws -> NativeRenderWareModel.Plan {
        var modelLimits = NativeRenderWareModel.Limits()
        modelLimits.meshBytes = 32 * 1024 * 1024
        modelLimits.textureBytes = 64 * 1024 * 1024
        var textureLimits = NativeRenderWareTXD.Limits.default
        textureLimits.maximumDecodedBytes = modelLimits.textureBytes
        var sourceLimits = NativeRenderWareDFF.Limits()
        sourceLimits.totalVertices = 250_000
        sourceLimits.totalTriangles = 500_000
        sourceLimits.morphTargets = 1
        let decoded = try NativeRenderWareDFF.decode(model, limits: sourceLimits)
        let textures = try NativeRenderWareTXD.decode(dictionary, limits: textureLimits)
        let plan = try NativeRenderWareModel.prepare(dff: decoded, txd: textures, limits: modelLimits)
        guard !plan.draws.isEmpty, !plan.textures.isEmpty, !plan.diagnostics.contains(where: {
            if case .omittedMipTail = $0 { return false }
            return true
        }) else { throw NativeRenderWareModel.Failure.unsupported("the model requires textures or geometry that cannot be loaded") }
        _ = try NativeRenderWareModel.Bounds(plan: plan)
        return plan
    }

    private static func record(_ bytes: Data) -> Member {
        .init(byteCount: bytes.count, sha256: Data(SHA256.hash(data: bytes)))
    }

    private static func readMember(_ member: Member, at url: URL) throws -> Data {
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard values.isRegularFile == true, values.isSymbolicLink != true, values.fileSize == member.byteCount else {
            throw Failure.damaged
        }
        let bytes = try Data(contentsOf: url)
        guard bytes.count == member.byteCount, Self.record(bytes).sha256 == member.sha256 else { throw Failure.damaged }
        return bytes
    }

    private func folder(_ id: UUID) -> URL { root.appendingPathComponent(id.uuidString, isDirectory: true) }

    private static func memberURL(_ id: UUID, _ suffix: String, in folder: URL) -> URL {
        folder.appendingPathComponent(id.uuidString).appendingPathExtension(suffix)
    }

    private func prepare() throws {
        try files.createDirectory(at: root, withIntermediateDirectories: true)
        let values = try root.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard values.isDirectory == true, values.isSymbolicLink != true else { throw Failure.damaged }
        guard !recovered else { return }
        let referenced = Set(try readCatalogue().packages.map(\.generation))
        let children = try files.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        for child in children {
            guard let id = UUID(uuidString: child.lastPathComponent), child.lastPathComponent == id.uuidString,
                  !referenced.contains(id) else { continue }
            let childValues = try child.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            if childValues.isDirectory == true && childValues.isSymbolicLink != true { try files.removeItem(at: child) }
        }
        recovered = true
    }

    private func readCatalogue() throws -> Catalogue {
        guard files.fileExists(atPath: catalogueURL.path) else { return .init(version: 1, packages: []) }
        let values = try catalogueURL.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard values.isRegularFile == true, values.isSymbolicLink != true, (1...8 * 1024 * 1024).contains(values.fileSize ?? 0) else {
            throw Failure.damaged
        }
        let catalogue = try JSONDecoder().decode(Catalogue.self, from: Data(contentsOf: catalogueURL))
        guard catalogue.version == 1, catalogue.packages.count <= Self.maximumPackages,
              Set(catalogue.packages.map(\.id)).count == catalogue.packages.count,
              Set(catalogue.packages.map(\.generation)).count == catalogue.packages.count else { throw Failure.damaged }
        if let offline = catalogue.offline {
            let priority = Set(offline.priority)
            guard priority.count == offline.priority.count,
                  priority.isSubset(of: Set(catalogue.packages.map(\.id))) else { throw Failure.damaged }
        }
        for package in catalogue.packages {
            let ids = package.pairs.map(\.id) + package.dictionaries.map(\.id)
            let paths = package.pairs.map(\.path) + package.dictionaries.map(\.path)
            guard (1...Self.maximumPairs).contains(ids.count), package.name.count <= 160,
                  (0...4096).contains(package.skippedFiles),
                  Set(ids).count == ids.count, Set(paths).count == paths.count,
                  paths.allSatisfy({ $0.utf8.count <= 4096 }),
                  package.pairs.allSatisfy({ $0.path.hasSuffix(".dff") }),
                  package.dictionaries.allSatisfy({ $0.path.hasSuffix(".txd") && !$0.targetName.isEmpty }) else { throw Failure.damaged }
            let members = package.pairs.flatMap { [$0.model, $0.dictionary] } + package.dictionaries.map(\.dictionary)
            guard members.allSatisfy({ (1...NativeModZIP.maximumMemberSize).contains($0.byteCount) && $0.sha256.count == 32 })
            else { throw Failure.damaged }
        }
        guard catalogue.packages.reduce(0, { $0 + $1.byteCount }) <= Self.maximumLibraryBytes else { throw Failure.damaged }
        return catalogue
    }

    private func write(_ catalogue: Catalogue) throws {
        try JSONEncoder().encode(catalogue).write(to: catalogueURL, options: .atomic)
    }
}
