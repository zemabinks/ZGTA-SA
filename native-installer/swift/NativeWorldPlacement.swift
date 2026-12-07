// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import simd

/// Native reader for the PC game's text object definitions and INST placements.
/// The local ordinal of each INST row is its LOD address, including duplicate placements.
enum NativeWorldPlacement {
    struct Definition: Equatable {
        let modelID: Int
        let modelName: String
        let textureName: String
        let drawDistances: [Float]
        let flags: UInt32
        let animation: String?
        let timeOn: Int?
        let timeOff: Int?
    }

    struct Instance: Equatable {
        let modelID: Int
        let modelName: String?
        let interiorFlags: UInt32
        let position: SIMD3<Float>
        let rotation: SIMD4<Float>
        let lodIndex: Int
        var interior: UInt8 { UInt8(truncatingIfNeeded: interiorFlags) }
        var isVisibleInExterior: Bool { isVisible(in: 0) }

        func isVisible(in area: UInt8) -> Bool { interior == area || interior == 13 }

        static func visibleInExterior(interiorFlags: UInt32) -> Bool {
            let area = UInt8(truncatingIfNeeded: interiorFlags)
            // The original area test admits area 13 in every area, including
            // the exterior. Keep the source flags intact for IPL provenance.
            return area == 0 || area == 13
        }

        func worldTransform() throws -> simd_float4x4 {
            let norm = simd_length_squared(rotation)
            guard norm.isFinite, norm > 0, position.x.isFinite, position.y.isFinite, position.z.isFinite else {
                throw invalid("Invalid transform for model \(modelID).")
            }
            // IPLs store the inverse rotation from model space to GTA world space.
            // The classic placement loader uses heading-only storage for upright objects.
            let tilted = max(abs(rotation.x), abs(rotation.y)) > 0.05 ||
                         (interiorFlags & 0x200 != 0 && rotation.x != 0 && rotation.y != 0)
            let orientation: simd_quatf
            if tilted {
                orientation = simd_quatf(vector: rotation / sqrt(norm)).conjugate
            } else {
                let angle = 2 * acos(max(-1, min(1, rotation.w)))
                orientation = simd_quatf(angle: rotation.z < 0 ? angle : -angle, axis: SIMD3(0, 0, 1))
            }
            var transform = simd_float4x4(orientation)
            transform.columns.3 = SIMD4(position, 1)
            return transform
        }
    }

    struct EntryExit: Codable, Equatable {
        let entrance: SIMD3<Float>
        let entranceAngle: Float
        let entranceSize: SIMD2<Float>
        let exit: SIMD3<Float>
        let exitHeadingDegrees: Float
        let destinationArea: UInt8
        let flags: UInt32
        let name: String
        let sky: UInt8
        let pedestrians: UInt8
        let opensAt: UInt8
        let closesAt: UInt8
    }

    /// Original CULL attributes use quantized horizontal axes and absolute
    /// vertical limits. Mirror records belong to a different namespace.
    struct CullZone: Codable, Equatable {
        let corner: SIMD2<Int16>
        let first: SIMD2<Int16>
        let second: SIMD2<Int16>
        let bottom: Int16
        let top: Int16
        let flags: UInt16

        var isValid: Bool {
            flags != 0 && flags & 0x880 == 0 && bottom < top &&
                first != .zero && second != .zero
        }

        func contains(_ point: SIMD3<Float>) -> Bool {
            guard isValid, point.x.isFinite, point.y.isFinite, point.z.isFinite,
                  point.z > Float(bottom), point.z < Float(top) else { return false }
            let offset = SIMD2(point.x - Float(corner.x), point.y - Float(corner.y))
            let a = SIMD2(Float(first.x), Float(first.y)), b = SIMD2(Float(second.x), Float(second.y))
            let x = simd_dot(a, offset), y = simd_dot(b, offset)
            return x >= 0 && x <= simd_length_squared(a) && y >= 0 && y <= simd_length_squared(b)
        }

