// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

extension NativeISOGeographicSection {
    static func probeRoomUpgrade(source: URL, iso: URL, exterior: URL, interior: URL, scratch: URL) throws {
        let input = try openCell(source.appendingPathComponent(Section.receiptName))
        defer { try? input.close() }
        let length = try input.seekToEnd()
        try input.seek(toOffset: 0)
        let header = try primaryIndex(input, length: Int64(length))
        let primary = try JSONDecoder().decode(Manifest.self, from: header)
        let offset = try input.offset() + UInt64(primary.loadingArtwork?.bytes ?? 0)
            + UInt64(modelSources(in: primary).reduce(0) { $0 + $1.1 })
        try input.seek(toOffset: offset)
        let avatar = try Section.exact(primary.avatarBytes, from: input)
        precondition(Section.digest(avatar) == primary.avatarSHA256)
        let missing = Section.OriginalInterior.additional.filter { primary.additionalInteriorReceipts?[$0.id] == nil }
        precondition(!missing.isEmpty && primary.houseReceipt != nil && primary.barberReceipt != nil)
        let base = ConvertedBase(primary: primary, avatar: avatar)
        let stage = scratch.appendingPathComponent("retained-conversion", isDirectory: true)
        try FileManager.default.createDirectory(at: stage, withIntermediateDirectories: false)
        let store = NativeResourceStore(root: scratch.appendingPathComponent("store", isDirectory: true))
        try FileManager.default.createDirectory(at: store.root.appendingPathComponent("staging"), withIntermediateDirectories: true)
        try saveAssemblyRecord(base, to: stage.appendingPathComponent(convertedBaseName), limit: assemblyPlanLimit)
        let originalBase = try Data(contentsOf: stage.appendingPathComponent(convertedBaseName))
        let archive = try NativeISOArchiveModel(archive: exterior)
        let inside = try NativeISOArchiveModel(archive: interior)
        let cancelled = NativeISOExtraction.Cancellation()
        do {
            _ = try addingSupportedInteriors(to: base, from: iso, archive: archive, interiorArchive: inside,
                stage: stage, scratch: scratch, store: store, cancellation: cancelled, progress: { message in
                    if message.hasPrefix("Converting original interior model") { cancelled.cancel() }
                })
            preconditionFailure("Cancelled room conversion was accepted")
        } catch NativeISOExtraction.Failure.cancelled { }
        let afterCancel = try Data(contentsOf: stage.appendingPathComponent(convertedBaseName))
        precondition(afterCancel == originalBase)
        precondition(missing.allSatisfy { !FileManager.default.fileExists(atPath: stage.appendingPathComponent($0.filename).path) })
        print("PASS canceled original-room upgrade preserved the earlier conversion record")
        let updated = try addingSupportedInteriors(to: base, from: iso, archive: archive, interiorArchive: inside,
            stage: stage, scratch: scratch, store: store, cancellation: .init(), progress: { print($0) })
        precondition(missing.allSatisfy { updated.primary.additionalInteriorReceipts?[$0.id]?.isValid == true })
        var restored = updated.primary
        restored.additionalInteriorReceipts = primary.additionalInteriorReceipts
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        let restoredHeader = try encoder.encode(restored)
        let originalHeader = try encoder.encode(primary)
        precondition(restoredHeader == originalHeader)
        precondition(updated.avatar == avatar)
        let reopened = try readAssemblyRecord(ConvertedBase.self, from: stage.appendingPathComponent(convertedBaseName), limit: assemblyPlanLimit)
        precondition(reopened.primary.additionalInteriorReceipts == updated.primary.additionalInteriorReceipts)
        let prior = try Data(contentsOf: stage.appendingPathComponent(convertedBaseName))
        let retry = NativeISOExtraction.Cancellation(); retry.cancel()
        let same = try addingSupportedInteriors(to: reopened, from: iso, archive: archive, interiorArchive: inside,
            stage: stage, scratch: scratch, store: store, cancellation: retry,
            progress: { _ in preconditionFailure("Already completed rooms were converted again") })
        precondition(same.primary.additionalInteriorReceipts == updated.primary.additionalInteriorReceipts)
        let afterRetry = try Data(contentsOf: stage.appendingPathComponent(convertedBaseName))
        precondition(afterRetry == prior)
        for original in missing {
            guard let room = try Section.loadOriginalInterior(from: NativeResourceStore(root: stage), original: original) else {
                throw fail("Added original room did not reopen")
            }
            precondition(original.placementCount.contains(room.instances.count) &&
                room.interiorDoors?.exteriorDoors.count == original.exteriorDoorCount)
            if original.id == Section.OriginalInterior.changingRoom.id {
                precondition(room.sourceSlots == [120, 121, 122, 123, 128, 129, 130, 131, 137, 138, 139, 140])
                precondition(room.instances.map(\.modelID) == [2087, 2103, 2406, 2295, 2074, 18088, 1567, 2295, 2654, 2689, 2689, 2689])
                precondition(room.collisions[18088]?.hasCollisionVolumes == true)
                precondition(room.interiorDoors?.interior.exit == SIMD3<Float>(255.137, -41.5322, 1001.07))
                precondition(room.interiorDoors?.exteriorDoors.isEmpty == true)
            }
        }
        print("PASS original resumed conversion gained \(missing.count) rooms, retained prior metadata and avatar, and skipped duplicate work")
    }
}

@main enum UpgradeProbe {
    static func main() throws {
        let args = CommandLine.arguments.dropFirst().map { URL(fileURLWithPath: $0) }
        precondition(args.count == 5)
        try NativeISOGeographicSection.probeRoomUpgrade(source: args[0], iso: args[1], exterior: args[2], interior: args[3], scratch: args[4])
    }
}
