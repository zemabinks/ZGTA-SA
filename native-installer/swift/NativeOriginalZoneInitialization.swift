// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

/// Reads literal free-roam setup records from the original PC INITIAL segment.
/// No script instruction is executed.
enum NativeOriginalZoneInitialization {
    struct Failure: LocalizedError {
        let detail: String
        init(_ detail: String) { self.detail = detail }
        var errorDescription: String? { "Original population settings: " + detail }
    }

    // Operand counts for the supported INITIAL grammar, shared with our desktop converter.
    private static let counts: [Int: Int] = [
        0x0002:1,0x0004:2,0x0005:2,0x0008:2,0x0015:2,0x001a:2,0x004d:1,0x004e:0,0x0086:2,0x00d6:1,
        0x0107:5,0x014b:13,0x014c:2,0x016c:5,0x016d:5,0x0176:2,0x0177:2,0x018b:2,0x01bb:4,0x01c7:1,
        0x0213:6,0x029b:5,0x02b9:1,0x02fa:2,0x032b:7,0x034d:4,0x0392:2,0x03a4:1,0x0400:7,0x0453:4,
        0x04ce:5,0x04f8:13,0x0517:5,0x0518:6,0x0550:2,0x0566:2,0x0570:5,0x06c8:1,0x0767:2,0x076a:2,
        0x076c:3,0x07f7:2,0x07fb:2,0x0814:16,0x0827:2,0x0874:2,0x08ca:0,0x0958:4,0x0959:4,0x095a:4,
        0x09b4:5,0x09b7:2,0x09ca:6,0x09e2:14,0x0a17:2
    ]
    private static let zoneCommands: Set<Int> = [0x767, 0x76a, 0x76c, 0x874, 0x9b7]
    private static let sizes = [0,4,2,2,1,2,4,6,6,8,2,2,6,6,0,16,2,2,6,6]

    private struct Operand {
        let type: Int
        var number: Int?
        var float: Float?
        var text: String?
    }
    struct WeaponPickup: Codable, Equatable {
        let id: Int
        let model: Int
        let ammunition: Int
        let position: SIMD3<Float>

        var isValid: Bool {
            (1..<16 * 1024 * 1024).contains(id) && (1...19_999).contains(model) &&
                (1...9_999).contains(ammunition) && (0..<3).allSatisfy { (-4096...4096).contains(position[$0]) }
        }
    }
    enum Goodie: String, Codable, CaseIterable {
        case health, armour
        var model: Int { self == .health ? 1240 : 1242 }
        var modelName: String { self == .health ? "health" : "bodyarmour" }
        var dictionary: String { self == .health ? "icons5" : "icons7" }
        static func matching(model: Int) -> Self? { allCases.first { $0.model == model } }
    }
    struct GoodiePickup: Codable, Equatable {
        let id: Int
        let kind: Goodie
        let position: SIMD3<Float>
        var isValid: Bool {
            (1..<16 * 1024 * 1024).contains(id) &&
                (0..<3).allSatisfy { (-4096...4096).contains(position[$0]) }
        }
    }
    struct RestartPoint: Codable, Equatable {
        let position: SIMD3<Float>
        let headingDegrees: Float
        let requiredCityProgress: Int

        var isValid: Bool {
            (0...2).contains(requiredCityProgress) && headingDegrees.isFinite &&
                (0..<3).allSatisfy { (-4096...4096).contains(position[$0]) }
        }
    }
    typealias HospitalRestart = RestartPoint
    private struct Node {
        let code: Int
        let end: Int
        let arguments: [Operand]
        let targets: [Int]
    }
    private struct Reader {
        let data: Data
        func u16(_ at: Int) -> Int { Int(data[at]) | (Int(data[at + 1]) << 8) }
        func u32(_ at: Int) -> Int { u16(at) | (u16(at + 2) << 16) }

