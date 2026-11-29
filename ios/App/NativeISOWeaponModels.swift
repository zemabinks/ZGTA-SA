// SPDX-License-Identifier: AGPL-3.0-only
import CoreGraphics
import Darwin
import Foundation

/// Verified original handheld models in the same transaction as the playable
/// section. Weapon inventory and firing authority remain with the active game.
enum NativeISOWeaponModels {
    private static let names = [
        22: "colt45", 23: "silenced", 24: "desert_eagle", 25: "chromegun",
        26: "sawnoff", 27: "shotgspa", 28: "micro_uzi", 29: "mp5lng", 30: "ak47",
        31: "m4", 32: "tec9", 33: "cuntgun", 34: "sniper", 46: "gun_para",
        jetpackModelID: "jetpack"
    ]
    private static let jetpackModelID = 370
    private static let payloadLimit = 12 << 20
    static let filename = "original-held-models-v1"
    private static let tablePath = "data/weapon.dat"
    private static let meleePath = "data/melee.dat"
    private static let tableLimit = 64 << 10
    private static let weaponByModel = [346: 22, 347: 23, 348: 24, 349: 25, 350: 26, 351: 27, 352: 28,
                                        353: 29, 355: 30, 356: 31, 372: 32, 357: 33, 358: 34]

    static func firearmID(sourceModel: Int) -> Int? { weaponByModel[sourceModel] }

    struct Firearm {
        let id: Int
        let name: String
        let model: String
        let animationGroup: String
        let slot: Int
        let skill: Int
        let range: Float
        let offset: SIMD3<Float>
        let capacity: Int
        let damage: Float
        let accuracy: Double
        let loopFrames: SIMD3<Int32>
        let crouchFrames: SIMD3<Int32>
        let breakoutFrame: Int32
        let moveSpeed: Double
        let flags: UInt32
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
            case "colt45":
                clips = ["colt45/colt45_fire", "colt45/colt45_crouchfire", "colt45/colt45_reload", "colt45/colt45_crouchreload"]
            case "sawnoff":
                clips = ["colt45/colt45_fire", "colt45/colt45_crouchfire", "colt45/sawnoff_reload", "colt45/colt45_crouchreload"]
            case "silenced":
                clips = ["silenced/silence_fire", "silenced/silencecrouchfire", "silenced/silence_reload", "silenced/crouchreload"]
            case "shotgun":
                clips = ["shotgun/shotgun_fire", "shotgun/shotgun_crouchfire"]
            case "rifle", "sniper":
                // The sniper association uses the rifle IFP for its firing
                // poses. The separate sniper IFP contains only a static pose.
                clips = ["rifle/rifle_fire", "rifle/rifle_crouchfire", "rifle/rifle_load", "rifle/rifle_crouchload"]
            case "python", "buddy", "uzi":
                clips = ["fire", "crouchfire", "reload", "crouchreload"].map { animationGroup + "/" + animationGroup + "_" + $0 }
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
        var rows: [Int: [Firearm]] = [:]
        var icons: [Int: CGImage] = [:]
        var jetpack: Jetpack?
        var canopy: NativeRenderWarePedModel.Plan?
        var unarmedMelee: NativeMeleeDefinitions.OriginalUnarmed?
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

        func size() throws -> Int {
            let ids = models.map(\.id)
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
            guard try archive.containsSourcePair(modelName: name, textureName: name) else { continue }
            let source = try archive.sourcePair(modelName: name, textureName: name, cancellation: cancellation)
            let modelFile = directory.appendingPathComponent("weapon-\(id).pair")
            defer { try? FileManager.default.removeItem(at: modelFile) }
            try NativeISOModelInstallation.writeReceipt(dff: source.dff, txd: source.txd, to: modelFile,
                                                        modelPath: "models/gta3.img/\(name).dff",
                                                        texturePath: "models/gta3.img/\(name).txd",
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
        let index = Index(models: entries, configuration: configuration.map(Table.init),
                          canopy: canopy.map { CanopySource(clump: Table($0.dff), dictionary: Table($0.txd)) },
                          unarmedMelee: melee.map(Table.init))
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
        var rows: [Int: [Firearm]] = [:]
        for line in text.split(whereSeparator: \.isNewline) {
            let fields = line.prefix(while: { $0 != "#" }).split(whereSeparator: \.isWhitespace)
            guard fields.count >= 6, fields[0] == "$", let modelID = Int(fields[5]),
                  let id = weaponByModel[modelID], installed.contains(id), fields[2] == "INSTANT_HIT",
                  let model = names[id] else { continue }
            guard fields.count >= 26, let skill = Int(fields[14]), (0...3).contains(skill),
                  let slot = Int(fields[7]), (1..<13).contains(slot),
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
            let name = fields[1].split(separator: "_").map { $0.capitalized }.joined(separator: " ")
            rows[id, default: []].append(.init(id: id, name: name, model: model, animationGroup: String(fields[8]), slot: slot, skill: skill, range: range,
                                               offset: SIMD3(x, y, z), capacity: capacity, damage: damage, accuracy: accuracy,
                                               loopFrames: SIMD3(start, end, fire), crouchFrames: SIMD3(crouchStart, crouchEnd, crouchFire),
                                               breakoutFrame: breakout, moveSpeed: moveSpeed, flags: flags))
        }
        guard Set(rows.keys) == installed.intersection(weaponByModel.values),
              rows.values.allSatisfy({ $0.contains(where: { $0.skill == 1 }) }) else { throw invalid }
        return rows
    }

    static func restore(_ index: Index, from input: FileHandle,
                        cancellation: NativeISOExtraction.Cancellation?) throws -> Installed {
        _ = try index.size()
        var installed = Installed()
        for entry in index.models {
            if cancellation?.isCancelled == true { throw NativeISOExtraction.Failure.cancelled }
            guard let name = names[entry.id] else { throw NativeISOExtraction.Failure.invalid("Unknown original held model.") }
            let pair = try NativeISOModelInstallation.readReceipt(from: input, fileSize: Int64(entry.bytes),
                                                                 modelPath: "models/gta3.img/\(name).dff",
                                                                 texturePath: "models/gta3.img/\(name).txd",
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
        if let entry = index.configuration {
            let bytes = try verifiedBytes(entry, name: "firearm configuration")
            installed.rows = try decodeFirearms(bytes, installed: Set(installed.plans.keys))
        }
        if let source = index.canopy {
            let model = try NativeRenderWareDFF.decode(verifiedBytes(source.clump, name: "parachute clump"))
            let textures = try NativeRenderWareTXD.decode(verifiedBytes(source.dictionary, name: "parachute texture"))
            installed.canopy = try NativeRenderWarePedModel.prepare(dff: model, txd: textures, allowAccessory: true)
        }
        if let entry = index.unarmedMelee {
            installed.unarmedMelee = try .init(verifiedBytes(entry, name: "melee configuration"))
        }
        return installed
    }
}
