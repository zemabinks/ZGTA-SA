// SPDX-License-Identifier: AGPL-3.0-only
import CryptoKit
import Darwin
import Foundation
import simd

/// Linked exterior cells from a selected disc, including text and streamed IPLs.
/// Models, collisions and converted texture dictionaries are shared between
/// placements. An omitted model never receives substitute geometry or collision.
enum NativeISOGeographicSection {
    typealias Section = NativeISORegionInstallation
    private typealias Instance = NativeWorldPlacement.Instance
    private typealias Definition = NativeWorldPlacement.Definition
    static let magic = Data("ZGTA-LA4".utf8)
    static let cell = Section.Cell(center: SIMD3(2046, -1613, 12), radius: 108)
    static let eastRoad = Section.Cell(center: SIMD3(2148.8046875, -1627.125, 13.4296875), radius: 108)
    static let southRoad = Section.Cell(center: SIMD3(2146, -1756, 13), radius: 108)
    // Original laeroad32 outside the hospital. The preceding road47 spans
    // the original cell's northern boundary and the new cell's southern half.
    static let northRoad = Section.Cell(center: SIMD3(2046, -1470, 17.3515625), radius: 108)
    // The exterior arrival recorded from the browser world is on staples_LAn.
    // Keep its disconnected coverage separate from the four eastern streets.
    static let centralArrival = Section.Cell(center: SIMD3(1154.13, -1771.15, 15.59375), radius: 60)
    // Continue past the eastern road boundary using its neighboring LAe2 IPL.
    // Append new coverage so the order of older installed cells remains valid.
    static let farEastRoad = Section.Cell(center: SIMD3(2284.6640625, -1656.7109375, 13.4296875), radius: 104)
    private struct EasternRoad {
        let cell: Section.Cell
        let source: Section.Source
        let modelID: Int
    }
    private static let easternRoads: [EasternRoad] = [
        EasternRoad(cell: farEastRoad, source: .init(sourcePath: "lae2_stream1.ipl", originalSlot: 164), modelID: 17611),
        EasternRoad(cell: .init(center: SIMD3(2408.09375, -1658.90625, 12.3984375), radius: 104),
                    source: .init(sourcePath: "lae2_stream2.ipl", originalSlot: 147), modelID: 17612),
        EasternRoad(cell: .init(center: SIMD3(2489.296875, -1668.5, 12.296875), radius: 104),
                    source: .init(sourcePath: "lae2_stream0.ipl", originalSlot: 4), modelID: 17613),
        EasternRoad(cell: .init(center: SIMD3(2585.2578125, -1732.34375, 11.1328125), radius: 104),
                    source: .init(sourcePath: "lae2_stream0.ipl", originalSlot: 76), modelID: 17600),
        EasternRoad(cell: .init(center: SIMD3(2690.296875, -1657.3046875, 10.8984375), radius: 104),
                    source: .init(sourcePath: "lae2_stream0.ipl", originalSlot: 278), modelID: 17604),
    ]
    static let supportedCells = [cell, eastRoad, southRoad, northRoad, centralArrival] + easternRoads.map(\.cell)
    // Original exterior paths use the eight-by-eight 750 m map grid.
    private static let legacyRoadAreas: [Int] = {
        func tile(_ position: Float) -> Int { min(7, max(0, Int(floor((position + 3_000) / 750)))) }
        var areas = Set<Int>()
        for cell in supportedCells {
            for y in tile(cell.center.y - cell.radius)...tile(cell.center.y + cell.radius) {
                for x in tile(cell.center.x - cell.radius)...tile(cell.center.x + cell.radius) { areas.insert(8 * y + x) }
            }
        }
        return areas.sorted()
    }()
    static let roadAreas = Set(legacyRoadAreas).union([5, 6]).sorted()

    private static let path = "data/maps/la/lae.ipl"
    private static let adjacentPath = "data/maps/la/lae2.ipl"
    private static let centralPath = "data/maps/la/lan.ipl"
    private static let centralFloor = Section.Source(sourcePath: "lan_stream0.ipl", originalSlot: 119)

    private static let legacyGroups = [path, adjacentPath, centralPath].sorted()
    private static let maxAdditionalCells = 16
    private static let maxAirportCells = 16
    private static let maxWaterfrontCells = 5
    private static let maxCountrysideCells = 24
    private static let maxSanFierroCells = 72
    private static let maxLasVenturasCells = 50
    private static let worldRoadAreas = Array(0..<64)
    private static let waterfrontJunction = SIMD3<Double>(1087.375, -1852.25, 12.375)
    private static let waterfrontApproach = SIMD3<Double>(843.5, -1856.25, 7.375)
    private static let waterfrontDeck = Section.Cell(center: SIMD3(836.375, -1985, 11.8671875), radius: 108)
    private static let airportRoadJunction = SIMD3<Double>(1177.25, -1812.875, 12.625)
    private static let airportTerminal = SIMD3<Double>(1683.21875, -2328.429688, 11.875)
    // The original north and south runway placements in LAs.ipl.
    private static let runwayCells: [Section.Cell] = [
        .init(center: SIMD3(1517.15625, -2449.648438, 12.5546875), radius: 108),
        .init(center: SIMD3(1515.40625, -2602.507813, 12.546875), radius: 108),
    ]
    // Extend the two marked east-west strips and the authored Dodo parking area.
    private static let airfieldCells: [Section.Cell] = [
        .init(center: SIMD3(1648, -2493.9, 12.5546875), radius: 108),
        .init(center: SIMD3(1648, -2593.3, 12.546875), radius: 108),
        .init(center: SIMD3(1780.359375, -2437.601563, 12.5546875), radius: 108),
        .init(center: SIMD3(1780.804688, -2604.140625, 12.546875), radius: 108),
        .init(center: SIMD3(1926.349976, -2289.639893, 12.5703125), radius: 108),
        .init(center: SIMD3(1926.35, -2397, 12.546875), radius: 108),
        .init(center: SIMD3(1990, -2493.9, 12.546875), radius: 108),
        .init(center: SIMD3(1990, -2593.3, 12.546875), radius: 108),
    ]
    // Source runway floor spans the gap between the eastern coverage circles.
    private static let runwayMidfield = Section.Cell(center: SIMD3(1875, -2493.902, 12.5546875), radius: 108)

    struct PlacementGroups {
        private let byStem: [String: String]
        let paths: [String]

        init(_ paths: [String]) throws {
            guard paths.count <= 64, paths == paths.sorted(), Set(legacyGroups).isSubset(of: paths) else {
                throw fail("Invalid original exterior placement groups.")
            }
            var stems: [String: String] = [:]
            for path in paths {
                guard let directory = NativeWorldPlacement.exteriorDirectories.first(where: { path.hasPrefix($0) }),
                      path.hasSuffix(".ipl") else {
                    throw fail("Invalid original exterior placement path.")
                }
                let name = path.dropFirst(directory.count).dropLast(4)
                guard (1...24).contains(name.utf8.count), name.utf8.allSatisfy({ (97...122).contains($0) || (48...57).contains($0) }),
                      stems.updateValue(path, forKey: String(name)) == nil else {
                    throw fail("Duplicate or invalid exterior placement group.")
                }
            }
            self.paths = paths
            byStem = stems
        }

        func group(of member: String) -> String? {
            guard member.hasSuffix(".ipl") else { return nil }
            if let separator = member.lastIndex(of: "/") {
                let name = member[member.index(after: separator)...].dropLast(4)
                return byStem[String(name)] == member ? member : nil
            }
            guard let separator = member.range(of: "_stream", options: .backwards) else { return nil }
            let digits = member[separator.upperBound...].dropLast(4)
            guard (1...8).contains(digits.utf8.count), digits.utf8.allSatisfy({ (48...57).contains($0) }) else { return nil }
            return byStem[String(member[..<separator.lowerBound])]
        }

        func accepts(_ member: String, in cell: Section.Cell, expanding: Bool) -> Bool {
            guard let group = group(of: member) else { return false }
            if expanding { return true }
            if cell == centralArrival { return group == centralPath }
            return group == path || group == adjacentPath
        }

        func valid(_ source: Section.Source) -> Bool {
            (0..<65_536).contains(source.originalSlot) && group(of: source.sourcePath) != nil
        }
    }

    static func additionalRoadCells(graph: NativeOriginalPathGraph?) throws -> [Section.Cell] {
        guard let graph, graph.loadedAreas.contains(13), graph.loadedAreas.contains(14) else { return [] }
        let historicGraph = try graph.restricting(to: Set(legacyRoadAreas.map(UInt16.init)))
        let start = try historicGraph.nearest(to: SIMD3<Double>(centralArrival.center), kind: .vehicle, maximumDistance: 40)
        let finish = try historicGraph.nearest(to: SIMD3<Double>(cell.center), kind: .vehicle, maximumDistance: 40)
        guard let start, let finish,
              let route = try historicGraph.route(from: start.address, to: finish.address, kind: .vehicle, withinLoadedAreas: true) else {
            return []
        }
        return try cellsAlong(route, graph: historicGraph, existing: supportedCells, maximumAdditional: maxAdditionalCells)
    }

    static func airportRoute(in graph: NativeOriginalPathGraph) throws -> NativeOriginalPathGraph.Route {
        guard graph.loadedAreas.contains(5), graph.loadedAreas.contains(6),
              let start = try graph.nearest(to: airportRoadJunction, kind: .vehicle, maximumDistance: 2),
              let finish = try graph.nearest(to: airportTerminal, kind: .vehicle, maximumDistance: 15),
              let route = try graph.route(from: start.address, to: finish.address, kind: .vehicle, withinLoadedAreas: true) else {
            throw fail("The original airport terminal access road is missing from the disc navigation data.")
        }
        return route
    }

    static func waterfrontRoute(in graph: NativeOriginalPathGraph) throws -> NativeOriginalPathGraph.Route {
        guard let start = try graph.nearest(to: waterfrontJunction, kind: .vehicle, maximumDistance: 1),
              let finish = try graph.nearest(to: waterfrontApproach, kind: .vehicle, maximumDistance: 1),
              let route = try graph.route(from: start.address, to: finish.address, kind: .vehicle, withinLoadedAreas: true) else {
            throw fail("The original Santa Maria waterfront road is missing from the disc navigation data.")
        }
        return route
    }

    static func countrysideRoute(in graph: NativeOriginalPathGraph) throws -> NativeOriginalPathGraph.Route {
        try exteriorRoad(to: .init(area: 11, node: 193), position: SIMD3(-184.125, -1535.125, 13.5),
                         destination: "the western countryside", in: graph)
    }

    static func sanFierroRoute(in graph: NativeOriginalPathGraph) throws -> NativeOriginalPathGraph.Route {
        try exteriorRoad(to: .init(area: 33, node: 190), position: SIMD3(-2006.375, 138.375, 26.5),
                         destination: "San Fierro", in: graph)
    }

    static func lasVenturasRoute(in graph: NativeOriginalPathGraph) throws -> NativeOriginalPathGraph.Route {
        try exteriorRoad(to: .init(area: 46, node: 242), position: SIMD3(2048.5, 1068.625, 9.625),
                         destination: "Las Venturas", in: graph)
    }

    private static func exteriorRoad(to finish: NativeOriginalPathGraph.Address, position: SIMD3<Double>,
                                     destination: String, in graph: NativeOriginalPathGraph) throws -> NativeOriginalPathGraph.Route {
        let start = NativeOriginalPathGraph.Address(area: 13, node: 240)
        guard graph.loadedAreas.count == worldRoadAreas.count,
              try graph.node(start).position == SIMD3(1177.25, -1770.625, 12.625),
              try graph.node(finish).position == position,
              let route = try graph.route(from: start, to: finish, kind: .vehicle,
                                          maximumExpandedNodes: 50_000, withinLoadedAreas: true) else {
            throw fail("The original road from Los Santos to \(destination) is missing from this disc.")
        }
        return route
    }

    private static func plannedCoverage(graph: NativeOriginalPathGraph?, includeAirport: Bool,
                                        includeWaterfront: Bool, includeRunway: Bool, includeAirfield: Bool,
                                        includeCountryside: Bool, includeRunwayMidfield: Bool, includeSanFierro: Bool,
                                        includeLasVenturas: Bool) throws -> [Section.Cell] {
        let crossDistrict = try additionalRoadCells(graph: graph)
        var coverage = supportedCells + crossDistrict
        if includeAirport {
            guard let graph, !crossDistrict.isEmpty else { throw fail("The airport road requires the original Commerce connection.") }
            coverage += try cellsAlong(airportRoute(in: graph), graph: graph, existing: coverage, maximumAdditional: maxAirportCells)
            if includeWaterfront {
                coverage += try cellsAlong(waterfrontRoute(in: graph), graph: graph, existing: coverage, maximumAdditional: maxWaterfrontCells - 1)
                coverage.append(waterfrontDeck)
            }
            if includeRunway { coverage += runwayCells }
            if includeAirfield { coverage += airfieldCells }
            if includeCountryside {
                coverage += try cellsAlong(countrysideRoute(in: graph), graph: graph, existing: coverage, maximumAdditional: maxCountrysideCells)
            }
            if includeRunwayMidfield { coverage.append(runwayMidfield) }
            if includeSanFierro {
                coverage += try cellsAlong(sanFierroRoute(in: graph), graph: graph, existing: coverage, maximumAdditional: maxSanFierroCells)
            }
            if includeLasVenturas {
                coverage += try cellsAlong(lasVenturasRoute(in: graph), graph: graph, existing: coverage, maximumAdditional: maxLasVenturasCells)
            }
        }
        return coverage
    }

    private static func cellsAlong(_ route: NativeOriginalPathGraph.Route, graph: NativeOriginalPathGraph,
                                   existing: [Section.Cell], maximumAdditional: Int) throws -> [Section.Cell] {
        var coverage = existing
        for address in route.addresses {
            let point = SIMD3<Float>(try graph.node(address).position)
            let inside = coverage.contains { area in
                let delta = point - area.center
                let radius = area.radius - 18
                return delta.x * delta.x + delta.y * delta.y <= radius * radius
            }
            if !inside {
                guard coverage.count < existing.count + maximumAdditional else {
                    throw fail("Original cross-district route exceeds the installation coverage limit.")
                }
                coverage.append(.init(center: point, radius: 108))
            }
        }
        return Array(coverage.dropFirst(existing.count))
    }

    private static let limit = 64 * 1024 * 1024
    private static let maxModelBytes = 32 * 1024 * 1024
    private static let maxPlacements = 256
    private static let maxCandidates = 1024
    private static let ordinaryHeaderLimit = 1024 * 1024
    private static let headerLimit = 4 * 1024 * 1024
    private static let resumeMarker = "original-world-verification-v1.json"
    private static let sectorsPerPack = 32

    struct SectorPack: Codable {
        let digest: String
        let bytesPerSector: [Int]
    }

    /// Neighboring sectors reuse the same original texture dictionaries during
    /// conversion and verification. Retain checked RGBA within a byte cap.
    final class TextureDictionaryCache {
        private static let byteLimit = 48 * 1024 * 1024
        private static let entryLimit = 32
        private var values: [String: NativeRenderWareTXD.TextureDictionary] = [:]
        private var recency: [String] = []
        private var bytes = 0

        func resolve(_ page: NativeISOModelInstallation.DictionaryPage) throws -> NativeRenderWareTXD.TextureDictionary {
            try resolve(page.manifest.dictionaryID, loading: page.textures)
        }

        func resolve(_ key: String, loading: () throws -> NativeRenderWareTXD.TextureDictionary) rethrows -> NativeRenderWareTXD.TextureDictionary {
            if let result = values[key], let index = recency.firstIndex(of: key) {
                recency.remove(at: index)
                recency.append(key)
                return result
            }
            let result = try loading()
            remember(result, for: key)
            return result
        }

        func remember(_ textures: NativeRenderWareTXD.TextureDictionary, for key: String) {
            let size = textures.decodedByteCount
            guard size <= Self.byteLimit, values[key] == nil else { return }
            while bytes > Self.byteLimit - size || recency.count >= Self.entryLimit {
                let oldest = recency.removeFirst()
                if let removed = values.removeValue(forKey: oldest) { bytes -= removed.decodedByteCount }
            }
            values[key] = textures
            recency.append(key)
            bytes += size
        }
    }
    private struct SectorWindow {
        let fileBytes: Int64
        let start: UInt64
        let bytes: Int64
    }
    private struct LinkedSector {
        let id: String
        let packed: (digest: String, number: Int, window: SectorWindow)?
    }

    private struct Candidate {
        let source: Section.Source
        let instance: Instance
        let definition: Definition
        let distance2: Float
        let originalCenterSelection: Bool
        var supportsRoadNode = false
    }
    private struct ExteriorTile: Codable, Hashable, Comparable {
        static let spacing: Float = 144
        static let maximumCount = 2_500
        let x: Int
        let y: Int

        var valid: Bool { (-25..<25).contains(x) && (-25..<25).contains(y) }
        var cell: Section.Cell {
            .init(center: SIMD3((Float(x) + 0.5) * Self.spacing, (Float(y) + 0.5) * Self.spacing, 0), radius: 108)
        }

        static func < (lhs: Self, rhs: Self) -> Bool {
            lhs.y == rhs.y ? lhs.x < rhs.x : lhs.y < rhs.y
        }

        static func owner(of point: SIMD3<Float>) -> Self? {
            guard let x = Int(exactly: floor(point.x / spacing)),
                  let y = Int(exactly: floor(point.y / spacing)) else { return nil }
            let tile = Self(x: x, y: y)
            return tile.valid ? tile : nil
        }
    }
    private struct TilePlacement {
        let source: Section.Source
        let instance: Instance
    }
    private struct Placement: Codable {
        let source: Section.Source
        let id: Int
        let position: SIMD3<Float>
        let rotation: SIMD4<Float>
        let interior: UInt32
        let lod: Int
    }
    private struct ObjectAnimation: Codable {
        let group: String
        let bytes: Int
        let sha256: String
        var isValid: Bool {
            (1...20).contains(group.utf8.count) && group != "ped" &&
                group.utf8.allSatisfy { (97...122).contains($0) || (48...57).contains($0) || $0 == 95 } &&
                (36...(128 << 10)).contains(bytes) && NativeResourceManifest.validDigest(sha256)
        }
    }

    struct LoadingArtwork {
        let width: Int
        let height: Int
        let rgba: Data

        fileprivate static let sourcePath = "models/txd/loadsc1.txd"
        fileprivate static let stageName = "original-loading-artwork.txd"
        fileprivate static let byteLimit = 512 * 1024

        fileprivate init(source: Data) throws {
            var limits = NativeRenderWareTXD.Limits.default
            limits.maximumDecodedBytes = 4 * 1024 * 1024
            let dictionary = try NativeRenderWareTXD.decode(source, limits: limits)
            guard dictionary.textures.count == 1, let texture = dictionary.textures.first,
                  texture.lookupName == "loadsc1", let mip = texture.mipLevels.first,
                  (256...1024).contains(mip.width), (256...1024).contains(mip.height),
                  let rgba = mip.rgba8, rgba.count == mip.width * mip.height * 4 else {
                throw fail("Unsupported original loading artwork.")
            }
            width = mip.width
            height = mip.height
            self.rgba = rgba
        }
    }

    private struct ArtworkRecord: Codable {
        let bytes: Int
        let sha256: String

        var isValid: Bool {
            (12...LoadingArtwork.byteLimit).contains(bytes) && NativeResourceManifest.validDigest(sha256)
        }

        func read(from file: FileHandle) throws -> LoadingArtwork {
            guard isValid else { throw fail("Invalid original loading artwork size.") }
            let data = try Section.exact(bytes, from: file)
            guard Section.digest(data) == sha256 else { throw fail("Original loading artwork checksum mismatch.") }
            return try LoadingArtwork(source: data)
        }

        func readStaged(in directory: URL) throws -> LoadingArtwork {
            let url = directory.appendingPathComponent(LoadingArtwork.stageName)
            let fd = Darwin.open(url.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
            guard fd >= 0 else { throw posixError() }
            let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
            defer { try? file.close() }
            var info = stat()
            guard isValid, fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_size == bytes else {
                throw fail("Invalid staged original loading artwork.")
            }
            return try read(from: file)
        }
    }

    private struct DoorMarkerRecord: Codable {
        static let filename = "original-door-marker"
        static let modelPath = "diamond_3.dff"
        static let texturePath = "diamond.txd"
        let bytes: Int
        let manifestDigest: String

        var isValid: Bool { (44...262_144).contains(bytes) && NativeResourceManifest.validDigest(manifestDigest) }
    }

    private struct Model: Codable {
        struct StreamingIndex: Codable {
            let visualBounds: NativeRenderWareModel.Bounds
            let collisionBounds: NativeWorldFootprint.Bounds?
            let dictionaryManifestDigest: String?
        }

        let id: Int
        let name: String
        let dictionary: String
        let textureOwner: Int
        let dataBytes: Int
        let modelSHA256: String
        let textureSHA256: String
        let collisionBytes: Int
        let collisionSHA256: String
        let collisionCollection: String
        let ideFlags: UInt32?
        var hours: Section.Hours? = nil
        var textureSupplementSHA256: String? = nil
        var streaming: StreamingIndex? = nil
        var animation: ObjectAnimation? = nil
        var dictionaryID: String { NativeISOModelInstallation.dictionaryIdentity(textureSHA256, supplement: textureSupplementSHA256) }
        var sourceID: String {
            var identity = modelSHA256 + dictionaryID + collisionSHA256
            if let hours { identity += "/tobj/\(hours.on)/\(hours.off)" }
            if let animation { identity += "/anim/\(animation.group)/\(animation.sha256)" }
            return Section.digest(Data(identity.utf8))
        }
    }
    private struct Manifest: Codable {
        var originalSourceID: String? = nil
        let schema: Int
        let placementPath: String
        let cell: Section.Cell
        let models: [Model]
        let placements: [Placement]
        let omissions: [Section.Omission]
        var avatarBytes: Int
        var avatarSHA256: String?
        var avatarActivityRevision: Int? = nil
        // This small source table shares the verified placement header. Earlier
        // cell receipts have no water table and remain readable.
        let waterData: Data?
        var waterSurfaceTexture: NativeWorldWater.SurfaceTexture? = nil
        let timecycleData: Data?
        var originalWeather: NativeOriginalWeatherTables? = nil
        var cullZones: [NativeWorldPlacement.CullZone]? = nil
        var roadPaths: [RoadPathPart]? = nil
        var population: NativeOriginalPopulationTables? = nil
        var originalTrainTracks: [Data]? = nil
        var sharedModels: [Int: String]? = nil
        var adjacentReceiptID: String? = nil
        var additionalReceiptIDs: [String]? = nil
        var placementGroups: [String]? = nil
        var airportRoad: Bool? = nil
        var waterfrontRoad: Bool? = nil
        var airportRunway: Bool? = nil
        var airportAirfield: Bool? = nil
        var countrysideRoad: Bool? = nil
        var airportRunwayMidfield: Bool? = nil
        var sanFierroRoad: Bool? = nil
        var lasVenturasRoad: Bool? = nil
        var exteriorTiles: [ExteriorTile]? = nil
        var sectorPacks: [SectorPack]? = nil
        var parkedGenerators: [Section.ParkedGenerator]? = nil
        var offshoreBoatGenerators: [Section.ParkedGenerator]? = nil
        var vehicle: NativeISOVehicleInstallation.Index? = nil
        var vehicleCatalog: NativeISOVehicleInstallation.Catalog? = nil
        var pedestrianCatalog: NativeISOAvatarInstallation.PedestrianCatalog? = nil
        var weapons: NativeISOWeaponModels.Index? = nil
        var radar: [NativeISORadarInstallation.Tile]? = nil
        var vehicleSounds: VehicleSoundIndex? = nil
        var vehicleSoundIssue: String? = nil
        var footSounds: VehicleSoundIndex? = nil
        var footSoundIssue: String? = nil
        var hud: VehicleSoundIndex? = nil
        var hudIssue:String? = nil
        var originalParticles: VehicleSoundIndex? = nil
        var particleIssue: String? = nil
        var houseImportIssue: String? = nil
        var houseReceipt: Section.InteriorReceipt? = nil
        var barberReceipt: Section.InteriorReceipt? = nil
        var additionalInteriorReceipts: [String: Section.InteriorReceipt]? = nil
        var loadingArtwork: ArtworkRecord? = nil
        var doorMarker: DoorMarkerRecord? = nil
        var lod: NativeISOLODInstallation.Index? = nil
        var lodPacks: [NativeISOLODInstallation.Index]? = nil
    }

    private struct AssemblyPlan: Codable {
        let primary: Manifest
        let neighbors: [Manifest]
        let avatar: Data?
    }

    private struct AssembledPack: Codable {
        let ids: [String]
        let sizes: [Int]
        var fileStamp: NativeRawResourceFileStamp? = nil
    }

    private struct ConvertedBase: Codable {
        let primary: Manifest
        let avatar: Data?
    }

    private struct ResumeSource: Codable {
        let stamp: Section.Stamp
        let sha256: String?

        private enum CodingKeys: String, CodingKey { case sha256 }

        init(stamp: Section.Stamp, sha256: String?) {
            self.stamp = stamp
            self.sha256 = sha256
        }

        init(from decoder: Decoder) throws {
            stamp = try Section.Stamp(from: decoder)
            sha256 = try decoder.container(keyedBy: CodingKeys.self).decodeIfPresent(String.self, forKey: .sha256)
        }

        func encode(to encoder: Encoder) throws {
            try stamp.encode(to: encoder)
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encodeIfPresent(sha256, forKey: .sha256)
        }
    }

    private final class ResumeInput {
        let stamp: Section.Stamp
        private let identify: () throws -> String
        private(set) var sha256: String?

        var identifiedISO: NativeRawResourceStore.IdentifiedISO? {
            guard let sha256, let file = stamp.file else { return nil }
            return .init(stamp: file, sha256: sha256)
        }

        init(stamp: Section.Stamp, verifiedISO:NativeRawResourceStore.IdentifiedISO?=nil, identify: @escaping () throws -> String) {
            self.stamp = stamp
            self.identify = identify
            if let verifiedISO,verifiedISO.stamp==stamp.file,NativeResourceManifest.validDigest(verifiedISO.sha256) {
                sha256=verifiedISO.sha256
            }
        }

        func contentHash() throws -> String {
            if let sha256 { return sha256 }
            let value = try identify()
            sha256 = value
            return value
        }

        func matches(_ saved: ResumeSource) throws -> Bool {
            if let file = stamp.file, saved.stamp.file == file, saved.stamp.sharesLegacyIdentity(with: stamp) { return true }
            if let expected = saved.sha256, saved.stamp.size == stamp.size {
                return try contentHash() == expected
            }
            return saved.sha256 == nil && saved.stamp.file == nil && saved.stamp.sharesLegacyIdentity(with: stamp)
        }
    }

    private struct ConvertedDetailGroup: Codable {
        let path: String
        let pack: NativeISOLODInstallation.Index?
    }

    private struct ConvertedSectorBatch: Codable {
        let manifests: [Manifest]
        let files: [String: NativeRawResourceFileStamp]?

        private enum CodingKeys: String, CodingKey { case manifests, files }

        init(manifests: [Manifest], files: [String: NativeRawResourceFileStamp]) {
            self.manifests = manifests
            self.files = files
        }

        init(from decoder: Decoder) throws {
            if let record = try? decoder.container(keyedBy: CodingKeys.self) {
                manifests = try record.decode([Manifest].self, forKey: .manifests)
                files = try record.decode([String: NativeRawResourceFileStamp].self, forKey: .files)
            } else {
                manifests = try decoder.singleValueContainer().decode([Manifest].self)
                files = nil
            }
        }
    }

    private struct ConvertedProgress {
        let base: ConvertedBase
        let sectorBatches: [ConvertedSectorBatch]
    }

    private struct ConversionCheckpoint {
        let directory: URL
        let lock: Int32
        let source: ResumeSource
        let converted: ConvertedProgress?
    }

