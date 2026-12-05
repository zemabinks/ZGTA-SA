// SPDX-License-Identifier: AGPL-3.0-only
import CoreGraphics
import Darwin
import Foundation

/// Verified original handheld models in the same transaction as the playable
/// section. Weapon inventory and firing authority remain with the active game.
enum NativeISOWeaponModels {
    private static let names = NativeMeleeDefinitions.OriginalWeapons.modelNames.merging([
        16: "grenade", 17: "teargas", 18: "molotov", 19: "missile",
        22: "colt45", 23: "silenced", 24: "desert_eagle", 25: "chromegun",
        26: "sawnoff", 27: "shotgspa", 28: "micro_uzi", 29: "mp5lng", 30: "ak47",
        31: "m4", 32: "tec9", 33: "cuntgun", 34: "sniper", 35: "rocketla", 36: "heatseek",
        37: "flame", 38: "minigun", 39: "satchel", 40: "bomb",
        41: "spraycan", 42: "fire_ex", 46: "gun_para",
        jetpackModelID: "jetpack", 1240: "health", 1242: "bodyarmour"
    ]) { _, firearm in firearm }
    static func resourceName(for id: Int) -> String? { names[id] }

    private static let jetpackModelID = 370
    private static func dictionary(for id: Int, name: String) -> String {
        NativeOriginalZoneInitialization.Goodie.matching(model: id)?.dictionary ?? name
    }
    static var requiredModelIDs: Set<Int> {
        Set(NativeMeleeDefinitions.OriginalWeapons.modelNames.keys)
            .union(NativeOriginalZoneInitialization.Goodie.allCases.map(\.model))
            .union(projectileInventoryIDs).union([19, 37, 38, 40, 41, 42])
    }
    private static let payloadLimit = 12 << 20
    static let filename = "original-held-models-v1"
    private static let tablePath = "data/weapon.dat"
    private static let meleePath = "data/melee.dat"
    private static let tableLimit = 64 << 10
    private static let projectileInventoryIDs: Set<Int> = [16, 17, 18, 35, 36, 39]
    private static let weaponByModel = [342: 16, 343: 17, 344: 18,
                                        346: 22, 347: 23, 348: 24, 349: 25, 350: 26, 351: 27, 352: 28,
                                        353: 29, 355: 30, 356: 31, 372: 32, 357: 33, 358: 34,
                                        359: 35, 360: 36, 361: 37, 362: 38, 363: 39, 364: 40, 365: 41, 366: 42]

    static func firearmID(sourceModel: Int) -> Int? { weaponByModel[sourceModel] }
    static func heldWeaponID(sourceModel: Int) -> Int? {
        weaponByModel[sourceModel] ?? NativeMeleeDefinitions.OriginalWeapons.modelIDs[sourceModel]
    }

    struct Firearm {
        let id: Int
        let name: String
        let model: String
        let animationGroup: String
        let slot: Int
        let skill: Int
        let requiredStat: Int

