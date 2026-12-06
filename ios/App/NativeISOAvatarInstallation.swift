// SPDX-License-Identifier: AGPL-3.0-only
import CryptoKit
import Darwin
import Foundation
import simd

/// Original civilian skin 7 and the pedestrian animation block. The stored CLP1 archive
/// uses the same animation sampler, skeleton palette and Metal skinning as stock peds.
enum NativeISOAvatarInstallation {
    static let activityGroups = ["swim", "car", "biked", "bikeh", "bikes", "bikev", "bmx", "choppa", "mtb", "wayfarer", "quad",
                                 "buddy", "colt45", "flame", "grenade", "python", "rifle", "rocket", "shotgun", "silenced", "sniper", "spraycan", "tec", "uzi", "wuzi",
                                 "parachute", "skate", "truck", "bus", "coach", "dozer", "bf_injection", "kart", "tank", "van",
                                 "baseball", "knife", "sword", "dildo", "flowers", "chainsaw", "beach", "sunbathe",
                                 "fight_b", "fight_c", "fight_d", "fight_e", "drivebys", "bike_dbz", "cop_dvbyz", "quad_dbz"]
    static let parkSittingClips: [String: Set<String>] = [
        "sunbathe": ["parksit_m_in", "parksit_m_out", "parksit_w_in", "parksit_w_out"],
        "beach": ["parksit_m_loop", "parksit_w_loop"]
    ]
    static let currentActivityRevision = 6
    struct Locomotion: Codable, Equatable {
        let walk: String
        let run: String
        let sprint: String
        let idle: String
        let roadCross: String?
        let walkStart: String?
        var block: String? = nil
        var clips: Set<String> { Set([walk, run, sprint, idle] + [roadCross, walkStart].compactMap { $0 }) }
        func qualified(_ clip: String) -> String { (block ?? "ped") + "/" + clip }
        func animationStyle(turningRate: Double?) -> NativeFootAnimationStyle {
            var style = NativeFootAnimationStyle()
            style.setMovementClips(walk: qualified(walk), run: qualified(run), sprint: qualified(sprint),
                                   idle: qualified(idle), block: block)
            if let turningRate { style.turn = turningRate }
            return style
        }

        func pathSpeed(in library: NativeSkeletalAnimationLibrary, clip selected: String? = nil) -> Double? {
            let clip = selected ?? qualified(walk)
            guard let duration = library.duration(of: clip), duration.isFinite, duration > 0 else { return nil }
            let speed = simd_length(library.cycleTravel(clip)) / duration
            // Joggers and roller skaters use their own fast gait even in the walk slot.
            return (0.2...8).contains(speed) ? speed : nil
        }

        func runningPath(in library: NativeSkeletalAnimationLibrary) -> (clip: String, speed: Double)? {
            for clip in [qualified(run), "ped/run_civi"] {
                if let speed = pathSpeed(in: library, clip: clip) { return (clip, speed) }
            }
            return nil
        }
        // Early installed characters have no crossing role. They used the standard pedestrian look.
        var crossingClip: String { roadCross.map(qualified) ?? "ped/roadcross" }
    }
    struct Avatar {
        let modelID: Int
        let modelName: String
        let plan: NativeRenderWarePedModel.Plan
        var library: NativeSkeletalAnimationLibrary
        let locomotion: Locomotion
        var peers: [Int: Avatar] = [:]
        var playerIssue: String?

        func withAnimationLibrary(_ effective: NativeSkeletalAnimationLibrary) -> Avatar {
            guard library !== effective else { return self }
            var copy = self
            copy.library = effective
            copy.peers = peers.mapValues { $0.withAnimationLibrary(effective) }
            return copy
        }
    }
    private struct Peer: Codable {
        let id: Int
        let model: String
        let dictionary: String
        let clump: Data
        let texture: Data
        let gait: Locomotion
    }
    struct HeadingRates: Codable {
        let definitionsSHA256: String
        let statisticsSHA256: String
        let degrees: [String: Double]

        func validate(models: Set<String>) throws {
            guard NativeResourceManifest.validDigest(definitionsSHA256), NativeResourceManifest.validDigest(statisticsSHA256),
                  !degrees.isEmpty, degrees.count <= 312, Set(degrees.keys).isSubset(of: models.union(["null"])),
                  degrees.values.allSatisfy({ $0.isFinite && (0...180).contains($0) }) else {
                throw fail("Invalid original pedestrian heading rates.")
            }
        }
    }

    /// Original IDE population classes. Script-filled aliases stay unclassified
    /// unless the original numbered definition names that exact source model.
    struct PedestrianTypes: Codable {
        let definitionsSHA256: String
        let values: [String: String]
        /// Exact numbered rows with a generic voice bank and a matching population class.
        /// A missing field identifies world receipts created before voice metadata was retained.
        var femaleActivity: [Int: String]? = nil

        func validate(models: [Int: String]) throws {
            guard NativeResourceManifest.validDigest(definitionsSHA256), values.count <= 312,
                  Set(values.keys).isSubset(of: Set(models.values)), values.keys.allSatisfy(validName),
                  values.values.allSatisfy(validName),
                  femaleActivity?.allSatisfy({ id, model in
                      id > 0 && models[id] == model && (values[model] == "civfemale" || values[model] == "prostitute")
                  }) ?? true else {
                throw fail("Invalid original pedestrian population types.")
            }
        }
    }

    struct PedestrianCatalog: Codable {
        let entries: [Entry]
        var sourceRevision: Int? = nil
        var headingRates: HeadingRates? = nil
        var types: PedestrianTypes? = nil
        static let totalLimit = 112 << 20
        static let currentRevision = 2
        static let filename = "original-pedestrians-v2.resources"
        var stagedFilename: String { sourceRevision == nil ? "original-pedestrians-v1.resources" : Self.filename }