    private static let convertedBaseName = "converted-base"
    private static let convertedSectorLimit = 8 * 1024 * 1024
    private static let convertedDetailLimit = 8 * 1024 * 1024
    private static let assemblyPlanName = "converted-world-plan"
    private static let assemblyPlanLimit = 64 * 1024 * 1024
    private struct RoadPathPart: Codable {
        let area: Int
        let bytes: Int
        let sha256: String
        var filename: String { "original-path-\(area).dat" }
    }
    private struct VehicleSoundIndex: Codable {
        static let filename = "original-vehicle-sounds"
        var format: String? = nil
        let bytes: Int
        let sha256: String
        func size() throws -> Int {
            guard (1...NativeOriginalVehicleSFX.maximumBytes).contains(bytes), NativeResourceManifest.validDigest(sha256) else {
                throw fail("Invalid installed vehicle sound index.")
            }
            return bytes
        }
    }
    struct DictionaryOwner { let modelID: Int; let textures: NativeRenderWareTXD.TextureDictionary }

    /// A completed dictionary has one staged owner. Reuse its verified converted bytes.
    private struct StagedDictionaries {
        var owners: [String: Model] = [:]
        private let cache = TextureDictionaryCache()

        mutating func add(_ model: Model, textures: NativeRenderWareTXD.TextureDictionary) {
            owners[model.dictionaryID] = model
            cache.remember(textures, for: model.dictionaryID)
        }

        func textures(for digest: String, in stage: URL, cancellation: NativeISOExtraction.Cancellation) throws -> NativeRenderWareTXD.TextureDictionary? {
            guard let owner = owners[digest] else { return nil }
            return try cache.resolve(digest) {
                do {
                    return try NativeISOModelInstallation.readStagedTextures(at: stage.appendingPathComponent("\(owner.id).model"),
                        modelPath: owner.name.lowercased() + ".dff", texturePath: owner.dictionary.lowercased() + ".txd",
                        modelDigest: owner.modelSHA256, textureDigest: owner.textureSHA256, supplementDigest: owner.textureSupplementSHA256,
                        cancellation: cancellation)
                } catch NativeISOExtraction.Failure.invalid {
                    throw CocoaError(.fileReadCorruptFile)
                }
            }
        }
    }
    private static func fail(_ reason: String) -> NativeISOExtraction.Failure { .invalid(reason) }
    private static func check(_ cancellation: NativeISOExtraction.Cancellation?) throws {
        if cancellation?.isCancelled == true { throw NativeISOExtraction.Failure.cancelled }
    }

    private static let sourceScratchName = "original-extraction"
    private static let exteriorArchiveName = "original-exterior.img"
    private static let exteriorArchiveRecord = "original-exterior-record"

    private static func primaryIndex(_ input: FileHandle, length: Int64) throws -> Data {
        guard try Section.exact(magic.count, from: input) == magic else { throw fail("Install the original PC world before updating its characters.") }
        let prefix = try Section.exact(36, from: input)
        let count = prefix.withUnsafeBytes { Int(UInt32(littleEndian: $0.loadUnaligned(as: UInt32.self))) }
        guard (1...ordinaryHeaderLimit).contains(count), Int64(44 + count) <= length else { throw fail("Invalid original world header size.") }
        let header = try Section.exact(count, from: input)
        guard prefix.dropFirst(4).elementsEqual(SHA256.hash(data: header)) else { throw fail("The installed world index failed verification.") }
        return header
    }

    private static let engineUpdateName = "original-vehicle-sounds-update"
    private static func installedEngineIndex(in root: URL) throws -> VehicleSoundIndex? {
        struct Index: Decodable { let vehicleSounds: VehicleSoundIndex? }
        let file = try openCell(root.appendingPathComponent(Section.receiptName))
        defer { try? file.close() }
        var info = stat()
        guard fstat(file.fileDescriptor, &info) == 0 else { throw fail("Cannot read the installed world.") }
        let header = try primaryIndex(file, length: info.st_size)
        guard var index = try JSONDecoder().decode(Index.self, from: header).vehicleSounds else { return nil }
        let size = try index.size()
        if index.format == nil {
            // Older world receipts predate the explicit sound format field.
            let world = try JSONDecoder().decode(Manifest.self, from: header)
            var offset = try file.offset()
            let end = UInt64(info.st_size)
            func advance(_ count: Int) throws {
                guard count >= 0, offset <= end, UInt64(count) <= end - offset else {
                    throw fail("Invalid installed sound offset.")
                }
                offset += UInt64(count)
            }
            try advance(world.loadingArtwork?.bytes ?? 0)
            for model in world.models {
                try advance(model.dataBytes)
                try advance(model.collisionBytes)
                try advance(model.animation?.bytes ?? 0)
            }
            try advance(world.avatarBytes)
            if let radar = world.radar { try advance(NativeISORadarInstallation.payloadSize(radar)) }
            let start = offset
            try advance(size)
            guard size >= 4 else { throw fail("Incomplete installed sound pack.") }
            try file.seek(toOffset: start)
            index.format = String(decoding: try Section.exact(4, from: file), as: UTF8.self)
        }
        return index
    }

    // The supplement is tied to the authenticated sound record in the world.
    // Both digests and the new pack are published together in one atomic rename.
    private static func savedEngineUpdate(in root: URL, baseHash: String) throws -> Data {
        let file = try openCell(root.appendingPathComponent(engineUpdateName))
        defer { try? file.close() }
        var info = stat()
        guard fstat(file.fileDescriptor, &info) == 0, info.st_size > 64,
              info.st_size <= NativeOriginalVehicleSFX.maximumBytes + 64 else { throw fail("Invalid sound update size.") }
        let header = try Section.exact(64, from: file)
        let expected = header.prefix(32).map { String(format: "%02x", $0) }.joined()
        guard expected == baseHash else { throw fail("Sound update belongs to a different installation.") }
        let payload = try Section.exact(Int(info.st_size)-64, from: file)
        guard header.suffix(32).elementsEqual(SHA256.hash(data: payload)),
              payload.prefix(4) == Data(NativeOriginalVehicleSFX.currentFormat.utf8) else { throw fail("Invalid sound update.") }
        return payload
    }

    static func hasOlderInstalledEngineSounds(in root: URL) -> Bool {
        guard let index = try? installedEngineIndex(in: root), index.format != NativeOriginalVehicleSFX.currentFormat else { return false }
        return (try? savedEngineUpdate(in:root, baseHash:index.sha256)) == nil
    }

    static func updatedEngineSounds(for base: NativeOriginalVehicleSFX.Library?, in root: URL) -> NativeOriginalVehicleSFX.Library? {
        guard let base, base.format != NativeOriginalVehicleSFX.currentFormat else { return nil }
        let hash = base.receiptDigest.map { String(format:"%02x",$0) }.joined()
        guard let payload = try? savedEngineUpdate(in:root, baseHash:hash) else { return nil }
        return try? NativeOriginalVehicleSFX.verifiedUpgrade(payload, for:base)
    }

    static func updateInstalledEngineSounds(from iso: URL, base: NativeOriginalVehicleSFX.Library, in root: URL,
                                           cancellation: NativeISOExtraction.Cancellation, progress: (String)->Void) throws -> NativeOriginalVehicleSFX.Library {
        if base.format == NativeOriginalVehicleSFX.currentFormat { return base }
        if let current = updatedEngineSounds(for:base,in:root) { return current }
        let work = root.appendingPathComponent("staging/engine-sounds-" + UUID().uuidString, isDirectory:true)
        try FileManager.default.createDirectory(at:work, withIntermediateDirectories:true)
        defer { try? FileManager.default.removeItem(at:work) }
        progress("Reading the original sounds from your disc…")
        let payload = try NativeISOExtraction.withCoordinatedRead(of:iso) { source -> Data in
            let disc = try NativeISOExtraction(source:source, cancellation:cancellation)
            let resources: [(String, UInt64)] = [("audio/config/pakfiles.dat",52*256), ("audio/config/banklkup.dat",12*4096), ("audio/sfx/genrl",64*1024*1024)]
            var entries = try resources.map { path, limit -> NativeISOExtraction.Entry in
                let matches = disc.entries.filter { $0.path.lowercased() == path }
                guard matches.count == 1, let entry = matches.first else { throw fail("Missing or ambiguous original sound resource: " + path) }
                guard entry.bytes > 0, entry.bytes <= limit else { throw fail("Invalid original sound resource size: " + path) }
                return entry
            }
            let candidates = disc.entries.filter { NativeOriginalVehicleSFX.PCRouting.isOriginalExecutablePath($0.path) }
            guard candidates.count == 1, let executable = candidates.first, executable.source == .cabinet,
                  (1...UInt64(32 << 20)).contains(executable.bytes) else {
                throw fail("This disc has no unambiguous original PC vehicle audio routing executable.")
            }
            entries.append(executable)
            let extracted = work.appendingPathComponent("source", isDirectory:true)
            try disc.extract(indices:entries.map(\.index), to:extracted)
            try check(cancellation)
            let urls = entries.map { extracted.appendingPathComponent($0.path) }
            return try NativeOriginalVehicleSFX.prepareFleet(packNames:Data(contentsOf:urls[0]),bankLookup:Data(contentsOf:urls[1]),general:urls[2],executable:Data(contentsOf:urls[3]))
        }
        let result = try NativeOriginalVehicleSFX.verifiedUpgrade(payload, for:base)
        let baseHash = base.receiptDigest.map { String(format:"%02x",$0) }.joined()
        var envelope = base.receiptDigest
        envelope.append(contentsOf:SHA256.hash(data:payload))
        envelope.append(payload)
        progress("Saving the verified original sounds…")
        let lock = try lockedDirectory(root, wait:true)
        defer { Darwin.close(lock) }
        try check(cancellation)
        guard try installedEngineIndex(in:root)?.sha256 == baseHash else { throw fail("The installed world changed. Reopen it and retry the sound update.") }
        try envelope.write(to:root.appendingPathComponent(engineUpdateName), options:.atomic)
        return result
    }

    static func hasOlderInstalledCharacterCatalog(in root: URL) -> Bool {
        struct Index: Decodable {
            struct Catalog: Decodable {
                struct Rates: Decodable { let statisticsSHA256: String }
                let sourceRevision: Int?
                let headingRates: Rates?
                let types: NativeISOAvatarInstallation.PedestrianTypes?
            }
            let originalParticles: VehicleSoundIndex?
            struct VehicleText: Decodable { let displayNames: [Int: String]? }
            let vehicleCatalog: VehicleText?
            let schema: Int
            let sectorPacks: [SectorPack]?
            let pedestrianCatalog: Catalog?
            let avatarActivityRevision: Int?
            let weapons: NativeISOWeaponModels.Index?
            let population: NativeOriginalPopulationTables?
        }
        do {
            let file = try openCell(root.appendingPathComponent(Section.receiptName))
            defer { try? file.close() }
            var info = stat()
            guard fstat(file.fileDescriptor, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { return false }
            let value = try JSONDecoder().decode(Index.self, from: primaryIndex(file, length: info.st_size))
            guard value.schema == 4, value.sectorPacks?.isEmpty == false, let catalog = value.pedestrianCatalog else { return false }
            let missingMelee = !NativeISOWeaponModels.requiredModelIDs.isSubset(of: Set(value.weapons?.models.map(\.id) ?? []))
            let needsPickupScan = value.weapons.map { !$0.models.isEmpty && $0.pickupDrawDistances == nil } ?? false
            return needsPickupScan || (value.vehicleCatalog != nil && value.vehicleCatalog?.displayNames?.isEmpty != false) ||
                value.originalParticles == nil || value.avatarActivityRevision != NativeISOAvatarInstallation.currentActivityRevision ||
                value.population?.needsFreeRoamDeclarations != false || missingMelee || value.weapons?.configuration == nil || value.weapons?.unarmedMelee == nil || catalog.sourceRevision == nil ||
                (catalog.sourceRevision == NativeISOAvatarInstallation.PedestrianCatalog.currentRevision && (catalog.headingRates == nil || catalog.types?.femaleActivity == nil))
        } catch { return false }
    }

    /// Replace the character range in the primary world receipt. The installed
    /// sector packs and the previous receipt stay usable throughout conversion.
    static func updateInstalledPedestrians(from iso: URL, store: NativeResourceStore, cancellation: NativeISOExtraction.Cancellation,
                                           progress: (String) -> Void) throws {
        try check(cancellation)
        let root = store.root
        let target = root.appendingPathComponent(Section.receiptName)
        let transaction = root.appendingPathComponent("staging/character-update", isDirectory: true)
        let manager = FileManager.default
        try manager.createDirectory(at: transaction, withIntermediateDirectories: true)
        let lock = try lockedDirectory(transaction, wait: false)
        defer { Darwin.close(lock) }
        let work = transaction.appendingPathComponent("work", isDirectory: true)
        if try exists(work) { try manager.removeItem(at: work) }
        try manager.createDirectory(at: work, withIntermediateDirectories: false)
        defer { try? manager.removeItem(at: work) }
        let input = try openCell(target)
        defer { try? input.close() }
        var before = stat()
        guard fstat(input.fileDescriptor, &before) == 0, before.st_mode & S_IFMT == S_IFREG else { throw fail("Invalid installed original world file.") }
        let original = try primaryIndex(input, length: before.st_size)
        let count = original.count
        let manifest = try JSONDecoder().decode(Manifest.self, from: original)
        guard manifest.schema == 4, manifest.sectorPacks?.isEmpty == false, let previous = manifest.pedestrianCatalog else {
            throw fail("This installation needs a full original ISO import before its character files can be updated.")
        }
        let previousSize = try previous.validatedSize()
        let replaceModels = previous.sourceRevision != NativeISOAvatarInstallation.PedestrianCatalog.currentRevision
        if !replaceModels && previous.headingRates != nil && previous.types?.femaleActivity != nil {
            progress("The installed character catalogue is current.")
            return
        }
        var originalRange: Range<UInt64>?
        if replaceModels {
            progress("Checking the installed character pages…")
            try input.seek(toOffset: UInt64(magic.count))
            let firstPage = try autoreleasepool {
                let region = try read(from: input, length: before.st_size, cancellation: cancellation, pagingGeometry: true, published: true)
                return region.pedestrianPages.values.map(\.offset).min()
            }
            guard let start = firstPage, start >= UInt64(44 + count), start <= UInt64(before.st_size),
                  UInt64(previousSize) <= UInt64(before.st_size) - start else { throw fail("Invalid installed character range.") }
            originalRange = start..<(start + UInt64(previousSize))
        }
        let access = iso.startAccessingSecurityScopedResource()
        defer { if access { iso.stopAccessingSecurityScopedResource() } }
        let stamp = try Section.sourceStamp(iso)
        let catalog: NativeISOAvatarInstallation.PedestrianCatalog
        if replaceModels {
            progress("Reading character models from your original disc…")
            catalog = try NativeISOArchiveModel.withExtractedArchive(from: iso, stagingParent: work, cancellation: cancellation) { archive in
                try NativeISOAvatarInstallation.refreshStagedPedestrians(previous, from: iso, using: archive,
                    in: work, scratch: work, cancellation: cancellation)
            }
        } else {
            progress("Reading pedestrian movement and population settings from your original disc…")
            catalog = try NativeISOAvatarInstallation.addingHeadingRates(to: previous, from: iso, scratch: work, cancellation: cancellation)
        }
        try stamp.validateRead(Section.sourceStamp(iso), "The selected disc changed during the character update")
        guard var index = try JSONSerialization.jsonObject(with: original) as? [String: Any] else { throw fail("Invalid original world index.") }
        index["pedestrianCatalog"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(catalog))
        let header = try JSONSerialization.data(withJSONObject: index, options: [.sortedKeys, .withoutEscapingSlashes])
        guard header.count <= ordinaryHeaderLimit else { throw fail("The updated world index exceeds its size limit.") }

        let candidate = work.appendingPathComponent(Section.receiptName)
        let output = try newReceipt(candidate)
        defer { try? output.close() }
        try writeIndex(header, to: output)
        func copy(_ source: FileHandle, count: UInt64) throws {
            var remaining = count
            while remaining > 0 {
                try check(cancellation)
                let length = Int(min(remaining, 512 * 1024))
                try autoreleasepool { try output.write(contentsOf: Section.exact(length, from: source)) }
                remaining -= UInt64(length)
            }
        }
        progress("Installing characters into the saved world…")
        let body = UInt64(44 + count)
        try input.seek(toOffset: body)
        if let range = originalRange {
            try copy(input, count: range.lowerBound - body)
            let characters = try openCell(work.appendingPathComponent(catalog.stagedFilename))
            defer { try? characters.close() }
            try copy(characters, count: UInt64(try catalog.validatedSize()))
            try input.seek(toOffset: range.upperBound)
        }
        let copiedFrom = originalRange?.upperBound ?? body
        try copy(input, count: UInt64(before.st_size) - copiedFrom)
        try output.synchronize()
        progress("Verifying the updated original world and characters…")
        _ = try readFile(candidate, expectedID: nil, primary: nil, cancellation: cancellation, pagingGeometry: true)
        let publication = try lockedDirectory(root, wait: true)
        defer { Darwin.close(publication) }
        try check(cancellation)
        var current = stat()
        guard lstat(target.path, &current) == 0, current.st_dev == before.st_dev, current.st_ino == before.st_ino,
              current.st_size == before.st_size, current.st_mtimespec.tv_sec == before.st_mtimespec.tv_sec,
              current.st_mtimespec.tv_nsec == before.st_mtimespec.tv_nsec else {
            throw fail("The saved world changed while its characters were being prepared. Reopen the current installation and retry.")
        }
        guard Darwin.rename(candidate.path, target.path) == 0 else { throw posixError() }
    }

    private static func prepareOriginalEffects(from iso: URL, directory: URL,
                                               cancellation: NativeISOExtraction.Cancellation) throws -> NativeOriginalParticleResources.Preparation {
        let scratch = directory.appendingPathComponent("effect-cabinet-" + UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: scratch) }
        return try NativeISOExtraction.withCoordinatedRead(of: iso) { source in
            let reader = try NativeISOExtraction(source: source, cancellation: cancellation)
            guard let entries = try NativeISOVehicleInstallation.originalEffectEntries(in: reader.entries) else {
                return .unavailable(NativeOriginalParticleResources.missingSourcesMessage)
            }
            try reader.extract(indices: entries.map(\.index), to: scratch)
            let files = try entries.map { try Data(contentsOf: scratch.appendingPathComponent($0.path)) }
            try check(cancellation)
            return NativeOriginalParticleResources.prepareOptional(fxp: files[0], particle: files[1], effects: files[2])
        }
    }

