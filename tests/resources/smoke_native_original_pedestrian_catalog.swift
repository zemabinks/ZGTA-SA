// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

/// Use the privately supplied PC ISO, its original IMG and ped IFP, and
/// a scratch folder for the normal installer's indexed pedestrian source.
@main enum OriginalPedestrianCatalogSmoke {
    static func main() throws {
        let urls = CommandLine.arguments.dropFirst().map { URL(fileURLWithPath: $0) }
        precondition(urls.count == 4 || urls.count == 6,
                     "Supply the original ISO, IMG, ped.ifp, scratch directory and optionally an older pedestrian index and payload.")
        let stage = urls[3].appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: stage, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: stage) }
        let archive = try NativeISOArchiveModel(archive: urls[1])
        let cancellation = NativeISOExtraction.Cancellation()
        typealias Catalog = NativeISOAvatarInstallation.PedestrianCatalog
        let catalog: Catalog
        if urls.count == 6 {
            let old = try JSONDecoder().decode(Catalog.self, from: Data(contentsOf: urls[4]))
            let previousFile = stage.appendingPathComponent(old.stagedFilename)
            let previousBytes = try old.validatedSize()
            precondition(old.sourceRevision == nil && old.entries.count < 298)
            try FileManager.default.linkItem(at: urls[5], to: previousFile)
            let input = try FileHandle(forReadingFrom: previousFile)
            let reader = try FileHandle(forReadingFrom: previousFile)
            defer { try? input.close(); try? reader.close() }
            let length = try input.seekToEnd()
            precondition(length == UInt64(previousBytes))
            // Interrupted after installing the next payload but before saving
            // its index. The resumed conversion must replace only that file.
            try Data([0xff]).write(to: stage.appendingPathComponent(Catalog.filename), options: .withoutOverwriting)
            catalog = try NativeISOAvatarInstallation.refreshStagedPedestrians(old, from: urls[0], using: archive,
                in: stage, scratch: stage, cancellation: cancellation)
            try input.seek(toOffset: 0)
            let previous = try NativeISOAvatarInstallation.restorePedestrians(old, input: input, reading: { count, offset in
                try reader.seek(toOffset: offset)
                return try reader.read(upToCount: count) ?? Data()
            }, verifyAllSources: true, cancellation: cancellation)
            precondition(previous.count == old.entries.count && FileManager.default.fileExists(atPath: previousFile.path))
            let unused = stage.appendingPathComponent("no-source-needed")
            _ = try NativeISOAvatarInstallation.refreshStagedPedestrians(catalog, from: unused, using: archive,
                in: stage, scratch: unused, cancellation: cancellation)
            print("Restored", previous.count, "unchanged original characters after an interrupted upgrade.")
        } else if let fresh = try NativeISOAvatarInstallation.stagePedestrians(from: urls[0], using: archive, into: stage,
                                                                              cancellation: cancellation) {
            catalog = fresh
        } else {
            fatalError("Original pedestrian catalogue is empty.")
        }
        let contents = stage.appendingPathComponent(catalog.stagedFilename)
        let input = try FileHandle(forReadingFrom: contents)
        let reader = try FileHandle(forReadingFrom: contents)
        defer { try? input.close(); try? reader.close() }
        let size = try input.seekToEnd()
        let expected = try catalog.validatedSize()
        let expectedIDs = Set(1...299).subtracting([74])
        precondition(expected == Int(size) && Set(catalog.entries.map(\.id)) == expectedIDs)
        let names = Dictionary(uniqueKeysWithValues: catalog.entries.map { ($0.id, $0.model) })
        precondition(names[1] == "truth" && names[65] == "kendl" && names[292] == "cesar" && names[299] == "claude")
        precondition(catalog.types?.values["wfypro"] == "prostitute" && catalog.types?.values["lapd1"] == "cop")
        precondition(catalog.types?.values["wmost"] == "civmale" && catalog.types?.values["truth"] == nil)
        guard let activities = catalog.types?.femaleActivity else { fatalError("Missing original activity profiles.") }
        precondition(activities[90] == "wfyjg" && activities[92] == "wfyro" && activities[63] == "bfypro")
        precondition([0, 1, 65, 74, 190, 205, 290, 311].allSatisfy { activities[$0] == nil })
        try input.seek(toOffset: 0)
        let pages = try NativeISOAvatarInstallation.restorePedestrians(catalog, input: input, reading: { bytes, offset in
            try reader.seek(toOffset: offset)
            return try reader.read(upToCount: bytes) ?? Data()
        }, verifyAllSources: true, cancellation: cancellation)
        let finalOffset = try input.offset()
        precondition(size == finalOffset)
        guard let ken = pages[290], let extra = ken.entry.cutsceneTexture else {
            fatalError("Missing the source dictionary containing the Rosenberg face")
        }
        precondition(catalog.entries.filter { $0.cutsceneTexture != nil }.map(\.id) == [290])
        let location = ken.offset + UInt64(ken.entry.dff.bytes + ken.entry.txd.bytes)
        let damaged = NativeISOAvatarInstallation.PedestrianPage(entry: ken.entry, read: { length, offset in
            var bytes = try ken.read(length, offset)
            if offset == location { bytes[0] ^= 1 }
            return bytes
        }, offset: ken.offset)
        do {
            _ = try damaged.load()
            fatalError("The lazy reader accepted a damaged original face dictionary")
        } catch {
            precondition(error.localizedDescription.contains("checksum"))
        }
        let kenPlan = try ken.load()
        precondition(Set(kenPlan.model.textures.map(\.lookupName)) == ["rose", "rosenberg"] && extra.bytes > 0)

        let blocks = try Dictionary(uniqueKeysWithValues: NativeISOAvatarInstallation.activityGroups.compactMap { group in
            try archive.animationBlock(named: group, cancellation: cancellation).map { (group, $0) }
        })
        let libraryBytes = try NativeIFPAnimation.library(ped: Data(contentsOf: urls[2]), aliases: [], activityBlocks: blocks,
                                                           maximumBytes: 8 << 20, cancellation: cancellation)
        guard let library = NativeSkeletalAnimationLibrary(data: libraryBytes) else { fatalError("Missing original animation library.") }
        var converted = 0, animated = 0
        var issues: [(Int, String)] = []
        for (id, page) in pages.sorted(by: { $0.key < $1.key }) {
            autoreleasepool {
                do {
                    let model = try page.load()
                    precondition(!model.skeleton.bones.isEmpty && !model.model.textures.isEmpty)
                    converted += 1
                    let gait = page.entry.gait
                    if gait.clips.allSatisfy({ (library.duration(of: gait.qualified($0)) ?? 0) > 0 }),
                       [gait.idle, gait.walk, gait.run, gait.sprint].allSatisfy({ library.hasRoot(gait.qualified($0)) }) {
                        animated += 1
                    } else { issues.append((id, "unverified original gait")) }
                } catch { issues.append((id, String(describing: error))) }
            }
        }
        for (id, issue) in issues { print("Pedestrian", id, issue) }
        print("Verified disc pedestrians", pages.count, "source bytes", size, "textured skinned meshes", converted,
              "with original gait", animated)
        fflush(stdout)
        guard converted == pages.count && animated == pages.count else {
            throw NSError(domain: "Original pedestrian verification", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "Some original characters failed conversion or animation checks."])
        }
        if let output = ProcessInfo.processInfo.environment["ZGTA_VERIFIED_PEDESTRIAN_OUTPUT"] {
            let target = URL(fileURLWithPath: output, isDirectory: true)
            let index = try JSONEncoder().encode(catalog)
            try index.write(to: stage.appendingPathComponent("catalogue.json"), options: .withoutOverwriting)
            try FileManager.default.moveItem(at: stage, to: target)
        }
    }
}
