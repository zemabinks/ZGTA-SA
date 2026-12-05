// SPDX-License-Identifier: AGPL-3.0-only
// Native exterior SA DAT profile only; no game bytes, original AI or spawning.
import Foundation

enum NativeOriginalPathFailure: Error, Equatable {
    case malformed(String)
    case unloadedArea(UInt16)
    case invalidAddress(UInt16, UInt16)
    case kindMismatch
    case queryBudget
}

struct NativeOriginalPathAddress: Hashable, Comparable, Sendable {
    let area: UInt16
    let node: UInt16
    static func < (a: Self, b: Self) -> Bool {
        a.area == b.area ? a.node < b.node : a.area < b.area
    }
}

struct NativeOriginalPathArea: Sendable {
    enum Kind: Equatable, Sendable { case vehicle, ped }
    struct Node: Sendable {
        let address: NativeOriginalPathAddress
        let kind: Kind
        let position: SIMD3<Double>
        let firstLink: Int
        let linkCount: Int
        let widthRaw: UInt8
        let floodRaw: UInt8
        let flagsRaw: UInt32
    }
    struct NaviAddress: Sendable {
        let packed: UInt16
        var area: UInt16 { packed >> 10 }
        var index: Int { Int(packed & 1023) }
    }
    struct Navi: Sendable {
        let position: SIMD2<Double>
        let target: NativeOriginalPathAddress
        let direction: SIMD2<Double>
        let flagsRaw: UInt32
        var leftLanes: Int { Int((flagsRaw >> 8) & 7) }
        var rightLanes: Int { Int((flagsRaw >> 11) & 7) }
        var signalCycleRaw: Int { Int((flagsRaw >> 16) & 3) }
        var signalFollowsNavi: Bool { flagsRaw & (1 << 14) != 0 }
    }
    struct Link: Sendable {
        let target: NativeOriginalPathAddress
        let navi: NaviAddress
        let lengthRaw: UInt8
        let intersectionRaw: UInt8
        var crossesRoad: Bool { intersectionRaw & 1 != 0 }
        var hasPedSignal: Bool { intersectionRaw & 2 != 0 }
    }
    let area: UInt16
    let vehicleCount: Int
    let pedCount: Int
    let nodes: [Node]
    let naviNodes: [Navi]
    let links: [Link]

    // This bound matches NativeRawResourceLease.maximumReadBytes. Acquire a
    // source/content/generation-bound lease before decoding; this pure parser
    // neither opens a path nor verifies provenance/receipt hashes itself.
    static let maximumBytes = 1_048_576
    static let maximumRecords = 65_535

