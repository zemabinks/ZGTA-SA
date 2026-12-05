// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import simd

/// Connection-owned traffic presentation. Authoritative records and prediction
/// remain separate; a registered car suppresses its compact traffic source.
/// This does not acquire physics ownership or invent traffic/server AI.
final class NativeAmbientTrafficScene {
    typealias Wire=NativeAmbientTrafficProtocol
    struct Frame {
        let identity:Wire.Identity,generation:UInt64
        let body:NativeAmbientTrafficPresentation.Output
        let speed:Double,health:Double
        let flags:UInt8,crewCount:UInt8?,deadSeats:UInt8,plate:String?
        var braking=false
        var velocity=SIMD3<Double>.zero
        var driverSkin: Int?
        var police = false
        var roadblock = false
        var code:String{"\(identity.model).\(identity.first).\(identity.second).0."}
    }
    private struct Pending {let event:Wire.Event,now:Double,received:Double}
    private struct State {
        let generation:UInt64
        var motion=NativeAmbientTrafficMotion.History()
        var body=NativeAmbientTrafficPresentation(),time:Double?
    }
    let traffic=NativeAmbientTraffic()
    private(set) var source:String?
    private(set) var pendingCount=0,overflowCount=0
    private var pending:[Pending]=[],pendingRecords=0
    private var anchor:(server:Double,local:Double)?
    private var states:[UInt16:State]=[:],staged:[UInt16:State]=[:]
    private var counter=0
    static let maximumPendingEvents=256,maximumPendingRecords=16384

    func reset() {
        traffic.reset();source=nil;pending=[];pendingCount=0;pendingRecords=0
        anchor=nil;states=[:];staged=[:];counter=0;overflowCount=0
    }
    @discardableResult func configure(level:Double,roads:String?,source:String)->Bool {
        if self.source != source{reset();self.source=source}
        let previous=traffic.roadsHash
        let needed=traffic.configure(level:level,roads:roads)
        if previous != traffic.roadsHash || traffic.level<=0 {
            pending=[];pendingCount=0;pendingRecords=0;states=[:];staged=[:]
            if traffic.level<=0{anchor=nil}
        }
        return needed
    }
    @discardableResult func install(_ graph:NativeAmbientTrafficRoads)->Bool {
        guard traffic.level>0,traffic.install(graph)else{return false}
        let buffered=pending;pending=[];pendingCount=0;pendingRecords=0
        for value in buffered{traffic.receive(value.event,serverNow:value.now,received:value.received)}
        return true
    }
    /// Bound initial records while the asynchronous graph load is pending.
    /// Delayed shots are deliberately not replayed as fresh visual effects.
    @discardableResult func receive(_ event:Wire.Event,serverNow:Double,received:Double)->[Wire.Shot] {
        guard traffic.level>0,traffic.roadsHash != nil,serverNow.isFinite,serverNow>0,received.isFinite else{return []}
        staged=[:]
        anchor=(serverNow,received)
        guard traffic.graph==nil else{return traffic.receive(event,serverNow:serverNow,received:received)}
        if case .shots=event{return []}
        guard event.count<=Self.maximumPendingRecords else{return []}
        if pending.count>=Self.maximumPendingEvents || pendingRecords+event.count>Self.maximumPendingRecords {
            // Retire an incomplete prefix as one unit. Metadata alone can
            // never create a car; a subsequent base must establish it again.
            pending=[];pendingRecords=0;overflowCount+=1
        }
        pending.append(.init(event:event,now:serverNow,received:received))
        pendingRecords+=event.count;pendingCount=pending.count
        return []
    }
    /// Model readiness supplies original dimensions. Missing models are not
    /// replaced with decorative geometry. State is staged until a draw occurs.
    func frames(at time:Double,near:SIMD3<Double>,active:Bool,promoted:Set<UInt16>,
                nearbyModel: ((UInt16, SIMD3<Double>) -> Void)? = nil,
                length:(UInt16)->Double?,ray:NativeAmbientTrafficPresentation.DownRay?)->[Frame] {
        staged=[:]
        guard active,time.isFinite,near.x.isFinite,near.y.isFinite,near.z.isFinite,
              let anchor,time>=anchor.local,let graph=traffic.graph else{
            for id in states.keys{states[id]?.time=nil};return []
        }
        let now=anchor.server+(time-anchor.local)*1000
        let actors=traffic.snapshots(serverNow:now)
        let live=Set(actors.map{$0.identity.id}).subtracting(promoted)
        states=states.filter{live.contains($0.key)}
        if counter==Int.max{states=[:];counter=0};counter+=1
        var result:[Frame]=[]
        for var actor in actors where !promoted.contains(actor.identity.id) {
            let id=actor.identity.id
            var work=states[id].flatMap{$0.generation==actor.generation ? $0:nil} ?? State(generation:actor.generation)
            let delta=work.time.map{min(0.25,max(0,time-$0))} ?? 0
            guard let sample=try? NativeAmbientTrafficMotion.present(&actor,history:&work.motion,
                serverNow:now,renderDelta:delta,geometry:graph),
                simd_distance(sample.pose.position,near)<130 else{continue}
            nearbyModel?(actor.identity.model, sample.pose.position)
            guard let length=length(actor.identity.model),length.isFinite,length>0 else{continue}
            let point=sample.sample.pose.position,direction=sample.sample.pose.direction
            let input=NativeAmbientTrafficPresentation.Input(id:id,frame:counter,position:SIMD2(point.x,point.y),
                direction:direction,baseline:point.z,length:length,distance:simd_distance(point,near),delta:delta,
                free:sample.sample.free,freePosition:actor.free.map{SIMD2($0.position.x,$0.position.y)},freeStamp:actor.freeAt,
                speed:sample.sample.speed,side:sample.sample.road?.side ?? actor.road.side,
                aim:sample.sample.road?.aim ?? actor.road.aim,flags:sample.sample.road?.flags ?? actor.flags,
                residual:work.motion.offset,yawResidual:work.motion.yawOffset)
            guard let body=try? work.body.update(input,ray:ray)else{continue}
            work.time=time;staged[id]=work
            result.append(.init(identity:actor.identity,generation:actor.generation,body:body,
                speed:sample.sample.speed,health:actor.health,flags:actor.flags,
                crewCount:actor.crewCount,deadSeats:actor.deadSeats,plate:traffic.plates[id],
                braking:NativeAmbientTrafficPresentation.brakeLamps(speed:sample.sample.speed,
                    wanted:sample.sample.road?.wanted ?? sample.sample.loose?.wanted ?? 0),
                velocity:SIMD3(direction.x*sample.sample.speed,direction.y*sample.sample.speed,0)))
        }
        return result
    }
    /// Called by the actual mesh draw, not by a timer/model request. Failed
    /// or culled candidates do not accumulate correction/wheel history.
    func didPresent(_ id:UInt16,generation:UInt64) {
        guard var work=staged[id],work.generation==generation,
              traffic.actors[id]?.generation==generation else{return}
        work.motion.shown=true;states[id]=work;staged[id]=nil;traffic.markPresented([id])
    }
}

