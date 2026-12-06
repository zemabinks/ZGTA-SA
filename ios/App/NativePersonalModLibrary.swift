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

    struct VehicleModel: Codable {
        let id: UUID
        let path: String
        let model: Member
        let dictionary: Member?

        var targetName: String { NativePersonalModLibrary.basename(path) }
    }

    struct TextureOverride: Codable {
        let id: UUID
        let path: String
        let dictionary: Member

        var targetName: String { NativePersonalModLibrary.basename(path) }
    }

    struct CollisionArchive: Codable {
        let id: UUID
        let path: String
        let member: Member
        let models: [String]
    }

    struct HandlingFile: Codable {
        let id: UUID
        let path: String
        let member: Member
        let identifiers: [String]
    }

    struct AnimationFile: Codable {
        let id: UUID
        let path: String
        let member: Member
        let clips: [String]
        var group: String { NativePersonalModLibrary.basename(path) }
    }

    struct Package: Codable {
        let id: UUID
        let generation: UUID
        let name: String
        let pairs: [Pair]
        let skippedFiles: Int
        // Existing catalogues predate standalone dictionaries.
        fileprivate var textureOverrides: [TextureOverride]? = nil
        fileprivate var collisionArchives: [CollisionArchive]? = nil
        fileprivate var vehicleModels: [VehicleModel]? = nil
        fileprivate var handlingFiles: [HandlingFile]? = nil
        fileprivate var pedestrianModels: [Pair]? = nil
        fileprivate var animationFiles: [AnimationFile]? = nil
        var dictionaries: [TextureOverride] { textureOverrides ?? [] }
        var collisionFiles: [CollisionArchive] { collisionArchives ?? [] }
        var vehicles: [VehicleModel] { vehicleModels ?? [] }
        var handling: [HandlingFile] { handlingFiles ?? [] }
        var pedestrians: [Pair] { pedestrianModels ?? [] }
        var animations: [AnimationFile] { animationFiles ?? [] }
        var byteCount: Int {
            let pairBytes = (pairs + pedestrians).reduce(0) { $0 + $1.model.byteCount + $1.dictionary.byteCount }
            let vehicleBytes = vehicles.reduce(0) { $0 + $1.model.byteCount + ($1.dictionary?.byteCount ?? 0) }
            let standalone = dictionaries.map(\.dictionary) + collisionFiles.map(\.member)
                + handling.map(\.member) + animations.map(\.member)
            return pairBytes + vehicleBytes + standalone.reduce(0) { $0 + $1.byteCount }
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
            let (model, dictionary) = try contents()
            return try NativePersonalModLibrary.prepareModel(model, dictionary)
        }

        func pedestrianPlan() throws -> NativeRenderWarePedModel.Plan {
            let (model, dictionary) = try contents()
            return try NativePersonalModLibrary.preparePedestrian(model, dictionary)
        }

        func weaponPlans(budget: Int) throws -> (body: NativeRenderWareModel.Plan, flash: NativeRenderWareModel.Plan?, cost: Int) {
            let limit = min(budget / 2, 4 << 20)
            guard limit > 0 else { throw NativeRenderWareModel.Failure.limit("weapon working set") }
            let (model, dictionary) = try contents()
            var textureLimits = NativeRenderWareTXD.Limits.default
            textureLimits.maximumDecodedBytes = limit
            let textures = try NativeRenderWareTXD.decode(dictionary, limits: textureLimits)
            var limits = NativeRenderWareModel.Limits()
            limits.meshBytes = limit
            limits.textureBytes = limit
            let body = try NativeRenderWareModel.prepare(dff: model.weaponClump(flash: false), txd: textures, limits: limits)
            let flashClump = try model.weaponClump(flash: true)
            let flash = try flashClump.atomics.isEmpty ? nil : NativeRenderWareModel.prepare(dff: flashClump, txd: textures, limits: limits)
            guard body.isComplete, flash?.isComplete != false else {
                throw NativeRenderWareModel.Failure.unsupported("weapon model requires missing geometry or textures")
            }
            let cost = 2 * (body.meshByteCount + body.textureByteCount + (flash?.meshByteCount ?? 0) + (flash?.textureByteCount ?? 0))
            guard cost <= limit * 2 else { throw NativeRenderWareModel.Failure.limit("weapon working set") }
            return (body, flash, cost)
        }

        private func contents() throws -> (NativeRenderWareDFF, Data) {
            try NativePersonalModLibrary.checkFolder(folder)
            let model = try NativePersonalModLibrary.readMember(pair.model,
                at: NativePersonalModLibrary.memberURL(pair.id, "dff", in: folder))
            let dictionary = try NativePersonalModLibrary.readMember(pair.dictionary,
                at: NativePersonalModLibrary.memberURL(pair.id, "txd", in: folder))
            return (try NativePersonalModLibrary.decodeModel(model), dictionary)
        }
    }

    struct VehicleSource {
        fileprivate let folder: URL
        fileprivate let resource: VehicleModel

        func contents() throws -> (model: Data, dictionary: Data?) {
            try NativePersonalModLibrary.checkFolder(folder)
            let model = try NativePersonalModLibrary.readMember(resource.model,
                at: NativePersonalModLibrary.memberURL(resource.id, "dff", in: folder))
            let dictionary = try resource.dictionary.map {
                try NativePersonalModLibrary.readMember($0, at: NativePersonalModLibrary.memberURL(resource.id, "txd", in: folder))
            }
            return (model, dictionary)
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

    struct CollisionSource {
        fileprivate let folder: URL
        fileprivate let archive: CollisionArchive
        fileprivate let priority: Int

        private func models() throws -> [String: NativeRenderWareCollision.Model] {
            try NativePersonalModLibrary.checkFolder(folder)
            let bytes = try NativePersonalModLibrary.readMember(archive.member,
                at: NativePersonalModLibrary.memberURL(archive.id, "col", in: folder))
            let models = try NativePersonalModLibrary.readCollision(bytes)
            guard Set(models.keys) == Set(archive.models) else { throw Failure.damaged }
            return models
        }

        fileprivate func admittedModels(_ selected: [String],
                                         occurrences: [String: Int], budget: inout Int)
            -> [String: NativeRenderWareCollision.Model] {
            guard let decoded = try? models() else { return [:] }
            var admitted: [String: NativeRenderWareCollision.Model] = [:]
            for name in selected.sorted() {
                guard let model = decoded[name], let count = occurrences[name] else { continue }
                let unitCost = max(1, model.boxes.count + model.spheres.count + model.mesh.vertices.count + model.mesh.faces.count)
                guard count > 0, count <= budget / unitCost else { continue }
                let cost = count * unitCost
                budget -= cost
                admitted[name] = model
            }
            return admitted
        }
    }

    fileprivate struct HandlingSource {
        let folder: URL
        let file: HandlingFile

        func rows() throws -> [String: NativeOriginalVehicleHandling] {
            try NativePersonalModLibrary.checkFolder(folder)
            let bytes = try NativePersonalModLibrary.readMember(file.member,
                at: NativePersonalModLibrary.memberURL(file.id, "cfg", in: folder))
            let rows = try NativeOriginalVehicleHandling.personalBaseRows(bytes)
            guard Set(rows.keys) == Set(file.identifiers) else { throw Failure.damaged }
            return rows
        }
    }

    fileprivate struct AnimationSource {
        fileprivate let folder: URL
        fileprivate let file: AnimationFile
        let clips: Set<String>
        var group: String { file.group }

        func convert(selecting names: Set<String>, budget: Int,
                     cancellation: NativeISOExtraction.Cancellation?) throws -> Data {
            try NativePersonalModLibrary.checkFolder(folder)
            let bytes = try NativePersonalModLibrary.readMember(file.member,
                at: NativePersonalModLibrary.memberURL(file.id, "ifp", in: folder))
            return try NativeIFPAnimation.personalBlock(bytes, group: group, selecting: names,
                maximumConvertedBytes: budget, cancellation: cancellation).clp1
        }
    }

    struct OfflineResources {
        private let models: [String: ModelSource]
        private let textures: [String: TextureSource]
        private let collision: [String: CollisionSource]
        private let vehicles: [String: VehicleSource]
        private let pedestrians: [String: ModelSource]
        private let handling: [String: HandlingSource]
        private let animations: [AnimationSource]
        let conflicts: Set<String>

        static let empty = OfflineResources(models: [:], textures: [:], collision: [:], vehicles: [:],
                                            pedestrians: [:], handling: [:], animations: [], conflicts: [])

        fileprivate init(models: [String: ModelSource], textures: [String: TextureSource],
                         collision: [String: CollisionSource], vehicles: [String: VehicleSource],
                         pedestrians: [String: ModelSource],
                         handling: [String: HandlingSource], animations: [AnimationSource], conflicts: Set<String>) {
            self.models = models
            self.textures = textures
            self.collision = collision
            self.vehicles = vehicles
            self.pedestrians = pedestrians
            self.handling = handling
            self.animations = animations
            self.conflicts = conflicts
        }

        func source(named name: String) -> ModelSource? { models[name.lowercased()] }
        func vehicleSource(named name: String) -> VehicleSource? { vehicles[name.lowercased()] }
        func pedestrianSource(named name: String) -> ModelSource? { pedestrians[name.lowercased()] }
        func textureSource(for path: String) -> TextureSource? { textures[NativePersonalModLibrary.basename(path)] }
        var hasModels: Bool { !models.isEmpty }
        var hasTextures: Bool { !textures.isEmpty }
        var hasCollision: Bool { !collision.isEmpty }

        func vehicleHandlingRows() -> [String: NativeOriginalVehicleHandling] {
            var result: [String: NativeOriginalVehicleHandling] = [:]
            for entries in Dictionary(grouping: handling, by: { $0.value.file.id }).values {
                guard let source = entries.first?.value, let rows = try? source.rows() else { continue }
                for entry in entries { result[entry.key] = rows[entry.key] }
            }
            return result
        }

        func animationLibrary(over base: NativeSkeletalAnimationLibrary,
                              cancellation: NativeISOExtraction.Cancellation? = nil) throws -> NativeSkeletalAnimationLibrary {
            guard !animations.isEmpty else { return base }
            let installed = Set(base.clipNames)
            var budget = NativeIFPAnimation.personalByteLimit
            var libraries: [NativeSkeletalAnimationLibrary] = []
            for source in animations {
                try cancellation?.check()
                let names = source.clips.filter { installed.contains(source.group + "/" + $0) }
                guard !names.isEmpty,
                      let data = try? source.convert(selecting: names, budget: budget, cancellation: cancellation),
                      let library = NativeSkeletalAnimationLibrary(data: data, requiresPedestrianRoot: false) else { continue }
                libraries.append(library)
                budget -= data.count
            }
            try cancellation?.check()
            return base.applyingCompatibleReplacements(libraries)
        }

        func collisionModels(occurrences: [String: Int]) -> [String: NativeRenderWareCollision.Model] {
            let selected = collision.filter { occurrences[$0.key] != nil }.sorted {
                ($0.value.priority, $0.key) < ($1.value.priority, $1.key)
            }
            let namesByArchive = Dictionary(grouping: selected, by: { $0.value.archive.id })
            var budget = 200_000
            var models: [String: NativeRenderWareCollision.Model] = [:]
            for entry in selected {
                guard budget > 0 else { break }
                let source = entry.value
                guard let group = namesByArchive[source.archive.id], group.first?.key == entry.key else { continue }
                let admitted = source.admittedModels(group.map(\.key), occurrences: occurrences, budget: &budget)
                models.merge(admitted) { first, _ in first }
            }
            return models
        }
    }

    enum Failure: LocalizedError {
        case noPairs, missingPackage, damaged, libraryLimit, incompatible(String, String), cancelled

        var errorDescription: String? {
            switch self {
            case .noPairs: return "Include a vehicle DFF, a DFF/TXD pair, a standalone TXD, a COL archive, a PC ANP3 IFP, or handling.cfg."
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
        var collision: [String: CollisionSource] = [:]
        var vehicles: [String: VehicleSource] = [:]
        var pedestrians: [String: ModelSource] = [:]
        var handling: [String: HandlingSource] = [:]
        var animations: [AnimationSource] = []
        var priorAnimationNames: Set<String> = []
        var conflicts: Set<String> = []
        for (priority, id) in profile.priority.enumerated() {
            guard let package = packages[id] else { continue }
            for (name, pairs) in Dictionary(grouping: package.pairs, by: \.targetName) where !name.isEmpty {
                guard pairs.count == 1, models[name] == nil else {
                    conflicts.insert(name)
                    continue
                }
                models[name] = ModelSource(folder: folder(package.generation), pair: pairs[0])
            }
            for (name, matches) in Dictionary(grouping: package.vehicles, by: \.targetName) {
                guard matches.count == 1, vehicles[name] == nil else {
                    conflicts.insert(name + ".dff")
                    continue
                }
                vehicles[name] = VehicleSource(folder: folder(package.generation), resource: matches[0])
            }
            for (name, pairs) in Dictionary(grouping: package.pedestrians, by: \.targetName) {
                guard pairs.count == 1, pedestrians[name] == nil else {
                    conflicts.insert(name + ".dff")
                    continue
                }
                pedestrians[name] = ModelSource(folder: folder(package.generation), pair: pairs[0])
            }
            for (name, dictionaries) in Dictionary(grouping: package.dictionaries, by: \.targetName) {
                guard dictionaries.count == 1, textures[name] == nil else {
                    conflicts.insert(name + ".txd")
                    continue
                }
                textures[name] = TextureSource(folder: folder(package.generation), resource: dictionaries[0])
            }
            let collisionEntries = package.collisionFiles.flatMap { file in file.models.map { (name: $0, file: file) } }
            for (name, files) in Dictionary(grouping: collisionEntries, by: \.name) {
                guard files.count == 1, collision[name] == nil else {
                    conflicts.insert(name + ".col")
                    continue
                }
                collision[name] = CollisionSource(folder: folder(package.generation), archive: files[0].file, priority: priority)
            }
            let handlingEntries = package.handling.flatMap { file in file.identifiers.map { (name: $0, file: file) } }
            for (name, files) in Dictionary(grouping: handlingEntries, by: \.name) {
                guard files.count == 1, handling[name] == nil else {
                    conflicts.insert("handling.cfg/" + name)
                    continue
                }
                handling[name] = HandlingSource(folder: folder(package.generation), file: files[0].file)
            }
            let names = package.animations.flatMap { file in file.clips.map { file.group + "/" + $0 } }
            let counts = Dictionary(grouping: names, by: { $0 }).mapValues(\.count)
            for file in package.animations {
                let selected = file.clips.filter { clip in
                    let name = file.group + "/" + clip
                    if priorAnimationNames.contains(name) || counts[name] != 1 { conflicts.insert(name + ".ifp") }
                    return counts[name] == 1
                }
                guard !selected.isEmpty else { continue }
                animations.append(AnimationSource(folder: folder(package.generation), file: file, clips: Set(selected)))
                priorAnimationNames.formUnion(selected.map { file.group + "/" + $0 })
            }
        }
        return OfflineResources(models: models, textures: textures, collision: collision, vehicles: vehicles,
                                pedestrians: pedestrians, handling: handling, animations: animations, conflicts: conflicts)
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
        let models = candidates.filter { $0.path.hasSuffix(".dff") && !Self.basename($0.path).isEmpty }.sorted { $0.path < $1.path }
        let clumps = models.map { model in
            (model: model, dictionary: entries[String(model.path.dropLast(4)) + ".txd"])
        }
        let pairedTXDs = Set(clumps.compactMap { $0.dictionary?.path })
        let dictionaries = candidates.filter {
            $0.path.hasSuffix(".txd") && !Self.basename($0.path).isEmpty && !pairedTXDs.contains($0.path)
        }
            .sorted { $0.path < $1.path }
        let collisionFiles = candidates.filter { $0.path.hasSuffix(".col") }.sorted { $0.path < $1.path }
        let handlingFiles = candidates.filter { $0.path.split(separator: "/").last == "handling.cfg" }.sorted { $0.path < $1.path }
        let animationFiles = candidates.filter { $0.path.hasSuffix(".ifp") }.sorted { $0.path < $1.path }
        let resourceCount = clumps.count + dictionaries.count + collisionFiles.count + handlingFiles.count + animationFiles.count
        guard resourceCount > 0 else { throw Failure.noPairs }
        guard resourceCount <= Self.maximumPairs else { throw Failure.libraryLimit }
        let total = clumps.reduce(0) { $0 + $1.model.size + ($1.dictionary?.size ?? 0) }
            + (dictionaries + collisionFiles + handlingFiles + animationFiles).reduce(0) { $0 + $1.size }
        let remaining = Self.maximumLibraryBytes - catalogue.packages.reduce(0) { $0 + $1.byteCount } + (old?.byteCount ?? 0)
        guard total <= remaining else { throw Failure.libraryLimit }

        let generation = UUID()
        let folder = self.folder(generation)
        try files.createDirectory(at: folder, withIntermediateDirectories: false)
        var saved = false
        defer { if !saved { try? files.removeItem(at: folder) } }
        var records: [Pair] = []
        var vehicleRecords: [VehicleModel] = []
        var pedestrianRecords: [Pair] = []
        progress(0, resourceCount)
        for (index, entry) in clumps.enumerated() {
            if isCancelled() { throw Failure.cancelled }
            let model = try zip.contents(of: entry.model)
            let dictionary = try entry.dictionary.map(zip.contents(of:))
            let id = UUID()
            let decoded: NativeRenderWareDFF
            do { decoded = try Self.decodeModel(model) }
            catch {
                if dictionary != nil { throw Failure.incompatible(entry.model.path, String(describing: error)) }
                progress(index + 1, resourceCount)
                continue
            }
            do {
                if decoded.geometries.contains(where: { $0.skin != nil }) {
                    guard let dictionary else {
                        progress(index + 1, resourceCount)
                        continue
                    }
                    _ = try Self.preparePedestrian(decoded, dictionary)
                    pedestrianRecords.append(.init(id: id, path: entry.model.path, model: Self.record(model),
                                                   dictionary: Self.record(dictionary)))
                } else if Self.isVehicle(decoded) {
                    if let dictionary { _ = try Self.readTextures(dictionary) }
                    vehicleRecords.append(.init(id: id, path: entry.model.path, model: Self.record(model),
                                                dictionary: dictionary.map(Self.record)))
                } else if let dictionary {
                    _ = try Self.prepareModel(decoded, dictionary)
                    records.append(.init(id: id, path: entry.model.path, model: Self.record(model), dictionary: Self.record(dictionary)))
                } else {
                    progress(index + 1, resourceCount)
                    continue
                }
            } catch { throw Failure.incompatible(entry.model.path, String(describing: error)) }
            try model.write(to: Self.memberURL(id, "dff", in: folder), options: .withoutOverwriting)
            if let dictionary { try dictionary.write(to: Self.memberURL(id, "txd", in: folder), options: .withoutOverwriting) }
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
            progress(clumps.count + index + 1, resourceCount)
        }
        var collisionRecords: [CollisionArchive] = []
        for (index, entry) in collisionFiles.enumerated() {
            if isCancelled() { throw Failure.cancelled }
            guard entry.size <= Self.collisionFileLimit else { throw Failure.libraryLimit }
            let data = try zip.contents(of: entry)
            let models: [String]
            do { models = try Self.readCollision(data).keys.sorted() }
            catch { throw Failure.incompatible(entry.path, String(describing: error)) }
            let record = CollisionArchive(id: UUID(), path: entry.path, member: Self.record(data), models: models)
            try data.write(to: Self.memberURL(record.id, "col", in: folder), options: .withoutOverwriting)
            collisionRecords.append(record)
            progress(clumps.count + dictionaries.count + index + 1, resourceCount)
        }
        var handlingRecords: [HandlingFile] = []
        for (index, entry) in handlingFiles.enumerated() {
            if isCancelled() { throw Failure.cancelled }
            guard entry.size <= NativeOriginalVehicleHandling.personalFileLimit else { throw Failure.libraryLimit }
            let data = try zip.contents(of: entry)
            let identifiers: [String]
            do { identifiers = try NativeOriginalVehicleHandling.personalBaseRows(data).keys.sorted() }
            catch { throw Failure.incompatible(entry.path, "Invalid or duplicate base vehicle handling rows.") }
            let record = HandlingFile(id: UUID(), path: entry.path, member: Self.record(data), identifiers: identifiers)
            try data.write(to: Self.memberURL(record.id, "cfg", in: folder), options: .withoutOverwriting)
            handlingRecords.append(record)
            progress(clumps.count + dictionaries.count + collisionFiles.count + index + 1, resourceCount)
        }
        var animationRecords: [AnimationFile] = []
        for (index, entry) in animationFiles.enumerated() {
            if isCancelled() { throw Failure.cancelled }
            guard entry.size <= NativeIFPAnimation.personalByteLimit else { throw Failure.libraryLimit }
            let data = try zip.contents(of: entry)
            let converted: NativeIFPAnimation.Converted
            do { converted = try NativeIFPAnimation.personalBlock(data, group: Self.basename(entry.path)) }
            catch { throw Failure.incompatible(entry.path, error.localizedDescription) }
            let record = AnimationFile(id: UUID(), path: entry.path, member: Self.record(data),
                                       clips: converted.clips.sorted())
            try data.write(to: Self.memberURL(record.id, "ifp", in: folder), options: .withoutOverwriting)
            animationRecords.append(record)
            progress(resourceCount - animationFiles.count + index + 1, resourceCount)
        }
        if isCancelled() { throw Failure.cancelled }
        let installedFiles = (records.count + pedestrianRecords.count) * 2 + vehicleRecords.reduce(0) { $0 + ($1.dictionary == nil ? 1 : 2) }
            + textureRecords.count + collisionRecords.count + handlingRecords.count + animationRecords.count
        guard installedFiles > 0 else { throw Failure.noPairs }
        let name = String(source.deletingPathExtension().lastPathComponent.prefix(160))
        let package = Package(id: id ?? UUID(), generation: generation, name: name, pairs: records,
                              skippedFiles: candidates.count - installedFiles,
                              textureOverrides: textureRecords.isEmpty ? nil : textureRecords,
                              collisionArchives: collisionRecords.isEmpty ? nil : collisionRecords,
                              vehicleModels: vehicleRecords.isEmpty ? nil : vehicleRecords,
                              handlingFiles: handlingRecords.isEmpty ? nil : handlingRecords,
                              pedestrianModels: pedestrianRecords.isEmpty ? nil : pedestrianRecords,
                              animationFiles: animationRecords.isEmpty ? nil : animationRecords)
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
        return try ModelSource(folder: folder(package.generation), pair: pair).plan()
    }

    private static func preparePedestrian(_ model: NativeRenderWareDFF, _ texture: Data) throws -> NativeRenderWarePedModel.Plan {
        let limit = 6 << 20
        var textureLimits = NativeRenderWareTXD.Limits.default
        textureLimits.maximumDecodedBytes = limit / 2
        let dictionary = try NativeRenderWareTXD.decode(texture, limits: textureLimits)
        var modelLimits = NativeRenderWareModel.Limits()
        modelLimits.meshBytes = limit / 2
        modelLimits.textureBytes = limit / 2
        let plan = try NativeRenderWarePedModel.prepare(dff: model, txd: dictionary, modelLimits: modelLimits)
        guard (plan.model.meshByteCount + plan.model.textureByteCount) * 2 + plan.skeleton.encodedByteCount <= limit else {
            throw NativeRenderWareModel.Failure.limit("pedestrian working set")
        }
        return plan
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

    private static let collisionFileLimit = 8 * 1024 * 1024
    private static let collisionModelLimit = 512

    private static func readCollision(_ bytes: Data) throws -> [String: NativeRenderWareCollision.Model] {
        var limits = NativeRenderWareCollision.Limits()
        limits.fileBytes = collisionFileLimit
        limits.models = collisionModelLimit
        limits.totalPrimitives = 100_000
        limits.totalVertices = 100_000
        let models = try NativeRenderWareCollision.decode(bytes, limits: limits)
        var named: [String: NativeRenderWareCollision.Model] = [:]
        for model in models {
            guard let name = model.name?.lowercased(), !name.isEmpty, model.hasCollisionVolumes || model.isAuthoredNonSolid,
                  named.updateValue(model, forKey: name) == nil else {
                throw NativeRenderWareCollision.Failure.malformed("ambiguous or empty collision replacement")
            }
        }
        guard !named.isEmpty else { throw NativeRenderWareCollision.Failure.malformed("empty collision archive") }
        return named
    }

    private static func checkFolder(_ folder: URL) throws {
        let values = try folder.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard values.isDirectory == true, values.isSymbolicLink != true else { throw Failure.damaged }
    }

    private static func basename(_ path: String) -> String {
        String((path.split(separator: "/").last ?? "").dropLast(4)).lowercased()
    }

    private static func decodeModel(_ data: Data) throws -> NativeRenderWareDFF {
        var limits = NativeRenderWareDFF.Limits()
        limits.totalVertices = 250_000
        limits.totalTriangles = 500_000
        limits.morphTargets = 1
        return try NativeRenderWareDFF.decode(data, limits: limits)
    }

    private static func isVehicle(_ model: NativeRenderWareDFF) -> Bool {
        let names = Set(model.frames.compactMap { $0.name?.lowercased() })
        let anchors: Set<String> = ["ped_frontseat", "wheel_front", "static_rotor", "static_prop", "engine",
                                    "bogie_front", "trailer_attach", "wheel_rf1_dummy"]
        let isBoat = names.contains("ped_frontseat") && (names.contains("boat") || names.contains("boat_hi"))
        return names.contains("chassis_dummy") ||
            isBoat ||
            (names.contains("chassis") && !names.isDisjoint(with: anchors.union(NativeRenderWareDFF.roadWheelHubs)))
    }

    private static func prepareModel(_ model: NativeRenderWareDFF, _ dictionary: Data) throws -> NativeRenderWareModel.Plan {
        var modelLimits = NativeRenderWareModel.Limits()
        modelLimits.meshBytes = 32 * 1024 * 1024
        modelLimits.textureBytes = 64 * 1024 * 1024
        var textureLimits = NativeRenderWareTXD.Limits.default
        textureLimits.maximumDecodedBytes = modelLimits.textureBytes
        let textures = try NativeRenderWareTXD.decode(dictionary, limits: textureLimits)
        let plan = try NativeRenderWareModel.prepare(dff: model, txd: textures, limits: modelLimits)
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
            let pairs = package.pairs + package.pedestrians
            let ids = pairs.map(\.id) + package.dictionaries.map(\.id) + package.collisionFiles.map(\.id)
                + package.vehicles.map(\.id) + package.handling.map(\.id) + package.animations.map(\.id)
            let paths = pairs.map(\.path) + package.dictionaries.map(\.path) + package.collisionFiles.map(\.path)
                + package.vehicles.map(\.path) + package.handling.map(\.path) + package.animations.map(\.path)
            guard (1...Self.maximumPairs).contains(ids.count), package.name.count <= 160,
                  (0...4096).contains(package.skippedFiles),
                  Set(ids).count == ids.count, Set(paths).count == paths.count,
                  paths.allSatisfy({ $0.utf8.count <= 4096 }),
                  pairs.allSatisfy({ $0.path.hasSuffix(".dff") && !$0.targetName.isEmpty }),
                  package.vehicles.allSatisfy({ $0.path.hasSuffix(".dff") && !$0.targetName.isEmpty }),
                  package.dictionaries.allSatisfy({ $0.path.hasSuffix(".txd") && !$0.targetName.isEmpty }),
                  package.animations.allSatisfy({ file in
                      file.path.hasSuffix(".ifp") && NativeIFPAnimation.isPersonalName(file.group) &&
                          file.member.byteCount <= NativeIFPAnimation.personalByteLimit &&
                          (1...4096).contains(file.clips.count) && Set(file.clips).count == file.clips.count &&
                          file.clips.allSatisfy(NativeIFPAnimation.isPersonalName)
                  }),
                  package.handling.allSatisfy({ file in
                      file.path.split(separator: "/").last == "handling.cfg" &&
                          file.member.byteCount <= NativeOriginalVehicleHandling.personalFileLimit &&
                          (1...512).contains(file.identifiers.count) && Set(file.identifiers).count == file.identifiers.count &&
                          file.identifiers.allSatisfy(NativeOriginalVehicleHandling.isPersonalIdentifier)
                  }),
                  package.collisionFiles.allSatisfy({ file in
                      file.path.hasSuffix(".col") && file.member.byteCount <= Self.collisionFileLimit &&
                          (1...Self.collisionModelLimit).contains(file.models.count) &&
                          Set(file.models).count == file.models.count &&
                          file.models.allSatisfy { (1...24).contains($0.utf8.count) && $0 == $0.lowercased() }
                  }) else { throw Failure.damaged }
            var members = pairs.flatMap { [$0.model, $0.dictionary] }
            members.append(contentsOf: package.dictionaries.map(\.dictionary))
            members.append(contentsOf: package.collisionFiles.map(\.member))
            for vehicle in package.vehicles {
                members.append(vehicle.model)
                if let dictionary = vehicle.dictionary { members.append(dictionary) }
            }
            members.append(contentsOf: package.handling.map(\.member))
            members.append(contentsOf: package.animations.map(\.member))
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