    init(data: Data, expectedArea: UInt16) throws {
        guard expectedArea < 64, (20...Self.maximumBytes).contains(data.count) else {
            throw NativeOriginalPathFailure.malformed("area or byte limit")
        }
        let b = Array(data) // Normalizes Data slice indices; bounded to 1 MiB.
        func u16(_ i: Int) -> UInt16 { UInt16(b[i]) | UInt16(b[i + 1]) << 8 }
        func i16(_ i: Int) -> Int16 { Int16(bitPattern: u16(i)) }
        func u32(_ i: Int) -> UInt32 {
            UInt32(b[i]) | UInt32(b[i + 1]) << 8 | UInt32(b[i + 2]) << 16 | UInt32(b[i + 3]) << 24
        }
        let counts = stride(from: 0, to: 20, by: 4).map { Int(u32($0)) }
        guard counts.allSatisfy({ $0 <= Self.maximumRecords }), counts[3] <= 1024,
              counts[0] == counts[1] + counts[2] else {
            throw NativeOriginalPathFailure.malformed("native header counts")
        }
        let total = counts[0], vehicles = counts[1], peds = counts[2], navis = counts[3], addresses = counts[4]
        let reserve = addresses > 0 ? 192 : 0
        let naviOffset = 20 + total * 28
        let addressOffset = naviOffset + navis * 14
        let packedOffset = addressOffset + (addresses + reserve) * 4
        let lengthOffset = packedOffset + addresses * 2
        let intersectionOffset = lengthOffset + addresses + reserve
        let end = intersectionOffset + addresses + reserve
        guard end == b.count else { throw NativeOriginalPathFailure.malformed("native section length") }
        // Every read below is within one prevalidated fixed-stride section.
        var decodedNodes: [Node] = []; decodedNodes.reserveCapacity(total)
        for index in 0..<total {
            let at = 20 + index * 28, first = Int(u16(at + 16)), flags = u32(at + 24)
            let degree = Int(flags & 15), fileArea = u16(at + 18), fileIndex = u16(at + 20)
            guard fileArea == expectedArea, Int(fileIndex) == index, first + degree <= addresses else {
                throw NativeOriginalPathFailure.malformed("node identity or adjacency range")
            }
            decodedNodes.append(Node(address: .init(area: fileArea, node: fileIndex),
                                     kind: index < vehicles ? .vehicle : .ped,
                                     position: SIMD3(Double(i16(at + 8)) / 8, Double(i16(at + 10)) / 8, Double(i16(at + 12)) / 8),
                                     firstLink: first, linkCount: degree, widthRaw: b[at + 22],
                                     floodRaw: b[at + 23], flagsRaw: flags))
        }
        var decodedNavi: [Navi] = []; decodedNavi.reserveCapacity(navis)
        for index in 0..<navis {
            let at = naviOffset + index * 14
            decodedNavi.append(Navi(position: SIMD2(Double(i16(at)) / 8, Double(i16(at + 2)) / 8),
                                   target: .init(area: u16(at + 4), node: u16(at + 6)),
                                   direction: SIMD2(Double(Int8(bitPattern: b[at + 8])) / 100,
                                                    Double(Int8(bitPattern: b[at + 9])) / 100),
                                   flagsRaw: u32(at + 10)))
        }
        var decodedLinks: [Link] = []; decodedLinks.reserveCapacity(addresses)
        for index in 0..<addresses {
            let at = addressOffset + index * 4
            decodedLinks.append(Link(target: .init(area: u16(at), node: u16(at + 2)),
                                     navi: .init(packed: u16(packedOffset + index * 2)),
                                     lengthRaw: b[lengthOffset + index], intersectionRaw: b[intersectionOffset + index]))
        }
        area = expectedArea; vehicleCount = vehicles; pedCount = peds
        nodes = decodedNodes; naviNodes = decodedNavi; links = decodedLinks
    }
}

struct NativeOriginalPathGraph: Sendable {
    typealias Address = NativeOriginalPathAddress
    typealias Area = NativeOriginalPathArea
    struct Edge: Sendable {
        let target: Area.Node
        let original: Area.Link
        let navi: Area.Navi?
    }
    struct Nearest: Sendable { let address: Address; let distance: Double }
    struct Route: Sendable {
        let addresses: [Address]
        let distance: Double
        let expandedNodes: Int
    }
    private let areas: [UInt16: Area]
    var loadedAreas: [UInt16] { areas.keys.sorted() }