/// Local drivers use the installed road graph and population tables. The
/// existing presentation and chassis owners consume the resulting poses.
final class NativeInstalledTrafficPopulation {
    private enum Reinforcement: UInt16, CaseIterable {
        case tacticalVan = 427, fieldUnit = 490, transport = 433

        var assignment: (vehicle: String, driver: String, level: Int) {
            switch self {
            case .tacticalVan: return ("enforcer", "swat", 4)
            case .fieldUnit: return ("fbiranch", "fbi", 5)
            case .transport: return ("barracks", "army", 6)
            }
        }
    }

    static func wantedLevelRequired(for model: UInt16) -> Int {
        Reinforcement(rawValue: model)?.assignment.level ?? 2
    }

    struct RoadblockApproach {
        let heading: SIMD2<Double>
        let speed: Double
    }

    struct Pursuit {
        let lastSeen: SIMD3<Double>
        let level: Int
        var stopNear: SIMD3<Double>?
        var roadblockApproach: RoadblockApproach?

        func admits(model: UInt16) -> Bool {
            level >= NativeInstalledTrafficPopulation.wantedLevelRequired(for: model)
        }
    }
    static let dismountRange = 20.0
    static let dismountSpeed = 0.6

    fileprivate struct Roadblock {
        let stop: Double
        let expires: Double
        var released = false
    }

    static func pursuitStopClearance(from origin: SIMD3<Double>, along forward: SIMD2<Double>,
                                    near stop: SIMD3<Double>?) -> Double? {
        guard let stop else { return nil }
        let offset = stop - origin
        let along = offset.x * forward.x + offset.y * forward.y
        let cross = offset.x * forward.y - offset.y * forward.x
        guard along >= 0, abs(cross) < 6.5, abs(offset.z) < 2.5 else { return nil }
        return max(0, along - 9)
    }

    static func isReadyToDismount(from origin: SIMD3<Double>, speed: Double, near stop: SIMD3<Double>?) -> Bool {
        guard let stop else { return false }
        return abs(speed) <= dismountSpeed && abs(origin.z - stop.z) < 2.5
            && simd_distance_squared(origin, stop) <= dismountRange * dismountRange
    }

    struct Car {
        let id: UInt16
        let generation: UInt64
        let model: UInt16
        let driverSkin: Int?
        var police = false
        var link: NativeOriginalPathGraph.VehicleLink
        var distance: Double
        var position: SIMD3<Double>
        var direction: SIMD2<Double>
        var speed = 0.0
        var stoppedFor = 0.0
        var presentation = NativeAmbientTrafficPresentation()
        var junction = Junction()
        fileprivate var roadblock: Roadblock?