        /// Negative script model operands index the SCM used-object table.
        /// Resolve only supported identities; never guess IDs from the index.
        func goodieModel(for operand: Int) throws -> Int? {
            guard operand < 0 else { return operand }
            guard operand >= -1023, data.count >= 8 else { throw Failure("script object index") }
            let start = u32(3)
            guard start >= 8, start <= data.count - 12, u16(start) == 2,
                  data[start + 2] == 1, data[start + 7] == 0 else { throw Failure("script object table") }
            let end = u32(start + 3), count = u32(start + 8)
            guard (1...1024).contains(count), end <= data.count,
                  end - start == 12 + count * 24, -operand < count,
                  data[(start + 12)..<(start + 36)].allSatisfy({ $0 == 0 }) else {
                throw Failure("script object table extent")
            }
            let at = start + 12 - operand * 24
            let bytes = data[at..<(at + 24)]
            guard let zero = bytes.firstIndex(of: 0), zero > bytes.startIndex,
                  bytes[zero...].allSatisfy({ $0 == 0 }),
                  bytes[..<zero].allSatisfy({ (65...90).contains($0) || (97...122).contains($0) ||
                      (48...57).contains($0) || $0 == 95 }),
                  let name = String(bytes: bytes[..<zero], encoding: .ascii) else { throw Failure("script object name") }
            return Goodie.allCases.first { $0.modelName == name.lowercased() }?.model
        }

        func node(at start: Int, range: Range<Int>) throws -> Node {
            guard range.contains(start), start <= range.upperBound - 2 else { throw Failure("instruction extent") }
            let raw = u16(start), code = raw & 0x7fff
            guard let count = counts[code],
                  raw == code || (!zoneCommands.contains(code) && ![2,0x4d,0x4e,0x16c,0x16d,0x213,0x32b,0x8ca].contains(code)) else {
                throw Failure("unsupported initialization command")
            }
            var at = start + 2, args: [Operand] = []
            for _ in 0..<count {
                guard at < range.upperBound else { throw Failure("truncated operand") }
                let type = Int(data[at]); at += 1
                guard (1..<sizes.count).contains(type) else { throw Failure("unsupported operand type") }
                var length = sizes[type]
                if type == 14 {
                    guard at < range.upperBound else { throw Failure("truncated string") }
                    length = Int(data[at]); at += 1
                }
                guard length <= range.upperBound - at else { throw Failure("operand exceeds segment") }
                var arg = Operand(type: type)
                switch type {
                case 1: arg.number = Int(Int32(bitPattern: UInt32(u32(at))))
                case 4: arg.number = Int(Int8(bitPattern: data[at]))
                case 5: arg.number = Int(Int16(bitPattern: UInt16(u16(at))))
                case 6:
                    let value = Float(bitPattern: UInt32(u32(at)))
                    guard value.isFinite else { throw Failure("nonfinite argument") }
                    arg.float = value
                case 9,14,15:
                    arg.text = String(bytes: data[at..<(at+length)].prefix(while: { $0 != 0 }), encoding: .isoLatin1)
                default: break
                }
                at += length
                args.append(arg)
            }
            var targets: [Int] = []
            if code == 2 || code == 0x4d {
                guard let label = args.first?.number else { throw Failure("nonliteral branch") }
                targets.append(label < 0 ? range.lowerBound - label : label)
            }
            if code != 2 && code != 0x4e { targets.append(at) }
            return Node(code: code, end: at, arguments: args, targets: targets)
        }

        func initialRange() throws -> Range<Int> {
            var at = 0, segment: Range<Int>?
            for expected: UInt8 in [115,0,1,2,3,4] {
                guard at <= data.count - 8, u16(at) == 2, data[at+2] == 1, data[at+7] == expected else { throw Failure("script header") }
                let next = u32(at+3)
                guard (at+8...data.count).contains(next) else { throw Failure("invalid chunk extent") }
                if expected == 1 {
                    guard next-at >= 24 else { throw Failure("truncated mission table") }
                    let main = u32(at+8), limit = u32(at+12), count = u16(at+16)
                    guard (1...4096).contains(count), u16(at+18) <= count, next-at == 24 + count*4,
                          next < main, main < data.count, u32(at+24) == main else { throw Failure("invalid mission table") }
                    for i in 0..<count {
                        let a = u32(at+24+i*4), b = i+1 == count ? data.count : u32(at+28+i*4)
                        guard a < b, b <= data.count, b-a <= limit else { throw Failure("invalid segment boundaries") }
                        if i == 0 { segment = a..<b }
                    }
                }
                at = next
            }
            guard let segment, at < segment.lowerBound, segment.count <= 1 << 20 else { throw Failure("unsupported initial segment") }
            let main = try node(at: at, range: at..<segment.lowerBound), initial = try node(at: segment.lowerBound, range: segment)
            guard main.code == 0x3a4, main.arguments.first?.type == 9, main.arguments.first?.text == "MAIN",
                  initial.code == 0x3a4, initial.arguments.first?.type == 9, initial.arguments.first?.text == "INITIAL" else {
                throw Failure("unknown script entry points")
            }
            return segment
        }
    }

