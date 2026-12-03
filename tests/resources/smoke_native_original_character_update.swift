// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

/// The caller supplies an isolated copy of a genuine older ISO installation.
@main enum OriginalCharacterUpdateSmoke {
    static func main() throws {
        let paths = CommandLine.arguments.dropFirst().map { URL(fileURLWithPath: $0) }
        precondition(paths.count == 2, "Supply the original ISO and an isolated older installed world.")
        let iso = paths[0], root = paths[1]
        let stampURL = root.appendingPathComponent(".isolated-character-update-test")
        precondition(tryMarker(stampURL), "This test requires its own isolated installation.")
        let store = NativeResourceStore(root: root)
        let target = root.appendingPathComponent(NativeISORegionInstallation.receiptName)
        let manager = FileManager.default
        func inode() throws -> UInt64 {
            let values = try manager.attributesOfItem(atPath: target.path)
            return (values[.systemFileNumber] as! NSNumber).uint64Value
        }
        let previous = try inode()
        precondition(NativeISOGeographicSection.hasOlderInstalledCharacterCatalog(in: root))
        let missing = root.appendingPathComponent("absent-input.iso")
        let stop = NativeISOExtraction.Cancellation()
        stop.cancel()
        do {
            try NativeISOGeographicSection.updateInstalledPedestrians(from: iso, store: store, cancellation: stop, progress: { _ in })
            fatalError("Cancelled repair published a world")
        } catch NativeISOExtraction.Failure.cancelled { }
        let afterCancel = try inode()
        precondition(previous == afterCancel)
        do {
            try NativeISOGeographicSection.updateInstalledPedestrians(from: missing, store: store,
                cancellation: .init(), progress: { _ in })
            fatalError("Updating the older installation succeeded without the selected source")
        } catch { }
        let afterMissing = try inode()
        precondition(previous == afterMissing)
        try NativeISOGeographicSection.updateInstalledPedestrians(from: iso, store: store, cancellation: .init(),
            progress: { print($0); fflush(stdout) })
        let updated = try inode()
        precondition(previous != updated && !NativeISOGeographicSection.hasOlderInstalledCharacterCatalog(in: root))
        try NativeISOGeographicSection.updateInstalledPedestrians(from: missing, store: store, cancellation: .init(),
            progress: { print($0) })
        let afterRetry = try inode()
        precondition(updated == afterRetry)
        let reopened = NativeResourceStore(root: root)
        guard let world = try NativeISORegionInstallation.loadWalkingCoverage(from: reopened, pagingGeometry: true),
              world.hasCompleteExteriorReceipts, world.pedestrianPages.count == 298,
              let ken = world.pedestrianPages[290], let truth = world.pedestrianPages[1] else {
            fatalError("Character upgrade did not reopen in the complete original world")
        }
        let kenPlan = try ken.load()
        let truthPlan = try truth.load()
        precondition(Set(kenPlan.model.textures.map(\.lookupName)) == ["rose","rosenberg"] && !truthPlan.skeleton.bones.isEmpty)
        print("Verified atomic character update, same-install retry and offline reopen with", world.pedestrianPages.count, "original characters.")
    }
    private static func tryMarker(_ url: URL) -> Bool {
        (try? String(contentsOf: url, encoding: .utf8)) == "isolated original character update\n"
    }
}