        var blockingLane: Bool { roadblock?.released == false }
    }

    struct CollisionRoute {
        var link: NativeOriginalPathGraph.VehicleLink
        let police: Bool
        let minimumWantedLevel: Int
        fileprivate var junction = Junction()
        fileprivate var steadyTime = 0.0
        fileprivate var nextSearch = 0.0
        init(link: NativeOriginalPathGraph.VehicleLink, police: Bool = false, minimumWantedLevel: Int = 2) {
            self.link = link
            self.police = police
            self.minimumWantedLevel = minimumWantedLevel
        }
    }

    struct Junction {
        var next: NativeOriginalPathGraph.VehicleLink?
        var refresh = 0.0
    }

    struct RoadControls {
        let steer: Double
        let pedals: SIMD2<Double>
    }

    private let graph: NativeOriginalPathGraph
    private let tables: NativeOriginalPopulationTables
    private let models: [String: UInt16]
    private let driverModels: [String: Int]
    private var serial: UInt64 = 0
    private var lastTime: Double?
    private var nextAdmission = 0.0
    private var nextDispatch = 0.0
    private var nextRoadblock = 0.0
    private var frame = 0
    private(set) var cars: [Car] = []
    static let displacedVehiclePrefix = "zgta-displaced-traffic/"

    func collisionRoute(id: UInt16, generation: UInt64) -> CollisionRoute? {
        cars.first { $0.id == id && $0.generation == generation && $0.driverSkin != nil }
            .map { CollisionRoute(link: $0.link, police: $0.police, minimumWantedLevel: Self.wantedLevelRequired(for: $0.model)) }
    }

    /// Only the car that produced the frame can relinquish its road route.
    func removeForPhysics(id: UInt16, generation: UInt64) -> Bool {
        guard let index = cars.firstIndex(where: { $0.id == id && $0.generation == generation }) else { return false }
        cars.remove(at: index)
        return true
    }

    init(graph: NativeOriginalPathGraph, tables: NativeOriginalPopulationTables, models: [String: UInt16],
         driverModels: [String: Int] = [:]) {
        self.graph = graph
        self.tables = tables
        self.models = models
        self.driverModels = driverModels
    }

    static func chooseDriver(from groups: [(models: [String], weight: UInt8)], available: [String: Int],
                             draw: (Int) -> Int = { Int.random(in: 0..<$0) }) -> Int? {
        let eligible = groups.compactMap { group -> (skins: [Int], weight: Int)? in
            let skins = group.models.compactMap { available[$0] }
            guard !skins.isEmpty, group.weight > 0 else { return nil }
            return (skins, Int(group.weight))
        }
        let total = eligible.reduce(0) { $0 + $1.weight }
        guard total > 0 else { return nil }
        var sample = draw(total)
        for group in eligible {
            if sample < group.weight { return group.skins[draw(group.skins.count)] }
            sample -= group.weight
        }
        return nil
    }