    static func populationTypes(in data: Data) throws -> [String: Int] {
        try read(in: data).zones
    }

    static func read(in data: Data) throws -> (zones: [String: Int], weaponPickups: [WeaponPickup],
                                              goodiePickups: [GoodiePickup], hospitals: [RestartPoint],
                                              policeStations: [RestartPoint]) {
        guard (32...16*1024*1024).contains(data.count) else { throw Failure("script byte budget") }
        let reader = Reader(data: data), range = try reader.initialRange()
        var occupied = [Bool](repeating: false, count: range.count)
        var nodes: [Int: Node] = [:], pending = [range.lowerBound]
        while let at = pending.popLast() {
            if nodes[at] != nil { continue }
            guard nodes.count < 50_000 else { throw Failure("instruction budget") }
            let node = try reader.node(at: at, range: range)
            for i in (at-range.lowerBound)..<(node.end-range.lowerBound) {
                guard !occupied[i] else { throw Failure("overlapping instructions") }
                occupied[i] = true
            }
            guard node.targets.allSatisfy(range.contains) else { throw Failure("branch outside initializer") }
            nodes[at] = node
            pending.append(contentsOf: node.targets)
        }
        let resets = nodes.filter { $0.value.code == 0x8ca }, exits = nodes.filter { $0.value.code == 0x4e }
        guard resets.count == 1, let reset = resets.first, !exits.isEmpty else { throw Failure("unresolved setup block") }
        func necessary(_ address: Int) -> Bool {
            var visited = Set<Int>(), routes = [range.lowerBound]
            while let at = routes.popLast() {
                guard at != address, visited.insert(at).inserted else { continue }
                if exits[at] != nil { return false }
                routes.append(contentsOf: nodes[at]!.targets)
            }
            return true
        }
        guard necessary(reset.key) else { throw Failure("conditional zone initialization") }
        var block: Set<Int> = [reset.key], at = reset.value.end, result: [String:Int] = [:]
        while let node = nodes[at], zoneCommands.contains(node.code) {
            let first = node.arguments[0], values = node.arguments.dropFirst().compactMap(\.number)
            guard first.type == 9, let key = first.text, (1...7).contains(key.utf8.count),
                  key.utf8.allSatisfy({ (65...90).contains($0) || (48...57).contains($0) || $0 == 95 }),
                  values.count == node.arguments.count - 1 else { throw Failure("nonliteral zone setting") }
            if node.code == 0x767 {
                guard (0..<20).contains(values[0]) else { throw Failure("unknown population type") }
                result[key] = values[0]
            }
            block.insert(at); at = node.end
        }
        guard !result.isEmpty else { throw Failure("empty population settings") }
        for (source,node) in nodes where !block.contains(source) {
            guard !zoneCommands.contains(node.code), !node.targets.contains(where: { block.contains($0) && $0 != reset.key }) else {
                throw Failure("partial zone setup")
            }
        }
        let meleeModels: Set<Int> = [321,322,323,324,325,326,331,333,334,335,336,337,338,339,341]
        let declarations = nodes.keys.filter { nodes[$0]?.code == 0x32b || nodes[$0]?.code == 0x213 }
        guard declarations.count <= 1024 else { throw Failure("weapon pickup count") }
        var goodies: [GoodiePickup] = []
        let pickups = try declarations.sorted().compactMap { at -> WeaponPickup? in
            guard let row = nodes[at], row.arguments[1].number == 15,
                  let operand = row.arguments[0].number,
                  let model = try reader.goodieModel(for: operand) else { return nil }
            let ammo: Int
            let point: [Float]
            if row.code == 0x213 {
                if let kind = Goodie.matching(model: model) {
                    let point = row.arguments[2...4].compactMap(\.float)
                    guard point.count == 3, necessary(at) else { return nil }
                    let pickup = GoodiePickup(id: at, kind: kind, position: SIMD3(point[0], point[1], point[2]))
                    guard pickup.isValid else { throw Failure("invalid goodie pickup") }
                    goodies.append(pickup)
                    return nil
                }
                // Ammo-free weapon pickups have one ownership token. Only
                // known melee model identities enter this resource family.
                guard meleeModels.contains(model) else { return nil }
                ammo = 1
                point = row.arguments[2...4].compactMap(\.float)
            } else {
                guard let amount = row.arguments[2].number, amount > 0 else { return nil }
                ammo = amount
                point = row.arguments[3...5].compactMap(\.float)
            }
            guard point.count == 3, necessary(at) else { return nil }
            let pickup = WeaponPickup(id: at, model: model, ammunition: ammo, position: SIMD3(point[0], point[1], point[2]))
            guard pickup.isValid else { throw Failure("invalid weapon pickup") }
            return pickup
        }
        func restarts(for command: Int) throws -> [RestartPoint] {
            let addresses = nodes.keys.filter { nodes[$0]?.code == command }.sorted()
            guard addresses.count <= 10 else { throw Failure("restart count") }
            return try addresses.compactMap { address in
                let args = nodes[address]!.arguments
                guard necessary(address), let x = args[0].float, let y = args[1].float, let z = args[2].float,
                      let angle = args[3].float, let progress = args[4].number else { return nil }
                let point = RestartPoint(position: SIMD3(x, y, z), headingDegrees: angle, requiredCityProgress: progress)
                guard point.isValid else { throw Failure("invalid restart point") }
                return point
            }
        }
        return (result, pickups, goodies, try restarts(for: 0x16c), try restarts(for: 0x16d))
    }
}