    /// Reuse the Files-selected disc to extend the installed stock catalogue.
    /// Existing map packs and previously verified objects remain usable if an update fails.
    static func updateInstalledRetailStock(from iso: URL, store: NativeResourceStore,
                                           cancellation: NativeISOExtraction.Cancellation,
                                           progress: (String) -> Void) throws -> String? {
        let stock = NativeSAMPInstalledAddOn.RetailStock()
        let requested = try stock.requestedIDs()
        guard !requested.isEmpty else { return nil }
        let input = try openCell(store.root.appendingPathComponent(Section.receiptName))
        defer { try? input.close() }
        let saved = try NativeRawResourceFileStamp.read(input.fileDescriptor)
        let manifest = try JSONDecoder().decode(Manifest.self, from: primaryIndex(input, length: saved.size))
        let staging = store.root.appendingPathComponent("staging/retail-stock-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: staging) }
        let access = iso.startAccessingSecurityScopedResource()
        defer { if access { iso.stopAccessingSecurityScopedResource() } }
        let stamp = try Section.sourceStamp(iso)
        let world = try NativeWorldPlacement.importRegion(from: iso, placementPath: path, stagingParent: staging,
                                                           cancellation: cancellation)
        let candidates = requested.sorted().compactMap { world.definitions[$0] }.filter {
            $0.animation == nil && $0.timeOn == nil && $0.timeOff == nil
        }
        guard !candidates.isEmpty else { return "The selected disc has no matching static stock objects for this request." }
        progress("Reading requested original multiplayer objects from your disc…")
        return try NativeISOArchiveModel.withExtractedArchive(from: iso, stagingParent: staging, cancellation: cancellation) { archive in
            let sameSource = try manifest.models.prefix(32).contains { model in
                guard try archive.containsSourceClump(model.name) else { return false }
                return Section.digest(try archive.sourceClump(named: model.name, cancellation: cancellation)) == model.modelSHA256
            }
            guard sameSource else { throw fail("The selected disc does not match the installed original world resources.") }
            let records = try archive.collisionMatches(for: Set(candidates.map { $0.modelName.lowercased() }),
                                                       cancellation: cancellation)
            var installed = 0
            for definition in candidates {
                try check(cancellation)
                let model = definition.modelName.lowercased()
                guard !records.ambiguous.contains(model), let collision = records.records[model] else { continue }
                do {
                    let pair = try archive.sourcePair(modelName: model, textureName: definition.textureName,
                                                      cancellation: cancellation)
                    try stamp.validateRead(Section.sourceStamp(iso), "The selected disc changed while reading original objects.")
                    try stock.install(definition, pair: pair, collision: collision.load(), scratch: staging, cancellation: cancellation)
                    installed += 1
                } catch NativeISOExtraction.Failure.cancelled {
                    throw NativeISOExtraction.Failure.cancelled
                } catch {
                    progress("Original multiplayer object \(definition.modelID) could not be installed. " + error.localizedDescription)
                }
            }
            return installed == requested.count ? nil : "Installed \(installed) of \(requested.count) requested original multiplayer objects."
        }
    }

    /// A focused base-resource upgrade: replace the avatar animation payload
    /// and held-model family, retaining every unrelated world byte and sector.
    static func updateInstalledCombat(from iso: URL, store: NativeResourceStore,
                                      cancellation: NativeISOExtraction.Cancellation,
                                      progress: (String) -> Void) throws {
        try check(cancellation)
        let root = store.root, manager = FileManager.default
        let target = root.appendingPathComponent(Section.receiptName)
        let transaction = root.appendingPathComponent("staging/combat-update", isDirectory: true)
        try manager.createDirectory(at: transaction, withIntermediateDirectories: true)
        let lock = try lockedDirectory(transaction, wait: false)
        defer { Darwin.close(lock) }
        let work = transaction.appendingPathComponent("work-" + UUID().uuidString, isDirectory: true)
        try manager.createDirectory(at: work, withIntermediateDirectories: false)
        defer { try? manager.removeItem(at: work) }
        let input = try openCell(target)
        defer { try? input.close() }
        let before = try NativeRawResourceFileStamp.read(input.fileDescriptor)
        let original = try primaryIndex(input, length: before.size)
        var manifest = try JSONDecoder().decode(Manifest.self, from: original)
        guard manifest.schema == 4, manifest.sectorPacks?.isEmpty == false,
              (1...17 * 1024 * 1024).contains(manifest.avatarBytes), let oldWeapons = manifest.weapons else {
            throw fail("Install the original playable world before updating combat files.")
        }
        let body = UInt64(44 + original.count)
        guard before.size >= 0, body <= UInt64(before.size) else { throw fail("Invalid saved combat resource range.") }
        let limit = UInt64(before.size)
        func advancing(_ start: UInt64, by bytes: Int) throws -> UInt64 {
            guard bytes >= 0, start <= limit, UInt64(bytes) <= limit - start else {
                throw fail("Invalid saved combat resource range.")
            }
            return start + UInt64(bytes)
        }
        var avatarStart = try advancing(body, by: manifest.loadingArtwork?.bytes ?? 0)
        for (_, bytes) in modelSources(in: manifest) { avatarStart = try advancing(avatarStart, by: bytes) }
        let avatarEnd = try advancing(avatarStart, by: manifest.avatarBytes)
        let parts = try supplementalSources(in: manifest)
        guard let part = parts.firstIndex(where: { $0.0 == NativeISOWeaponModels.filename }) else {
            throw fail("Missing saved held-model resource family.")
        }
        var weaponsStart = avatarEnd
        for (_, bytes) in parts.prefix(part) { weaponsStart = try advancing(weaponsStart, by: bytes) }
        let weaponsEnd = try advancing(weaponsStart, by: oldWeapons.size())
        try input.seek(toOffset: avatarStart)
        let oldAvatar = try Section.exact(manifest.avatarBytes, from: input)
        guard Section.digest(oldAvatar) == manifest.avatarSHA256 else { throw fail("Saved character checksum mismatch.") }
        let access = iso.startAccessingSecurityScopedResource()
        defer { if access { iso.stopAccessingSecurityScopedResource() } }
        let sourceStamp = try Section.sourceStamp(iso)
        let needsModels = oldWeapons.configuration == nil || oldWeapons.unarmedMelee == nil ||
            !NativeISOWeaponModels.requiredModelIDs.isSubset(of: Set(oldWeapons.models.map(\.id)))
        let needsAnimations = try !NativeISOAvatarInstallation.hasCurrentActivityAnimations(in: oldAvatar)
        let needsDeclarations = manifest.population?.needsFreeRoamDeclarations != false
        let needsEffects = manifest.originalParticles == nil
        let needsPickupDistances = (oldWeapons.pickupDrawDistances?.count ?? 0) < oldWeapons.models.count
        let needsVehicleNames = manifest.vehicleCatalog != nil && manifest.vehicleCatalog?.displayNames?.isEmpty != false
        let needsActivityMarker = manifest.avatarActivityRevision != NativeISOAvatarInstallation.currentActivityRevision
        guard needsModels || needsAnimations || needsDeclarations || needsActivityMarker || needsEffects || needsVehicleNames || needsPickupDistances else {
            progress("The installed combat resources and free-roam declarations are current.")
            return
        }
        let pickupDistances = needsPickupDistances && !needsModels
            ? try NativeISOWeaponModels.updatingPickupDistances(for: oldWeapons, from: iso, into: work, cancellation: cancellation) : nil
        var vehicleNames: [Int: String]?
        if needsVehicleNames, let catalog = manifest.vehicleCatalog {
            progress("Reading original vehicle names…")
            _ = try catalog.validatedSize()
            let names = try NativeISOVehicleInstallation.updateDisplayNames(matching: catalog.common[0], models: Set(catalog.cars.map(\.modelID)),
                from: iso, in: work, cancellation: cancellation)
            if names.isEmpty {
                progress("No supported English vehicle names were found on the selected disc.")
            } else {
                vehicleNames = names
            }
        }
        var originalEffects: Data?, effectIssue: String?
        if needsEffects {
            progress("Reading original particle definitions and textures…")
            switch try prepareOriginalEffects(from: iso, directory: work, cancellation: cancellation) {
            case .ready(let data): originalEffects = data
            case .unavailable(let issue):
                effectIssue = issue
                progress(issue)
            }
        }
        let effectsChanged = originalEffects != nil || (effectIssue != nil && effectIssue != manifest.particleIssue)
        guard needsModels || needsAnimations || needsDeclarations || needsActivityMarker || vehicleNames != nil || effectsChanged || pickupDistances != nil else {
            return
        }
        var updatedCombat: (Data, NativeISOWeaponModels.Index)?
        var updatedAnimations: Data?
        if needsAnimations && !needsModels {
            progress("Reading original character animations…")
            updatedAnimations = try NativeISOArchiveModel.withSelectedAnimationBlocks(from: iso,
                groups: NativeISOAvatarInstallation.activityGroups, stagingParent: work, cancellation: cancellation) { archive in
                try NativeISOAvatarInstallation.addingActivityAnimations(to: oldAvatar, from: iso,
                    using: archive, scratch: work, cancellation: cancellation)
            }
        } else if needsModels {
            progress("Reading original character animations and combat models…")
            try input.seek(toOffset: weaponsStart)
            let oldPayload = try Section.exact(try oldWeapons.size(), from: input)
            try oldPayload.write(to: work.appendingPathComponent(NativeISOWeaponModels.filename), options: .withoutOverwriting)
            updatedCombat = try NativeISOArchiveModel.withExtractedArchive(from: iso, stagingParent: work,
                cancellation: cancellation) { archive in
                let avatar = try NativeISOAvatarInstallation.addingActivityAnimations(to: oldAvatar, from: iso,
                    using: archive, scratch: work, cancellation: cancellation)
                let weapons = try NativeISOWeaponModels.addingRequiredModels(to: oldWeapons, archive: archive, from: iso,
                    directory: work, cancellation: cancellation)
                return (avatar, weapons)
            }
        }
        if needsDeclarations {
            progress("Reading original pickups and restart points…")
            guard let population = try loadOriginalWorldTables(from: iso, stage: work, cancellation: cancellation, includeRails: false).population else {
                throw fail("The selected disc is missing its original free-roam declarations.")
            }
            manifest.population = try manifest.population?.updatingFreeRoamDeclarations(from: population) ?? population
        }
        try sourceStamp.validateRead(Section.sourceStamp(iso), "The selected disc changed during the combat update")
        guard var document = try JSONSerialization.jsonObject(with: original) as? [String: Any] else { throw fail("Invalid saved world index.") }
        document["avatarActivityRevision"] = NativeISOAvatarInstallation.currentActivityRevision
        if let vehicleNames, var catalog = document["vehicleCatalog"] as? [String: Any] {
            catalog["displayNames"] = Dictionary(uniqueKeysWithValues: vehicleNames.map { (String($0.key), $0.value) })
            document["vehicleCatalog"] = catalog
        }
        if let originalEffects {
            let index = VehicleSoundIndex(bytes: originalEffects.count, sha256: Section.digest(originalEffects))
            document["originalParticles"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(index))
            document.removeValue(forKey: "particleIssue")
        } else if let effectIssue {
            document["particleIssue"] = effectIssue
        }
        let avatar = updatedAnimations ?? updatedCombat?.0
        if let avatar {
            document["avatarBytes"] = avatar.count
            document["avatarSHA256"] = Section.digest(avatar)
        }
        if let weapons = updatedCombat?.1 {
            document["weapons"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(weapons))
        } else if let pickupDistances, var weapons = document["weapons"] as? [String: Any] {
            weapons["pickupDrawDistances"] = Dictionary(uniqueKeysWithValues: pickupDistances.map { (String($0.key), $0.value) })
            document["weapons"] = weapons
        }
        if needsDeclarations, let population = manifest.population {
            document["population"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(population))
        }
        let header = try JSONSerialization.data(withJSONObject: document, options: [.sortedKeys, .withoutEscapingSlashes])
        guard header.count <= ordinaryHeaderLimit else { throw fail("Updated combat index exceeds its size limit.") }
        let candidate = work.appendingPathComponent(Section.receiptName)
        let output = try newReceipt(candidate)
        defer { try? output.close() }
        try writeIndex(header, to: output)
        func copy(_ source: FileHandle, from offset: UInt64, count: UInt64) throws {
            try source.seek(toOffset: offset)
            var remaining = count
            while remaining > 0 {
                try check(cancellation)
                let n = Int(min(remaining, 512 << 10))
                try autoreleasepool { try output.write(contentsOf: Section.exact(n, from: source)) }
                remaining -= UInt64(n)
            }
        }
        progress("Saving updated original gameplay files…")
        if let avatar {
            try copy(input, from: body, count: avatarStart - body)
            try output.write(contentsOf: avatar)
            if let updatedWeapons = updatedCombat?.1 {
                try copy(input, from: avatarEnd, count: weaponsStart - avatarEnd)
                let weapons = try openCell(work.appendingPathComponent(NativeISOWeaponModels.filename))
                defer { try? weapons.close() }
                try copy(weapons, from: 0, count: UInt64(try updatedWeapons.size()))
                try copy(input, from: weaponsEnd, count: limit - weaponsEnd)
            } else {
                try copy(input, from: avatarEnd, count: limit - avatarEnd)
            }
        } else {
            // Pickup and hospital declarations live entirely in the index.
            try copy(input, from: body, count: limit - body)
        }
        // This resource family is last in the supplemental payload. Existing
        // geometry, audio, textures and all sector packs retain their bytes.
        if let originalEffects { try output.write(contentsOf: originalEffects) }
        try output.synchronize()
        progress("Verifying saved combat models, textures, animations and effects…")
        _ = try readFile(candidate, expectedID: nil, primary: nil, cancellation: cancellation, pagingGeometry: true)
        let publication = try lockedDirectory(root, wait: true)
        defer { Darwin.close(publication) }
        try check(cancellation)
        let current = try openCell(target)
        defer { try? current.close() }
        guard try NativeRawResourceFileStamp.read(current.fileDescriptor) == before else {
            throw fail("The saved world changed during its combat update. Reopen it and retry.")
        }
        guard Darwin.rename(candidate.path, target.path) == 0 else { throw posixError() }
    }

    static func install(from iso: URL, store: NativeResourceStore, cancellation: NativeISOExtraction.Cancellation,
                        preparingAvatar: ((NativeISOArchiveModel) throws -> Data?)?, pagingGeometry: Bool = false,
                        completeExterior: Bool = false, loadingArtwork: ((LoadingArtwork) -> Void)? = nil,
                        onIdentifiedISO: ((NativeRawResourceStore.IdentifiedISO) -> Void)? = nil,
                        verifiedISO:NativeRawResourceStore.IdentifiedISO?=nil,
                        progress: @escaping (String) -> Void) throws -> Section.Region {
        try check(cancellation)
        let access = iso.startAccessingSecurityScopedResource(); defer { if access { iso.stopAccessingSecurityScopedResource() } }
        let stamp = try Section.sourceStamp(iso)
        let input = ResumeInput(stamp: stamp,verifiedISO:verifiedISO) {
            progress("Identifying the original ISO for recovery…")
            return try identifyResumeISO(iso, stamp: stamp, cancellation: cancellation)
        }
        if completeExterior, let recovered = try recoverStagedInstallation(in: store, pagingGeometry: pagingGeometry,
            matchingSource: input, cancellation: cancellation, loadingArtwork: loadingArtwork, progress: progress) {
            if let identity = input.identifiedISO { onIdentifiedISO?(identity) }
            return recovered
        }
        let parent = store.root.appendingPathComponent("staging", isDirectory: true)
        let previous = completeExterior ? try openConversionCheckpoint(in: parent, source: input, cancellation: cancellation) : nil
        let stage = previous?.directory ?? parent.appendingPathComponent("world-cell-\(UUID())", isDirectory: true)
        let stageLock: Int32
        if let previous {
            stageLock = previous.lock
        } else {
            try FileManager.default.createDirectory(at: stage, withIntermediateDirectories: false)
            do { stageLock = try lockedDirectory(stage, wait: false) }
            catch { try? FileManager.default.removeItem(at: stage); throw error }
        }
        var readyToResume = previous != nil
        defer {
            if !readyToResume { try? FileManager.default.removeItem(at: stage) }
            Darwin.close(stageLock)
        }
        if let loadingArtwork, let source = previous?.converted?.base.primary.loadingArtwork,
           let artwork = try? source.readStaged(in: stage) { loadingArtwork(artwork) }
        if completeExterior {
            if previous == nil || input.sha256 != nil {
                try writeResumeSource(.init(stamp: stamp, sha256: input.sha256), in: stage)
            }
        }
        // Keep extraction scratch with its locked transaction so app termination
        // and retries cannot accumulate separate unpacked archives.
        let sourceScratch = stage.appendingPathComponent(sourceScratchName, isDirectory: true)
        let manager = FileManager.default
        if try exists(sourceScratch) { try manager.removeItem(at: sourceScratch) }
        try manager.createDirectory(at: sourceScratch, withIntermediateDirectories: false)
        defer { try? manager.removeItem(at: sourceScratch) }
        progress("Reading the original exterior definitions and placements…")
        let world = try NativeWorldPlacement.importRegion(from: iso, placementPath: path,
            additionalText: [adjacentPath, centralPath], placementDirectories: NativeWorldPlacement.exteriorDirectories,
            roadPathAreas: worldRoadAreas, includeWaterDictionary: true, includeCullZones: true,
            stagingParent: sourceScratch, cancellation: cancellation)
        let areas = try world.roadPathData.map { try NativeOriginalPathArea(data: $0.value, expectedArea: UInt16($0.key)) }
        let corridor = try plannedCoverage(graph: .init(areas: areas), includeAirport: true, includeWaterfront: true,
                                           includeRunway: true, includeAirfield: true, includeCountryside: true, includeRunwayMidfield: true,
                                           includeSanFierro: true, includeLasVenturas: true)
        let groups = try PlacementGroups(([path] + Array(world.adjacentText.keys)).sorted())
        let (primary, neighbors, avatar) = try withOriginalExteriorArchive(from: iso, source: stamp, scratch: sourceScratch,
            checkpoint: completeExterior ? stage : nil, cancellation: cancellation, progress: progress) { archive in
            let catalog = try sourcePlacements(in: world, groups: groups, archive: archive, cancellation: cancellation)
            guard catalog.rows.contains(where: { member, rows in
                member == "lae_stream4.ipl" && rows.indices.contains(160) && rows[160].modelID == 5391 && rows[160].position == eastRoad.center
            }) else { throw fail("The adjacent road differs from this supported exterior layout.") }
            guard catalog.rows.contains(where: { member, rows in
                member == centralFloor.sourcePath && rows.indices.contains(centralFloor.originalSlot) &&
                    rows[centralFloor.originalSlot].modelID == 4103
            }), world.definitions[4103]?.modelName.lowercased() == "staples_lan" else {
                throw fail("The Los Santos arrival floor differs from this supported exterior layout.")
            }
            for road in easternRoads {
                guard catalog.rows.contains(where: { member, rows in
                    member == road.source.sourcePath && rows.indices.contains(road.source.originalSlot) &&
                        rows[road.source.originalSlot].modelID == road.modelID &&
                        rows[road.source.originalSlot].position == road.cell.center
                }) else { throw fail("Original eastern road \(road.modelID) differs from the supported exterior layout.") }
            }
            if completeExterior { readyToResume = true }
            if completeExterior, previous?.source.sha256 == nil {
                let digest = try input.contentHash()
                try writeResumeSource(.init(stamp: stamp, sha256: digest), in: stage)
            }
            let tilePlacements = completeExterior ? try exteriorPlacements(in: catalog, cancellation: cancellation) : [:]
            let tileOrder = tilePlacements.keys.sorted()
            let coverage = corridor + tileOrder.map(\.cell)
            // These exterior placements use resources from the original interior IMG.
            let sharedProps = ["cj_sweetie_tray_1": "rc_shop_figure", "gym_bench1": "genintint_gym",
                               "gym_bike": "genintint_gym", "gym_mat1": "genintint_gym", "gym_mat02": "genintint_gym"]
            var sharedDictionaries = StagedDictionaries()
            var dictionaryHashesByName: [String: String] = [:]
            var resumingConversion = false
            var resumed = previous?.converted
            var restoredSectors: [Manifest] = []
            var reusable: [Int: Model] = [:]
            if let checkpoint = resumed {
                do {
                    guard checkpoint.base.primary.exteriorTiles == tileOrder,
                          checkpoint.base.primary.placementGroups == groups.paths else {
                        throw fail("The saved conversion does not match the original sector plan.")
                    }
                    let restored = try restoreConvertedSectors(checkpoint, in: stage, coverage: coverage, cancellation: cancellation)
                    restoredSectors = restored.sectors
                    reusable = restored.models
                    for model in reusable.values {
                        if sharedProps[model.name.lowercased()] == nil || model.collisionCollection != "props2.col" {
                            dictionaryHashesByName[model.dictionary.lowercased()] = model.dictionaryID
                        }
                        if model.textureOwner == model.id { sharedDictionaries.owners[model.dictionaryID] = model }
                    }
                    resumingConversion = true
                    progress("Resuming from \(restoredSectors.count + 1) converted original world sectors…")
                } catch NativeISOExtraction.Failure.invalid {
                    try resetConversionStage(stage)
                    resumed = nil
                }
            }
            try check(cancellation)
            let canResumeDetail = resumed != nil && restoredSectors.count == coverage.count - 1
            var collision: (records: [String: NativeISOArchiveModel.CollisionRecord], ambiguous: Set<String>) = ([:], [])
            var neighborhoods: [([Candidate], [Section.Omission])] = []
            var interiors: NativeISOArchiveModel?
            var interiorArchiveIssue: String?
            var sharedModelArchives: [String: NativeISOArchiveModel] = [:]
            if !canResumeDetail {
                let tileModels = Set(tilePlacements.values.flatMap { $0.compactMap { $0.instance.modelName?.lowercased() } })
                var occurrences: [String: [Instance]] = [:]
                for (_, rows) in catalog.rows {
                    for row in rows where row.isVisibleInExterior {
                        if let name = row.modelName?.lowercased() { occurrences[name, default: []].append(row) }
                    }
                }
                progress("Indexing original collision bounds for the surrounding neighborhoods…")
                func overlapsExterior(_ name: String, _ record: Data) throws -> Bool {
                    if tileModels.contains(name) { return true }
                    guard let rows = occurrences[name] else { return false }
                    let bound = try NativeWorldFootprint.bounds(record)
                    return try rows.contains { row in
                        let transform = try row.worldTransform()
                        return corridor.contains { area in
                            contains(position: row.position, cell: area) || NativeWorldFootprint.overlaps(bounds: bound, transform: transform, cell: area)
                        }
                    }
                }
                collision = try archive.collisionMatches(for: Set(occurrences.keys), cancellation: cancellation, include: overlapsExterior)
                let missingProps = Set(sharedProps.keys).intersection(occurrences.keys)
                    .subtracting(collision.records.keys).subtracting(collision.ambiguous)
                if completeExterior {
                    do {
                        progress("Extracting the original interior archive…")
                        interiors = try NativeISOArchiveModel.extractArchive(from: iso, image: .interiors,
                            into: sourceScratch.appendingPathComponent("interiors", isDirectory: true), cancellation: cancellation)
                    } catch NativeISOExtraction.Failure.cancelled { throw NativeISOExtraction.Failure.cancelled }
                    catch { interiorArchiveIssue = String(error.localizedDescription.prefix(200)) }
                }
                if !missingProps.isEmpty, let interiors {
                    do {
                        let shared = try interiors.collisionMatches(for: missingProps, cancellation: cancellation, include: overlapsExterior)
                        for (name, record) in shared.records where record.collection == "props2.col" {
                            guard let dictionary = sharedProps[name], try interiors.containsSourcePair(modelName: name, textureName: dictionary),
                                  occurrences[name]?.allSatisfy({ world.definitions[$0.modelID]?.textureName.lowercased() == dictionary }) == true else { continue }
                            collision.records[name] = record
                            sharedModelArchives[name] = interiors
                        }
                    } catch NativeISOExtraction.Failure.cancelled { throw NativeISOExtraction.Failure.cancelled }
                    catch {
                        progress("The original shared prop collisions could not be indexed. " + error.localizedDescription)
                    }
                }
                let bounds = try collision.records.mapValues { try NativeWorldFootprint.bounds($0.header, recordByteCount: $0.byteCount) }
                neighborhoods = try coverage.enumerated().map { index, area -> ([Candidate], [Section.Omission]) in
                    var skipped: [Section.Omission] = []
                    if index >= corridor.count {
                        let tile = tileOrder[index - corridor.count]
                        guard let rows = tilePlacements[tile] else { throw fail("Missing original world sector.") }
                        return try candidates(in: world, owned: rows, cell: area, cancellation: cancellation)
                    }
                    var decoded: [String: NativeRenderWareCollision.Model] = [:]
                    let near = try candidates(in: world, catalog: catalog, groups: groups, cell: area, expanding: index >= supportedCells.count,
                        records: collision.records, bounds: bounds, decoded: &decoded, cancellation: cancellation, omissions: &skipped)
                    for candidate in near.dropFirst(maxPlacements) {
                        skipped.append(.init(source: candidate.source, modelID: candidate.instance.modelID, reason: "Placement count budget"))
                    }
                    return (Array(near.prefix(maxPlacements)), skipped)
                }
            }
            func prepare(_ index: Int, area: Section.Cell, reusable: [Int: Model], avatar: Data?) throws -> Manifest {
                guard neighborhoods.indices.contains(index) else { throw fail("Missing original sector conversion inputs.") }
                let (candidates, initialOmissions) = neighborhoods[index]
                var omissions = initialOmissions
                let sharedIDs = Set(candidates.map { $0.instance.modelID }).intersection(reusable.keys)
                let fresh = candidates.filter { !sharedIDs.contains($0.instance.modelID) }
                let phase = resumingConversion ? "Resuming" : "Installing"
                let status = "\(phase) world sector \(index + 1) of \(coverage.count)"
                progress(status)
                let staged = try stageModels(fresh, archive: archive, sharedModelArchives: sharedModelArchives, collision: collision, stage: stage,
                                             owners: &sharedDictionaries, dictionaryHashesByName: &dictionaryHashesByName,
                                             cancellation: cancellation) { detail in
                    progress(status + "\n" + detail)
                }
                var placements: [Placement] = []
                for candidate in candidates {
                    let row = candidate.instance, id = row.modelID
                    if let reason = staged.refused[id] { omissions.append(.init(source: candidate.source, modelID: id, reason: reason)); continue }
                    placements.append(.init(source: candidate.source, id: id, position: row.position, rotation: row.rotation, interior: row.interiorFlags, lod: row.lodIndex))
                }
                let expanding = index >= supportedCells.count
                if index >= corridor.count {
                    guard !candidates.isEmpty || !omissions.isEmpty else { throw fail("An assigned original world sector has no source placements.") }
                } else if expanding {
                    let supporting = candidates.filter(\.supportsRoadNode)
                    guard supporting.contains(where: { staged.refused[$0.instance.modelID] == nil }) else {
                        let reasons = supporting.prefix(4).compactMap { candidate in
                            staged.refused[candidate.instance.modelID].map { candidate.definition.modelName + " · " + $0 }
                        }
                        let detail = reasons.isEmpty ? "" : " " + reasons.joined(separator: " | ")
                        throw fail("Original cross-district road lacks installed floor at \(area.center)." + detail)
                    }
                } else if area == centralArrival {
                    guard placements.contains(where: { $0.source == centralFloor && $0.id == 4103 }) else {
                        let reason = staged.refused[4103] ?? "missing original placement"
                        throw fail("Cannot install the original Los Santos arrival floor: " + reason)
                    }
                } else if let road = easternRoads.first(where: { $0.cell == area }) {
                    guard placements.contains(where: { $0.source == road.source && $0.id == road.modelID }) else {
                        let reason = staged.refused[road.modelID] ?? "missing original placement"
                        throw fail("Cannot install original eastern road \(road.modelID): " + reason)
                    }
                } else {
                    guard placements.contains(where: { $0.source.sourcePath == path }),
                          placements.contains(where: { $0.source.sourcePath != path }) else {
                        throw fail("No complete original text and streamed neighborhood could be installed.")
                    }
                }
                var manifest = Manifest(schema: 4, placementPath: path, cell: area, models: staged.accepted, placements: placements,
                                        omissions: omissions, avatarBytes: avatar?.count ?? 0, avatarSHA256: avatar.map(Section.digest),
                                        waterData: index == 0 ? world.waterData : nil, timecycleData: index == 0 ? world.timecycleData : nil)
                manifest.originalSourceID = try input.contentHash()
                if index > 0 { manifest.sharedModels = Dictionary(uniqueKeysWithValues: sharedIDs.map { ($0, reusable[$0]!.sourceID) }) }
                manifest.parkedGenerators = catalog.cars.filter {
                    groups.accepts($0.source.sourcePath, in: area, expanding: expanding) && contains(position: $0.car.position, cell: area)
                }
                return manifest
            }
            func prepareConvertedBase() throws -> ConvertedBase {
                try check(cancellation)
                progress("Reading the original loading artwork…")
                let artwork = try stageLoadingArtwork(from: iso, into: stage, cancellation: cancellation, report: loadingArtwork)
                let avatar = try preparingAvatar?(archive)
                guard (avatar?.count ?? 0) <= 17 * 1024 * 1024 else { throw fail("Avatar exceeds the section budget.") }
                var primary = try prepare(0, area: cell, reusable: [:], avatar: avatar)
                if let avatar, try NativeISOAvatarInstallation.hasCurrentActivityAnimations(in: avatar) {
                    primary.avatarActivityRevision = NativeISOAvatarInstallation.currentActivityRevision
                }
                primary.placementGroups = groups.paths
                primary.airportRoad = true
                primary.waterfrontRoad = true
                primary.airportRunway = true
                primary.airportAirfield = true
                primary.countrysideRoad = true
                primary.airportRunwayMidfield = true
                primary.sanFierroRoad = true
                primary.lasVenturasRoad = true
                primary.exteriorTiles = tileOrder.isEmpty ? nil : tileOrder
                if let data = world.waterDictionary, world.waterData != nil {
                    let source = try NativeRenderWareTXD.decode(data)
                    guard let mip = source.textures.first(where: { $0.lookupName == "waterclear256" })?.mipLevels.first,
                          let rgba = mip.rgba8 else { throw fail("The selected disc lacks an original water surface texture.") }
                    let surface = NativeWorldWater.SurfaceTexture(sourceSHA256: Section.digest(data), width: mip.width, height: mip.height, rgba8: rgba)
                    guard surface.hasValidLayout else { throw fail("Invalid original water surface texture dimensions.") }
                    primary.waterSurfaceTexture = surface
                }
                if !world.roadPathData.isEmpty {
                    primary.roadPaths = try world.roadPathData.sorted(by: { $0.key < $1.key }).map { area, data in
                        try check(cancellation)
                        _ = try NativeOriginalPathArea(data: data, expectedArea: UInt16(area))
                        let part = RoadPathPart(area: area, bytes: data.count, sha256: Section.digest(data))
                        try data.write(to: stage.appendingPathComponent(part.filename), options: .withoutOverwriting)
                        return part
                    }
                }
                if completeExterior {
                    progress("Reading the original population and railway data…")
                    let tables = try loadOriginalWorldTables(from: iso, stage: sourceScratch, cancellation: cancellation)
                    primary.population = tables.population
                    primary.originalTrainTracks = tables.rails
                }
                progress("Preparing original vehicles and their shared textures…")
                var sounds: VehicleSoundIndex?, soundIssue: String?, feet: VehicleSoundIndex?, footIssue: String?
                var hud:VehicleSoundIndex?,hudIssue:String?
                var particles: VehicleSoundIndex?, particleIssue: String? = NativeOriginalParticleResources.missingSourcesMessage
                primary.vehicleCatalog = try NativeISOVehicleInstallation.stageCatalog(from: iso, archive: archive, into: stage, cancellation: cancellation, preparingHUD: { table,fonts,atlas in
                    try check(cancellation)
                    let bytes:Data
                    do {bytes=try NativeOriginalGameplayHUD.prepare(fontData:table,fonts:fonts,hud:atlas)}
                    catch {hudIssue="Unsupported original font metrics or HUD texture dictionary";return}
                    let index=VehicleSoundIndex(bytes:bytes.count,sha256:Section.digest(bytes))
                    _ = try index.size()
                    try bytes.write(to:stage.appendingPathComponent(NativeOriginalGameplayHUD.filename),options:.withoutOverwriting)
                    hud=index
                }, preparingEffects: { fxp, particle, effects in
                    try check(cancellation)
                    switch NativeOriginalParticleResources.prepareOptional(fxp: fxp, particle: particle, effects: effects) {
                    case .ready(let bytes):
                        let index = VehicleSoundIndex(bytes: bytes.count, sha256: Section.digest(bytes))
                        _ = try index.size()
                        try bytes.write(to: stage.appendingPathComponent(NativeOriginalParticleResources.filename), options: .withoutOverwriting)
                        particles = index; particleIssue = nil
                    case .unavailable(let issue):
                        particleIssue = issue
                    }
                }, preparingFootsteps: { names,lookup,bank,general,surfaceAudio,surfaceInfo in
                    try check(cancellation)
                    let bytes: Data
                    do { bytes=try NativeOriginalFootSFX.prepare(packNames:names,bankLookup:lookup,feet:bank,general:general,surfaceAudio:surfaceAudio,surfaceInfo:surfaceInfo) }
                    catch let issue as NativeOriginalFootSFX.Failure {footIssue=String(issue.reason.prefix(180));return}
                    let index=VehicleSoundIndex(bytes:bytes.count,sha256:Section.digest(bytes))
                    _ = try index.size()
                    try bytes.write(to:stage.appendingPathComponent("original-foot-sounds"),options:.withoutOverwriting)
                    feet=index
                }) { names, lookup, general, executable in
                    try check(cancellation)
                    let bytes: Data
                    do {
                        if let executable {
                            do { bytes = try NativeOriginalVehicleSFX.prepareFleet(packNames: names, bankLookup: lookup, general: general, executable: Data(contentsOf: executable)) }
                            catch let issue as NativeOriginalVehicleSFX.Failure {
                                soundIssue = "Limited original vehicle sounds: " + String(issue.reason.prefix(140))
                                bytes = try NativeOriginalVehicleSFX.prepare(packNames: names, bankLookup: lookup, general: general)
                            }
                        } else {
                            soundIssue = "Limited original vehicle sounds: no compatible PC audio routing executable on this disc."
                            bytes = try NativeOriginalVehicleSFX.prepare(packNames: names, bankLookup: lookup, general: general)
                        }
                    }
                    catch let issue as NativeOriginalVehicleSFX.Failure {
                        soundIssue = String(issue.reason.prefix(180))
                        return
                    }
                    let index = VehicleSoundIndex(format: String(decoding: bytes.prefix(4), as: UTF8.self), bytes: bytes.count, sha256: Section.digest(bytes))
                    _ = try index.size()
                    try bytes.write(to: stage.appendingPathComponent(VehicleSoundIndex.filename), options: .withoutOverwriting)
                    sounds = index
                }
                primary.vehicleSounds = sounds
                primary.vehicleSoundIssue = soundIssue
                primary.footSounds=feet
                primary.footSoundIssue=footIssue
                primary.hud=hud;primary.hudIssue=hudIssue
                primary.originalParticles = particles; primary.particleIssue = particleIssue
                primary.loadingArtwork = artwork
                progress("Converting original held weapon models and textures…")
                primary.weapons = try NativeISOWeaponModels.stage(archive: archive, from: iso, into: stage, cancellation: cancellation)
                progress("Converting the original radar map…")
                primary.radar = try NativeISORadarInstallation.stage(archive: archive, directory: stage, cancellation: cancellation)
                if completeExterior, avatar != nil {
                    progress("Preparing original pedestrian models and textures…")
                    primary.pedestrianCatalog = try NativeISOAvatarInstallation.stagePedestrians(from: iso, using: archive, into: stage,
                                                                                                 cancellation: cancellation)
                    primary.houseImportIssue = interiorArchiveIssue
                    do {
                        if let interiors {
                            let rooms = Section.OriginalInterior.supported
                            let firstIPL = Section.OriginalInterior.house.insideText
                            // Read the original IDE and ENEX tables together when possible.
                            // A problematic room does not prevent separate imports of the others.
                            let roomPlacements = try? NativeWorldPlacement.importRegion(from: iso, placementPath: firstIPL,
                                placementDirectories: NativeWorldPlacement.exteriorDirectories + [NativeWorldPlacement.interiorDirectory],
                                includeEntryExits: true, stagingParent: sourceScratch, cancellation: cancellation)
                            try check(cancellation)
                            func install(_ original: Section.OriginalInterior) throws -> Section.InteriorReceipt {
                                _ = try Section.installOriginalInterior(from: iso, store: store, cancellation: cancellation,
                                    exteriorArchive: archive, publicationDirectory: stage, original: original,
                                    interiorArchive: interiors, placements: roomPlacements, progress: progress)
                                return try Section.InteriorReceipt.measure(at: stage.appendingPathComponent(original.filename),
                                                                       cancellation: cancellation)
                            }
                            var additional: [String: Section.InteriorReceipt] = [:]
                            for original in rooms {
                                progress("Converting the original \(original.name)…")
                                let result = Result { try install(original) }
                                try check(cancellation)
                                switch result {
                                case .success(let receipt):
                                    switch original.id {
                                    case Section.OriginalInterior.house.id: primary.houseReceipt = receipt
                                    case Section.OriginalInterior.barber.id: primary.barberReceipt = receipt
                                    default: additional[original.id] = receipt
                                    }
                                case .failure(let error):
                                    if original.id == Section.OriginalInterior.house.id {
                                        primary.houseImportIssue = String(error.localizedDescription.prefix(200))
                                    }
                                    progress("The original \(original.name) could not be installed. " + error.localizedDescription)
                                }
                            }
                            if !additional.isEmpty { primary.additionalInteriorReceipts = additional }
                            if primary.houseReceipt != nil || primary.barberReceipt != nil || !additional.isEmpty {
                                do { primary.doorMarker = try stageDoorMarker(archive, stage: stage, cancellation: cancellation) }
                                catch NativeISOExtraction.Failure.cancelled { throw NativeISOExtraction.Failure.cancelled }
                                catch { progress("The original doorway marker could not be prepared. " + error.localizedDescription) }
                            }
                        }
                    } catch NativeISOExtraction.Failure.cancelled { throw NativeISOExtraction.Failure.cancelled }
                    catch {
                        try check(cancellation)
                        primary.houseImportIssue = String(error.localizedDescription.prefix(200))
                    }
                }
                return ConvertedBase(primary: primary, avatar: avatar)
            }
            let base: ConvertedBase
            if let resumed {
                let upgraded = try addingSupportedInteriors(to: resumed.base, from: iso, archive: archive,
                    interiorArchive: interiors, stage: stage, scratch: sourceScratch, store: store,
                    cancellation: cancellation, progress: progress)
                var primary = upgraded.primary
                if let old = primary.pedestrianCatalog, old.sourceRevision == nil || old.headingRates == nil || old.types?.femaleActivity == nil {
                    let refreshed: NativeISOAvatarInstallation.PedestrianCatalog
                    if old.sourceRevision == nil {
                        progress("Updating original character models in the saved installation…")
                        refreshed = try NativeISOAvatarInstallation.refreshStagedPedestrians(old, from: iso,
                            using: archive, in: stage, scratch: sourceScratch, cancellation: cancellation)
                    } else {
                        refreshed = try NativeISOAvatarInstallation.addingHeadingRates(to: old, from: iso,
                            scratch: sourceScratch, required: false, cancellation: cancellation)
                    }
                    primary.pedestrianCatalog = refreshed
                    let updated = ConvertedBase(primary: primary, avatar: resumed.base.avatar)
                    try check(cancellation)
                    try saveAssemblyRecord(updated, to: stage.appendingPathComponent(convertedBaseName), limit: assemblyPlanLimit)
                    if old.stagedFilename != refreshed.stagedFilename { try removeOwnedFile(stage.appendingPathComponent(old.stagedFilename)) }
                    base = updated
                } else {
                    base = upgraded
                }
            } else {
                base = try autoreleasepool { try prepareConvertedBase() }
                reusable = Dictionary(uniqueKeysWithValues: base.primary.models.map { ($0.id, $0) })
                if completeExterior {
                    try saveAssemblyRecord(base, to: stage.appendingPathComponent(convertedBaseName), limit: assemblyPlanLimit)
                    readyToResume = true
                }
            }
            var primary = base.primary
            primary.cullZones = world.cullZones
            var avatar = base.avatar
            if resumed != nil, let previous = avatar {
                progress("Checking saved original character animations and combat models…")
                avatar = try NativeISOAvatarInstallation.addingActivityAnimations(to: previous, from: iso, using: archive,
                    scratch: sourceScratch, cancellation: cancellation)
                primary.avatarBytes = avatar?.count ?? 0
                primary.avatarSHA256 = avatar.map(Section.digest)
                primary.avatarActivityRevision = NativeISOAvatarInstallation.currentActivityRevision
                if let weapons = primary.weapons {
                    primary.weapons = try NativeISOWeaponModels.addingRequiredModels(to: weapons, archive: archive, from: iso,
                        directory: stage, cancellation: cancellation)
                }
                if completeExterior {
                    try saveAssemblyRecord(ConvertedBase(primary: primary, avatar: avatar),
                        to: stage.appendingPathComponent(convertedBaseName), limit: assemblyPlanLimit)
                }
            }
            if completeExterior, primary.timecycleData != nil, primary.originalWeather?.hasWindDirection != true {
                do {
                    primary.originalWeather = try readOriginalWeather(from: iso, stage: sourceScratch, cancellation: cancellation)
                } catch {
                    try check(cancellation)
                    progress("Original regional weather could not be read. " + error.localizedDescription)
                }
            }
            var remaining = restoredSectors
            for lower in stride(from: 1 + remaining.count, to: coverage.count, by: sectorsPerPack) {
                let upper = min(lower + sectorsPerPack, coverage.count)
                for index in lower..<upper {
                    let part = try autoreleasepool {
                        try prepare(index, area: coverage[index], reusable: reusable, avatar: nil)
                    }
                    for model in part.models { reusable[model.id] = model }
                    remaining.append(part)
                }
                if completeExterior {
                    try saveConvertedSectorBatch(Array(remaining.suffix(upper - lower)), group: (lower - 1) / sectorsPerPack,
                                                 stage: stage, cancellation: cancellation)
                }
            }
            if completeExterior, primary.waterData != nil {
                let boatIDs = offshoreBoatModels(from: primary.vehicleCatalog)
                // Edge cells can extend into the sea. Add only anchors absent
                // from every sector, including sectors from a resumed import.
                var retained = Set((primary.parkedGenerators ?? []).map(\.source))
                for sector in remaining { retained.formUnion((sector.parkedGenerators ?? []).map(\.source)) }
                let boats = catalog.cars.filter { isOffshoreBoat($0.car, models: boatIDs) && !retained.contains($0.source) }
                primary.offshoreBoatGenerators = boats.isEmpty ? nil : boats
            }
            if !remaining.isEmpty {
                let sections = [primary] + remaining
                let retained = Set(sections.flatMap { $0.placements.map(\.source) })
                let nearbyParents = Set(sections.flatMap { $0.omissions.filter { $0.reason.hasPrefix("LOD proxy") }.map(\.source) })
                let standaloneCandidates = Set(sections.flatMap { section in
                    section.omissions.filter { $0.reason == "Missing or ambiguous exact original collision" }.map(\.source)
                })
                let nearDictionaries = reusable.mapValues(\.dictionaryID)
                let sourceRows = Dictionary(grouping: catalog.rows) { groups.group(of: $0.0) }
                var packs: [NativeISOLODInstallation.Index] = []
                var mayResumeDetail = canResumeDetail
                var recoveredDetailGroups = 0
                for (index, path) in groups.paths.enumerated() {
                    try check(cancellation)
                    let record = convertedDetailURL(index, stage: stage)
                    let name = lodPackName(packs.count)
                    let payload = stage.appendingPathComponent(name)
                    if mayResumeDetail {
                        if let saved = try restoredDetail(from: record, payload: payload, path: path, cancellation: cancellation) {
                            if let pack = saved.pack { packs.append(pack) }
                            recoveredDetailGroups += 1
                            progress("Recovered distant geometry for map group \(index + 1) of \(groups.paths.count)…")
                            continue
                        }
                        for later in index..<groups.paths.count {
                            try removeOwnedFile(convertedDetailURL(later, stage: stage))
                        }
                        mayResumeDetail = false
                    }
                    guard let rows = sourceRows[path] else {
                        if completeExterior {
                            try saveAssemblyRecord(ConvertedDetailGroup(path: path, pack: nil), to: record, limit: convertedDetailLimit)
                        }
                        continue
                    }
                    try removeOwnedFile(payload)
                    let phase = recoveredDetailGroups > 0 ? "Resuming" : "Installing"
                    progress("\(phase) distant geometry for map group \(index + 1) of \(groups.paths.count)…")
                    let pack = try autoreleasepool {
                        try NativeISOLODInstallation.stage(rows: rows, definitions: world.definitions, accepted: retained,
                            nearbyParents: nearbyParents, standaloneCandidates: standaloneCandidates, archive: archive, originalTextures: {
                                try sharedDictionaries.textures(for: $0, in: stage, cancellation: cancellation)
                            }, nearDictionaries: nearDictionaries, directory: stage, filename: name, cancellation: cancellation)
                    }
                    if completeExterior {
                        try saveAssemblyRecord(ConvertedDetailGroup(path: path, pack: pack), to: record, limit: convertedDetailLimit)
                    }
                    if let pack { packs.append(pack) }
                }
                if !packs.isEmpty { remaining[remaining.count - 1].lodPacks = packs }
            }
            return (primary, remaining, avatar)
        }
        try stamp.validateRead(Section.sourceStamp(iso), "The selected ISO changed during map installation")
        let plan = AssemblyPlan(primary: primary, neighbors: neighbors, avatar: avatar)
        if completeExterior {
            progress("Saving the converted world for installation…")
            try saveAssemblyRecord(plan, to: stage.appendingPathComponent(assemblyPlanName), limit: assemblyPlanLimit)
            readyToResume = true
            try removeOwnedFile(stage.appendingPathComponent(convertedBaseName))
            let groups = (neighbors.count + sectorsPerPack - 1) / sectorsPerPack
            for group in 0..<groups { try removeOwnedFile(convertedSectorsURL(group, stage: stage)) }
            for index in (primary.placementGroups ?? []).indices { try removeOwnedFile(convertedDetailURL(index, stage: stage)) }
        }
        try check(cancellation)
        try assemble(plan, in: stage, completeExterior: completeExterior, cancellation: cancellation, progress: progress)
        progress(completeExterior ? "Verifying original world sectors and their shared resources…"
                                  : "Verifying original street sections and their shared resources…")
        guard let restored = try verifyAndPublish(stage: stage, root: store.root, onlyIfEmpty: false, cancellation: cancellation,
            pagingGeometry: pagingGeometry, progress: progress) else {
            throw fail("The original street installation did not finish.")
        }
        readyToResume = false
        if let identity = input.identifiedISO { onIdentifiedISO?(identity) }
        return restored
    }

    private static func assemble(_ plan: AssemblyPlan, in stage: URL, completeExterior: Bool,
                                 cancellation: NativeISOExtraction.Cancellation, progress: (String) -> Void) throws {
        var linked = plan.primary
        let ids: [String]
        if completeExterior {
            try discardStagedExteriorArchive(in: stage)
            let packed = try writeSectorPacks(plan.neighbors, stage: stage, cancellation: cancellation, progress: progress)
            ids = packed.ids
            linked.sectorPacks = packed.packs
        } else {
            ids = try plan.neighbors.enumerated().map { index, manifest in
                let file = stage.appendingPathComponent("cell-\(index + 1)")
                return try write(manifest, avatar: nil, stage: stage, target: file, cancellation: cancellation)
            }
        }
        linked.adjacentReceiptID = ids.first
        linked.additionalReceiptIDs = Array(ids.dropFirst())
        let staged = stage.appendingPathComponent(Section.receiptName)
        if completeExterior {
            let temporary = stage.appendingPathComponent("assembling-primary")
            try removeOwnedFile(temporary)
            _ = try write(linked, avatar: plan.avatar, stage: stage, target: temporary, cancellation: cancellation)
            guard Darwin.rename(temporary.path, staged.path) == 0 else { throw posixError() }
            // The saved root can now use the normal verification recovery.
            try removeOwnedFile(stage.appendingPathComponent(assemblyPlanName))
            try releaseSources(of: [linked], in: stage, cancellation: cancellation)
        } else {
            _ = try write(linked, avatar: plan.avatar, stage: stage, target: staged, cancellation: cancellation)
        }
    }

    private static func lockedDirectory(_ url: URL, wait: Bool) throws -> Int32 {
        let fd = Darwin.open(url.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { throw posixError() }
        while flock(fd, wait ? LOCK_EX : LOCK_EX | LOCK_NB) != 0 {
            if errno == EINTR { continue }
            let issue = posixError()
            Darwin.close(fd)
            throw issue
        }
        return fd
    }

    private static func exists(_ url: URL) throws -> Bool {
        var info = stat()
        if lstat(url.path, &info) == 0 { return true }
        if errno == ENOENT { return false }
        throw posixError()
    }

    private static func removeOwnedFile(_ url: URL) throws {
        if Darwin.unlink(url.path) != 0, errno != ENOENT { throw posixError() }
    }

    private static func saveAssemblyRecord<T: Encodable>(_ value: T, to url: URL, limit: Int) throws {
        let payload = try JSONEncoder().encode(value)
        guard payload.count <= limit else { throw fail("The saved world assembly plan exceeds its size limit.") }
        let temporary = url.appendingPathExtension("writing")
        try removeOwnedFile(temporary)
        let file = try newReceipt(temporary)
        defer {
            try? file.close()
            try? removeOwnedFile(temporary)
        }
        try file.write(contentsOf: Data(SHA256.hash(data: payload)))
        try file.write(contentsOf: payload)
        try file.synchronize()
        guard Darwin.rename(temporary.path, url.path) == 0 else { throw posixError() }
    }

    private static func readAssemblyRecord<T: Decodable>(_ type: T.Type, from url: URL, limit: Int) throws -> T {
        let fd = Darwin.open(url.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else { throw posixError() }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? file.close() }
        var info = stat()
        let count = SHA256.Digest.byteCount
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
              info.st_size > Int64(count), info.st_size <= Int64(limit + count) else {
            throw fail("Invalid saved world assembly data.")
        }
        let checksum = try Section.exact(count, from: file)
        let payload = try Section.exact(Int(info.st_size) - count, from: file)
        guard checksum.elementsEqual(SHA256.hash(data: payload)) else { throw fail("Saved world assembly checksum mismatch.") }
        do { return try JSONDecoder().decode(type, from: payload) }
        catch { throw fail("Invalid saved world assembly record.") }
    }

    private static func worldStages(in staging: URL) throws -> [URL] {
        guard try exists(staging) else { return [] }
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey, .contentModificationDateKey]
        let parent = try staging.resourceValues(forKeys: keys)
        guard parent.isDirectory == true, parent.isSymbolicLink != true else { throw fail("Invalid original world staging directory.") }
        let directories = try FileManager.default.contentsOfDirectory(at: staging, includingPropertiesForKeys: Array(keys))
        let candidates: [(URL, Date)] = directories.compactMap { url in
            let name = url.lastPathComponent
            guard name.hasPrefix("world-cell-"), UUID(uuidString: String(name.dropFirst(11))) != nil,
                  let info = try? url.resourceValues(forKeys: keys), info.isDirectory == true,
                  info.isSymbolicLink != true else { return nil }
            return (url, info.contentModificationDate ?? .distantPast)
        }
        return candidates.sorted { $0.1 > $1.1 }.map(\.0)
    }

    private static func writeResumeSource(_ source: ResumeSource, in stage: URL) throws {
        try JSONEncoder().encode(source).write(to: stage.appendingPathComponent(resumeMarker), options: .atomic)
    }

    private static func stagedResumeSource(_ stage: URL) -> ResumeSource? {
        let marker = stage.appendingPathComponent(resumeMarker)
        guard let info = try? marker.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
              info.isRegularFile == true, info.isSymbolicLink != true, let bytes = info.fileSize, (1...4_096).contains(bytes),
              let encoded = try? Data(contentsOf: marker),
              let source = try? JSONDecoder().decode(ResumeSource.self, from: encoded),
              source.sha256.map(NativeResourceManifest.validDigest) != false else { return nil }
        return source
    }

    private static func stagedExteriorArchiveStamp(in stage: URL) throws -> NativeRawResourceFileStamp? {
        do {
            let saved = try readAssemblyRecord(NativeRawResourceFileStamp.self,
                from: stage.appendingPathComponent(exteriorArchiveRecord), limit: 4_096)
            let archive = stage.appendingPathComponent(exteriorArchiveName)
            var info = stat()
            guard lstat(archive.path, &info) == 0 else { throw posixError() }
            guard info.st_mode & S_IFMT == S_IFREG, NativeRawResourceFileStamp(info) == saved else { return nil }
            return saved
        } catch NativeISOExtraction.Failure.invalid {
            return nil
        } catch let error as NSError where error.domain == NSPOSIXErrorDomain &&
            (error.code == Int(ENOENT) || error.code == Int(ELOOP)) {
            return nil
        }
    }

    private static func discardStagedExteriorArchive(in stage: URL) throws {
        try removeOwnedFile(stage.appendingPathComponent(exteriorArchiveRecord))
        try removeOwnedFile(stage.appendingPathComponent(exteriorArchiveName))
    }

    private static func withOriginalExteriorArchive<T>(from iso: URL, source: Section.Stamp, scratch: URL,
        checkpoint: URL?, cancellation: NativeISOExtraction.Cancellation, progress: @escaping (String) -> Void,
        _ convert: (NativeISOArchiveModel) throws -> T) throws -> T {
        if let checkpoint, let saved = try stagedExteriorArchiveStamp(in: checkpoint) {
            let archive = try NativeISOArchiveModel(archive: checkpoint.appendingPathComponent(exteriorArchiveName),
                                                    matchingFileStamp: saved)
            progress("Reusing the extracted original world archive…")
            try check(cancellation)
            return try convert(archive)
        }
        if let checkpoint { try discardStagedExteriorArchive(in: checkpoint) }
        progress("Extracting the original world archive…")
        try check(cancellation)
        var lastPercent = -1
        let extraction = scratch.appendingPathComponent("world-image", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: extraction) }
        let extracted = try NativeISOArchiveModel.extractArchiveFile(from: iso, image: .exterior,
            into: extraction, cancellation: cancellation) { value in
                guard value.totalBytes > 0 else { return }
                let percent = Int(min(1, Double(value.completedBytes) / Double(value.totalBytes)) * 100)
                guard percent != lastPercent else { return }
                lastPercent = percent
                progress("Extracting the original world archive · \(percent)%")
            }
        guard let checkpoint else { return try convert(NativeISOArchiveModel(archive: extracted)) }
        try source.validateRead(Section.sourceStamp(iso), "The selected ISO changed during extraction of the original world archive")
        let saved = checkpoint.appendingPathComponent(exteriorArchiveName)
        guard Darwin.rename(extracted.path, saved.path) == 0 else { throw posixError() }
        var info = stat()
        guard lstat(saved.path, &info) == 0 else { throw posixError() }
        let stamp = NativeRawResourceFileStamp(info)
        let archive = try NativeISOArchiveModel(archive: saved, matchingFileStamp: stamp)
        try saveAssemblyRecord(stamp, to: checkpoint.appendingPathComponent(exteriorArchiveRecord), limit: 4_096)
        return try convert(archive)
    }