    func advance(at time: Double, near viewer: SIMD3<Double>, hour: Double, weekend: Bool,
                 active: Bool, obstacles: [SIMD3<Double>], pedestrians: [SIMD3<Double>],
                 pursuit: Pursuit? = nil, otherPatrols: [Int] = [],
                 policeReady: (UInt16, Int) -> Bool = { _, _ in true }, length: (UInt16) -> Double?,
                 ground: (SIMD3<Double>) -> SIMD3<Double>?,
                 roadblockClear: (SIMD3<Double>, SIMD3<Double>) -> Bool = { _, _ in false },
                 ray: @escaping NativeAmbientTrafficPresentation.DownRay) -> [NativeAmbientTrafficScene.Frame] {
        defer { lastTime = active ? time : nil }
        guard active, time.isFinite else { return [] }
        let delta = min(0.075, max(0, time - (lastTime ?? time)))
        frame = frame == Int.max ? 0 : frame + 1
        cars.removeAll {
            let range = simd_distance_squared($0.position, viewer)
            return range > 100 * 100 || (!$0.blockingLane && $0.stoppedFor > 12 && (!$0.police || range > 25 * 25))
        }
        if time >= nextAdmission {
            nextAdmission = time + 1.8
            admit(near: viewer, hour: hour, weekend: weekend, ground: ground)
        }
        if let pursuit, pursuit.level >= 2, time >= nextDispatch {
            nextDispatch = time + 2.5
            let assigned = cars.lazy.filter { $0.police && $0.roadblock == nil }.compactMap(\.driverSkin)
            admitPolice(near: viewer, pursuit: pursuit, assigned: Array(assigned) + otherPatrols,
                        occupied: obstacles + pedestrians, ground: ground)
        }
        if let pursuit, pursuit.level >= 3, let approach = pursuit.roadblockApproach,
           time >= nextRoadblock, !cars.contains(where: { $0.roadblock != nil }) {
            nextRoadblock = time + 2.5
            if admitRoadblock(at: time, pursuit: pursuit, approach: approach,
                              occupied: obstacles + pedestrians + cars.map(\.position),
                              policeReady: policeReady, length: length, ground: ground, clear: roadblockClear) {
                nextRoadblock = time + 22
            }
        }
        let traffic = cars.map { ($0.id, $0.position) }
        var visible: [NativeAmbientTrafficScene.Frame] = []
        for index in cars.indices {
            var car = cars[index]
            if let block = car.roadblock, time >= block.expires || (pursuit?.level ?? 0) < 3 {
                car.roadblock?.released = true
            }
            guard let length = length(car.model), length.isFinite, length > 0,
                  !car.police || car.driverSkin.map({ policeReady(car.model, $0) }) == true else {
                cars[index].stoppedFor += delta
                continue
            }
            let forward = car.link.direction
            let remaining = car.link.length - car.distance
            let dispatch = car.police && car.roadblock?.released != true && pursuit?.admits(model: car.model) == true ? pursuit : nil
            let stopAt = car.blockingLane ? car.roadblock?.stop : nil
            let suspect = stopAt == nil ? dispatch?.lastSeen : nil
            let next = remaining < 14 && stopAt == nil ? continuation(after: car.link, toward: suspect, time: time,
                                                     junction: &car.junction, ground: ground) : nil
            var available = remaining + (next?.length ?? 0)
            let redDistance = car.link.distanceToRedLight(at: time, travelled: car.distance, vehicleLength: length)
                ?? next?.distanceToRedLight(at: time, travelled: 0, vehicleLength: length).map { remaining + $0 }
            if let redDistance { available = min(available, redDistance) }
            if let stopAt { available = min(available, max(0, stopAt - car.distance)) }
            let nearby = obstacles + traffic.filter { $0.0 != car.id }.map(\.1)
            available = min(available, Self.clearance(aheadOf: car.position, along: forward, points: nearby, gap: length))
            if let stop = Self.pursuitStopClearance(from: car.position, along: forward, near: dispatch?.stopNear) {
                available = min(available, stop)
            }
            let pedestrianClearance = Self.clearance(aheadOf: car.position, along: forward,
                                                     points: pedestrians, gap: length * 0.5 + 0.85)
            let limit = stopAt == nil ? Self.roadLimit(highway: car.link.highway, pursuing: suspect != nil) : 5
            let step = Self.travel(speed: car.speed, delta: delta, limit: limit, laneClearance: available,
                                   pedestrianClearance: pedestrianClearance)
            let advance = step.distance
            car.speed = step.speed
            let braking = step.braking || redDistance.map { $0 <= 0.35 } == true
                || stopAt.map { $0 - car.distance <= 0.35 } == true
            let segment: NativeOriginalPathGraph.VehicleLink
            let ending: Double
            if let next, advance > remaining {
                segment = next
                ending = advance - remaining
            } else {
                segment = car.link
                ending = min(car.link.length, car.distance + advance)
            }
            let raw = segment.start + (segment.end - segment.start) * (ending / segment.length)
            if let floor = ground(raw) {
                if segment.to != car.link.to { car.junction = .init() }
                car.link = segment
                car.distance = ending
                car.position = floor
            } else { car.speed = 0 }
            let steer = 1 - exp(-5 * delta)
            let direction = car.direction + (car.link.direction - car.direction) * steer
            if simd_length_squared(direction) > 0.25 { car.direction = simd_normalize(direction) }
            car.stoppedFor = car.speed < 0.08 && redDistance == nil ? car.stoppedFor + delta : 0
            let input = NativeAmbientTrafficPresentation.Input(id: car.id, frame: frame,
                position: SIMD2(car.position.x, car.position.y), direction: car.direction, baseline: car.position.z,
                length: length, distance: simd_distance(car.position, viewer), delta: delta, free: false,
                freePosition: nil, freeStamp: nil, speed: car.speed, side: 0, aim: 0, flags: 0, residual: .zero, yawResidual: 0)
            if let body = try? car.presentation.update(input, ray: ray) {
                visible.append(.init(identity: .init(id: car.id, model: car.model, first: 0, second: 0),
                    generation: car.generation, body: body, speed: car.speed, health: 1000,
                    flags: dispatch == nil ? 0 : 2, crewCount: nil, deadSeats: 0, plate: nil, braking: braking,
                    velocity: SIMD3(car.direction.x * car.speed, car.direction.y * car.speed, 0),
                    driverSkin: car.driverSkin, police: car.police, roadblock: car.blockingLane))
            }
            cars[index] = car
        }
        return visible
    }