struct NativeOriginalPopulationTables: Codable {
    struct Zone: Codable, Equatable {
        let key: String
        let minimum: SIMD3<Float>
        let maximum: SIMD3<Float>
        let populationType: Int
        let level: Int

        var extent: Float { maximum.x - minimum.x + maximum.y - minimum.y }
        func contains(_ point: SIMD3<Float>) -> Bool {
            (0..<3).allSatisfy { (minimum[$0]...maximum[$0]).contains(point[$0]) }
        }
    }

    static let textPaths = ["data/pedgrp.dat", "data/cargrp.dat", "data/popcycle.dat", "data/info.zon", "data/map.zon"]
    static let initializationPath = "data/script/main.scm"
    let pedestrianGroups: [[String]]
    let vehicleGroups: [[String]]
    let cycleRows: [[UInt8]]
    let zones: [Zone]
    let mapZones: [Zone]
    // Older installed generations remain playable without this optional table.
    private(set) var weaponPickups: [NativeOriginalZoneInitialization.WeaponPickup]?
    private(set) var goodiePickups: [NativeOriginalZoneInitialization.GoodiePickup]?
    // A missing field denotes an older installation. An empty array is a
    // verified script with no supported unconditional restart declarations.
    private(set) var hospitalRestarts: [NativeOriginalZoneInitialization.HospitalRestart]?
    private(set) var policeRestarts: [NativeOriginalZoneInitialization.RestartPoint]?
    private(set) var weaponPickupRevision: Int?
    static let currentWeaponPickupRevision = 2

    var needsFreeRoamDeclarations: Bool {
        weaponPickupRevision != Self.currentWeaponPickupRevision || hospitalRestarts == nil || policeRestarts == nil
    }

