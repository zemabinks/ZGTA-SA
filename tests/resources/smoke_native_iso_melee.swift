// SPDX-License-Identifier: AGPL-3.0-only
// Owner-supplied acceptance; no original game content is bundled.
import Foundation
import Metal
import CryptoKit

@main enum OwnedMeleeAcceptance {
    static func stamp(_ url: URL) throws -> NativeRawResourceFileStamp {
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        return try NativeRawResourceFileStamp.read(file.fileDescriptor)
    }

    static func rejectInvalidRanges(original: Data, output: URL) throws {
        let headerSize = original.withUnsafeBytes { Int(UInt32(littleEndian: $0.loadUnaligned(fromByteOffset: 8, as: UInt32.self))) }
        let header = original[44..<(44 + headerSize)]
        for amount in [-1, Int.min, Int.max] {
            var document = try JSONSerialization.jsonObject(with: header) as! [String: Any]
            var models = document["models"] as! [[String: Any]]
            models[0]["dataBytes"] = amount
            document["models"] = models
            document.removeValue(forKey: "loadingArtwork")
            let data = try JSONSerialization.data(withJSONObject: document, options: [.sortedKeys])
            var envelope = Data("ZGTA-LA4".utf8)
            withUnsafeBytes(of: UInt32(data.count).littleEndian) { envelope.append(contentsOf: $0) }
            envelope.append(contentsOf: SHA256.hash(data: data)); envelope.append(data)
            let root = output.deletingLastPathComponent().appendingPathComponent("invalid-range-" + UUID().uuidString, isDirectory: true)
            let store = NativeResourceStore(root: root)
            let file = root.appendingPathComponent("installed-lae-section-v1.zgta")
            try envelope.write(to: file, options: .withoutOverwriting)
            do {
                try NativeISOGeographicSection.updateInstalledCombat(from: URL(fileURLWithPath: "/missing-owned-test.iso"),
                    store: store, cancellation: .init(), progress: { _ in })
                preconditionFailure("Invalid saved offsets reached conversion")
            } catch NativeISOExtraction.Failure.invalid(let message) {
                precondition(message.contains("Invalid saved combat resource range."), "Unexpected rejection owner: " + message)
            }
            let retained = try Data(contentsOf: file)
            precondition(retained == envelope, "A failed combat update changed the active receipt")
        }
        print("PASS negative and overflowing saved offsets reject before ISO access and preserve the active receipt")
    }

    static func repairLegacyHeld(iso: URL, archive: URL, output: URL) throws {
        let files = FileManager.default
        let work = output.deletingLastPathComponent().appendingPathComponent("legacy-held-" + UUID().uuidString, isDirectory: true)
        let prepared = work.appendingPathComponent("prepared", isDirectory: true)
        let legacy = work.appendingPathComponent("legacy", isDirectory: true)
        try files.createDirectory(at: prepared, withIntermediateDirectories: true)
        try files.createDirectory(at: legacy, withIntermediateDirectories: false)
        let source = try NativeISOArchiveModel(archive: archive)
        guard let index = try NativeISOWeaponModels.stage(archive: source, from: iso, into: prepared, cancellation: .init()) else {
            fatalError("Compatible original held models missing")
        }
        let old = NativeISOWeaponModels.Index(models: index.models)
        let oldSize = try old.size()
        let data = try Data(contentsOf: prepared.appendingPathComponent(NativeISOWeaponModels.filename)).prefix(oldSize)
        let target = legacy.appendingPathComponent(NativeISOWeaponModels.filename)
        try data.write(to: target, options: .withoutOverwriting)
        let original = try FileHandle(forReadingFrom: target)
        defer { try? original.close() }
        let readable = try NativeISOWeaponModels.restore(old, from: original, cancellation: nil)
        precondition(readable.rows.isEmpty && readable.unarmedMelee == nil && readable.originalMelee.isEmpty,
                     "The old optional-metadata format stopped reopening")
        let cancelled = NativeISOExtraction.Cancellation(); cancelled.cancel()
        do {
            _ = try NativeISOWeaponModels.addingRequiredModels(to: old, archive: source, from: iso,
                directory: legacy, cancellation: cancelled)
            preconditionFailure("Cancelled legacy metadata repair committed")
        } catch NativeISOExtraction.Failure.cancelled {}
        let afterCancelled = try Data(contentsOf: target)
        precondition(afterCancelled == data)
        let repaired = try NativeISOWeaponModels.addingRequiredModels(to: old, archive: source, from: iso,
            directory: legacy, cancellation: .init())
        let current = try FileHandle(forReadingFrom: target)
        defer { try? current.close() }
        let installed = try NativeISOWeaponModels.restore(repaired, from: current, cancellation: nil)
        precondition(installed.rows.count == 14 && installed.originalMelee.count == 16)
        precondition(repaired.models.map(\.id) == index.models.map(\.id))
        print("PASS old optional-metadata held format reopens, cancelled repair preserves it, matching owned ISO restores original firearm and melee configuration")
    }