    /// SDPD v1 topology used by the independent browser/native pedestrian server.
    /// Preserve the source adjacency order, including edges that cross area boundaries.
    func encodeHostedPedestrianPaths() throws -> Data {
        let ordered = loadedAreas.compactMap { areas[$0] }
        guard ordered.count == 64 else { throw NativeOriginalPathFailure.malformed("incomplete exterior pedestrian graph") }
        var bases: [Int] = []
        var nodes = 0, links = 0
        for area in ordered {
            bases.append(nodes)
            nodes += area.pedCount
            for node in area.nodes.dropFirst(area.vehicleCount) { links += node.linkCount }
        }
        guard (1...65535).contains(nodes), links <= 300_000 else { throw NativeOriginalPathFailure.queryBudget }
        func aligned(_ count: Int) -> Int { (count + 3) & ~3 }
        let xyz = 32
        let offsets = aligned(xyz + nodes * 6)
        let ignored = offsets + (nodes + 1) * 4
        let widths = aligned(ignored + nodes)
        let targets = aligned(widths + nodes)
        let kinds = aligned(targets + links * 2)
        // Reserved header words, ignored node bytes and all padding are zero in this profile.
        var data = Data(count: aligned(kinds + links))
        try data.withUnsafeMutableBytes { (bytes: UnsafeMutableRawBufferPointer) in
            func store<T: FixedWidthInteger>(_ value: T, at index: Int) {
                bytes.storeBytes(of: value.littleEndian, toByteOffset: index, as: T.self)
            }
            store(UInt32(0x44504453), at: 0)
            store(UInt32(1), at: 4)
            store(UInt32(nodes), at: 8)
            store(UInt32(links), at: 12)
            var id = 0, edge = 0
            for area in ordered {
                for node in area.nodes.dropFirst(area.vehicleCount) {
                    for axis in 0..<3 {
                        guard let coordinate = Int16(exactly: node.position[axis] * 8) else {
                            throw NativeOriginalPathFailure.malformed("compact pedestrian coordinate")
                        }
                        store(coordinate, at: xyz + 6 * id + axis * 2)
                    }
                    store(UInt32(edge), at: offsets + 4 * id)
                    bytes[widths + id] = node.widthRaw
                    for index in node.firstLink..<(node.firstLink + node.linkCount) {
                        let link = area.links[index]
                        let tile = Int(link.target.area)
                        guard tile < ordered.count else { throw NativeOriginalPathFailure.kindMismatch }
                        let destination = Int(link.target.node) - ordered[tile].vehicleCount
                        guard (0..<ordered[tile].pedCount).contains(destination) else { throw NativeOriginalPathFailure.kindMismatch }
                        store(UInt16(bases[tile] + destination), at: targets + 2 * edge)
                        bytes[kinds + edge] = link.intersectionRaw
                        edge += 1
                    }
                    id += 1
                }
            }
            store(UInt32(edge), at: offsets + 4 * id)
        }
        return data
    }

    init(areas: [Area]) throws {
        guard areas.count <= 64 else { throw NativeOriginalPathFailure.malformed("area count") }
        var index: [UInt16: Area] = [:]
        for area in areas {
            guard index.updateValue(area, forKey: area.area) == nil else {
                throw NativeOriginalPathFailure.malformed("duplicate area")
            }
        }
        self.areas = index
    }
    func restricting(to areaIDs: Set<UInt16>) throws -> Self {
        try .init(areas: areas.values.filter { areaIDs.contains($0.area) })
    }

    func node(_ address: Address) throws -> Area.Node {
        guard address.area < 64 else { throw NativeOriginalPathFailure.invalidAddress(address.area, address.node) }
        guard let area = areas[address.area] else { throw NativeOriginalPathFailure.unloadedArea(address.area) }
        guard Int(address.node) < area.nodes.count else { throw NativeOriginalPathFailure.invalidAddress(address.area, address.node) }
        return area.nodes[Int(address.node)]
    }
    func resolvedLinks(from address: Address) throws -> [Edge] {
        try resolvedLinks(from: address, withinLoadedAreas: false)
    }

    private func resolvedLinks(from address: Address, withinLoadedAreas: Bool) throws -> [Edge] {
        let node = try node(address), area = areas[address.area]!
        return try (node.firstLink..<(node.firstLink + node.linkCount)).compactMap { index in
            let link = area.links[index]
            if withinLoadedAreas, link.target.area < 64, areas[link.target.area] == nil { return nil }
            let target = try self.node(link.target)
            guard target.kind == node.kind else { throw NativeOriginalPathFailure.kindMismatch }
            var navi: Area.Navi?
            if node.kind == .vehicle {
                if let naviArea = areas[link.navi.area] {
                    guard link.navi.index < naviArea.naviNodes.count else {
                        throw NativeOriginalPathFailure.malformed("navi reference outside loaded table")
                    }
                    navi = naviArea.naviNodes[link.navi.index]
                } else if !withinLoadedAreas {
                    throw NativeOriginalPathFailure.unloadedArea(link.navi.area)
                }
            }
            return Edge(target: target, original: link, navi: navi)
        }
    }
    struct LocalRoad {
        let start: Address
        let end: Address
        let point: SIMD3<Float>
        let forward: SIMD2<Float>
        let permitsReverse: Bool
    }