        static func suppressesRain(_ zones: [CullZone], camera: SIMD3<Float>, player: SIMD3<Float>) -> Bool {
            guard zones.count <= 1300 else { return false }
            for zone in zones {
                guard zone.flags & UInt16(8) != 0 else { continue }
                if zone.contains(camera) { return true }
                if zone.contains(player) { return true }
            }
            return false
        }
    }

    struct Region {
        let placementPath: String
        let definitions: [Int: Definition]
        let instances: [Instance]
        var textureParents: [String: String] = [:]
        var waterData: Data?
        var waterDictionary: Data?
        var timecycleData: Data?
        var roadPathData: [Int: Data] = [:]
        var adjacentText: [String: [Instance]] = [:]
        var entryExits: [String: [EntryExit]] = [:]
        var cullZones: [CullZone]? = nil

        func parentTextureNames(for dictionary: String) throws -> [String] {
            var current = dictionary.lowercased(), visited: Set<String> = [current], result: [String] = []
            while let parent = textureParents[current] {
                guard result.count < 32, visited.insert(parent).inserted else { throw invalid("Cyclic or excessive TXD parent chain for \(dictionary).") }
                result.append(parent)
                current = parent
            }
            return result
        }

        /// Binary INST rows use the active IDE model ID. Their LOD link indexes
        /// the region's original text instances, even in a short streamed member.
        func resolvedStream(named member: String, instances streamed: [Instance], text: String? = nil) throws -> [Instance] {
            let parent = text ?? placementPath
            guard let parentRows = parent == placementPath ? instances : adjacentText[parent] else { throw invalid("Unknown streamed IPL group.") }
            let stem = URL(fileURLWithPath: parent).deletingPathExtension().lastPathComponent.lowercased()
            let prefix = "\(stem)_stream", filename = member.lowercased()
            guard filename.hasPrefix(prefix), filename.hasSuffix(".ipl"),
                  filename.utf8.count > prefix.utf8.count + 4 else { throw invalid("Stream \(member) does not belong to \(stem).") }
            let suffix = filename.dropFirst(prefix.count).dropLast(4)
            guard suffix.utf8.allSatisfy({ (48...57).contains($0) }) else { throw invalid("Invalid stream name \(member).") }
            return try streamed.enumerated().map { slot, source in
                guard let definition = definitions[source.modelID],
                      source.lodIndex == -1 || parentRows.indices.contains(source.lodIndex) else {
                    throw invalid("Unresolved model or parent LOD in \(member) at INST \(slot).")
                }
                return Instance(modelID: source.modelID, modelName: definition.modelName, interiorFlags: source.interiorFlags,
                                position: source.position, rotation: source.rotation, lodIndex: source.lodIndex)
            }
        }
    }

    private static let maxFile = 2 * 1024 * 1024
    private static let maxTotal = 24 * 1024 * 1024
    private static let maxRows = 65_536
    private static let separator = CharacterSet(charactersIn: ", \t")
    private static let nameCharacters = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_+-()")
    static let exteriorDirectories = ["data/maps/la/", "data/maps/sf/", "data/maps/vegas/", "data/maps/country/", "data/maps/leveldes/"]
    static let interiorDirectory = "data/maps/interior/"
    private static func invalid(_ reason: String) -> NativeISOExtraction.Failure { .invalid(reason) }