        /// The two machine pistols share a skill, as do rifle and sniper.
        /// Some guns have only a standard row, even at either end of the scale.
        static func playerProfile(in rows: [Firearm], levels: [UInt16]) -> Firearm? {
            guard let standard = rows.first(where: { $0.skill == 1 }) else { return nil }
            let index: Int
            switch standard.id {
            case 22...31: index = standard.id - 22
            case 32: index = 6
            case 33, 34: index = 10
            default: return standard
            }
            guard levels.count == 11 else { return standard }
            let stat = Int(min(999, levels[index]))
            return rows.filter { $0.skill < 3 && $0.requiredStat <= stat }.max { $0.skill < $1.skill } ?? standard
        }
        let range: Float
        let targetRange: Float
        let offset: SIMD3<Float>
        let capacity: Int
        let damage: Float
        let accuracy: Double
        let loopFrames: SIMD3<Int32>
        let crouchFrames: SIMD3<Int32>
        let breakoutFrame: Int32
        let moveSpeed: Double
        let flags: UInt32
        var fireKind: String = "INSTANT_HIT"
        var originalReloadDelay: Double = 0.4
        var use: String {
            switch fireKind {
            case "AREA_EFFECT": return "stream"
            case "PROJECTILE": return (35...36).contains(id) ? "launch" : "throw"
            case "USE": return "utility"
            default: return "gun"
            }
        }
        var continuous: Bool { flags & 0x0400 != 0 }
        var interval: Double { Double(loopFrames.y - loopFrames.x) / 30 }
        var twin: Bool { flags & 0x0800 != 0 }
        var firstPerson: Bool { flags & 0x0004 != 0 }
        var supportsAim: Bool { flags & 0x000d != 0 }
        func animationClips(duration: (String) -> Double?) -> [String: String]? {
            // The source table names the association group, which can point
            // at an IFP block with another name. Sawnoff shares the Colt
            // fire poses but has its own reload.
            let clips: [String]
            switch animationGroup {
            case "grenade" where fireKind == "PROJECTILE":
                let clip = "grenade/weapon_throw"
                let windup = "grenade/weapon_start_throw"
                let hasWindup = (duration(windup) ?? 0) > 0
                // For the normal throw, the second weapon marker applies to
                // the release clip. The first is for the targeted high throw.
                let marker = hasWindup ? crouchFrames.z : loopFrames.z
                guard (duration(clip) ?? 0) > Double(marker) / 30 else { return nil }
                return hasWindup ? ["fire": clip, "throwStart": windup] : ["fire": clip]
            case "rocket" where fireKind == "PROJECTILE":
                let clip = "rocket/rocketfire"
                guard (duration(clip) ?? 0) >= Double(loopFrames.y) / 30 else { return nil }
                return ["fire": clip]
            case "colt45", "colt45pro", "colt_cop", "sawnoff", "sawnoffpro":
                let fire = animationGroup == "colt_cop" ? "colt45_fire_2hands" : "colt45_fire"
                let crouch = animationGroup.hasSuffix("pro") ? "2guns_crouchfire" : "colt45_crouchfire"
                let reload = animationGroup.hasPrefix("sawnoff") ? "sawnoff_reload" : "colt45_reload"
                clips = [fire, crouch, reload, "colt45_crouchreload"].map { "colt45/" + $0 }
            case "silenced":
                clips = ["silenced/silence_fire", "silenced/silencecrouchfire", "silenced/silence_reload", "silenced/crouchreload"]
            case "shotgun", "shotgunbad":
                clips = [animationGroup == "shotgunbad" ? "shotgun/shotgun_fire_poor" : "shotgun/shotgun_fire", "shotgun/shotgun_crouchfire"]
            case "rifle", "riflebad", "sniper":
                // The sniper association uses rifle firing poses; its own
                // IFP contains a static sight pose instead.
                clips = [animationGroup == "riflebad" ? "rifle/rifle_fire_poor" : "rifle/rifle_fire",
                         "rifle/rifle_crouchfire", "rifle/rifle_load", "rifle/rifle_crouchload"]
            case "flame" where id == 38:
                guard flags & 0x1000 == 0 else { return nil }
                // This association has one original pose, shared by its
                // standing/secondary loop. It has no separate reload clip.
                clips = ["flame/flame_fire", "flame/flame_fire"]
            case "flame" where fireKind == "AREA_EFFECT" && (id == 37 || id == 42):
                guard flags & 0x1000 == 0,
                      (duration("flame/flame_fire") ?? 0) >= Double(loopFrames.y) / 30 else { return nil }
                return ["fire": "flame/flame_fire"]
            case "spraycan" where fireKind == "AREA_EFFECT" && id == 41:
                guard flags & 0x1000 == 0,
                      (duration("spraycan/spraycan_fire") ?? 0) >= Double(loopFrames.y) / 30 else { return nil }
                return ["fire": "spraycan/spraycan_fire"]
            case "python", "pythonbad", "buddy", "buddybad", "uzi", "uzibad":
                let poor = animationGroup.hasSuffix("bad")
                let block = poor ? String(animationGroup.dropLast(3)) : animationGroup
                clips = [poor ? "fire_poor" : "fire", "crouchfire", "reload", "crouchreload"].map { block + "/" + block + "_" + $0 }
            default:
                return nil
            }
            let supported = flags & 0x1000 != 0 ? clips[...] : clips.prefix(2)
            guard (duration(clips[0]) ?? 0) >= Double(loopFrames.y) / 30,
                  (duration(clips[1]) ?? 0) >= Double(crouchFrames.y) / 30,
                  supported.dropFirst(2).allSatisfy({ (duration($0) ?? 0) > 0 }) else { return nil }
            return Dictionary(uniqueKeysWithValues: zip(["fire", "crouchFire", "reload", "crouchReload"], supported))
        }
    }

