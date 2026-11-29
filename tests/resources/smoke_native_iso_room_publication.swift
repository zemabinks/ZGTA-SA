// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

extension NativeISOGeographicSection {
    static func probeRoomPublication(root: URL, scratch: URL) throws {
        let target = root.appendingPathComponent(Section.receiptName)
        let store = NativeResourceStore(root: root)
        let stages = try worldStages(in: root.appendingPathComponent("staging"))
        let stage = try stages.first { candidate in
            guard stagedResumeSource(candidate) != nil,
                  let base = try? readAssemblyRecord(ConvertedBase.self, from: candidate.appendingPathComponent(convertedBaseName), limit: assemblyPlanLimit) else { return false }
            return base.primary.additionalInteriorReceipts?[Section.OriginalInterior.sharedBarber.id] != nil
        }.unwrap("No completed room fixture")
        let converted = stage.appendingPathComponent(convertedBaseName)
        let sectors = convertedSectorsURL(0, stage: stage)
        let sourceRoom = stage.appendingPathComponent(Section.OriginalInterior.sharedBarber.filename)
        let checkpoint = try Data(contentsOf: converted)
        let batch = try Data(contentsOf: sectors)
        let roomStamp = try installedReceiptStamp(at: sourceRoom)
        let originalStamp = try installedReceiptStamp(at: target)
        precondition(hasStagedRoomUpdates(in: root))
        let cancellation = NativeISOExtraction.Cancellation()
        do {
            _ = try finishStagedRoomUpdate(in: store, pagingGeometry: true, cancellation: cancellation, progress: { text in
                if text.hasPrefix("Verifying world sector") { cancellation.cancel() }
            })
            preconditionFailure("Canceled room publication succeeded")
        } catch NativeISOExtraction.Failure.cancelled { }
        let canceledStamp = try installedReceiptStamp(at: target)
        precondition(canceledStamp == originalStamp)
        let canceledCheckpoint = try Data(contentsOf: converted)
        precondition(canceledCheckpoint == checkpoint)
        print("PASS cancellation preserved active world and source conversion checkpoint")
        let baseline = scratch.appendingPathComponent("baseline-world")
        func clone(_ source: URL, to destination: URL) throws {
            let process = Process(); process.executableURL = URL(fileURLWithPath: "/bin/cp")
            process.arguments = ["-c", "-p", source.path, destination.path]
            try process.run(); process.waitUntilExit()
            guard process.terminationStatus == 0 else { throw fail("Test clone failed") }
        }
        try clone(target, to: baseline)
        var replaced = false
        do {
            _ = try finishStagedRoomUpdate(in: store, pagingGeometry: true, cancellation: .init(), progress: { text in
                if !replaced, text.hasPrefix("Verifying world sector") {
                    do {
                        let alternate = scratch.appendingPathComponent("concurrent-world")
                        try clone(baseline, to: alternate)
                        guard Darwin.rename(alternate.path, target.path) == 0 else { throw posixError() }
                        replaced = true
                    } catch { preconditionFailure("Could not simulate concurrent publication: \(error)") }
                }
            })
            preconditionFailure("An outdated room publication replaced a newer world")
        } catch NativeISOExtraction.Failure.invalid(let detail) {
            precondition(replaced && detail.contains("changed"))
        }
        precondition(hasStagedRoomUpdates(in: root))
        print("PASS stale room publication rejected a concurrent installation change")
        let region = try finishStagedRoomUpdate(in: store, pagingGeometry: true, cancellation: .init(), progress: { _ in })
        guard let receipt = region.receipt(for: .sharedBarber),
              let room = try Section.loadOriginalInterior(from: store, receipt: receipt, original: .sharedBarber, pagingGeometry: true) else {
            throw fail("Published room did not reopen")
        }
        precondition(region.hasCompleteExteriorReceipts && room.instances.count == 28 && room.interiorDoors?.exteriorDoors.count == 5)
        let finalCheckpoint = try Data(contentsOf: converted)
        let finalBatch = try Data(contentsOf: sectors)
        let finalRoomStamp = try installedReceiptStamp(at: sourceRoom)
        precondition(finalCheckpoint == checkpoint && finalBatch == batch && finalRoomStamp == roomStamp)
        precondition(!hasStagedRoomUpdates(in: root))
        let cold = try Section.loadWalkingCoverage(from: store, pagingGeometry: true)
        precondition(cold?.receipt(for: .sharedBarber) == receipt)
        print("PASS cold installed world includes the original room and keeps the reusable conversion and sector batch")
    }
}

private extension Optional {
    func unwrap(_ reason: String) throws -> Wrapped {
        guard let self else { throw NativeISOExtraction.Failure.invalid(reason) }
        return self
    }
}

@main enum Probe {
    static func main() throws {
        let args = CommandLine.arguments.dropFirst().map { URL(fileURLWithPath: $0) }
        precondition(args.count == 2)
        try NativeISOGeographicSection.probeRoomPublication(root: args[0], scratch: args[1])
    }
}