    static func main() throws {
        let iso=URL(fileURLWithPath:CommandLine.arguments[1]), root=URL(fileURLWithPath:CommandLine.arguments[2])
        let output=URL(fileURLWithPath:CommandLine.arguments[3])
        let store=NativeResourceStore(root:root)
        let target=root.appendingPathComponent("installed-lae-section-v1.zgta")
        let before=try Data(contentsOf:target,options:.mappedIfSafe)
        try rejectInvalidRanges(original: before, output: output)
        if CommandLine.arguments.contains("--check-bounds-only") { return }
        if let index = CommandLine.arguments.firstIndex(of: "--legacy-archive"), index + 1 < CommandLine.arguments.count {
            try repairLegacyHeld(iso: iso, archive: URL(fileURLWithPath: CommandLine.arguments[index + 1]), output: output)
            if CommandLine.arguments.contains("--check-legacy-only") { return }
        }
        let cancellation=NativeISOExtraction.Cancellation(); cancellation.cancel()
        do {
            try NativeISOGeographicSection.updateInstalledCombat(from:iso,store:store,cancellation:cancellation,progress:{_ in})
            preconditionFailure("Cancelled upgrade committed")
        } catch NativeISOExtraction.Failure.cancelled {}
        let afterCancelled = try Data(contentsOf:target,options:.mappedIfSafe)
        precondition(afterCancelled == before)
        try NativeISOGeographicSection.updateInstalledCombat(from:iso,store:store,cancellation:.init(),progress:{ print($0);fflush(stdout) })
        guard let world=try NativeISORegionInstallation.loadWalkingCoverage(from:store,pagingGeometry:true,requirePlayableRecovery:true),
              let receipt=world.walkingAvatarReceipt, let device=MTLCreateSystemDefaultDevice() else { fatalError("Saved original world did not reopen") }
        guard let population = world.population,
              population.weaponPickupRevision == NativeOriginalPopulationTables.currentWeaponPickupRevision,
              let pickups = population.weaponPickups,
              let hospitals = population.hospitalRestarts, !hospitals.isEmpty else { fatalError("Original free-roam declarations did not reopen") }
        precondition(hospitals.allSatisfy { population.hospital(near: $0.position, unlockedCityProgress: 2) == $0 })
        let meleeModels = Set(NativeMeleeDefinitions.OriginalWeapons.modelIDs.keys)
        let ammoFree = pickups.filter { meleeModels.contains($0.model) }
        precondition(!ammoFree.isEmpty && ammoFree.allSatisfy { $0.ammunition == 1 })
        let updatedStamp = try stamp(target)
        var repeatedMessages: [String] = []
        try NativeISOGeographicSection.updateInstalledCombat(from: iso, store: store, cancellation: .init(),
            progress: { repeatedMessages.append($0) })
        let repeatedStamp = try stamp(target)
        precondition(repeatedStamp == updatedStamp, "An unchanged combat/pickup update rewrote verified resources")
        precondition(repeatedMessages == ["The installed combat resources and free-roam declarations are current."])
        let goodies = population.goodiePickups ?? []
        precondition(goodies.contains { $0.kind == .armour })
        var uploadedGoodies: [Int] = []
        for kind in NativeOriginalZoneInitialization.Goodie.allCases {
            guard let plan = world.weaponAssets.goodies[kind.model] else { fatalError("Missing original world pickup model") }
            let gpu = try NativeRenderWareModel.Uploaded(plan: plan, device: device)
            precondition(!gpu.plan.instances.isEmpty && !gpu.plan.textures.isEmpty)
            uploadedGoodies.append(kind.model)
        }
        let avatar=try NativeISOAvatarInstallation.restore(receipt)
        guard let minigun = world.installedFirearms[38]?.first(where: { $0.skill == 1 }),
              let plan = world.installedWeapons[38],
              let clips = minigun.animationClips(duration: avatar.library.duration(of:)) else {
            fatalError("Original minigun model/configuration/animation did not reopen")
        }
        precondition(minigun.model == "minigun" && minigun.slot == 7 && minigun.capacity == 500 &&
                     minigun.damage == 140 && minigun.loopFrames == SIMD3(11,12,11) &&
                     clips["fire"] == "flame/flame_fire" && clips["reload"] == nil)
        let heavyGPU = try NativeRenderWareModel.Uploaded(plan: plan, device: device)
        precondition(!heavyGPU.plan.instances.isEmpty && !heavyGPU.plan.textures.isEmpty)
        let metadata=world.weaponAssets.originalMelee
        precondition(metadata.count==16)
        var admitted:[Int]=[],uploaded:[Int]=[]
        for (id,weapon) in metadata.sorted(by:{$0.key<$1.key}) {
            if id != 0 {
                guard let plan=world.installedWeapons[id] else{fatalError("Missing original held model \(id)")}
                let gpu=try NativeRenderWareModel.Uploaded(plan:plan,device:device)
                precondition(!gpu.plan.instances.isEmpty)
                uploaded.append(id)
            }
            let animation=weapon.animation(duration:avatar.library.duration(of:))
            guard let animation else {fatalError("Original clips/markers rejected for \(id)")}
            precondition(weapon.definition.compatible(animation,duration:avatar.library.duration(of:)))
            admitted.append(id)
        }
        precondition(uploaded==Array(1...15) && admitted==Array(0...15))
        let report:[String:Any] = ["passed":true,"actualOwnedISO":true,"isolatedInstallation":true,
            "cancelPreservedPrimary":true,"reopenedSavedWorld":true,"uploadedOriginalModels":uploaded,
            "admittedOriginalMeleeProfiles":admitted,"sharedClips":avatar.library.clipCount,"originalMinigunUploaded":true,
            "originalPickupRecords":pickups.count,"ammoFreePickupRecords":ammoFree.count,
            "originalHospitalRestarts":hospitals.count,
            "originalGoodieRecords":goodies.count,"originalHealthRecords":goodies.filter { $0.kind == .health }.count,
            "uploadedOriginalGoodieModels":uploadedGoodies,
            "unchangedUpdateReusedPrimary":true,"notYetNormalNativeControls":true,"notRetailGameplayComparison":true]
        try JSONSerialization.data(withJSONObject:report,options:[.prettyPrinted,.sortedKeys]).write(to:output)
        print("PASS original ISO combat update, preserved base ranges, reopen, 15 original model/texture Metal uploads and 16 melee profiles including chainsaw held combos; retail contact behavior remains separate")
    }
}
