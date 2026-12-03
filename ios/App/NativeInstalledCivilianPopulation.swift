// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import simd

/// Civilian actors for the installed offline world. Movement follows authored
/// pedestrian links and uses the original clip's root travel for walking speed.
final class NativeInstalledCivilianPopulation {
    struct Reaction {
        let clip: String
        let duration: Double
        var elapsed = 0.0
    }

    struct Walker {
        let id: UInt64
        let model: Int
        var feet: SIMD3<Double>
        var heading: Double
        var link: NativeOriginalPathGraph.PedestrianLink
        var travelled: Double
        var animationTime = 0.0
        var walkBlend = 0.0
        var health = 100.0
        var reaction: Reaction?
        private var crossingWait = 0.0
        private(set) var crossingLookTime: Double?

        init(id: UInt64, model: Int, feet: SIMD3<Double>, heading: Double,
             link: NativeOriginalPathGraph.PedestrianLink, travelled: Double) {
            self.id = id
            self.model = model
            self.feet = feet
            self.heading = heading
            self.link = link
            self.travelled = travelled
        }

        mutating func continueOn(_ next: NativeOriginalPathGraph.PedestrianLink) {
            link = next
            travelled = 0
            crossingWait = 0
            crossingLookTime = nil
        }

        mutating func advance(at time: Double, elapsed: Double, pace: Double, lookDuration: Double, turningRate: Double = 4,
                              ground: (SIMD3<Double>) -> SIMD3<Double>?) -> Bool {
            let error = atan2(sin(link.heading - heading), cos(link.heading - heading))
            heading += min(turningRate * elapsed, max(-turningRate * elapsed, error))
            var walking = false
            defer { walkBlend += ((walking ? 1 : 0) - walkBlend) * (1 - exp(-10 * elapsed)) }
            guard abs(error) < 0.65 else { return false }
            if travelled == 0, link.crossing != .none {
                let signalized = link.crossing == .signalized
                let canCross = signalized
                    ? NativeOriginalPathGraph.VehicleLink.Signal.pedestrianAspect(at: time) == .green
                    : crossingWait >= lookDuration
                if !canCross {
                    crossingLookTime = crossingWait < lookDuration ? crossingWait : nil
                    crossingWait += elapsed
                    // Repeat the original look animation after a short stand
                    // when the shared pedestrian phase is still closed.
                    let stand = 3 + Double(id % 201) / 100
                    if signalized && crossingWait >= lookDuration + stand { crossingWait = 0 }
                    return false
                }
                crossingLookTime = nil
            }
            let next = min(link.length, travelled + pace * elapsed)
            let point = link.start + (link.end - link.start) * (next / link.length)
            guard let support = ground(point) else { return false }
            feet = support
            animationTime += (next - travelled) / pace
            walking = next > travelled
            travelled = next
            return travelled == link.length
        }
    }

    private let graph: NativeOriginalPathGraph
    private let tables: NativeOriginalPopulationTables
    private let models: [String: Int]
    private let pedestrianTypes: [Int: String]
    private var activeArea: Int?
    private var nextID: UInt64 = 0
    private var timestamp: Double?
    private var nextAdmission = 0.0
    private(set) var walkers: [Walker] = []

    init(graph: NativeOriginalPathGraph, tables: NativeOriginalPopulationTables, models: [String: Int],
         pedestrianTypes: [Int: String] = [:]) {
        self.graph = graph
        self.tables = tables
        self.models = models
        self.pedestrianTypes = pedestrianTypes
    }

    /// Applies only to random civilian admission, never scripted/server actors.
    static func permitsInterior(type: String?) -> Bool {
        guard let type, !type.isEmpty else { return false }
        let excluded: Set<String> = ["cop", "gang1", "gang2", "gang3", "gang4", "gang5", "gang6", "gang7", "gang8", "gang9", "gang10",
                                     "dealer", "medic", "fireman", "criminal", "bum", "prostitute"]
        return !excluded.contains(type.lowercased())
    }

    /// Scene changes must retire the old area's random actors immediately,
    /// even when a paused game does not advance population simulation.
    func enterArea(_ area: Int, at time: Double) {
        guard time.isFinite, (0...255).contains(area), activeArea != area else { return }
        walkers.removeAll(keepingCapacity: true)
        activeArea = area
        nextAdmission = time
        timestamp = nil
    }

    func strike(_ event: NativeMeleeEvent, damage: Double, loaded: (Int) -> Bool,
                visible: (SIMD3<Float>, SIMD3<Float>) -> Bool,
                duration: (String) -> Double?) -> Bool {
        guard damage.isFinite, damage > 0 else { return false }
        let candidates = walkers.filter { $0.health > 0 && loaded($0.model) }.map { walker in
            NativeMeleeTargeting.Candidate(id: String(walker.id), feet: SIMD3<Float>(walker.feet),
                                           heading: Float(walker.heading))
        }
        guard let target = NativeMeleeTargeting.select(event: event, candidates: candidates, visible: visible),
              let id = UInt64(target.id) else { return false }
        return receiveDamage(id: id, from: SIMD3<Double>(event.feet), damage: damage, duration: duration)
    }