    static func clearance(aheadOf origin: SIMD3<Double>, along forward: SIMD2<Double>,
                          points: [SIMD3<Double>], gap: Double) -> Double {
        var available = Double.infinity
        for point in points {
            let offset = point - origin
            let ahead = offset.x * forward.x + offset.y * forward.y
            let side = abs(offset.x * forward.y - offset.y * forward.x)
            if ahead > 0, side < 2.3, abs(offset.z) < 1.6 { available = min(available, max(0, ahead - gap)) }
        }
        return available
    }

    static func travel(speed: Double, delta: Double, limit: Double, laneClearance: Double,
                       pedestrianClearance: Double) -> (distance: Double, speed: Double, braking: Bool) {
        let brakingRate = 3.5
        let wanted = targetSpeed(limit: limit, clearance: min(laneClearance, pedestrianClearance))
        let steppedSpeed = speed + min(2.1 * delta, max(-brakingRate * delta, wanted - speed))
        // A late pedestrian can enter the car's braking distance. Preserve
        // the residual motion so the physical chassis can resolve contact.
        let distance = min(laneClearance, steppedSpeed * delta)
        return (distance, delta > 0 ? distance / delta : steppedSpeed, wanted + 0.2 < speed)
    }

    private static func targetSpeed(limit: Double, clearance: Double) -> Double {
        min(limit, sqrt(max(0, clearance - 0.25) * 7))
    }

    private static func roadLimit(highway: Bool, pursuing: Bool) -> Double {
        if pursuing { return highway ? 23 : 15 }
        return highway ? 17 : 9
    }

    static func reachableCollisionLink(from candidates: [NativeOriginalPathGraph.VehicleLink], position: SIMD3<Double>,
                                       forward: SIMD2<Double>, prior: SIMD2<Double>, length: Double,
                                       ground: (SIMD3<Double>) -> SIMD3<Double>?,
                                       clearance: (SIMD2<Double>, Double) -> Double) -> NativeOriginalPathGraph.VehicleLink? {
        let location = SIMD2(position.x, position.y)
        var best: (link: NativeOriginalPathGraph.VehicleLink, cost: Double)?
        for link in candidates {
            let alignment = simd_dot(link.direction, forward)
            guard alignment > 0.25 else { continue }
            let progress = simd_dot(location - SIMD2(link.start.x, link.start.y), link.direction)
            let travelled = max(0, min(link.length, progress))
            let projection = link.start + (link.end - link.start) * (travelled / link.length)
            let distance = simd_distance(projection, position)
            guard distance < 12, abs(projection.z - position.z) < 1.8, ground(projection) != nil else { continue }
            let target = link.start + (link.end - link.start) * min(1, (travelled + 7) / link.length)
            let offset = SIMD2(target.x, target.y) - location
            let reach = simd_length(offset)
            guard reach > 0.8, simd_dot(offset, forward) > 0.5,
                  ground(target) != nil, clearance(offset / reach, length) >= min(3, reach) else { continue }
            let cost = distance + (1 - alignment) * 3 + (1 - simd_dot(prior, link.direction))
            if best.map({ cost < $0.cost }) ?? true { best = (link, cost) }
        }
        return best?.link
    }