    struct Table: Codable {
        let bytes: Int
        let sha256: String

        init(_ data: Data) {
            bytes = data.count
            sha256 = NativeISORegionInstallation.digest(data)
        }
    }

    struct CanopySource: Codable {
        let clump: Table
        let dictionary: Table
    }

    struct Installed {
        var plans: [Int: NativeRenderWareModel.Plan] = [:]
        var flashes: [Int: NativeRenderWareModel.Plan] = [:]
        var goodies: [Int: NativeRenderWareModel.Plan] = [:]
        var pickupDrawDistances: [Int: Float] = [:]
        var rows: [Int: [Firearm]] = [:]
        var icons: [Int: CGImage] = [:]
        var jetpack: Jetpack?
        var canopy: NativeRenderWarePedModel.Plan?
        var unarmedMelee: NativeMeleeDefinitions.OriginalUnarmed?
        var originalMelee: [Int: NativeMeleeDefinitions.OriginalWeapons.Weapon] = [:]
        var fightingStyles: NativeMeleeDefinitions.OriginalFightingStyles?
    }

    struct Jetpack {
        let plan: NativeRenderWareModel.Plan
        let frames: [NativeRenderWareDFF.Frame]
        let frameByInstance: [Int]
    }

    struct Entry: Codable {
        let id: Int
        let bytes: Int
        let dffSHA256: String
        let txdSHA256: String
    }

    struct Index: Codable {
        let models: [Entry]
        var configuration: Table? = nil
        var canopy: CanopySource? = nil
        var unarmedMelee: Table? = nil

        var pickupDrawDistances: [Int: Float]? = nil

        func size() throws -> Int {
            let ids = models.map(\.id)
            if let distances = pickupDrawDistances {
                guard Set(distances.keys).isSubset(of: Set(ids)),
                      distances.values.allSatisfy({ $0.isFinite && $0 > 0 && $0 <= 10_000 }) else {
                    throw NativeISOExtraction.Failure.invalid("Invalid installed pickup draw distances.")
                }
            }
            guard !ids.isEmpty, ids == ids.sorted(), Set(ids).count == ids.count else {
                throw NativeISOExtraction.Failure.invalid("Invalid original held model catalog.")
            }
            var bytes = 0
            for model in models {
                guard names[model.id] != nil, (1...(2 << 20)).contains(model.bytes),
                      model.bytes <= payloadLimit - bytes,
                      NativeResourceManifest.validDigest(model.dffSHA256),
                      NativeResourceManifest.validDigest(model.txdSHA256) else {
                    throw NativeISOExtraction.Failure.invalid("Invalid original held model record.")
                }
                bytes += model.bytes
            }
            for (entry, limit) in [(configuration, tableLimit), (canopy?.clump, 1 << 20), (canopy?.dictionary, 1 << 20),
                                   (unarmedMelee, tableLimit)] {
                guard let entry else { continue }
                guard (1...limit).contains(entry.bytes), entry.bytes <= payloadLimit - bytes,
                      NativeResourceManifest.validDigest(entry.sha256) else {
                    throw NativeISOExtraction.Failure.invalid("Invalid original held resource record.")
                }
                bytes += entry.bytes
            }
            return bytes
        }
    }

