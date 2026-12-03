// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import Metal
import simd

@main enum OriginalClothingRooms {
    typealias Section = NativeISORegionInstallation
    struct Case { let room: Section.OriginalInterior; let floorSlot: Int; let exits: [SIMD3<Float>] }
    static let cases: [Case] = [
        .init(room: .subUrban, floorSlot: 67, exits: [SIMD3(2112.87, -1214.79, 22.9614), SIMD3(-2494.48, -29.1065, 24.817), SIMD3(2772.02, 2447.64, 10.061)]),
        .init(room: .prolaps, floorSlot: 87, exits: [SIMD3(501.781, -1358.5, 15.4261), SIMD3(2818.64, 2401.54, 10.061)]),
        .init(room: .binco, floorSlot: 203, exits: [SIMD3(2244.48, -1664.06, 14.4839), SIMD3(-2377.32, 909.293, 44.4578), SIMD3(1654.01, 1733.43, 10.0209), SIMD3(2105.79, 2257.49, 10.0579)]),
        .init(room: .zip, floorSlot: 75, exits: [SIMD3(1458.77, -1140.02, 23.2872), SIMD3(-1886.2, 862.473, 34.2601), SIMD3(2572.07, 1901.73, 10.0231), SIMD3(2090.58, 2221.1, 10.0579)]),
        .init(room: .didierSachs, floorSlot: 15, exits: [SIMD3(452.012, -1479.57, 29.9609)]),
        .init(room: .victim, floorSlot: 119, exits: [SIMD3(458.658, -1500.48, 30.1742), SIMD3(-1699.27, 950.599, 24.2706), SIMD3(2795.24, 2424.7, 10.061)])
    ]
    static func main() {
        do { try run() }
        catch {
            FileHandle.standardError.write(Data(("FAIL \(error)\n").utf8))
            exit(EXIT_FAILURE)
        }
    }
    private static func run() throws {
        let args = CommandLine.arguments
        let store = NativeResourceStore(root: URL(fileURLWithPath: args[2], isDirectory: true))
        if args[1] == "install" {
            try install(from: URL(fileURLWithPath: args[3]), exterior: URL(fileURLWithPath: args[4]), into: store)
        } else {
            guard let item = cases.first(where: { $0.room.id == args[3] }) else { throw CocoaError(.fileReadUnknown) }
            try verify(item, in: store)
        }
    }

    private static func install(from iso: URL, exterior: URL, into store: NativeResourceStore) throws {
        let cancel = NativeISOExtraction.Cancellation()
        let inside = cases[0].room.insideText
        let placements = try NativeWorldPlacement.importRegion(from: iso, placementPath: inside,
            placementDirectories: NativeWorldPlacement.exteriorDirectories + [NativeWorldPlacement.interiorDirectory],
            includeEntryExits: true, stagingParent: store.root, cancellation: cancel)
        let world = try NativeISOArchiveModel(archive: exterior)
        try NativeISOArchiveModel.withExtractedArchive(from: iso, image: .interiors, stagingParent: store.root, cancellation: cancel) { archive in
            var failure: Error?
            for item in cases {
                do {
                    if let existing = try Section.loadOriginalInterior(from: store, original: item.room) {
                        try checkLayout(existing, item)
                        print("REUSE verified original receipt \(item.room.id)")
                        continue
                    }
                    let room = try Section.installOriginalInterior(from: iso, store: store, cancellation: cancel,
                        exteriorArchive: world, original: item.room, interiorArchive: archive, placements: placements,
                        progress: { print($0) })
                    try checkLayout(room, item)
                    print("PASS original ISO receipt \(item.room.id) \(room.instances.count) placements")
                } catch { print("FAIL original ISO receipt \(item.room.id) \(error)"); failure = failure ?? error }
            }
            if let failure { throw failure }
        }
    }