    struct PedestrianLink {
        enum Crossing { case none, uncontrolled, signalized }

        let from, to: Address
        let start, end: SIMD3<Double>
        let crossing: Crossing
        var length: Double { hypot(end.x - start.x, end.y - start.y) }
        var heading: Double { atan2(end.x - start.x, end.y - start.y) }
    }

    struct VehicleLink {
        struct Signal {
            enum Aspect {
                case green, amber, red

                init(color: SIMD4<UInt8>) {
                    if color.x > 200 { self = color.y > 100 ? .amber : .red }
                    else { self = .green }
                }
            }

            let axis: Int
            let position: SIMD2<Double>
            private static let cycleDuration = 32.768

            static func axis(facing direction: SIMD3<Float>) -> Int {
                let heading = atan2(direction.y, direction.x) * 180 / .pi
                let folded = heading < 0 ? heading + 180 : heading
                return folded <= 60 || folded >= 150 ? 2 : 1
            }

            static func aspect(axis: Int, at time: TimeInterval) -> Aspect {
                let phase = time.truncatingRemainder(dividingBy: cycleDuration)
                let greenStarts = axis == 1 ? 0.0 : 12.0
                guard axis == 1 || axis == 2, phase >= greenStarts else { return .red }
                if phase < greenStarts + 10 { return .green }
                return phase < greenStarts + 12 ? .amber : .red
            }

            static func pedestrianAspect(at time: TimeInterval) -> Aspect {
                let phase = time.truncatingRemainder(dividingBy: cycleDuration)
                guard phase >= 24 else { return .red }
                return phase < 30.766 ? .green : .amber
            }

            func permitsTraffic(at time: TimeInterval) -> Bool {
                Self.aspect(axis: axis, at: time) == .green
            }
        }

        let from, to: Address
        let start, end: SIMD3<Double>
        let signal: Signal?
        let highway: Bool
        var length: Double { hypot(end.x - start.x, end.y - start.y) }
        var direction: SIMD2<Double> { SIMD2(end.x - start.x, end.y - start.y) / length }

        func distanceToRedLight(at time: TimeInterval, travelled: Double, vehicleLength: Double) -> Double? {
            guard let signal, !signal.permitsTraffic(at: time) else { return nil }
            let heading = direction
            let location = signal.position - SIMD2(start.x, start.y)
            let approach = location.x * heading.x + location.y * heading.y
            let stopLine = max(0, approach - vehicleLength * 0.5)
            guard stopLine >= travelled - 0.35 else { return nil }
            return max(0, stopLine - travelled)
        }
    }

    func vehicleLinks(from address: Address) -> [VehicleLink] {
        let excluded: UInt32 = 0x5e0 // switched off, roadblock, water, original closure, no wandering
        guard let origin = try? node(address), origin.kind == .vehicle, origin.flagsRaw & excluded == 0,
              let edges = try? resolvedLinks(from: address, withinLoadedAreas: true) else { return [] }
        return edges.compactMap { edge in
            let target = edge.target
            guard let nav = edge.navi, target.flagsRaw & excluded == 0 else { return nil }
            let dx = target.position.x - origin.position.x
            let dy = target.position.y - origin.position.y
            let length = hypot(dx, dy)
            guard (3...120).contains(length), abs(target.position.z - origin.position.z) < length * 0.4 else { return nil }
            let direction = SIMD2(dx, dy) / length
            let alignment = direction.x * nav.direction.x + direction.y * nav.direction.y
            guard abs(alignment) > 0.25 else { return nil }
            let along = alignment >= 0 ? nav.rightLanes : nav.leftLanes
            let against = alignment >= 0 ? nav.leftLanes : nav.rightLanes
            guard along > 0 else { return nil }
            // Start in the inner lane. One-way paths centre the authored
            // lane strip, while paired carriageways keep to the right.
            let lateral = against == 0 ? (-Double(along - 1) * 2.7) : 2.7
            let shift = SIMD3(direction.y, -direction.x, 0) * lateral
            let controlled = nav.signalFollowsNavi ? nav.target == target.address : nav.target == address
            let signal = controlled && (1...2).contains(nav.signalCycleRaw)
                ? VehicleLink.Signal(axis: nav.signalCycleRaw, position: nav.position) : nil
            return VehicleLink(from: address, to: target.address, start: origin.position + shift, end: target.position + shift,
                signal: signal, highway: origin.flagsRaw & 0x2000 != 0)
        }
    }

