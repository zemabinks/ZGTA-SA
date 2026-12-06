// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import simd

/// Owns the wanted score and the short-lived reports that contribute to it.
/// The population owner decides who can witness an event and pursue the player.
struct NativeOfflineWanted {
    enum Offence: Hashable {
        case gunfire, injury, officerInjury, stabbing, officerStabbing, fatalCollision, fatalOfficerCollision
        case blastOrBurnInjury, fatalBlastOrBurn, officerBlastOrBurnInjury, fatalOfficerBlastOrBurn

        var points: Int {
            switch self {
            case .gunfire: return 0
            case .injury: return 5
            case .officerInjury: return 45
            case .stabbing: return 35
            case .officerStabbing: return 100
            case .fatalCollision: return 18
            case .fatalOfficerCollision: return 80
            case .blastOrBurnInjury: return 25
            case .fatalBlastOrBurn: return 45
            case .officerBlastOrBurnInjury: return 175
            case .fatalOfficerBlastOrBurn: return 220
            }
        }
    }

    private struct Report {
        let offence: Offence
        let affectedActor: UInt64?
        let roadGeneration: UInt64?
        let expires: Double
        var due: Double?
        let minimumScore: Int
    }

    private static let thresholds = [50, 180, 550, 1200, 2400, 4600]
    private(set) var score = 0
    private var reports: [Report] = []
    private var nextDecay = 0.0
    var level: Int { Self.thresholds.lastIndex { score >= $0 }.map { $0 + 1 } ?? 0 }
    var pursuitLimit: Int { [0, 1, 3, 4, 6, 8, 10][level] }

    mutating func record(_ offence: Offence, actor: UInt64? = nil, roadGeneration: UInt64? = nil, at time: Double,
                         witnessed: Bool, immediate: Bool) {
        reports.removeAll { $0.expires <= time && $0.due == nil }
        let minimumScore: Int
        switch offence {
        case .officerStabbing: minimumScore = 200
        case .officerBlastOrBurnInjury: minimumScore = 180
        case .fatalOfficerBlastOrBurn: minimumScore = 220
        case .officerInjury, .fatalOfficerCollision: minimumScore = 70
        default: minimumScore = witnessed ? 70 : 0
        }
        if let index = reports.firstIndex(where: {
            $0.offence == offence && $0.affectedActor == actor && $0.roadGeneration == roadGeneration
        }) {
            if immediate && reports[index].due != nil {
                reports[index].due = nil
                apply(offence, floor: minimumScore, at: time)
            }
            return
        }
        if reports.count == 16 {
            guard immediate, let replaceable = reports.firstIndex(where: { $0.due == nil }) else { return }
            reports.remove(at: replaceable)
        }
        if immediate { apply(offence, floor: minimumScore, at: time) }
        reports.append(.init(offence: offence, affectedActor: actor, roadGeneration: roadGeneration, expires: time + 10,
                             due: immediate ? nil : time + 0.5, minimumScore: minimumScore))
    }

    mutating func advance(to time: Double, policeNearby: Bool, sheltered: Bool) {
        if policeNearby { nextDecay = time + 1 }
        else if score > 0, time >= nextDecay {
            let seconds = 1 + floor(time - nextDecay)
            score = max(0, score - Int(min(seconds, 9200)) * (sheltered ? 2 : 1))
            nextDecay += seconds
        }
        for index in reports.indices {
            guard let due = reports[index].due, time >= due else { continue }
            reports[index].due = nil
            apply(reports[index].offence, floor: reports[index].minimumScore, at: time)
        }
        reports.removeAll { $0.expires <= time }
    }

    private mutating func apply(_ offence: Offence, floor: Int, at time: Double) {
        score = min(9200, max(floor, score + offence.points))
        nextDecay = time + 1
    }
}

/// Civilian actors for the installed offline world. Movement follows authored
/// pedestrian links and uses the original clip's root travel for walking speed.
final class NativeInstalledCivilianPopulation {
    static let playerAttackOwner = "offline-player"
    /// Hostile pedestrian attacks reach the PC player's damage calculator
    /// before armour. Preserve its Float parameter boundary; vehicle/fall and
    /// server-authoritative damage have separate owners.
    static func damageToPlayer(_ raw: Double) -> Double {
        guard raw.isFinite, raw > 0, raw <= Double(Float.greatestFiniteMagnitude) else { return 0 }
        return Double(Float(raw) * 0.33)
    }
    enum PlayerAttack { case weapon(Int), vehicle }
    private enum BurnDamage { case injury, fatal }
    struct RoadPoliceContact {
        var seesPlayer = false
        var nearby = false
    }
    struct VehicleImpact {
        let body: UInt64
        let speed: Double
        let direction: SIMD3<Double>
    }

    enum DisplacedStance {
        case down(source: UInt64, falling: Bool)
        case standing
    }

    struct DisplacedPosition {
        let feet: SIMD3<Double>
        var supported = true
    }

    /// Zero standing motion checks the clearance needed to begin getting up.
    /// A downed actor can also move through verified space above a lower floor.
    typealias Displacement = (SIMD3<Double>, SIMD3<Double>, DisplacedStance) -> DisplacedPosition?

    struct ImpactSlide {
        let from: UInt64
        let startedAt: Double
        let initialVelocity: SIMD3<Double>
        var timeRemaining: Double
        var age = 0.0
        var verticalSpeed: Double?
    }

    struct Reaction {
        let clip: String
        let duration: Double
        var elapsed = 0.0
        var isDown = false
        var startedAt: Double? = nil
        var recovery: (clip: String, duration: Double)?
        var priorPose: (clip: String, duration: Double)?
        var holdsPose = false
    }

    struct Threat {
        let origin: SIMD3<Double>
        let expires: Double
    }

    struct HazardContact {
        let flame: Bool
        let gas: Bool
        let submerged: Bool
        var flameSource: String? = nil
    }

    struct PursuitRoute {
        let target: SIMD3<Double>
        var points: ArraySlice<SIMD3<Double>>
    }

    struct NightstickStrike {
        let clip: String
        let contact: Double
        let finish: Double
        let reach: Float
        let radius: Float
        let damage: Double
        let finishesCombo: Bool
    }

    struct NightstickImpact {
        let origin: SIMD3<Double>
        let damage: Double
        let knockdown: Bool
    }

    struct PoliceSidearm {
        let fireClip: String
        let loopStart: Double
        let fireTime: Double
        let loopEnd: Double
        let reloadClip: String
        let reloadDuration: Double
        let capacity: Int
        let targetRange: Float
    }

    struct SidearmShot {
        let officer: UInt64
        let feet: SIMD3<Double>
        let heading: Double
        let target: NativeMeleeTargeting.Candidate
    }