        struct Part: Codable, Equatable {
            let bytes: Int
            let sha256: String
            init(_ data: Data) {
                bytes = data.count
                sha256 = digest(data)
            }
            var isValid: Bool { (1...maxSource).contains(bytes) && NativeResourceManifest.validDigest(sha256) }
        }
        struct Entry: Codable {
            let id: Int
            let model: String
            let dictionary: String
            let gait: Locomotion
            let dff: Part
            let txd: Part
            var cutsceneTexture: Part? = nil
            var sourceBytes: Int { dff.bytes + txd.bytes + (cutsceneTexture?.bytes ?? 0) }
        }

        func validatedSize() throws -> Int {
            let ids = entries.map(\.id)
            guard sourceRevision == nil || sourceRevision == Self.currentRevision,
                  (1...311).contains(ids.count), ids == ids.sorted(), Set(ids).count == ids.count,
                  Set(entries.map(\.model)).count == entries.count else { throw fail("Invalid original pedestrian catalogue.") }
            try headingRates?.validate(models: Set(entries.map(\.model)))
            try types?.validate(models: Dictionary(uniqueKeysWithValues: entries.map { ($0.id, $0.model) }))
            if let headingRates, let types, headingRates.definitionsSHA256 != types.definitionsSHA256 {
                throw fail("Pedestrian movement and population definitions differ.")
            }
            var total = 0
            for entry in entries {
                guard (1...311).contains(entry.id), validName(entry.model), entry.model != "null", validName(entry.dictionary),
                      entry.gait.block == nil || entry.gait.block == "skate", entry.gait.clips.allSatisfy(NativeISOAvatarInstallation.validName),
                      entry.dff.isValid, entry.txd.isValid,
                      entry.cutsceneTexture.map({ $0.isValid && entry.id == 290 && entry.model == "rose" && entry.dictionary == "rose" }) ?? true,
                      entry.sourceBytes <= Self.totalLimit - total else {
                    throw fail("Invalid original pedestrian source record.")
                }
                total += entry.sourceBytes
            }
            return total
        }
    }

    struct PedestrianPage {
        let entry: PedestrianCatalog.Entry
        let read: (Int, UInt64) throws -> Data
        let offset: UInt64

        func load() throws -> NativeRenderWarePedModel.Plan {
            let dff = try verified(entry.dff, at: offset)
            let txd = try verified(entry.txd, at: offset + UInt64(entry.dff.bytes))
            let extra = try entry.cutsceneTexture.map { try verified($0, at: offset + UInt64(dff.count + txd.count)) }
            return try NativeISOAvatarInstallation.preparePedestrianMesh(clump: dff, texture: txd, cutsceneTexture: extra)
        }

        private func verified(_ part: PedestrianCatalog.Part, at start: UInt64) throws -> Data {
            let data = try read(part.bytes, start)
            guard data.count == part.bytes, digest(data) == part.sha256 else {
                throw fail("Installed pedestrian source checksum mismatch.")
            }
            return data
        }
    }
    private struct Receipt: Codable {
        let version: Int
        let id: Int
        let model: String
        let dictionary: String
        let originalIFPSHA256: String
        let clump: Data
        let texture: Data
        let clips: Data
        let locomotion: Locomotion?
        var peers: [Peer]? = nil
        var player: Data? = nil
        var playerIssue: String? = nil
    }
    // The classic PC animgrp.dat defines ordinary civilian associations. The
    // player uses the same default gait keys as our existing character motor.
    private static let playerGait = Locomotion(walk: "walk_player", run: "run_player", sprint: "sprint_civi",
                                               idle: "idle_stance", roadCross: nil, walkStart: "walk_start")
    private static let receiptName = "installed-walking-avatar-v1.zgta"
    private static let maxSource = 4 * 1024 * 1024
    private static let maxClips = 8 * 1024 * 1024
    private static let maxReceipt = 2 * maxSource + maxClips + 64 * 1024
    private static let magic = Data("ZGTA-PD1".utf8)

    // The legacy multiplayer skin IDs name these individual mission models.
    // PC peds.ide reserves numbered slots for scripts to fill at runtime.
    private static let multiplayerMissionModels: [Int: String] = [
        1: "truth", 2: "maccer", 3: "andre", 4: "bbthin", 5: "bb", 6: "emmet",
        8: "janitor", 42: "jethro", 65: "kendl", 86: "ryder3", 119: "sindaco",
        149: "smokev", 208: "suzie", 265: "tenpen", 266: "pulaski", 267: "hern",
        268: "dwayne", 269: "smoke", 270: "sweet", 271: "ryder", 272: "forelli",
        273: "tbone", 289: "zero", 290: "rose", 291: "paul", 292: "cesar",
        293: "ogloc", 294: "wuzimu", 295: "torino", 296: "jizzy", 297: "maddogg",
        298: "cat", 299: "claude"
    ]

    private static let idePath = "data/peds.ide"
    private static let statsPath = "data/pedstats.dat"
    private typealias Definition = (model: String, dictionary: String, group: String, stat: String?, kind: String?, genericVoice: Bool)