    func vehicleLinks(near point: SIMD3<Double>, range: ClosedRange<Double> = 30...78) -> [VehicleLink] {
        guard (-3100...3100).contains(point.x), (-3100...3100).contains(point.y), point.z.isFinite,
              range.lowerBound >= 0, (0...100).contains(range.upperBound) else { return [] }
        let maximum = range.upperBound
        func tile(_ value: Double) -> Int { min(7, max(0, Int(floor((value + 3000) / 750)))) }
        var candidates: [(Double, VehicleLink)] = []
        for y in tile(point.y - maximum)...tile(point.y + maximum) {
            for x in tile(point.x - maximum)...tile(point.x + maximum) {
                guard let area = areas[UInt16(y * 8 + x)] else { continue }
                for node in area.nodes.prefix(area.vehicleCount) {
                    guard abs(node.position.z - point.z) < 9,
                          hypot(node.position.x - point.x, node.position.y - point.y) <= maximum + 60 else { continue }
                    for link in vehicleLinks(from: node.address) {
                        let middle = (link.start + link.end) * 0.5
                        let distance = hypot(middle.x - point.x, middle.y - point.y)
                        if range.contains(distance) { candidates.append((distance, link)) }
                    }
                }
            }
        }
        return candidates.sorted { $0.0 < $1.0 }.prefix(32).map(\.1)
    }

    func pedestrianLinks(near point: SIMD3<Double>, minimumRange: Double = 15, maximumRange: Double = 62) -> [PedestrianLink] {
        guard point.x.isFinite, point.y.isFinite, point.z.isFinite,
              (0...70).contains(minimumRange), (minimumRange...100).contains(maximumRange),
              (-3100...3100).contains(point.x), (-3100...3100).contains(point.y) else { return [] }
        func tile(_ value: Double) -> Int { min(7, max(0, Int(floor((value + 3000) / 750)))) }
        var matches: [(Double, PedestrianLink)] = []
        for y in tile(point.y - maximumRange)...tile(point.y + maximumRange) {
            for x in tile(point.x - maximumRange)...tile(point.x + maximumRange) {
                guard let area = areas[UInt16(y * 8 + x)] else { continue }
                for node in area.nodes.dropFirst(area.vehicleCount) {
                    guard abs(node.position.z - point.z) < 6,
                          hypot(node.position.x - point.x, node.position.y - point.y) <= maximumRange + 25 else { continue }
                    for link in pedestrianLinks(from: node.address) where link.from < link.to && link.crossing == .none {
                        let middle = (link.start + link.end) * 0.5
                        let range = hypot(middle.x - point.x, middle.y - point.y)
                        guard (minimumRange...maximumRange).contains(range) else { continue }
                        matches.append((range, link))
                    }
                }
            }
        }
        return matches.sorted { a, b in
            a.0 == b.0 ? (a.1.from == b.1.from ? a.1.to < b.1.to : a.1.from < b.1.from) : a.0 < b.0
        }.prefix(64).map(\.1)
    }

