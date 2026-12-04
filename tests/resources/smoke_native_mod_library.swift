// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

@main enum ModLibraryTest {
    static func main() throws {
        let fixtures = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let work = fixtures.appendingPathComponent("trial-\(UUID())", isDirectory: true)
        let root = work.appendingPathComponent("PersonalModelMods-v1", isDirectory: true)
        let baseResource = work.appendingPathComponent("base-resource.txt")
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: work) }
        let sentinel = Data("Base installation".utf8)
        try sentinel.write(to: baseResource)
        let library = NativePersonalModLibrary(root: root)
        func archive(_ name: String) -> URL { fixtures.appendingPathComponent(name + ".zip") }
        func pixel(_ package: NativePersonalModLibrary.Package) throws -> [UInt8] {
            let reopened = NativePersonalModLibrary(root: root)
            let plan = try reopened.model(package: package.id, pair: package.pairs[0].id)
            precondition(plan.draws.count == 1 && plan.textures.first?.name == "teal_grid")
            return Array(plan.textures.first!.mipLevels.first!.rgba8!.prefix(4))
        }
        let empty = try library.packages()
        precondition(empty.isEmpty)
        var progress: [Int] = []
        let imported = try library.install(archive("Authored Models"), progress: { done, _ in progress.append(done) })
        precondition(progress == [0, 1] && imported.pairs.count == 1 && imported.skippedFiles == 3)
        precondition(imported.pairs[0].path == "modloader/teal grid/marker.dff")
        let first = try pixel(imported)
        precondition(first == [20, 80, 160, 255])
        for bad in ["Corrupt", "Incomplete", "Wrong Texture"] {
            do {
                try library.install(archive(bad), replacing: imported.id)
                fatalError("An incomplete package replaced the installed resource")
            } catch NativeModZIP.Failure.checksum where bad == "Corrupt" {
            } catch NativePersonalModLibrary.Failure.noPairs where bad == "Incomplete" {
            } catch NativePersonalModLibrary.Failure.incompatible where bad == "Wrong Texture" {}
            let remaining = try library.packages()
            let restored = try pixel(imported)
            precondition(remaining.first?.generation == imported.generation && restored == first)
        }
        do {
            try library.install(archive("Replacement"), replacing: imported.id, isCancelled: { true })
            fatalError("A cancelled update replaced the installed resource")
        } catch NativePersonalModLibrary.Failure.cancelled {}
        let replacement = try library.install(archive("Replacement"), replacing: imported.id)
        let newPixel = try pixel(replacement)
        precondition(replacement.id == imported.id && replacement.generation != imported.generation && newPixel == [230, 210, 12, 255])
        let other = try library.install(archive("Stored"))
        precondition(other.id != replacement.id)
        try library.remove(replacement.id)
        let abandoned = root.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: abandoned, withIntermediateDirectories: false)
        let final = try NativePersonalModLibrary(root: root).packages()
        precondition(!FileManager.default.fileExists(atPath: abandoned.path))
        let finalPixel = try pixel(other)
        let base = try Data(contentsOf: baseResource)
        precondition(final.map(\.id) == [other.id] && finalPixel == first && base == sentinel)
        print("PASS ZIP import, cancellation, verified texture decode, atomic replacement, reopen and removal")
    }
}