    func hospital(near point: SIMD3<Float>, unlockedCityProgress: Int) -> NativeOriginalZoneInitialization.HospitalRestart? {
        nearestRestart(hospitalRestarts, near: point, unlockedCityProgress: unlockedCityProgress)
    }

    func policeStation(near point: SIMD3<Float>, unlockedCityProgress: Int) -> NativeOriginalZoneInitialization.RestartPoint? {
        nearestRestart(policeRestarts, near: point, unlockedCityProgress: unlockedCityProgress)
    }

    private func nearestRestart(_ restarts: [NativeOriginalZoneInitialization.RestartPoint]?, near point: SIMD3<Float>,
                                unlockedCityProgress: Int) -> NativeOriginalZoneInitialization.RestartPoint? {
        guard let restarts, point.x.isFinite, point.y.isFinite, point.z.isFinite else { return nil }
        func city(_ location: SIMD3<Float>) -> Int { mapZones.first { $0.contains(location) }?.level ?? 0 }
        let fromCity = city(point)
        var best: NativeOriginalZoneInitialization.RestartPoint?
        var bestDistance = Float.infinity
        for restart in restarts where restart.requiredCityProgress <= unlockedCityProgress {
            let delta = restart.position - point
            var distance = (delta.x * delta.x + delta.y * delta.y + delta.z * delta.z).squareRoot()
            if fromCity != 0 && city(restart.position) != fromCity { distance *= 6 }
            if distance < bestDistance {
                best = restart
                bestDistance = distance
            }
        }
        return best
    }

    init(sources: [String: Data]) throws {
        let failure = NativeOriginalZoneInitialization.Failure("invalid original population table")
        func rows(_ path: String) throws -> [Substring] {
            guard let data = sources[path], (1...1_048_576).contains(data.count), !data.contains(0),
                  let text = String(data: data, encoding: .utf8) else { throw failure }
            return text.split(whereSeparator: \.isNewline).compactMap { line in
                let beforeComment = line.range(of: "//").map { line[..<$0.lowerBound] } ?? line
                let clean = beforeComment.prefix(while: { $0 != "#" }).trimmingCharacters(in: .whitespaces)
                return clean.isEmpty ? nil : Substring(clean)
            }
        }
        func groups(_ rows: [Substring], count: Int) throws -> [[String]] {
            guard rows.count == count else { throw failure }
            return try rows.map { line in
                let names = line.split(whereSeparator: { $0 == "," || $0.isWhitespace })
                guard (1...128).contains(names.count), names.allSatisfy({ Self.isKey($0, limit: 32) }) else { throw failure }
                return names.map { $0.lowercased() }
            }
        }
        pedestrianGroups = try groups(rows(Self.textPaths[0]), count: 57)
        vehicleGroups = try groups(rows(Self.textPaths[1]), count: 34)
        cycleRows = try rows(Self.textPaths[2]).map { line in
            let fields = line.split(whereSeparator: \.isWhitespace)
            guard fields.count == 24 else { throw failure }
            return try fields.map { value in
                guard (1...3).contains(value.utf8.count), value.utf8.allSatisfy({ (48...57).contains($0) }),
                      let byte = UInt8(value) else { throw failure }
                return byte
            }
        }
        guard let script = sources[Self.initializationPath] else { throw failure }
        let configuration = try NativeOriginalZoneInitialization.read(in: script)
        let initial = configuration.zones
        weaponPickups = configuration.weaponPickups.isEmpty ? nil : configuration.weaponPickups
        goodiePickups = configuration.goodiePickups.isEmpty ? nil : configuration.goodiePickups
        hospitalRestarts = configuration.hospitals
        policeRestarts = configuration.policeStations
        weaponPickupRevision = Self.currentWeaponPickupRevision
        func parseZones(_ pathsIndex: Int, kinds: ClosedRange<Int>) throws -> [Zone] {
            let zoneRows = try rows(Self.textPaths[pathsIndex])
            guard (3...4098).contains(zoneRows.count), zoneRows.first?.lowercased() == "zone",
                  zoneRows.last?.lowercased() == "end" else { throw failure }
            return try zoneRows.dropFirst().dropLast().map { line in
                let fields = line.split(separator: ",", omittingEmptySubsequences: false)
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                guard fields.count == 10, Self.isKey(fields[0], limit: 8), Self.isKey(fields[9], limit: 8),
                      let kind = Int(fields[1]), kinds.contains(kind), let level = UInt8(fields[8]) else { throw failure }
                let positions = fields[2..<8].compactMap(Float.init)
                guard positions.count == 6, positions.allSatisfy({ (-32_768...32_767).contains($0) }) else { throw failure }
                let values = positions.map { $0.rounded(.towardZero) }
                let key = String(fields[0].uppercased().prefix(7))
                return .init(key: key, minimum: SIMD3(values[0], values[1], values[2]),
                    maximum: SIMD3(values[3], values[4], values[5]), populationType: initial[key] ?? 5, level: Int(level))
            }
        }
        zones = [Zone(key: "SAN_AND", minimum: SIMD3(-3000, -3000, -2000), maximum: SIMD3(3000, 3000, 2000),
                      populationType: initial["SAN_AND"] ?? 5, level: 0)] + (try parseZones(3, kinds: 0...1))
        mapZones = try parseZones(4, kinds: 3...3)
        guard Set(initial.keys).isSubset(of: Set(zones.map(\.key))) else { throw failure }
        try validate()
    }