    func pedestrianLinks(from address: Address) -> [PedestrianLink] {
        guard let origin = try? node(address), origin.kind == .ped, let area = areas[address.area] else { return [] }
        return (origin.firstLink..<(origin.firstLink + origin.linkCount)).compactMap { index in
            let raw = area.links[index]
            guard let end = try? node(raw.target),
                  end.kind == .ped, end.address != address else { return nil }
            let crossing: PedestrianLink.Crossing = raw.hasPedSignal ? .signalized : raw.crossesRoad ? .uncontrolled : .none
            let link = PedestrianLink(from: address, to: end.address, start: origin.position, end: end.position,
                                      crossing: crossing)
            return (1.5...50).contains(link.length) && abs(link.end.z - link.start.z) <= link.length * 0.5 ? link : nil
        }
    }

    /// Project onto original car links near this floor. A projected point is
    /// only a heading/position hint. The world collision owner admits the car.
    func localRoad(near feet: SIMD3<Float>, facing: SIMD2<Float>, radius: Float = 14) -> LocalRoad? {
        guard feet.x.isFinite, feet.y.isFinite, feet.z.isFinite, facing.x.isFinite, facing.y.isFinite,
              (0.5...30).contains(radius) else { return nil }
        var nearest: LocalRoad?, best = radius * radius
        // Missing neighbouring DATs delimit the installed coverage.
        for areaID in loadedAreas {
            guard let area = areas[areaID] else { continue }
            for node in area.nodes.prefix(area.vehicleCount) {
                let a = SIMD3<Float>(node.position)
                for index in node.firstLink..<(node.firstLink + node.linkCount) {
                    let link = area.links[index]
                    guard let neighbor = areas[link.target.area], Int(link.target.node) < neighbor.vehicleCount,
                          let navArea = areas[link.navi.area], navArea.naviNodes.indices.contains(link.navi.index) else { continue }
                    let lane = navArea.naviNodes[link.navi.index]
                    guard lane.leftLanes + lane.rightLanes > 0 else { continue }
                    let b = SIMD3<Float>(neighbor.nodes[Int(link.target.node)].position)
                    let dx = b.x - a.x, dy = b.y - a.y, span = dx * dx + dy * dy
                    guard span >= 1 else { continue }
                    let u = min(1, max(0, ((feet.x - a.x) * dx + (feet.y - a.y) * dy) / span))
                    let point = a + (b - a) * u
                    let offset = feet - point
                    guard abs(offset.z) <= 3 else { continue }
                    let score = offset.x * offset.x + offset.y * offset.y + offset.z * offset.z
                    guard score < best else { continue }
                    var forward = SIMD2(dx, dy) / span.squareRoot()
                    let permitsReverse = lane.leftLanes > 0 && lane.rightLanes > 0
                    var reverse = forward.x * facing.x + forward.y * facing.y < 0
                    if !permitsReverse {
                        let alignment = Double(forward.x) * lane.direction.x + Double(forward.y) * lane.direction.y
                        guard abs(alignment) > 0.1 else { continue }
                        reverse = lane.rightLanes > 0 ? alignment < 0 : alignment > 0
                    }
                    if reverse { forward = -forward }
                    nearest = LocalRoad(start: reverse ? link.target : node.address,
                        end: reverse ? node.address : link.target, point: point, forward: forward, permitsReverse: permitsReverse)
                    best = score
                }
            }
        }
        return nearest
    }