    private static func checkLayout(_ room: Section.Region, _ item: Case) throws {
        try require(item.room.placementCount.contains(room.instances.count) && room.collisions[item.room.solidModel] != nil,
                    "Original store layout or solid floor is missing")
        try require(Set(room.sources.map(\.sourcePath)) == Set(item.room.placementMembers) &&
            Set(room.sourceSlots).count == room.instances.count && room.interiorDoors?.exteriorDoors.map(\.exit) == item.exits,
            "An original stream, physics identity or authored street return was lost")
        guard let floorIndex = room.instances.firstIndex(where: { $0.modelID == item.room.solidModel }) else {
            throw CocoaError(.fileReadUnknown)
        }
        try require(room.sources[floorIndex] == .init(sourcePath: item.room.firstPlacement, originalSlot: item.floorSlot),
                    "The installed floor does not match the original streamed occurrence")
        if item.room.id == "binco" {
            try require(room.visibilityHours[18076] == .init(on: 6, off: 21), "Original Binco shadow visibility hours were lost")
            for minute in 0..<1440 {
                try require(room.isVisible(modelID: 18076, atHour: Float(minute)/60) == (360..<1260).contains(minute),
                            "Original interior time window differs at a minute boundary")
                try require(room.isVisible(modelID: item.room.solidModel, atHour: Float(minute)/60),
                            "The interior floor inherited its shadow's visibility window")
            }
        }
    }

    private static func verify(_ item: Case, in store: NativeResourceStore) throws {
        guard let room = try Section.loadOriginalInterior(from: store, original: item.room, pagingGeometry: true),
              let cell = room.cell, let world = SwiftRapierWorld(gravity: .zero),
              let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { throw CocoaError(.fileReadUnknown) }
        try checkLayout(room, item)
        let floor = try NativeInstalledSectionCollision(world: world, instances: room.instances, sourceSlots: room.sourceSlots,
            collisions: room.collisions, walkingAreas: [(cell.center,cell.radius)], streamingNear: cell.center,
            acceptsVisualOnlyPlacements: true)
        try require(world.step(), "Original store physics did not step")
        guard let arrival = floor.doorwayPlacement(at: cell.center, excluding: []), arrival.grounded else {
            throw NSError(domain: "Original store doorway lacks clear authored support", code: 1)
        }
        try require(simd_distance(arrival.feet,cell.center)<2.1, "Original store arrival moved outside bounded doorway recovery")
        let shader = try String(contentsOfFile: "ios/App/NativeRenderWareModel.metal", encoding: .utf8)
        let library = try device.makeLibrary(source: shader, options: nil)
        let pipelines = try NativeRenderWareModel.Pipelines(device: device, library: library, color: .bgra8Unorm)
        let scene = try NativeInstalledWorldGeometry(region: room, device: device, pipelines: pipelines, streaming: true)
        let eye = arrival.feet + SIMD3<Float>(0,0,1.45)
        let target = eye + SIMD3<Float>(0,3,-0.25)
        let rendered = try render(scene, from: eye, target: target, device: device, queue: queue)
        guard let eager = try Section.loadOriginalInterior(from: store, original: item.room) else { throw CocoaError(.fileReadUnknown) }
        try checkLayout(eager,item)
        let baseline = try NativeInstalledWorldGeometry(region: eager, device: device, pipelines: pipelines, streaming: true)
        let reference = try render(baseline, from: eye, target: target, device: device, queue: queue)
        try require(rendered.digest == reference.digest && rendered.slots == reference.slots && room.sources == eager.sources,
                    "Paged and eager original store frames differ")
        try require(rendered.coverage>256*256/10 && rendered.colors>64 && floor.activeOccurrences.count>=1,
                    "Original store lacks textured native rendering or active collision")
        if item.room.id == "binco" {
            let shadow = Set(room.instances.indices.filter { room.instances[$0].modelID == 18076 })
            let night = try render(scene, from: eye, target: target, device: device, queue: queue, hour: 0)
            try require(!rendered.slots.isDisjoint(with: shadow) && night.slots.isDisjoint(with: shadow),
                        "Native drawing did not honor the original shadow's time window")
        }
        print("PASS original store cold native render \(item.room.id): \(room.instances.count) placements, \(scene.residentModelCount) models, \(floor.activeOccurrences.count) bodies, \(item.exits.count) exits; arrival \(arrival.feet); pixels \(rendered.digest)")
    }