    private static func identifyResumeISO(_ iso: URL, stamp: Section.Stamp,
                                          cancellation: NativeISOExtraction.Cancellation) throws -> String {
        let digest = try NativeISOExtraction.withCoordinatedRead(of: iso) { file in
            let path = file.resolvingSymlinksInPath().path
            let fd = Darwin.open(path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
            guard fd >= 0 else { throw posixError() }
            let input = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
            defer { try? input.close() }
            try stamp.validateRead(NativeISOSourceFileStamp.read(fd), "The selected ISO changed before it could be identified")
            var remaining = stamp.size
            var hash = SHA256()
            while remaining > 0 {
                try check(cancellation)
                let count = Int(min(remaining, 1 << 20))
                try autoreleasepool { hash.update(data: try Section.exact(count, from: input)) }
                remaining -= UInt64(count)
            }
            try stamp.validateRead(NativeISOSourceFileStamp.read(fd), "The selected ISO changed while it was being identified")
            return hash.finalize().map { String(format: "%02x", $0) }.joined()
        }
        try stamp.validateRead(Section.sourceStamp(iso), "The selected ISO changed while it was being identified")
        try check(cancellation)
        return digest
    }

    enum PendingInstallation {
        case none, needsOriginalDisc, readyToPublish
    }

    static func pendingInstallation(in root: URL) -> PendingInstallation {
        let staging = root.appendingPathComponent("staging", isDirectory: true)
        guard let stages = try? worldStages(in: staging) else { return .none }
        var pending = PendingInstallation.none
        for stage in stages {
            guard stagedResumeSource(stage) != nil else { continue }
            let finished = hasInstallationRecord(Section.receiptName, in: stage)
            let sealed = hasInstallationRecord(assemblyPlanName, in: stage)
            if finished || sealed { return .readyToPublish }
            if hasInstallationRecord(convertedBaseName, in: stage) || hasInstallationRecord(exteriorArchiveRecord, in: stage) {
                pending = .needsOriginalDisc
            }
        }
        return pending
    }

    private static func hasInstallationRecord(_ name: String, in stage: URL) -> Bool {
        let file = stage.appendingPathComponent(name)
        guard let info = try? file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]) else { return false }
        return info.isRegularFile == true && info.isSymbolicLink != true && (info.fileSize ?? 0) > 0
    }

    private static func convertedSectorsURL(_ group: Int, stage: URL) -> URL {
        stage.appendingPathComponent("converted-sectors-" + String(group))
    }

    private static func saveConvertedSectorBatch(_ manifests: [Manifest], group: Int, stage: URL,
                                                 cancellation: NativeISOExtraction.Cancellation) throws {
        let files = try convertedFileStamps(in: manifests, stage: stage, cancellation: cancellation)
        try saveAssemblyRecord(ConvertedSectorBatch(manifests: manifests, files: files),
                               to: convertedSectorsURL(group, stage: stage), limit: convertedSectorLimit)
    }

    private static func convertedDetailURL(_ group: Int, stage: URL) -> URL {
        stage.appendingPathComponent("converted-detail-" + String(group))
    }

    private static func restoredDetail(from record: URL, payload: URL, path: String,
                                       cancellation: NativeISOExtraction.Cancellation) throws -> ConvertedDetailGroup? {
        do {
            let saved = try readAssemblyRecord(ConvertedDetailGroup.self, from: record, limit: convertedDetailLimit)
            guard saved.path == path else { return nil }
            if let pack = saved.pack {
                // Older builds omitted the jetty links even when the installed
                // near and far models used the same original texture supplement.
                if pack.omissions.contains(where: { $0.modelID == 3880 && $0.reason == "LOD dictionary lacks material: pierlegs" }) {
                    return nil
                }
                try verifyConvertedDetail(pack, from: payload, cancellation: cancellation)
            }
            return saved
        } catch NativeISOExtraction.Failure.invalid { return nil }
        catch let error as NSError where error.domain == NSPOSIXErrorDomain && error.code == Int(ENOENT) { return nil }
    }

    static func verifyConvertedDetail(_ pack: NativeISOLODInstallation.Index, from url: URL,
                                             cancellation: NativeISOExtraction.Cancellation) throws {
        let bytes = try pack.size()
        let fd = Darwin.open(url.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else { throw posixError() }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? file.close() }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_size == bytes else {
            throw fail("Invalid saved distant geometry length.")
        }
        for part in pack.payloadParts {
            try check(cancellation)
            let contents = try Section.exact(part.bytes, from: file)
            guard Section.digest(contents) == part.digest else { throw fail("Saved distant geometry checksum mismatch.") }
        }
    }

    private static func openConversionCheckpoint(in staging: URL, source: ResumeInput,
                                                  cancellation: NativeISOExtraction.Cancellation) throws -> ConversionCheckpoint? {
        for stage in try worldStages(in: staging) {
            try check(cancellation)
            let baseFile = stage.appendingPathComponent(convertedBaseName)
            guard try !exists(stage.appendingPathComponent(assemblyPlanName)),
                  try !exists(stage.appendingPathComponent(Section.receiptName)),
                  let candidate = stagedResumeSource(stage), try source.matches(candidate) else { continue }
            let lock: Int32
            do { lock = try lockedDirectory(stage, wait: false) }
            catch let error as NSError where error.domain == NSPOSIXErrorDomain &&
                (error.code == Int(EWOULDBLOCK) || error.code == Int(ENOENT)) { continue }
            var claimed = false
            defer { if !claimed { Darwin.close(lock) } }
            guard try !exists(stage.appendingPathComponent(assemblyPlanName)),
                  try !exists(stage.appendingPathComponent(Section.receiptName)),
                  let current = stagedResumeSource(stage), try source.matches(current) else { continue }
            let converted = try exists(baseFile) ? savedConvertedProgress(in: stage, cancellation: cancellation) : nil
            if converted == nil {
                guard try stagedExteriorArchiveStamp(in: stage) != nil else {
                    try FileManager.default.removeItem(at: stage)
                    continue
                }
                try resetConversionStage(stage)
            }
            claimed = true
            return ConversionCheckpoint(directory: stage, lock: lock, source: current, converted: converted)
        }
        return nil
    }

    private static func addingSupportedInteriors(to base: ConvertedBase, from iso: URL,
        archive: NativeISOArchiveModel, interiorArchive: NativeISOArchiveModel?,
        stage: URL, scratch: URL, store: NativeResourceStore,
        cancellation: NativeISOExtraction.Cancellation, progress: (String) -> Void) throws -> ConvertedBase {
        let missing = Section.OriginalInterior.supported.filter { room in
            switch room.id {
            case Section.OriginalInterior.house.id: return base.primary.houseReceipt == nil
            case Section.OriginalInterior.barber.id: return base.primary.barberReceipt == nil
            default: return base.primary.additionalInteriorReceipts?[room.id] == nil
            }
        }
        guard base.avatar != nil, !missing.isEmpty else { return base }
        try check(cancellation)
        let interior: NativeISOArchiveModel
        let placements: NativeWorldPlacement.Region
        do {
            if let interiorArchive { interior = interiorArchive }
            else {
                progress("Reading original resources for additional supported rooms…")
                interior = try NativeISOArchiveModel.extractArchive(from: iso, image: .interiors,
                    into: scratch.appendingPathComponent("additional-interiors", isDirectory: true),
                    cancellation: cancellation)
            }
            placements = try NativeWorldPlacement.importRegion(from: iso,
                placementPath: Section.OriginalInterior.house.insideText,
                placementDirectories: NativeWorldPlacement.exteriorDirectories + [NativeWorldPlacement.interiorDirectory],
                includeEntryExits: true, stagingParent: scratch, cancellation: cancellation)
        } catch {
            try check(cancellation)
            progress("Additional original rooms could not be prepared. " + error.localizedDescription)
            return base
        }
        var primary = base.primary
        for room in missing {
            try check(cancellation)
            let receipt: Section.InteriorReceipt
            do {
                progress("Adding the original \(room.name) to the saved installation…")
                _ = try Section.installOriginalInterior(from: iso, store: store, cancellation: cancellation,
                    exteriorArchive: archive, publicationDirectory: stage, original: room,
                    interiorArchive: interior, placements: placements, progress: progress)
                receipt = try Section.InteriorReceipt.measure(at: stage.appendingPathComponent(room.filename),
                                                              cancellation: cancellation)
            } catch {
                try check(cancellation)
                progress("The original \(room.name) could not be added. " + error.localizedDescription)
                continue
            }
            switch room.id {
            case Section.OriginalInterior.house.id: primary.houseReceipt = receipt
            case Section.OriginalInterior.barber.id: primary.barberReceipt = receipt
            default:
                var receipts = primary.additionalInteriorReceipts ?? [:]
                receipts[room.id] = receipt
                primary.additionalInteriorReceipts = receipts
            }
            try check(cancellation)
            try saveAssemblyRecord(ConvertedBase(primary: primary, avatar: base.avatar),
                to: stage.appendingPathComponent(convertedBaseName), limit: assemblyPlanLimit)
        }
        return ConvertedBase(primary: primary, avatar: base.avatar)
    }

    private static func savedConvertedProgress(in stage: URL,
                                               cancellation: NativeISOExtraction.Cancellation) throws -> ConvertedProgress? {
        do {
            let base = try readAssemblyRecord(ConvertedBase.self, from: stage.appendingPathComponent(convertedBaseName),
                                              limit: assemblyPlanLimit)
            guard let tiles = base.primary.exteriorTiles, !tiles.isEmpty, base.primary.cell == cell,
                  (base.avatar?.count ?? 0) == base.primary.avatarBytes,
                  base.avatar.map(Section.digest) == base.primary.avatarSHA256 else {
                throw fail("Invalid saved original world base.")
            }
            let maximumGroups = (ExteriorTile.maximumCount + 500) / sectorsPerPack + 1
            var batches: [ConvertedSectorBatch] = []
            for group in 0..<maximumGroups {
                try check(cancellation)
                let file = convertedSectorsURL(group, stage: stage)
                let batch: ConvertedSectorBatch
                do {
                    batch = try readAssemblyRecord(ConvertedSectorBatch.self, from: file, limit: convertedSectorLimit)
                } catch NativeISOExtraction.Failure.invalid { break }
                catch let error as NSError where error.domain == NSPOSIXErrorDomain &&
                    (error.code == Int(ENOENT) || error.code == Int(ELOOP)) { break }
                guard (1...sectorsPerPack).contains(batch.manifests.count) else { break }
                batches.append(batch)
                if batch.manifests.count < sectorsPerPack { break }
            }
            return ConvertedProgress(base: base, sectorBatches: batches)
        } catch NativeISOExtraction.Failure.invalid {
            return nil
        }
    }