    fileprivate struct SidearmAction {
        let clip: String
        let reloading: Bool
        var markerPending: Bool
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
        var runBlend = 0.0
        var health = 100.0
        var reaction: Reaction?
        var slide: ImpactSlide?
        var walkingVelocity = SIMD3<Double>.zero
        var displacedFromRoute = false
        var nextRouteSearch = 0.0
        var pursuitRoute: PursuitRoute?
        var nightstickStrike: NightstickStrike?
        fileprivate var nightstickContactPending = false
        fileprivate var nextNightstickStrike = 0
        fileprivate var sidearmAction: SidearmAction?
        fileprivate var sidearmRounds: Int?
        var hasSidearmVisible: Bool { sidearmAction != nil }
        var threat: Threat?
        var escapedVehicle = false
        var roadPatrol: (generation: UInt64, minimumLevel: Int)?
        var diedAt: Double?
        fileprivate let exposure = NativeOriginalWorldEffects()
        var burning: Bool { health > 0 && exposure.burning }
        var isDown: Bool { reaction?.isDown == true }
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

        mutating func continueOn(_ next: NativeOriginalPathGraph.PedestrianLink, at distance: Double = 0) {
            link = next
            travelled = distance
            crossingWait = 0
            crossingLookTime = nil
        }

        mutating func blendMotion(elapsed: Double, moving: Bool, running: Bool) {
            let amount = 1 - exp(-10 * elapsed)
            walkBlend += ((moving ? 1 : 0) - walkBlend) * amount
            runBlend += ((moving && running ? 1 : 0) - runBlend) * amount
        }

        mutating func slideAfterImpact(at time: Double, elapsed: Double, gravity: Double, move: Displacement) {
            guard var slide else { return }
            let increment = min(elapsed, max(0, time - slide.startedAt))
            guard increment > 0 else { return }
            let planarTime = min(slide.timeRemaining, increment)
            // Integrate drag over the exact time interval so free slide travel
            // is the same at different presentation rates.
            let damping = 5.0
            let travel = exp(-damping * slide.age) * -expm1(-damping * planarTime) / damping
            var offset = slide.initialVelocity * travel
            let verticalSpeed = slide.verticalSpeed
            let nextSpeed = verticalSpeed.map { $0 - gravity * increment }
            if let verticalSpeed, let nextSpeed {
                offset.z = 0.5 * (verticalSpeed + nextSpeed) * increment
            }
            if let next = move(feet, offset, .down(source: slide.from, falling: verticalSpeed != nil)) {
                if simd_distance_squared(next.feet, feet) > 0.000001 { displacedFromRoute = true }
                feet = next.feet
                if next.supported, let speed = nextSpeed, health > 0 {
                    let horizontal = simd_length(slide.initialVelocity) * exp(-damping * (slide.age + planarTime))
                    health = max(0, health - NativeFallDamage.amount(fastest: max(0, -speed), horizontal: horizontal))
                    if health < 1 { health = 0; diedAt = time; threat = nil }
                }
                slide.verticalSpeed = next.supported ? nil : nextSpeed ?? 0
            }
            slide.timeRemaining -= planarTime
            slide.age += planarTime
            self.slide = slide.timeRemaining > 0.000001 || slide.verticalSpeed != nil ? slide : nil
        }

        func projection(on route: NativeOriginalPathGraph.PedestrianLink) -> (point: SIMD3<Double>, distance: Double) {
            let vector = route.end - route.start
            let feetOnLink = feet - route.start
            let length = route.length
            let along = min(length, max(0, (feetOnLink.x * vector.x + feetOnLink.y * vector.y) / length))
            return (route.start + vector * (along / length), along)
        }

        enum PursuitStep { case moving, arrived, obstructed }

        mutating func followSuspect(at point: SIMD3<Double>, stop: Double, elapsed: Double, pace: Double,
                                    running: Bool, turningRate: Double, move: Displacement) -> PursuitStep {
            crossingLookTime = nil
            let delta = SIMD3(point.x - feet.x, point.y - feet.y, 0)
            let distance = hypot(delta.x, delta.y)
            guard distance > stop + 0.001 else {
                blendMotion(elapsed: elapsed, moving: false, running: false)
                return .arrived
            }
            let targetHeading = atan2(delta.x, delta.y)
            let error = atan2(sin(targetHeading - heading), cos(targetHeading - heading))
            heading += min(turningRate * elapsed, max(-turningRate * elapsed, error))
            guard abs(error) < 0.65 else {
                blendMotion(elapsed: elapsed, moving: false, running: false)
                return .moving
            }
            let step = min(pace * elapsed, distance - stop)
            let direction = delta / distance
            guard let next = move(feet, direction * step, .standing), next.supported else {
                blendMotion(elapsed: elapsed, moving: false, running: false)
                return .obstructed
            }
            let offset = next.feet - feet
            let travel = hypot(offset.x, offset.y)
            feet = next.feet
            displacedFromRoute = displacedFromRoute || travel > 0.00001
            animationTime += travel / pace
            blendMotion(elapsed: elapsed, moving: travel > 0.00001, running: running)
            return simd_dot(offset, direction) > step * 0.2 ? .moving : .obstructed
        }

        /// Returns whether an attempted step failed to make progress toward the link.
        mutating func rejoinRoute(elapsed: Double, pace: Double, turningRate: Double, running: Bool,
                                  move: Displacement) -> Bool {
            let (point, along) = projection(on: link)
            let delta = SIMD3(point.x - feet.x, point.y - feet.y, 0)
            let distance = hypot(delta.x, delta.y)
            guard distance > 0.02 else {
                travelled = along
                displacedFromRoute = false
                return false
            }
            let toward = atan2(delta.x, delta.y)
            let error = atan2(sin(toward - heading), cos(toward - heading))
            heading += min(turningRate * elapsed, max(-turningRate * elapsed, error))
            let before = feet
            let attempting = abs(error) < 0.65
            if attempting, let next = move(feet, delta * min(1, pace * elapsed / distance), .standing),
               next.supported {
                feet = next.feet
            }
            let advanced = hypot(feet.x - before.x, feet.y - before.y)
            animationTime += advanced / pace
            blendMotion(elapsed: elapsed, moving: advanced > 0.001, running: running)
            let remaining = hypot(point.x - feet.x, point.y - feet.y)
            return attempting && distance - remaining < 0.001
        }

        mutating func advance(at time: Double, elapsed: Double, pace: Double, lookDuration: Double, turningRate: Double = 4,
                              evading: Bool = false, running: Bool = false,
                              ground: (SIMD3<Double>) -> SIMD3<Double>?, move: Displacement?) -> Bool {
            let error = atan2(sin(link.heading - heading), cos(link.heading - heading))
            heading += min(turningRate * elapsed, max(-turningRate * elapsed, error))
            var moving = false
            defer { blendMotion(elapsed: elapsed, moving: moving, running: running) }
            guard abs(error) < 0.65 else { return false }
            if evading {
                crossingLookTime = nil
                crossingWait = 0
            } else if travelled == 0, link.crossing != .none {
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
            let before = feet
            if let move {
                let offset = support - feet
                let horizontal = hypot(offset.x, offset.y)
                let scale = horizontal > pace * elapsed ? pace * elapsed / horizontal : 1
                guard let resolved = move(feet, offset * scale, .standing), resolved.supported else { return false }
                feet = resolved.feet
                // A shortened or deflected step must not advance the route
                // beyond the pedestrian's actual position.
                travelled = projection(on: link).distance
            } else {
                feet = support
                travelled = next
            }
            let accepted = hypot(feet.x - before.x, feet.y - before.y)
            animationTime += accepted / pace
            moving = accepted > 0.00001
            return travelled >= link.length - 0.001 && hypot(feet.x - link.end.x, feet.y - link.end.y) < 0.05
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
    private var wanted = NativeOfflineWanted()
    var wantedLevel: Int { wanted.level }
    var wantedScore: Int { wanted.score }
    var roadPursuitObservation: SIMD3<Double>? { wantedLevel >= 2 ? lastKnownSuspect : nil }
    var dismountedPatrolSkins: [Int] {
        walkers.compactMap { $0.roadPatrol != nil && $0.health > 0 ? $0.model : nil }
    }
    private(set) var arrestingOfficer: UInt64?
    private static let arrestClip = "ped/arrestgun"
    private var arrestActionClip: String?
    private var lastKnownSuspect: SIMD3<Double>?
    private var nextPoliceScan = 0.0
    private var pursuingOfficers: Set<UInt64> = []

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
        arrestingOfficer = nil
        arrestActionClip = nil
        activeArea = area
        nextAdmission = time
        pursuingOfficers.removeAll()
        lastKnownSuspect = nil
        nextPoliceScan = time
        timestamp = nil
    }

    func clearWantedLevel() {
        releaseArrest()
        for index in walkers.indices where walkers[index].nightstickStrike != nil {
            endNightstickStrike(at: index, advanceCombo: false)
        }
        for index in walkers.indices where walkers[index].sidearmAction != nil {
            endSidearmAction(&walkers[index])
        }
        wanted = .init()
        pursuingOfficers.removeAll()
        lastKnownSuspect = nil
    }

    func isPolice(_ walker: Walker) -> Bool {
        pedestrianTypes[walker.model]?.lowercased() == "cop"
    }

    private func canRespond(_ walker: Walker) -> Bool {
        isPolice(walker) && wantedLevel >= (walker.roadPatrol?.minimumLevel ?? 0)
    }

    func beginArrest(near feet: SIMD3<Double>, at time: Double, visible: (SIMD3<Float>, SIMD3<Float>) -> Bool,
                     clipDuration: (Int, String) -> Double?) -> Bool {
        guard activeArea == 0, wantedLevel > 0, arrestingOfficer == nil, time.isFinite else { return false }
        var chosen: (index: Int, distance: Double, duration: Double)?
        for index in walkers.indices {
            let walker = walkers[index], direction = feet - walker.feet
            let distance = simd_length_squared(direction)
            let finishedSwing = walker.nightstickStrike?.clip == walker.reaction?.clip &&
                walker.nightstickStrike != nil && !walker.nightstickContactPending
            let holdingSidearm = walker.sidearmAction?.clip == walker.reaction?.clip && walker.sidearmAction != nil
            guard distance <= 9, abs(direction.z) <= 2, distance < (chosen?.distance ?? .infinity),
                  canRespond(walker), walker.health > 0, walker.reaction == nil || finishedSwing || holdingSidearm,
                  walker.slide == nil, !walker.burning,
                  let duration = clipDuration(walker.model, Self.arrestClip), duration.isFinite, duration > 0,
                  visible(SIMD3<Float>(walker.feet) + SIMD3(0, 0, 1.4), SIMD3<Float>(feet) + SIMD3(0, 0, 0.3))
            else { continue }
            chosen = (index, distance, duration)
        }
        guard let chosen else { return false }
        endNightstickStrike(at: chosen.index, advanceCombo: false)
        var walker = walkers[chosen.index]
        endSidearmAction(&walker)
        let toward = feet - walker.feet
        if hypot(toward.x, toward.y) > 0.001 { walker.heading = atan2(toward.x, toward.y) }
        walker.pursuitRoute = nil
        walker.walkingVelocity = .zero
        walker.reaction = Reaction(clip: Self.arrestClip, duration: chosen.duration, startedAt: time, holdsPose: true)
        walkers[chosen.index] = walker
        arrestingOfficer = walker.id
        arrestActionClip = Self.arrestClip
        return true
    }

    func beginVehicleCapture(near access: SIMD3<Double>, facing door: SIMD3<Double>, landing: SIMD3<Double>,
                             at time: Double, clip: String, pullClip: String, clipDuration: (Int, String) -> Double?,
                             visible: (SIMD3<Float>, SIMD3<Float>) -> Bool) -> Bool {
        guard activeArea == 0, wantedLevel > 0, arrestingOfficer == nil, time.isFinite else { return false }
        guard let index = walkers.indices.filter({ index in
            let walker = walkers[index], offset = access - walker.feet
            return pursuingOfficers.contains(walker.id) && walker.health > 0 && !walker.burning && walker.slide == nil &&
                walker.reaction == nil && simd_length_squared(offset) <= 0.75 * 0.75 && abs(offset.z) <= 0.6 &&
                simd_distance_squared(walker.feet, landing) <= 9 &&
                (simd_length_squared(offset) < 0.001 ||
                 visible(SIMD3<Float>(walker.feet) + SIMD3(0, 0, 1), SIMD3<Float>(access) + SIMD3(0, 0, 1)))
        }).min(by: { simd_distance_squared(walkers[$0].feet, access) < simd_distance_squared(walkers[$1].feet, access) }),
              let duration = clipDuration(walkers[index].model, clip), duration.isFinite, duration > 0,
              let pullDuration = clipDuration(walkers[index].model, pullClip), pullDuration.isFinite, pullDuration > 0 else { return false }
        var walker = walkers[index]
        let toward = door - walker.feet
        if hypot(toward.x, toward.y) > 0.001 { walker.heading = atan2(toward.x, toward.y) }
        walker.walkingVelocity = .zero
        walker.pursuitRoute = nil
        walker.reaction = .init(clip: clip, duration: duration, startedAt: time, holdsPose: true)
        walkers[index] = walker
        arrestingOfficer = walker.id
        arrestActionClip = clip
        return true
    }

    func continueVehicleCapture(at time: Double, clip: String, clipDuration: (Int, String) -> Double?) -> Bool {
        guard time.isFinite, hasActiveArrest, arrestActionClip != Self.arrestClip, let arrestingOfficer,
              let index = walkers.firstIndex(where: { $0.id == arrestingOfficer }),
              let duration = clipDuration(walkers[index].model, clip), duration.isFinite, duration > 0 else { return false }
        arrestActionClip = clip
        walkers[index].reaction = .init(clip: clip, duration: duration, startedAt: time, holdsPose: true)
        return true
    }

    var officerHoldingArrestAim: Bool { arrestActionClip == Self.arrestClip && hasActiveArrest }

    var hasActiveArrest: Bool {
        guard let arrestingOfficer, let arrestActionClip else { return false }
        return walkers.contains {
            $0.id == arrestingOfficer && $0.health > 0 && !$0.burning && $0.slide == nil && $0.reaction?.clip == arrestActionClip
        }
    }

    func releaseArrest() {
        if let arrestingOfficer, let index = walkers.firstIndex(where: { $0.id == arrestingOfficer }),
           walkers[index].reaction?.clip == arrestActionClip {
            walkers[index].reaction = nil
        }
        arrestingOfficer = nil
        arrestActionClip = nil
    }

    /// Resolution uses the same authored swing volumes as the local melee
    /// owner, with both admission and contact checked against current cover.
    func advancePoliceNightsticks(at time: Double, target: NativeMeleeTargeting.Candidate?,
                                 strike: (Int, Int) -> NightstickStrike?,
                                 visible: (SIMD3<Float>, SIMD3<Float>) -> Bool) -> [NightstickImpact] {
        guard activeArea == 0, time.isFinite else { return [] }
        guard wantedLevel == 1, arrestingOfficer == nil else {
            for index in walkers.indices where walkers[index].nightstickStrike != nil {
                endNightstickStrike(at: index, advanceCombo: false)
            }
            return []
        }
        func reaches(_ target: NativeMeleeTargeting.Candidate, from walker: Walker,
                     using attack: NightstickStrike, heading: Double) -> Bool {
            let event = NativeMeleeEvent(weapon: 3, attack: 1, aside: nil, feet: SIMD3<Float>(walker.feet),
                                        heading: Float(heading), range: attack.reach, radius: attack.radius, simulationTime: time)
            return NativeMeleeTargeting.select(event: event, candidates: [target], visible: visible) != nil
        }
        var impacts: [NightstickImpact] = []
        for index in walkers.indices where isPolice(walkers[index]) {
            var walker = walkers[index]
            if let attack = walker.nightstickStrike {
                guard pursuingOfficers.contains(walker.id), walker.health > 0, !walker.burning, walker.slide == nil,
                      let reaction = walker.reaction, reaction.clip == attack.clip else {
                    endNightstickStrike(at: index, advanceCombo: false)
                    continue
                }
                if walker.nightstickContactPending, reaction.elapsed >= attack.contact {
                    walkers[index].nightstickContactPending = false
                    if let target, reaches(target, from: walker, using: attack, heading: walker.heading) {
                        impacts.append(.init(origin: walker.feet, damage: attack.damage, knockdown: attack.finishesCombo))
                    }
                }
                if reaction.elapsed >= attack.finish {
                    endNightstickStrike(at: index, advanceCombo: target != nil)
                }
                continue
            }
            guard pursuingOfficers.contains(walker.id), let target, walker.health > 0, !walker.burning,
                  walker.slide == nil, walker.reaction == nil,
                  let attack = strike(walker.model, walker.nextNightstickStrike) else {
                walkers[index].nextNightstickStrike = 0
                continue
            }
            let offset = SIMD3<Double>(target.feet) - walker.feet
            let heading = hypot(offset.x, offset.y) > 0.001 ? atan2(offset.x, offset.y) : walker.heading
            guard reaches(target, from: walker, using: attack, heading: heading) else {
                walkers[index].nextNightstickStrike = 0
                continue
            }
            walker.heading = heading
            walker.pursuitRoute = nil
            walker.walkingVelocity = .zero
            walker.nightstickStrike = attack
            walker.nightstickContactPending = true
            walker.reaction = Reaction(clip: attack.clip, duration: attack.finish, startedAt: time, holdsPose: true)
            walkers[index] = walker
        }
        return impacts
    }

    private func endNightstickStrike(at index: Int, advanceCombo: Bool) {
        var walker = walkers[index]
        if let attack = walker.nightstickStrike {
            if walker.reaction?.clip == attack.clip { walker.reaction = nil }
            walker.nextNightstickStrike = advanceCombo && !attack.finishesCombo ? walker.nextNightstickStrike + 1 : 0
        }
        walker.nightstickStrike = nil
        walker.nightstickContactPending = false
        walkers[index] = walker
    }

    func advancePoliceSidearms(at time: Double, target: NativeMeleeTargeting.Candidate?,
                               profile: (Int) -> PoliceSidearm?,
                               visible: (SIMD3<Float>, SIMD3<Float>) -> Bool) -> [SidearmShot] {
        guard activeArea == 0, time.isFinite else { return [] }
        var shots: [SidearmShot] = []
        for index in walkers.indices where isPolice(walkers[index]) {
            var walker = walkers[index]
            defer { walkers[index] = walker }
            guard pursuingOfficers.contains(walker.id), arrestingOfficer == nil, let target,
                  walker.health > 0, !walker.burning, walker.slide == nil, walker.nightstickStrike == nil,
                  let settings = profile(walker.model) else {
                endSidearmAction(&walker)
                continue
            }
            let feet = SIMD3<Float>(walker.feet)
            let offset = target.feet - feet
            guard abs(offset.z) <= 4, simd_length_squared(offset) <= settings.targetRange * settings.targetRange,
                  visible(feet + SIMD3(0, 0, 1.4), target.feet + SIMD3(0, 0, target.crouching ? 0.75 : 1.2)) else {
                endSidearmAction(&walker)
                continue
            }
            var loopTime = 0.0
            if var action = walker.sidearmAction {
                guard let reaction = walker.reaction, reaction.clip == action.clip else {
                    endSidearmAction(&walker)
                    continue
                }
                if action.markerPending, reaction.elapsed >= settings.fireTime {
                    action.markerPending = false
                    walker.sidearmAction = action
                    walker.sidearmRounds = max(0, (walker.sidearmRounds ?? settings.capacity) - 1)
                    let heading = atan2(Double(offset.x), Double(offset.y))
                    walker.heading = heading
                    shots.append(.init(officer: walker.id, feet: walker.feet, heading: heading, target: target))
                }
                guard reaction.elapsed >= reaction.duration else { continue }
                if action.reloading { walker.sidearmRounds = settings.capacity }
                else { loopTime = settings.loopStart }
                endSidearmAction(&walker)
            }
            guard walker.reaction == nil else { continue }
            let reload = walker.sidearmRounds == 0
            let clip = reload ? settings.reloadClip : settings.fireClip
            let duration = reload ? settings.reloadDuration : settings.loopEnd
            walker.heading = atan2(Double(offset.x), Double(offset.y))
            walker.pursuitRoute = nil
            walker.walkingVelocity = .zero
            walker.sidearmAction = .init(clip: clip, reloading: reload, markerPending: !reload)
            walker.reaction = .init(clip: clip, duration: duration, elapsed: reload ? 0 : loopTime,
                                    startedAt: time, holdsPose: true)
        }
        return shots
    }

    private func endSidearmAction(_ walker: inout Walker) {
        guard let action = walker.sidearmAction else { return }
        if walker.reaction?.clip == action.clip { walker.reaction = nil }
        walker.sidearmAction = nil
    }

    private func policeCanSee(_ point: SIMD3<Double>, range: Double = 28, respondingOnly: Bool = false,
                              loaded: (Int) -> Bool,
                              visible: (SIMD3<Float>, SIMD3<Float>) -> Bool) -> Bool {
        walkers.contains { walker in
            let offset = point - walker.feet
            return isPolice(walker) && (!respondingOnly || canRespond(walker)) &&
                walker.health > 0 && !walker.isDown && !walker.burning &&
                abs(offset.z) <= 4 && simd_length_squared(offset) <= range * range && loaded(walker.model) &&
                visible(SIMD3<Float>(walker.feet) + SIMD3(0, 0, 1.5), SIMD3<Float>(point) + SIMD3(0, 0, 1))
        }
    }

    func reportPlayerGunfire(_ point: SIMD3<Double>, at time: Double,
                             loaded: (Int) -> Bool, visible: (SIMD3<Float>, SIMD3<Float>) -> Bool) {
        guard activeArea == 0, time.isFinite, timestamp.map({ time >= $0 }) ?? true,
              [point.x, point.y, point.z].allSatisfy(\.isFinite),
              policeCanSee(point, loaded: loaded, visible: visible) else { return }
        wanted.record(.gunfire, at: time, witnessed: true, immediate: false)
        lastKnownSuspect = point
    }

    func reportPlayerAttack(_ attack: PlayerAttack, victim: UInt64, from point: SIMD3<Double>, at time: Double,
                            loaded: (Int) -> Bool, visible: (SIMD3<Float>, SIMD3<Float>) -> Bool) {
        guard activeArea == 0, time.isFinite, timestamp.map({ time >= $0 }) ?? true,
              [point.x, point.y, point.z].allSatisfy(\.isFinite),
              let actor = walkers.first(where: { $0.id == victim }), loaded(actor.model) else { return }
        let officer = isPolice(actor)
        let offence: NativeOfflineWanted.Offence
        switch attack {
        case .weapon(4): offence = officer ? .officerStabbing : .stabbing
        case .vehicle where actor.health <= 0: offence = officer ? .fatalOfficerCollision : .fatalCollision
        default: offence = officer ? .officerInjury : .injury
        }
        let witnessed = officer || policeCanSee(point, range: 14, loaded: loaded, visible: visible)
        wanted.record(offence, actor: victim, at: time, witnessed: witnessed, immediate: witnessed)
        if witnessed { lastKnownSuspect = point }
    }

    func reportSeatedDriverShot(generation: UInt64, officer: Bool, from point: SIMD3<Double>, at time: Double,
                                loaded: (Int) -> Bool, visible: (SIMD3<Float>, SIMD3<Float>) -> Bool) {
        guard generation != 0, activeArea == 0, time.isFinite, timestamp.map({ time >= $0 }) ?? true,
              [point.x, point.y, point.z].allSatisfy(\.isFinite) else { return }
        let witnessed = officer || policeCanSee(point, range: 14, loaded: loaded, visible: visible)
        wanted.record(officer ? .officerInjury : .injury, roadGeneration: generation, at: time,
                      witnessed: witnessed, immediate: witnessed)
        if witnessed { lastKnownSuspect = point }
    }

    /// Resolve pedestrian damage before recording an offence. The blast and
    /// the thrower's last visible position are separate observations.
    func applyExplosion(at incident: SIMD3<Float>, player: SIMD3<Double>?, time: Double,
                        damage: (SIMD3<Float>) -> Float, loaded: (Int) -> Bool,
                        visible: (SIMD3<Float>, SIMD3<Float>) -> Bool, duration: (String) -> Double?) {
        let suspect = player.flatMap { point in
            activeArea == 0 && time.isFinite && (timestamp.map { time >= $0 } ?? true)
                && [point.x, point.y, point.z].allSatisfy(\.isFinite) ? point : nil
        }
        let witnessed = suspect.map { point in
            policeCanSee(point, loaded: loaded, visible: { eye, target in
                visible(eye, target) && visible(eye, incident)
            })
        } ?? false
        for index in walkers.indices where walkers[index].health > 0 {
            let walker = walkers[index]
            let impact = Double(damage(SIMD3<Float>(walker.feet)))
            guard receiveDamage(id: walker.id, from: SIMD3<Double>(incident), damage: impact,
                                at: time, duration: duration),
                  let suspect, loaded(walker.model) else { continue }
            reportBlastOrBurn(victim: walker, fatal: walkers[index].health == 0,
                              suspect: suspect, at: time, witnessed: witnessed)
        }
    }

    private func reportBlastOrBurn(victim: Walker, fatal: Bool, suspect: SIMD3<Double>, at time: Double,
                                  witnessed: Bool) {
        let officer = isPolice(victim)
        let offence: NativeOfflineWanted.Offence
        if officer { offence = fatal ? .fatalOfficerBlastOrBurn : .officerBlastOrBurnInjury }
        else { offence = fatal ? .fatalBlastOrBurn : .blastOrBurnInjury }
        // Both effects share an injury category. A Molotov's impact and its
        // subsequent fire should count once for the same injury.
        wanted.record(offence, actor: victim.id, at: time,
                      witnessed: officer || witnessed, immediate: officer || witnessed)
        if witnessed { lastKnownSuspect = suspect }
    }

    private func updatePolice(at time: Double, suspect: SIMD3<Double>?, vehicleDoor: SIMD3<Double>?,
                              roadPolice: RoadPoliceContact, loaded: (Int) -> Bool,
                              visible: (SIMD3<Float>, SIMD3<Float>) -> Bool) {
        guard let suspect else { return }
        let previousLevel = wantedLevel
        // A living officer can prevent decay while unable to fight or see the player.
        let nearby = activeArea == 0 && (roadPolice.nearby || walkers.contains {
            isPolice($0) && $0.health > 0 && loaded($0.model) &&
                simd_distance_squared($0.feet, suspect) <= 18 * 18
        })
        wanted.advance(to: time, policeNearby: nearby, sheltered: activeArea != 0)
        if previousLevel > 0, wantedLevel == 0 { lastKnownSuspect = nil }
        guard wantedLevel > 0, time >= nextPoliceScan else { return }
        nextPoliceScan = time + 0.1
        if activeArea == 0, let vehicleDoor, policeCanSee(vehicleDoor, respondingOnly: true, loaded: loaded, visible: visible) {
            lastKnownSuspect = vehicleDoor
        } else if activeArea == 0, roadPolice.seesPlayer || policeCanSee(suspect, respondingOnly: true, loaded: loaded, visible: visible) {
            lastKnownSuspect = suspect
        }
    }

    /// Transfer the driver to the same grounded pedestrian simulation used by
    /// street actors. Route projection never replaces the chosen exit feet.
    func adoptEscapedDriver(model: Int, feet: SIMD3<Double>, heading: Double, danger: SIMD3<Double>,
                            health: Double = 100, at time: Double, ground: (SIMD3<Double>) -> SIMD3<Double>?) -> UInt64? {
        guard [danger.x, danger.y, danger.z, health].allSatisfy(\.isFinite), health > 0,
              var walker = driverOnFoot(model: model, feet: feet, heading: heading, at: time, ground: ground) else { return nil }
        walker.health = min(100, health)
        walker.escapedVehicle = true
        walker.threat = Threat(origin: danger, expires: time + 5)
        turnAway(&walker, from: danger)
        return addTransferredDriver(walker)
    }

    func canAdoptPulledDriver(model: Int, feet: SIMD3<Double>, heading: Double, at time: Double,
                              ground: (SIMD3<Double>) -> SIMD3<Double>?) -> Bool {
        driverOnFoot(model: model, feet: feet, heading: heading, at: time, ground: ground) != nil
    }

    func adoptPulledDriver(model: Int, feet: SIMD3<Double>, heading: Double, danger: SIMD3<Double>,
                          health: Double, clip: String, length: Double, at time: Double,
                          ground: (SIMD3<Double>) -> SIMD3<Double>?, duration: (String) -> Double?) -> UInt64? {
        guard health.isFinite, health >= 0, length.isFinite, length > 0,
              [danger.x, danger.y, danger.z].allSatisfy(\.isFinite),
              var walker = driverOnFoot(model: model, feet: feet, heading: heading, at: time, ground: ground) else { return nil }
        walker.health = min(100, health)
        var reaction = Reaction(clip: clip, duration: length + 0.3, elapsed: length, isDown: true)
        if health > 0 {
            let recovery = "ped/getup"
            if let span = duration(recovery), span.isFinite, span > 0 { reaction.recovery = (recovery, span) }
            walker.escapedVehicle = true
            walker.threat = Threat(origin: danger, expires: time + 5)
        } else {
            walker.diedAt = time
        }
        walker.reaction = reaction
        return addTransferredDriver(walker)
    }

    func adoptPatrolDriver(generation: UInt64, model: Int, feet: SIMD3<Double>, heading: Double,
                           health: Double = 100, at time: Double, minimumWantedLevel: Int = 1,
                           ground: (SIMD3<Double>) -> SIMD3<Double>?) -> UInt64? {
        guard health.isFinite, health > 0,
              var walker = patrolDriverOnFoot(generation: generation, model: model, feet: feet, heading: heading,
                                               at: time, minimumWantedLevel: minimumWantedLevel, ground: ground) else { return nil }
        walker.health = min(100, health)
        return addTransferredDriver(walker)
    }

    func canAdoptPatrolDriver(generation: UInt64, model: Int, feet: SIMD3<Double>, heading: Double,
                              at time: Double, minimumWantedLevel: Int = 1,
                              ground: (SIMD3<Double>) -> SIMD3<Double>?) -> Bool {
        patrolDriverOnFoot(generation: generation, model: model, feet: feet, heading: heading,
                           at: time, minimumWantedLevel: minimumWantedLevel, ground: ground) != nil
    }

    private func patrolDriverOnFoot(generation: UInt64, model: Int, feet: SIMD3<Double>, heading: Double,
                                    at time: Double, minimumWantedLevel: Int,
                                    ground: (SIMD3<Double>) -> SIMD3<Double>?) -> Walker? {
        guard generation != 0, (1...6).contains(minimumWantedLevel), pedestrianTypes[model]?.lowercased() == "cop",
              !walkers.contains(where: { $0.roadPatrol?.generation == generation }),
              var walker = driverOnFoot(model: model, feet: feet, heading: heading, at: time, ground: ground) else { return nil }
        walker.roadPatrol = (generation, minimumWantedLevel)
        return walker
    }

    private func driverOnFoot(model: Int, feet: SIMD3<Double>, heading: Double, at time: Double,
                              ground: (SIMD3<Double>) -> SIMD3<Double>?) -> Walker? {
        guard activeArea == 0, time.isFinite, timestamp.map({ time >= $0 }) ?? true,
              [feet.x, feet.y, feet.z, heading].allSatisfy(\.isFinite) else { return nil }
        let candidates = graph.pedestrianLinks(near: feet, minimumRange: 0, maximumRange: 28)
        let nearest = candidates.compactMap { link -> (Walker, Double)? in
            var walker = Walker(id: nextID &+ 1, model: model, feet: feet, heading: heading, link: link, travelled: 0)
            let projection = walker.projection(on: link)
            guard Self.isSameFloor(projection.point, as: feet, ground: ground) else { return nil }
            walker.travelled = projection.distance
            return (walker, Self.distanceSquared(projection.point, feet))
        }.min { $0.1 < $1.1 }
        guard var walker = nearest?.0 else { return nil }
        walker.displacedFromRoute = true
        return walker
    }

    private func addTransferredDriver(_ walker: Walker) -> UInt64 {
        nextID = walker.id
        walkers.append(walker)
        return walker.id
    }

    /// Keep a just-released driver's model through the escape. The same
    /// bounded page store is used before and after the ownership change.
    func pedestrianPageDemand(near viewer: SIMD3<Double>) -> (escaping: [Int], nearby: [Int]) {
        let ordered = walkers.sorted { simd_distance_squared($0.feet, viewer) < simd_distance_squared($1.feet, viewer) }
        let escaping = ordered.filter { $0.escapedVehicle && $0.threat != nil && $0.health > 0 }
        return (escaping.map(\.model), ordered.map(\.model))
    }

    /// An accepted local firearm event alerts only the current offline scene.
    func hearGunfire(from origin: SIMD3<Double>, at time: Double) {
        guard activeArea != nil, time.isFinite, timestamp.map({ time >= $0 }) ?? true,
              origin.x.isFinite, origin.y.isFinite, origin.z.isFinite else { return }
        for index in walkers.indices where walkers[index].health > 0 && !isPolice(walkers[index]) {
            let offset = walkers[index].feet - origin
            guard abs(offset.z) <= 8, offset.x * offset.x + offset.y * offset.y <= 35 * 35 else { continue }
            walkers[index].threat = Threat(origin: origin, expires: time + 5)
        }
    }

    func applyFireStream(weapon: Int, elapsed: Double, source: String? = nil, reaches: (Walker) -> Bool) {
        guard activeArea != nil, elapsed.isFinite, elapsed > 0 else { return }
        switch weapon {
        case 37:
            for walker in walkers where walker.health > 0 && !walker.burning && reaches(walker) {
                walker.exposure.light(by: source, duration: NativeOriginalWorldEffects.installedFireDuration)
            }
        case 42:
            for walker in walkers where walker.burning && reaches(walker) {
                walker.exposure.douse(min(elapsed, 0.1))
            }
        default: break
        }
    }

    func strike(_ event: NativeMeleeEvent, damage: Double, at time: Double, loaded: (Int) -> Bool,
                visible: (SIMD3<Float>, SIMD3<Float>) -> Bool,
                reportOffence: Bool = false, duration: (String) -> Double?) -> Bool {
        guard damage.isFinite, damage > 0 else { return false }
        let candidates = walkers.filter { $0.health > 0 && loaded($0.model) }.map { walker in
            NativeMeleeTargeting.Candidate(id: String(walker.id), feet: SIMD3<Float>(walker.feet),
                                           heading: Float(walker.heading), down: walker.isDown)
        }
        guard let target = NativeMeleeTargeting.select(event: event, candidates: candidates, visible: visible),
              let id = UInt64(target.id),
              receiveDamage(id: id, from: SIMD3<Double>(event.feet), damage: damage, at: time, duration: duration)
        else { return false }

        let incident = SIMD3<Double>(target.point)
        let attacker = SIMD3<Double>(event.feet)
        if reportOffence {
            reportPlayerAttack(.weapon(event.weapon), victim: id, from: attacker, at: time, loaded: loaded, visible: visible)
        }
        for index in walkers.indices {
            let witness = walkers[index]
            guard witness.id != id, witness.health > 0, !witness.isDown, !isPolice(witness), loaded(witness.model),
                  abs(witness.feet.z - attacker.z) <= 3,
                  Self.distanceSquared(witness.feet, incident) <= 12 * 12,
                  visible(SIMD3<Float>(witness.feet) + SIMD3(0, 0, 1.5), target.point) else { continue }
            walkers[index].threat = Threat(origin: attacker, expires: time + 5)
        }
        return true
    }

    func receiveDamage(id: UInt64, from attacker: SIMD3<Double>, damage: Double, at time: Double,
                       vehicleImpact: VehicleImpact? = nil, duration: (String) -> Double?) -> Bool {
        guard damage.isFinite, damage > 0, time.isFinite,
              attacker.x.isFinite, attacker.y.isFinite, attacker.z.isFinite,
              let index = walkers.firstIndex(where: { $0.id == id && $0.health > 0 }) else {
            return false
        }
        var walker = walkers[index]
        walker.health = max(0, walker.health - damage)
        let offset = attacker - walker.feet
        let side = offset.x * cos(walker.heading) - offset.y * sin(walker.heading)
        let front = offset.x * sin(walker.heading) + offset.y * cos(walker.heading)
        let hit = abs(front) >= abs(side) ? (front >= 0 ? "ped/hit_front" : "ped/hit_back")
                                         : (side >= 0 ? "ped/hit_r" : "ped/hit_l")
        let fallback = walker.health > 0 ? hit : "ped/ko_shot_front"
        let impactClip = front >= 0 ? "ped/ko_skid_front" : "ped/ko_skid_back"
        if vehicleImpact == nil, walker.isDown {
            // A second hit must neither raise a downed actor into a standing
            // flinch nor finish a fatal get-up.
            if walker.health == 0, let prior = walker.reaction?.priorPose {
                walker.reaction = Reaction(clip: prior.clip, duration: prior.duration,
                                           elapsed: prior.duration, isDown: true)
            }
        } else if let impact = vehicleImpact, impact.speed.isFinite, impact.speed >= 3,
           let length = duration(impactClip), length.isFinite, length > 0 {
            var reaction = Reaction(clip: impactClip, duration: length, isDown: true, startedAt: time)
            let direction = impact.direction
            let magnitude = hypot(direction.x, direction.y)
            if magnitude.isFinite, magnitude > 0.01 {
                let speed = min(12, 0.6 * impact.speed)
                let velocity = SIMD3(direction.x, direction.y, 0) * (speed / magnitude)
                walker.slide = ImpactSlide(from: impact.body, startedAt: time, initialVelocity: velocity,
                                           timeRemaining: min(length, 0.55))
            }
            let stand = front >= 0 ? "ped/getup" : "ped/getup_front"
            if walker.health > 0, let recoveryLength = duration(stand), recoveryLength.isFinite, recoveryLength > 0 {
                reaction.recovery = (stand, recoveryLength)
            }
            walker.reaction = reaction
        } else if let length = duration(fallback), length.isFinite, length > 0 {
            walker.reaction = Reaction(clip: fallback, duration: length)
        } else {
            walker.reaction = nil
        }
        if walker.health > 0 {
            walker.threat = Threat(origin: attacker, expires: time + 5)
        } else {
            walker.threat = nil
            walker.diedAt = time
            if walker.reaction == nil {
                walker.walkBlend = 0
                walker.runBlend = 0
            }
        }
        walkers[index] = walker
        return true
    }

    func step(time: Double, focus: SIMD3<Double>, hour: Double, weekend: Bool, area: Int = 0,
              active: Bool, ground: (SIMD3<Double>) -> SIMD3<Double>?, displaced: Displacement? = nil,
              policeSuspect: SIMD3<Double>? = nil,
              policeVehicleDoor: SIMD3<Double>? = nil,
              roadPolice: RoadPoliceContact = .init(),
              policeModelLoaded: (Int) -> Bool = { _ in false },
              policeSight: (SIMD3<Float>, SIMD3<Float>) -> Bool = { _, _ in false },
              gravity: Double = 20,
              walkSpeed: (Int) -> Double?,
              runSpeed: (Int) -> Double? = { _ in nil },
              turningRate: (Int) -> Double? = { _ in nil }, lookDuration: (Int) -> Double?,
              hazardContact: ((SIMD3<Double>) -> HazardContact)? = nil,
              reactionDuration: (Int, String) -> Double? = { _, _ in nil }) {
        guard time.isFinite, (0...255).contains(area) else { timestamp = nil; return }
        enterArea(area, at: time)
        guard active else { timestamp = nil; return }
        guard timestamp.map({ time >= $0 }) ?? true else { return }
        defer { timestamp = time }
        let elapsed = min(0.075, max(0, time - (timestamp ?? time)))
        walkers.removeAll {
            simd_distance_squared($0.feet, focus) > 85 * 85 ||
                ($0.diedAt.map { time - $0 >= 12 } ?? false)
        }
        updatePolice(at: time, suspect: policeSuspect, vehicleDoor: policeVehicleDoor, roadPolice: roadPolice,
                     loaded: policeModelLoaded, visible: policeSight)
        if time >= nextAdmission {
            nextAdmission = time + 1.5
            admit(at: focus, hour: hour, weekend: weekend, area: area, withPolice: policeSuspect != nil,
                  ground: ground, move: displaced)
        }
        if area == 0, let suspect = policeSuspect, wantedLevel > 0 {
            let candidates = walkers.filter {
                canRespond($0) && $0.health > 0 && !$0.burning && !$0.isDown && policeModelLoaded($0.model)
            }
            pursuingOfficers = Set(candidates.sorted {
                let first = simd_distance_squared($0.feet, suspect), second = simd_distance_squared($1.feet, suspect)
                let firstPatrol = $0.roadPatrol != nil && first <= 24 * 24
                let secondPatrol = $1.roadPatrol != nil && second <= 24 * 24
                if firstPatrol != secondPatrol { return firstPatrol }
                return first == second ? $0.id < $1.id : first < second
            }.prefix(wanted.pursuitLimit).map(\.id))
        } else { pursuingOfficers.removeAll() }
        guard elapsed > 0 else { return }
        for index in walkers.indices {
            var walker = walkers[index]
            let before = walker.feet
            walker.walkingVelocity = .zero
            defer { walkers[index] = walker }
            if let threat = walker.threat, time >= threat.expires { walker.threat = nil }
            if let displaced { walker.slideAfterImpact(at: time, elapsed: elapsed, gravity: gravity, move: displaced) }
            if let hazardContact, walker.health > 0,
               let burn = Self.applyHazards(to: &walker, contact: hazardContact(walker.feet),
                                            time: time, elapsed: elapsed, duration: reactionDuration),
               activeArea == 0, let suspect = policeSuspect, policeModelLoaded(walker.model) {
                let actor = SIMD3<Float>(walker.feet) + SIMD3(0, 0, 1)
                let witnessed = policeCanSee(suspect, loaded: policeModelLoaded, visible: { eye, target in
                    policeSight(eye, target) && policeSight(eye, actor)
                })
                reportBlastOrBurn(victim: walker, fatal: burn == .fatal, suspect: suspect, at: time, witnessed: witnessed)
            }
            if var reaction = walker.reaction {
                let increment = reaction.startedAt.map { min(elapsed, max(0, time - $0)) } ?? elapsed
                if reaction.holdsPose || walker.slide?.verticalSpeed != nil {
                    reaction.elapsed = min(reaction.duration, reaction.elapsed + increment)
                    walker.reaction = reaction
                } else {
                    reaction.elapsed += increment
                    if let prior = reaction.priorPose, let displaced, walker.health > 0,
                       displaced(walker.feet, .zero, .standing)?.supported != true {
                        walker.reaction = Reaction(clip: prior.clip, duration: prior.duration, elapsed: prior.duration,
                                                   isDown: true, recovery: (reaction.clip, reaction.duration))
                    } else if walker.health <= 0 || reaction.elapsed < reaction.duration {
                        walker.reaction = reaction
                    } else if let recovery = reaction.recovery {
                        if let displaced, displaced(walker.feet, .zero, .standing)?.supported != true {
                            reaction.elapsed = reaction.duration
                            walker.reaction = reaction
                        } else {
                            walker.reaction = Reaction(clip: recovery.clip, duration: recovery.duration,
                                                       elapsed: reaction.elapsed - reaction.duration, isDown: true,
                                                       priorPose: (reaction.clip, reaction.duration))
                        }
                    } else {
                        walker.reaction = nil
                    }
                }
                walker.blendMotion(elapsed: elapsed, moving: false, running: false)
                continue
            }
            guard walker.health > 0, let pace = walkSpeed(walker.model), pace.isFinite, pace > 0 else {
                continue
            }
            defer {
                let travel = walker.feet - before
                walker.walkingVelocity = SIMD3(travel.x, travel.y, 0) / elapsed
            }
            let turn = turningRate(walker.model) ?? 4
            if pursuingOfficers.contains(walker.id),
               let target = lastKnownSuspect, abs(target.z - walker.feet.z) <= 4, let displaced {
                let run = runSpeed(walker.model).flatMap { (0.2...8).contains($0) ? $0 : nil }
                let atVehicleDoor = policeVehicleDoor.map { Self.distanceSquared($0, target) < 0.01 } ?? false
                pursue(&walker, target: target, at: time, elapsed: elapsed, pace: run ?? pace, running: run != nil,
                        stopDistance: atVehicleDoor ? 0.35 : 1.4, turningRate: turn, ground: ground, move: displaced)
                continue
            }
            walker.pursuitRoute = nil
            let origin = walker.burning ? focus : walker.threat?.origin
            if let origin { turnAway(&walker, from: origin) }
            let run = origin.flatMap { _ in runSpeed(walker.model) }.flatMap { (0.2...8).contains($0) ? $0 : nil }
            if walker.displacedFromRoute, let displaced {
                if !Self.isSameFloor(walker.projection(on: walker.link).point, as: walker.feet, ground: ground) {
                    if time >= walker.nextRouteSearch {
                        walker.nextRouteSearch = time + 1
                        let alternatives = graph.pedestrianLinks(near: walker.feet, minimumRange: 0, maximumRange: 24)
                        let route = alternatives.map { ($0, walker.projection(on: $0)) }
                            .filter { Self.isSameFloor($0.1.point, as: walker.feet, ground: ground) }
                            .min { Self.distanceSquared($0.1.point, walker.feet) < Self.distanceSquared($1.1.point, walker.feet) }
                        if let (link, projection) = route { walker.continueOn(link, at: projection.distance) }
                    }
                    walker.blendMotion(elapsed: elapsed, moving: false, running: false)
                    continue
                }
                let blocked = walker.rejoinRoute(elapsed: elapsed, pace: run ?? pace, turningRate: turn,
                                                running: run != nil, move: displaced)
                if blocked, walker.escapedVehicle, let origin, time >= walker.nextRouteSearch {
                    walker.nextRouteSearch = time + 1
                    if let (link, along) = reachableEscapeLink(for: walker, from: origin, ground: ground, move: displaced) {
                        walker.continueOn(link, at: along)
                    }
                }
                continue
            }
            let duration = lookDuration(walker.model).flatMap { (0...10).contains($0) ? $0 : nil } ?? 0
            if walker.advance(at: time, elapsed: elapsed, pace: run ?? pace, lookDuration: duration,
                              turningRate: turn, evading: origin != nil,
                              running: run != nil, ground: ground, move: displaced) {
                let exits = graph.pedestrianLinks(from: walker.link.to)
                let next: NativeOriginalPathGraph.PedestrianLink?
                if let origin {
                    let safety = Self.distanceSquared(walker.feet, origin)
                    next = exits.filter { Self.distanceSquared($0.end, origin) > safety + 1 && ground($0.end) != nil }
                        .max { Self.distanceSquared($0.end, origin) < Self.distanceSquared($1.end, origin) }
                } else {
                    next = exits.first { $0.to != walker.link.from } ?? exits.first
                }
                if let nextLink = next,
                   simd_distance(walker.feet, nextLink.start) < 1.5 {
                    walker.continueOn(nextLink)
                }
            }
        }
    }

    private func pursue(_ walker: inout Walker, target: SIMD3<Double>, at time: Double, elapsed: Double,
                         pace: Double, running: Bool, stopDistance: Double, turningRate: Double,
                         ground: (SIMD3<Double>) -> SIMD3<Double>?, move: Displacement) {
        if let route = walker.pursuitRoute, Self.distanceSquared(route.target, target) > 4 {
            walker.pursuitRoute = nil
        }
        let waypoint = walker.pursuitRoute?.points.first
        switch walker.followSuspect(at: waypoint ?? target, stop: waypoint == nil ? stopDistance : 0.18,
                                    elapsed: elapsed, pace: pace, running: running, turningRate: turningRate, move: move) {
        case .moving:
            break
        case .arrived:
            walker.pursuitRoute?.points.removeFirst()
            if walker.pursuitRoute?.points.isEmpty == true { walker.pursuitRoute = nil }
        case .obstructed:
            walker.pursuitRoute = nil
            guard time >= walker.nextRouteSearch else { return }
            walker.nextRouteSearch = time + 0.6
            if let points = pursuitDetour(from: walker.feet, to: target, ground: ground, move: move) {
                walker.pursuitRoute = PursuitRoute(target: target, points: points[...])
            }
        }
    }

    private func pursuitDetour(from feet: SIMD3<Double>, to target: SIMD3<Double>,
                                ground: (SIMD3<Double>) -> SIMD3<Double>?, move: Displacement) -> [SIMD3<Double>]? {
        typealias Address = NativeOriginalPathGraph.Address
        func passable(_ start: SIMD3<Double>, _ finish: SIMD3<Double>) -> Bool {
            let offset = SIMD3(finish.x - start.x, finish.y - start.y, 0)
            guard abs(start.z - finish.z) < 1.5 else { return false }
            if simd_length_squared(offset) < 0.01 { return true }
            guard let resolved = move(start, offset, .standing), resolved.supported else { return false }
            return simd_distance_squared(resolved.feet, finish) < 0.18 * 0.18
        }
        var supported: [Address: SIMD3<Double>] = [:]
        func floor(_ address: Address, _ position: SIMD3<Double>) -> SIMD3<Double>? {
            if let cached = supported[address] { return cached }
            guard let point = ground(position), abs(point.z - position.z) < 1 else { return nil }
            supported[address] = point
            return point
        }
        func joins(near point: SIMD3<Double>, exiting: Bool) -> [(Address, Double)] {
            var seen = Set<Address>()
            var matches: [(Address, Double)] = []
            let candidates = graph.pedestrianLinks(near: point, minimumRange: 0, maximumRange: 15).prefix(8)
                .flatMap { [($0.from, $0.start), ($0.to, $0.end)] }
                .sorted { Self.distanceSquared($0.1, point) < Self.distanceSquared($1.1, point) }
            for (address, position) in candidates {
                guard seen.insert(address).inserted, let bound = floor(address, position) else { continue }
                let length = simd_distance(point, bound)
                guard length < 18, exiting ? passable(bound, point) : passable(point, bound) else { continue }
                matches.append((address, length))
                // The closest endpoints can be two ends of the same isolated
                // sidewalk. Keep a second pair available for the route search.
                if matches.count == 4 { break }
            }
            return matches
        }
        var best: [SIMD3<Double>]?
        var shortest = 45.0
        let starts = joins(near: feet, exiting: false)
        guard !starts.isEmpty else { return nil }
        let ends = joins(near: target, exiting: true)
        var tested: [Address: [Address: Bool]] = [:]
        for (start, approach) in starts {
            for (end, finish) in ends {
                guard approach + finish < shortest else { continue }
                let route = try? graph.route(from: start, to: end, kind: .ped, maximumExpandedNodes: 32,
                                             maximumReturnedNodes: 12, withinLoadedAreas: true) { from, to in
                    if let passable = tested[from.address]?[to.address] { return passable }
                    guard let a = floor(from.address, from.position), let b = floor(to.address, to.position) else { return false }
                    let clear = passable(a, b)
                    tested[from.address, default: [:]][to.address] = clear
                    return clear
                }
                guard let route, approach + route.distance + finish < shortest else { continue }
                let points = route.addresses.compactMap { supported[$0] }
                guard points.count == route.addresses.count else { continue }
                shortest = approach + route.distance + finish
                best = points
            }
        }
        return best
    }

    private static func applyHazards(to walker: inout Walker, contact: HazardContact, time: Double,
                                     elapsed: Double, duration: (Int, String) -> Double?) -> BurnDamage? {
        guard contact.flame || contact.gas || walker.exposure.burning || walker.exposure.coughing else { return nil }
        if contact.submerged { walker.exposure.clearGas() }
        let hits = walker.exposure.stepInstalledExposure(delta: elapsed, touchesFlame: contact.flame,
            inhalesGas: contact.gas && !contact.submerged, swimming: contact.submerged,
            fireDamagePerSecond: 25, flameSource: contact.flameSource)
        var playerBurn: BurnDamage?
        for hit in hits where walker.health > 0 {
            walker.health = max(0, walker.health - hit.amount)
            if hit.weapon == 37, hit.amount > 0, hit.source == playerAttackOwner {
                playerBurn = walker.health == 0 ? .fatal : .injury
            }
        }
        if walker.health == 0 {
            walker.exposure.reset()
            walker.threat = nil
            walker.diedAt = time
            if let prior = walker.reaction?.priorPose {
                walker.reaction = Reaction(clip: prior.clip, duration: prior.duration, elapsed: prior.duration, isDown: true)
            } else if !walker.isDown {
                let clip = "ped/ko_shot_front"
                walker.reaction = duration(walker.model, clip).flatMap { length in
                    length.isFinite && length > 0 ? Reaction(clip: clip, duration: length, isDown: true, startedAt: time) : nil
                }
            }
            return playerBurn
        }
        let cough = "ped/gas_cwr"
        if walker.burning || contact.submerged {
            if walker.reaction?.clip == cough { walker.reaction = nil }
        } else if walker.exposure.coughing, walker.reaction == nil,
                  let length = duration(walker.model, cough), length.isFinite, length > 0 {
            walker.reaction = Reaction(clip: cough, duration: length, startedAt: time)
        }
        return playerBurn
    }

    private static func distanceSquared(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> Double {
        let x = a.x - b.x, y = a.y - b.y
        return x * x + y * y
    }

    private static func isSameFloor(_ point: SIMD3<Double>, as feet: SIMD3<Double>,
                                    ground: (SIMD3<Double>) -> SIMD3<Double>?) -> Bool {
        guard let floor = ground(point) else { return false }
        return abs(floor.z - feet.z) <= 0.65
    }

    /// A wreck can block the nearest pavement even after the door exit fits.
    /// Use the standing sweep to find another original link the actor can approach.
    private func reachableEscapeLink(for walker: Walker, from danger: SIMD3<Double>,
                                     ground: (SIMD3<Double>) -> SIMD3<Double>?, move: Displacement)
        -> (NativeOriginalPathGraph.PedestrianLink, Double)? {
        let safety = Self.distanceSquared(walker.feet, danger)
        let routes = graph.pedestrianLinks(near: walker.feet, minimumRange: 0, maximumRange: 28)
        let candidates = routes.filter { link in
            (link.from != walker.link.from || link.to != walker.link.to) &&
            (link.from != walker.link.to || link.to != walker.link.from)
        }.map { ($0, walker.projection(on: $0)) }.sorted {
            Self.distanceSquared($0.1.point, walker.feet) < Self.distanceSquared($1.1.point, walker.feet)
        }
        for (link, projection) in candidates.prefix(8) {
            let offset = SIMD3(projection.point.x - walker.feet.x, projection.point.y - walker.feet.y, 0)
            let distance = hypot(offset.x, offset.y)
            guard distance > 0.02, Self.distanceSquared(projection.point, danger) >= safety,
                  Self.isSameFloor(projection.point, as: walker.feet, ground: ground) else { continue }
            let direction = offset / distance
            let reach = min(0.9, distance)
            guard let next = move(walker.feet, direction * reach, .standing), next.supported,
                  simd_dot(next.feet - walker.feet, direction) >= reach * 0.75 else { continue }
            return (link, projection.distance)
        }
        return nil
    }

    private func turnAway(_ walker: inout Walker, from origin: SIMD3<Double>) {
        let link = walker.link
        guard Self.distanceSquared(link.start, origin) > Self.distanceSquared(link.end, origin) + 1,
              let reverse = graph.pedestrianLinks(from: link.to).first(where: { $0.to == link.from }) else { return }
        walker.continueOn(reverse, at: max(0, reverse.length - walker.travelled))
    }

    private func patrolModel(at point: SIMD3<Float>) -> Int? {
        let city = tables.mapZones.first { $0.contains(point) }?.level
        let name: String
        switch city {
        case 1: name = "lapd1"
        case 2: name = "sfpd1"
        case 3: name = "lvpd1"
        default: name = "csher"
        }
        guard let id = models[name], pedestrianTypes[id]?.lowercased() == "cop" else { return nil }
        return id
    }

    private func admit(at focus: SIMD3<Double>, hour: Double, weekend: Bool, area: Int, withPolice: Bool,
                       ground: (SIMD3<Double>) -> SIMD3<Double>?, move: Displacement?) {
        let point = SIMD3<Float>(focus)
        guard let row = tables.cycle(at: point, hour: hour, weekend: weekend) else { return }
        let quota = min(5, Int(row[0]))
        let policeQuota = area == 0 && withPolice ? max(row[4] > 0 ? 1 : 0, wanted.pursuitLimit) : 0
        if policeQuota > 0, walkers.count < quota + wanted.pursuitLimit,
           walkers.lazy.filter({ self.isPolice($0) && $0.health > 0 }).count < policeQuota,
           let patrol = patrolModel(at: point),
           placeWalker(model: patrol, near: focus, preferNearby: true, ground: ground, move: move) { return }
        guard walkers.count < quota else { return }
        guard walkers.count < min(quota, Int(row[0]) * Int(row[5]) / 100) else { return }
        let groups = tables.civilianGroups(at: point, hour: hour, weekend: weekend).compactMap { group -> ([Int], Int)? in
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
        _ = placeWalker(model: model, near: focus, ground: ground, move: move)
    }

    private func placeWalker(model: Int, near focus: SIMD3<Double>, preferNearby: Bool = false,
                             ground: (SIMD3<Double>) -> SIMD3<Double>?, move: Displacement?) -> Bool {
        let links = graph.pedestrianLinks(near: focus, minimumRange: 22)
        let choices = preferNearby ? links : links.shuffled()
        for link in choices.prefix(12) {
            let point = (link.start + link.end) * 0.5
            guard walkers.allSatisfy({ simd_distance_squared($0.feet, point) > 7 * 7 }),
                  let feet = ground(point), ground(link.end) != nil,
                  !preferNearby || abs(feet.z - focus.z) < 3 else { continue }
            if let move, move(feet, .zero, .standing)?.supported != true { continue }
            nextID &+= 1
            walkers.append(.init(id: nextID, model: model, feet: feet, heading: link.heading,
                                 link: link, travelled: link.length * 0.5))
            return true
        }
        return false
    }
}
