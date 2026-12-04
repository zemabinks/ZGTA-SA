// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

/// Run on an isolated copy of a pre-label original world with its optional effects omitted.
/// The three supplied discs expose neither optional family, vehicle text alone, then both.
@main enum VehicleTextUpdateSmoke {
    static func main() throws {
        let paths = CommandLine.arguments.dropFirst().map { URL(fileURLWithPath: $0) }
        precondition(paths.count == 1 || paths.count == 4)
        let root = paths[0]
        let marker = try String(contentsOf: root.appendingPathComponent(".isolated-vehicle-text-test"), encoding: .utf8)
        precondition(marker == "isolated vehicle text update\n")
        let store = NativeResourceStore(root: root)
        let file = root.appendingPathComponent(NativeISORegionInstallation.receiptName)

        func update(_ disc: URL) throws {
            try NativeISOGeographicSection.updateInstalledCombat(from: disc, store: store, cancellation: .init()) { print($0) }
        }
        func stamp() throws -> NativeRawResourceFileStamp {
            let handle = try FileHandle(forReadingFrom: file)
            defer { try? handle.close() }
            return try NativeRawResourceFileStamp.read(handle.fileDescriptor)
        }
        func checkWorld(hasEffects: Bool) throws {
            let handle = try FileHandle(forReadingFrom: file)
            defer { try? handle.close() }
            let size = try handle.seekToEnd()
            try handle.seek(toOffset: 0)
            let magic = try handle.read(upToCount: 8)
            precondition(magic == NativeISOGeographicSection.magic)
            let world = try NativeISOGeographicSection.read(from: handle, length: Int64(size), cancellation: .init(),
                pagingGeometry: true, published: true)
            let car = try world.installedVehicles[400] ?? world.vehiclePages[400]?.load()
            precondition(car?.displayName == "Landstalker")
            precondition((world.originalParticles != nil) == hasEffects)
        }
        if paths.count == 4 {
            try update(paths[1])
            let missing = try stamp()
            try update(paths[1])
            let repeated = try stamp()
            precondition(repeated == missing)
            try update(paths[2])
            try checkWorld(hasEffects: false)
            let named = try stamp()
            precondition(named != repeated)
            try update(paths[2])
            let unchanged = try stamp()
            precondition(unchanged == named)
            try update(paths[3])
        }
        try checkWorld(hasEffects: true)
        precondition(!NativeISOGeographicSection.hasOlderInstalledCharacterCatalog(in: root))
        print("PASS original vehicle name restored through the installed model and particle resources reopened")
    }
}