    /// Keep a road mission after the chassis becomes physical. Project onto its
    /// existing lane and feed steering and pedals to the live vehicle solver.
    func collisionControls(route: inout CollisionRoute, position: SIMD3<Double>, forward: SIMD2<Double>,
                           speed: Double, stable: Bool, time: Double, delta: Double, length: Double,
                           pursuit: Pursuit? = nil,
                           ground: (SIMD3<Double>) -> SIMD3<Double>?,
                           clearance: (SIMD2<Double>, Double) -> Double) -> RoadControls? {
        let hold = RoadControls(steer: 0, pedals: SIMD2(0, 0.75))
        guard stable else { route.steadyTime = 0; return nil }
        route.steadyTime = min(0.45, route.steadyTime + delta)
        guard route.steadyTime >= 0.45 else { return hold }

        let location = SIMD2(position.x, position.y)
        func along(_ link: NativeOriginalPathGraph.VehicleLink) -> Double {
            simd_dot(location - SIMD2(link.start.x, link.start.y), link.direction)
        }
        var link = route.link
        var progress = along(link)
        let dispatch = route.police && (pursuit?.level ?? 0) >= route.minimumWantedLevel ? pursuit : nil
        let suspect = dispatch?.lastSeen
        if progress >= link.length, let next = continuation(after: link, toward: suspect, time: time,
                                                             junction: &route.junction, ground: ground) {
            route.link = next
            route.junction = .init()
            link = next
            progress = along(link)
        }
        let travelled = min(link.length, max(0, progress))
        let projection = link.start + (link.end - link.start) * (travelled / link.length)
        func recoverNearby() {
            guard time >= route.nextSearch else { return }
            route.nextSearch = time + 0.6
            if let alternative = Self.reachableCollisionLink(from: graph.vehicleLinks(near: position, range: 0...34),
                position: position, forward: forward, prior: link.direction, length: length,
                ground: ground, clearance: clearance) {
                route.link = alternative
                route.junction = .init()
            }
        }
        guard simd_distance_squared(projection, position) < 8 * 8 else { recoverNearby(); return hold }

        let remaining = link.length - travelled
        let look = min(12, max(5, abs(speed) * 0.65 + 4))
        let next = remaining < 14 ? continuation(after: link, toward: suspect, time: time,
                                                 junction: &route.junction, ground: ground) : nil
        let target: SIMD3<Double>
        if look > remaining, let next {
            target = next.start + (next.end - next.start) * min(1, (look - remaining) / next.length)
        } else {
            target = link.start + (link.end - link.start) * min(1, (travelled + look) / link.length)
        }
        let offset = SIMD2(target.x, target.y) - location
        let ahead = simd_dot(offset, forward)
        guard abs(target.z - position.z) < 3, ground(target) != nil, ahead > 0.25 else { recoverNearby(); return hold }
        let side = offset.x * forward.y - offset.y * forward.x
        let headingError = atan2(side, ahead)
        let steer = max(-0.9, min(0.9, headingError * 2.1))
        var available = remaining + (next?.length ?? 0)
        let stop = link.distanceToRedLight(at: time, travelled: travelled, vehicleLength: length)
            ?? next?.distanceToRedLight(at: time, travelled: 0, vehicleLength: length).map { remaining + $0 }
        if let stop { available = min(available, stop) }
        if let stop = Self.pursuitStopClearance(from: position, along: forward, near: dispatch?.stopNear) {
            available = min(available, stop)
        }
        let limit = Self.roadLimit(highway: link.highway, pursuing: suspect != nil) * max(0.32, cos(headingError))
        let wanted = Self.targetSpeed(limit: limit, clearance: min(available, clearance(forward, length)))
        guard wanted > 0.08 else { return hold }
        let error = wanted - speed
        let pedals = speed < -0.25 ? SIMD2(0, 0.5)
            : SIMD2(min(0.63, max(0, error * 0.15)), min(0.8, max(0, -error * 0.24)))
        return .init(steer: steer, pedals: pedals)
    }

    private func continuation(after link: NativeOriginalPathGraph.VehicleLink,
                              toward suspect: SIMD3<Double>?, time: Double, junction: inout Junction,
                              ground: (SIMD3<Double>) -> SIMD3<Double>?) -> NativeOriginalPathGraph.VehicleLink? {
        if let suspect {
            if time >= junction.refresh {
                let next = Self.pursuitTurn(after: link, toward: suspect, outgoing: graph.vehicleLinks(from:), ground: ground)
                junction = .init(next: next, refresh: time + 0.6)
            }
            return junction.next
        }
        let forward = link.direction
        let next = graph.vehicleLinks(from: link.to).filter {
            $0.to != link.from && simd_dot($0.direction, forward) > 0.5 &&
                simd_distance($0.start, link.end) <= 1.25
        }.max { simd_dot($0.direction, forward) < simd_dot($1.direction, forward) }
        guard let next, ground(next.start) != nil else { return nil }
        // Connect the two lane centres continuously at the shared junction.
        return .init(from: next.from, to: next.to, start: link.end, end: next.end,
                     signal: next.signal, highway: next.highway)
    }

    /// Explore a short window of directed links to avoid committing to the
    /// closest dead end. The first turn still needs a supported road surface.
    static func pursuitTurn(after link: NativeOriginalPathGraph.VehicleLink, toward suspect: SIMD3<Double>,
                            outgoing: (NativeOriginalPathGraph.Address) -> [NativeOriginalPathGraph.VehicleLink],
                            ground: (SIMD3<Double>) -> SIMD3<Double>?) -> NativeOriginalPathGraph.VehicleLink? {
        typealias Link = NativeOriginalPathGraph.VehicleLink
        struct Branch {
            let first: Link
            let tail: Link
            let travelled: Double
            let visited: Set<NativeOriginalPathGraph.Address>
        }
        func joins(after previous: Link) -> [Link] {
            outgoing(previous.to).filter {
                $0.from == previous.to && $0.to != previous.from && simd_dot(previous.direction, $0.direction) > -0.5 &&
                    simd_distance_squared($0.start, previous.end) <= 5.5 * 5.5 &&
                    simd_distance_squared($0.end, previous.end) >= 3 * 3
            }
        }
        var frontier = joins(after: link).compactMap { next -> Branch? in
            let entry = link.end + (next.end - link.end) * min(0.5, 6 / next.length)
            guard ground(link.end) != nil, ground(entry) != nil else { return nil }
            let joined = Link(from: next.from, to: next.to, start: link.end, end: next.end,
                              signal: next.signal, highway: next.highway)
            return Branch(first: joined, tail: next, travelled: 0, visited: [link.from, link.to, next.to])
        }
        func score(_ branch: Branch) -> Double {
            let offset = suspect - branch.tail.start
            let along = simd_dot(SIMD2(offset.x, offset.y), branch.tail.direction)
            let ratio = min(1, max(0, along / branch.tail.length))
            let nearest = branch.tail.start + (branch.tail.end - branch.tail.start) * ratio
            return simd_distance(suspect, nearest) + (branch.travelled + ratio * branch.tail.length) * 0.18
        }
        var best: Branch?
        for _ in 0..<3 {
            let candidates = frontier.sorted { score($0) < score($1) }.prefix(8)
            if let candidate = candidates.first, best.map({ score(candidate) < score($0) }) ?? true {
                best = candidate
            }
            frontier = candidates.flatMap { branch in
                joins(after: branch.tail).filter { !branch.visited.contains($0.to) }.map {
                    Branch(first: branch.first, tail: $0, travelled: branch.travelled + branch.tail.length,
                           visited: branch.visited.union([$0.to]))
                }
            }
        }
        return best?.first
    }