    private static func require(_ predicate: Bool, _ description: String) throws {
        guard predicate else { throw NSError(domain: description, code: 1) }
    }

    private static func render(_ scene: NativeInstalledWorldGeometry, from eye: SIMD3<Float>, target: SIMD3<Float>,
                               device: MTLDevice, queue: MTLCommandQueue, hour: Float = 12) throws -> (draws: Int, slots: Set<Int>, coverage: Int, colors: Int, digest: String) {
        let size = 256
        let pass = MTLRenderPassDescriptor()
        let colors = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: size, height: size, mipmapped: false)
        colors.usage = .renderTarget
        colors.storageMode = .private
        let depths = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .depth32Float, width: size, height: size, mipmapped: false)
        depths.usage = .renderTarget
        depths.storageMode = .private
        guard let color = device.makeTexture(descriptor: colors), let depth = device.makeTexture(descriptor: depths),
              let command = queue.makeCommandBuffer(), let pixels = device.makeBuffer(length: size * size * 4, options: .storageModeShared) else {
            throw NSError(domain: "Missing offscreen Metal renderer", code: 1)
        }
        pass.colorAttachments[0].texture = color
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)
        pass.depthAttachment.texture = depth
        pass.depthAttachment.clearDepth = 1
        pass.depthAttachment.loadAction = .clear
        guard let encoder = command.makeRenderCommandEncoder(descriptor: pass) else { throw NSError(domain: "Missing Metal pass", code: 1) }
        let forward = simd_normalize(target - eye)
        let right = simd_normalize(simd_cross(forward, SIMD3(0, 0, 1)))
        let up = simd_cross(right, forward)
        let camera = simd_float4x4(columns: (SIMD4(right.x, up.x, -forward.x, 0), SIMD4(right.y, up.y, -forward.y, 0),
            SIMD4(right.z, up.z, -forward.z, 0), SIMD4(-simd_dot(right, eye), -simd_dot(up, eye), simd_dot(forward, eye), 1)))
        let n: Float = 0.1, f: Float = 45, zoom: Float = 1.3
        let perspective = simd_float4x4(columns: (SIMD4(zoom, 0, 0, 0), SIMD4(0, zoom, 0, 0),
            SIMD4(0, 0, f / (n - f), -1), SIMD4(0, 0, n * f / (n - f), 0)))
        var draws = Set<Int>()
        try scene.encode(encoder: encoder, matrix: perspective * camera, eye: eye, hour: hour) { draws.insert($0) }
        encoder.endEncoding()
        guard let blit = command.makeBlitCommandEncoder() else { throw NSError(domain: "Missing Metal readback encoder", code: 1) }
        blit.copy(from: color, sourceSlice: 0, sourceLevel: 0, sourceOrigin: .init(x: 0, y: 0, z: 0),
                  sourceSize: .init(width: size, height: size, depth: 1), to: pixels,
                  destinationOffset: 0, destinationBytesPerRow: size * 4, destinationBytesPerImage: size * size * 4)
        blit.endEncoding()
        command.commit()
        command.waitUntilCompleted()
        try require(command.status == .completed, "Metal did not submit the original interior frame.")
        let samples = UnsafeBufferPointer(start: pixels.contents().assumingMemoryBound(to: UInt32.self), count: size * size)
        let coverage = samples.filter { $0 >> 24 != 0 }.count
        let digest = NativeISORegionInstallation.digest(Data(bytes: pixels.contents(), count: size * size * 4))
        return (draws.count, draws, coverage, Set(samples).count, digest)
    }
}