    func receiveDamage(id: UInt64, from attacker: SIMD3<Double>, damage: Double,
                       duration: (String) -> Double?) -> Bool {
        guard damage.isFinite, damage > 0, let index = walkers.firstIndex(where: { $0.id == id && $0.health > 0 }) else {
            return false
        }
        var walker = walkers[index]
        walker.health = max(0, walker.health - damage)
        let offset = attacker - walker.feet
        let side = offset.x * cos(walker.heading) - offset.y * sin(walker.heading)
        let front = offset.x * sin(walker.heading) + offset.y * cos(walker.heading)
        let hit = abs(front) >= abs(side) ? (front >= 0 ? "ped/hit_front" : "ped/hit_back")
                                         : (side >= 0 ? "ped/hit_r" : "ped/hit_l")
        let clip = walker.health > 0 ? hit : "ped/ko_shot_front"
        guard let length = duration(clip), length.isFinite, length > 0 else { return false }
        walker.reaction = Reaction(clip: clip, duration: length)
        walkers[index] = walker
        return true
    }

    func step(time: Double, focus: SIMD3<Double>, hour: Double, weekend: Bool, area: Int = 0,
              active: Bool, ground: (SIMD3<Double>) -> SIMD3<Double>?, walkSpeed: (Int) -> Double?,
              turningRate: (Int) -> Double? = { _ in nil }, lookDuration: (Int) -> Double?) {
        guard time.isFinite, (0...255).contains(area) else { timestamp = nil; return }
        enterArea(area, at: time)
        guard active else { timestamp = nil; return }
        guard timestamp.map({ time >= $0 }) ?? true else { return }
        defer { timestamp = time }
        let elapsed = min(0.075, max(0, time - (timestamp ?? time)))
        walkers.removeAll {
            simd_distance_squared($0.feet, focus) > 85 * 85 ||
                ($0.health <= 0 && ($0.reaction?.elapsed ?? 0) > 12)
        }
        if time >= nextAdmission {
            nextAdmission = time + 1.5
            admit(at: focus, hour: hour, weekend: weekend, area: area, ground: ground)
        }
        guard elapsed > 0 else { return }
        for index in walkers.indices {
            var walker = walkers[index]
            if var reaction = walker.reaction {
                reaction.elapsed += elapsed
                walker.reaction = walker.health <= 0 || reaction.elapsed < reaction.duration ? reaction : nil
                walker.walkBlend *= exp(-10 * elapsed)
                walkers[index] = walker
                continue
            }
            guard let pace = walkSpeed(walker.model), pace.isFinite, pace > 0 else { continue }
            let duration = lookDuration(walker.model).flatMap { (0...10).contains($0) ? $0 : nil } ?? 0
            if walker.advance(at: time, elapsed: elapsed, pace: pace, lookDuration: duration, turningRate: turningRate(walker.model) ?? 4, ground: ground) {
                let exits = graph.pedestrianLinks(from: walker.link.to)
                let options = exits.filter { $0.to != walker.link.from }
                if let nextLink = (options.isEmpty ? exits : options).first,
                   simd_distance(walker.feet, nextLink.start) < 1.5 {
                    walker.continueOn(nextLink)
                }
            }
            walkers[index] = walker
        }
    }

    private func admit(at focus: SIMD3<Double>, hour: Double, weekend: Bool, area: Int,
                       ground: (SIMD3<Double>) -> SIMD3<Double>?) {
        guard let row = tables.cycle(at: SIMD3<Float>(focus), hour: hour, weekend: weekend),
              walkers.count < min(5, Int(row[0]) * Int(row[5]) / 100) else { return }
        let groups = tables.civilianGroups(at: SIMD3<Float>(focus), hour: hour, weekend: weekend).compactMap { group -> ([Int], Int)? in
            let installed = group.models.compactMap { models[$0] }
                .filter { area == 0 || Self.permitsInterior(type: pedestrianTypes[$0]) }.prefix(21)
            return installed.isEmpty ? nil : (Array(installed), Int(group.weight))
        }
        let weight = groups.reduce(0) { $0 + $1.1 }
        guard weight > 0 else { return }
        var remaining = Int.random(in: 0..<weight)
        guard let group = groups.first(where: { group in
            defer { remaining -= group.1 }
            return remaining < group.1
        }), let model = group.0.randomElement() else { return }
        for link in graph.pedestrianLinks(near: focus, minimumRange: 22).shuffled().prefix(12) {
            let point = (link.start + link.end) * 0.5
            guard walkers.allSatisfy({ simd_distance_squared($0.feet, point) > 7 * 7 }),
                  let feet = ground(point), ground(link.end) != nil else { continue }
            nextID &+= 1
            walkers.append(.init(id: nextID, model: model, feet: feet, heading: link.heading,
                                 link: link, travelled: link.length * 0.5))
            break
        }
    }
}