    private func admitPolice(near viewer: SIMD3<Double>, pursuit: Pursuit, assigned: [Int], occupied: [SIMD3<Double>],
                             ground: (SIMD3<Double>) -> SIMD3<Double>?) {
        guard let (model, driver) = nextPoliceAssignment(pursuit: pursuit, assigned: assigned) else { return }
        let lanes = graph.vehicleLinks(near: viewer, range: 34...76)
        for link in lanes {
            let middle = (link.start + link.end) * 0.5
            let distance = simd_distance_squared(middle, pursuit.lastSeen)
            guard simd_distance_squared(link.end, pursuit.lastSeen) < distance,
                  cars.allSatisfy({ simd_distance_squared($0.position, middle) >= 10 * 10 }),
                  occupied.allSatisfy({ simd_distance_squared($0, middle) >= 10 * 10 }),
                  let feet = ground(middle), ground(link.end) != nil else { continue }
            serial &+= 1
            let id = UInt16(truncatingIfNeeded: serial)
            guard !cars.contains(where: { $0.id == id }) else { return }
            cars.append(.init(id: id, generation: serial, model: model, driverSkin: driver, police: true,
                              link: link, distance: link.length * 0.5, position: feet, direction: link.direction))
            return
        }
    }

    private func regionalPatrol(near point: SIMD3<Double>) -> (UInt16, Int)? {
        let city = tables.mapZones.first { $0.contains(SIMD3<Float>(point)) }?.level
        let names: (car: String, driver: String)
        switch city {
        case 1: names = ("copcarla", "lapd1")
        case 2: names = ("copcarsf", "sfpd1")
        case 3: names = ("copcarvg", "lvpd1")
        default: names = ("copcarru", "csher")
        }
        guard let model = models[names.car], let driver = driverModels[names.driver] else { return nil }
        return (model, driver)
    }

    private func nextPoliceAssignment(pursuit: Pursuit, assigned: [Int]) -> (UInt16, Int)? {
        let regional = regionalPatrol(near: pursuit.lastSeen)
        let specialistSkins = Set(Reinforcement.allCases.compactMap { driverModels[$0.assignment.driver] })
        let regionalCount = assigned.filter { !specialistSkins.contains($0) }.count
        if regionalCount == 0, let regional { return regional }
        for reinforcement in Reinforcement.allCases.reversed() {
            let entry = reinforcement.assignment
            guard pursuit.level >= entry.level, models[entry.vehicle] == reinforcement.rawValue,
                  let driver = driverModels[entry.driver], !assigned.contains(driver) else { continue }
            return (reinforcement.rawValue, driver)
        }
        return regionalCount < (pursuit.level == 2 ? 1 : 2) ? regional : nil
    }