    /// Only literal free-roam declarations change in an incremental upgrade.
    /// Refuse a different base population instead of silently replacing it.
    func updatingFreeRoamDeclarations(from source: Self) throws -> Self {
        try source.validate()
        guard pedestrianGroups == source.pedestrianGroups, vehicleGroups == source.vehicleGroups,
              cycleRows == source.cycleRows, zones == source.zones, mapZones == source.mapZones else {
            throw NativeOriginalZoneInitialization.Failure("the selected disc does not match the installed population")
        }
        var result = self
        result.weaponPickups = source.weaponPickups
        result.goodiePickups = source.goodiePickups
        result.hospitalRestarts = source.hospitalRestarts
        result.policeRestarts = source.policeRestarts
        result.weaponPickupRevision = source.weaponPickupRevision
        try result.validate()
        return result
    }

    func validate() throws {
        for restarts in [hospitalRestarts ?? [], policeRestarts ?? []] {
            guard restarts.count <= 10, restarts.allSatisfy(\.isValid) else {
                throw NativeOriginalZoneInitialization.Failure("invalid installed restart points")
            }
        }
        guard weaponPickupRevision == nil || weaponPickupRevision == 1 || weaponPickupRevision == Self.currentWeaponPickupRevision else {
            throw NativeOriginalZoneInitialization.Failure("unsupported installed pickup revision")
        }
        if let pickups = weaponPickups {
            guard pickups.count <= 1024, Set(pickups.map(\.id)).count == pickups.count,
                  pickups.allSatisfy(\.isValid) else { throw NativeOriginalZoneInitialization.Failure("invalid installed weapon pickups") }
        }
        if let pickups = goodiePickups {
            let ids = pickups.map(\.id) + (weaponPickups ?? []).map(\.id)
            guard ids.count <= 1024, Set(ids).count == ids.count, pickups.allSatisfy(\.isValid) else {
                throw NativeOriginalZoneInitialization.Failure("invalid installed goodie pickups")
            }
        }
        guard pedestrianGroups.count == 57, vehicleGroups.count == 34, cycleRows.count == 480,
              cycleRows.allSatisfy({ $0.count == 24 }), (2...4097).contains(zones.count),
              zones[0].key == "SAN_AND", (1...128).contains(mapZones.count),
              mapZones.allSatisfy({ (1...3).contains($0.level) }),
              (pedestrianGroups + vehicleGroups).allSatisfy({ group in
                  (1...128).contains(group.count) && group.allSatisfy { Self.isKey($0, limit: 32) }
              }), (zones + mapZones).allSatisfy({ zone in
                  Self.isKey(zone.key, limit: 7) && (0..<20).contains(zone.populationType) &&
                      (0..<3).allSatisfy { index in
                          (-32_768...32_767).contains(zone.minimum[index]) &&
                          (zone.minimum[index]...32_767).contains(zone.maximum[index])
                      }
              }) else { throw NativeOriginalZoneInitialization.Failure("invalid installed population table") }
    }