    private static func convertedSources(in manifests: [Manifest], after previousModels: [Int: Model],
                                         stage: URL, cancellation: NativeISOExtraction.Cancellation)
        throws -> (models: [Int: Model], files: [String: NativeRawResourceFileStamp]) {
        var models: [Int: Model] = [:]
        for manifest in manifests {
            try check(cancellation)
            for model in manifest.models {
                let owner = models[model.textureOwner] ?? previousModels[model.textureOwner]
                guard (0...19_999).contains(model.id), previousModels[model.id] == nil, models[model.id] == nil,
                      model.textureOwner == model.id || owner?.dictionaryID == model.dictionaryID else {
                    throw fail("A saved original model has an inconsistent texture owner.")
                }
                models[model.id] = model
            }
        }
        return (models, try convertedFileStamps(in: manifests, stage: stage, cancellation: cancellation))
    }

    private static func convertedFileStamps(in manifests: [Manifest], stage: URL, cancellation: NativeISOExtraction.Cancellation)
        throws -> [String: NativeRawResourceFileStamp] {
        var files: [String: NativeRawResourceFileStamp] = [:]
        for manifest in manifests {
            var sources = modelSources(in: manifest) + (try supplementalSources(in: manifest))
            if let artwork = manifest.loadingArtwork { sources.append((LoadingArtwork.stageName, artwork.bytes)) }
            if let house = manifest.houseReceipt {
                sources.append((Section.originalHouseReceiptName, Int(house.bytes)))
            }
            if let barber = manifest.barberReceipt {
                sources.append((Section.OriginalInterior.barber.filename, Int(barber.bytes)))
            }
            for room in Section.OriginalInterior.additional {
                if let receipt = manifest.additionalInteriorReceipts?[room.id] {
                    sources.append((room.filename, Int(receipt.bytes)))
                }
            }
            for (name, bytes) in sources {
                try check(cancellation)
                let url = stage.appendingPathComponent(name)
                var info = stat()
                if lstat(url.path, &info) != 0 {
                    guard errno != ENOENT else { throw fail("A saved converted world resource is missing.") }
                    throw posixError()
                }
                guard info.st_mode & S_IFMT == S_IFREG, info.st_size == bytes else {
                    throw fail("A saved converted world resource has changed size or type.")
                }
                files[name] = .init(info)
            }
        }
        return files
    }

    private static func restoreConvertedSectors(_ checkpoint: ConvertedProgress, in stage: URL, coverage: [Section.Cell],
                                                cancellation: NativeISOExtraction.Cancellation)
        throws -> (sectors: [Manifest], models: [Int: Model]) {
        let base = try convertedSources(in: [checkpoint.base.primary], after: [:], stage: stage, cancellation: cancellation)
        var models = base.models
        var files = Set(base.files.keys)
        var sectors: [Manifest] = []
        var completedGroups = 0
        for batch in checkpoint.sectorBatches {
            let start = 1 + sectors.count
            let count = min(sectorsPerPack, coverage.count - start)
            guard count == batch.manifests.count,
                  zip(batch.manifests, coverage[start..<(start + count)]).allSatisfy({ $0.0.cell == $0.1 }) else { break }
            do {
                let incoming = try convertedSources(in: batch.manifests, after: models, stage: stage, cancellation: cancellation)
                if let stored = batch.files, incoming.files != stored { break }
                for (id, model) in incoming.models { models[id] = model }
                files.formUnion(incoming.files.keys)
                sectors.append(contentsOf: batch.manifests)
                completedGroups += 1
            } catch NativeISOExtraction.Failure.invalid { break }
        }
        if sectors.count != coverage.count - 1 {
            // Distant packs depend on the complete set of near models.
            // Clear their checkpoints before rewriting any sector batches.
            for index in (checkpoint.base.primary.placementGroups ?? []).indices {
                try check(cancellation)
                try removeOwnedFile(convertedDetailURL(index, stage: stage))
            }
        }
        let directory = try FileManager.default.contentsOfDirectory(at: stage, includingPropertiesForKeys: nil)
        let groupPrefix = "converted-sectors-"
        for entry in directory {
            try check(cancellation)
            let name = entry.lastPathComponent
            if files.contains(name) { continue }
            let filename = entry.deletingPathExtension().lastPathComponent
            let modelScratch = ["model", "col", "ifp"].contains(entry.pathExtension) && filename.utf8.allSatisfy { (48...57).contains($0) }
            let group = name.hasPrefix(groupPrefix) ? Int(name.dropFirst(groupPrefix.count)) : nil
            if modelScratch || (group.map { $0 >= completedGroups } ?? false) {
                try removeOwnedFile(entry)
            }
        }
        return (sectors, models)
    }

    private static func resetConversionStage(_ stage: URL) throws {
        let manager = FileManager.default
        let retained = [resumeMarker, sourceScratchName, exteriorArchiveName, exteriorArchiveRecord]
        for entry in try manager.contentsOfDirectory(at: stage, includingPropertiesForKeys: nil)
            where !retained.contains(entry.lastPathComponent) {
            try manager.removeItem(at: entry)
        }
    }

