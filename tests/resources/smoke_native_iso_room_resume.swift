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
        precondition(primary.additionalInteriorReceipts?[Section.OriginalInterior.sharedBarber.id] == nil)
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
        precondition(!FileManager.default.fileExists(atPath: stage.appendingPathComponent(Section.OriginalInterior.sharedBarber.filename).path))
        print("PASS canceled original-room upgrade preserved the earlier conversion record")
        let updated = try addingSupportedInteriors(to: base, from: iso, archive: archive, interiorArchive: inside,
            stage: stage, scratch: scratch, store: store, cancellation: .init(), progress: { print($0) })
        guard let added = updated.primary.additionalInteriorReceipts?[Section.OriginalInterior.sharedBarber.id] else {
            throw fail("The missing original room was not added")
        }
        var restored = updated.primary
        restored.additionalInteriorReceipts?.removeValue(forKey: Section.OriginalInterior.sharedBarber.id)
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        let restoredHeader = try encoder.encode(restored)
        let originalHeader = try encoder.encode(primary)
        precondition(restoredHeader == originalHeader)
        precondition(updated.avatar == avatar)
        let reopened = try readAssemblyRecord(ConvertedBase.self, from: stage.appendingPathComponent(convertedBaseName), limit: assemblyPlanLimit)
        precondition(reopened.primary.additionalInteriorReceipts?[Section.OriginalInterior.sharedBarber.id] == added)
        let prior = try Data(contentsOf: stage.appendingPathComponent(convertedBaseName))
        let retry = NativeISOExtraction.Cancellation(); retry.cancel()
        let same = try addingSupportedInteriors(to: reopened, from: iso, archive: archive, interiorArchive: inside,
            stage: stage, scratch: scratch, store: store, cancellation: retry,
            progress: { _ in preconditionFailure("Already completed rooms were converted again") })
        precondition(same.primary.additionalInteriorReceipts?[Section.OriginalInterior.sharedBarber.id] == added)
        let afterRetry = try Data(contentsOf: stage.appendingPathComponent(convertedBaseName))
        precondition(afterRetry == prior)
        guard let room = try Section.loadOriginalInterior(from: NativeResourceStore(root: stage), original: .sharedBarber) else {
            throw fail("Added original room did not reopen")
        }
        precondition(room.instances.count == 28 && room.interiorDoors?.exteriorDoors.count == 5)
        print("PASS original resumed conversion gained one room, retained prior metadata and avatar, and skipped duplicate work")
    }
}

@main enum UpgradeProbe {
    static func main() throws {
        let args = CommandLine.arguments.dropFirst().map { URL(fileURLWithPath: $0) }
        precondition(args.count == 5)
        try NativeISOGeographicSection.probeRoomUpgrade(source: args[0], iso: args[1], exterior: args[2], interior: args[3], scratch: args[4])
    }
}
