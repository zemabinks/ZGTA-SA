// SPDX-License-Identifier: AGPL-3.0-only
import CoreGraphics
import CryptoKit
import ImageIO
import Darwin
import Foundation
import Metal
import simd

@main private enum InstalledAvatarCheck {
    private enum Failure: Error { case check(String) }
    static func main() throws {
        guard [7, 8].contains(CommandLine.arguments.count) else { throw Failure.check("Supply ISO, GTA3.IMG, PED.IFP, expected locomotion CLP1") }
        let paths = CommandLine.arguments.dropFirst().prefix(6).map { URL(fileURLWithPath: $0) }
        let ifp = try Data(contentsOf: paths[2]), reference = try Data(contentsOf: paths[3])
        let converted = try NativeIFPAnimation.convert(ifp)
        guard converted.clp1 == reference, converted.clips == NativeIFPAnimation.locomotion else { throw Failure.check("Native keys differ from the independent desktop conversion") }
        do {
            _ = try NativeIFPAnimation.convert(ifp, selecting: nil, maximumConvertedBytes: 1024)
            throw Failure.check("Full output exceeded the caller's working memory budget")
        } catch NativeIFPAnimation.Failure.invalid { }
        for bad in [Data(ifp.dropLast()), Data(ifp.prefix(20))] {
            do { _ = try NativeIFPAnimation.convert(bad) } catch { continue }
            throw Failure.check("Truncated IFP accepted")
        }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("zgta-avatar-test-\(UUID())", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = NativeResourceStore(root: directory)
        guard try NativeISOAvatarInstallation.load(from: store) == nil else { throw Failure.check("Unexpected existing avatar") }
        let archive = try NativeISOArchiveModel(archive: paths[1])
        let result = try NativeISOAvatarInstallation.install(from: paths[0], using: archive, store: store, cancellation: .init())
        guard result.modelID == 7, result.modelName == "male01", let reopened = try NativeISOAvatarInstallation.load(from: NativeResourceStore(root: directory)),
              result.plan.skeleton.frames.count == reopened.plan.skeleton.frames.count, reopened.locomotion.walk == "walk_civi",
              reopened.locomotion.sprint == "sprint_panic", reopened.locomotion.walkStart == "walk_start", !store.snapshot.hasPlayableInstallation else { throw Failure.check("Lost or changed original ped on reopen") }
        guard let gpu = MTLCreateSystemDefaultDevice() else { throw Failure.check("No Metal device for original skinned-pose acceptance") }
        let uploaded = try NativeRenderWarePedModel.Uploaded(plan: reopened.plan, device: gpu)
        guard let duration = reopened.library.duration(of: "walk_civi"), duration > 0,
              let first = uploaded.actor.pose(clip: "walk_civi", elapsed: 0, library: reopened.library),
              let second = uploaded.actor.pose(clip: "walk_civi", elapsed: duration / 3, library: reopened.library),
              first.palette.count == reopened.plan.skeleton.bones.count, second.palette.count == first.palette.count else { throw Failure.check("Actor cannot sample the original walking gait") }
        let a = uploaded.actor.positions(pose: first), b = uploaded.actor.positions(pose: second)
        let moved = zip(a, b).filter { simd_distance($0.0, $0.1) > 0.01 }.count
        guard a.count == b.count, moved > a.count / 10 else { throw Failure.check("Walking clip failed to deform the original skinned mesh") }
        let shaderRoot = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("ios/App")
        let shaderText = try ["NativeRenderWareModel.metal", "NativeRenderWarePedModel.metal"].map { try String(contentsOf: shaderRoot.appendingPathComponent($0), encoding: .utf8) }.joined(separator: "\n")
        let shaders = try gpu.makeLibrary(source: shaderText, options: nil)
        let pipelines = try NativeRenderWarePedModel.Pipelines(device: gpu, library: shaders, color: .rgba8Unorm)
        func makeProjection(_ points: [SIMD3<Float>]) -> simd_float4x4 {
            let x = points.map(\.x), z = points.map(\.z)
            let minX = x.min()!, maxX = x.max()!, minZ = z.min()!, maxZ = z.max()!
            let sx = 1.8 / max(0.001, maxX - minX), sz = 1.8 / max(0.001, maxZ - minZ)
            return simd_float4x4(SIMD4(sx, 0, 0, 0), SIMD4(0, 0, 0, 0), SIMD4(0, sz, 0, 0),
                                 SIMD4(-(minX + maxX) * sx / 2, -(minZ + maxZ) * sz / 2, 0.5, 1))
        }
        let projection = makeProjection(a + b)
        func render(_ pose: NativeSkeletalActor.Pose, actor: NativeRenderWarePedModel.Uploaded,
                    viewProjection: simd_float4x4? = nil) throws -> Data {
            let size = 64, rowBytes = 256
            let colorSpec = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: size, height: size, mipmapped: false)
            let depthSpec = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .depth32Float, width: size, height: size, mipmapped: false)
            colorSpec.usage = [.renderTarget]; colorSpec.storageMode = .private
            depthSpec.usage = [.renderTarget]; depthSpec.storageMode = .private
            guard let color = gpu.makeTexture(descriptor: colorSpec), let depth = gpu.makeTexture(descriptor: depthSpec),
                  let queue = gpu.makeCommandQueue(), let commands = queue.makeCommandBuffer(),
                  let output = gpu.makeBuffer(length: size * rowBytes, options: .storageModeShared) else { throw Failure.check("Metal target allocation") }
            let pass = MTLRenderPassDescriptor(); pass.colorAttachments[0].texture = color
            pass.colorAttachments[0].loadAction = .clear; pass.colorAttachments[0].storeAction = .store
            pass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)
            pass.depthAttachment.texture = depth; pass.depthAttachment.loadAction = .clear; pass.depthAttachment.clearDepth = 1
            guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { throw Failure.check("Metal render encoder") }
            for draw in actor.plan.model.draws.indices { try actor.encode(drawIndex: draw, pose: pose, encoder: encoder, pipelines: pipelines, viewProjection: viewProjection ?? projection, worldTransform: matrix_identity_float4x4) }
            encoder.endEncoding()
            guard let copy = commands.makeBlitCommandEncoder() else { throw Failure.check("Metal readback encoder") }
            copy.copy(from: color, sourceSlice: 0, sourceLevel: 0, sourceOrigin: .init(), sourceSize: .init(width: size, height: size, depth: 1),
                      to: output, destinationOffset: 0, destinationBytesPerRow: rowBytes, destinationBytesPerImage: size * rowBytes)
            copy.endEncoding(); commands.commit(); commands.waitUntilCompleted()
            guard commands.status == .completed else { throw Failure.check("GPU draw failed") }
            let image = Data(bytes: output.contents(), count: size * rowBytes)
            guard stride(from: 3, to: image.count, by: 4).filter({ image[$0] > 0 }).count > 20 else { throw Failure.check("Empty walking frame") }
            return image
        }
        let firstFrame = try render(first, actor: uploaded)
        guard try firstFrame != render(second, actor: uploaded) else { throw Failure.check("Actual Metal frames do not change with the gait") }
        let expectedPeers = [0: "null", 2: "maccer", 105: "fam1", 287: "army"]
        guard let player = reopened.peers[0], player.locomotion.walk == "walk_player",
              player.locomotion.run == "run_player", player.locomotion.sprint == "sprint_civi",
              reopened.playerIssue == nil, result.playerIssue == nil else { throw Failure.check("Original assembled player or player gait missing") }
        guard reopened.peers.mapValues(\.modelName) == expectedPeers,
              result.peers.mapValues(\.modelName) == expectedPeers else { throw Failure.check("An ISO multiplayer skin was lost during install or reopen") }
        var frames = Set([firstFrame])
        for id in expectedPeers.keys.sorted() {
            guard let peer = reopened.peers[id], peer.library === reopened.library else { throw Failure.check("Multiplayer skin lost the shared animation library") }
            let mesh = try NativeRenderWarePedModel.Uploaded(plan: peer.plan, device: gpu)
            guard let duration = peer.library.duration(of: peer.locomotion.walk),
                  let pose = mesh.actor.pose(clip: peer.locomotion.walk, elapsed: duration / 3, library: peer.library),
                  pose.palette.count == peer.plan.skeleton.bones.count,
                  frames.insert(try render(pose, actor: mesh)).inserted else { throw Failure.check("Missing or indistinguishable original multiplayer actor frame") }
            print("PASS original skin \(id) \(peer.modelName), \(peer.locomotion.walk), \(pose.palette.count) bones, distinct textured Metal frame")
        }
        #if ZGTA_ISO_SECTION
        try verifyOptionalEffectMembers()
        if CommandLine.arguments.last == "--whole-section" {
            let combinedStore = NativeResourceStore(root: directory.appendingPathComponent("section", isDirectory: true))
            let installed = try NativeISOWalkingWorldInstallation.install(from: paths[0], store: combinedStore, cancellation: .init(), requirePlayableAvatar: true)
            let actor = try installed.avatar.get()
            guard actor.modelID == 7, let primary = try NativeISORegionInstallation.load(from: combinedStore),
                  let saved = try NativeISORegionInstallation.loadWalkingCoverage(from: NativeResourceStore(root: combinedStore.root)),
                  primary.cells == [NativeISOGeographicSection.cell],
                  Array(saved.cells.prefix(NativeISOGeographicSection.supportedCells.count)) == NativeISOGeographicSection.supportedCells,
                  saved.models.count > primary.models.count, saved.sources.count > primary.sources.count,
                  saved.sources == installed.region.sources, saved.cells == installed.region.cells, saved.stagedDictionaries.isEmpty,
                  Set(primary.sources).isSubset(of: Set(saved.sources)),
                  let embedded = saved.walkingAvatarReceipt, saved.instances.count > 2, saved.models.count >= 5,
                  saved.collisions.count == saved.models.count, saved.sources.count == saved.instances.count,
                  Set(saved.sources).count == saved.sources.count, saved.sourceSlots == Array(saved.instances.indices),
                  saved.sources.contains(where: { $0.sourcePath == "lae_stream4.ipl" && $0.originalSlot == 160 }),
                  saved.models[5391] != nil, saved.textureDictionaryIDs[5391] == saved.textureDictionaryIDs[5504],
                  saved.sources.count > 254, saved.models.count > 52, saved.models[5512] != nil, saved.models[5474] != nil,
                  saved.sources.contains(where: { $0.sourcePath == "lae_stream1.ipl" && $0.originalSlot == 173 }),
                  saved.sources.contains(where: { $0.sourcePath.contains("lae2") }),
                  Set(saved.textureDictionaryIDs.values).count < saved.models.count, !saved.skipped.isEmpty,
                  try NativeISOAvatarInstallation.restore(embedded).locomotion.walk == "walk_civi" else { throw Failure.check("The staged section and avatar did not reopen together") }
            let firstRoadFeet = SIMD3<Float>(2046, -1613, 12.3828125)
            guard let graph = saved.roadPaths, graph.loadedAreas == (0..<64).map(UInt16.init),
                  let lane = graph.localRoad(near: firstRoadFeet, facing: SIMD2(1,0)),
                  lane.start == NativeOriginalPathAddress(area:14,node:133), lane.end == NativeOriginalPathAddress(area:14,node:521),
                  lane.forward == SIMD2(1,0), lane.point == SIMD3(2046,-1612.25,12.375),
                  graph.localRoad(near: firstRoadFeet + SIMD3(0,0,100), facing: .zero) == nil else {
                throw Failure.check("Source-detached road navigation lost the original East Los Santos street segment")
            }
            let centralPath = "data/maps/la/lan.ipl"
            func fromCentral(_ source: NativeISORegionInstallation.Source) -> Bool {
                source.sourcePath == centralPath || source.sourcePath.hasPrefix("lan_stream")
            }
            let centralRows = saved.sources.indices.filter { fromCentral(saved.sources[$0]) }
            let easternRows = saved.sources.indices.filter { !fromCentral(saved.sources[$0]) }
            let centralIDs = Set(centralRows.map { saved.instances[$0].modelID })
            let farEast = NativeISOGeographicSection.farEastRoad
            let easternRoads: [(String, Int, Int, SIMD3<Float>)] = [
                ("lae2_stream1.ipl", 164, 17611, .init(2284.6640625, -1656.7109375, 13.958228)),
                ("lae2_stream2.ipl", 147, 17612, .init(2408.09375, -1658.90625, 12.3828125)),
                ("lae2_stream0.ipl", 4, 17613, .init(2489.296875, -1668.5, 12.34375)),
                ("lae2_stream0.ipl", 76, 17600, .init(2585.2578125, -1732.34375, 12.3828125)),
                ("lae2_stream0.ipl", 278, 17604, .init(2690.296875, -1657.3046875, 10.598568)),
            ]
            let legacyCellCount = NativeISOGeographicSection.supportedCells.count
            let originalCenters: [SIMD3<Float>] = [
                SIMD3(1177.25,-1812.875,12.625), SIMD3(1267.375,-1852.25,12.375), SIMD3(1358.875,-1866.875,12.375),
                SIMD3(1459.5,-1872.125,12.375), SIMD3(1553.75,-1872.125,12.375), SIMD3(1659.5,-1872.125,12.375),
                SIMD3(1736.125,-1817.125,12.25), SIMD3(1821.5,-1782.25,12.375), SIMD3(1926.125,-1752.25,12.375)
            ]
            let priorCellCount = legacyCellCount + originalCenters.count
            let crossDistrict = saved.cells.dropFirst(legacyCellCount).prefix(originalCenters.count)
            let airportCellCount = priorCellCount + 13
            let airportCells = saved.cells.dropFirst(priorCellCount).prefix(13)
            let waterfrontCells = saved.cells.dropFirst(airportCellCount).prefix(3)
            let runwayStart = airportCellCount + waterfrontCells.count
            let runwayCells = saved.cells.dropFirst(runwayStart).prefix(2)
            let airfieldCells = saved.cells.dropFirst(runwayStart + runwayCells.count).prefix(8)
            guard let runwayMidfield = saved.cells.firstIndex(where: { $0.center == SIMD3(1875, -2493.902, 12.5546875) }) else {
                throw Failure.check("The installed coverage is missing the verified original runway seam")
            }
            let countrysideCells = saved.cells.prefix(runwayMidfield).dropFirst(runwayStart + runwayCells.count + airfieldCells.count)
            let intercityCells = saved.cells.dropFirst(runwayMidfield + 1)
            let waterfrontRoute = try NativeISOGeographicSection.waterfrontRoute(in: graph)
            let airportRoute = try NativeISOGeographicSection.airportRoute(in: graph)
            let countrysideRoute = try NativeISOGeographicSection.countrysideRoute(in: graph)
            let sanFierroRoute = try NativeISOGeographicSection.sanFierroRoute(in: graph)
            let lasVenturasRoute = try NativeISOGeographicSection.lasVenturasRoute(in: graph)
            let dohertyRoad = NativeISORegionInstallation.Source(sourcePath: "data/maps/sf/sfse.ipl", originalSlot: 487)
            guard !countrysideCells.isEmpty, (countrysideCells.last?.center.x ?? 0) < -100,
                  countrysideRoute.addresses.first == .init(area: 13, node: 240),
                  countrysideRoute.addresses.last == .init(area: 11, node: 193),
                  countrysideRoute.addresses.count == 162, abs(countrysideRoute.distance - 1873.5510850011822) < 0.01,
                  saved.sources.contains(where: { $0.sourcePath.hasPrefix("country") || $0.sourcePath.hasPrefix("data/maps/country/") }) else {
                throw Failure.check("The installed western countryside corridor did not reopen with its original terrain and navigation")
            }
            guard intercityCells.contains(where: { $0.center.x < -1950 && $0.center.y > 40 }),
                  sanFierroRoute.addresses.first == .init(area: 13, node: 240), sanFierroRoute.addresses.last == .init(area: 33, node: 190),
                  sanFierroRoute.addresses.count == 432, abs(sanFierroRoute.distance - 5438.5229821168505) < 0.01,
                  let roadIndex = saved.sources.firstIndex(of: dohertyRoad), saved.instances[roadIndex].modelID == 11308,
                  saved.instances[roadIndex].interior == 13,
                  saved.instances.allSatisfy(\.isVisibleInExterior) else {
                throw Failure.check("The installed San Fierro corridor did not reopen with its original terrain and navigation")
            }
            guard intercityCells.contains(where: { $0.center.x > 1950 && $0.center.y > 975 }),
                  lasVenturasRoute.addresses.first == .init(area: 13, node: 240), lasVenturasRoute.addresses.last == .init(area: 46, node: 242),
                  lasVenturasRoute.addresses.count == 210, abs(lasVenturasRoute.distance - 3503.299) < 0.01,
                  saved.sources.contains(where: { $0.sourcePath.hasPrefix("vegas") || $0.sourcePath.hasPrefix("data/maps/vegas/") }) else {
                throw Failure.check("The installed Las Venturas corridor did not reopen with its original terrain and navigation")
            }
            let terminal = NativeISORegionInstallation.Source(sourcePath: "las_stream0.ipl", originalSlot: 131)
            guard airportRoute.addresses.first == .init(area: 13, node: 234),
                  airportRoute.addresses.last == .init(area: 6, node: 271),
                  airportRoute.addresses.count == 89, abs(airportRoute.distance - 1535.9452853634614) < 0.01,
                  airportCells.count == 13, airportCells.first?.center == SIMD3(1087.375,-1852.25,12.375),
                  airportCells.last?.center == SIMD3(1668,-2319.125,12.375),
                  let terminalIndex = saved.sources.firstIndex(of: terminal), saved.instances[terminalIndex].modelID == 4830,
                  let terminalModel = saved.models[4830], !terminalModel.draws.isEmpty, !terminalModel.textures.isEmpty,
                  saved.collisions[4830]?.hasCollisionVolumes == true else {
                throw Failure.check("The airport terminal route and its original textured placement did not reopen")
            }
            let supportPlacements: [(Int,Int)] = [(2,6065),(75,6188),(76,6189)]
            guard waterfrontRoute.addresses.first == .init(area: 13, node: 63),
                  waterfrontRoute.addresses.last == .init(area: 13, node: 443),
                  waterfrontRoute.addresses.count == 22, abs(waterfrontRoute.distance - 283.35137029546036) < 0.01,
                  waterfrontCells.map(\.center) == [SIMD3(989.875,-1855.5,11.75), SIMD3(899.5,-1855.125,8.375),
                                                       SIMD3(836.375,-1985,11.8671875)],
                  supportPlacements.allSatisfy({ slot, id in
                      guard let index = saved.sources.firstIndex(of: .init(sourcePath: "data/maps/la/law.ipl", originalSlot: slot)) else { return false }
                      return saved.instances[index].modelID == id && saved.collisions[id]?.hasCollisionVolumes == true
                          && saved.models[id]?.textures.isEmpty == false
                  }) else { throw Failure.check("The original Santa Maria road and pier assets did not reopen") }
            guard runwayCells.map(\.center) == [SIMD3(1517.15625,-2449.648438,12.5546875),
                                                   SIMD3(1515.40625,-2602.507813,12.546875)],
                  [(28,4865),(29,4866)].allSatisfy({ slot, id in
                      guard let row = saved.sources.firstIndex(of: .init(sourcePath: "data/maps/la/las.ipl", originalSlot: slot)) else { return false }
                      return saved.instances[row].modelID == id && saved.collisions[id]?.hasCollisionVolumes == true &&
                          saved.models[id]?.textures.isEmpty == false
                  }) else { throw Failure.check("The saved original west runway is missing a source placement or floor") }
            guard airfieldCells.count == 8,
                  [(30,4867),(32,4869),(144,5002),(145,5003),(146,5004)].allSatisfy({ slot, id in
                      guard let row = saved.sources.firstIndex(of: .init(sourcePath: "data/maps/la/las.ipl", originalSlot: slot)) else { return false }
                      return saved.instances[row].modelID == id && saved.collisions[id]?.hasCollisionVolumes == true &&
                          saved.models[id]?.textures.isEmpty == false
                  }) else { throw Failure.check("The extended airfield lost an original runway or apron model") }
            guard crossDistrict.map(\.center) == originalCenters, saved.cells[5] == farEast,
                  saved.placementGroups?.count == 26, saved.sources.contains(where: { $0.sourcePath.hasPrefix("las_stream") }),
                  easternRows.count > 502, centralRows.count >= 25,
                  centralIDs.isSuperset(of: [647,700,713,1215,1280,1290,4101,4102,4103,4108]),
                  centralIDs.allSatisfy({ saved.models[$0]?.draws.isEmpty == false && saved.collisions[$0] != nil }),
                  saved.collisions[647]?.isAuthoredNonSolid == true,
                  let arrival = saved.collisions[4103], arrival.boxes.count == 22, arrival.mesh.faces.count == 268,
                  saved.collisions[4108]?.mesh.faces.count == 76 else {
                throw Failure.check("Restored coverage differs from the exterior near-detail census in the original text and streamed IPLs")
            }
            let easternMembers = try Dictionary(uniqueKeysWithValues: Set(easternRoads.map { $0.0 }).map { member in
                (member, try NativeWorldStreamIPL.decode(archive.readPlacement(named: member)).instances)
            })
            for (offset, road) in easternRoads.enumerated() {
                let (member, slot, model, _) = road
                let source = NativeISORegionInstallation.Source(sourcePath: member, originalSlot: slot)
                guard let rows = easternMembers[member], rows.indices.contains(slot), rows[slot].modelID == model,
                      let index = saved.sources.firstIndex(of: source),
                      saved.instances[index].modelID == model, saved.instances[index].position == rows[slot].position,
                      saved.cells[offset + 5].center == rows[slot].position,
                      let plan = saved.models[model], !plan.draws.isEmpty, !plan.textures.isEmpty,
                      saved.collisions[model]?.hasCollisionVolumes == true else {
                    throw Failure.check("Eastern road lost original placement, texture or collision: \(model)")
                }
                _ = try NativeRenderWareModel.Uploaded(plan: plan, device: gpu)
            }
            print("PASS five original LAe2 road placements, textured Metal uploads and matching collision, including four newly installed cells.")
            fflush(stdout)
            for (id, model, dictionary) in [(4103,"staples_lan","stapl"), (4108,"roads01b_lan","lanroad"), (4101,"expo_lan","stapl")] {
                let pair = try archive.sourcePair(modelName: model, textureName: dictionary, cancellation: nil)
                guard saved.textureDictionaryIDs[id] == NativeISORegionInstallation.digest(pair.txd),
                      let plan = saved.models[id], !plan.draws.isEmpty, !plan.textures.isEmpty
                else { throw Failure.check("Commerce geometry lost its authored texture dictionary") }
                _ = try NativeRenderWareModel.Uploaded(plan: plan, device: gpu)
            }
            let weaponNames = ["colt45", "silenced", "desert_eagle", "chromegun", "sawnoff", "shotgspa",
                               "micro_uzi", "mp5lng", "ak47", "m4", "tec9", "cuntgun", "sniper"]
            let weaponIDs = Set(1...15).union(22...34).union([38,46])
            guard Set(saved.installedWeapons.keys) == weaponIDs,
                  Set(primary.installedWeapons.keys) == weaponIDs,
                  Set(installed.region.installedWeapons.keys) == weaponIDs else {
                throw Failure.check("Original held models were lost during install or reopen")
            }
            var excludedFlashCount = 0
            for (id, name) in weaponNames.enumerated().map({ (22 + $0.offset, $0.element) }) + [(38, "minigun"), (46, "gun_para")] {
                let pair = try archive.sourcePair(modelName: name, textureName: name, cancellation: nil)
                let dff = try NativeRenderWareDFF.decode(pair.dff)
                let names = Set(dff.frames.compactMap(\.name).filter { $0.lowercased().contains("flash") })
                let textures = try NativeRenderWareTXD.decode(pair.txd)
                guard let weapon = saved.installedWeapons[id], !weapon.draws.isEmpty,
                      let icon = saved.weaponAssets.icons[id], icon.width == 64, icon.height == 64,
                      let iconBytes = icon.dataProvider?.data as Data?,
                      textures.textures.first(where: { $0.lookupName == name + "icon" })?.mipLevels.first?.rgba8 == iconBytes,
                      names.isDisjoint(with: weapon.instances.compactMap(\.frameName)),
                      weapon.textures.allSatisfy({ actual in
                          textures.textures.contains {
                              $0.lookupName == actual.lookupName && $0.filterAddressing == actual.filterAddressing &&
                              $0.mipLevels.map(\.rgba8) == actual.mipLevels.map(\.rgba8)
                          }
                      }) else { throw Failure.check("Restored held weapon \(id) has incorrect original geometry or texture") }
                excludedFlashCount += names.count
                _ = try NativeRenderWareModel.Uploaded(plan: weapon, device: gpu)
            }
            for (id, name) in NativeMeleeDefinitions.OriginalWeapons.modelNames.sorted(by: { $0.key < $1.key }) {
                let pair = try archive.sourcePair(modelName: name, textureName: name, cancellation: nil)
                let originalTextures = try NativeRenderWareTXD.decode(pair.txd)
                guard let plan = saved.installedWeapons[id], !plan.draws.isEmpty,
                      plan.textures.allSatisfy({ actual in
                          originalTextures.textures.contains {
                              $0.lookupName == actual.lookupName && $0.filterAddressing == actual.filterAddressing &&
                              $0.mipLevels.map(\.rgba8) == actual.mipLevels.map(\.rgba8)
                          }
                      }), let metadata = saved.weaponAssets.originalMelee[id] else {
                    throw Failure.check("Original melee model/texture/profile missing after install")
                }
                _ = try NativeRenderWareModel.Uploaded(plan: plan, device: gpu)
                if id == 9 {
                    guard metadata.animation(duration: actor.library.duration(of:)) == nil else {
                        throw Failure.check("Chainsaw admitted without its continuous task")
                    }
                } else {
                    guard let animation = metadata.animation(duration: actor.library.duration(of:)),
                          metadata.definition.compatible(animation, duration: actor.library.duration(of:)) else {
                        throw Failure.check("Original melee clip markers do not match the installed animation library")
                    }
                }
            }
            guard excludedFlashCount > 0 else { throw Failure.check("Fixture has no original flash frames") }
            print("PASS 14 original firearms and original folded parachute reopened with their HUD icons; exact mips and samplers, \(excludedFlashCount) separated flash frames, Metal upload")
            for id in Array(22...34) + [38] {
                guard let standard = saved.installedFirearms[id]?.first(where: { $0.skill == 1 }),
                      let clips = standard.animationClips(duration: { actor.library.duration(of: $0) }),
                      clips["fire"] != nil, clips["crouchFire"] != nil,
                      (clips["reload"] != nil) == (standard.flags & 0x1000 != 0) else {
                    throw Failure.check("Original firearm \(id) has incompatible or missing animation roles")
                }
                if id == 33 || id == 34 {
                    guard standard.supportsAim, standard.firstPerson == (id == 34),
                          clips["fire"] == "rifle/rifle_fire", clips["crouchFire"] == "rifle/rifle_crouchfire" else {
                        throw Failure.check("The original long rifle used the wrong aim mode or animation association")
                    }
                }
            }
            let pack = try archive.sourcePair(modelName: "jetpack", textureName: "jetpack", cancellation: nil)
            let originalRig = try NativeRenderWareDFF.decode(pack.dff)
            guard let jet = saved.weaponAssets.jetpack, jet.frameByInstance == originalRig.atomics.map(\.frame),
                  jet.frames.map(\.name) == originalRig.frames.map(\.name),
                  jet.plan.draws.count == 3, jet.plan.textures.map(\.lookupName) == ["jetpac8bit128"] else {
                throw Failure.check("The original jetpack lost its body, nozzles or texture")
            }
            for (restored, source) in zip(jet.frames, originalRig.frames) {
                guard restored.localTransform == source.localTransform else { throw Failure.check("Wrong jetpack frame from installed source") }
            }
            _ = try NativeRenderWareModel.Uploaded(plan: jet.plan, device: gpu)
            print("PASS original jetpack body and both nozzle frame bindings, local mips and Metal upload")
            let originalCanopy = try archive.sourcePair(modelName: "parachute", textureName: "paracx", cancellation: nil)
            let canopies = try NativeRenderWareTXD.decode(originalCanopy.txd).textures
            guard let canopy = saved.weaponAssets.canopy, canopy.skeleton.bones.count == 31,
                  Set(canopy.model.textures.map(\.lookupName)) == ["parachute_e", "ripcord", "strings"],
                  canopy.model.textures.allSatisfy({ tex in
                      canopies.first(where: { $0.lookupName == tex.lookupName })?.mipLevels.map(\.rgba8) == tex.mipLevels.map(\.rgba8)
                  }), let duration = actor.library.duration(of: "parachute/para_float_o"), duration > 0 else {
                throw Failure.check("Original deployed canopy lost its rig, material or float clip during reopen")
            }
            let canopyGPU = try NativeRenderWarePedModel.Uploaded(plan: canopy, device: gpu, allowAccessory: true)
            let inflated = canopyGPU.actor.canopyPose(clip: "parachute/para_float_o", time: duration / 3, easing: 1,
                                                       pitch: 0, roll: 0, library: actor.library, previous: nil)
            let steered = canopyGPU.actor.canopyPose(clip: "parachute/para_steerl_o", time: duration / 3, easing: 1,
                                                     pitch: 0, roll: 0, library: actor.library, previous: nil)
            let projection = makeProjection(canopyGPU.actor.positions(pose: inflated) + canopyGPU.actor.positions(pose: steered))
            guard try render(inflated, actor: canopyGPU, viewProjection: projection) != render(steered, actor: canopyGPU, viewProjection: projection) else {
                throw Failure.check("Original canopy did not render distinct float and steering frames in Metal")
            }
            print("PASS original deployed parachute with 31 bones and all original textures, distinct float and steering Metal frames")
            if let copyPath = ProcessInfo.processInfo.environment["ZGTA_LOCAL_TEST_RECEIPTS"] {
                let fm = FileManager.default, target = URL(fileURLWithPath: copyPath, isDirectory: true)
                guard !fm.fileExists(atPath: target.path), let first = primary.adjacentReceiptID else {
                    throw Failure.check("Choose an unused local test receipt destination")
                }
                try fm.createDirectory(at: target, withIntermediateDirectories: true)
                for name in [NativeISORegionInstallation.receiptName] + ([first] + primary.additionalReceiptIDs).map({ "walking-east-" + $0 + ".zgta" }) {
                    try fm.copyItem(at: combinedStore.root.appendingPathComponent(name), to: target.appendingPathComponent(name))
                }
                print("Retained \(saved.cells.count) reopened original cells, \(saved.lodBySource.count) detail links in the private test directory"); fflush(stdout)
            }
            guard let atlasModel = saved.models[5538],
                  atlasModel.textures.contains(where: { $0.lookupName == "sjmloda991" }),
                  let atlasSlot = saved.sources.firstIndex(where: { $0.sourcePath == saved.placementPath && $0.originalSlot == 93 }),
                  saved.instances[atlasSlot].modelID == 5538, saved.collisions[5538] != nil else {
                throw Failure.check("Missing original model 5538 or its material from the 141-texture atlas")
            }
            let atlasPair = try archive.sourcePair(modelName: "lodroadbnj", textureName: "lod2lae1", cancellation: nil)
            var priorAtlasLimits = NativeRenderWareTXD.Limits.default
            priorAtlasLimits.maximumTextureCount = 128
            do {
                _ = try NativeRenderWareTXD.decode(atlasPair.txd, limits: priorAtlasLimits)
                throw Failure.check("Previous texture-count limit unexpectedly accepted the original 141-texture dictionary")
            } catch NativeRenderWareTXD.DecodeError.limitExceeded("texture count") { }
            let atlas = try NativeRenderWareTXD.decode(atlasPair.txd)
            guard atlas.textures.count == 141, atlas.decodedByteCount == 2_370_560,
                  saved.textureDictionaryIDs[5538] == NativeISORegionInstallation.digest(atlasPair.txd)
            else { throw Failure.check("Large atlas lost original dictionary identity, textures or mip levels") }
            print("PASS original LAe.ipl/93 LODroadbnj and bound sjmloda991 texture; 141 source textures in 2,370,560 decoded bytes")
            let parkingSource = try NativeWorldStreamIPL.decode(archive.readPlacement(named: "lae_stream4.ipl", cancellation: .init())).carGenerators
            let centralParking = saved.parkedGenerators.filter { fromCentral($0.source) }
            let easternParking = saved.parkedGenerators.filter { !fromCentral($0.source) }
            let centralParkingSource = try NativeWorldStreamIPL.decode(archive.readPlacement(named: "lan_stream0.ipl")).carGenerators
            let airportParkingSource = try NativeWorldStreamIPL.decode(archive.readPlacement(named: "las_stream0.ipl")).carGenerators
            let dodoSource = NativeISORegionInstallation.Source(sourcePath: "las_stream0.ipl", originalSlot: 2)
            guard airportParkingSource.indices.contains(2), let dodo = saved.parkedGenerators.first(where: { $0.source == dodoSource }),
                  dodo.car == airportParkingSource[2], dodo.car.modelID == 593,
                  dodo.car.position == SIMD3(1926.349976, -2289.639893, 12.6524),
                  abs(dodo.car.headingRadians + .pi / 2) < 0.00001 else {
                throw Failure.check("The installed Dodo parking generator differs from the original airport IPL")
            }
            guard let garage = centralParking.first(where: { $0.source == .init(sourcePath: "lan_stream0.ipl", originalSlot: 4) }),
                  centralParkingSource.indices.contains(4),
                  garage.car == centralParkingSource[4], garage.car.modelID == -1,
                  easternParking.filter({ $0.source.sourcePath == "lae_stream4.ipl" }).count >= 3, primary.parkedGenerators.isEmpty,
                  easternParking.filter({ $0.source.sourcePath == "lae_stream4.ipl" }).allSatisfy({ row in
                      row.source.sourcePath == "lae_stream4.ipl" && parkingSource.indices.contains(row.source.originalSlot) &&
                          row.car == parkingSource[row.source.originalSlot]
                  }) else { throw Failure.check("Installed parked sources differ from the supplied streamed IPL") }
            guard saved.installedVehicleSFX?.samples.count == 290,
                  saved.installedVehicleSFX?.routing?.records.count == 212,
                  saved.installedVehicleSFX?.roadVoices.count == 156,
                  saved.installedVehicleSFX?.trainVoices.count == 6,
                  saved.installedVehicleSFX?.format == NativeOriginalVehicleSFX.currentFormat, saved.vehicleSoundIssue == nil else {
                throw Failure.check("The original engine, horn and effects samples did not reopen in the ordinary installed region")
            }
            guard saved.installedFootSFX?.samples.count == 43, saved.installedFootSFX?.materials.count == 179,
                  saved.footSoundIssue == nil, let hud = saved.originalHUD, saved.hudIssue == nil,
                  hud.metrics1.widths.count == 208, hud.metrics2.widths.count == 208, hud.sprites["radar_north"] != nil else {
                throw Failure.check("The original footstep and HUD resources did not reopen from the receipt")
            }
            guard saved.visibilityHours[5661] == .init(on: 20, off: 6), primary.visibilityHours.isEmpty,
                  saved.collisions[5661]?.isAuthoredNonSolid == true, let lighting = saved.models[5661],
                  !lighting.draws.isEmpty, !lighting.textures.isEmpty,
                  zip(saved.sources, saved.instances).contains(where: { source, instance in
                      source.sourcePath == saved.placementPath && source.originalSlot == 230 && instance.modelID == 5661
                  }),
                  saved.skipped.filter({ fromCentral($0.source) }).allSatisfy({ $0.reason.hasPrefix("LOD proxy") }) else {
                throw Failure.check("The original timed hospital lighting is missing or has spurious collision")
            }
            for minute in 0..<1440 {
                let hour = Float(minute) / 60
                guard saved.isVisible(modelID: 5661, atHour: hour) == (minute >= 1200 || minute < 360),
                      saved.isVisible(modelID: 5504, atHour: hour) else { throw Failure.check("Incorrect original timed visibility") }
            }
            let boundaries: [(Float, Bool)] = [(5.999,true),(6,false),(19.999,false),(20,true),(24,true),(-1,true),(.nan,false)]
            for (hour, visible) in boundaries {
                guard saved.isVisible(modelID: 5661, atHour: hour) == visible else { throw Failure.check("Timed visibility transition drifted") }
            }
            print("PASS original LAe.ipl/230 hospital lighting, 20:00–06:00 visibility for all 1,440 minutes; authored non-solid collision")
            guard let windowDictionary = try archive.textureDictionary(named: "nitewin_lan", cancellation: nil),
                  let otherWindowDictionary = try archive.textureDictionary(named: "nitelites_lae2", cancellation: nil),
                  let sourceWindow = try NativeRenderWareTXD.decode(windowDictionary).textures.first(where: { $0.lookupName == "nitwin01_la" }),
                  try NativeRenderWareTXD.decode(otherWindowDictionary).textures.contains(sourceWindow),
                  let firstWindowDictionary = saved.textureDictionaryIDs[5057],
                  saved.textureDictionaryIDs[5058] == firstWindowDictionary else {
                throw Failure.check("Missing the independently source-matched night-window dictionary")
            }
            for id in [5057, 5058] {
                guard let model = saved.models[id], model.draws.count == 2, model.textures.contains(sourceWindow),
                      model.textures.map(\.lookupName).sorted() == ["neonwin1", "nitwin01_la"],
                      model.diagnostics.isEmpty, saved.collisions[id]?.isAuthoredNonSolid == true,
                      (0..<1440).allSatisfy({ minute in
                          saved.isVisible(modelID: id, atHour: Float(minute) / 60) == (minute >= 1200 || minute < 360)
                      }) else { throw Failure.check("Original timed night-window geometry or source pixels differ") }
                _ = try NativeRenderWareModel.Uploaded(plan: model, device: gpu)
            }
            print("PASS both original Los Santos night-window models, shared checked companion texture, Metal upload and 1,440 time samples")
            // Census of this disc across both parent text IPLs and all thirteen
            // binary streams, including linked children outside these four cells.
            let easternLinks = saved.lodBySource.filter { !fromCentral($0.key) }
            let centralLinks = saved.lodBySource.filter { fromCentral($0.key) }
            let missingMaterials = saved.skipped.filter { !fromCentral($0.source) && $0.reason.hasPrefix("LOD dictionary lacks material:") }
            guard missingMaterials.contains(where: { $0.modelID == 5547 }),
                  easternLinks.count + missingMaterials.count >= 98, primary.lodBySource.isEmpty,
                  centralLinks.count >= 3,
                  Set(saved.lodBySource.values.map(\.source)).count < saved.lodBySource.count,
                  Set(easternLinks.values.map(\.textureID)).count >= 7 else {
                throw Failure.check("The restored visual-only model links differ from the original four-cell census: links \(saved.lodBySource.count), omissions \(missingMaterials.map(\.modelID)), dictionaries \(Set(saved.lodBySource.values.map(\.textureID)).count)")
            }
            let group = easternLinks.filter { $0.value.source == .init(sourcePath: saved.placementPath, originalSlot: 71) }
            let groupChildren = [17, 18].map { NativeISORegionInstallation.Source(sourcePath: "lae_stream5.ipl", originalSlot: $0) }
            guard Set(group.keys) == Set(groupChildren), let proxy = group.values.first?.instance,
                  group.values.allSatisfy({ $0.modelID == 3662 && $0.nearModelID == 3661 && $0.nearDistance == 80 && $0.farDistance == 400 && $0.instance == proxy }) else {
                throw Failure.check("The source shared LOD lost a child or describes multiple distinct proxies")
            }
            let pagedWestModels: Set<Int> = [6075, 6082, 6084, 6173, 6177, 6178, 6179, 6180, 6181, 6182,
                                             6190, 6191, 6197, 6200, 6207, 6208, 6218, 6219]
            let restoredWest = saved.lodBySource.values.filter { $0.source.sourcePath == "data/maps/la/law.ipl" }
            guard pagedWestModels.isSubset(of: Set(restoredWest.map(\.modelID))), !saved.skipped.contains(where: {
                $0.reason == "LOD resident model budget" || $0.reason == "LOD model decode budget"
            }) else { throw Failure.check("The original western detail models were dropped before paging") }
            let originalDefinitions = try readOriginalLODDefinitions(iso: paths[0], directory: directory)
            var lodDictionaryCache = NativeISOModelInstallation.DictionaryCache()
            for (_, far) in saved.lodBySource {
                guard let name = far.instance.modelName, let definition = originalDefinitions[far.modelID],
                      name.lowercased() == definition.modelName.lowercased() else { throw Failure.check("Missing authored LOD model definition") }
                let dictionary = definition.textureName
                let original = try archive.sourcePair(modelName: name, textureName: dictionary, cancellation: nil)
                let plan = try far.mesh.plan(using: &lodDictionaryCache)
                guard far.geometryID == NativeISORegionInstallation.digest(original.dff),
                      far.textureID == NativeISORegionInstallation.digest(original.txd),
                      !plan.draws.isEmpty else { throw Failure.check("Distant geometry or texture is bound to a different source") }
            }
            print("PASS all 18 previously omitted original western LODs reopened from bounded model pages")
            let southernRoad = NativeISORegionInstallation.Source(sourcePath: "data/maps/la/las.ipl", originalSlot: 0)
            guard let lotProxy = saved.lodBySource[southernRoad], lotProxy.modelID == 4904,
                  lotProxy.nearModelID == 4809, lotProxy.farDistance == 450, saved.collisions[4904] == nil,
                  let first = try archive.textureDictionary(named: "newstuff_sfn", cancellation: nil),
                  let second = try archive.textureDictionary(named: "stuff2_sfn", cancellation: nil),
                  lotProxy.additionalTextureID == NativeISORegionInstallation.digest(first),
                  let expected = try NativeRenderWareTXD.decode(first).textures.first(where: { $0.lookupName == "carlot1_lan" }),
                  expected == (try NativeRenderWareTXD.decode(second).textures.first(where: { $0.lookupName == "carlot1_lan" })) else {
                throw Failure.check("The southern road LOD is missing its verified identical original archive texture")
            }
            let restoredLot = try lotProxy.mesh.plan(using: &lodDictionaryCache)
            guard restoredLot.textures.contains(expected), !restoredLot.draws.isEmpty else {
                throw Failure.check("The original carlot1_lan material was not bound on restore")
            }
            _ = try NativeRenderWareModel.Uploaded(plan: restoredLot, device: gpu)
            print("PASS original LA South road proxy 4904 uses the exact identical carlot1_lan texture from both original archive dictionaries")
            let supplemented = easternLinks.values.filter { $0.additionalTextureID != nil }
            guard Set(supplemented.map(\.modelID)).isSuperset(of: [5527, 5530]) else {
                throw Failure.check("Expected precisely the two recoverable original LOD texture dictionaries")
            }
            for (id, names) in [(5527, ["bigblue2", "sanpedock7"]), (5530, ["comptwall36", "comptwall37"])] {
                guard let far = supplemented.first(where: { $0.modelID == id }),
                      let nearID = far.nearModelID, far.additionalTextureID == saved.textureDictionaryIDs[nearID],
                      let near = originalDefinitions[nearID] else { throw Failure.check("Missing original linked material source") }
                let pair = try archive.sourcePair(modelName: near.modelName, textureName: near.textureName, cancellation: nil)
                let source = try NativeRenderWareTXD.decode(pair.txd)
                guard far.additionalTextureID == NativeISORegionInstallation.digest(pair.txd) else {
                    throw Failure.check("Supplemental materials are bound to a different original dictionary")
                }
                let plan = try far.mesh.plan(using: &lodDictionaryCache)
                for name in names {
                    guard let expected = source.textures.first(where: { $0.lookupName == name }),
                          let actual = plan.textures.first(where: { $0.lookupName == name }),
                          actual.filterAddressing == expected.filterAddressing,
                          actual.mipLevels.map(\.rgba8) == expected.mipLevels.map(\.rgba8) else {
                        throw Failure.check("Wrong original pixels or sampler for the linked material " + name)
                    }
                }
            }
            print("PASS two distant models recover missing material pixels and samplers from their directly linked original near dictionaries")
            for (slot, nearID, parentSlot, farID, distance) in [(64,5504,103,5548,170), (62,5472,119,5564,185)] {
                let nearSource = NativeISORegionInstallation.Source(sourcePath: saved.placementPath, originalSlot: slot)
                guard let far = saved.lodBySource[nearSource], far.nearModelID == nearID, far.nearDistance == Float(distance),
                      far.source == .init(sourcePath: saved.placementPath, originalSlot: parentSlot), far.modelID == farID,
                      far.farDistance == 1500, let nearIndex = saved.sources.firstIndex(of: nearSource),
                      far.instance.position == saved.instances[nearIndex].position,
                      saved.collisions[farID] == nil, !saved.sources.contains(far.source) else {
                    throw Failure.check("Wrong original long-distance road or physical role")
                }
                let plan = try far.mesh.plan(using: &lodDictionaryCache)
                guard !plan.draws.isEmpty, !plan.textures.isEmpty else { throw Failure.check("Original long-distance road is empty") }
                _ = try NativeRenderWareModel.Uploaded(plan: plan, device: gpu)
            }
            for (slot, nearID, parentSlot, farID, distance) in [(119,4103,67,4104,150), (122,4108,22,4041,140), (124,4101,68,4105,150)] {
                let near = NativeISORegionInstallation.Source(sourcePath: "lan_stream0.ipl", originalSlot: slot)
                guard let far = centralLinks[near], far.nearModelID == nearID, far.nearDistance == Float(distance),
                      far.source == .init(sourcePath: centralPath, originalSlot: parentSlot), far.modelID == farID,
                      far.farDistance == 450, !saved.sources.contains(far.source), saved.collisions[farID] == nil else {
                    throw Failure.check("Commerce lost its source model, parent or 450 m draw distance")
                }
            }
            print("PASS \(easternLinks.count) eastern near/far links and all three central links, with original dictionary hashes and distinct near/far distances")
            try verifyWaterTexture(region: saved, iso: paths[0], directory: directory)
            try verifyRadar(region: saved, archive: archive)
            try verifyStreetVisibility(region: saved, device: gpu, shaders: shaders)
            let vehicle = try verifyVehicle(in: saved, iso: paths[0], archive: archive, store: combinedStore,
                                            temporaryDirectory: directory, device: gpu, library: actor.library)
            let motorcycleAudioFingerprints = [
                "47_0": "18ef7bee6aead1ef1f62a2407bb60dcb8bd4ce0406afeecd24d0665be5ba7049",
                "47_1": "9d0dac4645205202a1b7a11794f2ddf383d3823b1b326e40806d786bbeddd9f2",
                "48_0": "7ba6065807781c9eb1d420b44a4fd1dfe6fddd2d9f9ebf91732cc64ad9641f42",
                "48_1": "d3f6cef1fcd6a971fbf6625d528e482bc5d8ef6fd89092c49c40e4ddb6cfdab5",
                "48_2": "b79e1312247ed0f27f0d057e38ec9380e4c2c0539a70dab773744cad8c8179bc",
                "74_6": "f4ec9a5178cc5c92454c7c0b750ea6bbc6252e4ddd25b3881dd3c31544876db9",
            ]
            guard let vehicleAudio = saved.installedVehicleSFX, vehicleAudio.samples["74_10"] != nil,
                  vehicleAudio.samples["74_11"] != nil else {
                throw Failure.check("Original motorcycle audio extension lost an existing police siren")
            }
            for (name, digest) in motorcycleAudioFingerprints {
                guard let sample = vehicleAudio.samples[name],
                      NativeISORegionInstallation.digest(sample.wav) == digest else {
                    throw Failure.check("Sanchez sample differs from the independent original decode: " + name)
                }
            }
            print("PASS original Sanchez idle, run-up and horn, six exact WAVs alongside the existing sirens")
            let stop = NativeISOExtraction.Cancellation()
            let expectedTags = [1490: [77, 78, 79], 1524: [203, 204]]
            for (modelID, slots) in expectedTags {
                guard let collider = saved.collisions[modelID], collider.version == .col3, collider.flags == 0,
                      collider.isAuthoredNonSolid, !collider.hasCollisionVolumes, collider.shadowMesh == nil,
                      let plan = saved.models[modelID], saved.tagModelIDs.contains(modelID),
                      saved.showsInitialMaterial(0, of: modelID), !saved.showsInitialMaterial(1, of: modelID)
                else { throw Failure.check("Original graffiti model, material state or empty COL record lost") }
                let materials = Set(plan.draws.map { draw in plan.geometries[plan.instances[draw.instance].geometry].parts[draw.part].material })
                guard materials.contains(0), materials.contains(1), slots.allSatisfy({ slot in
                    zip(saved.sources, saved.instances).contains { source, instance in
                        source.sourcePath == saved.placementPath && source.originalSlot == slot && instance.modelID == modelID
                    }
                }) else { throw Failure.check("Both authored graffiti layers and all original placements are required") }
            }
            guard saved.showsInitialMaterial(1, of: 5504), saved.collisions[5504]?.hasCollisionVolumes == true else { throw Failure.check("The decorative model affected road materials or physics") }
            #if ZGTA_ISO_PHYSICS
            guard let world = SwiftRapierWorld(gravity: .zero), !saved.cells.isEmpty else { throw Failure.check("Missing physics or geographic bounds") }
            let tagPlacements = saved.instances.filter { saved.tagModelIDs.contains($0.modelID) }
            let tagsOnly = try NativeInstalledSectionCollision(world: world, instances: tagPlacements, sourceSlots: Array(tagPlacements.indices), collisions: saved.collisions)
            guard primary.instances.filter({ primary.tagModelIDs.contains($0.modelID) }).count >= 5, tagPlacements.count >= 5, tagsOnly.owner.instanceCount == 0, tagsOnly.owner.colliderCount == 0,
                  world.step(), tagPlacements.allSatisfy({ tagsOnly.support(near: $0.position, above: 2, below: 6, excluding: []) == nil }) else { throw Failure.check("Non-solid graffiti registered a body or fabricated a floor") }
            let solidSlots = saved.instances.indices.filter { saved.collisions[saved.instances[$0].modelID]?.hasCollisionVolumes == true }
            let solidPlacements = solidSlots.map { saved.instances[$0] }
            // Exercise every installed authored shape under the production budgets.
            // Only a bounded neighborhood can be active during gameplay.
            for first in stride(from: 0, to: solidSlots.count, by: 128) {
                let slots = Array(solidSlots[first..<min(first + 128, solidSlots.count)])
                let batch = try NativeInstalledSectionCollision(world: world,
                    instances: slots.map { saved.instances[$0] }, sourceSlots: slots, collisions: saved.collisions)
                guard world.step(), batch.owner.instanceCount == slots.count,
                      slots.allSatisfy({ batch.owner.bodyID(for: UInt64($0)) != nil }) else {
                    throw Failure.check("Original collision registration lost one or more placements in batch starting at \(first)")
                }
                batch.owner.removeAll()
            }
            let firstFocus = saved.cells[0].center
            let physics = try NativeInstalledSectionCollision(world: world, instances: saved.instances, sourceSlots: saved.sourceSlots,
                collisions: saved.collisions, walkingAreas: saved.cells.map { ($0.center, $0.radius) }, streamingNear: firstFocus)
            var lastProbeFocus = firstFocus
            func seekPhysics(_ point: SIMD3<Float>, force: Bool = false) throws {
                guard force || simd_length_squared(point - lastProbeFocus) >= 12 * 12 else { return }
                try physics.stream(near: point, force: true)
                guard world.step() else { throw Failure.check("Could not advance streamed original collision at \(point)") }
                lastProbeFocus = point
            }
            guard world.step() else { throw Failure.check("Could not initialize streamed collision probes") }
            let planarBuilding = NativeISORegionInstallation.Source(sourcePath: "lan_stream1.ipl", originalSlot: 189)
            guard let flatOccurrence = saved.sources.firstIndex(of: planarBuilding) else {
                throw Failure.check("The original downtown planar collision owner is missing")
            }
            try seekPhysics(saved.instances[flatOccurrence].position, force: true)
            guard
                  saved.instances[flatOccurrence].modelID == 4018,
                  let boxes = saved.collisions[4018]?.boxes, boxes.indices.contains(13),
                  boxes[13].minimum.y == boxes[13].maximum.y, boxes[13].minimum.x < boxes[13].maximum.x,
                  physics.owner.bodyID(for: UInt64(flatOccurrence)) != nil else {
                throw Failure.check("The original downtown building lost its planar collision box")
            }
            print("PASS original downtown building lan_stream1/189 and its flat box kept in Rapier")
            for parking in saved.parkedGenerators {
                try seekPhysics(parking.car.position)
                guard physics.containsMappedPosition(parking.car.position),
                      let floor = physics.support(near: parking.car.position, above: 1, below: 3, excluding: []) else {
                    throw Failure.check("No authored walkable surface at original car generator \(parking.source.originalSlot)")
                }
                print("PASS original parking surface \(parking.source.sourcePath)/\(parking.source.originalSlot) at \(floor)")
            }
            let origin = SIMD3<Double>(NativeISOGeographicSection.centralArrival.center)
            let destination = SIMD3<Double>(NativeISOGeographicSection.cell.center)
            guard let from = try graph.nearest(to: origin, kind: .vehicle, maximumDistance: 40),
                  let to = try graph.nearest(to: destination, kind: .vehicle, maximumDistance: 40),
                  let route = try graph.route(from: from.address, to: to.address, kind: .vehicle, withinLoadedAreas: true),
                  route.addresses.count == 79, abs(route.distance - 1215.107548535793) < 0.01 else {
                throw Failure.check("Original Commerce-to-Idlewood vehicle route was lost")
            }
            let routePoints = try route.addresses.map { SIMD3<Float>(try graph.node($0).position) }
            var routeSamples = 0
            var expoWallProbes = 0
            var unavailableRoad: [SIMD3<Float>] = []
            for (a, b) in zip(routePoints, routePoints.dropFirst()) {
                let pieces = max(1, Int(ceil(simd_distance(a, b) / 2)))
                for step in 0...pieces {
                    let point = a + (b - a) * Float(step) / Float(pieces)
                    try seekPhysics(point)
                    routeSamples += 1
                    if physics.support(near: point, above: 0.9, below: 1.15, excluding: []) != nil { continue }
                    // The disc's path nodes touch the original Expo wall on
                    // this block. Sample the street on its west side as well.
                    let origin = SwiftRapierWorld.gtaToRapier(point + SIMD3(0,0,0.9))
                    if let hit = world.raycast(origin: origin, direction: SIMD3(0,-1,0), distance: 2.05),
                       hit.distance == 0,
                       let meta = physics.owner.metadata(collider: hit.collider, triangle: hit.triangle),
                       let index = Int(exactly: meta.entityID), saved.sources.indices.contains(index),
                       saved.sources[index] == .init(sourcePath: "lan_stream0.ipl", originalSlot: 124),
                       saved.instances[index].modelID == 4101,
                       case .box = meta.primitive,
                       let road = physics.support(near: point + SIMD3(-2.6,0,0), above: 0.9, below: 1.15, excluding: []),
                       abs(road.z - point.z) < 0.4 {
                        expoWallProbes += 1
                    } else {
                        unavailableRoad.append(point)
                    }
                }
            }
            guard unavailableRoad.isEmpty else {
                throw Failure.check("Original road route missing floor at \(unavailableRoad.count) of \(routeSamples) probes: \(Array(unavailableRoad.prefix(12)))")
            }
            print("PASS \(routeSamples) original road-floor probes across the \(route.distance) m Commerce-to-Idlewood route, \(expoWallProbes) next to the authored Expo wall")
            let airportPoints = try airportRoute.addresses.map { SIMD3<Float>(try graph.node($0).position) }
            var airportProbes = 0
            var missingAirportFloor: [SIMD3<Float>] = []
            for (a, b) in zip(airportPoints, airportPoints.dropFirst()) {
                let pieces = max(1, Int(ceil(simd_distance(a, b) / 2)))
                for step in 0...pieces {
                    let point = a + (b - a) * Float(step) / Float(pieces)
                    try seekPhysics(point)
                    airportProbes += 1
                    if physics.support(near: point, above: 0.9, below: 1.15, excluding: []) == nil {
                        missingAirportFloor.append(point)
                    }
                }
            }
            guard missingAirportFloor.isEmpty,
                  let originalTerminal = airportPoints.last,
                  let terminalFloor = physics.support(near: originalTerminal, above: 0.9, below: 1.15, excluding: []),
                  abs(terminalFloor.z - 12.3828125) < 0.015 else {
                throw Failure.check("Original airport road missing floor at \(missingAirportFloor.count) of \(airportProbes) probes: \(Array(missingAirportFloor.prefix(12)))")
            }
            print("PASS \(airportProbes) original road-floor probes across the \(airportRoute.distance) m drive to the airport terminal")
            let waterfrontPoints = try waterfrontRoute.addresses.map { SIMD3<Float>(try graph.node($0).position) }
            var waterfrontProbes = 0
            for (a, b) in zip(waterfrontPoints, waterfrontPoints.dropFirst()) {
                let pieces = max(1, Int(ceil(simd_distance(a, b) / 2)))
                for step in 0...pieces {
                    let point = a + (b - a) * Float(step) / Float(pieces)
                    try seekPhysics(point)
                    guard physics.containsMappedPosition(point),
                          physics.support(near: point, above: 0.9, below: 1.15, excluding: []) != nil else {
                        throw Failure.check("Missing installed original waterfront road support at \(point)")
                    }
                    waterfrontProbes += 1
                }
            }
            for y: Float in [-1920,-1930,-1940,-1985,-2020,-2060] {
                let point = SIMD3<Float>(836.375,y,11.8671875)
                try seekPhysics(point)
                guard physics.containsMappedPosition(point),
                      let floor = physics.support(near: point, above: 0.35, below: 0.35, excluding: []),
                      abs(floor.z - point.z) < 0.015 else { throw Failure.check("Lost original pier deck at \(point)") }
            }
            let surf = SIMD3<Float>(858,-1950,0)
            try seekPhysics(surf)
            guard saved.water?.exteriorHeight(at: surf, within: physics.containsMappedPosition) == 0,
                  physics.support(near: surf, above: 0.5, below: 0.5, excluding: []) == nil else {
                throw Failure.check("Original waterfront water needs to be enterable beside the pier")
            }
            print("PASS \(waterfrontProbes) original waterfront road probes, both pier decks and source sea level")
            let runwayBarriers: [(SIMD3<Float>, NativeISORegionInstallation.Source, Int)] = [
                (SIMD3(1506.4421,-2388.7366,12.551073), .init(sourcePath: "las_stream1.ipl", originalSlot: 169), 5030),
                (SIMD3(1577.5,-2389.3076,12.552283), .init(sourcePath: "data/maps/la/las.ipl", originalSlot: 147), 5005)
            ]
            for (blocked, source, modelID) in runwayBarriers {
                try seekPhysics(blocked, force: true)
                guard let wallIndex = saved.sources.firstIndex(of: source), saved.instances[wallIndex].modelID == modelID,
                      let wallHit = world.raycast(origin: SwiftRapierWorld.gtaToRapier(blocked + SIMD3(0,0,0.9)),
                                                  direction: SIMD3(0,-1,0), distance: 2.05),
                      physics.owner.metadata(collider: wallHit.collider, triangle: wallHit.triangle)?.entityID == UInt64(saved.sourceSlots[wallIndex]),
                      physics.support(near: blocked, above: 0.9, below: 1.15, excluding: []) == nil else {
                    throw Failure.check("The authored airport barrier \(modelID) must block the apron line at \(blocked)")
                }
            }
            let terminalApron: [SIMD3<Float>] = [SIMD3(1682.5,-2319.25,12.3828125), SIMD3(1577.5,-2318,12.546875)]
            let runway = runwayCells.map(\.center)
            let segments = [(terminalApron[0], terminalApron[1]), (runway[0], runway[1])]
            var runwayProbes = 0
            for (a, b) in segments {
                let offset = b - a
                let steps = max(1, Int(ceil(simd_length(offset) / 2)))
                for i in 0...steps {
                    let fraction = Float(i) / Float(steps)
                    let point = a + offset * fraction
                    try seekPhysics(point)
                    guard physics.containsMappedPosition(point),
                          physics.support(near: point, above: 0.9, below: 1.15, excluding: []) != nil else {
                        throw Failure.check("Installed airport apron or runway has no original floor at \(point)")
                    }
                    runwayProbes += 1
                }
            }
            print("PASS \(runwayProbes) original terminal apron and independent west runway floor points with both authored barriers solid")
            var pavedProbes = 0
            for marking: Float in [-2493.902, -2593.297] {
                for x in stride(from: 1435, through: 2050, by: 5) {
                    let point = SIMD3(Float(x), marking, Float(12.55))
                    try seekPhysics(point)
                    guard physics.containsMappedPosition(point),
                          let floor = physics.support(near: point, above: 0.35, below: 0.35, excluding: []),
                          abs(floor.z - point.z) < 0.03 else {
                        throw Failure.check("The installed original runway has no continuous paved floor at \(point)")
                    }
                    pavedProbes += 1
                }
            }
            print("PASS \(pavedProbes) installed floor probes along the two original east-west runway centerlines")
            let expo = NativeISORegionInstallation.Source(sourcePath: "lan_stream0.ipl", originalSlot: 124)
            let commerceRoad = NativeISORegionInstallation.Source(sourcePath: "lan_stream0.ipl", originalSlot: 122)
            let blockedRouteCenter = SIMD3<Float>(1177.25, -1784.78125, 12.625)
            func traceGround(at point: SIMD3<Float>) -> (SwiftRapierWorld.Hit, NativeRenderWareCollisionWorld.Metadata)? {
                guard let hit = world.raycast(origin: SwiftRapierWorld.gtaToRapier(point + SIMD3(0,0,0.9)),
                                               direction: SIMD3(0,-1,0), distance: 2.05),
                      let owner = physics.owner.metadata(collider: hit.collider, triangle: hit.triangle) else { return nil }
                return (hit, owner)
            }
            func originalSource(_ hit: NativeRenderWareCollisionWorld.Metadata) -> NativeISORegionInstallation.Source? {
                guard let index = Int(exactly: hit.entityID), saved.sources.indices.contains(index) else { return nil }
                return saved.sources[index]
            }
            try seekPhysics(blockedRouteCenter, force: true)
            guard let (pillarRay, pillar) = traceGround(at: blockedRouteCenter), originalSource(pillar) == expo,
                  pillar.primitive == .box(8), pillarRay.distance == 0,
                  physics.support(near: blockedRouteCenter, above: 0.9, below: 1.15, excluding: []) == nil else {
                throw Failure.check("The original Commerce support column intersects its navigation centerline and must remain solid")
            }
            for (route, spacing, destination) in [(countrysideRoute, Float(3), "the countryside"),
                (sanFierroRoute, Float(5), "San Fierro"), (lasVenturasRoute, Float(5), "Las Venturas")] {
                let nodes = try route.addresses.map(graph.node)
                var probes = 0, commerceLaneProbes = 0
                for (from, to) in zip(nodes, nodes.dropFirst()) {
                    let a = SIMD3<Float>(from.position), b = SIMD3<Float>(to.position)
                    let offset = b - a
                    let pieces = max(1, Int(ceil(simd_length(offset) / spacing)))
                    let commerceLink = from.address.area == 13 && to.address.area == 13 &&
                        [(240,241), (241,242), (242,243), (243,234), (234,245)].contains {
                            Int(from.address.node) == $0.0 && Int(to.address.node) == $0.1
                        }
                    let navi = try commerceLink ? graph.resolvedLinks(from: from.address).first { $0.target.address == to.address }?.navi : nil
                    for step in 0...pieces {
                        let fraction = Float(step) / Float(pieces)
                        var point = a + offset * fraction
                        if let navi {
                            guard navi.leftLanes == 1, navi.rightLanes == 1 else {
                                throw Failure.check("Unexpected original lane data alongside the Commerce support columns")
                            }
                            // One lane each way, using the original right-lane
                            // separation applied by the existing traffic runtime.
                            let forward = simd_normalize(SIMD2(offset.x, offset.y))
                            let laneInset = Float(2.7 + Double(navi.flagsRaw & 255) / 16)
                            point += SIMD3(forward.y, -forward.x, 0) * laneInset
                        }
                        try seekPhysics(point)
                        guard physics.containsMappedPosition(point),
                              let floor = physics.support(near: point, above: 0.9, below: 1.15, excluding: []) else {
                            throw Failure.check("No installed original road floor at \(point) on the way to \(destination)")
                        }
                        if navi != nil {
                            guard let (_, owner) = traceGround(at: point), originalSource(owner) == commerceRoad,
                                  world.sphereIntersections(center: SwiftRapierWorld.gtaToRapier(floor + SIMD3(0,0,1)), radius: 0.8).isEmpty else {
                                throw Failure.check("Original southbound Commerce lane lacks road clearance at \(point)")
                            }
                            commerceLaneProbes += 1
                        }
                        probes += 1
                    }
                }
                print("PASS \(probes) original physical road probes for the \(route.distance) m drive to \(destination), including \(commerceLaneProbes) alongside intact original support columns")
                fflush(stdout)
            }
            let dohertyPosition = SIMD3<Float>(-2006.375, 138.375, 26.5)
            try seekPhysics(dohertyPosition, force: true)
            guard let (streetHit, street) = traceGround(at: dohertyPosition), originalSource(street) == dohertyRoad,
                  abs(SwiftRapierWorld.rapierToGTA(streetHit.point).z - 26.5390625) < 0.005 else {
                throw Failure.check("The original area-13 road next to Cranberry Station lost its exact collision height")
            }
            fflush(stdout)
            let oldSlots = saved.sources.indices.filter { i in
                let member = saved.sources[i].sourcePath, point = saved.instances[i].position
                return (member == saved.placementPath || member.hasPrefix("lae_stream")) && saved.cells.prefix(2).contains { area in
                    let delta = point - area.center
                    return delta.x * delta.x + delta.y * delta.y <= area.radius * area.radius
                }
            }
            guard oldSlots.count == 254, let oldWorld = SwiftRapierWorld(gravity: .zero) else { throw Failure.check("Earlier center-selected coverage lost authored occurrences.") }
            let before = try NativeInstalledSectionCollision(world: oldWorld, instances: oldSlots.map { saved.instances[$0] }, sourceSlots: oldSlots, collisions: saved.collisions)
            let probe = SIMD3<Float>(2030, -1601, 12.55907)
            try seekPhysics(probe, force: true)
            guard oldWorld.step(), before.support(near: probe, above: 0.5, below: 0.5, excluding: []) == nil,
                  let corrected = physics.support(near: probe, above: 0.5, below: 0.5, excluding: []),
                  abs(corrected.z - probe.z) < 0.015,
                  let hit = world.raycast(origin: SwiftRapierWorld.gtaToRapier(probe + SIMD3(0,0,0.5)), direction: SIMD3(0,-1,0), distance: 1, excludingColliders: []),
                  let material = physics.owner.metadata(collider: hit.collider, triangle: hit.triangle),
                  let occurrence = Int(exactly: material.entityID), saved.sources.indices.contains(occurrence),
                  saved.sources[occurrence].sourcePath == "lae_stream1.ipl", saved.sources[occurrence].originalSlot == 173, saved.instances[occurrence].modelID == 5474
            else { throw Failure.check("The expanded selection did not restore the missing original Idlewood floor at the measured coordinates") }
            print("PASS restored original LAe stream1/173 ground at (2030, -1601, \(corrected.z)); same ray missed the prior 254-placement physics world")
            // Two independent owner-local COL probes: road47 continues past the
            // first cell's northern edge; the upper hospital street is road32.
            let northProbes: [(SIMD3<Float>, Int, String, Int)] = [
                (SIMD3(2046.10, -1523.86, 2.30429), 5512, "lae_stream5.ipl", 27),
                (SIMD3(2046, -1502, 2.305), 5512, "lae_stream5.ipl", 27),
                (SIMD3(2046, -1470, 17.3515625), 5497, "lae_stream1.ipl", 271)
            ]
            let centralProbes: [(SIMD3<Float>, Int, String, Int)] = [
                (SIMD3(1154.13, -1771.15, 15.59375), 4103, "lan_stream0.ipl", 119),
                (SIMD3(1172.13, -1771.15, 12.39844), 4108, "lan_stream0.ipl", 122),
                (SIMD3(1190.13, -1771.15, 12.5706), 4101, "lan_stream0.ipl", 124)
            ]
            for (point, modelID, member, slot) in northProbes + centralProbes {
                try seekPhysics(point)
                guard let supported = physics.support(near: point, above: 0.2, below: 0.2, excluding: []),
                      abs(supported.z - point.z) < 0.01, physics.containsMappedPosition(point),
                      let hit = world.raycast(origin: SwiftRapierWorld.gtaToRapier(point + SIMD3(0,0,0.2)),
                                              direction: SIMD3(0,-1,0), distance: 0.4, excludingColliders: []),
                      let owner = physics.owner.metadata(collider: hit.collider, triangle: hit.triangle),
                      let occurrence = Int(exactly: owner.entityID), saved.sources.indices.contains(occurrence),
                      saved.sources[occurrence] == .init(sourcePath: member, originalSlot: slot), saved.instances[occurrence].modelID == modelID
                else { throw Failure.check("No matching original road or pavement at " + String(describing: point)) }
            }
            print("PASS original northern road corridor and hospital street, 3 retained COL ground probes within one centimetre")
            print("PASS original Commerce arrival and two adjacent street surfaces; COL heights and owning IPL occurrences agree within one centimetre")
            try seekPhysics(firstFocus, force: true)
            let spawn = try physics.walkingSpawn(excluding: [])
            guard physics.restoredFeet(near: spawn, excluding: []) != nil else { throw Failure.check("The original walking surface is missing") }
            print("PASS \(tagPlacements.count) tag placements generated zero physics bodies or ground; \(solidPlacements.count) solid placements registered across bounded batches, and streamed collision supported the walking spawn")
            guard let streamingWorld = SwiftRapierWorld(gravity: .zero), let firstCell = saved.cells.first,
                  let southCell = saved.cells.dropFirst(2).first else { throw Failure.check("Missing original streaming cells") }
            let streaming = try NativeInstalledSectionCollision(world: streamingWorld, instances: saved.instances,
                sourceSlots: saved.sourceSlots, collisions: saved.collisions, walkingAreas: saved.cells.map { ($0.center, $0.radius) },
                streamingNear: firstCell.center)
            guard streamingWorld.step() else { throw Failure.check("Could not initialize streamed collision") }
            let initialIDs = streaming.activeOccurrences
            let originalFeet = try streaming.walkingSpawn(excluding: [])
            let initialBodies = Dictionary(uniqueKeysWithValues: initialIDs.map { ($0, streaming.owner.bodyID(for: $0)) })
            guard !initialIDs.isEmpty, initialIDs.count < solidPlacements.count else { throw Failure.check("All original physics bodies were retained at the first cell") }
            try streaming.stream(near: southCell.center, force: true)
            guard streamingWorld.step() else { throw Failure.check("Could not update streamed collision") }
            let southIDs = streaming.activeOccurrences
            let retired = initialIDs.subtracting(southIDs)
            let shared = initialIDs.intersection(southIDs)
            let southFeet = try streaming.walkingSpawn(excluding: [], within: (southCell.center, southCell.radius))
            guard !retired.isEmpty, !shared.isEmpty, !southIDs.subtracting(initialIDs).isEmpty,
                  retired.allSatisfy({ streaming.owner.bodyID(for: $0) == nil }),
                  shared.allSatisfy({ streaming.owner.bodyID(for: $0) == (initialBodies[$0] ?? nil) }),
                  streaming.restoredFeet(near: southFeet, excluding: []) != nil else { throw Failure.check("Southern cell did not preserve overlap and retire distant collision") }
            try streaming.stream(near: farEast.center, force: true)
            let farEastFeet = try streaming.walkingSpawn(excluding: [], within: (farEast.center, farEast.radius))
            guard streamingWorld.step(), streaming.restoredFeet(near: farEastFeet, excluding: []) != nil,
                  simd_distance(SIMD2(farEastFeet.x, farEastFeet.y), SIMD2(farEast.center.x, farEast.center.y)) < 20
            else { throw Failure.check("The linked eastern road has no original walkable floor") }
            for (_, _, model, point) in easternRoads {
                try streaming.stream(near: point, force: true)
                guard streamingWorld.step(), let floor = streaming.support(near: point, above: 0.2, below: 0.2, excluding: []),
                      abs(floor.z - point.z) < 0.015 else {
                    throw Failure.check("Streamed original ground height differs at eastern road \(model)")
                }
            }
            for point: SIMD3<Float> in [SIMD3(2385.75, -1658.875, 12.3828125), SIMD3(2390.25, -1658.875, 12.3828125),
                                       SIMD3(2460.5, -1658.75, 12.3046875), SIMD3(2473.5, -1658.75, 12.342674)] {
                try streaming.stream(near: point, force: true)
                guard streamingWorld.step(), let feet = streaming.restoredFeet(near: point, excluding: []),
                      abs(feet.z - point.z) < 0.015 else { throw Failure.check("Original eastbound traffic lane lost support at \(point)") }
            }
            print("PASS original eastern road floors and lane positions across the old and expanded coverage.")
            try streaming.stream(near: firstCell.center, force: true)
            guard streamingWorld.step(), streaming.activeOccurrences.isSuperset(of: initialIDs),
                  streaming.restoredFeet(near: originalFeet, excluding: []) != nil,
                  streaming.owner.instanceCount == streaming.activeOccurrences.count else { throw Failure.check("Original road did not recover after its collision was streamed out") }
            let central = NativeISOGeographicSection.centralArrival
            try streaming.stream(near: central.center, retaining: firstCell.center, force: true)
            guard initialIDs.isSubset(of: streaming.activeOccurrences) else {
                throw Failure.check("The source ground was retired before remote placement was accepted")
            }
            // No movement at the destination: the first ordinary tick still
            // releases the previous district after the placement transaction.
            try streaming.stream(near: central.center)
            let serverRespawn = SIMD3<Float>(1154.13, -1771.15, 16.6)
            guard streamingWorld.step(), initialIDs.isDisjoint(with: streaming.activeOccurrences),
                  let ground = streaming.restoredFeet(near: central.center, excluding: []),
                  abs(ground.z - central.center.z) < 0.01,
                  let spawnPlacement = streaming.networkPlacement(at: serverRespawn, excluding: []),
                  !spawnPlacement.grounded, spawnPlacement.feet == serverRespawn, abs(spawnPlacement.recovery.point.z - ground.z) < 0.01,
                  let groundPlacement = streaming.networkPlacement(at: serverRespawn, excluding: [], ground: true),
                  groundPlacement.grounded, groundPlacement.feet == ground, groundPlacement.recovery.point == ground,
                  !streaming.containsMappedPosition((firstCell.center + central.center) * 0.5) else {
                throw Failure.check("Disconnected original exterior failed the streamed spawn or admitted the unmapped gap")
            }
            for height: Float in [0.02, 0.125, 0.33] {
                let target = ground + SIMD3(0, 0, height)
                guard let exact = streaming.networkPlacement(at: target, excluding: []),
                      !exact.grounded, exact.feet == target, simd_distance(exact.recovery.point, ground) < 0.001,
                      let snapped = streaming.networkPlacement(at: target, excluding: [], ground: true),
                      snapped.grounded, simd_distance(snapped.feet, ground) < 0.001 else {
                    throw Failure.check("A low airborne server correction snapped or lost its original floor")
                }
            }
            let sea = SIMD3<Float>(5500, -4700, -1.7)
            guard !streaming.containsMappedPosition(sea),
                  streaming.networkPlacement(at: sea, excluding: []) == nil,
                  streaming.networkPlacement(at: sea, excluding: [], ground: true, waterLevel: 0) == nil,
                  streaming.networkPlacement(at: sea, excluding: [], waterLevel: .nan) == nil,
                  let swimmer = streaming.networkPlacement(at: sea, excluding: [], waterLevel: 0),
                  !swimmer.grounded, !swimmer.recovery.grounded,
                  swimmer.feet == sea, swimmer.recovery.point == SIMD3(sea.x, sea.y, 0),
                  spawnPlacement.recovery.grounded && groundPlacement.recovery.grounded else {
                throw Failure.check("Open-water placement changed the supplied feet or invented solid support")
            }
            try streaming.stream(near: firstCell.center, force: true)
            guard streamingWorld.step(), streaming.restoredFeet(near: originalFeet, excluding: []) != nil else {
                throw Failure.check("The starting district did not return after visiting the distant exterior")
            }
            print("PASS original collision stream: first \(initialIDs.count), south \(southIDs.count), retired \(retired.count), persistent \(shared.count); both authored roads support a return trip")
            #endif
            guard let neighborID = primary.adjacentReceiptID else { throw Failure.check("Missing adjacent receipt reference") }
            let neighbor = combinedStore.root.appendingPathComponent("walking-east-" + neighborID + ".zgta")
            // Reproduce a killed Files import in another empty store. The first
            // immutable child has already been published, but the primary has not.
            let recoveryStore = NativeResourceStore(root: directory.appendingPathComponent("interrupted-map"))
            let recoveryStage = recoveryStore.root.appendingPathComponent("staging/world-cell-" + UUID().uuidString)
            try FileManager.default.createDirectory(at: recoveryStage, withIntermediateDirectories: true)
            let fm = FileManager.default
            try fm.copyItem(at: combinedStore.root.appendingPathComponent(NativeISORegionInstallation.receiptName),
                            to: recoveryStage.appendingPathComponent(NativeISORegionInstallation.receiptName))
            let linked = [neighborID] + primary.additionalReceiptIDs
            for (index, id) in linked.enumerated() {
                let filename = "walking-east-" + id + ".zgta"
                let target = index == 0 ? recoveryStore.root.appendingPathComponent(filename) : recoveryStage.appendingPathComponent("cell-" + String(index + 1))
                try fm.copyItem(at: combinedStore.root.appendingPathComponent(filename), to: target)
            }
            let incomplete = recoveryStage.appendingPathComponent("cell-" + String(linked.count))
            let withheld = directory.appendingPathComponent("withheld-recovery-cell")
            try fm.moveItem(at: incomplete, to: withheld)
            let recoveryPrimary = recoveryStore.root.appendingPathComponent(NativeISORegionInstallation.receiptName)
            do {
                _ = try NativeISORegionInstallation.loadWalkingCoverage(from: recoveryStore)
                throw Failure.check("Partial interrupted installation was accepted")
            } catch let issue as NSError where issue.domain == NSPOSIXErrorDomain && issue.code == Int(ENOENT) {}
            guard !fm.fileExists(atPath: recoveryPrimary.path) else { throw Failure.check("Recovery published an incomplete primary") }
            try fm.moveItem(at: withheld, to: incomplete)
            guard let recovered = try NativeISORegionInstallation.loadWalkingCoverage(from: recoveryStore),
                  recovered.sources == saved.sources, recovered.modelSourceIDs == saved.modelSourceIDs,
                  try NativeISORegionInstallation.loadWalkingCoverage(from: recoveryStore)?.cells == saved.cells else {
                throw Failure.check("The original completed staging directory did not recover and reopen")
            }
            print("PASS recovered interrupted original Files installation and pre-published neighbor; missing final cell left the store uncommitted")
            let parked = directory.appendingPathComponent("temporarily-unavailable-cell")
            try FileManager.default.moveItem(at: neighbor, to: parked)
            guard try NativeISORegionInstallation.load(from: combinedStore)?.sources == primary.sources else { throw Failure.check("A missing neighbor damaged the primary cell") }
            do {
                _ = try NativeISORegionInstallation.loadWalkingCoverage(from: combinedStore)
                throw Failure.check("Missing linked adjacent receipt was silently accepted")
            } catch let issue as NSError where issue.domain == NSPOSIXErrorDomain && issue.code == Int(ENOENT) { }
            try FileManager.default.moveItem(at: parked, to: neighbor)
            guard let southID = primary.additionalReceiptIDs.first else { throw Failure.check("Missing second street extension") }
            let south = combinedStore.root.appendingPathComponent("walking-east-" + southID + ".zgta")
            try FileManager.default.moveItem(at: south, to: parked)
            var unavailable: Error?
            let availableStreets = try NativeISORegionInstallation.loadWalkingCoverage(from: combinedStore, onMissingExtension: { unavailable = $0 })
            guard unavailable != nil, let availableStreets, availableStreets.cells == Array(saved.cells.prefix(2)),
                  availableStreets.sources.count == 295,
                  Set(availableStreets.installedVehicles.keys) == Set(saved.installedVehicles.keys),
                  availableStreets.stagedDictionaries.isEmpty else {
                throw Failure.check("Missing final extension lost usable streets or retained temporary dictionaries")
            }
            try FileManager.default.moveItem(at: parked, to: south)
            guard primary.additionalReceiptIDs.count == saved.cells.count - 2 else { throw Failure.check("Missing linked street receipt") }
            let northID = primary.additionalReceiptIDs[1]
            let north = combinedStore.root.appendingPathComponent("walking-east-" + northID + ".zgta")
            try FileManager.default.moveItem(at: north, to: parked)
            var northIssue: Error?
            let prior = try NativeISORegionInstallation.loadWalkingCoverage(from: combinedStore, onMissingExtension: { northIssue = $0 })
            guard northIssue != nil, let prior, prior.cells == Array(saved.cells.prefix(3)),
                  prior.sources.count < saved.sources.count, prior.stagedDictionaries.isEmpty, prior.lodBySource.isEmpty,
                  Set(prior.sources).isSubset(of: Set(saved.sources)) else {
                throw Failure.check("A missing fourth receipt invalidated the earlier three streets")
            }
            try FileManager.default.moveItem(at: parked, to: north)
            let centralReceipt = combinedStore.root.appendingPathComponent("walking-east-" + primary.additionalReceiptIDs[2] + ".zgta")
            try FileManager.default.moveItem(at: centralReceipt, to: parked)
            var centralIssue: Error?
            let eastern = try NativeISORegionInstallation.loadWalkingCoverage(from: combinedStore, onMissingExtension: { centralIssue = $0 })
            guard centralIssue != nil, let eastern, eastern.cells == Array(saved.cells.prefix(4)),
                  eastern.sources.count == 502, Set(eastern.sources).isSubset(of: Set(saved.sources)),
                  eastern.models.count == 129, eastern.parkedGenerators.count == 3, eastern.lodBySource.isEmpty,
                  eastern.stagedDictionaries.isEmpty, eastern.visibilityHours == [5661: .init(on: 20, off: 6)],
                  eastern.skipped.allSatisfy({ $0.reason.hasPrefix("LOD") || $0.reason.hasPrefix("Shared LOD") }) else {
                throw Failure.check("A missing fifth receipt invalidated the earlier four streets")
            }
            try FileManager.default.moveItem(at: parked, to: centralReceipt)
            print("PASS recovered the independent three-cell and 502-placement four-cell prefixes with their succeeding receipts withheld")
            let extensionURL = combinedStore.root.appendingPathComponent("walking-east-" + primary.additionalReceiptIDs[4] + ".zgta")
            try fm.moveItem(at: extensionURL, to: parked)
            var extensionIssue: Error?
            let originalCoverage = try NativeISORegionInstallation.loadWalkingCoverage(from: combinedStore, onMissingExtension: { extensionIssue = $0 })
            guard extensionIssue != nil, let originalCoverage, originalCoverage.cells == Array(saved.cells.prefix(6)),
                  originalCoverage.sources.count == 656, originalCoverage.models.count == 168,
                  originalCoverage.stagedDictionaries.isEmpty else {
                throw Failure.check("Unavailable new cell invalidated the previous six-cell installation")
            }
            try fm.moveItem(at: parked, to: extensionURL)
            print("PASS earlier six-cell coverage remains playable with the first new receipt withheld")
            var stoppedBeforeCommit = false
            do {
                _ = try NativeISOWalkingWorldInstallation.install(from: paths[0], store: combinedStore, cancellation: stop) { note in
                    if note.hasPrefix("Verifying original street sections") { stoppedBeforeCommit = true; stop.cancel() }
                }
                throw Failure.check("Cancelled cells and avatar replacement committed")
            } catch NativeISOExtraction.Failure.cancelled { }
            guard stoppedBeforeCommit, let afterCancellation = try NativeISORegionInstallation.loadWalkingCoverage(from: combinedStore),
                  afterCancellation.walkingAvatarReceipt == embedded, afterCancellation.sources == saved.sources, afterCancellation.adjacentReceiptID == neighborID
            else { throw Failure.check("A late cancelled import replaced the installed street or its neighbor") }
            let length = try neighbor.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            let legacyCount = NativeISOGeographicSection.supportedCells.count
            let firstCrossDistrictID = primary.additionalReceiptIDs[legacyCount - 2]
            let crossDistrictFile = combinedStore.root.appendingPathComponent("walking-east-" + firstCrossDistrictID + ".zgta")
            try fm.moveItem(at: crossDistrictFile, to: parked)
            var corridorIssue: Error?
            let legacyCoverage = try NativeISORegionInstallation.loadWalkingCoverage(from: combinedStore, onMissingExtension: { corridorIssue = $0 })
            guard corridorIssue != nil, let legacyCoverage, legacyCoverage.cells == NativeISOGeographicSection.supportedCells,
                  legacyCoverage.sources.count == 962, legacyCoverage.models.count == 255,
                  legacyCoverage.stagedDictionaries.isEmpty else {
                throw Failure.check("Original ten-cell coverage did not survive a missing cross-district receipt")
            }
            try fm.moveItem(at: parked, to: crossDistrictFile)
            print("PASS original ten cells reopen when the first cross-district receipt is unavailable")
            let firstAirportID = primary.additionalReceiptIDs[priorCellCount - 2]
            let airportFile = combinedStore.root.appendingPathComponent("walking-east-" + firstAirportID + ".zgta")
            try fm.moveItem(at: airportFile, to: parked)
            var airportIssue: Error?
            let priorCity = try NativeISORegionInstallation.loadWalkingCoverage(from: combinedStore, pagingGeometry: true, onMissingExtension: { airportIssue = $0 })
            guard airportIssue != nil, let priorCity, priorCity.cells == Array(saved.cells.prefix(priorCellCount)),
                  priorCity.sources.count == 1494, priorCity.modelPages.count == 388, priorCity.dictionaryPages.isEmpty,
                  priorCity.collisions.isEmpty, Set(priorCity.collisionPages.keys) == Set(priorCity.modelPages.keys) else {
                throw Failure.check("Airfield receipt loss did not retain the verified Commerce-to-Idlewood prefix")
            }
            try fm.moveItem(at: parked, to: airportFile)
            print("PASS original nineteen cells and paged models reopen with the first airport receipt withheld")
            #if ZGTA_ISO_PHYSICS
            do {
                let primaryFile = combinedStore.root.appendingPathComponent(NativeISORegionInstallation.receiptName)
                try fm.moveItem(at: primaryFile, to: parked)
                defer { try? fm.moveItem(at: parked, to: primaryFile) }
                guard let world = SwiftRapierWorld(gravity: .zero), let start = priorCity.cells.first else {
                    throw Failure.check("Could not construct the paged original collision probe")
                }
                let field = try NativeInstalledSectionCollision(world: world, instances: priorCity.instances, sourceSlots: priorCity.sourceSlots,
                    collisions: priorCity.collisions, collisionPages: priorCity.collisionPages,
                    walkingAreas: priorCity.cells.map { ($0.center, $0.radius) }, streamingNear: start.center)
                guard world.step() else { throw Failure.check("Could not advance the first paged original sector") }
                let first = try field.walkingSpawn(excluding: [])
                let bodies = field.activeOccurrences
                let next = priorCity.cells[2]
                try field.stream(near: next.center, force: true)
                guard world.step(), field.activeOccurrences != bodies,
                      field.support(near: next.center, above: 1.5, below: 2, excluding: []) != nil else {
                    throw Failure.check("Paged collision lost original floor after changing sectors and detaching the primary receipt")
                }
                try field.stream(near: start.center, force: true)
                guard world.step(), field.restoredFeet(near: first, excluding: []) != nil else {
                    throw Failure.check("Paged collision did not recover the original floor on a return trip")
                }
                print("PASS original collision pages survive receipt detachment and admit original ground after leaving and returning")
            }
            #endif
            let eastFile = try FileHandle(forReadingFrom: neighbor)
            let prefix = try NativeISORegionInstallation.exact(44, from: eastFile)
            let lengthOfIndex = prefix.withUnsafeBytes { Int(UInt32(littleEndian: $0.loadUnaligned(fromByteOffset: 8, as: UInt32.self))) }
            let index = try NativeISORegionInstallation.exact(lengthOfIndex, from: eastFile)
            try eastFile.close()
            guard let fields = try JSONSerialization.jsonObject(with: index) as? [String: Any], let shared = fields["sharedModels"] as? [String: String],
                  let fresh = fields["models"] as? [[String: Any]], !shared.isEmpty, !fresh.isEmpty,
                  Set(fresh.compactMap { $0["id"] as? Int }).isDisjoint(with: primary.models.keys),
                  fresh.contains(where: { ($0["textureOwner"] as? Int).map { primary.models[$0] != nil } ?? false })
            else { throw Failure.check("Adjacent file repeated a primary model or lost shared source dictionaries") }
            print("PASS \(saved.cells.count) original cell receipts: \(primary.sources.count) starting placements, \(saved.sources.count) unique total, \(shared.count) inherited models and \(fresh.count) additional models, preserved after late cancellation")
            let groups = Dictionary(grouping: saved.skipped, by: \.reason).mapValues(\.count)
            if let output = ProcessInfo.processInfo.environment["ZGTA_SECTION_TEST_REPORT"] {
                let receipt = combinedStore.root.appendingPathComponent(NativeISORegionInstallation.receiptName)
                let bytes = try receipt.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                let cars = saved.installedVehicles.values.sorted { $0.modelID < $1.modelID }.map { car -> [String: Any] in
                    ["id": car.modelID, "model": car.modelName, "dictionary": car.textureName,
                     "handling": car.handlingIdentifier, "gpuDraws": car.plan.draws.count, "boundTextures": car.plan.textures.count]
                }
                let coverage: [String: Any] = ["status": "PASS", "resourceBytes": bytes, "sourceModelIDs": saved.models.keys.sorted(), "originalVehicles": cars,
                    "localVehicleID": 411, "localVehicleDraws": vehicle.draws.count, "localVehicleTextures": vehicle.textures.count,
                    "originalCarcolsBytes": saved.roadVehicleColors?.count ?? 0, "radarTiles": saved.radarTiles.count, "adjacentReceiptBytes": length, "vehicleSounds": saved.installedVehicleSFX?.samples.count ?? 0, "originalParkedGenerators": saved.parkedGenerators.count, "primaryPlacements": primary.instances.count, "sharedModelsInAdjacent": shared.count, "additionalModels": fresh.count,
                    "easternPlacements": easternRows.count, "centralPlacements": centralRows.count, "centralModelIDs": centralIDs.sorted(),
                    "centralFarLinks": centralLinks.count, "easternFarLinks": easternLinks.count, "cellCenters": saved.cells.map { [$0.center.x, $0.center.y, $0.center.z] }, "placements": saved.instances.count, "models": saved.models.count, "exactCOLRecords": saved.collisions.count,
                    "physicalModels": saved.collisions.values.filter(\.hasCollisionVolumes).count, "verifiedNonSolidModels": saved.collisions.values.filter(\.isAuthoredNonSolid).count,
                    "initialTagModelIDs": saved.tagModelIDs.sorted(), "timedModelIDs": saved.visibilityHours.keys.sorted(), "farModelLinks": saved.lodBySource.count,
                    "farModels": Set(saved.lodBySource.values.map(\.modelID)).count,
                    "farPlacementCount": Set(saved.lodBySource.values.map(\.source)).count,
                    "hudOriginalSprites": saved.originalHUD?.sprites.count ?? 0, "footstepSamples": saved.installedFootSFX?.samples.count ?? 0,
                    "originalHeldWeaponIDs": saved.installedWeapons.keys.sorted(),
                    "sourceDictionaries": Set(saved.textureDictionaryIDs.values).count, "sourceMembers": Dictionary(grouping: saved.sources, by: \.sourcePath).mapValues(\.count),
                    "omissions": groups, "avatarSourceSkin": actor.modelID, "avatarClips": actor.library.clipCount,
                    "scope": "macOS production ISO import, offline store reopen, cell and avatar; Simulator gameplay is a distinct test"]
                try JSONSerialization.data(withJSONObject: coverage, options: [.prettyPrinted, .sortedKeys]).write(to: URL(fileURLWithPath: output), options: .atomic)
            }
            print("PASS bounded original cell and skinned avatar committed together, preserved on cancellation: \(saved.instances.count) placements, \(saved.models.count) shared models and exact collisions, \(Set(saved.textureDictionaryIDs.values).count) source dictionaries, \(saved.skipped.count) recorded omissions: \(groups)"); fflush(stdout)
        }
        #endif
        var activityBlocks: [String: Data] = [:]
        for group in NativeISOAvatarInstallation.activityGroups {
            guard let block = try archive.animationBlock(named: group, cancellation: nil) else { throw Failure.check("Missing \(group).ifp") }
            activityBlocks[group] = block
        }
        let collective = try NativeIFPAnimation.library(ped: ifp, aliases: [], activityBlocks: activityBlocks,
            selectingActivityClips: NativeISOAvatarInstallation.parkSittingClips, maximumBytes: 8 * 1024 * 1024, cancellation: nil)
        guard collective == (try Data(contentsOf: paths[5])) else {
            throw Failure.check("Combined source animation keys differ from the independent converter")
        }
        guard let integrated = NativeSkeletalAnimationLibrary(data: collective),
              Set(reopened.library.clipNames) == Set(integrated.clipNames) else {
            throw Failure.check("Combined source animation keys did not survive avatar reopen")
        }
        for role in ["m", "w"] {
            for name in ["sunbathe/parksit_" + role + "_in", "beach/parksit_" + role + "_loop", "sunbathe/parksit_" + role + "_out"] {
                guard let seconds = reopened.library.duration(of: name), seconds > 0 else {
                    throw Failure.check("Missing original park-sitting animation " + name)
                }
            }
        }
        guard let swimTime = reopened.library.duration(of: "swim/swim_crawl"),
              let swim = uploaded.actor.pose(clip: "swim/swim_crawl", elapsed: swimTime / 3, library: reopened.library),
              try render(swim, actor: uploaded) != firstFrame else {
            throw Failure.check("Original swimming pose did not render after reopen")
        }
        let clip = "colt45/colt45_fire"
        guard let ready = uploaded.actor.pose(clip: clip, elapsed: 0, library: reopened.library, locomotion: "walk_civi", looping: false),
              let aim = uploaded.actor.pose(clip: clip, elapsed: 0.20, library: reopened.library, locomotion: "walk_civi", looping: false),
              let recoil = uploaded.actor.pose(clip: clip, elapsed: 8.0 / 30, library: reopened.library, locomotion: "walk_civi", looping: false) else {
            throw Failure.check("The original Colt animation was unavailable after installation")
        }
        let readyPoints = uploaded.actor.positions(pose: ready), aimPoints = uploaded.actor.positions(pose: aim)
        let recoilPoints = uploaded.actor.positions(pose: recoil)
        let aimMotion = zip(readyPoints, aimPoints).map { simd_distance($0, $1) }.max() ?? 0
        let recoilMotion = zip(aimPoints, recoilPoints).map { simd_distance($0, $1) }.max() ?? 0
        guard aimMotion > 0.01, recoilMotion > 0.01 else {
            throw Failure.check("The original Colt pose moves too little: aim \(aimMotion), recoil \(recoilMotion)")
        }
        guard try render(aim, actor: uploaded) != firstFrame else {
            throw Failure.check("The original Colt aiming draw matched the unarmed walking pixels")
        }
        print("PASS all keys in the combined \(integrated.clipCount)-clip library match the independent converter; original swimming and Colt aiming rendered, actual recoil deformed the model")
        let all = try NativeIFPAnimation.convert(ifp, selecting: nil)
        guard all.clp1 == (try Data(contentsOf: paths[4])), all.clips.count > 200, all.keyCount > converted.keyCount,
              reopened.library.clipCount == integrated.clipCount, result.library.clipCount == integrated.clipCount,
              all.clips.allSatisfy({ reopened.library.contains("ped/" + $0) }),
              reopened.library.contains("ped/jump_launch"), reopened.library.contains("ped/car_sit"), reopened.library.contains("ped/fall_land")
        else { throw Failure.check("The reopened avatar lost original pedestrian clips or the native keys differ from the desktop reference") }
        print("PASS installed and reopened complete ped.ifp: \(all.clips.count) original clips, \(all.keyCount) matched keys, \(all.clp1.count) CLP1 bytes")
        let receipt = directory.appendingPathComponent("installed-walking-avatar-v1.zgta")
        let intact = try Data(contentsOf: receipt)
        guard let fields = try PropertyListSerialization.propertyList(from: intact.dropFirst(40), format: nil) as? [String: Any] else { throw Failure.check("Missing avatar metadata") }
        func withHeader(_ fields: [String: Any]) throws -> Data {
            let message = try PropertyListSerialization.data(fromPropertyList: fields, format: .binary, options: 0)
            var signed = Data(intact.prefix(8))
            signed.append(contentsOf: SHA256.hash(data: message))
            signed.append(message)
            return signed
        }
        for version in [1, 2] {
            var older = fields
            older["version"] = version
            older["peers"] = nil
            older["player"] = nil
            older["playerIssue"] = nil
            older["clips"] = converted.clp1
            if version == 1 { older["locomotion"] = nil }
            let original = try NativeISOAvatarInstallation.restore(withHeader(older))
            guard original.modelID == 7, original.peers.isEmpty, original.library.clipCount == converted.clips.count,
                  original.library.hasRoot(original.locomotion.walk) else { throw Failure.check("Earlier pedestrian installation can no longer walk") }
        }
        var third = fields
        third["version"] = 3
        third["player"] = nil
        third["playerIssue"] = nil
        let previous = try NativeISOAvatarInstallation.restore(withHeader(third))
        guard previous.peers.mapValues(\.modelName) == [2: "maccer", 105: "fam1", 287: "army"] else {
            throw Failure.check("The existing civilian and multiplayer roster changed in an earlier installation")
        }
        if var peers = fields["peers"] as? [[String: Any]], peers.count > 1, let duplicate = peers.first {
            peers[1] = duplicate
            var broken = fields
            broken["peers"] = peers
            do {
                _ = try NativeISOAvatarInstallation.restore(withHeader(broken))
                throw Failure.check("Duplicate original skin slots were accepted")
            } catch NativeISOExtraction.Failure.invalid(let reason) where reason.contains("roster") { }
        } else { throw Failure.check("New roster is absent from the actual install") }
        var damaged = intact
        damaged[damaged.count - 1] ^= 1
        try damaged.write(to: receipt, options: .atomic)
        do { _ = try NativeISOAvatarInstallation.load(from: store) }
        catch {
            print("PASS original civilian skin 7, \(reopened.plan.skeleton.bones.count) bones, \(a.count) skin vertices, \(moved) changed vertices, \(reopened.plan.model.draws.count) draws, \(converted.clips.count) independently matched locomotion clips, two distinct rendered Metal frames and \(converted.keyCount) keys; reopened and rejected corrupted receipt")
            return
        }
        throw Failure.check("Corrupted avatar receipt accepted")
    }
    #if ZGTA_ISO_SECTION
    private static func verifyOptionalEffectMembers() throws {
        typealias Entry = NativeISOExtraction.Entry
        let paths = NativeOriginalParticleResources.sourceFiles
        let rows = paths.enumerated().map { index, item in
            Entry(index: index, path: item.0.uppercased(), group: "", bytes: 1, source: .cabinet)
        }
        let selected = try NativeISOVehicleInstallation.originalEffectEntries(in: Array(rows.reversed()))
        let incomplete = try NativeISOVehicleInstallation.originalEffectEntries(in: Array(rows.dropFirst()))
        guard selected == rows, incomplete == nil else { throw Failure.check("Optional effects cabinet selection failed") }

        let last = rows[2]
        let invalid: [[Entry]] = [
            [last, last],
            [Entry(index: 0, path: last.path, group: "", bytes: UInt64(paths[2].1) + 1, source: .cabinet)],
            [Entry(index: 0, path: last.path, group: "", bytes: 0, source: .cabinet)],
            [Entry(index: 0, path: last.path, group: "", bytes: 1, source: .looseISO)]
        ]
        for rows in invalid {
            do {
                _ = try NativeISOVehicleInstallation.originalEffectEntries(in: rows)
                throw Failure.check("Invalid particle member accepted in an incomplete family")
            } catch NativeISOExtraction.Failure.invalid { }
        }
    }

    private static func readOriginalLODDefinitions(iso: URL, directory: URL) throws -> [Int: NativeWorldPlacement.Definition] {
        let target = directory.appendingPathComponent("compare-original-detail-definitions", isDirectory: true)
        return try NativeISOExtraction.withCoordinatedRead(of: iso) { file in
            let extractor = try NativeISOExtraction(source: file)
            let catalogue = try extractor.gameResources().filter { $0.source == .cabinet }
            let byPath = Dictionary(uniqueKeysWithValues: catalogue.map { ($0.path.lowercased(), $0) })
            let configs = try ["data/default.dat", "data/gta.dat"].map { name in
                guard let file = byPath[name] else { throw Failure.check("Missing original world configuration " + name) }
                return file
            }
            let configDirectory = directory.appendingPathComponent("compare-original-world-config", isDirectory: true)
            try extractor.extract(indices: configs.map(\.index), to: configDirectory)
            var names: [String] = [], seen = Set<String>()
            for config in configs {
                let contents = try String(contentsOf: configDirectory.appendingPathComponent(config.path), encoding: .isoLatin1)
                for line in contents.split(whereSeparator: \.isNewline) {
                    let fields = line.split(whereSeparator: \.isWhitespace)
                    guard fields.count == 2, fields[0].lowercased() == "ide" else { continue }
                    let name = fields[1].replacingOccurrences(of: "\\", with: "/").lowercased()
                    if seen.insert(name).inserted { names.append(name) }
                }
            }
            guard (1...256).contains(names.count) else { throw Failure.check("Invalid original IDE census") }
            let entries = try names.map { name -> NativeISOExtraction.Entry in
                guard let row = byPath[name] else {
                    throw Failure.check("Missing original IDE for distant models: " + name)
                }
                return row
            }
            try extractor.extract(indices: entries.map(\.index), to: target)
            var definitions: [Int: NativeWorldPlacement.Definition] = [:], parents: [String:String] = [:]
            for row in entries {
                let source = try Data(contentsOf: target.appendingPathComponent(row.path))
                try NativeWorldPlacement.readDefinitions(source, path: row.path, into: &definitions, parents: &parents)
            }
            return definitions
        }
    }

    private static func verifyWaterTexture(region: NativeISORegionInstallation.Region, iso: URL, directory: URL) throws {
        let target = directory.appendingPathComponent("compare-original-water-texture", isDirectory: true)
        let data = try NativeISOExtraction.withCoordinatedRead(of: iso) { file in
            let extractor = try NativeISOExtraction(source: file)
            guard let entry = extractor.entries.first(where: { $0.path.lowercased() == "models/particle.txd" }) else {
                throw Failure.check("The original particle dictionary is absent")
            }
            try extractor.extract(indices: [entry.index], to: target)
            return try Data(contentsOf: target.appendingPathComponent(entry.path))
        }
        let textures = try NativeRenderWareTXD.decode(data).textures
        guard region.water != nil, let installed = region.waterSurfaceTexture, installed.hasValidLayout,
              installed.sourceSHA256 == NativeISORegionInstallation.digest(data),
              let original = textures.first(where: { $0.lookupName == "waterclear256" })?.mipLevels.first,
              installed.width == original.width, installed.height == original.height,
              let pixels = original.rgba8, installed.rgba8 == pixels else {
            throw Failure.check("Reopened water material differs from the original particle dictionary")
        }
        print("PASS offline water stores the exact original waterclear256 source and \(installed.width)x\(installed.height) pixels")
    }

    private static func verifyRadar(region: NativeISORegionInstallation.Region, archive: NativeISOArchiveModel) throws {
        guard Set(region.radarTiles.keys) == Set(0..<144), let color = CGColorSpace(name: CGColorSpace.sRGB) else { throw Failure.check("The reopened map does not contain all original radar tiles") }
        for (id, png) in region.radarTiles {
            try autoreleasepool {
                let name = String(format: "radar%02d", id)
                guard let txd = try archive.textureDictionary(named: name, cancellation: nil),
                      let base = try NativeRenderWareTXD.decode(txd).textures.first?.mipLevels.first, let rgba = base.rgba8,
                      base.width == 128, base.height == 128,
                      let encoded = CGImageSourceCreateWithData(png as CFData, nil),
                      let decoded = CGImageSourceCreateImageAtIndex(encoded, 0, nil) else { throw Failure.check("Unreadable original radar tile") }
                var pixels = Data(count: base.rowBytes * base.height)
                try pixels.withUnsafeMutableBytes { buffer in
                    guard let context = CGContext(data: buffer.baseAddress, width: base.width, height: base.height, bitsPerComponent: 8,
                                                  bytesPerRow: base.rowBytes, space: color, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { throw Failure.check("Radar readback failed") }
                    context.draw(decoded, in: CGRect(x: 0, y: 0, width: CGFloat(base.width), height: CGFloat(base.height)))
                }
                // The map is authored opaque, so a premultiplied readback matches straight RGBA.
                guard pixels == rgba else { throw Failure.check("Restored radar pixels differ from original " + name) }
            }
        }
        print("PASS 144 original 128x128 radar tiles, every restored RGBA pixel matches its source")
    }

    private static func verifyStreetVisibility(region: NativeISORegionInstallation.Region, device: MTLDevice, shaders: MTLLibrary) throws {
        let eye = SIMD3<Float>(2046, -1613, 14.1)
        // Looking along +Y, GTA Z up, Metal depth 0...w.
        let view = simd_float4x4(SIMD4(1.1,0,0,0), SIMD4(0,0,1.001,1), SIMD4(0,1.75,0,0),
                                 SIMD4(-1.1 * eye.x, -1.75 * eye.z, -1.001 * eye.y - 0.2, -eye.y))
        let frustum = NativeRenderWareModel.Frustum(view)
        let pipelines = try NativeRenderWareModel.Pipelines(device: device, library: shaders, color: .rgba8Unorm)
        var models: [Int: (NativeRenderWareModel.Uploaded, NativeRenderWareModel.Bounds)] = [:]
        var dictionaries: [String: [String: MTLTexture]] = [:]
        var rows: [(NativeRenderWareModel.Uploaded, simd_float4x4, Bool)] = []
        for row in region.instances {
            if models[row.modelID] == nil {
                guard let plan = region.models[row.modelID], let id = region.textureDictionaryIDs[row.modelID] else { throw Failure.check("Missing street model") }
                let uploaded = try NativeRenderWareModel.Uploaded(plan: plan, device: device, reusingTextures: dictionaries[id] ?? [:])
                models[row.modelID] = (uploaded, try .init(plan: plan))
                for (source, texture) in zip(plan.textures, uploaded.textures) { dictionaries[id, default: [:]][source.lookupName] = texture }
            }
            guard let (model, local) = models[row.modelID] else { throw Failure.check("Missing uploaded street instance") }
            let transform = try row.worldTransform()
            var box = NativeRenderWareModel.Bounds()
            box.extend(to: local, transformedBy: transform)
            rows.append((model, transform, frustum.intersects(center: box.center, halfExtent: (box.high - box.low) * 0.5)))
        }
        func image(culled: Bool) throws -> Data {
            let size = 96, pitch = 512
            let spec = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: size, height: size, mipmapped: false)
            spec.usage = .renderTarget
            spec.storageMode = .private
            let depth = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .depth32Float, width: size, height: size, mipmapped: false)
            depth.usage = .renderTarget
            depth.storageMode = .private
            guard let target = device.makeTexture(descriptor: spec), let z = device.makeTexture(descriptor: depth),
                  let commands = device.makeCommandQueue()?.makeCommandBuffer(), let pixels = device.makeBuffer(length: pitch * size, options: .storageModeShared) else { throw Failure.check("Street Metal targets unavailable") }
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = target
            pass.colorAttachments[0].loadAction = .clear
            pass.colorAttachments[0].clearColor = .init(red: 0, green: 0, blue: 0, alpha: 0)
            pass.colorAttachments[0].storeAction = .store
            pass.depthAttachment.texture = z
            pass.depthAttachment.loadAction = .clear
            pass.depthAttachment.clearDepth = 1
            guard let render = commands.makeRenderCommandEncoder(descriptor: pass) else { throw Failure.check("Missing street render encoder") }
            for (model, transform, visible) in rows where !culled || visible {
                for i in model.plan.draws.indices {
                    try model.encode(drawIndex: i, encoder: render, pipelines: pipelines, viewProjection: view, modelTransform: transform)
                }
            }
            render.endEncoding()
            guard let copy = commands.makeBlitCommandEncoder() else { throw Failure.check("Street readback encoder unavailable") }
            copy.copy(from: target, sourceSlice: 0, sourceLevel: 0, sourceOrigin: .init(), sourceSize: .init(width: size, height: size, depth: 1),
                      to: pixels, destinationOffset: 0, destinationBytesPerRow: pitch, destinationBytesPerImage: pitch * size)
            copy.endEncoding()
            commands.commit()
            commands.waitUntilCompleted()
            guard commands.status == .completed else { throw Failure.check("Street GPU render failed") }
            var image = Data()
            for line in 0..<size { image.append(Data(bytes: pixels.contents().advanced(by: line * pitch), count: size * 4)) }
            return image
        }
        let kept = rows.filter { $0.2 }.count, original = try image(culled: false)
        guard kept > 0, kept < rows.count, original.contains(where: { $0 != 0 }), try image(culled: true) == original else { throw Failure.check("Visibility filtering changed street pixels or skipped no placements") }
        print("PASS identical original street Metal pixels after culling, \(kept)/\(rows.count) placement bounds submitted")
    }

    private static func verifyVehicle(in region: NativeISORegionInstallation.Region, iso: URL, archive: NativeISOArchiveModel,
                                      store: NativeResourceStore, temporaryDirectory: URL, device: MTLDevice,
                                      library: NativeSkeletalAnimationLibrary) throws -> NativeRenderWareModel.Plan {
        guard let vehicle = region.roadVehicle, let colors = region.roadVehicleColors, !colors.isEmpty, let origin = region.roadVehicleOrigin, abs(origin - 0.7875001) < 0.000001 else { throw Failure.check("Missing original 411 and color table after offline reopen") }
        let input = try FileHandle(forReadingFrom: store.root.appendingPathComponent(NativeISORegionInstallation.receiptName))
        defer { try? input.close() }
        let total = try input.seekToEnd(); try input.seek(toOffset: 0)
        let prefix = try NativeISORegionInstallation.exact(44, from: input)
        let headerBytes = prefix.withUnsafeBytes { Int(UInt32(littleEndian: $0.loadUnaligned(fromByteOffset: 8, as: UInt32.self))) }
        let head = try NativeISORegionInstallation.exact(headerBytes, from: input)
        guard var header = try JSONSerialization.jsonObject(with: head) as? [String: Any],
              let record = header.removeValue(forKey: "vehicleCatalog") as? [String: Any],
              let weapons = header.removeValue(forKey: "weapons"), header["vehicle"] == nil else {
            throw Failure.check("Expected one original vehicle catalog in the primary receipt")
        }
        let catalog = try JSONDecoder().decode(NativeISOVehicleInstallation.Catalog.self, from: JSONSerialization.data(withJSONObject: record))
        let size = try catalog.validatedSize()
        let weaponIndex = try JSONDecoder().decode(NativeISOWeaponModels.Index.self, from: JSONSerialization.data(withJSONObject: weapons))
        let weaponSize = try weaponIndex.size()
        let expectedCars = [404, 411, 420, 438, 445, 461, 462, 467, 468, 473, 481, 492, 509, 510, 523, 560, 593, 596]
        let expectedCatalogue = catalog.version == 2 ? Array(400...611) : expectedCars
        guard Set(region.installedVehicles.keys) == Set(expectedCars), catalog.cars.map(\.modelID) == expectedCatalogue,
              Set(region.vehiclePages.keys) == Set(expectedCatalogue).subtracting(expectedCars), catalog.common.count == 4 else {
            throw Failure.check("Owned PC ISO did not retain the supported road vehicles and common sources")
        }
        let source = temporaryDirectory.appendingPathComponent("compare-vehicle-originals", isDirectory: true)
        let entries = try NativeISOExtraction.withCoordinatedRead(of: iso) { file in
            let extractor = try NativeISOExtraction(source: file)
            let wanted = ["data/vehicles.ide", "models/generic/vehicle.txd", "data/carcols.dat", "data/handling.cfg", "data/weapon.dat", "data/melee.dat"]
            let rows = try wanted.map { name -> NativeISOExtraction.Entry in
                guard let entry = extractor.entries.first(where: { $0.path.lowercased() == name }) else { throw Failure.check("Missing original cabinet reference") }
                return entry
            }
            try extractor.extract(indices: rows.map(\.index), to: source)
            return rows
        }
        let original = try entries.map { try Data(contentsOf: source.appendingPathComponent($0.path)) }
        func matches(_ part: NativeISOVehicleInstallation.Part, _ bytes: Data) -> Bool {
            part.bytes == bytes.count && part.sha256 == NativeISORegionInstallation.digest(bytes)
        }
        guard zip(catalog.common, original).allSatisfy({ matches($0.0,$0.1) }) else {
            throw Failure.check("Shared traffic sources differ from the supplied media")
        }
        if let configuration = weaponIndex.configuration {
            guard configuration.bytes == original[4].count,
                  configuration.sha256 == NativeISORegionInstallation.digest(original[4]),
                  region.installedFirearms.count == 14, region.installedFirearms.values.reduce(0, { $0 + $1.count }) == 37,
                  let gun = region.installedFirearms[22]?.first(where: { $0.skill == 1 }),
                  gun.offset == SIMD3(0.25, 0.05, 0.09), gun.range == 35, gun.capacity == 17,
                  gun.damage == 25, gun.loopFrames == SIMD3(6, 15, 6),
                  region.installedFirearms[22]?.first(where: { $0.skill == 2 })?.twin == true else {
                throw Failure.check("Restored firearm data differs from the independently extracted original table")
            }
            print("PASS independently matched original weapon table and 37 firearm skill profiles, including the standard Colt 45")
        }
        if let installed = weaponIndex.unarmedMelee {
            guard installed.bytes == original[5].count, installed.sha256 == NativeISORegionInstallation.digest(original[5]),
                  let originalMelee = region.weaponAssets.unarmedMelee,
                  originalMelee.definition.combo.attacks.map(\.damage) == [6, 9, 15],
                  originalMelee.definition.combo.attacks.map(\.hit) == [5, 8, 10] else {
                throw Failure.check("Restored unarmed combo differs from the original disc")
            }
        }
        let specialHandling = [
            461: "BIKE", 462: "MOPED", 468: "DIRTBIKE", 509: "CHOPPERB", 510: "MTB", 523: "HPV1000", 596: "POLICE_LA",
        ]
        let twoWheelers: [Int: (front: Double, rear: Double, hullSpheres: Int, group: String, fork: Double, pedalled: Bool)] = [
            461: (0.335, 0.335, 13, "bikes", 16, false), 462: (0.232, 0.232, 13, "bikev", 16, false),
            468: (0.34, 0.31, 13, "biked", 23, false), 481: (0.27, 0.27, 13, "bmx", 23, true),
            509: (0.263, 0.306, 13, "choppa", 23, true), 510: (0.34, 0.34, 10, "mtb", 23, true),
            523: (0.34, 0.34, 13, "bikes", 16, false),
        ]
        var oldParts: [NativeISOVehicleInstallation.Part] = [], oldBytes: [Data] = []
        var oldTuning: NativeISOVehicleInstallation.HandlingSource?
        for index in catalog.cars where expectedCars.contains(index.modelID) {
            guard let car = region.installedVehicles[index.modelID], let physics = car.physicsInputs else { throw Failure.check("Missing vehicle physics on original ISO") }
            let pair = try archive.sourcePair(modelName: car.modelName, textureName: car.textureName, cancellation: nil)
            let expectedHandling = specialHandling[index.modelID] ?? car.modelName.uppercased()
            let handling = try NativeOriginalVehicleHandling(table: original[3], identifier: expectedHandling)
            guard matches(index.dff,pair.dff), matches(index.txd,pair.txd), car.modelID == index.modelID,
                  car.handlingIdentifier == expectedHandling,
                  physics.dff == pair.dff, physics.ide == original[0], physics.handling.row == handling.row,
                  car.colors == original[2], !car.plan.draws.isEmpty, car.bodyOrigin.isFinite,
                  !car.plan.diagnostics.contains(where: { if case .missingTexture = $0 { return true }; return false }) else {
                throw Failure.check("Original road car did not match its own geometry, texture, palette and handling")
            }
            _ = try NativeRenderWareModel.Uploaded(plan: car.plan, device: device)
            if index.modelID == 523 {
                guard car.paint == nil, try NativeRenderWareDFF.decode(pair.dff).geometries.allSatisfy({ geometry in
                    geometry.materials.allSatisfy { NativeRenderWareVehicle.paintSlot($0.color) == nil }
                }) else { throw Failure.check("HPV1000 lost its fixed original livery") }
            } else {
                guard let paint = car.paint, !paint.metadata.colorVariants.isEmpty else {
                    throw Failure.check("Original road car lost its palette variants")
                }
            }
            if index.modelID == 473 {
                guard let water = car.boatParameters, water["moveRes"] as? [Double] == [0.94, 0.993, 0.997],
                      water["turnRes"] as? [Double] == [0.85, 0.94, 0.94], water["thrustY"] as? Double == 0.7,
                      water["thrustZ"] as? Double == 0.6, water["aqPlaneOffset"] as? Double == -0.8 else {
                    throw Failure.check("The installed Dinghy lost its authored boat parameters")
                }
                let row = try NativeOriginalCarPhysics.make(ide: physics.ide, dff: physics.dff, handling: handling,
                                                            modelID: index.modelID, boatParameters: water)
                guard row["kind"] as? String == "boat", (row["wheels"] as? [[String: Any]])?.isEmpty == true,
                      (row["chassis"] as? [[String: Any]])?.count == 19,
                      let seats = row["seatPositions"] as? [SIMD3<Float>], seats.count == 1,
                      simd_distance(seats[0], SIMD3(0, 0.5847786, 0.88967204)) < 1e-5,
                      let rider = NativeInstalledCarRider.definition(seats: seats, doors: [], origin: car.bodyOrigin,
                          modelFlags: 0x8000000, library: library, modelName: car.modelName, afloat: true),
                      rider.afloat == true, rider.clips["sit"] == "ped/drive_boat", rider.seats.first?.opens == false else {
                    throw Failure.check("The Dinghy lost its original seat, one of 19 hull spheres or the original boat rider clips")
                }
                let duplicate = Data(("\n% DINGHY 0.7 0.6 0.4 5 0.3 -0.8 3 0.94 0.993 0.997 0.85 0.94 0.94 3\n").utf8)
                do {
                    _ = try NativeOriginalVehicleHandling.boatParameters(table: original[3] + duplicate, identifier: "DINGHY")
                    throw Failure.check("Duplicate Dinghy handling from disc was accepted")
                } catch NativeOriginalVehicleHandling.Failure.duplicateIdentifier { }
                print("PASS original Dinghy hull and seated driver, verified boat parameters and textured Metal upload")
            }
            if index.modelID == 593 {
                guard let flight = car.flightParameters, flight["turnRes"] as? [Double] == [0.998, 0.998, 0.995],
                      flight["speedRes"] as? [Double] == [20, 50, 20],
                      flight["thrust"] as? Double == 0.5, flight["attackLift"] as? Double == 0.15 else {
                    throw Failure.check("The installed Dodo lost its authored plane handling")
                }
                let model = try NativeRenderWareDFF.decode(pair.dff)
                let row = try NativeOriginalCarPhysics.make(ide: physics.ide, dff: physics.dff, handling: handling,
                                                            decodedModel: model, modelID: 593, flightParameters: flight)
                guard row["kind"] as? String == "plane", (row["chassis"] as? [[String: Any]])?.count == 34,
                      let gear = row["wheels"] as? [[String: Any]], gear.count == 4,
                      gear.allSatisfy({ $0["radius"] as? Double == 0.28 }),
                      let seats = row["seatPositions"] as? [SIMD3<Float>], seats.count == 2,
                      abs(seats[0].x + 0.322) < 1e-6, abs(seats[1].x - 0.322) < 1e-6,
                      abs(car.bodyOrigin - 1.4999213) < 1e-6 else {
                    throw Failure.check("The Dodo lost its original hull, landing gear or driver seats")
                }
                let animated = try NativeInstalledVehicleRig(model: model, plan: car.plan, modelID: 593, aircraft: true)
                guard animated.rig.document.kind == "plane", animated.rig.document.joints.rotors.count == 2,
                      let prop = car.plan.instances.firstIndex(where: { $0.frameName == "static_prop" }) else {
                    throw Failure.check("The original Dodo propeller did not bind")
                }
                var state = NativeVehicleRig.State()
                var input = NativeVehicleRig.Input()
                let rest = animated.rig.pose(input, state: &state, delta: 0)
                input.rotor = 0.18
                let turning = animated.rig.pose(input, state: &state, delta: 1 / 60)
                guard let first = animated.pose(instance: prop, frame: rest),
                      let second = animated.pose(instance: prop, frame: turning), first.transform != second.transform else {
                    throw Failure.check("The original Dodo propeller stayed stationary")
                }
                print("PASS original Dodo source hull, four strut rows, two seats and moving propeller")
            }
            if let expected = twoWheelers[index.modelID] {
                let pedalled = expected.pedalled
                let model = try NativeRenderWareDFF.decode(pair.dff)
                guard let parameters = car.bicycleParameters else { throw Failure.check("Missing original bicycle handling") }
                let row = try NativeOriginalCarPhysics.make(ide: physics.ide, dff: physics.dff, handling: handling,
                                                            decodedModel: model, modelID: index.modelID, bicycleParameters: parameters)
                guard let bike = row["bike"] as? [String: Double], bike.count == 16, bike["forkAngle"] == expected.fork,
                      let hubs = row["hubs"] as? [String: [String: Any]],
                      let front = hubs["front"], let rear = hubs["rear"],
                      let frontPoint = front["at"] as? [Double], let rearPoint = rear["at"] as? [Double],
                      let frontRadius = front["radius"] as? Double, let rearRadius = rear["radius"] as? Double,
                      frontRadius == expected.front, rearRadius == expected.rear, frontPoint[1] > rearPoint[1],
                      (row["chassis"] as? [[String: Any]])?.count == expected.hullSpheres,
                      row["type"] as? String == (pedalled ? "bicycle" : "bike"),
                      row["pedalled"] as? Bool == pedalled, let seats = row["seatPositions"] as? [SIMD3<Float>],
                      let rider = NativeInstalledCarRider.twoWheeler(model: car.modelName, animationGroup: expected.group,
                          seats: seats, pedalled: pedalled, origin: Double(car.bodyOrigin), parameters: bike, library: library),
                      rider.clips["sit"] == "\(expected.group)/\(expected.group)_ride" else {
                    throw Failure.check("Original two-wheel solver inputs or rider clips missing: " + car.modelName)
                }
                if index.modelID == 481 {
                    guard abs(frontPoint[1] - 0.54736763) < 1e-6, abs(rearPoint[1] + 0.58646888) < 1e-6 else {
                        throw Failure.check("Original BMX axle positions changed")
                    }
                }
                let installed = try NativeInstalledVehicleRig(model: model, plan: car.plan, modelID: index.modelID,
                    bicycle: .init(parameters: bike, front: .init(at: frontPoint, radius: frontRadius),
                                   rear: .init(at: rearPoint, radius: rearRadius), restDrop: -0.00625,
                                   minimumZ: -0.298276752, pedalled: pedalled))
                guard let frontJoint = installed.rig.document.joints.bike?.front,
                      installed.rig.document.nodes[frontJoint].name == (index.modelID == 462 ? "forks_front" : "bargrip") else {
                    throw Failure.check("Original steering pivot changed: " + car.modelName)
                }
                if !pedalled {
                    let prefix = expected.group + "/" + expected.group
                    let rearFork = installed.rig.document.joints.bike?.rearForkLength ?? 0
                    guard seats.count == 2, seats[1].y < seats[0].y,
                          rider.clips["passenger"] == prefix + "_passenger",
                          rider.group?.getIn == [prefix + "_jumponr", prefix + "_jumponl"],
                          rearFork > 0, index.modelID != 468 || abs(rearFork - 0.62001535) < 1e-5 else {
                        throw Failure.check("Original motorcycle rear fork and rear rider frames differ: " + car.modelName)
                    }
                }
                var state = NativeVehicleRig.State()
                var input = NativeVehicleRig.Input()
                input.drop = [0, 0]
                let still = installed.rig.pose(input, state: &state, delta: 0)
                input.steering = 0.35
                input.frontSpin = 1.3
                input.rearSpin = 1.4
                input.crank = 0.2
                if !pedalled { input.drop = [0.04, -0.03] }
                let moving = installed.rig.pose(input, state: &state, delta: 1 / 60)
                let names = ["forks_front", "wheel_front", "wheel_rear"] +
                    (pedalled ? ["chainset", "pedal_l", "pedal_r"] : ["forks_rear", "mudguard"])
                for name in names {
                    guard let draw = car.plan.instances.firstIndex(where: { $0.frameName == name }),
                          let rest = installed.pose(instance: draw, frame: still),
                          let animated = installed.pose(instance: draw, frame: moving),
                          rest.visible, animated.visible, rest.transform != animated.transform,
                          (0..<4).allSatisfy({ simd_distance(rest.transform[$0], matrix_identity_float4x4[$0]) < 1e-5 }) else {
                        throw Failure.check("Original bicycle joint failed to move without shifting its rest pose: " + car.modelName + "/" + name)
                    }
                }
                print("PASS original \(car.modelName) two wheels, authored collision, seat, and animated Metal part transforms")
            }
            if index.modelID == 411 {
                oldParts = [catalog.common[0],index.dff,index.txd,catalog.common[1],catalog.common[2]]
                oldBytes = [original[0],pair.dff,pair.txd,original[1],original[2]]
                oldTuning = .init(bytes: original[3].count, sha256: NativeISORegionInstallation.digest(original[3]), row: handling.row)
            }
            print("PASS independent original vehicle \(car.modelID) (\(car.modelName)): \(car.plan.draws.count) GPU draws; matched full DFF, TXD, IDE, palette, handling and shared dictionary")
        }
        guard colors == original[2], let oldTuning, Set(catalog.cars.map(\.dff.sha256)).count == expectedCars.count,
              Set(catalog.cars.map(\.txd.sha256)).count == expectedCars.count else { throw Failure.check("Vehicle source identities were collapsed") }
        let names = Set(vehicle.instances.compactMap { $0.frameName?.lowercased() })
        guard vehicle.draws.count > 4, Set(["wheel_lf_dummy", "wheel_lb_dummy", "wheel_rb_dummy"]).isSubset(of: names),
              vehicle.textures.contains(where: { $0.lookupName == "infernus92wheel32" }),
              vehicle.textures.contains(where: { $0.lookupName == "vehiclelights128" }), !names.contains(where: { $0.hasSuffix("_vlo") })
        else { throw Failure.check("Infernus lost its original wheels or material bindings") }

        // Rebuild the earlier binary layout with the same genuine originals.
        // Its payload order was IDE / DFF / own TXD / shared TXD / colours.
        let legacyIndex = NativeISOVehicleInstallation.Index(modelID: 411, parts: oldParts, handling: oldTuning)
        let carOffset = total - UInt64(size + weaponSize)
        header.removeValue(forKey: "adjacentReceiptID")
        header.removeValue(forKey: "additionalReceiptIDs")
        header.removeValue(forKey: "placementGroups")
        header.removeValue(forKey: "airportRoad")
        header.removeValue(forKey: "waterfrontRoad")
        header.removeValue(forKey: "airportRunway")
        header.removeValue(forKey: "airportAirfield")
        header.removeValue(forKey: "countrysideRoad")
        header.removeValue(forKey: "airportRunwayMidfield")
        header.removeValue(forKey: "sanFierroRoad")
        header.removeValue(forKey: "lasVenturasRoad")
        header.removeValue(forKey: "waterSurfaceTexture")
        // Reconstruct the earlier road catalog and copy only its original
        // verified path blocks. At the primary they precede the car payload.
        let pathParts = (header["roadPaths"] as? [[String: Any]] ?? []).compactMap { part -> (record: [String: Any], area: Int, size: Int)? in
            guard let area = part["area"] as? Int, let bytes = part["bytes"] as? Int else { return nil }
            return (part, area, bytes)
        }
        let earlierAreas: Set<Int> = [13, 14, 15, 22]
        header["roadPaths"] = pathParts.filter { earlierAreas.contains($0.area) }.map(\.record)
        let pathStart = Int(carOffset) - pathParts.reduce(0) { $0 + $1.size }
        func priorReceipt(_ name: String, index: NativeISOVehicleInstallation.Index?) throws -> NativeISORegionInstallation.Region {
            let legacy = NativeResourceStore(root: temporaryDirectory.appendingPathComponent(name, isDirectory: true))
            var variant = header
            if let index { variant["vehicle"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(index)) }
            let edited = try JSONSerialization.data(withJSONObject: variant, options: [.sortedKeys])
            var beginning = Data(prefix.prefix(8)); withUnsafeBytes(of: UInt32(edited.count).littleEndian) { beginning.append(contentsOf: $0) }
            beginning.append(contentsOf: SHA256.hash(data: edited)); beginning.append(edited)
            let target = legacy.root.appendingPathComponent(NativeISORegionInstallation.receiptName)
            try beginning.write(to: target, options: .withoutOverwriting)
            let output = try FileHandle(forWritingTo: target); defer { try? output.close() }
            _ = try output.seekToEnd()
            try input.seek(toOffset: UInt64(44 + headerBytes))
            var remaining = pathStart - 44 - headerBytes
            while remaining > 0 {
                let chunk = try NativeISORegionInstallation.exact(min(remaining, 512*1024), from: input)
                try output.write(contentsOf: chunk); remaining -= chunk.count
            }
            for part in pathParts {
                let bytes = try NativeISORegionInstallation.exact(part.size, from: input)
                if earlierAreas.contains(part.area) { try output.write(contentsOf: bytes) }
            }
            if index != nil { for bytes in oldBytes { try output.write(contentsOf: bytes) } }
            try output.synchronize()
            guard let restored = try NativeISORegionInstallation.loadWalkingCoverage(from: legacy) else { throw Failure.check("Cannot restore previous receipt") }
            return restored
        }
        let old = try priorReceipt("older-primary-no-car", index: nil)
        guard old.installedVehicles.isEmpty, old.installedWeapons.isEmpty, old.roadVehicle == nil,
              !old.models.isEmpty, old.waterSurfaceTexture == nil else { throw Failure.check("Legacy receipt did not retain its installed world") }
        let tuned = try priorReceipt("older-primary-tuned-car", index: legacyIndex)
        guard Set(tuned.installedVehicles.keys) == [411], tuned.installedVehicle?.physicsInputs?.handling.row == oldTuning.row,
              tuned.roadVehicle?.draws.count == vehicle.draws.count else { throw Failure.check("Single-car tuned receipt lost its original binding") }
        var visualIndex = legacyIndex; visualIndex.handling = nil
        let visual = try priorReceipt("older-primary-visual-car", index: visualIndex)
        guard visual.installedVehicle?.physicsInputs == nil, visual.installedVehicle?.modelID == 411, visual.roadVehicle?.draws.isEmpty == false else {
            throw Failure.check("Single-car visual-only receipt stopped working")
        }
        var broken = legacyIndex; broken.handling = .init(bytes: oldTuning.bytes, sha256: oldTuning.sha256, row: "INFERNUS 1")
        do { _ = try priorReceipt("invalid-old-handling", index: broken); throw Failure.check("Invalid legacy handling row passed verification") }
        catch NativeOriginalVehicleHandling.Failure.invalidRow { }
        let duplicate = NativeISOVehicleInstallation.Catalog(common: catalog.common, cars: [catalog.cars[1], catalog.cars[1]])
        do { _ = try duplicate.validatedSize(); throw Failure.check("A duplicate original vehicle ID was admitted") }
        catch NativeISOExtraction.Failure.invalid { }
        // Mutate one byte in each attachment in the isolated test store.
        let writable = try FileHandle(forUpdating: store.root.appendingPathComponent(NativeISORegionInstallation.receiptName))
        defer { try? writable.close() }
        let configurationBytes = UInt64(weaponIndex.configuration?.bytes ?? 0)
        let canopyBytes = UInt64((weaponIndex.canopy?.clump.bytes ?? 0) + (weaponIndex.canopy?.dictionary.bytes ?? 0))
        let meleeBytes = UInt64(weaponIndex.unarmedMelee?.bytes ?? 0)
        var corruptionChecks = [(total - UInt64(weaponSize) - 1, "vehicle checksum"),
                                (total - meleeBytes - canopyBytes - configurationBytes - 1, "model or texture checksum")]
        if configurationBytes > 0 { corruptionChecks.append((total - meleeBytes - canopyBytes - 1, "firearm configuration checksum")) }
        if canopyBytes > 0 { corruptionChecks.append((total - meleeBytes - 1, "parachute texture checksum")) }
        if meleeBytes > 0 { corruptionChecks.append((total - 1, "melee configuration checksum")) }
        for (offset, expected) in corruptionChecks {
            try writable.seek(toOffset: offset)
            let original = try NativeISORegionInstallation.exact(1, from: writable)
            try writable.seek(toOffset: offset)
            try writable.write(contentsOf: Data([original[0] ^ 1]))
            defer { try? writable.seek(toOffset: offset); try? writable.write(contentsOf: original) }
            do {
                _ = try NativeISORegionInstallation.load(from: store)
                throw Failure.check("A modified original input passed verification")
            } catch NativeISOExtraction.Failure.invalid(let message) where message.contains(expected) { }
        }
        print("PASS shared source catalog, \(expectedCars.count) original road cars, prior receipts, duplicate ID and damaged vehicle/held texture rejection")
        return vehicle
    }
    #endif

}