    static func readOriginalWeather(from iso: URL, stage: URL, cancellation: NativeISOExtraction.Cancellation)
        throws -> NativeOriginalWeatherTables? {
        let scratch = stage.appendingPathComponent("weather-" + UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: scratch) }
        return try NativeISOExtraction.withCoordinatedRead(of: iso) { source in
            let reader = try NativeISOExtraction(source: source, cancellation: cancellation)
            let members = reader.entries.filter {
                $0.path.caseInsensitiveCompare(NativeOriginalWeatherTables.executablePath) == .orderedSame
            }
            guard members.count == 1, let entry = members.first, entry.source == .cabinet,
                  entry.bytes == UInt64(NativeOriginalWeatherTables.executableBytes) else { return nil }
            try reader.extract(indices: [entry.index], to: scratch)
            try check(cancellation)
            let data = try Data(contentsOf: scratch.appendingPathComponent(entry.path), options: .mappedIfSafe)
            return NativeOriginalWeatherTables.read(retailExecutable: data)
        }
    }

    private static let weatherUpdateName="original-weather-wind-v1.json"
    private static let weatherZonesUpdateName="original-weather-zones-v1.json"
    private struct WeatherZonesUpdate:Codable {
        let schema:Int
        let weather:NativeOriginalWeatherTables
        let zones:[NativeWorldPlacement.CullZone]
    }
    private static func weatherZonesUpdate(for base:NativeOriginalWeatherTables,in root:URL)->WeatherZonesUpdate? {
        do {
            let file=try openCell(root.appendingPathComponent(weatherZonesUpdateName))
            defer {try? file.close()}
            let stamp=try NativeRawResourceFileStamp.read(file.fileDescriptor)
            guard (1...512*1024).contains(stamp.size) else{return nil}
            let value=try JSONDecoder().decode(WeatherZonesUpdate.self,from:Section.exact(Int(stamp.size),from:file))
            guard value.schema==1,value.weather.isValid,value.weather.hasWindDirection,
                  value.weather.sharesBase(with:base),value.zones.count<=1300,
                  value.zones.allSatisfy(\.isValid) else{return nil}
            return value
        } catch {return nil}
    }
    private struct OriginalSourceBinding:Codable {let schema:Int,sourceID:String,primaryHeaderSHA256:String}
    private static let originalSourceBindingName="original-source-binding-v1.json"
    /// Read the bounded primary header, never the world payload. Earlier
    /// installations receive a separate header-bound association after explicit
    /// source completion; selecting another ISO cannot retarget this world.
    static func installedOriginalSourceID(in root:URL)throws->String? {
        struct Header:Decodable {let schema:Int;let originalSourceID:String?}
        let file=try openCell(root.appendingPathComponent(Section.receiptName));defer{try? file.close()}
        let stamp=try NativeRawResourceFileStamp.read(file.fileDescriptor)
        let header=try primaryIndex(file,length:stamp.size)
        let value=try JSONDecoder().decode(Header.self,from:header)
        guard value.schema==4 else{throw fail("Unsupported installed world metadata.")}
        if let id=value.originalSourceID {
            guard NativeResourceManifest.validDigest(id) else{throw fail("Invalid original source identity in the installed world.")}
            return id
        }
        guard let saved=try? openCell(root.appendingPathComponent(originalSourceBindingName)) else{return nil}
        defer{try? saved.close()}
        let bytes=try NativeRawResourceFileStamp.read(saved.fileDescriptor).size
        guard (1...2048).contains(bytes) else{throw fail("Invalid saved original-source association.")}
        let binding=try JSONDecoder().decode(OriginalSourceBinding.self,from:Section.exact(Int(bytes),from:saved))
        guard binding.schema==1,NativeResourceManifest.validDigest(binding.sourceID),
              NativeResourceManifest.validDigest(binding.primaryHeaderSHA256) else{throw fail("Invalid saved original-source association.")}
        return binding.primaryHeaderSHA256==Section.digest(header) ? binding.sourceID:nil
    }
    static func bindInstalledOriginalSource(_ sourceID:String,in root:URL)throws {
        guard NativeResourceManifest.validDigest(sourceID) else{throw fail("Invalid original-source identity.")}
        if let expected=try installedOriginalSourceID(in:root) {
            guard expected==sourceID else{throw fail("This installed world uses a different original image.")}
            return
        }
        let file=try openCell(root.appendingPathComponent(Section.receiptName));defer{try? file.close()}
        let stamp=try NativeRawResourceFileStamp.read(file.fileDescriptor)
        let header=try primaryIndex(file,length:stamp.size)
        let binding=OriginalSourceBinding(schema:1,sourceID:sourceID,primaryHeaderSHA256:Section.digest(header))
        guard try installedReceiptStamp(at:root.appendingPathComponent(Section.receiptName))==stamp else{throw fail("The installed world changed while saving its source.")}
        try JSONEncoder().encode(binding).write(to:root.appendingPathComponent(originalSourceBindingName),options:.atomic)
    }

    private static func installedCullZones(in root:URL)throws->[NativeWorldPlacement.CullZone]? {
        struct Header:Decodable {let schema:Int;let cullZones:[NativeWorldPlacement.CullZone]?}
        let file=try openCell(root.appendingPathComponent(Section.receiptName))
        defer {try? file.close()}
        let stamp=try NativeRawResourceFileStamp.read(file.fileDescriptor)
        let value=try JSONDecoder().decode(Header.self,from:primaryIndex(file,length:stamp.size))
        guard value.schema==4,let zones=value.cullZones,zones.count<=1300,zones.allSatisfy(\.isValid) else{return nil}
        return zones
    }
    static func updatedCullZones(for base:[NativeWorldPlacement.CullZone]?,weather:NativeOriginalWeatherTables?,in root:URL)->[NativeWorldPlacement.CullZone]? {
        if let base,base.count<=1300,base.allSatisfy(\.isValid) {return base}
        guard let weather,weather.isValid else{return nil}
        return weatherZonesUpdate(for:weather,in:root)?.zones
    }
    private static func installedWeatherBase(in root:URL)throws->NativeOriginalWeatherTables? {
        struct Header:Decodable {let schema:Int;let originalWeather:NativeOriginalWeatherTables?}
        let file=try openCell(root.appendingPathComponent(Section.receiptName))
        defer {try? file.close()}
        let stamp=try NativeRawResourceFileStamp.read(file.fileDescriptor)
        let header=try JSONDecoder().decode(Header.self,from:primaryIndex(file,length:stamp.size))
        guard header.schema==4,let weather=header.originalWeather,weather.isValid else{return nil}
        return weather
    }

    /// A bounded derived sidecar leaves the installed world and original ISO
    /// untouched. All numbers must match the supported owner's data profiles.
    static func updatedWeather(for base:NativeOriginalWeatherTables?,in root:URL)->NativeOriginalWeatherTables? {
        guard let base,base.isValid else{return nil}
        if let update=weatherZonesUpdate(for:base,in:root) {return update.weather}
        if base.hasWindDirection {return base}
        do {
            let file=try openCell(root.appendingPathComponent(weatherUpdateName))
            defer {try? file.close()}
            let stamp=try NativeRawResourceFileStamp.read(file.fileDescriptor)
            guard (1...16*1024).contains(stamp.size) else{return nil}
            let payload=try Section.exact(Int(stamp.size),from:file)
            let updated=try JSONDecoder().decode(NativeOriginalWeatherTables.self,from:payload)
            guard updated.isValid,updated.hasWindDirection,updated.sharesBase(with:base) else{return nil}
            return updated
        } catch {return nil}
    }

    static func hasOlderInstalledWeather(in root:URL)->Bool {
        guard let base=try? installedWeatherBase(in:root) else{return false}
        return updatedWeather(for:base,in:root)==nil ||
            updatedCullZones(for:try? installedCullZones(in:root),weather:base,in:root)==nil
    }

    static func updateInstalledWeather(from iso:URL,base:NativeOriginalWeatherTables,in root:URL,
                                      cancellation:NativeISOExtraction.Cancellation,progress:(String)->Void)throws->NativeOriginalWeatherTables {
        let current=updatedWeather(for:base,in:root)
        let currentZones=updatedCullZones(for:try installedCullZones(in:root),weather:base,in:root)
        if let current,currentZones != nil {return current}
        let work=root.appendingPathComponent("staging/weather-update-"+UUID().uuidString,isDirectory:true)
        try FileManager.default.createDirectory(at:work,withIntermediateDirectories:true)
        defer {try? FileManager.default.removeItem(at:work)}
        progress("Reading the original weather data from your disc…")
        guard let updated=try current ?? readOriginalWeather(from:iso,stage:work,cancellation:cancellation),
              updated.isValid,updated.hasWindDirection,updated.sharesBase(with:base) else {
            throw fail("The selected original disc does not contain matching weather data.")
        }
        try check(cancellation)
        progress("Reading the original weather shelter zones from your disc…")
        guard let zones=try currentZones ?? NativeWorldPlacement.importCullZones(from:iso,stagingParent:work,cancellation:cancellation),
              zones.count<=1300,zones.allSatisfy(\.isValid) else {
            throw fail("The selected original disc does not contain compatible weather zones.")
        }
        let payload=try JSONEncoder().encode(WeatherZonesUpdate(schema:1,weather:updated,zones:zones))
        guard payload.count<=512*1024 else{throw fail("Invalid original weather update size.")}
        let lock=try lockedDirectory(root,wait:true)
        defer {Darwin.close(lock)}
        try check(cancellation)
        guard let current=try installedWeatherBase(in:root),current.sharesBase(with:base) else {
            throw fail("The installed world changed. Reopen it before updating weather.")
        }
        try payload.write(to:root.appendingPathComponent(weatherZonesUpdateName),options:.atomic)
        return updated
    }

    static func loadOriginalWorldTables(from iso: URL, stage: URL,
                                        cancellation: NativeISOExtraction.Cancellation, includeRails: Bool = true)
        throws -> (population: NativeOriginalPopulationTables?, rails: [Data]?) {
        let script = NativeOriginalPopulationTables.initializationPath
        let populationPaths = NativeOriginalPopulationTables.textPaths + [script]
        let railPaths = includeRails ? NativeTrainTracks.originalPaths : []
        let limits = Dictionary(uniqueKeysWithValues: populationPaths.map { ($0, $0 == script ? 16 << 20 : 1 << 20) }
            + railPaths.map { ($0, NativeTrainTracks.maximumTrackBytes) })
        let scratch = stage.appendingPathComponent("world-tables-" + UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: scratch) }
        return try NativeISOExtraction.withCoordinatedRead(of: iso) { source in
            let reader = try NativeISOExtraction(source: source, cancellation: cancellation)
            let members = Dictionary(grouping: reader.entries.filter { limits[$0.path.lowercased()] != nil },
                                     by: { $0.path.lowercased() })
            let hasPopulation = populationPaths.contains { members[$0] != nil }
            let hasRail = railPaths.contains { members[$0] != nil }
            let paths = (hasPopulation ? populationPaths : []) + (hasRail ? railPaths : [])
            guard !paths.isEmpty else { return (nil, nil) }
            let entries = try paths.map { path in
                guard let limit = limits[path], let matches = members[path], matches.count == 1, let entry = matches.first,
                      entry.source == .cabinet, (1...UInt64(limit)).contains(entry.bytes) else {
                    throw fail("Missing, ambiguous or oversized original world table: " + path)
                }
                return entry
            }
            try reader.extract(indices: entries.map(\.index), to: scratch)
            var data: [String: Data] = [:]
            for entry in entries {
                try check(cancellation)
                let contents = try Data(contentsOf: scratch.appendingPathComponent(entry.path), options: .mappedIfSafe)
                guard contents.count == entry.bytes else { throw fail("Truncated original world table.") }
                data[entry.path.lowercased()] = contents
            }
            let population = try hasPopulation ? NativeOriginalPopulationTables(sources: data) : nil
            var rails: [Data]?
            if hasRail {
                let files = railPaths.compactMap { data[$0] }
                _ = try NativeTrainTracks(original: files)
                rails = files
            }
            return (population, rails)
        }
    }

    /// Normal completion and crash recovery share all manifest, digest, model,
    /// collision and dependency checks. The primary is the sole commit point.
    private static func verifyAndPublish(stage: URL, root: URL, onlyIfEmpty: Bool,
                                         replacing installed: NativeRawResourceFileStamp? = nil,
                                         cancellation: NativeISOExtraction.Cancellation?, pagingGeometry: Bool,
                                         verifyPlayableAvatar: Bool = false, reusePublishedSectors: Bool = false,
                                         progress: (String) -> Void = { _ in }) throws -> Section.Region? {
        let source = stage.appendingPathComponent(Section.receiptName)
        let target = root.appendingPathComponent(Section.receiptName)
        var region = try readFile(source, expectedID: nil, primary: nil, cancellation: cancellation,
                                  pagingGeometry: pagingGeometry, published: reusePublishedSectors)
        let ids = [region.adjacentReceiptID].compactMap { $0 } + region.additionalReceiptIDs
        let sectors = try linkedSectors(ids: ids, packs: region.sectorPacks)
        let dictionaries = region.exteriorTileStartIndex == nil ? nil : TextureDictionaryCache()
        var coverage = CoverageMerge(region)
        var unpublished: [(URL, URL)] = []
        var publicationPaths = Set<URL>()
        for (index, sector) in sectors.enumerated() {
            if region.exteriorTileStartIndex != nil,
               index == 0 || (index + 1).isMultiple(of: 32) || index + 1 == ids.count {
                progress("Verifying world sector \(index + 2) of \(ids.count + 1)…")
            }
            let pending: URL, published: URL
            if let pack = sector.packed {
                pending = stage.appendingPathComponent("sector-pack-\(pack.number)")
                published = sectorPackURL(pack.digest, root: root)
            } else {
                pending = stage.appendingPathComponent("cell-" + String(index + 1))
                published = adjacentURL(id: sector.id, root: root)
            }
            let staged = try exists(pending)
            try autoreleasepool {
                let adjacent = try readFile(staged ? pending : published, expectedID: sector.id, primary: region, cancellation: cancellation,
                    pagingGeometry: pagingGeometry, publishedLocation: staged ? published : nil, window: sector.packed?.window,
                    dictionaries: dictionaries, published: reusePublishedSectors && !staged, combineWithPrimary: false)
                try coverage.append(adjacent, to: &region)
            }
            if staged, publicationPaths.insert(pending).inserted { unpublished.append((pending, published)) }
        }
        coverage.finish(&region)
        for original in Section.OriginalInterior.supported {
            guard let receipt = region.receipt(for: original) else { continue }
            let pending = stage.appendingPathComponent(original.filename)
            let published = receipt.installedURL(in: root, for: original)
            let staged = try exists(pending)
            guard try Section.InteriorReceipt.measure(at: staged ? pending : published, cancellation: cancellation) == receipt else {
                throw fail("An original interior differs from the verified world receipt.")
            }
            if staged { unpublished.append((pending, published)) }
        }
        if verifyPlayableAvatar {
            guard region.hasCompleteExteriorReceipts, let avatar = region.walkingAvatarReceipt else {
                throw fail("The saved original conversion does not contain a complete playable world.")
            }
            _ = try NativeISOAvatarInstallation.restore(avatar)
        }
        try check(cancellation)
        let lock = try lockedDirectory(root, wait: true)
        defer { Darwin.close(lock) }
        try check(cancellation)
        if onlyIfEmpty, try exists(target) { return nil }
        if let installed, try installedReceiptStamp(at: target) != installed {
            throw fail("The installed world changed while finishing this update. Return to Game Files and retry.")
        }
        for (pending, published) in unpublished {
            guard Darwin.rename(pending.path, published.path) == 0 else { throw posixError() }
        }
        guard Darwin.rename(source.path, target.path) == 0 else { throw posixError() }
        return region
    }

    private static func installedReceiptStamp(at url: URL) throws -> NativeRawResourceFileStamp? {
        var info = stat()
        guard lstat(url.path, &info) == 0 else {
            if errno == ENOENT { return nil }
            throw posixError()
        }
        guard info.st_mode & S_IFMT == S_IFREG else { throw fail("The installed world receipt is unavailable.") }
        return NativeRawResourceFileStamp(info)
    }

    private static func completedRoomAdditions(from base: Manifest, to current: Manifest)
        throws -> [(Section.OriginalInterior, Section.InteriorReceipt)] {
        guard base.schema == current.schema, current.schema == 4, base.cell == current.cell,
              base.placementPath == current.placementPath, base.avatarSHA256 == current.avatarSHA256,
              current.sectorPacks?.isEmpty == false else { return [] }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard try encoder.encode(base.models) == encoder.encode(current.models),
              try encoder.encode(base.placements) == encoder.encode(current.placements) else { return [] }
        func receipt(_ manifest: Manifest, _ room: Section.OriginalInterior) -> Section.InteriorReceipt? {
            switch room.id {
            case Section.OriginalInterior.house.id: return manifest.houseReceipt
            case Section.OriginalInterior.barber.id: return manifest.barberReceipt
            default: return manifest.additionalInteriorReceipts?[room.id]
            }
        }
        return Section.OriginalInterior.supported.compactMap { room in
            guard receipt(current, room) == nil, let added = receipt(base, room), added.isValid else { return nil }
            return (room, added)
        }
    }

    static func hasStagedRoomUpdates(in root: URL) -> Bool {
        do {
            let input = try openCell(root.appendingPathComponent(Section.receiptName))
            defer { try? input.close() }
            let length = try input.seekToEnd()
            try input.seek(toOffset: 0)
            let current = try JSONDecoder().decode(Manifest.self, from: primaryIndex(input, length: Int64(length)))
            for stage in try worldStages(in: root.appendingPathComponent("staging", isDirectory: true)) {
                guard stagedResumeSource(stage) != nil,
                      let base = try? readAssemblyRecord(ConvertedBase.self,
                        from: stage.appendingPathComponent(convertedBaseName), limit: assemblyPlanLimit) else { continue }
                let additions = try completedRoomAdditions(from: base.primary, to: current)
                guard !additions.isEmpty else { continue }
                let ready = additions.allSatisfy { room, receipt in
                    (try? Section.InteriorReceipt.measure(at: stage.appendingPathComponent(room.filename), cancellation: nil)) == receipt
                }
                if ready { return true }
            }
        } catch { return false }
        return false
    }

    static func finishStagedRoomUpdate(in store: NativeResourceStore, pagingGeometry: Bool,
                                      cancellation: NativeISOExtraction.Cancellation,
                                      progress: (String) -> Void) throws -> Section.Region {
        let root = store.root
        let target = root.appendingPathComponent(Section.receiptName)
        let input = try openCell(target)
        defer { try? input.close() }
        let before = try NativeRawResourceFileStamp.read(input.fileDescriptor)
        let original = try primaryIndex(input, length: before.size)
        let current = try JSONDecoder().decode(Manifest.self, from: original)
        for stage in try worldStages(in: root.appendingPathComponent("staging", isDirectory: true)) {
            try check(cancellation)
            guard stagedResumeSource(stage) != nil else { continue }
            let lock: Int32
            do { lock = try lockedDirectory(stage, wait: false) }
            catch let issue as NSError where issue.domain == NSPOSIXErrorDomain && issue.code == Int(EWOULDBLOCK) { continue }
            defer { Darwin.close(lock) }
            guard let base = try? readAssemblyRecord(ConvertedBase.self,
                from: stage.appendingPathComponent(convertedBaseName), limit: assemblyPlanLimit) else { continue }
            let additions = try completedRoomAdditions(from: base.primary, to: current)
            guard !additions.isEmpty else { continue }
            let work = stage.appendingPathComponent("room-publication-" + UUID().uuidString, isDirectory: true)
            try FileManager.default.createDirectory(at: work, withIntermediateDirectories: false)
            defer { try? FileManager.default.removeItem(at: work) }
            guard var index = try JSONSerialization.jsonObject(with: original) as? [String: Any] else {
                throw fail("The installed world index is unavailable.")
            }
            var additional = index["additionalInteriorReceipts"] as? [String: Any] ?? [:]
            for (room, receipt) in additions {
                try check(cancellation)
                progress("Preparing the installed " + room.name + "…")
                let source = stage.appendingPathComponent(room.filename)
                guard try Section.InteriorReceipt.measure(at: source, cancellation: cancellation) == receipt else {
                    throw fail("A completed room has changed. Resume its conversion from the original ISO.")
                }
                let copy = work.appendingPathComponent(room.filename)
                try FileManager.default.copyItem(at: source, to: copy)
                guard try Section.InteriorReceipt.measure(at: copy, cancellation: cancellation) == receipt else {
                    throw fail("The copied original room failed verification.")
                }
                let encoded = try JSONSerialization.jsonObject(with: JSONEncoder().encode(receipt))
                switch room.id {
                case Section.OriginalInterior.house.id:
                    index["houseReceipt"] = encoded
                    index.removeValue(forKey: "houseImportIssue")
                case Section.OriginalInterior.barber.id: index["barberReceipt"] = encoded
                default: additional[room.id] = encoded
                }
            }
            index["additionalInteriorReceipts"] = additional
            let header = try JSONSerialization.data(withJSONObject: index, options: [.sortedKeys, .withoutEscapingSlashes])
            guard header.count <= ordinaryHeaderLimit else { throw fail("The updated world index exceeds its size limit.") }
            let candidate = work.appendingPathComponent(Section.receiptName)
            let output = try newReceipt(candidate)
            defer { try? output.close() }
            try writeIndex(header, to: output)
            let body = UInt64(44 + original.count)
            try input.seek(toOffset: body)
            var remaining = UInt64(before.size) - body
            while remaining > 0 {
                try check(cancellation)
                let count = Int(min(remaining, 512 * 1024))
                try autoreleasepool { try output.write(contentsOf: Section.exact(count, from: input)) }
                remaining -= UInt64(count)
            }
            try output.synchronize()
            guard let region = try verifyAndPublish(stage: work, root: root, onlyIfEmpty: false, replacing: before,
                cancellation: cancellation, pagingGeometry: pagingGeometry, verifyPlayableAvatar: true,
                reusePublishedSectors: true, progress: progress) else {
                throw fail("The completed rooms could not be published.")
            }
            return region
        }
        throw fail("No completed rooms are ready for this installation. Resume conversion from the original ISO.")
    }

    static func finishStagedUpdate(in store: NativeResourceStore, pagingGeometry: Bool, cancellation: NativeISOExtraction.Cancellation?,
                                   loadingArtwork: ((LoadingArtwork) -> Void)?, progress: ((String) -> Void)?) throws -> Section.Region {
        let target = store.root.appendingPathComponent(Section.receiptName)
        guard let installed = try installedReceiptStamp(at: target) else {
            throw fail("The installed world is unavailable. Return to Game Files to recover the installation.")
        }
        guard let region = try recoverStagedInstallation(in: store, pagingGeometry: pagingGeometry, requirePlayableWorld: true,
            replacing: installed, cancellation: cancellation, loadingArtwork: loadingArtwork, progress: progress ?? { _ in }) else {
            throw fail("There is no completed world update to finish. Return to Game Files for available actions.")
        }
        return region
    }

    /// A killed installer can leave every required converted file on disk.
    /// Adopt a fully verifiable batch only when no installation is active.
    static func recoverInterruptedInstallation(in store: NativeResourceStore, pagingGeometry: Bool = false,
                                               requirePlayableWorld: Bool = false,
                                               cancellation: NativeISOExtraction.Cancellation? = nil,
                                               loadingArtwork: ((LoadingArtwork) -> Void)? = nil,
                                               progress: ((String) -> Void)? = nil) throws -> Section.Region? {
        try recoverStagedInstallation(in: store, pagingGeometry: pagingGeometry, requirePlayableWorld: requirePlayableWorld,
                                      cancellation: cancellation,
                                      loadingArtwork: loadingArtwork, progress: progress ?? { _ in })
    }

    private static func recoverStagedInstallation(in store: NativeResourceStore, pagingGeometry: Bool,
                                                   matchingSource: ResumeInput? = nil,
                                                   requirePlayableWorld: Bool = false,
                                                   replacing installed: NativeRawResourceFileStamp? = nil,
                                                   cancellation: NativeISOExtraction.Cancellation? = nil,
                                                   loadingArtwork: ((LoadingArtwork) -> Void)? = nil,
                                                   progress: (String) -> Void = { _ in }) throws -> Section.Region? {
        let root = store.root, target = root.appendingPathComponent(Section.receiptName)
        let onlyIfEmpty = matchingSource == nil && installed == nil
        if onlyIfEmpty, try exists(target) { return nil }
        let verifyPlayableWorld = matchingSource != nil || requirePlayableWorld
        let staging = root.appendingPathComponent("staging", isDirectory: true)
        var lastIssue: Error?
        for stage in try worldStages(in: staging) {
            try check(cancellation)
            let finished = try exists(stage.appendingPathComponent(Section.receiptName))
            let hasPlan = verifyPlayableWorld ? try exists(stage.appendingPathComponent(assemblyPlanName)) : false
            guard finished || hasPlan else { continue }
            let lock: Int32
            do { lock = try lockedDirectory(stage, wait: false) }
            catch let error as NSError where error.domain == NSPOSIXErrorDomain && (error.code == Int(EWOULDBLOCK) || error.code == Int(ENOENT)) { continue }
            defer { Darwin.close(lock) }
            if onlyIfEmpty, try exists(target) { return nil }
            if let installed, try installedReceiptStamp(at: target) != installed {
                throw fail("The installed world changed while finishing this update. Return to Game Files and retry.")
            }
            if verifyPlayableWorld {
                // Only the complete conversion records carry this source stamp.
                guard let saved = stagedResumeSource(stage),
                      try matchingSource?.matches(saved) ?? true else { continue }
            }
            do {
                if finished, let loadingArtwork, let artwork = try? installedLoadingArtwork(in: stage) {
                    loadingArtwork(artwork)
                }
                if hasPlan, try !exists(stage.appendingPathComponent(Section.receiptName)) {
                    let plan = try readAssemblyRecord(AssemblyPlan.self, from: stage.appendingPathComponent(assemblyPlanName), limit: assemblyPlanLimit)
                    guard let tiles = plan.primary.exteriorTiles, !tiles.isEmpty, let avatar = plan.avatar,
                          (1..<(ExteriorTile.maximumCount + 500)).contains(plan.neighbors.count),
                          avatar.count == plan.primary.avatarBytes, Section.digest(avatar) == plan.primary.avatarSHA256 else {
                        throw fail("Invalid saved original world conversion.")
                    }
                    if let loadingArtwork, let source = plan.primary.loadingArtwork, let artwork = try? source.readStaged(in: stage) {
                        loadingArtwork(artwork)
                    }
                    progress("Resuming assembly of the converted original world…")
                    try assemble(plan, in: stage, completeExterior: true, cancellation: cancellation ?? .init(), progress: progress)
                } else if verifyPlayableWorld {
                    progress("Resuming verification of the original world sectors…")
                }
                let region = try verifyAndPublish(stage: stage, root: root, onlyIfEmpty: onlyIfEmpty, replacing: installed,
                    cancellation: cancellation, pagingGeometry: pagingGeometry, verifyPlayableAvatar: verifyPlayableWorld,
                    progress: progress)
                if verifyPlayableWorld, region != nil { try? FileManager.default.removeItem(at: stage) }
                return region
            } catch NativeISOExtraction.Failure.cancelled { throw NativeISOExtraction.Failure.cancelled }
            catch NativeISOExtraction.Failure.invalid(let detail) {
                if matchingSource != nil { try FileManager.default.removeItem(at: stage) }
                else { lastIssue = fail(detail) }
            }
            catch { lastIssue = error }
        }
        if let lastIssue { throw lastIssue }
        return nil
    }

    private typealias Catalog = (rows: [(String, [Instance])], lodSources: Set<Section.Source>, cars: [Section.ParkedGenerator])

    private static func exteriorPlacements(in catalog: Catalog, cancellation: NativeISOExtraction.Cancellation) throws -> [ExteriorTile: [TilePlacement]] {
        var result: [ExteriorTile: [TilePlacement]] = [:]
        for (member, rows) in catalog.rows {
            try check(cancellation)
            for (slot, instance) in rows.enumerated() where instance.isVisibleInExterior {
                let source = Section.Source(sourcePath: member, originalSlot: slot)
                if catalog.lodSources.contains(source) { continue }
                guard let tile = ExteriorTile.owner(of: instance.position) else {
                    throw fail("Original exterior placement \(member) at row \(slot) is outside the supported map bounds.")
                }
                result[tile, default: []].append(.init(source: source, instance: instance))
            }
        }
        guard !result.isEmpty, result.count <= ExteriorTile.maximumCount else { throw fail("Invalid original exterior sector count.") }
        return result
    }

    private static func candidates(in world: NativeWorldPlacement.Region, owned: [TilePlacement], cell: Section.Cell,
                                   cancellation: NativeISOExtraction.Cancellation) throws -> ([Candidate], [Section.Omission]) {
        guard owned.count <= maxPlacements else { throw fail("An original exterior sector exceeds its placement budget.") }
        var result: [Candidate] = []
        for row in owned {
            try check(cancellation)
            let id = row.instance.modelID
            guard let definition = world.definitions[id] else { throw fail("Missing IDE definition for exterior placement.") }
            let delta = row.instance.position - cell.center
            result.append(.init(source: row.source, instance: row.instance, definition: definition,
                                distance2: delta.x * delta.x + delta.y * delta.y, originalCenterSelection: true))
        }
        return (result.sorted { ($0.source.sourcePath, $0.source.originalSlot) < ($1.source.sourcePath, $1.source.originalSlot) }, [])
    }

    private static func sourcePlacements(in world: NativeWorldPlacement.Region, groups: PlacementGroups, archive: NativeISOArchiveModel,
                                         cancellation: NativeISOExtraction.Cancellation) throws -> Catalog {
        var all: [(String, [Instance])] = [], lodSources = Set<Section.Source>(), totalRows = 0
        var cars: [Section.ParkedGenerator] = []
        for parent in groups.paths {
            guard let text = parent == path ? world.instances : world.adjacentText[parent] else { throw fail("Missing active city placement group.") }
            var lods = Set(text.compactMap { $0.lodIndex >= 0 ? $0.lodIndex : nil })
            all.append((parent, text))
            totalRows += text.count
            let stem = URL(fileURLWithPath: parent).deletingPathExtension().lastPathComponent
            let streams = archive.streamedPlacementNames(for: stem)
            guard streams.count <= 64 else { throw fail("Too many streamed IPLs in this region.") }
            for name in streams {
                try check(cancellation)
                let input = try archive.readPlacement(named: name, cancellation: cancellation)
                let contents = try NativeWorldStreamIPL.decode(input)
                let rows = try world.resolvedStream(named: name, instances: contents.instances, text: parent)
                guard contents.carGenerators.count <= 8192 - cars.count else { throw fail("Regional car generator count limit.") }
                for (slot, car) in contents.carGenerators.enumerated() {
                    cars.append(.init(source: .init(sourcePath: name, originalSlot: slot), car: car))
                }
                totalRows += rows.count; guard totalRows <= 128_000 else { throw fail("Regional placement count limit.") }
                lods.formUnion(rows.compactMap { $0.lodIndex >= 0 ? $0.lodIndex : nil })
                all.append((name, rows))
            }
            lodSources.formUnion(lods.map { Section.Source(sourcePath: parent, originalSlot: $0) })
        }
        return (all, lodSources, cars)
    }

    private static func candidates(in world: NativeWorldPlacement.Region, catalog: Catalog, groups: PlacementGroups, cell: Section.Cell, expanding: Bool,
                                   records: [String: NativeISOArchiveModel.CollisionRecord], bounds: [String: NativeWorldFootprint.Bounds],
                                   decoded: inout [String: NativeRenderWareCollision.Model], cancellation: NativeISOExtraction.Cancellation,
                                   omissions: inout [Section.Omission]) throws -> [Candidate] {
        var result: [Candidate] = []
        let central = cell == centralArrival
        let road = easternRoads.first { $0.cell == cell }
        let localPath = central ? centralPath : road != nil ? adjacentPath : path
        let localStream = central ? "lan_stream" : road != nil ? "lae2_stream" : "lae_stream"
        let requiredSource = central ? centralFloor : road?.source
        let anchor = Section.Cell(center: cell.center, radius: 0)
        for (member, instances) in catalog.rows where groups.accepts(member, in: cell, expanding: expanding) {
            for (slot, instance) in instances.enumerated() {
                let delta = instance.position - cell.center
                let d = delta.x * delta.x + delta.y * delta.y
                guard instance.isVisibleInExterior else { continue }
                let inside = d <= cell.radius * cell.radius
                guard let definition = world.definitions[instance.modelID] else { throw fail("Missing IDE definition for exterior placement.") }
                let name = definition.modelName.lowercased()
                let source = Section.Source(sourcePath: member, originalSlot: slot)
                if !inside {
                    guard let metadata = bounds[name] else { continue }
                    let matrix = try instance.worldTransform()
                    guard NativeWorldFootprint.overlaps(bounds: metadata, transform: matrix, cell: cell) else { continue }
                    if catalog.lodSources.contains(source) { continue }
                    try check(cancellation)
                    if decoded[name] == nil, let original = records[name] {
                        let bytes = try original.load()
                        do {
                            let models = try NativeRenderWareCollision.decode(bytes)
                            if models.count == 1 && models[0].name?.lowercased() == name { decoded[name] = models[0] }
                        } catch {
                            guard omissions.count + result.count < maxCandidates else { throw fail("Too many cell omissions.") }
                            omissions.append(.init(source: source, modelID: instance.modelID, reason: "Cannot resolve original collision overlap")); continue
                        }
                    }
                    guard let model = decoded[name], NativeWorldFootprint.overlaps(model: model, transform: matrix, cell: cell) else { continue }
                }
                guard result.count + omissions.count < maxCandidates else { throw fail("Too many source instances in this exterior cell.") }
                if catalog.lodSources.contains(source) {
                    omissions.append(.init(source: source, modelID: instance.modelID, reason: "LOD proxy; near-detail placement has priority")); continue
                }
                var candidate = Candidate(source: source, instance: instance, definition: definition, distance2: d,
                    originalCenterSelection: inside && (member == localPath || member.hasPrefix(localStream)))
                if expanding, let bound = bounds[name], let original = records[name] {
                    let transform = try instance.worldTransform()
                    if NativeWorldFootprint.overlaps(bounds: bound, transform: transform, cell: anchor) {
                        if decoded[name] == nil {
                            let bytes = try original.load()
                            decoded[name] = try? NativeRenderWareCollision.decode(bytes).first
                        }
                        if let model = decoded[name] {
                            candidate.supportsRoadNode = NativeWorldFootprint.supportsRoadNode(cell.center, model: model, transform: transform)
                        }
                    }
                }
                result.append(candidate)
            }
        }
        // Retain the local text geometry and nearby models using those same
        // loaded materials before spending the bounded texture budget elsewhere.
        let anchorMaterials = Set(result.filter { $0.source.sourcePath == localPath }.map { $0.definition.textureName.lowercased() })
        func priority(_ value: Candidate) -> Int {
            return value.source.sourcePath == localPath ? 0 : (anchorMaterials.contains(value.definition.textureName.lowercased()) ? 1 : 2)
        }
        return result.sorted { a, b in
            if a.supportsRoadNode != b.supportsRoadNode { return a.supportsRoadNode }
            if let requiredSource, a.source == requiredSource || b.source == requiredSource {
                return a.source == requiredSource && b.source != requiredSource
            }
            if a.originalCenterSelection != b.originalCenterSelection { return a.originalCenterSelection }
            if priority(a) != priority(b) { return priority(a) < priority(b) }
            if a.distance2 != b.distance2 { return a.distance2 < b.distance2 }
            return a.source.sourcePath != b.source.sourcePath ? a.source.sourcePath < b.source.sourcePath : a.source.originalSlot < b.source.originalSlot
        }
    }

    /// Resolve shared materials against their verified source dictionaries.
    static func supplementalTexture(for name: String, archive: NativeISOArchiveModel,
                                            cancellation: NativeISOExtraction.Cancellation) throws -> NativeISOModelInstallation.SourceSupplement? {
        let shared: String, first: String, second: String?
        switch name {
        case "nitewin_las", "sunstr_lawn":
            (shared, first, second) = ("nitwin01_la", "nitewin_lan", "nitelites_lae2")
        case "vgsssignage02":
            (shared, first, second) = ("des_scrub1_dirt1_lod", "vegaselod3", "lodvgwstcoast")
        case "vgsairprtlight", "vgesvhouse01", "vgshpground", "laconchasign":
            (shared, first, second) = ("carparksignplate_64", "vgwsavehses", nil)
        case "vgsswarehse02c":
            (shared, first, second) = ("bailwall1_lan_lod", "vegaselod3", nil)
        case "vgs_stadium":
            (shared, first, second) = ("ws_whitewall2_botlod", "lodvgsslod01", nil)
        case "lodjetty_sfx":
            (shared, first, second) = ("pierlegs", "ws_jetty_sfx", "canalsg_law")
        case "roadsfe":
            (shared, first, second) = ("sf_junction1", "sfn_roadssfn", "highway_sfn")
        case "subpen2_sfse":
            (shared, first, second) = ("steel256128", "docks2refl_sfse", "drydockshed_sfse")
        default:
            return nil
        }
        guard let source = try archive.textureDictionary(named: first, cancellation: cancellation),
              let original = try NativeRenderWareTXD.decode(source).textures.first(where: { $0.lookupName == shared }) else { return nil }
        if let second {
            guard let comparison = try archive.textureDictionary(named: second, cancellation: cancellation),
                  let witness = try NativeRenderWareTXD.decode(comparison).textures.first(where: { $0.lookupName == shared }),
                  original == witness else { return nil }
        }
        return .init(source: source, dictionary: first + ".txd", names: [shared])
    }

    private static func stageModels(_ candidates: [Candidate], archive: NativeISOArchiveModel,
                                    sharedModelArchives: [String: NativeISOArchiveModel],
                                    collision: (records: [String: NativeISOArchiveModel.CollisionRecord], ambiguous: Set<String>),
                                    stage: URL, owners: inout StagedDictionaries, dictionaryHashesByName: inout [String: String],
                                    cancellation: NativeISOExtraction.Cancellation, progress: (String) -> Void) throws -> (accepted: [Model], refused: [Int: String]) {
        var accepted: [Model] = [], refused: [Int: String] = [:], visited = Set<Int>()
        var stored = 0, resident = 0
        for candidate in candidates where visited.insert(candidate.instance.modelID).inserted {
            try check(cancellation)
            let id = candidate.instance.modelID, definition = candidate.definition
            let name = definition.modelName.lowercased(), dictionary = definition.textureName.lowercased()
            guard let col = collision.records[name], !collision.ambiguous.contains(name) else { refused[id] = "Missing or ambiguous exact original collision"; continue }
            let payload = stage.appendingPathComponent("\(id).model")
            let sharedArchive = sharedModelArchives[name]
            let modelArchive = sharedArchive ?? archive
            do {
                guard col.byteCount <= 2 * 1024 * 1024 else { throw fail("Cell collision exceeds its source byte budget") }
                let collisionBytes = try col.load()
                let colliders = try NativeRenderWareCollision.decode(collisionBytes)
                guard colliders.count == 1, let collider = colliders.first, collider.name?.lowercased() == name,
                      collider.hasCollisionVolumes || collider.isAuthoredNonSolid else { throw fail("Cannot establish the original physical role of this model") }
                var hours: Section.Hours?
                if let on = definition.timeOn, let off = definition.timeOff {
                    // An IDE time window controls the draw. Original COL
                    // remains attached to the placement while it is nearby.
                    hours = .init(on: on, off: off)
                }
                progress("Converting \(definition.modelName) for the installed neighborhood…")
                let dff = try modelArchive.sourceClump(named: name, cancellation: cancellation)
                guard dff.count <= 4 * 1024 * 1024 else { throw fail("Original clump exceeds the local conversion budget") }
                let textureHash: String
                let supplementDigest: String?
                let dictionaryID: String
                let textures: NativeRenderWareTXD.TextureDictionary
                var dictionaryManifestDigest: String?
                if sharedArchive == nil, let known = dictionaryHashesByName[dictionary], let previous = owners.owners[known],
                   let installed = try owners.textures(for: known, in: stage, cancellation: cancellation) {
                    textureHash = previous.textureSHA256
                    supplementDigest = previous.textureSupplementSHA256
                    dictionaryID = known
                    textures = installed
                } else {
                    guard let txd = try modelArchive.textureDictionary(named: dictionary, cancellation: cancellation),
                          txd.count <= 4 * 1024 * 1024 else { throw fail("Missing or oversized original texture dictionary") }
                    let companion = try supplementalTexture(for: dictionary, archive: modelArchive, cancellation: cancellation)
                    textureHash = Section.digest(txd)
                    supplementDigest = companion?.record.sha256
                    dictionaryID = NativeISOModelInstallation.dictionaryIdentity(textureHash, supplement: supplementDigest)
                    if let installed = try owners.textures(for: dictionaryID, in: stage, cancellation: cancellation) {
                        textures = installed
                    } else {
                        let converted = try NativeISOModelInstallation.writeReceipt(dff: dff, txd: txd, to: payload,
                            modelPath: name + ".dff", texturePath: dictionary + ".txd", supplement: companion, cancellation: cancellation, standalone: false)
                        textures = converted.textures
                        dictionaryManifestDigest = converted.manifestDigest
                    }
                    if sharedArchive == nil { dictionaryHashesByName[dictionary] = dictionaryID }
                }
                let owner = owners.owners[dictionaryID]
                let (model, plan) = try NativeISOModelInstallation.prepareStatic(dff, textures: textures)
                let animation = try definition.animation.map { group -> (ObjectAnimation, Data) in
                    let key = group.lowercased()
                    guard let bytes = try modelArchive.animationBlock(named: key, cancellation: cancellation) else {
                        throw fail("Missing original object animation " + key)
                    }
                    let record = ObjectAnimation(group: key, bytes: bytes.count, sha256: Section.digest(bytes))
                    guard record.isValid else { throw fail("Invalid original object animation " + key) }
                    _ = try Section.RigidAnimation(original: bytes, group: key, name: name,
                        model: model, plan: plan, cancellation: cancellation)
                    return (record, bytes)
                }
                if owner != nil { try dff.write(to: payload, options: .withoutOverwriting) }
                let size = try payload.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                let required = size + collisionBytes.count + (animation?.0.bytes ?? 0)
                let runtime = plan.meshByteCount + (owner == nil ? textures.decodedByteCount : 0)
                guard (1...maxModelBytes).contains(size), required <= limit - stored, runtime <= limit - resident else { throw fail("Cell disk or resident model budget") }
                let collisionBounds = NativeWorldFootprint.physicalBounds(of: collider)
                guard !collider.hasCollisionVolumes || collisionBounds != nil else { throw fail("Invalid original collision extents") }
                let streaming = try Model.StreamingIndex(visualBounds: .init(plan: plan), collisionBounds: collisionBounds,
                                                         dictionaryManifestDigest: dictionaryManifestDigest)
                try collisionBytes.write(to: stage.appendingPathComponent("\(id).col"), options: .withoutOverwriting)
                if let animation {
                    try animation.1.write(to: stage.appendingPathComponent("\(id).ifp"), options: .withoutOverwriting)
                }
                let record = Model(id: id, name: definition.modelName, dictionary: definition.textureName, textureOwner: owner?.id ?? id,
                                   dataBytes: size, modelSHA256: Section.digest(dff), textureSHA256: textureHash, collisionBytes: collisionBytes.count,
                                   collisionSHA256: Section.digest(collisionBytes), collisionCollection: col.collection, ideFlags: definition.flags, hours: hours,
                                   textureSupplementSHA256: supplementDigest, streaming: streaming, animation: animation?.0)
                accepted.append(record)
                if owner == nil { owners.add(record, textures: textures) }
                stored += required; resident += runtime
            } catch NativeISOExtraction.Failure.cancelled { throw NativeISOExtraction.Failure.cancelled }
            catch {
                try check(cancellation)
                // Filesystem failures invalidate the transaction; content-specific
                // unsupported objects are retained as explicit placement omissions.
                if (error as NSError).domain == NSCocoaErrorDomain || (error as NSError).domain == NSPOSIXErrorDomain { throw error }
                let note = (error as? LocalizedError)?.errorDescription ?? String(describing: error)
                refused[id] = String(note.prefix(256))
                try? FileManager.default.removeItem(at: payload)
            }
        }
        return (accepted, refused)
    }

    private static func write(_ manifest: Manifest, avatar: Data?, stage: URL, target: URL,
                              cancellation: NativeISOExtraction.Cancellation) throws -> String {
        let file = try newReceipt(target)
        defer { try? file.close() }
        let id = try write(manifest, avatar: avatar, stage: stage, file: file, cancellation: cancellation)
        try file.synchronize()
        return id
    }

    private static func newReceipt(_ url: URL) throws -> FileHandle {
        let fd = Darwin.open(url.path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard fd >= 0 else { throw posixError() }
        return FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    }

    private static func stageLoadingArtwork(from iso: URL, into stage: URL,
                                            cancellation: NativeISOExtraction.Cancellation,
                                            report: ((LoadingArtwork) -> Void)?) throws -> ArtworkRecord? {
        let scratch = stage.appendingPathComponent("loading-artwork-source", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: scratch) }
        let source: Data? = try NativeISOExtraction.withCoordinatedRead(of: iso) { file in
            let archive = try NativeISOExtraction(source: file, cancellation: cancellation)
            let entries = archive.entries.filter { $0.path.lowercased() == LoadingArtwork.sourcePath }
            guard entries.count == 1, let entry = entries.first, entry.source == .cabinet,
                  (12...UInt64(LoadingArtwork.byteLimit)).contains(entry.bytes) else { return nil }
            try archive.extract(indices: [entry.index], to: scratch)
            return try Data(contentsOf: scratch.appendingPathComponent(entry.path))
        }
        guard let source, let artwork = try? LoadingArtwork(source: source) else { return nil }
        try source.write(to: stage.appendingPathComponent(LoadingArtwork.stageName), options: .withoutOverwriting)
        report?(artwork)
        return ArtworkRecord(bytes: source.count, sha256: Section.digest(source))
    }

    private static func stageDoorMarker(_ archive: NativeISOArchiveModel, stage: URL,
                                        cancellation: NativeISOExtraction.Cancellation) throws -> DoorMarkerRecord? {
        guard try archive.containsSourcePair(modelName: "diamond_3", textureName: "diamond") else { return nil }
        let pair = try archive.sourcePair(modelName: "diamond_3", textureName: "diamond", cancellation: cancellation)
        let marker = stage.appendingPathComponent(DoorMarkerRecord.filename)
        let converted = try NativeISOModelInstallation.writeReceipt(dff: pair.dff, txd: pair.txd, to: marker,
            modelPath: DoorMarkerRecord.modelPath, texturePath: DoorMarkerRecord.texturePath, cancellation: cancellation, standalone: false)
        let bytes = try marker.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        let record = DoorMarkerRecord(bytes: bytes, manifestDigest: converted.manifestDigest)
        guard record.isValid else { throw fail("Invalid original doorway marker receipt.") }
        return record
    }

    static func installedLoadingArtwork(in root: URL) throws -> LoadingArtwork? {
        struct Header: Decodable { let loadingArtwork: ArtworkRecord? }
        let url = root.appendingPathComponent(Section.receiptName)
        let fd = Darwin.open(url.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else { if errno == ENOENT { return nil }; throw posixError() }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? file.close() }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_size >= 44 else { return nil }
        guard try Section.exact(magic.count, from: file) == magic else { return nil }
        let count = try Section.exact(4, from: file).withUnsafeBytes { Int(UInt32(littleEndian: $0.loadUnaligned(as: UInt32.self))) }
        guard (1...ordinaryHeaderLimit).contains(count), Int64(44 + count) <= info.st_size else { return nil }
        let digest = try Section.exact(SHA256.Digest.byteCount, from: file), header = try Section.exact(count, from: file)
        guard digest.elementsEqual(SHA256.hash(data: header)) else { return nil }
        return try JSONDecoder().decode(Header.self, from: header).loadingArtwork?.read(from: file)
    }

    private static func writeIndex(_ header: Data, to file: FileHandle) throws {
        let count = withUnsafeBytes(of: UInt32(header.count).littleEndian) { Data($0) }
        for data in [magic, count, Data(SHA256.hash(data: header)), header] { try file.write(contentsOf: data) }
    }

    private static func write(_ manifest: Manifest, avatar: Data?, stage: URL, file: FileHandle,
                              cancellation: NativeISOExtraction.Cancellation) throws -> String {
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        let header = try encoder.encode(manifest)
        guard header.count <= (manifest.lodPacks == nil ? ordinaryHeaderLimit : headerLimit) else {
            throw fail("The cell index exceeds the metadata budget.")
        }
        try writeIndex(header, to: file)
        func appendResource(_ name: String, bytes: Int) throws {
            let url = stage.appendingPathComponent(name)
            let fd = Darwin.open(url.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
            guard fd >= 0 else { throw posixError() }
            let source = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
            defer { try? source.close() }
            var info = stat()
            guard fstat(fd, &info) == 0 else { throw posixError() }
            guard info.st_mode & S_IFMT == S_IFREG, info.st_size == Int64(bytes) else {
                throw fail("A converted original world resource has changed size.")
            }
            var remaining = bytes
            while remaining > 0 {
                try check(cancellation)
                let count = min(remaining, 512 * 1024)
                // FileHandle can autorelease the bridged buffer. Drain it
                // here so a multi-gigabyte install doesn't retain every read.
                try autoreleasepool {
                    try file.write(contentsOf: Section.exact(count, from: source))
                }
                remaining -= count
            }
        }
        if let artwork = manifest.loadingArtwork { try appendResource(LoadingArtwork.stageName, bytes: artwork.bytes) }
        for (name, bytes) in modelSources(in: manifest) { try appendResource(name, bytes: bytes) }
        if let avatar { try check(cancellation); try file.write(contentsOf: avatar) }
        for (name, bytes) in try supplementalSources(in: manifest) { try appendResource(name, bytes: bytes) }
        return Section.digest(header)
    }

    private static func modelSources(in manifest: Manifest) -> [(String, Int)] {
        manifest.models.flatMap { model -> [(String, Int)] in
            var files = [("\(model.id).model", model.dataBytes), ("\(model.id).col", model.collisionBytes)]
            if let animation = model.animation { files.append(("\(model.id).ifp", animation.bytes)) }
            return files
        }
    }

    private static func supplementalSources(in manifest: Manifest) throws -> [(String, Int)] {
        var parts: [(String, Int)] = []
        if let radar = manifest.radar { parts.append((NativeISORadarInstallation.stagedName, try NativeISORadarInstallation.payloadSize(radar))) }
        if let sounds = manifest.vehicleSounds { parts.append((VehicleSoundIndex.filename, try sounds.size())) }
        if let sounds = manifest.footSounds { parts.append(("original-foot-sounds", try sounds.size())) }
        if let hud = manifest.hud { parts.append((NativeOriginalGameplayHUD.filename, try hud.size())) }
        for part in manifest.roadPaths ?? [] { parts.append((part.filename, part.bytes)) }
        if let lod = manifest.lod { parts.append((NativeISOLODInstallation.filename, try lod.size())) }
        for (number, pack) in (manifest.lodPacks ?? []).enumerated() {
            parts.append((lodPackName(number), try pack.size()))
        }
        if let vehicle = manifest.vehicle { parts.append((NativeISOVehicleInstallation.stagedName, try vehicle.validatedSize())) }
        if let catalog = manifest.vehicleCatalog { parts.append((NativeISOVehicleInstallation.catalogStagedName, try catalog.validatedSize())) }
        if let catalog = manifest.weapons { parts.append((NativeISOWeaponModels.filename, try catalog.size())) }
        if let catalog = manifest.pedestrianCatalog {
            parts.append((catalog.stagedFilename, try catalog.validatedSize()))
        }
        if let marker = manifest.doorMarker { parts.append((DoorMarkerRecord.filename, marker.bytes)) }
        if let effects = manifest.originalParticles { parts.append((NativeOriginalParticleResources.filename, try effects.size())) }
        return parts
    }

    private static func releaseSources(of manifests: [Manifest], in stage: URL,
                                       cancellation: NativeISOExtraction.Cancellation) throws {
        for manifest in manifests {
            for (name, _) in modelSources(in: manifest) + (try supplementalSources(in: manifest)) {
                try check(cancellation)
                try removeOwnedFile(stage.appendingPathComponent(name))
            }
        }
    }

    private static func writeSectorPacks(_ sectors: [Manifest], stage: URL, cancellation: NativeISOExtraction.Cancellation,
                                         progress: (String) -> Void) throws -> (ids: [String], packs: [SectorPack]) {
        var ids: [String] = [], packs: [SectorPack] = []
        let total = (sectors.count + sectorsPerPack - 1) / sectorsPerPack
        for lower in stride(from: 0, to: sectors.count, by: sectorsPerPack) {
            try check(cancellation)
            progress("Saving installed world files \(packs.count + 1) of \(total)…")
            let url = stage.appendingPathComponent("sector-pack-\(packs.count)")
            let upper = min(lower + sectorsPerPack, sectors.count)
            let manifests = Array(sectors[lower..<upper])
            let marker = stage.appendingPathComponent("assembled-pack-\(packs.count)")
            let retained: (AssembledPack, SectorPack)?
            do {
                if try exists(marker) {
                    let record = try readAssemblyRecord(AssembledPack.self, from: marker, limit: 8_192)
                    let (pack, _) = try validateAssembledPack(record, count: manifests.count, at: url)
                    retained = (record, pack)
                } else {
                    retained = nil
                }
            } catch NativeISOExtraction.Failure.invalid {
                retained = nil
            }
            let record: AssembledPack
            let pack: SectorPack
            if let retained {
                (record, pack) = retained
            } else {
                if try exists(url) || exists(marker) {
                    // Keep the suspect pack and marker if its inputs are gone.
                    _ = try convertedFileStamps(in: manifests, stage: stage, cancellation: cancellation)
                    try removeOwnedFile(marker)
                }
                try removeOwnedFile(url)
                var replacement = try assemblePack(manifests, stage: stage, target: url, cancellation: cancellation)
                let (index, stamp) = try validateAssembledPack(replacement, count: manifests.count, at: url)
                replacement.fileStamp = stamp
                try saveAssemblyRecord(replacement, to: marker, limit: 8_192)
                (record, pack) = (replacement, index)
            }
            ids += record.ids
            packs.append(pack)
            // The pack and its index survive a retry before originals are reclaimed.
            try releaseSources(of: manifests, in: stage, cancellation: cancellation)
        }
        return (ids, packs)
    }

    private static func validateAssembledPack(_ record: AssembledPack, count: Int, at url: URL)
        throws -> (SectorPack, NativeRawResourceFileStamp) {
        let pack = SectorPack(digest: sectorPackDigest(record.ids[...], sizes: record.sizes), bytesPerSector: record.sizes)
        var info = stat()
        guard record.ids.count == count, record.ids.allSatisfy(NativeResourceManifest.validDigest),
              let window = try linkedSectors(ids: record.ids, packs: [pack]).first?.packed?.window,
              lstat(url.path, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_size == window.fileBytes else {
            throw fail("An assembled original world pack is incomplete.")
        }
        let current = NativeRawResourceFileStamp(info)
        if let previous = record.fileStamp, current != previous {
            throw fail("An assembled original world pack has changed.")
        }
        return (pack, current)
    }

    private static func assemblePack(_ manifests: [Manifest], stage: URL, target: URL,
                                     cancellation: NativeISOExtraction.Cancellation) throws -> AssembledPack {
        let file = try newReceipt(target)
        defer { try? file.close() }
        var ids: [String] = [], sizes: [Int] = []
        for manifest in manifests {
            try check(cancellation)
            try autoreleasepool {
                let start = try file.offset()
                ids.append(try write(manifest, avatar: nil, stage: stage, file: file, cancellation: cancellation))
                sizes.append(Int(try file.offset() - start))
            }
        }
        try file.synchronize()
        return AssembledPack(ids: ids, sizes: sizes)
    }

    private static func sectorPackDigest(_ ids: ArraySlice<String>, sizes: [Int]) -> String {
        let ordered = zip(ids, sizes).map { "\($0.0):\($0.1)\n" }.joined()
        return Section.digest(Data(ordered.utf8))
    }

    private static func linkedSectors(ids: [String], packs: [SectorPack]?) throws -> [LinkedSector] {
        guard let packs else { return ids.map { LinkedSector(id: $0, packed: nil) } }
        let expectedCount = (ids.count + sectorsPerPack - 1) / sectorsPerPack
        guard expectedCount > 0, packs.count == expectedCount, Set(packs.map(\.digest)).count == packs.count else {
            throw fail("Invalid packed world sector catalogue.")
        }
        var result: [LinkedSector] = []
        for (number, pack) in packs.enumerated() {
            let lower = number * sectorsPerPack, upper = min(lower + sectorsPerPack, ids.count)
            let sizes = pack.bytesPerSector
            guard sizes.count == upper - lower, sizes.allSatisfy({ (45...2 * 1024 * 1024 * 1024).contains($0) }),
                  pack.digest == sectorPackDigest(ids[lower..<upper], sizes: sizes) else {
                throw fail("Invalid packed world sector ranges.")
            }
            let bytes = sizes.reduce(0) { $0 + Int64($1) }
            var offset: UInt64 = 0
            for (id, size) in zip(ids[lower..<upper], sizes) {
                result.append(.init(id: id, packed: (pack.digest, number, .init(fileBytes: bytes, start: offset, bytes: Int64(size)))))
                offset += UInt64(size)
            }
        }
        return result
    }
    private static func sectorPackURL(_ digest: String, root: URL) -> URL {
        root.appendingPathComponent("walking-world-" + digest + ".zgtapack")
    }

    private static func adjacentURL(id: String, root: URL) -> URL { root.appendingPathComponent("walking-east-" + id + ".zgta") }
    private static func lodPackName(_ number: Int) -> String { NativeISOLODInstallation.filename + "-" + String(number) }

    static func loadAdjacent(id: String, primary: Section.Region, root: URL, pagingGeometry: Bool,
                             cancellation: NativeISOExtraction.Cancellation? = nil, progress: ((String) -> Void)? = nil,
                             onMissingExtension: ((Error) -> Void)?) throws -> Section.Region {
        guard NativeResourceManifest.validDigest(id), primary.adjacentReceiptID == id, primary.cells == [cell] else { throw fail("Invalid adjacent cell reference.") }
        var restored = primary
        var validatedGroups: PlacementGroups?
        let sectors = try linkedSectors(ids: [id] + primary.additionalReceiptIDs, packs: primary.sectorPacks)
        let dictionaries = primary.exteriorTileStartIndex == nil ? nil : TextureDictionaryCache()
        var coverage = CoverageMerge(primary)
        typealias Headers = NativeISOModelInstallation.PackManifestCache
        var openPack: (number: Int, input: FileHandle, pairs: Headers?, sectors: Headers?)?
        func saveHeaders() {
            openPack?.pairs?.persist()
            openPack?.sectors?.persist()
        }
        defer { saveHeaders() }
        for (index, link) in sectors.enumerated() {
            try check(cancellation)
            if primary.exteriorTileStartIndex != nil, index == 0 || (index + 1).isMultiple(of: 32) || index + 1 == sectors.count {
                progress?("Checking saved world sector \(index + 2) of \(sectors.count + 1)…")
            }
            do {
                let url = link.packed.map { sectorPackURL($0.digest, root: root) } ?? adjacentURL(id: link.id, root: root)
                try autoreleasepool {
                    if let pack = link.packed, openPack?.number != pack.number {
                        let input = try openCell(url)
                        var info = stat()
                        guard fstat(input.fileDescriptor, &info) == 0 else { throw posixError() }
                        guard info.st_mode & S_IFMT == S_IFREG, info.st_size == pack.window.fileBytes else {
                            throw fail("Unexpected packed world file size.")
                        }
                        saveHeaders()
                        openPack = nil
                        let pairs = pagingGeometry ? Headers(source: input, packDigest: pack.digest, slot: pack.number) : nil
                        let sectorHeaders = pagingGeometry ? Headers(source: input, packDigest: pack.digest, slot: pack.number, kind: .sectors) : nil
                        openPack = (pack.number, input, pairs, sectorHeaders)
                        // A paged reopen skips most model payloads. Prefetch just
                        // the first page of each index in this pack.
                        for next in sectors[index...].prefix(while: { $0.packed?.number == pack.number }) {
                            guard let window = next.packed?.window, sectorHeaders?.containsHeader(at: window.start) != true else { continue }
                            var advice = radvisory(ra_offset: off_t(window.start), ra_count: Int32(min(4096, window.bytes)))
                            _ = fcntl(input.fileDescriptor, F_RDADVISE, &advice)
                        }
                    }
                    if validatedGroups == nil {
                        validatedGroups = try PlacementGroups(primary.placementGroups ?? legacyGroups)
                    }
                    let adjacent = try readFile(url, expectedID: link.id, primary: restored, cancellation: cancellation,
                        pagingGeometry: pagingGeometry, window: link.packed?.window, dictionaries: dictionaries, published: true,
                        combineWithPrimary: false, packInput: link.packed == nil ? nil : openPack?.input,
                        validatedGroups: validatedGroups, pairHeaders: openPack?.pairs, sectorHeaders: openPack?.sectors)
                    try coverage.append(adjacent, to: &restored)
                }
            } catch NativeISOExtraction.Failure.cancelled {
                throw NativeISOExtraction.Failure.cancelled
            } catch {
                guard let onMissingExtension else { throw error }
                restored.discardStagedDictionaries()
                restored.unavailableSectorDescription = "Saved world sector \(index + 2) of \(sectors.count + 1) could not be opened. \(error.localizedDescription)"
                onMissingExtension(error)
                break
            }
        }
        coverage.finish(&restored)
        return restored
    }

    private static func openCell(_ url: URL) throws -> FileHandle {
        let fd = Darwin.open(url.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else { throw posixError() }
        return FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    }

    private static func readFile(_ url: URL, expectedID: String?, primary: Section.Region?, cancellation: NativeISOExtraction.Cancellation?,
                                 pagingGeometry: Bool, publishedLocation: URL? = nil, window: SectorWindow? = nil,
                                 dictionaries: TextureDictionaryCache? = nil, published: Bool = false,
                                 combineWithPrimary: Bool = true, packInput: FileHandle? = nil,
                                 validatedGroups: PlacementGroups? = nil,
                                 pairHeaders: NativeISOModelInstallation.PackManifestCache? = nil,
                                 sectorHeaders: NativeISOModelInstallation.PackManifestCache? = nil) throws -> Section.Region {
        let input = try packInput ?? openCell(url)
        var info = stat()
        guard fstat(input.fileDescriptor, &info) == 0 else { throw posixError() }
        guard info.st_mode & S_IFMT == S_IFREG, info.st_size > 0 else { throw fail("Unexpected installed cell file.") }
        if let window {
            guard info.st_size == window.fileBytes, window.start < UInt64(info.st_size),
                  window.bytes <= info.st_size - Int64(window.start) else { throw fail("Unexpected packed world file size.") }
            try input.seek(toOffset: window.start)
        }
        let headers = published && pagingGeometry && window != nil && expectedID != nil ? sectorHeaders : nil
        if headers == nil {
            guard try Section.exact(magic.count, from: input) == magic else { throw fail("Unexpected installed cell file.") }
        }
        let linkedLocations = expectedID == nil ? [] : [url] + [publishedLocation].compactMap { $0 }
        return try read(from: input, length: window?.bytes ?? info.st_size, cancellation: cancellation, expectedID: expectedID, primary: primary,
                        retainingDictionaries: true, pagingGeometry: pagingGeometry, linkedLocations: linkedLocations,
                        fileLength: info.st_size, headerOffset: window?.start ?? 0, dictionaries: dictionaries, published: published,
                        combineWithPrimary: combineWithPrimary, validatedGroups: validatedGroups, pairHeaders: pairHeaders, sectorHeaders: headers)
    }

    private static func sectorHeader(from input: FileHandle, offset: UInt64, length: Int64, expectedID: String?,
                                     cache: NativeISOModelInstallation.PackManifestCache?) throws -> (Data, Data) {
        func validate(_ read: (Int) throws -> Data) throws -> (Data, Data) {
            let prefix = try read(4 + SHA256.Digest.byteCount)
            let bytes = prefix.withUnsafeBytes { Int(UInt32(littleEndian: $0.loadUnaligned(as: UInt32.self))) }
            guard (1...headerLimit).contains(bytes), Int64(44 + bytes) <= length else { throw fail("Invalid geographic cell header size.") }
            let checksum = Data(prefix.dropFirst(4)), header = try read(bytes)
            let digest = SHA256.hash(data: header)
            guard checksum.elementsEqual(digest), expectedID.map({ $0 == digest.map { String(format: "%02x", $0) }.joined() }) ?? true else {
                throw fail("Installed cell index checksum mismatch.")
            }
            return (checksum, header)
        }
        let read = { try Section.exact($0, from: input) }
        if let cache, expectedID != nil {
            return try cache.resolve(from: input, offset: offset, fileSize: length, readSource: read) { read in
                guard try read(magic.count) == magic else { throw fail("Unexpected installed cell file.") }
                return try validate(read)
            }
        }
        return try validate(read)
    }

    /// Without a packed index cache the caller has already consumed the eight-byte magic.
    static func read(from input: FileHandle, length: Int64, cancellation: NativeISOExtraction.Cancellation?, expectedID: String? = nil,
                     primary: Section.Region? = nil, retainingDictionaries: Bool = false, pagingGeometry: Bool = false,
                     linkedLocations: [URL] = [], fileLength: Int64? = nil, headerOffset: UInt64 = 0,
                     dictionaries: TextureDictionaryCache? = nil, published: Bool = false,
                     combineWithPrimary: Bool = true, validatedGroups: PlacementGroups? = nil,
                     pairHeaders: NativeISOModelInstallation.PackManifestCache? = nil,
                     sectorHeaders: NativeISOModelInstallation.PackManifestCache? = nil) throws -> Section.Region {
        let (checksum, header) = try sectorHeader(from: input, offset: headerOffset, length: length, expectedID: expectedID,
                                                  cache: sectorHeaders)
        let bytes = header.count
        let value = try JSONDecoder().decode(Manifest.self, from: header)
        let water = try value.waterData.map { try NativeWorldWater(original: $0) }
        let environment = try value.timecycleData.map { try NativeWorldEnvironment(original: $0) }
        try value.population?.validate()
        let rails = try value.originalTrainTracks.map { try NativeTrainTracks(original: $0) }
        let secondary = primary != nil
        if let weather = value.originalWeather {
            guard !secondary, value.exteriorTiles != nil, environment != nil, weather.isValid else {
                throw fail("Invalid original regional weather tables.")
            }
        }
        let index = primary?.cells.count ?? 0
        let extra = value.additionalReceiptIDs ?? []
        let links = [value.adjacentReceiptID].compactMap { $0 } + extra
        // Only the primary owns the path map. A cached validation is valid
        // for that exact list; each secondary still verifies its own members.
        let groupPaths = primary?.placementGroups ?? value.placementGroups ?? legacyGroups
        let sourceGroups: PlacementGroups
        if secondary, let validatedGroups, validatedGroups.paths == groupPaths {
            sourceGroups = validatedGroups
        } else {
            sourceGroups = try PlacementGroups(groupPaths)
        }
        guard value.houseImportIssue.map({ !secondary && (1...200).contains($0.count) }) != false,
              value.houseReceipt.map({ !secondary && value.exteriorTiles != nil && value.houseImportIssue == nil && $0.isValid }) != false,
              value.barberReceipt.map({ !secondary && value.exteriorTiles != nil && $0.isValid }) != false,
              value.additionalInteriorReceipts.map({ receipts in
                  !secondary && value.exteriorTiles != nil && receipts.allSatisfy { key, receipt in
                      receipt.isValid && Section.OriginalInterior.additional.contains { $0.id == key }
                  }
              }) != false else {
            throw fail("Invalid original interior installation status.")
        }
        let expanding = index >= supportedCells.count
        let isExteriorTile = primary?.exteriorTileStartIndex.map { index >= $0 } ?? false
        let exteriorTile = isExteriorTile ? ExteriorTile.owner(of: value.cell.center) : nil
        let worldTiles = value.exteriorTiles ?? []
        guard value.exteriorTiles == nil || (!secondary && value.lasVenturasRoad == true &&
              (1...ExteriorTile.maximumCount).contains(worldTiles.count) && worldTiles.allSatisfy(\.valid) &&
              worldTiles == worldTiles.sorted() && Set(worldTiles).count == worldTiles.count) else {
            throw fail("Invalid original exterior sector plan.")
        }
        let coverage = primary?.plannedStreetCells ?? supportedCells
        let linkLimit = supportedCells.count + (value.placementGroups == nil ? 0 : maxAdditionalCells)
            + (value.airportRoad == true ? maxAirportCells : 0)
            + (value.waterfrontRoad == true ? maxWaterfrontCells : 0)
            + (value.airportRunway == true ? runwayCells.count : 0)
            + (value.airportAirfield == true ? airfieldCells.count : 0)
            + (value.countrysideRoad == true ? maxCountrysideCells : 0)
            + (value.airportRunwayMidfield == true ? 1 : 0)
            + (value.sanFierroRoad == true ? maxSanFierroCells : 0)
            + (value.lasVenturasRoad == true ? maxLasVenturasCells : 0)
            + worldTiles.count
        guard value.schema == 4, value.placementPath == path, coverage.indices.contains(index), value.cell == coverage[index],
              !expanding || primary?.placementGroups != nil, !secondary || value.placementGroups == nil,
              value.airportRoad == nil || (value.airportRoad == true && value.placementGroups != nil && !secondary),
              value.waterfrontRoad == nil || (value.waterfrontRoad == true && value.airportRoad == true),
              value.airportRunway == nil || (value.airportRunway == true && value.waterfrontRoad == true),
              value.airportAirfield == nil || (value.airportAirfield == true && value.airportRunway == true),
              value.countrysideRoad == nil || (value.countrysideRoad == true && value.airportAirfield == true),
              value.airportRunwayMidfield == nil || (value.airportRunwayMidfield == true && value.airportAirfield == true),
              value.sanFierroRoad == nil || (value.sanFierroRoad == true && value.airportRunwayMidfield == true && value.countrysideRoad == true),
              value.lasVenturasRoad == nil || (value.lasVenturasRoad == true && value.sanFierroRoad == true) else {
            throw fail("Invalid geographic position or placement groups for cell \(index + 1) of \(coverage.count).")
        }
        guard extra.isEmpty || value.adjacentReceiptID != nil, links.count < linkLimit,
              extra.allSatisfy(NativeResourceManifest.validDigest), Set(links).count == links.count,
              value.adjacentReceiptID.map(NativeResourceManifest.validDigest) ?? true else {
            throw fail("Invalid linked receipts for geographic cell \(index + 1), \(links.count) of \(linkLimit - 1) allowed links.")
        }
        if let packs = value.sectorPacks {
            guard !secondary, !worldTiles.isEmpty else { throw fail("Packed world files require a complete exterior index.") }
            _ = try linkedSectors(ids: links, packs: packs)
        }
        guard secondary ? (value.adjacentReceiptID == nil && value.sharedModels != nil && value.avatarBytes == 0 && value.waterData == nil && value.timecycleData == nil && value.roadPaths == nil && value.population == nil && rails == nil) : value.sharedModels == nil,
              (0...17 * 1024 * 1024).contains(value.avatarBytes),
              value.avatarBytes == 0 ? value.avatarSHA256 == nil : NativeResourceManifest.validDigest(value.avatarSHA256 ?? "") else {
            throw fail("Invalid avatar or shared-resource ownership in geographic cell \(index + 1).")
        }
        guard ((secondary ? 0 : 1)...maxPlacements).contains(value.models.count),
              ((isExteriorTile ? 0 : 1)...maxPlacements).contains(value.placements.count), value.omissions.count <= maxCandidates,
              !value.placements.isEmpty || !value.omissions.isEmpty else {
            throw fail("Invalid model, placement or omission counts for geographic cell \(index + 1): \(value.models.count), \(value.placements.count), \(value.omissions.count).")
        }
        let pathParts = value.roadPaths ?? []
        let areaIDs = pathParts.map(\.area)
        if let texture = value.waterSurfaceTexture {
            guard !secondary, value.waterData != nil, texture.hasValidLayout,
                  NativeResourceManifest.validDigest(texture.sourceSHA256) else {
                throw fail("Invalid installed original water surface texture.")
            }
        }
        let allowedAreas = value.countrysideRoad == true ? worldRoadAreas : value.airportRoad == true ? roadAreas : legacyRoadAreas
        guard areaIDs == areaIDs.sorted(), Set(areaIDs).count == areaIDs.count, Set(areaIDs).isSubset(of: allowedAreas),
              pathParts.allSatisfy({ (20...NativeOriginalPathArea.maximumBytes).contains($0.bytes) && NativeResourceManifest.validDigest($0.sha256) }) else {
            throw fail("Invalid installed road navigation catalog.")
        }
        let pathBytes = pathParts.reduce(0) { $0 + $1.bytes }
        var stored = 0, ids = Set<Int>()
        for m in value.models {
            guard (0...19_999).contains(m.id), ids.insert(m.id).inserted, (1...maxModelBytes).contains(m.dataBytes), (32...2 * 1024 * 1024).contains(m.collisionBytes),
                  (1...23).contains(m.name.utf8.count), (1...23).contains(m.dictionary.utf8.count), m.collisionCollection.hasSuffix(".col"),
                  NativeResourceManifest.validDigest(m.modelSHA256), NativeResourceManifest.validDigest(m.textureSHA256), NativeResourceManifest.validDigest(m.collisionSHA256),
                  m.textureSupplementSHA256.map(NativeResourceManifest.validDigest) ?? true, m.animation?.isValid ?? true else {
                throw fail("Invalid source model record in geographic cell.")
            }
            let charge = m.dataBytes + m.collisionBytes + (m.animation?.bytes ?? 0)
            guard charge <= limit - stored else { throw fail("Installed source model exceeds the geographic cell budget.") }
            if let paging = m.streaming {
                guard paging.visualBounds.isValid, paging.collisionBounds?.isValid ?? true,
                      (m.textureOwner == m.id) == (paging.dictionaryManifestDigest != nil),
                      paging.dictionaryManifestDigest.map(NativeResourceManifest.validDigest) ?? true else {
                    throw fail("Invalid original model streaming index.")
                }
            }
            stored += charge
        }
        guard value.vehicle == nil || value.vehicleCatalog == nil,
              value.pedestrianCatalog == nil || (!secondary && value.avatarBytes > 0),
              !secondary || (value.vehicle == nil && value.vehicleCatalog == nil && value.weapons == nil && value.radar == nil && value.vehicleSounds == nil && value.vehicleSoundIssue == nil && value.footSounds == nil && value.footSoundIssue == nil && value.hud == nil && value.hudIssue == nil && value.originalParticles == nil && value.particleIssue == nil) else {
            throw fail("Misplaced or conflicting original resource catalogs.")
        }
        guard value.loadingArtwork.map({ !secondary && $0.isValid }) ?? true else {
            throw fail("Misplaced or invalid original loading artwork.")
        }
        guard value.doorMarker.map({ !secondary && value.exteriorTiles != nil && $0.isValid }) ?? true else {
            throw fail("Misplaced or invalid original doorway marker.")
        }
        let vehicleBytes = try value.vehicleCatalog?.validatedSize() ?? value.vehicle?.validatedSize() ?? 0
        let pedestrianBytes = try value.pedestrianCatalog?.validatedSize() ?? 0
        let weaponBytes = try value.weapons?.size() ?? 0
        let radarBytes = try value.radar.map(NativeISORadarInstallation.payloadSize) ?? 0
        if let issue = value.vehicleSoundIssue {
            guard value.vehicleSounds == nil, !issue.isEmpty, issue.utf8.count <= 1024 else { throw fail("Invalid vehicle sound compatibility record.") }
        }
        let soundBytes = try value.vehicleSounds?.size() ?? 0
        if let issue=value.footSoundIssue {
            guard value.footSounds==nil,!issue.isEmpty,issue.utf8.count<=1024 else {throw fail("Invalid foot sound compatibility record.")}
        }
        let footBytes=try value.footSounds?.size() ?? 0
        if let issue=value.hudIssue {guard value.hud==nil,!issue.isEmpty,issue.utf8.count<=1024 else {throw fail("Invalid HUD compatibility record.")}}
        let hudBytes=try value.hud?.size() ?? 0
        if let issue = value.particleIssue {
            guard value.originalParticles == nil, !issue.isEmpty, issue.utf8.count <= 1024 else { throw fail("Invalid effect compatibility record.") }
        }
        let particleBytes = try value.originalParticles?.size() ?? 0
        guard particleBytes <= NativeOriginalParticleResources.maximumBytes else { throw fail("Installed effects exceed their budget.") }
        let lodRecords = value.lodPacks ?? [value.lod].compactMap { $0 }
        guard value.lodPacks == nil || (value.lod == nil && !lodRecords.isEmpty && lodRecords.count <= sourceGroups.paths.count),
              bytes <= ordinaryHeaderLimit || value.lodPacks != nil,
              lodRecords.isEmpty || (secondary && index == 1 + (primary?.additionalReceiptIDs.count ?? 0)) else {
            throw fail("Distant model catalog requires the final linked street section.")
        }
        let lodBytes = try lodRecords.reduce(0) { try $0 + $1.size() }
        let expected = magic.count + 4 + checksum.count + bytes + (value.loadingArtwork?.bytes ?? 0) +
            stored + value.avatarBytes + radarBytes + soundBytes + footBytes + hudBytes + pathBytes + lodBytes + vehicleBytes + weaponBytes +
            pedestrianBytes + (value.doorMarker?.bytes ?? 0) + particleBytes
        guard Int64(expected) == length else { throw fail("Geographic cell payload size mismatch.") }
        if let artwork = value.loadingArtwork {
            if published {
                // The loading view verifies this optional image separately.
                try input.seek(toOffset: input.offset() + UInt64(artwork.bytes))
            } else {
                _ = try artwork.read(from: input)
            }
        }
        var models: [Int: NativeRenderWareModel.Plan] = [:], owners: [String: DictionaryOwner] = [:]
        let physicalLength = fileLength ?? length
        let range: Range<UInt64>? = physicalLength == length ? nil : headerOffset..<(headerOffset + UInt64(length))
        let receiptFile: NativeISOModelInstallation.ReceiptFile?
        if !pagingGeometry { receiptFile = nil }
        else if linkedLocations.isEmpty || !lodRecords.isEmpty {
            // Keep the root and the shared distant-geometry catalog available
            // to an in-flight scene even if their directory entries move.
            receiptFile = try .init(file: input, length: physicalLength, sectorRange: range)
        }
        else {
            receiptFile = .init(linked: linkedLocations, length: physicalLength, signature: magic, digest: checksum,
                                headerOffset: headerOffset, sectorRange: range)
        }
        var modelPages: [Int: NativeISOModelInstallation.ModelPage] = [:]
        var dictionaryPages: [String: NativeISOModelInstallation.DictionaryPage] = [:]
        func dictionaryPage(for digest: String) -> NativeISOModelInstallation.DictionaryPage? {
            dictionaryPages[digest] ?? primary?.dictionaryPages[digest]
        }
        func dictionaryOwner(for digest: String) -> DictionaryOwner? {
            owners[digest] ?? primary?.stagedDictionaries[digest]
        }
        var cache = NativeISOModelInstallation.DictionaryCache()
        func textures(for digest: String) throws -> NativeRenderWareTXD.TextureDictionary? {
            if let page = dictionaryPage(for: digest) {
                if let dictionaries { return try dictionaries.resolve(page) }
                return try cache.resolve(page)
            }
            return dictionaryOwner(for: digest)?.textures
        }
        var collisions: [Int: NativeRenderWareCollision.Model] = [:], dictionaryIDs: [Int: String] = [:], resident = 0, names: [Int: String] = [:]
        var collisionPages: [Int: Section.CollisionPage] = [:]
        var tagModelIDs = Set<Int>()
        var visibilityHours: [Int: Section.Hours] = [:]
        var modelSourceIDs: [Int: String] = [:]
        var geometryIDs: [Int: String] = [:]
        var rigidAnimations: [Int: Section.RigidAnimation] = [:]
        for m in value.models {
            try check(cancellation)
            let offset = try input.offset()
            let collisionOffset = offset + UInt64(m.dataBytes)
            let saved = published && receiptFile != nil && m.animation == nil ? m.streaming : nil
            let modelPath = m.name.lowercased() + ".dff"
            let texturePath = m.dictionary.lowercased() + ".txd"
            var plan: NativeRenderWareModel.Plan?
            var animatedClump: NativeRenderWareDFF?
            var sharedClump: NativeISOModelInstallation.ModelPage.SharedClump?
            if m.textureOwner == m.id {
                guard dictionaryOwner(for: m.dictionaryID) == nil, dictionaryPage(for: m.dictionaryID) == nil else {
                    throw fail("Duplicate converted dictionary in installed cell.")
                }
                let manifest: NativeISOModelInstallation.Manifest
                if let digest = saved?.dictionaryManifestDigest {
                    manifest = try NativeISOModelInstallation.readManifest(from: input, fileSize: Int64(m.dataBytes),
                        modelPath: modelPath, texturePath: texturePath, expectedDigest: digest, cache: pairHeaders, offset: offset)
                } else {
                    let full = try NativeISOModelInstallation.readReceipt(from: input, fileSize: Int64(m.dataBytes),
                        modelPath: modelPath, texturePath: texturePath, cancellation: cancellation)
                    if let digest = m.streaming?.dictionaryManifestDigest, full.manifestDigest != digest {
                        throw fail("Installed pair differs from the verified geographic manifest.")
                    }
                    manifest = full.manifest
                    if receiptFile != nil {
                        if let dictionaries { dictionaries.remember(full.textures, for: m.dictionaryID) }
                        else { cache.remember(full.textures, for: m.dictionaryID) }
                    } else {
                        owners[m.dictionaryID] = .init(modelID: m.id, textures: full.textures)
                    }
                    plan = full.plan
                    if m.animation != nil { animatedClump = full.model }
                    resident += full.textures.decodedByteCount
                }
                guard manifest.modelSHA256 == m.modelSHA256, manifest.textureSHA256 == m.textureSHA256,
                      manifest.supplement?.sha256 == m.textureSupplementSHA256 else { throw fail("Original model or dictionary identity mismatch.") }
                if let receiptFile {
                    dictionaryPages[m.dictionaryID] = .init(modelID: m.id, file: receiptFile, offset: offset, bytes: m.dataBytes, manifest: manifest)
                }
            } else {
                let ownerID = dictionaryPage(for: m.dictionaryID)?.modelID ?? dictionaryOwner(for: m.dictionaryID)?.modelID
                guard m.dataBytes <= 4 * 1024 * 1024, ownerID == m.textureOwner else { throw fail("Unresolved installed texture dictionary reference.") }
                if saved == nil {
                    guard let dictionary = try textures(for: m.dictionaryID) else { throw fail("Unresolved installed texture dictionary reference.") }
                    let clump = try Section.exact(m.dataBytes, from: input)
                    guard Section.digest(clump) == m.modelSHA256 else { throw fail("Installed shared-dictionary clump checksum mismatch.") }
                    let (model, prepared) = try NativeISOModelInstallation.prepareStatic(clump, textures: dictionary)
                    if m.animation != nil { animatedClump = model }
                    plan = prepared
                }
                if let receiptFile {
                    sharedClump = .init(file: receiptFile, offset: offset, bytes: m.dataBytes, sha256: m.modelSHA256)
                }
            }
            let bounds: NativeRenderWareModel.Bounds?
            let physicalBounds: NativeWorldFootprint.Bounds?
            if let saved {
                // Publication already checked every block and its computed bounds.
                // A reopened scene verifies each payload again when it streams in.
                try input.seek(toOffset: collisionOffset + UInt64(m.collisionBytes))
                bounds = saved.visualBounds
                physicalBounds = saved.collisionBounds
            } else {
                let raw = try Section.exact(m.collisionBytes, from: input)
                guard Section.digest(raw) == m.collisionSHA256 else { throw fail("Installed COL record checksum mismatch.") }
                let decoded = try NativeRenderWareCollision.decode(raw)
                guard decoded.count == 1, let collider = decoded.first, collider.name?.lowercased() == m.name.lowercased(),
                      collider.hasCollisionVolumes || collider.isAuthoredNonSolid else { throw fail("COL model identity or physical role mismatch.") }
                physicalBounds = NativeWorldFootprint.physicalBounds(of: collider)
                if receiptFile != nil || m.streaming != nil {
                    guard !collider.hasCollisionVolumes || physicalBounds != nil else { throw fail("Invalid physical extents in an original collision page.") }
                }
                bounds = try plan.flatMap { plan in
                    if receiptFile == nil, m.streaming == nil { return nil }
                    return try NativeRenderWareModel.Bounds(plan: plan)
                }
                if let paging = m.streaming {
                    guard paging.collisionBounds == physicalBounds else {
                        throw fail("Original collision bounds differ for \(m.name) (\(m.id)).")
                    }
                    guard let bounds, bounds.matchesStreamingBounds(paging.visualBounds) else {
                        throw fail("Original visual bounds differ for \(m.name) (\(m.id)).")
                    }
                }
                collisions[m.id] = collider
            }
            if let animation = m.animation {
                let raw = try Section.exact(animation.bytes, from: input)
                guard Section.digest(raw) == animation.sha256, let animatedClump, let plan else {
                    throw fail("Installed original object animation checksum or binding mismatch.")
                }
                rigidAnimations[m.id] = try .init(original: raw, group: animation.group, name: m.name.lowercased(),
                    model: animatedClump, plan: plan, cancellation: cancellation)
            }
            if let receiptFile {
                collisionPages[m.id] = .init(file: receiptFile, offset: collisionOffset, bytes: m.collisionBytes,
                    sha256: m.collisionSHA256, name: m.name, bounds: physicalBounds)
            }
            if let dictionary = dictionaryPage(for: m.dictionaryID) {
                guard let bounds else { throw fail("Missing original model bounds.") }
                modelPages[m.id] = .init(dictionary: dictionary, texturePath: texturePath, clump: sharedClump, bounds: bounds)
            } else {
                guard let plan else { throw fail("Missing original model payload.") }
                models[m.id] = plan
            }
            resident += plan?.meshByteCount ?? 0
            guard resident <= limit else { throw fail("Installed cell exceeds its resident resource bound.") }
            if let hours = m.hours {
                guard hours.valid else { throw fail("Invalid timed decoration in installed cell.") }
                visibilityHours[m.id] = hours
            }
            if (m.ideFlags ?? 0) & 0x100000 != 0 { tagModelIDs.insert(m.id) }
            geometryIDs[m.id] = m.modelSHA256
            modelSourceIDs[m.id] = m.sourceID
            dictionaryIDs[m.id] = m.dictionaryID; names[m.id] = m.name
        }
        if let primary, let shared = value.sharedModels {
            guard shared.count <= maxPlacements - ids.count, ids.allSatisfy({ primary.modelSourceIDs[$0] == nil }) else { throw fail("Duplicate or excessive adjacent cell resources.") }
            for (id, digest) in shared {
                let collisionPage = primary.collisionPages[id]
                let residentCollision = primary.collisions[id]
                guard primary.modelSourceIDs[id] == digest, primary.models[id] != nil || primary.modelPages[id] != nil,
                      let name = residentCollision?.name ?? collisionPage?.name,
                      let dictionary = primary.textureDictionaryIDs[id] else { throw fail("Adjacent cell resource differs from its primary source.") }
                ids.insert(id); models[id] = primary.models[id]; modelPages[id] = primary.modelPages[id]
                collisionPages[id] = collisionPage
                collisions[id] = residentCollision; dictionaryIDs[id] = dictionary; modelSourceIDs[id] = digest; names[id] = name
                geometryIDs[id] = primary.geometryIDs[id]
                rigidAnimations[id] = primary.rigidAnimations[id]
                visibilityHours[id] = primary.visibilityHours[id]
                if primary.tagModelIDs.contains(id) { tagModelIDs.insert(id) }
            }
        }
        func collision(for id: Int) throws -> NativeRenderWareCollision.Model? {
            if let model = collisions[id] { return model }
            guard let page = collisionPages[id], page.bounds != nil else { return nil }
            let model = try page.model()
            collisions[id] = model
            return model
        }
        var sourceIDs = Set<Section.Source>(), sources: [Section.Source] = [], instances: [Instance] = []
        for placed in value.placements {
            guard let name = names[placed.id], sourceGroups.valid(placed.source),
                  sourceGroups.accepts(placed.source.sourcePath, in: value.cell, expanding: expanding),
                  sourceIDs.insert(placed.source).inserted,
                  Instance.visibleInExterior(interiorFlags: placed.interior), (-1..<65_536).contains(placed.lod) else {
                throw fail("Invalid or duplicate installed placement provenance.")
            }
            let instance = Instance(modelID: placed.id, modelName: name, interiorFlags: placed.interior, position: placed.position, rotation: placed.rotation, lodIndex: placed.lod)
            let matrix = try instance.worldTransform(), delta = placed.position - value.cell.center
            if let exteriorTile, ExteriorTile.owner(of: instance.position) != exteriorTile {
                throw fail("Original placement belongs to a different exterior sector.")
            }
            if delta.x * delta.x + delta.y * delta.y > value.cell.radius * value.cell.radius {
                guard let model = try collision(for: placed.id),
                      NativeWorldFootprint.overlaps(model: model, transform: matrix, cell: value.cell) else { throw fail("Installed placement has no physical overlap with its cell.") }
            }
            instances.append(instance); sources.append(placed.source)
        }
        if expanding && !isExteriorTile {
            let point = value.cell.center
            let anchor = Section.Cell(center: point, radius: 0)
            let supportsNode = try instances.contains { instance in
                let transform = try instance.worldTransform()
                if let bounds = collisionPages[instance.modelID]?.bounds,
                   !NativeWorldFootprint.overlaps(bounds: bounds, transform: transform, cell: anchor) { return false }
                guard let model = try collision(for: instance.modelID), model.hasCollisionVolumes else { return false }
                return NativeWorldFootprint.supportsRoadNode(point, model: model, transform: transform)
            }
            guard supportsNode else { throw fail("Installed cross-district road is missing original floor.") }
        }
        if value.cell == centralArrival {
            guard let floor = sources.firstIndex(of: centralFloor), instances[floor].modelID == 4103,
                  names[4103]?.lowercased() == "staples_lan" else { throw fail("Installed Los Santos arrival floor is missing.") }
        }
        if let road = easternRoads.first(where: { $0.cell == value.cell }) {
            guard let index = sources.firstIndex(of: road.source), instances[index].modelID == road.modelID,
                  instances[index].position == road.cell.center,
                  try collision(for: road.modelID)?.isAuthoredNonSolid == false else {
                throw fail("Installed eastern road \(road.modelID) is missing its original placement or collision.")
            }
        }
        guard Set(instances.map(\.modelID)) == ids, value.omissions.allSatisfy({ sourceGroups.valid($0.source) && !sourceIDs.contains($0.source) && !$0.reason.isEmpty && $0.reason.utf8.count <= 1024 }) else { throw fail("Installed geographic coverage disagrees with its model catalogue.") }
        let avatar = value.avatarBytes > 0 ? try Section.exact(value.avatarBytes, from: input) : nil
        guard avatar.map(Section.digest) == value.avatarSHA256 else { throw fail("Geographic cell avatar checksum mismatch.") }
        let radar = try value.radar.map { try NativeISORadarInstallation.restore($0, from: input, cancellation: cancellation) } ?? [:]
        let vehicleSounds = try value.vehicleSounds.map { record in
            try check(cancellation)
            let bytes = try Section.exact(soundBytes, from: input)
            guard Section.digest(bytes) == record.sha256 else { throw fail("Installed vehicle sounds failed checksum verification.") }
            return try NativeOriginalVehicleSFX.decode(bytes)
        }
        let footSounds=try value.footSounds.map { record in
            try check(cancellation)
            let bytes=try Section.exact(footBytes,from:input)
            guard Section.digest(bytes)==record.sha256 else {throw fail("Installed foot sounds failed checksum verification.")}
            return try NativeOriginalFootSFX.decode(bytes)
        }
        let vehicles: NativeISOVehicleInstallation.Installed
        let originalHUD=try value.hud.map { record in
            try check(cancellation)
            let bytes=try Section.exact(hudBytes,from:input)
            guard Section.digest(bytes)==record.sha256 else {throw fail("Installed HUD failed checksum verification.")}
            return try NativeOriginalGameplayHUD.decode(bytes)
        }
        let pathAreas = try pathParts.map { part -> NativeOriginalPathArea in
            try check(cancellation)
            let data = try Section.exact(part.bytes, from: input)
            guard Section.digest(data) == part.sha256 else { throw fail("Installed road navigation checksum mismatch.") }
            return try NativeOriginalPathArea(data: data, expectedArea: UInt16(part.area))
        }
        let roadPaths = pathAreas.isEmpty ? nil : try NativeOriginalPathGraph(areas: pathAreas)
        let plannedStreetCells: [Section.Cell]?
        let exteriorTileStartIndex: Int?
        if value.placementGroups != nil {
            let corridor = try plannedCoverage(graph: roadPaths, includeAirport: value.airportRoad == true,
                                            includeWaterfront: value.waterfrontRoad == true,
                                            includeRunway: value.airportRunway == true, includeAirfield: value.airportAirfield == true,
                                            includeCountryside: value.countrysideRoad == true,
                                            includeRunwayMidfield: value.airportRunwayMidfield == true,
                                            includeSanFierro: value.sanFierroRoad == true,
                                            includeLasVenturas: value.lasVenturasRoad == true)
            let cells = corridor + worldTiles.map(\.cell)
            guard cells.count > supportedCells.count, links.count == cells.count - 1 else {
                throw fail("Original city route disagrees with the installed cell order.")
            }
            plannedStreetCells = cells
            exteriorTileStartIndex = worldTiles.isEmpty ? nil : corridor.count
        } else {
            plannedStreetCells = nil
            exteriorTileStartIndex = nil
        }
        var lodAssets: [Section.Source: NativeISOLODInstallation.Asset] = [:]
        if !lodRecords.isEmpty {
            var near: [Section.Source:Instance] = [:]
            if let primary { near = Dictionary(uniqueKeysWithValues: zip(primary.sources, primary.instances)) }
            for (source, row) in zip(sources, instances) { near[source] = row }
            let loadedDictionaries = (primary?.textureDictionaryIDs ?? [:]).merging(dictionaryIDs) { first, _ in first }
            let loadedHours = (primary?.visibilityHours ?? [:]).merging(visibilityHours) { first, _ in first }
            let source = try receiptFile ?? NativeISOModelInstallation.ReceiptFile(file: input, length: physicalLength, sectorRange: range)
            var packPaths = Set<String>()
            for pack in lodRecords {
                let standalone = pack.standalone ?? []
                guard pack.links.allSatisfy({ sourceGroups.valid($0.child) && sourceGroups.valid($0.parent) }),
                      standalone.allSatisfy({ sourceGroups.valid($0.source) }) else {
                    throw fail("Unexpected source member in an installed detail link.")
                }
                if value.lodPacks != nil {
                    let paths = Set(pack.links.map(\.parent.sourcePath) + pack.omissions.map(\.source.sourcePath) + standalone.map(\.source.sourcePath))
                    guard paths.count == 1, let path = paths.first, packPaths.insert(path).inserted else {
                        throw fail("An original detail catalog pack has conflicting placement groups.")
                    }
                }
                let decoded = try autoreleasepool {
                    try NativeISOLODInstallation.restore(pack, from: input, receipt: source, originalDictionary: { key in
                        if let page = dictionaryPage(for: key) { return .installed(page) }
                        return dictionaryOwner(for: key).map { .legacy($0.textures) }
                    }, near: near, nearDictionaries: loadedDictionaries, nearHours: loadedHours,
                       cancellation: cancellation, published: published && pagingGeometry)
                }
                guard Set(lodAssets.keys).isDisjoint(with: decoded.keys) else {
                    throw fail("An original detail catalog repeats a near placement.")
                }
                lodAssets.merge(decoded) { first, _ in first }
            }
        }
        if let catalog = value.vehicleCatalog {
            let source = try receiptFile ?? NativeISOModelInstallation.ReceiptFile(file: input, length: physicalLength, sectorRange: range)
            vehicles = try NativeISOVehicleInstallation.restoreCatalog(catalog, from: input, receipt: source,
                                                                       verifyAllSources: !published, cancellation: cancellation)
        } else if let legacy = value.vehicle {
            vehicles = .init(resident: [411: try NativeISOVehicleInstallation.restore(legacy, from: input, cancellation: cancellation)])
        } else { vehicles = .init() }
        let weapons = try value.weapons.map {
            try NativeISOWeaponModels.restore($0, from: input, cancellation: cancellation)
        } ?? NativeISOWeaponModels.Installed()
        let pedestrians: [Int: NativeISOAvatarInstallation.PedestrianPage] = try value.pedestrianCatalog.map { catalog in
            let source = try receiptFile ?? NativeISOModelInstallation.ReceiptFile(file: input, length: physicalLength, sectorRange: range)
            return try NativeISOAvatarInstallation.restorePedestrians(catalog, input: input, reading: { try source.read($0, at: $1) },
                                                                         verifyAllSources: !published, cancellation: cancellation)
        } ?? [:]
        let doorMarker = try value.doorMarker.map { record in
            let asset = try NativeISOModelInstallation.readReceipt(from: input, fileSize: Int64(record.bytes),
                modelPath: DoorMarkerRecord.modelPath, texturePath: DoorMarkerRecord.texturePath, cancellation: cancellation)
            guard asset.manifestDigest == record.manifestDigest else { throw fail("Original doorway marker identity changed.") }
            return asset.plan
        }
        let localGenerators = value.parkedGenerators ?? []
        let offshoreGenerators = value.offshoreBoatGenerators ?? []
        let generators = localGenerators + offshoreGenerators
        let boatIDs = offshoreBoatModels(from: value.vehicleCatalog)
        guard generators.count <= maxCandidates, Set(generators.map(\.source)).count == generators.count,
              offshoreGenerators.isEmpty || (!secondary && value.sectorPacks != nil && water != nil),
              offshoreGenerators.allSatisfy({ row in
                  sourceGroups.valid(row.source) && row.source.sourcePath.hasSuffix(".ipl") && !row.source.sourcePath.contains("/") &&
                      row.car.headingRadians.isFinite && isOffshoreBoat(row.car, models: boatIDs)
              }),
              localGenerators.allSatisfy({ row in
                  let car = row.car
                  return sourceGroups.valid(row.source) && sourceGroups.accepts(row.source.sourcePath, in: value.cell, expanding: expanding) &&
                      row.source.sourcePath.hasSuffix(".ipl") && !row.source.sourcePath.contains("/") &&
                      car.position.z.isFinite && car.headingRadians.isFinite && car.modelID >= -1 &&
                      contains(position: car.position, cell: value.cell)
              }) else { throw fail("Invalid original parked vehicle source.") }
        let originalParticles = try value.originalParticles.map { record in
            try check(cancellation)
            let bytes = try Section.exact(particleBytes, from: input)
            guard Section.digest(bytes) == record.sha256 else { throw fail("Installed effects failed checksum verification.") }
            return try NativeOriginalParticleResources.decode(bytes)
        }
        let lodOmissions = lodRecords.flatMap(\.omissions)
        guard lodOmissions.allSatisfy({ sourceGroups.valid($0.source) && $0.source.sourcePath.contains("/") }) else {
            throw fail("Unknown original source for omitted distant geometry.")
        }
        let detailedParents = Set(lodOmissions.map(\.source))
        let omissions = value.omissions.filter { !detailedParents.contains($0.source) } + lodOmissions
        let keepOwners = retainingDictionaries && (primary.map { index < 1 + $0.additionalReceiptIDs.count } ?? (value.adjacentReceiptID != nil))
        let residentCollisions = collisions.filter { collisionPages[$0.key] == nil }
        var section = Section.Region(placementPath: path, models: models, instances: instances, sourceSlots: Array(instances.indices), collisions: residentCollisions,
                                     walkingAvatarReceipt: avatar, sources: sources, cell: value.cell, skipped: omissions,
                                     textureDictionaryIDs: dictionaryIDs, water: water, environment: environment, roadPaths: roadPaths, tagModelIDs: tagModelIDs, visibilityHours: visibilityHours, lodBySource: lodAssets, modelSourceIDs: modelSourceIDs, geometryIDs: geometryIDs,
                                     adjacentReceiptID: value.adjacentReceiptID, additionalReceiptIDs: extra, parkedGenerators: generators, originalHUD: originalHUD, hudIssue:value.hudIssue, installedFootSFX: footSounds, footSoundIssue: value.footSoundIssue, installedVehicleSFX: vehicleSounds, vehicleSoundIssue: value.vehicleSoundIssue, installedVehicles: vehicles.resident, vehiclePages: vehicles.pages, weaponAssets: weapons, radarTiles: radar, stagedDictionaries: keepOwners ? owners : [:])
        if let sourceID=value.originalSourceID {
            guard NativeResourceManifest.validDigest(sourceID) else{throw fail("Invalid original source identity in the installed world.")}
            section.originalSourceID=sourceID
        }
        section.originalParticles = originalParticles
        section.particleIssue = value.particleIssue
        section.modelPages = modelPages
        section.population = value.population
        section.houseImportIssue = value.houseImportIssue
        section.houseReceipt = value.houseReceipt
        section.barberReceipt = value.barberReceipt
        section.additionalInteriorReceipts = value.additionalInteriorReceipts ?? [:]
        section.doorMarker = doorMarker
        section.originalTrainTracks = rails
        section.pedestrianPages = pedestrians
        section.pedestrianHeadingRates = value.pedestrianCatalog?.headingRates?.degrees ?? [:]
        section.pedestrianTypes = value.pedestrianCatalog?.types?.values ?? [:]
        section.pedestrianFemaleActivity = value.pedestrianCatalog?.types?.femaleActivity ?? [:]
        section.rigidAnimations = rigidAnimations
        section.collisionPages = collisionPages
        if keepOwners { section.dictionaryPages = dictionaryPages }
        section.placementGroups = value.placementGroups
        section.plannedStreetCells = plannedStreetCells
        section.exteriorTileStartIndex = exteriorTileStartIndex
        section.sectorPacks = value.sectorPacks
        section.waterSurfaceTexture = value.waterSurfaceTexture
        section.originalWeather = value.originalWeather
        if let zones = value.cullZones {
            guard zones.count <= 1300, zones.allSatisfy(\.isValid) else { throw fail("Invalid installed original weather zones.") }
            section.cullZones = zones
        }
        guard combineWithPrimary, var combined = primary else { return section }
        var merger = CoverageMerge(combined)
        try merger.append(section, to: &combined)
        merger.finish(&combined)
        return combined
    }

    // Keep the previous source indexes for the entire checked sector sequence.
    // Every sector is checked before changing the merged world.
    private struct CoverageMerge {
        private var slots: [Section.Source:Int]
        private var cars: [Section.Source:NativeWorldStreamIPL.CarGenerator]
        private var omissions: [Section.Omission]
        private var appended = false

        init(_ region: Section.Region) {
            slots = Dictionary(uniqueKeysWithValues: region.sources.enumerated().map { ($0.element, $0.offset) })
            cars = Dictionary(uniqueKeysWithValues: region.parkedGenerators.map { ($0.source, $0.car) })
            omissions = Array(region.skipped.reversed())
        }

        mutating func append(_ sector: Section.Region, to region: inout Section.Region) throws {
            var placements: [(Section.Source, Instance)] = []
            for (source, instance) in zip(sector.sources, sector.instances) {
                if let existing = slots[source] {
                    let row = region.instances[existing]
                    guard row.modelID == instance.modelID, row.position == instance.position, row.rotation == instance.rotation,
                          row.lodIndex == instance.lodIndex, row.interiorFlags == instance.interiorFlags else {
                        throw fail("Conflicting overlapping IPL placement.")
                    }
                } else { placements.append((source, instance)) }
            }
            var generators: [Section.ParkedGenerator] = []
            for row in sector.parkedGenerators {
                if let prior = cars[row.source] {
                    guard prior == row.car else { throw fail("Conflicting overlapping original car generator.") }
                } else { generators.append(row) }
            }
            for (index, row) in placements.enumerated() { slots[row.0] = region.instances.count + index }
            for row in generators { cars[row.source] = row.car }
            omissions.append(contentsOf: sector.skipped.reversed())
            region.appendVerifiedSector(sector, placements: placements, generators: generators)
            appended = true
        }

        func finish(_ region: inout Section.Region) {
            guard appended else { return }
            let visualParents = Set(region.lodBySource.values.map(\.source))
            var seen = Set<Section.Source>()
            region.finishCoverage(omissions: omissions.reversed().filter {
                slots[$0.source] == nil && !visualParents.contains($0.source) && seen.insert($0.source).inserted
            })
        }
    }

    private static func offshoreBoatModels(from catalog: NativeISOVehicleInstallation.Catalog?) -> Set<Int> {
        Set((catalog?.cars ?? []).compactMap { $0.descriptor?.sourceClass == "boat" ? $0.modelID : nil })
    }

    private static func isOffshoreBoat(_ car: NativeWorldStreamIPL.CarGenerator, models: Set<Int>) -> Bool {
        let point = car.position
        guard point.x.isFinite, point.y.isFinite, point.z.isFinite, models.contains(car.modelID) else { return false }
        let extent = max(abs(point.x), abs(point.y))
        return extent > NativeWorldWater.coastBoundary && extent <= NativeWorldWater.oceanBoundary
    }

    private static func contains(position: SIMD3<Float>, cell: Section.Cell) -> Bool {
        let dx = position.x - cell.center.x, dy = position.y - cell.center.y
        return dx * dx + dy * dy <= cell.radius * cell.radius
    }

    private static func posixError() -> NSError { NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
}