    static func stage(archive: NativeISOArchiveModel, from iso: URL, into directory: URL,
                      cancellation: NativeISOExtraction.Cancellation) throws -> Index? {
        let payload = directory.appendingPathComponent(filename)
        let fd = Darwin.open(payload.path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard fd >= 0 else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
        let output = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? output.close() }
        var entries: [Entry] = []
        for (id, name) in names.sorted(by: { $0.key < $1.key }) {
            if cancellation.isCancelled { throw NativeISOExtraction.Failure.cancelled }
            let texture = dictionary(for: id, name: name)
            guard try archive.containsSourcePair(modelName: name, textureName: texture) else { continue }
            let source = try archive.sourcePair(modelName: name, textureName: texture, cancellation: cancellation)
            let modelFile = directory.appendingPathComponent("weapon-\(id).pair")
            defer { try? FileManager.default.removeItem(at: modelFile) }
            try NativeISOModelInstallation.writeReceipt(dff: source.dff, txd: source.txd, to: modelFile,
                                                        modelPath: "models/gta3.img/\(name).dff",
                                                        texturePath: "models/gta3.img/\(dictionary(for: id, name: name)).txd",
                                                        cancellation: cancellation, standalone: false)
            let bytes = try modelFile.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            let entry = Entry(id: id, bytes: bytes, dffSHA256: NativeISORegionInstallation.digest(source.dff),
                              txdSHA256: NativeISORegionInstallation.digest(source.txd))
            entries.append(entry)
            _ = try Index(models: entries).size()
            try output.write(contentsOf: Data(contentsOf: modelFile))
        }
        guard !entries.isEmpty else { return nil }
        let configuration = try readConfiguration(tablePath, from: iso, into: directory, cancellation: cancellation)
        let melee = try readConfiguration(meleePath, from: iso, into: directory, cancellation: cancellation)
        let canopy = try archive.containsSourcePair(modelName: "parachute", textureName: "paracx")
            ? archive.sourcePair(modelName: "parachute", textureName: "paracx", cancellation: cancellation) : nil
        var index = Index(models: entries, configuration: configuration.map(Table.init),
                          canopy: canopy.map { CanopySource(clump: Table($0.dff), dictionary: Table($0.txd)) },
                          unarmedMelee: melee.map(Table.init))
        index.pickupDrawDistances = try readPickupDistances(for: index, from: iso, into: directory, cancellation: cancellation)
        _ = try index.size()
        if let configuration {
            _ = try decodeFirearms(configuration, installed: Set(entries.map(\.id)))
            try output.write(contentsOf: configuration)
        }
        if let canopy {
            try output.write(contentsOf: canopy.dff)
            try output.write(contentsOf: canopy.txd)
        }
        if let melee {
            _ = try NativeMeleeDefinitions.OriginalUnarmed(melee)
            try output.write(contentsOf: melee)
        }
        return index
    }