    private func admitRoadblock(at time: Double, pursuit: Pursuit, approach: RoadblockApproach, occupied: [SIMD3<Double>],
                                policeReady: (UInt16, Int) -> Bool, length: (UInt16) -> Double?,
                                ground: (SIMD3<Double>) -> SIMD3<Double>?,
                                clear: (SIMD3<Double>, SIMD3<Double>) -> Bool) -> Bool {
        let heading = approach.heading
        guard abs(simd_length_squared(heading) - 1) <= 0.01, approach.speed.isFinite, approach.speed > 5,
              let (model, driver) = regionalPatrol(near: pursuit.lastSeen), policeReady(model, driver),
              let length = length(model), (3...8).contains(length) else { return false }
        let sighting = pursuit.lastSeen
        let lead = min(68, max(48, approach.speed * 2.7 + 4))
        func offset(_ from: SIMD3<Double>, _ to: SIMD3<Double>) -> SIMD2<Double> {
            SIMD2(to.x - from.x, to.y - from.y)
        }
        func along(_ point: SIMD3<Double>) -> Double { simd_dot(offset(sighting, point), heading) }
        func projected(_ link: NativeOriginalPathGraph.VehicleLink, _ distance: Double) -> SIMD3<Double> {
            link.start + (link.end - link.start) * (distance / link.length)
        }
        let lanes = graph.vehicleLinks(near: sighting, range: 0...65)
        let matched = lanes.compactMap { link -> (NativeOriginalPathGraph.VehicleLink, Double)? in
            guard simd_dot(link.direction, heading) >= 0.78 else { return nil }
            let nearest = projected(link, min(link.length, max(0, simd_dot(offset(link.start, sighting), link.direction))))
            let distance = simd_distance_squared(nearest, sighting)
            guard distance < 5 * 5, abs(nearest.z - sighting.z) <= 2 else { return nil }
            return (link, distance)
        }.min { $0.1 < $1.1 }?.0
        guard var link = matched else { return false }
        var visited = Set([link.from, link.to])
        for _ in 0..<12 {
            let alignment = simd_dot(link.direction, heading)
            let margin = length * 0.5 + 2
            let start = max(margin, (lead - along(link.start)) / alignment)
            let stop = start + 8
            if link.signal == nil, stop + margin <= link.length, along(projected(link, stop)) <= min(94, lead + 30) {
                let raw = projected(link, start)
                let zoneStart = projected(link, start - length * 0.5)
                let zoneEnd = projected(link, stop + length * 0.5)
                let blocked = occupied.contains { point in
                    let distance = simd_dot(offset(zoneStart, point), link.direction)
                    let nearest = zoneStart + (zoneEnd - zoneStart) * (min(stop - start + length, max(0, distance)) / (stop - start + length))
                    return simd_distance_squared(nearest, point) < 3 * 3
                }
                if !blocked, let floor = ground(raw),
                   let begin = ground(zoneStart), let end = ground(zoneEnd), ground((zoneStart + zoneEnd) * 0.5) != nil,
                   ground(projected(link, stop)) != nil, clear(begin, end) {
                    serial &+= 1
                    let id = UInt16(truncatingIfNeeded: serial)
                    guard !cars.contains(where: { $0.id == id }) else { return false }
                    var car = Car(id: id, generation: serial, model: model, driverSkin: driver, police: true,
                                  link: link, distance: start, position: floor, direction: link.direction)
                    car.roadblock = .init(stop: stop, expires: time + 15)
                    cars.append(car)
                    return true
                }
            }
            guard along(link.end) < min(90, lead + 27),
                  let next = graph.vehicleLinks(from: link.to).filter({
                      !visited.contains($0.to) && simd_dot($0.direction, heading) >= 0.86
                          && simd_dot($0.direction, link.direction) >= 0.90
                          && simd_distance_squared($0.start, link.end) < 2.5 * 2.5
                  }).max(by: { simd_dot($0.direction, heading) < simd_dot($1.direction, heading) }) else { return false }
            visited.insert(next.to)
            link = next
        }
        return false
    }

    private func admit(near viewer: SIMD3<Double>, hour: Double, weekend: Bool,
                       ground: (SIMD3<Double>) -> SIMD3<Double>?) {
        let focus = SIMD3<Float>(viewer)
        guard let cycle = tables.cycle(at: focus, hour: hour, weekend: weekend),
              cars.lazy.filter({ !$0.police }).count < min(4, Int(cycle[1]) * Int(cycle[5]) / 100) else { return }
        let rows = tables.civilianVehicleGroups(at: focus, hour: hour, weekend: weekend).compactMap { group -> ([UInt16], Int)? in
            let available = group.models.compactMap { models[$0] }
            return available.isEmpty ? nil : (available, Int(group.weight))
        }
        let total = rows.reduce(0) { $0 + $1.1 }
        guard total > 0 else { return }
        var pick = Int.random(in: 0..<total)
        guard let group = rows.first(where: { row in defer { pick -= row.1 }; return pick < row.1 }),
              let model = group.0.randomElement() else { return }
        for link in graph.vehicleLinks(near: viewer).shuffled().prefix(12) where link.signal == nil {
            let middle = (link.start + link.end) * 0.5
            guard cars.allSatisfy({ simd_distance_squared($0.position, middle) >= 9 * 9 }),
                  let feet = ground(middle), ground(link.end) != nil else { continue }
            serial &+= 1
            let id = UInt16(truncatingIfNeeded: serial)
            guard !cars.contains(where: { $0.id == id }) else { return }
            let driver = Self.chooseDriver(from: tables.civilianGroups(at: SIMD3<Float>(feet), hour: hour, weekend: weekend),
                                           available: driverModels)
            cars.append(.init(id: id, generation: serial, model: model, driverSkin: driver,
                              link: link, distance: link.length * 0.5, position: feet, direction: link.direction))
            return
        }
    }
}
