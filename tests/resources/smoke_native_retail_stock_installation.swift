// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

@main struct RetailStockInstallationAudit {
    static func main() throws {
        let disc = URL(fileURLWithPath: CommandLine.arguments[1])
        let parent = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
        let sandbox = parent.appendingPathComponent("retail-pack-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: sandbox, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: sandbox) }
        let cancellation = NativeISOExtraction.Cancellation()
        let world = try NativeWorldPlacement.importRegion(from: disc, placementPath: "data/maps/la/lae.ipl",
                                                          stagingParent: sandbox, cancellation: cancellation)
        let catalog = sandbox.appendingPathComponent("installed-stock", isDirectory: true)
        let install = NativeSAMPInstalledAddOn.RetailStock(folder: catalog)
        let ids = [1655, 1225, 980]
        for id in ids { try install.request(id) }
        precondition(try! install.requestedIDs() == Set(ids))
        let definitions = ids.map { world.definitions[$0]! }
        var report = [[String: Any]]()
        try NativeISOArchiveModel.withExtractedArchive(from: disc, stagingParent: sandbox, cancellation: cancellation) { archive in
            let collisions = try archive.collisionMatches(for: Set(definitions.map { $0.modelName.lowercased() }),
                                                          cancellation: cancellation)
            for row in definitions {
                let model = row.modelName.lowercased()
                guard let original = collisions.records[model], !collisions.ambiguous.contains(model) else {
                    throw NativeISOExtraction.Failure.invalid("Missing or ambiguous original collision for \(model).")
                }
                let pair = try archive.sourcePair(modelName: model, textureName: row.textureName, cancellation: cancellation)
                try install.install(row, pair: pair, collision: original.load(), scratch: sandbox, cancellation: cancellation)
                let reopened = NativeSAMPInstalledAddOn.RetailStock(folder: catalog)
                guard let asset = try reopened.load(row.modelID) else {
                    throw NativeISOExtraction.Failure.invalid("The verified stock object did not reopen.")
                }
                precondition(asset.plan.isComplete && asset.collisions.count == 1 && asset.collisions[0].hasCollisionVolumes)
                report.append(["id": row.modelID, "name": model, "preparedDraws": asset.plan.draws.count,
                               "authoredCollision": true, "persistentReceipt": true])
            }
        }
        precondition(try! install.requestedIDs().isEmpty)
        let changed = catalog.appendingPathComponent("object-1655.resource")
        var data = try Data(contentsOf: changed)
        data[data.count - 1] ^= 0x80
        try data.write(to: changed, options: .atomic)
        do {
            _ = try install.load(1655)
            fatalError("A corrupted original collision was loaded")
        } catch NativeISOExtraction.Failure.invalid { }
        precondition(try! install.load(1225) != nil)
        let result = try JSONSerialization.data(withJSONObject: ["verified": report, "changedCollisionRejected": true],
                                                 options: [.prettyPrinted, .sortedKeys])
        try result.write(to: parent.appendingPathComponent("retail-stock-installation.json"), options: .atomic)
        print(String(decoding: result, as: UTF8.self))
    }
}
