// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import Metal
import simd

@main enum OriginalLODSourceCheck {
    static func main() throws {
        #if targetEnvironment(simulator)
        print("iOS Simulator:", ProcessInfo.processInfo.operatingSystemVersionString)
        #endif
        let args = CommandLine.arguments.dropFirst().map { URL(fileURLWithPath: $0) }
        precondition(args.count == 3 || args.count == 5, "Supply ISO, GTA3.IMG and scratch directory, optionally an original animated pack index and its payload.")
        let scratch = args[2].appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: scratch) }
        let cancel = NativeISOExtraction.Cancellation()
        let archive = try NativeISOArchiveModel(archive: args[1])
        let map = "data/maps/sf/sfse.ipl"
        let world = try NativeWorldPlacement.importRegion(from: args[0], placementPath: map, stagingParent: scratch, cancellation: cancel)
        let rows = try archive.streamedPlacementNames(for: "sfse").map { name in
            let stream = try NativeWorldStreamIPL.decode(archive.readPlacement(named: name, cancellation: cancel))
            return (name, try world.resolvedStream(named: name, instances: stream.instances, text: map))
        } + [(map, world.instances)]
        var near: [NativeISOLODInstallation.Source: NativeWorldPlacement.Instance] = [:]
        for (name, instances) in rows {
            for (slot, row) in instances.enumerated() where (574...584).contains(row.lodIndex) {
                precondition(world.instances[row.lodIndex].modelID == 3880)
                near[.init(sourcePath: name, originalSlot: slot)] = row
            }
        }
        precondition(near.count == 11 && Set(near.values.map(\.modelID)) == [3879, 3886])
        let pair = try archive.sourcePair(modelName: "lodws_jetty_sfx", textureName: "lodjetty_sfx", cancellation: cancel)
        guard let companion = try NativeISOGeographicSection.supplementalTexture(for: "lodjetty_sfx", archive: archive, cancellation: cancel),
              let device = MTLCreateSystemDefaultDevice() else { throw CocoaError(.featureUnsupported) }
        let dictionary = try NativeRenderWareTXD.decode(companion.source)
        let texture = dictionary.textures.first { $0.lookupName == "pierlegs" }!
        let primary = NativeISORegionInstallation.digest(pair.txd)
        let child = NativeISORegionInstallation.digest(companion.source)
        let combined = NativeISOModelInstallation.dictionaryIdentity(primary, supplement: child)
        let bindings = [3879: child, 3886: child, 3880: combined]
        let filename = "jetty-page"
        guard let page = try NativeISOLODInstallation.stage(rows: rows, definitions: world.definitions,
            accepted: Set(near.keys), nearbyParents: [], archive: archive,
            originalTextures: { $0 == child ? dictionary : nil }, nearDictionaries: bindings,
            directory: scratch, filename: filename, cancellation: cancel) else { fatalError("No original jetty links") }
        precondition(page.omissions.isEmpty && Set(page.links.map(\.child)) == Set(near.keys))
        precondition(Set(page.links.map(\.parent.originalSlot)) == Set(574...584))
        precondition(page.models.count == 1 && page.models[0].additionalDictionary == child)
        precondition(page.models[0].textureName == "lodjetty_sfx")
        let reopened = try JSONDecoder().decode(NativeISOLODInstallation.Index.self, from: JSONEncoder().encode(page))
        let input = try FileHandle(forReadingFrom: scratch.appendingPathComponent(filename))
        defer { try? input.close() }
        let receipt = try NativeISOModelInstallation.ReceiptFile(file: input, length: Int64(reopened.size()))
        func restore(_ ids: [Int: String]) throws -> [NativeISOLODInstallation.Source: NativeISOLODInstallation.Asset] {
            try input.seek(toOffset: 0)
            return try NativeISOLODInstallation.restore(reopened, from: input, receipt: receipt,
                originalDictionary: { $0 == child ? .legacy(dictionary) : nil }, near: near, nearDictionaries: ids,
                cancellation: cancel, published: true)
        }
        let restored = try restore(bindings)
        precondition(restored.count == 11 && restored.values.allSatisfy { $0.nearDistance == 100 && $0.farDistance == 600 })
        var cache = NativeISOModelInstallation.DictionaryCache()
        let detail = try restored.values.first!.mesh.renderData(using: &cache, includeTextureBindings: true)
        let plan = detail.plan
        precondition(restored.values.first!.mesh.textureName == "lodjetty_sfx" && detail.supplementalTextures.contains("pierlegs"))
        precondition(plan.diagnostics.isEmpty && !plan.draws.isEmpty)
        let materials = plan.geometries.flatMap(\.materials).compactMap { $0.textureIndex }.map { plan.textures[$0] }
        precondition(materials.contains(texture))
        _ = try NativeRenderWareModel.Uploaded(plan: plan, device: device)
        for id in [3880, 3886] {
            var wrong = bindings
            wrong[id] = primary
            do {
                _ = try restore(wrong)
                fatalError("Conflicting installed texture binding accepted for \(id)")
            } catch NativeISOExtraction.Failure.invalid(let message) {
                precondition(message == "Invalid installed near-to-far placement link.")
            }
        }
        print("PASS 11 authentic San Fierro jetty links, original pierlegs pixels and Metal buffers, mismatched far and child bindings rejected.")

        let shaderPath = ProcessInfo.processInfo.environment["ZGTA_TEST_SHADER_PATH"] ?? "ios/App/NativeRenderWareModel.metal"
        let library = try device.makeLibrary(source: String(contentsOfFile: shaderPath, encoding: .utf8), options: nil)
        let pipelines = try NativeRenderWareModel.Pipelines(device: device, library: library, color: .bgra8Unorm)
        let profile: NativePersonalModLibrary.OfflineResources
        if let source = ProcessInfo.processInfo.environment["ZGTA_TEST_LOD_TEXTURE_PACK"] {
            let mods = NativePersonalModLibrary(root: scratch.appendingPathComponent("mods", isDirectory: true))
            let package = try mods.install(URL(fileURLWithPath: source))
            try mods.setOfflineEnabled(true, for: package.id)
            profile = try mods.offlineResources()
        } else { profile = .empty }

        for id in [3879, 3886] {
            guard let source = near.keys.first(where: { near[$0]?.modelID == id }),
                  let row = near[source], let asset = restored[source], let def = world.definitions[id] else { fatalError("Missing original child") }
            let loaded = try archive.prepare(modelName: def.modelName, textureName: def.textureName,
                parentTextureNames: world.parentTextureNames(for: def.textureName), cancellation: cancel)
            let region = NativeISORegionInstallation.Region(placementPath: map, models: [id: loaded.plan], instances: [row],
                sourceSlots: [source.originalSlot], collisions: [:], walkingAvatarReceipt: nil, sources: [source], cell: .init(center: row.position, radius: 1),
                textureDictionaryIDs: [id: child], lodBySource: [source: asset])
            let scene = try NativeInstalledWorldGeometry(region: region, device: device, pipelines: pipelines, streaming: true)
            for (distance, expected) in [(Float(97), Set([0])), (103, Set([1])), (597, Set([1])), (610, Set<Int>())] {
                let reference = distance > 500 ? asset.instance.position : row.position
                let eye = reference + SIMD3<Float>(0, -distance, 0)
                let result = try frame(scene, at: asset.instance.position, eye: eye, device: device)
                print("Original jetty", id, distance, result.submitted, result.visiblePixels, result.digest)
                precondition(result.submitted == expected && (expected.isEmpty ? result.visiblePixels == 0 : result.visiblePixels > 10))
            }
            if profile.hasTextures {
                let altered = try NativeInstalledWorldGeometry(region: region, device: device, pipelines: pipelines,
                                                               streaming: true, personalResources: profile)
                for (distance, expectedChange) in [(Float(97), false), (103, true)] {
                    let eye = row.position + SIMD3<Float>(0, -distance, 0)
                    let original = try frame(scene, at: asset.instance.position, eye: eye, device: device)
                    let changed = try frame(altered, at: asset.instance.position, eye: eye, device: device)
                    precondition(changed.submitted == original.submitted)
                    precondition((changed.digest != original.digest) == expectedChange)
                    precondition(altered.submittedPersonalModelIDs == (expectedChange ? [3880] : []))
                }
            }
        }
        print("PASS Metal rendered both original near jetty variants at 97 m, original textured far jetty at 103 m and 597 m, no jetty past 600 m.")
        if profile.hasTextures { print("PASS an authored texture pack recolored the separately stored far jetty without changing the near model or LOD transition.") }
        if args.count == 5 {
            let index = try JSONDecoder().decode(NativeISOLODInstallation.Index.self, from: Data(contentsOf: args[3]))
            try NativeISOGeographicSection.verifyConvertedDetail(index, from: args[4], cancellation: cancel)
            let testCopy = scratch.appendingPathComponent("animated-page")
            try FileManager.default.copyItem(at: args[4], to: testCopy)
            let write = try FileHandle(forUpdating: testCopy)
            defer { try? write.close() }
            var offset = index.dictionaries.reduce(0) { $0 + $1.bytes }
            guard let animated = index.models.firstIndex(where: { $0.animation != nil }) else { fatalError("No original animation in the supplied checkpoint") }
            offset += index.models.prefix(animated + 1).reduce(0) { $0 + $1.dff.bytes }
            try write.seek(toOffset: UInt64(offset))
            let byte = try write.read(upToCount: 1)!
            try write.seek(toOffset: UInt64(offset))
            try write.write(contentsOf: Data([byte[0] ^ 1]))
            try write.synchronize()
            do {
                try NativeISOGeographicSection.verifyConvertedDetail(index, from: testCopy, cancellation: cancel)
                fatalError("Corrupt original animation in resumed pack passed verification")
            } catch NativeISOExtraction.Failure.invalid(let message) {
                precondition(message == "Saved distant geometry checksum mismatch.")
            }
            print("PASS original multi-model animation checkpoint reopens and detects one altered animation byte.")
        }
    }

    private static func frame(_ scene: NativeInstalledWorldGeometry, at position: SIMD3<Float>, eye: SIMD3<Float>,
                              device: MTLDevice) throws -> (submitted: Set<Int>, visiblePixels: Int, digest: String) {
        let size = 192
        func target(_ format: MTLPixelFormat) throws -> MTLTexture {
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: size, height: size, mipmapped: false)
            descriptor.usage = .renderTarget
            descriptor.storageMode = .private
            guard let texture = device.makeTexture(descriptor: descriptor) else { throw CocoaError(.featureUnsupported) }
            return texture
        }
        let pass = MTLRenderPassDescriptor()
        let color = try target(.bgra8Unorm)
        pass.colorAttachments[0].texture = color
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)
        pass.depthAttachment.texture = try target(.depth32Float)
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.clearDepth = 1
        guard let queue = device.makeCommandQueue(), let command = queue.makeCommandBuffer(),
              let encoder = command.makeRenderCommandEncoder(descriptor: pass),
              let pixels = device.makeBuffer(length: size * size * 4, options: .storageModeShared) else {
            throw CocoaError(.featureUnsupported)
        }
        let scale: Float = 0.05
        let matrix = simd_float4x4(columns: (
            SIMD4(scale, 0, 0, 0), SIMD4(0, 0, -0.005, 0), SIMD4(0, scale, 0, 0),
            SIMD4(-position.x * scale, -position.z * scale, 0.5 + position.y * 0.005, 1)
        ))
        var submitted = Set<Int>()
        try scene.encode(encoder: encoder, matrix: matrix, eye: eye, hour: 12) { submitted.insert($0) }
        encoder.endEncoding()
        guard let blit = command.makeBlitCommandEncoder() else { throw CocoaError(.featureUnsupported) }
        blit.copy(from: color, sourceSlice: 0, sourceLevel: 0, sourceOrigin: .init(x: 0, y: 0, z: 0),
            sourceSize: .init(width: size, height: size, depth: 1), to: pixels,
            destinationOffset: 0, destinationBytesPerRow: size * 4, destinationBytesPerImage: size * size * 4)
        blit.endEncoding()
        command.commit()
        command.waitUntilCompleted()
        precondition(command.status == .completed)
        let samples = UnsafeBufferPointer(start: pixels.contents().assumingMemoryBound(to: UInt32.self), count: size * size)
        let bytes = Data(bytes: pixels.contents(), count: size * size * 4)
        return (submitted, samples.filter { $0 >> 24 != 0 }.count, NativeISORegionInstallation.digest(bytes))
    }
}
