// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import Metal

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
            guard let source = try reopened.offlineResources().source(named: "MARKER") else { return nil }
            let plan = try source.plan()
            return Array(plan.textures.first!.mipLevels.first!.rgba8!.prefix(4))
        }
        let empty = try library.packages()
        precondition(empty.isEmpty)
        var progress: [Int] = []
        let imported = try library.install(archive("Authored Models"), progress: { done, _ in progress.append(done) })
        precondition(progress == [0, 1, 2] && imported.pairs.count == 1 && imported.dictionaries.count == 1 && imported.skippedFiles == 2)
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
        let competing = try library.offlineResources()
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

        func textureLayer() throws -> NativePersonalModLibrary.OfflineResources {
            try NativePersonalModLibrary(root: root).offlineResources()
        }
        func texturePixel(_ layer: NativePersonalModLibrary.OfflineResources) throws -> [UInt8]? {
            let image = try layer.textureSource(for: "MODELS/EXTRA.TXD")?.textures()["teal_grid"]
            return image?.mipLevels.first?.rgba8.map { Array($0.prefix(4)) }
        }
        let texturePack = try library.install(archive("Texture Only"))
        precondition(texturePack.pairs.isEmpty && texturePack.dictionaries.count == 1)
        let inactive = try textureLayer()
        precondition(!inactive.hasTextures)
        try library.setOfflineEnabled(true, for: texturePack.id)
        try library.setOfflineEnabled(true, for: other.id)
        let active = try textureLayer()
        let pixels = try texturePixel(active)
        precondition(pixels == [230, 210, 12, 120] && active.textureSource(for: "marker.txd") == nil)
        let model = try library.model(package: other.id, pair: other.pairs[0].id)
        let textures = try active.textureSource(for: "extra.txd")!.textures()
        precondition(model.replacingRasters(textures, excluding: ["teal_grid"]) == nil)
        precondition(model.replacingRasters(["unknown": textures["teal_grid"]!], excluding: []) == nil)
        let modified = model.replacingRasters(textures, excluding: [])!
        precondition(modified.bytesByName == ["teal_grid": 16])
        precondition(modified.plan.geometries[0].indices == model.geometries[0].indices)
        let original = model.geometries[0].materials[0], recolored = modified.plan.geometries[0].materials[0]
        precondition(original.sampler == recolored.sampler && original.textureIndex == recolored.textureIndex)
        precondition(!original.usesBlending && recolored.usesBlending)
        let opaque = modified.plan.replacingRasters(["teal_grid": model.textures[0]], excluding: [])!
        precondition(!opaque.plan.geometries[0].materials[0].usesBlending)
        if let device = MTLCreateSystemDefaultDevice() {
            let uploaded = try NativeRenderWareModel.Uploaded(plan: modified.plan, device: device)
            var actual = [UInt8](repeating: 0, count: 16)
            actual.withUnsafeMutableBytes {
                uploaded.textures[0].getBytes($0.baseAddress!, bytesPerRow: 8, from: MTLRegionMake2D(0, 0, 2, 2), mipmapLevel: 0)
            }
            precondition(Array(actual.prefix(4)) == pixels)
        }
        do {
            try library.install(archive("Malformed Texture"), replacing: texturePack.id)
            fatalError("A malformed dictionary replaced the existing texture pack")
        } catch NativePersonalModLibrary.Failure.incompatible {}
        let afterBadUpdate = try texturePixel(textureLayer())
        precondition(afterBadUpdate == pixels)
        let fallback = try library.install(archive("Authored Models"))
        try library.setOfflineEnabled(true, for: fallback.id)
        let textureConflict = try textureLayer()
        precondition(textureConflict.conflicts == ["extra.txd", "marker"])
        try library.moveToHighestOfflinePriority(fallback.id)
        let lowerPixels = try texturePixel(textureLayer())
        precondition(lowerPixels == first)
        try library.setOfflineSafeMode(true)
        let safeTextures = try textureLayer()
        precondition(!safeTextures.hasModels && !safeTextures.hasTextures)
        try library.setOfflineSafeMode(false)
        try library.remove(fallback.id)
        let restoredTexture = try texturePixel(textureLayer())
        precondition(restoredTexture == pixels)
        try library.remove(texturePack.id)
        let removedTexture = try texturePixel(textureLayer())
        precondition(removedTexture == nil)
        print("PASS verified ZIP model and texture import, priority, safe mode, texture alpha and transactional removal")

        let collision = try library.install(archive("Collision Pack"))
        precondition(collision.collisionFiles.count == 1 && collision.collisionFiles[0].models == ["marker", "other"])
        let collisionDisabled = try textureLayer()
        precondition(!collisionDisabled.hasCollision)
        try library.setOfflineEnabled(true, for: collision.id)
        func markerHeight(occurrences: Int = 1) throws -> Float? {
            try textureLayer().collisionModels(occurrences: ["marker": occurrences])["marker"]?.boxes.first?.maximum.z
        }
        let initialHeight = try markerHeight()
        let overBudget = try markerHeight(occurrences: Int.max)
        precondition(initialHeight == 2 && overBudget == nil)
        do {
            try library.install(archive("Duplicate Collision"), replacing: collision.id)
            fatalError("Ambiguous names replaced the collision archive")
        } catch NativePersonalModLibrary.Failure.incompatible {}
        let afterInvalidCollision = try markerHeight()
        precondition(afterInvalidCollision == 2)
        let competingCollision = try library.install(archive("Collision Update"))
        try library.setOfflineEnabled(true, for: competingCollision.id)
        let ordered = try textureLayer()
        precondition(ordered.conflicts == ["marker.col", "other.col"])
        let stillFirst = try markerHeight()
        precondition(stillFirst == 2)
        try library.moveToHighestOfflinePriority(competingCollision.id)
        let higher = try markerHeight()
        precondition(higher == 3)
        try library.setOfflineSafeMode(true)
        let safeHeight = try markerHeight()
        precondition(safeHeight == nil)
        try library.setOfflineSafeMode(false)
        try library.remove(competingCollision.id)
        let restoredHeight = try markerHeight()
        precondition(restoredHeight == 2)
        try library.remove(collision.id)
        let removedHeight = try markerHeight()
        precondition(removedHeight == nil)
        print("PASS named COL ZIP import, duplicate rejection, physics budget, priority, safe mode and removal")

        let vehiclePack = try library.install(archive("Vehicle Pack"))
        precondition(vehiclePack.vehicles.count == 3 && vehiclePack.pairs.count == 1 && vehiclePack.dictionaries.isEmpty)
        let vehicleDisabled = try textureLayer()
        precondition(vehicleDisabled.vehicleSource(named: "infernus") == nil)
        try library.setOfflineEnabled(true, for: vehiclePack.id)
        let vehicleProfile = try textureLayer()
        let paired = try vehicleProfile.vehicleSource(named: "INFERNUS")?.contents()
        let standalone = try vehicleProfile.vehicleSource(named: "landstal")?.contents()
        let boat = try vehicleProfile.vehicleSource(named: "dinghy")?.contents()
        precondition(paired?.dictionary != nil && standalone?.model != nil && standalone?.dictionary == nil)
        precondition(boat != nil && boat?.dictionary == nil && vehicleProfile.source(named: "dinghy") == nil)
        precondition(vehicleProfile.source(named: "dock") != nil && vehicleProfile.vehicleSource(named: "dock") == nil)
        precondition(vehicleProfile.source(named: "infernus") == nil && vehicleProfile.textureSource(for: "infernus.txd") == nil)
        try library.setOfflineSafeMode(true)
        let safeVehicles = try textureLayer()
        precondition(safeVehicles.vehicleSource(named: "infernus") == nil)
        try library.setOfflineSafeMode(false)
        try library.remove(vehiclePack.id)
        let removedVehicle = try textureLayer()
        precondition(removedVehicle.vehicleSource(named: "landstal") == nil)
        print("PASS paired and standalone vehicle and boat DFF import, offline selection, safe mode and removal")

        let ped = try library.install(archive("Pedestrian Pack"))
        precondition(ped.pedestrians.count == 1 && ped.skippedFiles == 1 && ped.pairs.isEmpty && ped.vehicles.isEmpty)
        func pedestrian() throws -> NativeRenderWarePedModel.Plan? {
            try library.offlineResources().pedestrianSource(named: "MALE01")?.pedestrianPlan()
        }
        precondition(try! pedestrian() == nil)
        try library.setOfflineEnabled(true, for: ped.id)
        let originalPlan = try pedestrian()!
        precondition(originalPlan.skeleton.bones.count == 2 && originalPlan.model.draws.count == 2)
        let profile = try library.offlineResources()
        precondition(profile.source(named: "male01") == nil && profile.vehicleSource(named: "male01") == nil &&
                     profile.pedestrianSource(named: "unpaired") == nil)
        let pedUpdate = try library.install(archive("Pedestrian Update"))
        try library.setOfflineEnabled(true, for: pedUpdate.id)
        precondition(try! library.overview().conflicts.contains("male01.dff"))
        precondition(try! pedestrian()?.model.textures == originalPlan.model.textures)
        try library.moveToHighestOfflinePriority(pedUpdate.id)
        let replacementPlan = try pedestrian()!
        precondition(replacementPlan.model.textures != originalPlan.model.textures &&
                     replacementPlan.skeleton.encodedSKN1() == originalPlan.skeleton.encodedSKN1())
        do {
            try library.install(archive("Pedestrian Invalid"), replacing: pedUpdate.id)
            fatalError("An unresolved texture replaced the pedestrian model")
        } catch NativePersonalModLibrary.Failure.incompatible {}
        precondition(try! pedestrian()?.model.textures == replacementPlan.model.textures)
        try library.setOfflineSafeMode(true)
        precondition(try! pedestrian() == nil)
        try library.setOfflineSafeMode(false)
        try library.remove(pedUpdate.id)
        precondition(try! pedestrian()?.model.textures == originalPlan.model.textures)
        try library.remove(ped.id)
        precondition(try! pedestrian() == nil)
        print("PASS skinned pedestrian ZIP validation, offline priority, safe mode and transactional restoration")

        let weapon = try library.install(archive("Held Weapon Pack"))
        try library.setOfflineEnabled(true, for: weapon.id)
        let weaponSource = try textureLayer().source(named: "COLT45")!
        let weaponPlans = try weaponSource.weaponPlans(budget: 1 << 20)
        precondition(try! weaponSource.plan().draws.count == 2)
        precondition(weaponPlans.body.draws.count == 1 && weaponPlans.flash?.draws.count == 1)
        precondition(weaponPlans.body.textures == weaponPlans.flash?.textures)
        precondition(weaponPlans.body.textures.first?.mipLevels.first?.rgba8?.prefix(4) == Data([230, 210, 12, 255]))
        do {
            _ = try weaponSource.weaponPlans(budget: weaponPlans.cost - 1)
            fatalError("An oversized weapon exceeded the session budget")
        } catch NativeRenderWareModel.Failure.limit {}
        let tool = try textureLayer().source(named: "marker")!.weaponPlans(budget: 1 << 20)
        precondition(tool.body.draws.count == 1 && tool.flash == nil)
        try library.setOfflineSafeMode(true)
        precondition(try! textureLayer().source(named: "colt45") == nil)
        try library.setOfflineSafeMode(false)
        try library.remove(weapon.id)
        precondition(try! textureLayer().source(named: "colt45") == nil)
        print("PASS offline held weapon ZIP, body and muzzle layers, budget and restoration")

        for rejected in ["Handling Duplicate", "Handling Invalid"] {
            do {
                _ = try library.install(archive(rejected))
                fatalError("Accepted an invalid handling file")
            } catch NativePersonalModLibrary.Failure.incompatible {}
        }
        let handling = try library.install(archive("Handling Pack"))
        precondition(handling.handling.first?.identifiers == ["testboat", "testcar"])
        precondition(try! library.offlineResources().vehicleHandlingRows().isEmpty)
        try library.setOfflineEnabled(true, for: handling.id)
        let update = try library.install(archive("Handling Update"))
        try library.setOfflineEnabled(true, for: update.id)
        func acceleration() throws -> Double? {
            try library.offlineResources().vehicleHandlingRows()["testcar"]?.values["acceleration"] as? Double
        }
        precondition(try! acceleration() == 22)
        precondition(try! library.overview().conflicts.contains("handling.cfg/testcar"))
        try library.moveToHighestOfflinePriority(update.id)
        precondition(try! acceleration() == 35)
        precondition(try! library.offlineResources().vehicleHandlingRows()["testboat"]?.values["acceleration"] as? Double == 5)
        try library.setOfflineSafeMode(true)
        precondition(try! acceleration() == nil)
        try library.setOfflineSafeMode(false)
        try library.remove(update.id)
        precondition(try! acceleration() == 22)
        try library.remove(handling.id)
        precondition(try! acceleration() == nil)
        print("PASS verified handling.cfg import, malformed and duplicate rejection, per-identifier priority and safe mode")

        try testAnimations(fixtures: fixtures, root: root, library: library)
    }

    static func testAnimations(fixtures: URL, root: URL, library: NativePersonalModLibrary) throws {
        func archive(_ name: String) -> URL { fixtures.appendingPathComponent(name + ".zip") }
        let baseIFP = try Data(contentsOf: fixtures.appendingPathComponent("base.ifp"))
        let original = try NativeIFPAnimation.convert(baseIFP, selecting: nil)
        var clips = original.clp1
        let aliasCount = UInt32(4).littleEndian
        withUnsafeBytes(of: aliasCount) { clips.replaceSubrange(8..<12, with: $0) }
        for component in ["composed_run", "ped/run_civi", "ped/idle_stance"] {
            withUnsafeBytes(of: UInt16(component.utf8.count).littleEndian) { clips.append(contentsOf: $0) }
            clips.append(contentsOf: component.utf8)
        }
        let base = NativeSkeletalAnimationLibrary(data: clips)!
        func effectiveAnimations() throws -> NativeSkeletalAnimationLibrary {
            let reopened = NativePersonalModLibrary(root: root)
            return try reopened.offlineResources().animationLibrary(over: base)
        }
        for rejected in ["Animation Wrong Block", "Animation Corrupt"] {
            do {
                _ = try library.install(archive(rejected))
                fatalError("Accepted an invalid animation archive")
            } catch NativePersonalModLibrary.Failure.incompatible {}
        }
        let animations = try library.install(archive("Animation Pack"))
        precondition(animations.animations.first?.clips == ["run_civi", "unknown", "walk_civi"])
        precondition(try! effectiveAnimations() === base)
        try library.setOfflineEnabled(true, for: animations.id)
        let first = try effectiveAnimations()
        precondition(first.duration(of: "run_civi") == 1.5 && first.duration(of: "ped/walk_civi") == 2)
        DispatchQueue.concurrentPerform(iterations: 64) { _ in
            precondition(first.duration(of: "composed_run") == 1.5)
        }
        precondition(first.duration(of: "idle_stance") == 1 && !first.contains("ped/unknown"))
        precondition(base.duration(of: "run_civi") == 1)
        precondition(first.travel("run_civi", at: 1.5).y == 1)

        let animationUpdate = try library.install(archive("Animation Update"))
        let wrongRig = try library.install(archive("Animation Wrong Rig"))
        let ambiguous = try library.install(archive("Animation Ambiguous"))
        for package in [animationUpdate, wrongRig, ambiguous] {
            try library.setOfflineEnabled(true, for: package.id)
            try library.moveToHighestOfflinePriority(package.id)
        }
        let combined = try effectiveAnimations()
        precondition(combined.duration(of: "run_civi") == 2 && combined.duration(of: "walk_civi") == 2)
        precondition(try! library.overview().conflicts.contains("ped/run_civi.ifp"))
        try library.setOfflineSafeMode(true)
        precondition(try! effectiveAnimations() === base)
        try library.setOfflineSafeMode(false)
        try library.remove(animationUpdate.id)
        precondition(try! effectiveAnimations().duration(of: "run_civi") == 1.5)
        try library.remove(animations.id)
        precondition(try! effectiveAnimations() === base)
        try library.remove(wrongRig.id)
        try library.remove(ambiguous.id)
        print("PASS personal ANP3 animation overlay, sampling, priority, rig checks and safe mode")
    }
}
