// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

/// Supply an isolated pre-range world directory, plus its compatible original ISO for the update.
@main enum PickupRangesSmoke {
    static func main() throws {
        let args = CommandLine.arguments
        precondition(args.count == 2 || args.count == 3)
        let root = URL(fileURLWithPath: args[1])
        let marker = try String(contentsOf: root.appendingPathComponent(".isolated-pickup-range-test"), encoding: .utf8)
        precondition(marker == "original pickup ranges\n")
        let file = root.appendingPathComponent(NativeISORegionInstallation.receiptName)
        if args.count == 3 {
            precondition(NativeISOGeographicSection.hasOlderInstalledCharacterCatalog(in: root),
                         "Game Files hid the original gameplay update")
            let iso = URL(fileURLWithPath: args[2])
            let store = NativeResourceStore(root: root)
            func update() throws {
                try NativeISOGeographicSection.updateInstalledCombat(from: iso, store: store, cancellation: .init()) { print($0) }
            }
            func stamp() throws -> NativeRawResourceFileStamp {
                let input = try FileHandle(forReadingFrom: file)
                defer { try? input.close() }
                return try .read(input.fileDescriptor)
            }
            try update()
            let installed = try stamp()
            try update()
            let repeated = try stamp()
            precondition(installed == repeated, "A repeated update rewrote the world")
        }
        precondition(!NativeISOGeographicSection.hasOlderInstalledCharacterCatalog(in: root),
                     "Game Files still offers the applied original gameplay update")
        let input = try FileHandle(forReadingFrom: file)
        defer { try? input.close() }
        let size = try input.seekToEnd()
        try input.seek(toOffset: 0)
        let magic = try input.read(upToCount: 8)
        precondition(magic == NativeISOGeographicSection.magic)
        let world = try NativeISOGeographicSection.read(from: input, length: Int64(size), cancellation: .init(),
                                                         pagingGeometry: true, published: true)
        let distances = world.weaponAssets.pickupDrawDistances
        precondition(distances[22] == 30 && distances[38] == 50 && distances[370] == 100)
        precondition(distances[1240] == 100 && distances[1242] == 100)
        print("PASS restored original IDE pickup distances for \(distances.count) installed models")
    }
}