    private static func distance(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> Double {
        let d = a - b
        return (d.x * d.x + d.y * d.y + d.z * d.z).squareRoot()
    }

    // Nearest within the explicitly loaded graph. This does not assert that
    // all geographic areas touching the query radius have been loaded.
    func nearest(to position: SIMD3<Double>, kind: Area.Kind, maximumDistance: Double,
                 maximumScannedNodes: Int = 100_000) throws -> Nearest? {
        guard position.x.isFinite, position.y.isFinite, position.z.isFinite,
              maximumDistance.isFinite, maximumDistance > 0, maximumDistance <= 1000,
              (1...100_000).contains(maximumScannedNodes) else { throw NativeOriginalPathFailure.queryBudget }
        var best: Nearest?, scanned = 0
        for area in loadedAreas {
            for node in areas[area]!.nodes where node.kind == kind {
                scanned += 1
                guard scanned <= maximumScannedNodes else { throw NativeOriginalPathFailure.queryBudget }
                let distance = Self.distance(position, node.position)
                if distance <= maximumDistance, best == nil || distance < best!.distance {
                    best = Nearest(address: node.address, distance: distance)
                }
            }
        }
        return best
    }

    // Geometric A* over the original linked nodes. A caller may explicitly
    // clip the query to the loaded areas.
    func route(from start: Address, to goal: Address, kind: Area.Kind,
               maximumExpandedNodes: Int = 4096, maximumReturnedNodes: Int = 2048,
               withinLoadedAreas: Bool = false,
               canFollow: (Area.Node, Area.Node) -> Bool = { _, _ in true }) throws -> Route? {
        guard (1...50_000).contains(maximumExpandedNodes), (1...50_000).contains(maximumReturnedNodes) else {
            throw NativeOriginalPathFailure.queryBudget
        }
        let source = try node(start), target = try node(goal)
        guard source.kind == kind, target.kind == kind else { throw NativeOriginalPathFailure.kindMismatch }
        var heap = PathHeap(), costs: [Address: Double] = [start: 0], previous: [Address: Address] = [:], expanded = 0
        heap.push(.init(priority: Self.distance(source.position, target.position), cost: 0, address: start))
        while let item = heap.pop() {
            guard costs[item.address] == item.cost else { continue }
            if item.address == goal {
                var path = [goal]
                while path.last! != start {
                    guard path.count < maximumReturnedNodes, let before = previous[path.last!] else {
                        throw NativeOriginalPathFailure.queryBudget
                    }
                    path.append(before)
                }
                return Route(addresses: Array(path.reversed()), distance: item.cost, expandedNodes: expanded)
            }
            guard expanded < maximumExpandedNodes else { throw NativeOriginalPathFailure.queryBudget }
            expanded += 1
            let current = try node(item.address)
            for edge in try resolvedLinks(from: item.address, withinLoadedAreas: withinLoadedAreas) {
                let cost = item.cost + max(0.001, Self.distance(current.position, edge.target.position))
                guard cost < costs[edge.target.address, default: .infinity], canFollow(current, edge.target) else { continue }
                costs[edge.target.address] = cost; previous[edge.target.address] = item.address
                heap.push(.init(priority: cost + Self.distance(edge.target.position, target.position), cost: cost, address: edge.target.address))
            }
        }
        return nil
    }
}

private struct PathHeap {
    struct Item {
        let priority: Double
        let cost: Double
        let address: NativeOriginalPathAddress
        func before(_ other: Self) -> Bool {
            priority == other.priority ? address < other.address : priority < other.priority
        }
    }
    private var values: [Item] = []
    mutating func push(_ item: Item) {
        values.append(item); var index = values.count - 1
        while index > 0 {
            let parent = (index - 1) / 2
            guard values[index].before(values[parent]) else { break }
            values.swapAt(index, parent); index = parent
        }
    }
    mutating func pop() -> Item? {
        guard !values.isEmpty else { return nil }
        if values.count == 1 { return values.removeLast() }
        let result = values[0], last = values.removeLast(); values[0] = last; var index = 0
        while index * 2 + 1 < values.count {
            let left = index * 2 + 1, right = left + 1
            let child = right < values.count && values[right].before(values[left]) ? right : left
            guard values[child].before(values[index]) else { break }
            values.swapAt(index, child); index = child
        }
        return result
    }
}

extension NativeOriginalPathGraph {
    /// Encode the land-vehicle subset of the installed exterior graph in server link order.
    /// A shared navigation record on stacked roads occasionally needs an edge-specific endpoint.
    func encodeHostedTrafficRoads() throws -> Data {
        let ordered = loadedAreas.compactMap { areas[$0] }
        guard ordered.count == 64 else { throw NativeOriginalPathFailure.malformed("incomplete exterior road graph") }
        let nodes = ordered.flatMap { $0.nodes.prefix($0.vehicleCount).filter { $0.flagsRaw & 128 == 0 } }
        guard (1...65535).contains(nodes.count) else { throw NativeOriginalPathFailure.queryBudget }
        var nodeIDs: [Address: Int] = [:]
        for (id, node) in nodes.enumerated() { nodeIDs[node.address] = id }
        var navigation: [(row: Area.Navi, attached: Int)] = []
        var navigationIDs: [UInt16: Int] = [:]
        for area in ordered {
            for (index, row) in area.naviNodes.enumerated() {
                guard let attached = nodeIDs[row.target] else { continue }
                navigationIDs[(area.area << 10) | UInt16(index)] = navigation.count
                navigation.append((row, attached))
            }
        }
        guard (1...65535).contains(navigation.count) else { throw NativeOriginalPathFailure.queryBudget }
        var offsets = [UInt32(0)], targets: [UInt32] = [], directions: [UInt32] = []
        var bindings: [UInt32: Int] = [:]
        for (source, node) in nodes.enumerated() {
            let area = ordered[Int(node.address.area)]
            for link in area.links[node.firstLink..<(node.firstLink + node.linkCount)] {
                guard let target = nodeIDs[link.target], var nav = navigationIDs[link.navi.packed] else {
                    throw NativeOriginalPathFailure.malformed("unresolved road link")
                }
                let ref = navigation[nav]
                if ref.attached != source && ref.attached != target {
                    let delta = (nodes[target].position - node.position) * 8
                    let dot = delta.x * (ref.row.direction.x * 100).rounded() +
                              delta.y * (ref.row.direction.y * 100).rounded()
                    guard dot != 0 else { throw NativeOriginalPathFailure.malformed("ambiguous road navigation attachment") }
                    let attached = dot > 0 ? target : source
                    let key = UInt32(nav) << 16 | UInt32(attached)
                    if let existing = bindings[key] {
                        nav = existing
                    } else {
                        guard navigation.count < 65535 else { throw NativeOriginalPathFailure.queryBudget }
                        nav = navigation.count
                        bindings[key] = nav
                        navigation.append((ref.row, attached))
                    }
                }
                guard targets.count < 65535 else { throw NativeOriginalPathFailure.queryBudget }
                targets.append(UInt32(target))
                directions.append(UInt32(nav))
            }
            offsets.append(UInt32(targets.count))
        }
        guard !targets.isEmpty else { throw NativeOriginalPathFailure.malformed("empty road links") }
        var result = Data()
        func write<T: FixedWidthInteger>(_ value: T) {
            var word = value.littleEndian
            withUnsafeBytes(of: &word) { result.append(contentsOf: $0) }
        }
        func align() { while result.count % 4 != 0 { result.append(0) } }
        for word: UInt32 in [0x44524453, 1, UInt32(nodes.count), UInt32(targets.count), UInt32(navigation.count), 0, 0, 0] { write(word) }
        for node in nodes {
            for axis in 0..<3 { write(Int16(node.position[axis] * 8)) }
        }
        align()
        for offset in offsets { write(offset) }
        for node in nodes { write(node.flagsRaw) }
        result.append(Data(count: nodes.count))
        align()
        for target in targets { write(target) }
        for direction in directions { write(direction) }
        for ref in navigation {
            write(Int16(ref.row.position.x * 8))
            write(Int16(ref.row.position.y * 8))
        }
        for ref in navigation { write(UInt32(ref.attached)) }
        for ref in navigation {
            write(Int8((ref.row.direction.x * 100).rounded()))
            write(Int8((ref.row.direction.y * 100).rounded()))
        }
        align()
        for ref in navigation { write(ref.row.flagsRaw) }
        return result
    }
}