    private static func readTables(from iso: URL, paths: [String], optional: Set<String> = [], scratch: URL,
                                   cancellation: NativeISOExtraction.Cancellation) throws -> ([String: Data], hasCutscenes: Bool) {
        let directory = scratch.appendingPathComponent("pedestrian-definitions-" + UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        return try NativeISOExtraction.withCoordinatedRead(of: iso) { source in
            let reader = try NativeISOExtraction(source: source, cancellation: cancellation)
            let entries = try paths.compactMap { path -> NativeISOExtraction.Entry? in
                let matches = reader.entries.filter { $0.path.lowercased() == path }
                if matches.isEmpty, optional.contains(path) { return nil }
                guard matches.count == 1, let entry = matches.first, entry.source == .cabinet,
                      (1...UInt64(128 << 10)).contains(entry.bytes) else { throw fail("Missing or invalid original pedestrian table: " + path) }
                return entry
            }
            try reader.extract(indices: entries.map(\.index), to: directory)
            var tables: [String: Data] = [:]
            for entry in entries {
                let (length, bytes) = try boundedFile(directory.appendingPathComponent(entry.path), limit: Int(entry.bytes))
                guard length == Int(entry.bytes) else { throw fail("Truncated original pedestrian table: " + entry.path) }
                tables[entry.path.lowercased()] = bytes
            }
            return (tables, reader.entries.contains { $0.path.lowercased() == NativeISOArchiveModel.WorldImage.cutscenes.rawValue })
        }
    }

    private static func multiplayerDefinitions(_ ide: Data) throws -> [Int: Definition] {
        var definitions = try pedDefinitions(ide)
        if let missionSlot = definitions[290], missionSlot.model == "special01" {
            for (id, model) in multiplayerMissionModels {
                let row = definitions[id]
                if let row {
                    guard (290...299).contains(id), row.model == String(format: "special%02d", id - 289) else { continue }
                }
                definitions[id] = (model, model, row?.group ?? missionSlot.group, row?.stat, row?.kind, false)
            }
        }
        return definitions
    }

    private static func headingRates(for entries: [PedestrianCatalog.Entry], definitions: [Int: Definition],
                                     ide: Data, stats: Data) throws -> HeadingRates {
        guard stats.count <= 128 << 10, let text = String(data: stats, encoding: .isoLatin1) else {
            throw fail("Unreadable original pedestrian statistics.")
        }
        var byStat: [String: Double] = [:]
        for raw in text.split(whereSeparator: \.isNewline) {
            let fields = raw.prefix(while: { $0 != "#" }).split(whereSeparator: { $0.isWhitespace || $0 == "," })
            if fields.isEmpty { continue }
            let name = fields[0].lowercased()
            guard fields.count >= 3, validName(name), let rate = Double(fields[2]), rate.isFinite,
                  (0...180).contains(rate), byStat.count < 512, byStat.updateValue(rate, forKey: name) == nil else {
                throw fail("Invalid or duplicate heading rate in original pedestrian statistics.")
            }
        }
        var rates: [String: Double] = [:]
        func record(_ row: Definition) throws {
            // Some multiplayer mission models have no numbered PC stat row.
            guard let stat = row.stat else { return }
            guard let rate = byStat[stat] else { throw fail("Original pedestrian stat group is missing: " + stat) }
            rates[row.model] = rate
        }
        if let player = definitions[0], player.model == "null" { try record(player) }
        for entry in entries {
            guard let row = definitions[entry.id], row.model == entry.model, row.dictionary == entry.dictionary else {
                throw fail("The original pedestrian definitions do not match the saved character models.")
            }
            try record(row)
        }
        let table = HeadingRates(definitionsSHA256: digest(ide), statisticsSHA256: digest(stats), degrees: rates)
        try table.validate(models: Set(entries.map(\.model)))
        return table
    }

    static func addingHeadingRates(to catalog: PedestrianCatalog, from iso: URL, scratch: URL, required: Bool = true,
                                   cancellation: NativeISOExtraction.Cancellation) throws -> PedestrianCatalog {
        guard catalog.headingRates == nil || catalog.types?.femaleActivity == nil else { return catalog }
        let (tables, _) = try readTables(from: iso, paths: [idePath, statsPath], optional: required ? [] : [statsPath], scratch: scratch, cancellation: cancellation)
        if !required && tables[statsPath] == nil { return catalog }
        guard let ide = tables[idePath], let stats = tables[statsPath] else { throw fail("Missing original heading definitions.") }
        var result = catalog
        let definitionsDigest = digest(ide)
        if [catalog.headingRates?.definitionsSHA256, catalog.types?.definitionsSHA256].compactMap({ $0 }).contains(where: { $0 != definitionsDigest }) {
            throw fail("Choose the same original pedestrian definitions as the installed characters.")
        }
        if result.headingRates == nil {
            result.headingRates = try headingRates(for: catalog.entries, definitions: multiplayerDefinitions(ide), ide: ide, stats: stats)
        }
        if result.types?.femaleActivity == nil { result.types = try pedestrianTypes(for: catalog.entries, ide: ide) }
        _ = try result.validatedSize()
        return result
    }

    static func stagePedestrians(from iso: URL, using archive: NativeISOArchiveModel, into stage: URL,
                                 cancellation: NativeISOExtraction.Cancellation) throws -> PedestrianCatalog? {
        let (tables, hasCutsceneArchive) = try readTables(from: iso, paths: [idePath, "data/animgrp.dat", statsPath],
            optional: [statsPath], scratch: stage, cancellation: cancellation)
        guard let ide = tables[idePath], let groups = tables["data/animgrp.dat"] else { throw fail("Missing original pedestrian definitions.") }
        let definitions = try multiplayerDefinitions(ide)
        let names = definitions.values.map { $0.group }
        let gaits = try Dictionary(uniqueKeysWithValues: Set(names).filter { $0 != "player" }.map { group in
            (group, try locomotionGroup(group, in: groups))
        })
        let destination = stage.appendingPathComponent(PedestrianCatalog.filename)
        let descriptor = Darwin.open(destination.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else { throw posixError() }
        let output = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        defer { try? output.close() }
        var entries: [PedestrianCatalog.Entry] = []
        var written = 0
        for (id, source) in definitions.sorted(by: { $0.key < $1.key }) {
            try check(cancellation)
            guard id > 0, let gait = gaits[source.group],
                  try archive.containsSourcePair(modelName: source.model, textureName: source.dictionary) else { continue }
            let entry = try autoreleasepool { () throws -> PedestrianCatalog.Entry? in
                let pair = try archive.sourcePair(modelName: source.model, textureName: source.dictionary, cancellation: cancellation)
                var extra: Data?
                if id == 290, source.model == "rose", source.dictionary == "rose" {
                    let main = try NativeRenderWareTXD.decode(pair.txd, limits: pedestrianTextureLimits)
                    let model = try NativeRenderWareDFF.decode(pair.dff)
                    let needsFace = model.geometries.contains { geometry in
                        geometry.materials.contains { $0.textureName?.lowercased() == "rosenberg" }
                    }
                    if needsFace && !main.textures.contains(where: { $0.lookupName == "rosenberg" }) {
                        guard hasCutsceneArchive else { return nil }
                        extra = try NativeISOArchiveModel.withExtractedArchive(from: iso, image: .cutscenes,
                            stagingParent: stage, cancellation: cancellation) { cutscenes in
                            try cutscenes.textureDictionary(named: "csrosenberg", cancellation: cancellation)
                        }
                        guard let extra, (1...maxSource).contains(extra.count) else { return nil }
                        _ = try preparePedestrianMesh(clump: pair.dff, texture: pair.txd, cutsceneTexture: extra)
                    }
                }
                let bytes = pair.dff.count + pair.txd.count + (extra?.count ?? 0)
                guard (1...maxSource).contains(pair.dff.count), (1...maxSource).contains(pair.txd.count),
                      bytes <= PedestrianCatalog.totalLimit - written else {
                    throw fail("An original pedestrian exceeds its source limit.")
                }
                try output.write(contentsOf: pair.dff)
                try output.write(contentsOf: pair.txd)
                if let extra { try output.write(contentsOf: extra) }
                written += bytes
                return PedestrianCatalog.Entry(id: id, model: source.model, dictionary: source.dictionary, gait: gait,
                                               dff: .init(pair.dff), txd: .init(pair.txd), cutsceneTexture: extra.map(PedestrianCatalog.Part.init))
            }
            if let entry { entries.append(entry) }
        }
        guard !entries.isEmpty else { return nil }
        var catalog = PedestrianCatalog(entries: entries, sourceRevision: PedestrianCatalog.currentRevision)
        if let stats = tables[statsPath] {
            catalog.headingRates = try headingRates(for: entries, definitions: definitions, ide: ide, stats: stats)
        }
        catalog.types = try pedestrianTypes(for: entries, ide: ide)
        let size = try catalog.validatedSize()
        guard try output.offset() == UInt64(size) else { throw fail("Original pedestrian catalogue size mismatch.") }
        try output.synchronize()
        return catalog
    }

    /// A paused world conversion can predate the additional mission character
    /// sources. Keep its original payload usable until the caller atomically
    /// commits the new index. A retry can replace an uncommitted new payload.
    static func refreshStagedPedestrians(_ old: PedestrianCatalog, from iso: URL, using archive: NativeISOArchiveModel,
                                         in stage: URL, scratch: URL, cancellation: NativeISOExtraction.Cancellation) throws -> PedestrianCatalog {
        _ = try old.validatedSize()
        guard old.sourceRevision != PedestrianCatalog.currentRevision else { return old }
        let work = scratch.appendingPathComponent("pedestrian-update-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: work) }
        guard let updated = try stagePedestrians(from: iso, using: archive, into: work, cancellation: cancellation) else {
            throw fail("The selected disc no longer contains the saved pedestrian catalogue.")
        }
        let byID = Dictionary(uniqueKeysWithValues: updated.entries.map { ($0.id, $0) })
        guard old.entries.allSatisfy({ entry in
            guard let replacement = byID[entry.id] else { return false }
            return replacement.model == entry.model && replacement.dictionary == entry.dictionary &&
                replacement.dff == entry.dff && replacement.txd == entry.txd && replacement.gait == entry.gait &&
                (entry.cutsceneTexture == nil || replacement.cutsceneTexture == entry.cutsceneTexture)
        }) else { throw fail("The selected disc differs from the saved pedestrian sources.") }
        try check(cancellation)
        let payload = work.appendingPathComponent(updated.stagedFilename)
        guard Darwin.rename(payload.path, stage.appendingPathComponent(updated.stagedFilename).path) == 0 else { throw posixError() }
        return updated
    }

    static func restorePedestrians(_ catalog: PedestrianCatalog, input: FileHandle,
                                   reading: @escaping (Int, UInt64) throws -> Data, verifyAllSources: Bool,
                                   cancellation: NativeISOExtraction.Cancellation?) throws -> [Int: PedestrianPage] {
        _ = try catalog.validatedSize()
        var pages: [Int: PedestrianPage] = [:]
        for entry in catalog.entries {
            if let cancellation { try check(cancellation) }
            let offset = try input.offset()
            if verifyAllSources {
                try autoreleasepool {
                    var parts = [(entry.dff, offset), (entry.txd, offset + UInt64(entry.dff.bytes))]
                    if let extra = entry.cutsceneTexture {
                        parts.append((extra, offset + UInt64(entry.dff.bytes + entry.txd.bytes)))
                    }
                    for (part, start) in parts {
                        let bytes = try reading(part.bytes, start)
                        guard bytes.count == part.bytes, digest(bytes) == part.sha256 else {
                            throw fail("Original pedestrian catalogue failed checksum verification.")
                        }
                    }
                }
            }
            try input.seek(toOffset: offset + UInt64(entry.sourceBytes))
            pages[entry.id] = PedestrianPage(entry: entry, read: reading, offset: offset)
        }
        return pages
    }

    static func install(from iso: URL, store: NativeResourceStore, cancellation: NativeISOExtraction.Cancellation,
                        progress: (String) -> Void = { _ in }) throws -> Avatar {
        let stage = store.root.appendingPathComponent("staging", isDirectory: true)
        progress("Reading the original GTA pedestrian archive…")
        return try NativeISOArchiveModel.withExtractedArchive(from: iso, stagingParent: stage, cancellation: cancellation) { archive in
            try install(from: iso, using: archive, store: store, cancellation: cancellation, progress: progress)
        }
    }

    /// Sharing the selected disc's already indexed world archive with another
    /// installer stage avoids a second extraction of its largest file.
    static func install(from iso: URL, using archive: NativeISOArchiveModel, store: NativeResourceStore,
                        cancellation: NativeISOExtraction.Cancellation, progress: (String) -> Void = { _ in }) throws -> Avatar {
        let bytes = try prepareReceipt(from: iso, using: archive, store: store, cancellation: cancellation, progress: progress)
        let path = store.root.appendingPathComponent("staging/avatar-receipt-\(UUID())")
        defer { try? FileManager.default.removeItem(at: path) }
        try bytes.write(to: path, options: .withoutOverwriting)
        let avatar = try read(path)
        try check(cancellation)
        guard Darwin.rename(path.path, store.root.appendingPathComponent(receiptName).path) == 0 else { throw posixError() }
        return avatar
    }

    static func prepareReceipt(from iso: URL, using archive: NativeISOArchiveModel, store: NativeResourceStore,
                               cancellation: NativeISOExtraction.Cancellation, progress: (String) -> Void) throws -> Data {
        try check(cancellation)
        let parent = store.root.appendingPathComponent("staging", isDirectory: true)
        let stage = parent.appendingPathComponent("avatar-\(UUID())", isDirectory: true)
        var extracted = stage
        defer {
            try? FileManager.default.removeItem(at: stage)
            if extracted != stage { try? FileManager.default.removeItem(at: extracted) }
        }
        progress("Locating the civilian skin and original pedestrian animations…")
        var playerFiles: [String: URL] = [:]
        var playerIssue: String?
        let entries = try NativeISOExtraction.withCoordinatedRead(of: iso) { file in
            let extractor = try NativeISOExtraction(source: file, cancellation: cancellation)
            let selected = try ["data/peds.ide", "anim/ped.ifp", "data/animgrp.dat"].map { name -> NativeISOExtraction.Entry in
                let rows = extractor.entries.filter { $0.path.lowercased() == name }
                guard rows.count == 1, let row = rows.first, row.source == .cabinet, (1...UInt64(maxSource)).contains(row.bytes) else {
                    throw fail("Missing or ambiguous original pedestrian resource \(name).")
                }
                return row
            }
            var playerEntries: [NativeISOExtraction.Entry] = []
            for (path, limit) in NativeISOCJInstallation.cabinetLimits.sorted(by: { $0.key < $1.key }) {
                let matches = extractor.entries.filter { $0.path.lowercased() == path }
                guard matches.count == 1, let row = matches.first, row.source == .cabinet,
                      (1...UInt64(limit)).contains(row.bytes) else {
                    playerIssue = "Missing, ambiguous or oversized player source " + path
                    break
                }
                playerEntries.append(row)
            }
            let optional = playerIssue == nil ? playerEntries : []
            do {
                try extractor.extract(indices: (selected + optional).map(\.index), to: stage)
                for row in optional { playerFiles[row.path.lowercased()] = stage.appendingPathComponent(row.path) }
            } catch NativeISOExtraction.Failure.invalid(let detail) where !optional.isEmpty {
                try check(cancellation)
                // A broken wardrobe member must not consume the partial files
                // from the failed extraction or replace a working base roster.
                extracted = parent.appendingPathComponent("avatar-base-\(UUID())", isDirectory: true)
                try extractor.extract(indices: selected.map(\.index), to: extracted)
                playerIssue = "Player clothing could not be extracted. " + String(detail.prefix(180))
            }
            return selected
        }
        func source(_ entry: NativeISOExtraction.Entry) throws -> Data {
            let file = extracted.appendingPathComponent(entry.path)
            let (size, bytes) = try boundedFile(file, limit: Int(entry.bytes))
            guard size == entry.bytes else { throw fail("Truncated original pedestrian resource \(entry.path).") }
            return bytes
        }
        let definitions = try pedDefinitions(source(entries[0])), groups = try source(entries[2]), ifp = try source(entries[1])
        guard let descriptor = definitions[7] else { throw fail("Missing original civilian skin 7.") }
        let group = try locomotionGroup(descriptor.group, in: groups)
        var peers: [Peer] = [], aliases = group.clips
        for id in [2, 105, 287] {
            try check(cancellation)
            let peer: Definition
            if id == 2 {
                // Multiplayer assigns Maccer to slot 2. This mission model
                // lives in gta3.img outside the normal numbered peds.ide rows.
                peer = ("maccer", "maccer", "man", nil, nil, false)
            } else if let row = definitions[id] {
                peer = row
            } else { continue }
            guard try archive.containsSourcePair(modelName: peer.model, textureName: peer.dictionary) else { continue }
            let pair = try archive.sourcePair(modelName: peer.model, textureName: peer.dictionary, cancellation: cancellation)
            guard (1...maxSource).contains(pair.dff.count), (1...maxSource).contains(pair.txd.count) else {
                throw fail("The original multiplayer character exceeds its source limit.")
            }
            let gait = try locomotionGroup(peer.group, in: groups)
            peers.append(.init(id: id, model: peer.model, dictionary: peer.dictionary, clump: pair.dff, texture: pair.txd, gait: gait))
            aliases.formUnion(gait.clips)
        }
        var player: Data?
        if playerIssue == nil {
            do {
                guard let original = definitions[0], original.model == "null",
                      original.group == "player" else { throw fail("The original player definition for skin 0 is missing.") }
                progress("Assembling the original player body and clothing…")
                player = try NativeISOCJInstallation.prepare(from: playerFiles, using: archive, cancellation: cancellation).receipt
                aliases.formUnion(playerGait.clips)
            } catch NativeISOExtraction.Failure.cancelled { throw NativeISOExtraction.Failure.cancelled }
            catch {
                try check(cancellation)
                let issue = error as NSError
                if issue.domain == NSCocoaErrorDomain || issue.domain == NSPOSIXErrorDomain { throw error }
                playerIssue = String(error.localizedDescription.prefix(240))
            }
        }
        try check(cancellation)
        progress("Converting the original pedestrian animations…")
        var activityBlocks: [String: Data] = [:]
        for group in activityGroups {
            activityBlocks[group] = try archive.animationBlock(named: group, cancellation: cancellation)
        }
        let clips = try NativeIFPAnimation.library(ped: ifp, aliases: aliases, activityBlocks: activityBlocks,
                                                   selectingActivityClips: parkSittingClips, maximumBytes: maxClips, cancellation: cancellation)
        try check(cancellation)
        let pair = try archive.sourcePair(modelName: descriptor.model, textureName: descriptor.dictionary, cancellation: cancellation)
        guard pair.dff.count <= maxSource, pair.txd.count <= maxSource, clips.count <= maxClips else { throw fail("The pedestrian exceeds the supported installation budget.") }
        var receipt = Receipt(version: 4, id: 7, model: descriptor.model, dictionary: descriptor.dictionary,
                              originalIFPSHA256: SHA256.hash(data: ifp).map { String(format: "%02x", $0) }.joined(),
                              clump: pair.dff, texture: pair.txd, clips: clips, locomotion: group, peers: peers, player: player, playerIssue: playerIssue)
        let encoder = PropertyListEncoder(); encoder.outputFormat = .binary
        var payload = try encoder.encode(receipt)
        if payload.count > maxReceipt - magic.count - SHA256.Digest.byteCount, receipt.player != nil {
            receipt.player = nil
            receipt.playerIssue = "The original player outfit exceeds the installed character budget."
            payload = try encoder.encode(receipt)
        }
        guard payload.count <= maxReceipt - magic.count - SHA256.Digest.byteCount else { throw fail("The converted avatar exceeds its installation budget.") }
        var output = magic
        output.append(contentsOf: SHA256.hash(data: payload)); output.append(payload)
        try check(cancellation)
        return output
    }

    static func hasCurrentActivityAnimations(in bytes: Data) throws -> Bool {
        let library = try restore(bytes).library
        return requiredActivityClips.allSatisfy(library.contains)
    }

    private static let requiredActivityClips: [String] = {
        var result = parkSittingClips.flatMap { group, clips in clips.map { group + "/" + $0 } }
        result += ["baseball/bat_1", "knife/knife_1", "sword/sword_1",
                   "dildo/dildo_1", "flowers/flower_attack", "chainsaw/csaw_1"]
        for family in ["b", "c", "d"] {
            let prefix = "fight_" + family + "/fight" + family + "_"
            result += ["1", "2", "3", "g", "m", "block", "idle"].map { prefix + $0 }
        }
        result += ["fight_e/fightkick", "fight_e/fightkick_b", "ped/gun_butt", "ped/gun_butt_crouch"]
        result += NativeDriveByResources.requiredClips
        result += ["spraycan/spraycan_fire", "spraycan/spraycan_full"]
        result += ["grenade/weapon_throw", "rocket/rocketfire"]
        return result
    }()

    /// Refresh only the shared animation payload. Existing character models,
    /// textures, player assembly and locomotion selection remain unchanged.
    static func addingActivityAnimations(to bytes: Data, from iso: URL, using archive: NativeISOArchiveModel,
                                      scratch: URL, cancellation: NativeISOExtraction.Cancellation) throws -> Data {
        let original = try restore(bytes)
        let required = requiredActivityClips
        guard !required.allSatisfy(original.library.contains) else { return bytes }
        let start = magic.count + SHA256.Digest.byteCount
        let receipt = try PropertyListDecoder().decode(Receipt.self, from: bytes.dropFirst(start))
        let directory = scratch.appendingPathComponent("activity-animations-" + UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let ped = try NativeISOExtraction.withCoordinatedRead(of: iso) { source -> Data in
            let reader = try NativeISOExtraction(source: source, cancellation: cancellation)
            let matches = reader.entries.filter { $0.path.lowercased() == "anim/ped.ifp" }
            guard matches.count == 1, let entry = matches.first, entry.source == .cabinet,
                  (1...UInt64(32 << 20)).contains(entry.bytes) else { throw fail("Missing original pedestrian animation source.") }
            try reader.extract(indices: [entry.index], to: directory)
            let (_, data) = try boundedFile(directory.appendingPathComponent(entry.path), limit: Int(entry.bytes))
            guard data.count == entry.bytes, digest(data) == receipt.originalIFPSHA256 else {
                throw fail("The selected disc does not match the installed pedestrian animations.")
            }
            return data
        }
        var aliases = (receipt.locomotion ?? original.locomotion).clips
        for peer in receipt.peers ?? [] { aliases.formUnion(peer.gait.clips) }
        if receipt.player != nil { aliases.formUnion(playerGait.clips) }
        var blocks: [String: Data] = [:]
        for group in activityGroups { blocks[group] = try archive.animationBlock(named: group, cancellation: cancellation) }
        let clips = try NativeIFPAnimation.library(ped: ped, aliases: aliases, activityBlocks: blocks,
                                                   selectingActivityClips: parkSittingClips, maximumBytes: maxClips, cancellation: cancellation)
        let updated = Receipt(version: receipt.version, id: receipt.id, model: receipt.model, dictionary: receipt.dictionary,
            originalIFPSHA256: receipt.originalIFPSHA256, clump: receipt.clump, texture: receipt.texture, clips: clips,
            locomotion: receipt.locomotion, peers: receipt.peers, player: receipt.player, playerIssue: receipt.playerIssue)
        let encoder = PropertyListEncoder(); encoder.outputFormat = .binary
        let payload = try encoder.encode(updated)
        guard payload.count <= maxReceipt - start else { throw fail("Updated character animations exceed the installation budget.") }
        var result = magic
        result.append(contentsOf: SHA256.hash(data: payload)); result.append(payload)
        let verified = try restore(result)
        guard required.allSatisfy(verified.library.contains) else { throw fail("The original gameplay animation update is incomplete.") }
        try check(cancellation)
        return result
    }

    static func load(from store: NativeResourceStore) throws -> Avatar? {
        do { return try read(store.root.appendingPathComponent(receiptName)) }
        catch let error as NSError where error.domain == NSPOSIXErrorDomain && error.code == Int(ENOENT) { return nil }
    }

    private static func read(_ url: URL) throws -> Avatar {
        let (_, bytes) = try boundedFile(url, limit: maxReceipt)
        return try restore(bytes)
    }

    static func restore(_ bytes: Data) throws -> Avatar {
        guard bytes.count <= maxReceipt else { throw fail("Installed avatar exceeds its byte limit.") }
        let start = magic.count + SHA256.Digest.byteCount
        guard bytes.count > start, bytes.prefix(magic.count) == magic else { throw fail("Invalid installed actor header.") }
        let payload = bytes.dropFirst(start)
        guard bytes[magic.count..<start].elementsEqual(SHA256.hash(data: payload)) else { throw fail("Installed avatar checksum mismatch.") }
        let receipt = try PropertyListDecoder().decode(Receipt.self, from: payload)
        guard (1...4).contains(receipt.version),
              receipt.version == 4 || (receipt.player == nil && receipt.playerIssue == nil),
              receipt.player == nil || receipt.playerIssue == nil, (receipt.playerIssue?.utf8.count ?? 0) <= 1024,
              receipt.id == 7, validName(receipt.model), validName(receipt.dictionary),
              NativeResourceManifest.validDigest(receipt.originalIFPSHA256), (1...maxSource).contains(receipt.clump.count),
              (1...maxSource).contains(receipt.texture.count), (1...maxClips).contains(receipt.clips.count),
              let library = NativeSkeletalAnimationLibrary(data: receipt.clips), receipt.version == 1 || receipt.locomotion != nil else {
            throw fail("The installed locomotion or actor resources are incomplete.")
        }
        // Receipts created before gait-group conversion included six clips and
        // lacked the original transition roles; these fields remain optional.
        let gait = receipt.locomotion ?? Locomotion(walk: "walk_civi", run: "run_civi", sprint: "sprint_civi", idle: "idle_stance", roadCross: nil, walkStart: nil)
        let entries = receipt.peers ?? []
        guard (receipt.version >= 3 || entries.isEmpty), entries.count <= 3,
              Set(entries.map(\.id)).count == entries.count, Set(entries.map(\.model)).count == entries.count,
              entries.allSatisfy({ [2, 105, 287].contains($0.id) && $0.model != receipt.model && validName($0.model) && validName($0.dictionary) }) else {
            throw fail("Invalid installed pedestrian roster.")
        }
        func actor(id: Int, name: String, clump: Data, texture: Data, gait: Locomotion) throws -> Avatar {
            guard (1...maxSource).contains(clump.count), (1...maxSource).contains(texture.count),
                  gait.clips.allSatisfy({ library.contains($0) && (library.duration(of: $0) ?? 0) > 0 }),
                  [gait.idle, gait.walk, gait.run, gait.sprint].allSatisfy(library.hasRoot) else { throw fail("The installed pedestrian has incomplete sources or gait tracks.") }
            let plan = try preparePedestrianMesh(clump: clump, texture: texture)
            return Avatar(modelID: id, modelName: name, plan: plan, library: library, locomotion: gait)
        }
        do {
            var local = try actor(id: receipt.id, name: receipt.model, clump: receipt.clump, texture: receipt.texture, gait: gait)
            for peer in entries {
                local.peers[peer.id] = try actor(id: peer.id, name: peer.model, clump: peer.clump, texture: peer.texture, gait: peer.gait)
            }
            local.playerIssue = receipt.playerIssue
            if let source = receipt.player {
                guard playerGait.clips.allSatisfy({ library.contains($0) && (library.duration(of: $0) ?? 0) > 0 }) else {
                    throw fail("Missing original player movement tracks.")
                }
                local.peers[0] = Avatar(modelID: 0, modelName: "null", plan: try NativeISOCJInstallation.restore(source).plan,
                                        library: library, locomotion: playerGait)
            }
            return local
        } catch let error as NativeISOExtraction.Failure { throw error }
        catch { throw fail(String(describing: error)) }
    }

    private static var pedestrianTextureLimits: NativeRenderWareTXD.Limits {
        var limits = NativeRenderWareTXD.Limits.default
        limits.maximumDecodedBytes = 16 * 1024 * 1024
        return limits
    }

    private static func preparePedestrianMesh(clump: Data, texture: Data, cutsceneTexture: Data? = nil) throws -> NativeRenderWarePedModel.Plan {
        let model = try NativeRenderWareDFF.decode(clump)
        let limits = pedestrianTextureLimits
        var dictionary = try NativeRenderWareTXD.decode(texture, limits: limits)
        if let cutsceneTexture {
            var remaining = limits
            remaining.maximumDecodedBytes -= dictionary.decodedByteCount
            guard remaining.maximumDecodedBytes > 0 else { throw fail("Original pedestrian texture budget exhausted.") }
            let extra = try NativeRenderWareTXD.decode(cutsceneTexture, limits: remaining)
            guard extra.deviceID == dictionary.deviceID, extra.textures.count == 1,
                  extra.textures.first?.lookupName == "rosenberg",
                  !dictionary.textures.contains(where: { $0.lookupName == "rosenberg" }) else {
                throw fail("Invalid original Rosenberg face texture.")
            }
            dictionary = .init(version: dictionary.version, deviceID: dictionary.deviceID,
                               textures: dictionary.textures + extra.textures,
                               decodedByteCount: dictionary.decodedByteCount + extra.decodedByteCount)
        }
        let plan = try NativeRenderWarePedModel.prepare(dff: model, txd: dictionary)
        guard !plan.skeleton.bones.isEmpty, !plan.model.draws.isEmpty, !plan.model.textures.isEmpty,
              plan.model.diagnostics.allSatisfy({ if case .omittedMipTail = $0 { return true }; return false }) else {
            throw fail("The pedestrian rig has unresolved materials or geometry.")
        }
        return plan
    }

    private static func pedestrianTypes(for entries: [PedestrianCatalog.Entry], ide: Data) throws -> PedestrianTypes {
        let definitions = try pedDefinitions(ide)
        var values: [String: String] = [:]
        var femaleActivity: [Int: String] = [:]
        for entry in entries {
            guard let row = definitions[entry.id], row.model == entry.model, row.dictionary == entry.dictionary,
                  let kind = row.kind else { continue }
            values[entry.model] = kind
            if row.genericVoice && (kind == "civfemale" || kind == "prostitute") {
                femaleActivity[entry.id] = entry.model
            }
        }
        return PedestrianTypes(definitionsSHA256: digest(ide), values: values, femaleActivity: femaleActivity)
    }

    private static func pedDefinitions(_ bytes: Data) throws -> [Int: Definition] {
        guard bytes.count <= 1024 * 1024, let text = String(data: bytes, encoding: .isoLatin1) else { throw fail("Unreadable original pedestrian definitions.") }
        var inPeds = false
        var found: [Int: Definition] = [:]
        for raw in text.split(whereSeparator: \.isNewline) {
            let line = raw.prefix(while: { $0 != "#" }).trimmingCharacters(in: .whitespaces).lowercased()
            if line == "peds" { inPeds = true; continue }
            if line == "end" { inPeds = false; continue }
            guard inPeds else { continue }
            let row = line.split(separator: ",", omittingEmptySubsequences: false)
            guard let field = row.first, let id = Int(field.trimmingCharacters(in: .whitespaces)),
                  (0...311).contains(id) else { continue }
            guard row.count >= 6, found[id] == nil else { throw fail("Ambiguous pedestrian ID \(id) in the original definitions.") }
            let name = row[1].trimmingCharacters(in: .whitespaces), dictionary = row[2].trimmingCharacters(in: .whitespaces)
            let group = row[5].trimmingCharacters(in: .whitespaces)
            guard validName(name), validName(dictionary), validName(group) else { throw fail("Invalid pedestrian model or texture dictionary name.") }
            let stat = row[4].trimmingCharacters(in: .whitespaces)
            let kind = row[3].trimmingCharacters(in: .whitespaces)
            guard kind.isEmpty || validName(kind) else { throw fail("Invalid original pedestrian population type.") }
            // One retail row separates the final radio ID and voice-bank family with a space.
            let voice = row.dropFirst(10).flatMap { $0.split(whereSeparator: \.isWhitespace) }
            let genericVoice = voice.count == 4 && Int(voice[0]) != nil && voice[1] == "ped_type_gen" &&
                voice[2].hasPrefix("voice_") && voice[3].hasPrefix("voice_")
            found[id] = (name, dictionary, group, stat.isEmpty ? nil : stat, kind.isEmpty ? nil : kind, genericVoice)
        }
        return found
    }
    private static func locomotionGroup(_ group: String, in bytes: Data) throws -> Locomotion {
        guard bytes.count <= 128 * 1024, let text = String(data: bytes, encoding: .isoLatin1) else { throw fail("Unreadable original gait groups.") }
        var active = false, found = false, names: [String] = []
        var block: String?
        for raw in text.split(whereSeparator: \.isNewline) {
            let line = raw.prefix(while: { $0 != "#" }).trimmingCharacters(in: .whitespaces).lowercased()
            if line.isEmpty { continue }
            if line == "end" { active = false; continue }
            if active {
                guard names.count < 6, validName(line) else { throw fail("Invalid role in pedestrian group \(group).") }
                names.append(line)
            } else {
                let fields = line.split(separator: ",", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
                if fields.first == group {
                    guard !found, fields.count == 4, ["ped", "skate"].contains(fields[1]),
                          fields[2] == "walkcycle", fields[3] == "6" else { throw fail("Unsupported pedestrian group \(group).") }
                    block = fields[1] == "ped" ? nil : fields[1]
                    active = true; found = true
                }
            }
        }
        guard found, !active, names.count == 6 else { throw fail("The pedestrian's original gait definition is incomplete.") }
        return Locomotion(walk: names[0], run: names[1], sprint: names[2], idle: names[3], roadCross: names[4], walkStart: names[5], block: block)
    }
    private static func validName(_ value: String) -> Bool {
        (1...20).contains(value.utf8.count) && value.utf8.allSatisfy { (97...122).contains($0) || (48...57).contains($0) || $0 == 95 || $0 == 45 }
    }
    private static func boundedFile(_ url: URL, limit: Int) throws -> (Int, Data) {
        let fd = Darwin.open(url.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else { throw posixError() }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? file.close() }
        var info = stat(); guard fstat(fd, &info) == 0 else { throw posixError() }
        guard info.st_mode & S_IFMT == S_IFREG, (1...Int64(limit)).contains(info.st_size) else { throw fail("Installed actor resource exceeds its byte limit.") }
        var bytes = Data()
        while bytes.count < info.st_size {
            guard let chunk = try file.read(upToCount: Int(info.st_size) - bytes.count), !chunk.isEmpty else { throw fail("Truncated actor resource.") }
            bytes.append(chunk)
        }
        return (bytes.count, bytes)
    }
    private static func check(_ cancellation: NativeISOExtraction.Cancellation) throws { if cancellation.isCancelled { throw NativeISOExtraction.Failure.cancelled } }
    private static func digest(_ bytes: Data) -> String { SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined() }
    private static func fail(_ reason: String) -> NativeISOExtraction.Failure { .invalid(reason) }
    private static func posixError() -> NSError { NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
}