    private static func lines(_ data: Data, path: String, _ handle: (Int, String) throws -> Void) throws {
        guard !data.isEmpty, data.count <= maxFile, !data.contains(0) else { throw invalid("Unsupported text file size or encoding in \(path).") }
        guard let text = String(data: data, encoding: .isoLatin1) else { throw invalid("Unsupported text encoding in \(path).") }
        var number = 0
        for raw in text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            number += 1
            guard number <= maxRows, raw.utf8.count <= 8192 else { throw invalid("Text record limit in \(path).") }
            let line = raw.prefix(while: { $0 != "#" }).trimmingCharacters(in: .whitespaces)
            if !line.isEmpty { try handle(number, line) }
        }
    }

    private static func records(_ data: Data, path: String, supported: Set<String>,
                                _ handle: (String, [String], Int) throws -> Void) throws {
        var section: String?
        try lines(data, path: path) { number, line in
            if section == nil {
                guard line.lowercased() != "end", line.utf8.count <= 16,
                      line.utf8.allSatisfy({ (65...90).contains($0) || (97...122).contains($0) || (48...57).contains($0) }) else {
                    throw invalid("Invalid section in \(path) line \(number).")
                }
                section = line.lowercased()
            } else if line.lowercased() == "end" {
                section = nil
            } else if let section, supported.contains(section) {
                let fields = line.components(separatedBy: separator).filter { !$0.isEmpty }
                try handle(section, fields, number)
            }
        }
        guard section == nil else { throw invalid("Unterminated section in \(path).") }
    }

    private static func validName(_ text: String) -> Bool {
        !text.isEmpty && text.utf8.count <= 23 && text.unicodeScalars.allSatisfy(nameCharacters.contains)
    }

    /// PC LoadCullZone has eleven fields for attributes and fourteen for
    /// mirrors. Tunnel-only bits do not enter the ordinary attribute table.
    /// Reference: gta-reversed 353a8eee, FileLoader/CullZones.
    static func readCullZones(_ data: Data, path: String) throws -> [CullZone] {
        var result: [CullZone] = []
        try records(data, path: path, supported: ["cull"]) { _, fields, line in
            let error = invalid("Invalid CULL record in \(path) line \(line).")
            guard fields.count == 11 || fields.count == 14,
                  let flags = UInt16(fields[9]) else { throw error }
            let values = try fields.prefix(9).map { field -> Float in
                guard let value = Float(field), value.isFinite else { throw error }
                return value
            }
            if fields.count == 14 {
                guard fields.suffix(4).allSatisfy({ Float($0)?.isFinite == true }) else { throw error }
                return
            }
            // Retail writes the ignored final word in both signed notation
            // and unsigned 32-bit notation. Retain its full bit-pattern range.
            guard Int32(fields[10]) != nil || UInt32(fields[10]) != nil else { throw error }
            let attributes = flags & ~UInt16(0x880)
            guard attributes != 0 else { return }
            func quantize(_ value: Float) throws -> Int16 {
                guard value.isFinite,
                      let integer = Int16(exactly: value.rounded(.towardZero)) else { throw error }
                return integer
            }
            let zone = try CullZone(
                corner: SIMD2(quantize(values[0] - values[3] - values[6]), quantize(values[1] - values[4] - values[7])),
                first: SIMD2(quantize(2 * values[3]), quantize(2 * values[4])),
                second: SIMD2(quantize(2 * values[6]), quantize(2 * values[7])),
                bottom: quantize(values[5]), top: quantize(values[8]), flags: attributes)
            guard zone.isValid, result.count < 1300 else { throw error }
            result.append(zone)
        }
        return result
    }

    /// Only small configured IPL tables are extracted. This path can update an
    /// installed world without preparing models, textures or the world IMG again.
    static func importCullZones(from url: URL, stagingParent: URL,
                                cancellation: NativeISOExtraction.Cancellation) throws -> [CullZone]? {
        try NativeISOExtraction.withCoordinatedRead(of: url) { file in
            let source = try NativeISOExtraction(source: file, cancellation: cancellation)
            return try importCullZones(source: source, stagingParent: stagingParent)
        }
    }

    private static func importCullZones(source: NativeISOExtraction, stagingParent: URL) throws -> [CullZone]? {
        let stage = stagingParent.appendingPathComponent("cull-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: stage, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: stage) }
        let catalogue = try source.gameResources()
        var sourceNumber = 0
        func read(_ path: String) throws -> Data {
            if source.cancellation.isCancelled { throw NativeISOExtraction.Failure.cancelled }
            let matches = catalogue.filter { $0.source == .cabinet && $0.path.lowercased() == path }
            guard matches.count == 1, let entry = matches.first, entry.bytes > 0,
                  entry.bytes <= UInt64(maxFile) else { throw invalid("Missing or oversized original weather zone source.") }
            let destination = stage.appendingPathComponent("source-\(sourceNumber)", isDirectory: true)
            sourceNumber += 1
            try source.extract(indices: [entry.index], to: destination)
            return try Data(contentsOf: destination.appendingPathComponent(entry.path))
        }
        var active: Set<String> = []
        let supported: Set<String> = ["data/maps/cull.ipl", "data/maps/tunnels.ipl"]
        for path in ["data/default.dat", "data/gta.dat"] {
            try lines(read(path), path: path) { _, line in
                let fields = line.split(whereSeparator: \.isWhitespace)
                guard fields.first?.lowercased() == "ipl" else { return }
                guard fields.count == 2 else { throw invalid("Invalid original weather zone declaration.") }
                let name = fields[1].replacingOccurrences(of: "\\", with: "/").lowercased()
                if supported.contains(name) { active.insert(name) }
            }
        }
        guard active.contains("data/maps/cull.ipl") else { return nil }
        var zones: [CullZone] = []
        for path in active.sorted() {
            zones += try readCullZones(read(path), path: path)
            guard zones.count <= 1300 else { throw invalid("Excessive original weather attribute zones.") }
        }
        return zones
    }

    /// Look up the outer draw distance for compatible pickup models in original IDE records.
    static func pickupDrawDistances(_ data: Data, path: String,
                                    identify: (Int, String, String) -> Int?) throws -> [Int: Float] {
        var result: [Int: Float] = [:]
        try records(data, path: path, supported: ["weap", "objs"]) { section, fields, line in
            guard fields.count >= 3, let sourceID = Int(fields[0]),
                  let id = identify(sourceID, fields[1].lowercased(), fields[2].lowercased()) else { return }
            let error = invalid("Invalid pickup draw distance in \(path) line \(line).")
            let distanceFields: ArraySlice<String>
            if section == "weap" {
                guard (6...7).contains(fields.count), Int32(fields[4]) != nil else { throw error }
                distanceFields = fields[5...5]
            } else if fields.count == 5 {
                distanceFields = fields[3...3]
            } else {
                guard fields.count >= 6, let count = Int(fields[3]), (1...3).contains(count),
                      fields.count == 5 + count else { throw error }
                distanceFields = fields[4..<(4 + count)]
            }
            let values = try distanceFields.map { field -> Float in
                guard let value = Float(field), value.isFinite, value > 0, value <= 10_000 else { throw error }
                return value
            }
            guard result[id] == nil, let distance = values.max() else { throw error }
            result[id] = distance
        }
        return result
    }

    static func readDefinitions(_ data: Data, path: String, into definitions: inout [Int: Definition], parents: inout [String: String]) throws {
        try records(data, path: path, supported: ["objs", "tobj", "anim", "txdp"]) { section, fields, number in
            let error = invalid("Invalid \(section) definition in \(path) line \(number).")
            if section == "txdp" {
                guard fields.count == 2, fields.allSatisfy(validName) else { throw error }
                let child = fields[0].lowercased(), parent = fields[1].lowercased()
                if let previous = parents[child], previous != parent { throw invalid("Conflicting TXD parents for \(child).") }
                guard parents.count < maxRows else { throw error }
                parents[child] = parent
                return
            }
            guard fields.count >= 5, let id = Int(fields[0]), (0...19_999).contains(id),
                  validName(fields[1]), validName(fields[2]) else { throw error }
            let timed = section == "tobj"
            let animated = section == "anim"
            let flagsAt = fields.count - (timed ? 3 : 1)
            let distanceStart: Int
            if animated {
                guard fields.count == 6, validName(fields[3]) else { throw error }
                distanceStart = 4
            } else if flagsAt == 4 {
                distanceStart = 3
            } else {
                guard let count = Int(fields[3]), (1...3).contains(count), flagsAt == 4 + count else { throw error }
                distanceStart = 4
            }
            guard let flags = UInt32(fields[flagsAt]) else { throw error }
            let distances = try fields[distanceStart..<flagsAt].map { field -> Float in
                guard let distance = Float(field), distance.isFinite, distance >= 0 else { throw error }
                return distance
            }
            let on = timed ? Int(fields[flagsAt + 1]) : nil
            let off = timed ? Int(fields[flagsAt + 2]) : nil
            if timed {
                guard let on, let off, (0...24).contains(on), (0...24).contains(off) else { throw error }
            }
            let definition = Definition(modelID: id, modelName: fields[1], textureName: fields[2], drawDistances: distances,
                                        flags: flags, animation: animated ? fields[3] : nil, timeOn: on, timeOff: off)
            guard definitions[id] == nil else { throw invalid("Duplicate IDE object ID \(id) in \(path).") }
            definitions[id] = definition
        }
    }

    static func readInstances(_ data: Data, path: String) throws -> [Instance] {
        var result: [Instance] = []
        try records(data, path: path, supported: ["inst"]) { _, fields, number in
            let error = invalid("Invalid INST placement in \(path) line \(number).")
            guard fields.count == 11, let id = Int(fields[0]), (0...19_999).contains(id),
                  validName(fields[1]), let interior = UInt32(fields[2]), let lod = Int(fields[10]),
                  (-1..<maxRows).contains(lod) else { throw error }
            let values = try fields[3..<10].map { field -> Float in
                guard let value = Float(field), value.isFinite else { throw error }
                return value
            }
            let rotation = SIMD4(values[3], values[4], values[5], values[6])
            let norm = (rotation * rotation).sum()
            guard norm > 0, norm.isFinite else { throw error }
            result.append(.init(modelID: id, modelName: fields[1], interiorFlags: interior,
                                position: SIMD3(values[0], values[1], values[2]), rotation: rotation, lodIndex: lod))
        }
        for (index, value) in result.enumerated() where value.lodIndex >= 0 {
            guard result.indices.contains(value.lodIndex), value.lodIndex != index else {
                throw invalid("Invalid text LOD reference at INST \(index) in \(path).")
            }
        }
        return result
    }

    /// ENEX stores the entrance and arrival angles as raw degrees. Its area
    /// identifies the destination for an unlinked entrance.
    static func readEntryExits(_ data: Data, path: String) throws -> [EntryExit] {
        var result: [EntryExit] = []
        try records(data, path: path, supported: ["enex"]) { _, fields, number in
            let error = invalid("Invalid ENEX entry in \(path) line \(number).")
            guard fields.count == 18, result.count < 4096,
                  let area = UInt8(fields[11]), let flags = UInt32(fields[12]),
                  let sky = UInt8(fields[14]), let pedestrians = UInt8(fields[15]),
                  let opens = UInt8(fields[16]), let closes = UInt8(fields[17]),
                  opens <= 24, closes <= 24 else { throw error }
            let token = fields[13]
            let name = token.hasPrefix("\"") && token.hasSuffix("\"")
                ? String(token.dropFirst().dropLast()) : token
            let numbers = try fields.prefix(11).map { field -> Float in
                guard let value = Float(field), value.isFinite, abs(value) <= 100_000 else { throw error }
                return value
            }
            // Unnamed records include both reserved points and triggers. They
            // have no name to use when pairing public doorways.
            guard (validName(name) && numbers[4] > 0 && numbers[5] > 0) ||
                    (token == "\"\"" && numbers[4] >= 0 && numbers[5] >= 0) else { throw error }
            result.append(.init(entrance: SIMD3(numbers[0], numbers[1], numbers[2]),
                                entranceAngle: numbers[3], entranceSize: SIMD2(numbers[4], numbers[5]),
                                exit: SIMD3(numbers[7], numbers[8], numbers[9]), exitHeadingDegrees: numbers[10],
                                destinationArea: area, flags: flags, name: name, sky: sky, pedestrians: pedestrians,
                                opensAt: opens, closesAt: closes))
        }
        return result
    }

    /// Consumes active IDE declarations in original load order. All file paths
    /// for extraction come from the validated cabinet catalogue.
    static func importRegion(from url: URL, placementPath: String, additionalText: [String] = [],
                             placementDirectories: [String] = [], roadPathAreas: [Int] = [], includeWaterDictionary: Bool = false,
                             includeEntryExits: Bool = false, includeCullZones: Bool = false, stagingParent: URL,
                             cancellation: NativeISOExtraction.Cancellation) throws -> Region {
        try NativeISOExtraction.withCoordinatedRead(of: url) { file in
            let source = try NativeISOExtraction(source: file, cancellation: cancellation)
            return try importRegion(source: source, placementPath: placementPath, additionalText: additionalText,
                                    placementDirectories: placementDirectories, roadPathAreas: roadPathAreas,
                                    includeWaterDictionary: includeWaterDictionary, includeEntryExits: includeEntryExits, includeCullZones: includeCullZones,
                                    stagingParent: stagingParent)
        }
    }

    static func importRegion(source: NativeISOExtraction, placementPath: String, additionalText: [String] = [],
                             placementDirectories: [String] = [], roadPathAreas: [Int] = [], includeWaterDictionary: Bool = false,
                             includeEntryExits: Bool = false, includeCullZones: Bool = false, stagingParent: URL) throws -> Region {
        let catalogue = try source.gameResources()
        let members = Dictionary(uniqueKeysWithValues: catalogue.filter { $0.source == .cabinet }.map { ($0.path.lowercased(), $0) })
        let requested = placementPath.lowercased()
        let explicitPaths = [requested] + additionalText.map { $0.lowercased() }
        let explicit = Set(explicitPaths)
        guard explicitPaths.count <= 8, explicit.count == explicitPaths.count else { throw invalid("Invalid neighborhood IPL selection.") }
        guard placementDirectories.count <= 8, Set(placementDirectories).count == placementDirectories.count,
              placementDirectories.allSatisfy({ directory in
                  directory.hasPrefix("data/maps/") && directory.hasSuffix("/") &&
                      NativeRawResourceSelection.isGameResourcePath(directory + "placements.ipl")
              }) else {
            throw invalid("Invalid directory for active placement selection.")
        }
        let stage = stagingParent.appendingPathComponent("world-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: stage, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: stage) }
        func extract(_ paths: [String], to folder: String) throws -> [(String, URL)] {
            var total = 0
            let entries = try paths.map { path -> NativeISOExtraction.Entry in
                guard let entry = members[path], entry.bytes > 0, entry.bytes <= UInt64(maxFile) else {
                    throw invalid("Missing or oversized world source \(path).")
                }
                total += Int(entry.bytes)
                guard total <= maxTotal else { throw invalid("World source selection exceeds the size limit.") }
                return entry
            }
            let destination = stage.appendingPathComponent(folder, isDirectory: true)
            try source.extract(indices: entries.map(\.index), to: destination)
            return entries.map { ($0.path, destination.appendingPathComponent($0.path)) }
        }
        func check() throws {
            if source.cancellation.isCancelled { throw NativeISOExtraction.Failure.cancelled }
        }
        var definitionPaths: [String] = [], seen = Set<String>(), activeIPLs = Set<String>()
        for (path, local) in try extract(["data/default.dat", "data/gta.dat"], to: "configuration") {
            try lines(Data(contentsOf: local), path: path) { number, line in
                let fields = line.split(whereSeparator: \.isWhitespace)
                let directive = fields[0].lowercased()
                guard directive == "ide" || directive == "ipl" else { return }
                guard fields.count == 2 else { throw invalid("Invalid \(directive) declaration in \(path) line \(number).") }
                let key = fields[1].replacingOccurrences(of: "\\", with: "/").lowercased()
                guard NativeRawResourceSelection.isGameResourcePath(key), key.hasPrefix("data/") else {
                    throw invalid("Invalid world source path in \(path) line \(number).")
                }
                if directive == "ipl", key.hasSuffix(".zon") { return }
                guard key.hasSuffix(".\(directive)") else { throw invalid("Unexpected world source type in \(path) line \(number).") }
                if directive == "ide", seen.insert(key).inserted {
                    guard definitionPaths.count < 256 else { throw invalid("Too many active IDE files.") }
                    definitionPaths.append(key)
                }
                if directive == "ipl",
                   explicit.contains(key) || placementDirectories.contains(where: { key.hasPrefix($0) && !key.dropFirst($0.count).contains("/") }) {
                    guard activeIPLs.contains(key) || activeIPLs.count < 64 else { throw invalid("Too many active IPLs in the selected map directories.") }
                    activeIPLs.insert(key)
                }
            }
        }
        guard explicit.isSubset(of: activeIPLs) else { throw invalid("The chosen IPL is not active in this disc's configuration.") }
        let textPaths = explicitPaths + activeIPLs.subtracting(explicit).sorted()
        var definitions: [Int: Definition] = [:], instances: [Instance] = [], parents: [String: String] = [:]
        let waterPath = "data/water.dat"
        guard roadPathAreas.count <= 64, Set(roadPathAreas).count == roadPathAreas.count,
              roadPathAreas.allSatisfy({ (0..<64).contains($0) }) else { throw invalid("Invalid road navigation area selection.") }
        let roadFiles = Dictionary(uniqueKeysWithValues: roadPathAreas.map { ("data/paths/nodes\($0).dat", $0) })
        var roadData: [Int: Data] = [:]
        var resources = definitionPaths + textPaths
        // A visual installation can still use older media without these optional road tables.
        for path in roadFiles.keys.sorted() {
            if let entry = members[path], (20...1_048_576).contains(entry.bytes) { resources.append(path) }
        }
        var adjacent: [String: [Instance]] = [:]
        var entryExits: [String: [EntryExit]] = [:]
        var waterData: Data?, waterDictionary: Data?, timecycleData: Data?
        let waterDictionaryPath = "models/particle.txd"
        if includeWaterDictionary, let source = members[waterDictionaryPath] {
            guard source.bytes <= 1_048_576 else { throw invalid("Oversized original water texture dictionary.") }
            resources.append(waterDictionaryPath)
        }
        let timecyclePath = "data/timecyc.dat"
        for path in [waterPath, timecyclePath] where members[path] != nil {
            guard let entry = members[path], entry.bytes <= 262_144 else { throw invalid("Oversized original environment table.") }
            resources.append(path)
        }
        for (path, local) in try extract(resources, to: "world") {
            try check()
            let data = try Data(contentsOf: local)
            if let area = roadFiles[path.lowercased()] {
                roadData[area] = data
            } else if path.lowercased() == waterPath {
                waterData = data
            } else if path.lowercased() == waterDictionaryPath {
                waterDictionary = data
            } else if path.lowercased() == timecyclePath {
                timecycleData = data
            } else if activeIPLs.contains(path.lowercased()) {
                let key = path.lowercased()
                let rows = try readInstances(data, path: path)
                if key == requested { instances = rows }
                else { adjacent[key] = rows }
                if includeEntryExits {
                    let doors = try readEntryExits(data, path: path)
                    if !doors.isEmpty { entryExits[key] = doors }
                }
            } else {
                try readDefinitions(data, path: path, into: &definitions, parents: &parents)
            }
        }
        for (source, rows) in [(requested, instances)] + adjacent.sorted(by: { $0.key < $1.key }).map({ ($0.key, $0.value) }) {
            for (slot, instance) in rows.enumerated() {
                guard let definition = definitions[instance.modelID], definition.modelName.lowercased() == instance.modelName?.lowercased() else {
                    throw invalid("Unresolved model ID/name pair at \(source) INST \(slot).")
                }
            }
        }
        try check()
        var region = Region(placementPath: requested, definitions: definitions, instances: instances, textureParents: parents,
                            waterData: waterData, waterDictionary: waterDictionary, timecycleData: timecycleData,
                            roadPathData: roadData, adjacentText: adjacent, entryExits: entryExits)
        if includeCullZones { region.cullZones = try importCullZones(source: source, stagingParent: stage) }
        for child in parents.keys { _ = try region.parentTextureNames(for: child) }
        return region
    }
}