    func zone(at point: SIMD3<Float>) -> Zone? {
        guard let fallback = zones.first, fallback.contains(point) else { return nil }
        return zones.dropFirst().reduce(fallback) { best, candidate in
            candidate.extent < best.extent && candidate.contains(point) ? candidate : best
        }
    }

    func cycle(at point: SIMD3<Float>, hour: Double, weekend: Bool) -> [UInt8]? {
        guard (0..<24).contains(hour), let zone = zone(at: point) else { return nil }
        return cycleRows[(zone.populationType * 2 + (weekend ? 1 : 0)) * 12 + Int(hour / 2)]
    }

    /// The 18 civilian categories in POPCYCLE have one or three adjacent
    /// PEDGRP entries. MAP.ZON's original city level chooses the regional row.
    func civilianGroups(at point: SIMD3<Float>, hour: Double, weekend: Bool) -> [(models: [String], weight: UInt8)] {
        guard let cycle = cycle(at: point, hour: hour, weekend: weekend) else { return [] }
        let starts = [0, 3, 6, 9, 10, 11, 14, 17, 20, 23, 26, 29, 30, 33, 36, 39, 40, 41, 42]
        let city = max(0, (mapZones.first { $0.contains(point) }?.level ?? 1) - 1)
        return (0..<18).compactMap { category in
            let weight = cycle[6 + category]
            guard weight > 0 else { return nil }
            let group = starts[category] + (starts[category + 1] - starts[category] == 3 ? city : 0)
            return (pedestrianGroups[group], weight)
        }
    }

    func civilianVehicleGroups(at point: SIMD3<Float>, hour: Double, weekend: Bool) -> [(models: [String], weight: UInt8)] {
        guard let cycle = cycle(at: point, hour: hour, weekend: weekend) else { return [] }
        return (0..<18).compactMap { group in
            let weight = cycle[6 + group]
            return weight > 0 ? (vehicleGroups[group], weight) : nil
        }
    }

    // Class and frequency are fields 8 and 9 in the original vehicles.ide cars section.
    static func parkedFrequencies(in ide: Data) -> [String: Int] {
        guard ide.count <= 1 << 20, let text = String(data: ide, encoding: .isoLatin1) else { return [:] }
        var inCars = false
        var frequencies: [String: Int] = [:]
        for line in text.split(whereSeparator: \.isNewline) {
            let fields = line.prefix { $0 != "#" }.lowercased().split { $0.isWhitespace || $0 == "," }
            if fields.count == 1 {
                if fields[0] == "cars" { inCars = true }
                if fields[0] == "end" { inCars = false }
                continue
            }
            guard inCars, fields.count > 8, let id = Int(fields[0]), (400...611).contains(id),
                  ["normal", "poorfamily", "richfamily", "motorbike"].contains(fields[7]),
                  let frequency = UInt8(fields[8]), frequency > 0 else { continue }
            frequencies[String(fields[1])] = Int(frequency)
        }
        return frequencies
    }

    struct ParkingCandidate {
        let model: Int
        let frequency: Int

        static func choose(from candidates: [Self], inUse: [Int: Int],
                           draw: (Int) -> Int = { Int.random(in: 0..<$0) }) -> Int? {
            let total = candidates.reduce(0) { $0 + $1.frequency }
            guard total > 0 else { return nil }
            for _ in 0..<10 {
                var ticket = draw(total)
                guard let model = candidates.first(where: { car in
                    defer { ticket -= car.frequency }
                    return ticket < car.frequency
                })?.model else { return nil }
                if inUse[model, default: 0] <= 2 { return model }
            }
            return nil
        }
    }

    private static func isKey(_ key: some StringProtocol, limit: Int) -> Bool {
        (1...limit).contains(key.utf8.count) && key.utf8.allSatisfy {
            (65...90).contains($0) || (97...122).contains($0) || (48...57).contains($0) || $0 == 95
        }
    }
}