    /// Extend only the required combat/pickup model family. Existing world sectors,
    /// retained source pairs and unrelated installation generations are reused.
    static func addingRequiredModels(to old: Index, archive: NativeISOArchiveModel, from iso: URL,
                                  directory: URL, cancellation: NativeISOExtraction.Cancellation) throws -> Index {
        _ = try old.size()
        if old.configuration == nil || old.unarmedMelee == nil {
            let repair = directory.appendingPathComponent("held-repair-" + UUID().uuidString, isDirectory: true)
            try FileManager.default.createDirectory(at: repair, withIntermediateDirectories: false)
            defer { try? FileManager.default.removeItem(at: repair) }
            guard let index = try stage(archive: archive, from: iso, into: repair, cancellation: cancellation),
                  old.models.allSatisfy({ previous in
                      index.models.contains { $0.id == previous.id && $0.dffSHA256 == previous.dffSHA256 &&
                          $0.txdSHA256 == previous.txdSHA256 }
                  }) else { throw NativeISOExtraction.Failure.invalid("The selected disc does not match the installed held models.") }
            let candidate = repair.appendingPathComponent(filename)
            let input = try FileHandle(forReadingFrom: candidate)
            defer { try? input.close() }
            _ = try restore(index, from: input, cancellation: cancellation)
            guard !cancellation.isCancelled else { throw NativeISOExtraction.Failure.cancelled }
            guard Darwin.rename(candidate.path, directory.appendingPathComponent(filename).path) == 0 else {
                throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
            }
            return index
        }
        let missing = requiredModelIDs.subtracting(old.models.map(\.id))
        guard !missing.isEmpty else { return old }
        let oldSize = try old.size()
        let current = directory.appendingPathComponent(filename)
        let fd = Darwin.open(current.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
        let input = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? input.close() }
        let stamp = try NativeRawResourceFileStamp.read(fd)
        guard stamp.size == oldSize else { throw NativeISOExtraction.Failure.invalid("Saved held resources changed before updating.") }
        var retained: [Int: Data] = [:]
        for entry in old.models { retained[entry.id] = try NativeISORegionInstallation.exact(entry.bytes, from: input) }
        let tail = try NativeISORegionInstallation.exact(oldSize - old.models.reduce(0, { $0 + $1.bytes }), from: input)
        guard try NativeRawResourceFileStamp.read(fd) == stamp else {
            throw NativeISOExtraction.Failure.invalid("Saved held resources changed during updating.")
        }
        // The old tail has fixed ordering and optional fields. Retaining it
        // byte-for-byte preserves older firearm, canopy and melee receipts.
        let scratch = directory.appendingPathComponent("held-melee-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: scratch) }
        var entries = old.models
        for id in missing.sorted() {
            if cancellation.isCancelled { throw NativeISOExtraction.Failure.cancelled }
            guard let name = names[id] else { continue }
            let texture = dictionary(for: id, name: name)
            guard try archive.containsSourcePair(modelName: name, textureName: texture) else { continue }
            let source = try archive.sourcePair(modelName: name, textureName: texture, cancellation: cancellation)
            let pair = scratch.appendingPathComponent("weapon-\(id).pair")
            try NativeISOModelInstallation.writeReceipt(dff: source.dff, txd: source.txd, to: pair,
                modelPath: "models/gta3.img/\(name).dff", texturePath: "models/gta3.img/\(texture).txd",
                cancellation: cancellation, standalone: false)
            let bytes = try Data(contentsOf: pair)
            entries.append(.init(id: id, bytes: bytes.count, dffSHA256: NativeISORegionInstallation.digest(source.dff),
                                 txdSHA256: NativeISORegionInstallation.digest(source.txd)))
            retained[id] = bytes
        }
        guard entries.count != old.models.count else { return old }
        var index = Index(models: entries.sorted { $0.id < $1.id }, configuration: old.configuration,
                          canopy: old.canopy, unarmedMelee: old.unarmedMelee, pickupDrawDistances: old.pickupDrawDistances)
        index.pickupDrawDistances = try readPickupDistances(for: index, from: iso, into: scratch, cancellation: cancellation)
        _ = try index.size()
        let candidate = scratch.appendingPathComponent(filename)
        let outFD = Darwin.open(candidate.path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard outFD >= 0 else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
        let output = FileHandle(fileDescriptor: outFD, closeOnDealloc: true)
        defer { try? output.close() }
        for entry in index.models {
            if cancellation.isCancelled { throw NativeISOExtraction.Failure.cancelled }
            guard let bytes = retained[entry.id], bytes.count == entry.bytes else {
                throw NativeISOExtraction.Failure.invalid("Missing held resource during update.")
            }
            try output.write(contentsOf: bytes)
        }
        try output.write(contentsOf: tail); try output.synchronize(); try output.close()
        let verification = try FileHandle(forReadingFrom: candidate)
        defer { try? verification.close() }
        _ = try restore(index, from: verification, cancellation: cancellation)
        guard !cancellation.isCancelled else { throw NativeISOExtraction.Failure.cancelled }
        guard Darwin.rename(candidate.path, current.path) == 0 else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
        return index
    }

    static func readPickupDistances(for index: Index, from iso: URL, into directory: URL,
                                    cancellation: NativeISOExtraction.Cancellation) throws -> [Int: Float]? {
        let ids = Set(index.models.map(\.id))
        var distances = index.pickupDrawDistances ?? [:]
        for path in ["data/default.ide", "data/maps/generic/dynamic.ide"] {
            guard let data = try readConfiguration(path, from: iso, into: directory, cancellation: cancellation) else { continue }
            let rows = try NativeWorldPlacement.pickupDrawDistances(data, path: path) { source, model, texture in
                let id: Int
                if let held = heldWeaponID(sourceModel: source) { id = held }
                else if source == 371 { id = 46 }
                else if source == jetpackModelID || NativeOriginalZoneInitialization.Goodie.matching(model: source) != nil { id = source }
                else { return nil }
                guard ids.contains(id), names[id] == model, dictionary(for: id, name: model) == texture else { return nil }
                return id
            }
            for (id, value) in rows where distances[id] == nil { distances[id] = value }
        }
        return distances.isEmpty ? nil : distances
    }

    static func updatingPickupDistances(for index: Index, from iso: URL, into directory: URL,
                                        cancellation: NativeISOExtraction.Cancellation) throws -> [Int: Float]? {
        guard let expected = index.configuration,
              let data = try readConfiguration(tablePath, from: iso, into: directory, cancellation: cancellation),
              data.count == expected.bytes, NativeISORegionInstallation.digest(data) == expected.sha256 else { return nil }
        let distances = try readPickupDistances(for: index, from: iso, into: directory, cancellation: cancellation)
        return distances == index.pickupDrawDistances ? nil : distances
    }

    private static func readConfiguration(_ path: String, from iso: URL, into directory: URL,
                                          cancellation: NativeISOExtraction.Cancellation) throws -> Data? {
        let stage = directory.appendingPathComponent("weapon-config", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: stage) }
        return try NativeISOExtraction.withCoordinatedRead(of: iso) { source in
            let reader = try NativeISOExtraction(source: source, cancellation: cancellation)
            let matches = reader.entries.filter { $0.path.lowercased() == path }
            guard let entry = matches.first else { return nil }
            guard matches.count == 1, entry.source == .cabinet, (1...UInt64(tableLimit)).contains(entry.bytes) else {
                throw NativeISOExtraction.Failure.invalid("Ambiguous or oversized original weapon configuration.")
            }
            try reader.extract(indices: [entry.index], to: stage)
            let bytes = try Data(contentsOf: stage.appendingPathComponent(entry.path))
            guard bytes.count == entry.bytes else { throw NativeISOExtraction.Failure.invalid("Truncated original weapon configuration.") }
            return bytes
        }
    }

    static func decodeFirearms(_ data: Data, installed: Set<Int>) throws -> [Int: [Firearm]] {
        let invalid = NativeISOExtraction.Failure.invalid("Invalid original weapon data.")
        guard (1...tableLimit).contains(data.count), let text = String(data: data, encoding: .isoLatin1) else { throw invalid }
        // The percent rows carry reload-state times in milliseconds, not
        // animation frames. Keep their source ordering separate from clips.
        var reloadMarks: [String: [Int]] = [:]
        for line in text.split(whereSeparator: \.isNewline) {
            let fields = line.prefix(while: { $0 != "#" }).split(whereSeparator: \.isWhitespace)
            guard fields.first == "%" else { continue }
            guard fields.count >= 10, (1...20).contains(fields[1].utf8.count),
                  fields[1].utf8.allSatisfy({ (97...122).contains($0) || (48...57).contains($0) || $0 == 95 }),
                  fields[2...5].allSatisfy({ Double($0).map { $0.isFinite && (-20...20).contains($0) } == true }),
                  reloadMarks[String(fields[1])] == nil else { throw invalid }
            let marks = fields[6...9].compactMap { Int($0) }
            guard marks.count == 4, marks.allSatisfy({ (0...Int(UInt16.max)).contains($0) }) else { throw invalid }
            reloadMarks[String(fields[1])] = marks
        }
        var rows: [Int: [Firearm]] = [:]
        for line in text.split(whereSeparator: \.isNewline) {
            let fields = line.prefix(while: { $0 != "#" }).split(whereSeparator: \.isWhitespace)
            guard fields.count >= 6, fields[0] == "$", let modelID = Int(fields[5]),
                  let id = weaponByModel[modelID], installed.contains(id),
                  let model = names[id] else { continue }
            let expectedKind = projectileInventoryIDs.contains(id) ? "PROJECTILE"
                : id == 40 ? "USE" : [37, 41, 42].contains(id) ? "AREA_EFFECT" : "INSTANT_HIT"
            guard fields[2] == Substring(expectedKind) else { throw invalid }
            guard fields.count >= 26, let skill = Int(fields[14]), (0...3).contains(skill),
                  let requiredStat = Int(fields[15]), (0...Int(UInt16.max)).contains(requiredStat),
                  let slot = Int(fields[7]), (1..<13).contains(slot),
                  let targetRange = Float(fields[3]), (0...500).contains(targetRange),
                  let range = Float(fields[4]), (1...500).contains(range),
                  let capacity = Int(fields[9]), (1...9_999).contains(capacity),
                  let damage = Float(fields[10]), (0...1_000).contains(damage),
                  let accuracy = Double(fields[16]), (0...20).contains(accuracy),
                  let moveSpeed = Double(fields[17]), (0...5).contains(moveSpeed),
                  let x = Float(fields[11]), let y = Float(fields[12]), let z = Float(fields[13]),
                  [x, y, z].allSatisfy({ (-10...10).contains($0) }),
                  let start = Int32(fields[18]), let end = Int32(fields[19]), let fire = Int32(fields[20]),
                  (0..<end).contains(start), (start...end).contains(fire), end <= 300,
                  let crouchStart = Int32(fields[21]), let crouchEnd = Int32(fields[22]), let crouchFire = Int32(fields[23]),
                  (0..<crouchEnd).contains(crouchStart), (crouchStart...crouchEnd).contains(crouchFire), crouchEnd <= 300,
                  let breakout = Int32(fields[24]), (0...600).contains(breakout),
                  (1...20).contains(fields[8].utf8.count), fields[8].utf8.allSatisfy({ (97...122).contains($0) || (48...57).contains($0) || $0 == 95 }),
                  let flags = UInt32(fields[25], radix: 16), rows[id]?.contains(where: { $0.skill == skill }) != true else {
                throw invalid
            }
            let reloadDelay: Double
            if flags & 0x1000 != 0 { reloadDelay = flags & 0x0800 != 0 ? 2 : 1 }
            else if flags & 0x8000 != 0 { reloadDelay = 1 }
            else {
                let marks = reloadMarks[String(fields[8])] ?? reloadMarks["python"] ?? [0, 0, 0, 0]
                let milliseconds = [0, 2, 1, 3].map { marks[$0] + 100 }.first { $0 > 400 } ?? 400
                reloadDelay = Double(milliseconds) / 1000
            }
            guard reloadDelay <= 60 else { throw invalid }
            let name = fields[1].split(separator: "_").map { $0.capitalized }.joined(separator: " ")
            rows[id, default: []].append(.init(id: id, name: name, model: model, animationGroup: String(fields[8]), slot: slot, skill: skill, requiredStat: requiredStat, range: range,
                                               targetRange: targetRange, offset: SIMD3(x, y, z), capacity: capacity, damage: damage, accuracy: accuracy,
                                               loopFrames: SIMD3(start, end, fire), crouchFrames: SIMD3(crouchStart, crouchEnd, crouchFire),
                                               breakoutFrame: breakout, moveSpeed: moveSpeed, flags: flags,
                                               fireKind: expectedKind, originalReloadDelay: reloadDelay))
        }
        guard Set(rows.keys) == installed.intersection(weaponByModel.values),
              rows.values.allSatisfy({ $0.contains(where: { $0.skill == 1 }) }) else { throw invalid }
        return rows
    }

    static func restore(_ index: Index, from input: FileHandle,
                        cancellation: NativeISOExtraction.Cancellation?) throws -> Installed {
        _ = try index.size()
        var installed = Installed()
        installed.pickupDrawDistances = index.pickupDrawDistances ?? [:]
        for entry in index.models {
            if cancellation?.isCancelled == true { throw NativeISOExtraction.Failure.cancelled }
            guard let name = names[entry.id] else { throw NativeISOExtraction.Failure.invalid("Unknown original held model.") }
            let pair = try NativeISOModelInstallation.readReceipt(from: input, fileSize: Int64(entry.bytes),
                                                                 modelPath: "models/gta3.img/\(name).dff",
                                                                 texturePath: "models/gta3.img/\(dictionary(for: entry.id, name: name)).txd",
                                                                 cancellation: cancellation, excludeFlashFrames: entry.id != jetpackModelID)
            guard pair.manifest.modelSHA256 == entry.dffSHA256, pair.manifest.textureSHA256 == entry.txdSHA256 else {
                throw NativeISOExtraction.Failure.invalid("Original held model source does not match its catalog.")
            }
            if entry.id == jetpackModelID {
                let frames = pair.model.frames
                guard frames.count == 3, frames[0].parent == -1, frames[0].name?.lowercased() == name,
                      frames.dropFirst().allSatisfy({ $0.parent == 0 }),
                      Set(frames.dropFirst().compactMap { $0.name?.lowercased() }) == ["jetball1", "jetball2"],
                      pair.plan.instances.count == 3 else {
                    throw NativeISOExtraction.Failure.invalid("The original jetpack rig is incomplete.")
                }
                let binding = pair.plan.instances.map { pair.model.atomics[$0.sourceAtomic].frame }
                guard Set(binding) == [0, 1, 2] else {
                    throw NativeISOExtraction.Failure.invalid("The original jetpack lost one of its articulated parts.")
                }
                installed.jetpack = Jetpack(plan: pair.plan, frames: frames, frameByInstance: binding)
                continue
            }
            if NativeOriginalZoneInitialization.Goodie.matching(model: entry.id) != nil {
                installed.goodies[entry.id] = pair.plan
                continue
            }
            installed.plans[entry.id] = pair.plan
            installed.flashes[entry.id] = try NativeISOModelInstallation.prepareWeaponFlash(pair.model, textures: pair.textures)
            if let texture = pair.textures.textures.first(where: { $0.lookupName == name + "icon" }),
               let mip = texture.mipLevels.first, mip.width == 64, mip.height == 64, let pixels = mip.rgba8 {
                installed.icons[entry.id] = try NativeOriginalGameplayHUD.image(pixels, width: mip.width, height: mip.height)
            }
        }
        func verifiedBytes(_ entry: Table, name: String) throws -> Data {
            if cancellation?.isCancelled == true { throw NativeISOExtraction.Failure.cancelled }
            let bytes = try NativeISORegionInstallation.exact(entry.bytes, from: input)
            guard NativeISORegionInstallation.digest(bytes) == entry.sha256 else {
                throw NativeISOExtraction.Failure.invalid("Original " + name + " checksum mismatch.")
            }
            return bytes
        }
        var configuration: Data?
        if let entry = index.configuration {
            let bytes = try verifiedBytes(entry, name: "firearm configuration")
            configuration = bytes
            installed.rows = try decodeFirearms(bytes, installed: Set(installed.plans.keys))
        }
        if let source = index.canopy {
            let model = try NativeRenderWareDFF.decode(verifiedBytes(source.clump, name: "parachute clump"))
            let textures = try NativeRenderWareTXD.decode(verifiedBytes(source.dictionary, name: "parachute texture"))
            installed.canopy = try NativeRenderWarePedModel.prepare(dff: model, txd: textures, allowAccessory: true)
        }
        if let entry = index.unarmedMelee {
            let bytes = try verifiedBytes(entry, name: "melee configuration")
            installed.unarmedMelee = try .init(bytes)
            installed.fightingStyles = try .init(meleeData:bytes)
            if let configuration {
                installed.originalMelee = try NativeMeleeDefinitions.OriginalWeapons(weaponData: configuration,
                    meleeData: bytes, installed: Set(installed.plans.keys)).weapons
            }
        }
        return installed
    }
}
