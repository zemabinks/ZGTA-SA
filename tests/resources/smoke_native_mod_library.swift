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
        func offlinePixel() throws -> [UInt8]? {
            let reopened = NativePersonalModLibrary(root: root)
            guard let source = try reopened.offlineModels().source(named: "MARKER") else { return nil }
            let plan = try source.plan()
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
        let beforeActivation = try offlinePixel()
        precondition(beforeActivation == nil)
        try library.setOfflineEnabled(true, for: imported.id)
        let enabled = try offlinePixel()
        precondition(enabled == first)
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
        try library.setOfflineEnabled(true, for: other.id)
        let competing = try library.offlineModels()
        let preservedPriority = try offlinePixel()
        precondition(competing.conflicts == ["marker"] && preservedPriority == newPixel)
        try library.moveToHighestOfflinePriority(other.id)
        let reordered = try offlinePixel()
        precondition(reordered == first)
        try library.setOfflineSafeMode(true)
        let safe = try offlinePixel()
        precondition(safe == nil)
        try library.setOfflineSafeMode(false)
        try library.setOfflineEnabled(false, for: other.id)
        let next = try offlinePixel()
        precondition(next == newPixel)
        let ambiguous = try library.install(archive("Ambiguous"))
        try library.setOfflineEnabled(true, for: ambiguous.id)
        try library.moveToHighestOfflinePriority(ambiguous.id)
        let ambiguousFallback = try offlinePixel()
        precondition(ambiguousFallback == newPixel)
        try library.remove(ambiguous.id)
        try library.remove(replacement.id)
        let afterRemoval = try library.overview()
        precondition(afterRemoval.offline.priority.isEmpty && !afterRemoval.offline.safeMode)
        let abandoned = root.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: abandoned, withIntermediateDirectories: false)
        let final = try NativePersonalModLibrary(root: root).packages()
        precondition(!FileManager.default.fileExists(atPath: abandoned.path))
        let finalPixel = try pixel(other)
        let base = try Data(contentsOf: baseResource)
        precondition(final.map(\.id) == [other.id] && finalPixel == first && base == sentinel)
        print("PASS ZIP import, transactional updates, verified texture decode, offline priority, conflicts, safe mode and removal")
    }
}
