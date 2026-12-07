// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import simd

/// The original service materializes compact traffic as a registered vehicle
/// before ordinary entry. A target prefix is never a registered vehicle ID.
/// No request/ACK here grants local driving or substitutes for server consent.
struct NativeTrafficVehicleEntry {
    struct Pending:Equatable {let trafficID:UInt16,since:Double}
    struct Vehicle {let id:String,trafficID:UInt16?}
    enum Result:Equatable {case waiting,ready(String),expired}
    private(set) var pending:Pending?
    @discardableResult mutating func request(_ id:UInt16,at now:Double)->Bool {
        guard pending==nil,now.isFinite else{return false}
        pending=Pending(trafficID:id,since:now);return true
    }
    mutating func cancel(){pending=nil}
    mutating func poll(at now:Double,vehicles:[Vehicle],ready:(String)->Bool)->Result {
        guard let pending else{return .waiting}
        guard now.isFinite,now>=pending.since,now-pending.since<2.5 else{self.pending=nil;return .expired}
        for vehicle in vehicles where vehicle.trafficID==pending.trafficID && !vehicle.id.isEmpty {
            if ready(vehicle.id){self.pending=nil;return .ready(vehicle.id)}
        }
        return .waiting
    }
}

/// A local approach task, before any seat request or vehicle ownership. The
/// ordinary character motor supplies motion, ground support and collisions;
/// reaching an obstructed door must never teleport the player into a seat.
struct NativeVehicleDoorApproach {
    struct Door {
        let feet:SIMD3<Float>,side:Int
        var staging:SIMD3<Float>?=nil,waypoint:SIMD3<Float>?=nil
    }
    struct Pending {
        let vehicle:String,seat:Int,passengerOnly:Bool,side:Int
        var elapsed:Double=0,stalled:Double=0
        var atDoorStage=false
        var observed:SIMD3<Float>
    }
    enum Result {case waiting(SIMD2<Float>),arrived(Pending),cancelled}
    private(set) var pending:Pending?
    mutating func begin(vehicle:String,seat:Int,passengerOnly:Bool,feet:SIMD3<Float>,side:Int = -1) {
        guard !vehicle.isEmpty,vehicle.utf8.count<=256,(0..<16).contains(seat),
              [-1,1].contains(side),(0..<3).allSatisfy({feet[$0].isFinite}) else{cancel();return}
        pending=Pending(vehicle:vehicle,seat:seat,passengerOnly:passengerOnly,side:side,observed:feet)
    }
    mutating func cancel(){pending=nil}
    mutating func step(delta:Double,feet:SIMD3<Float>,target:Door?,camera:Float,
                       allowed:Bool,interrupted:Bool)->Result {
        guard var task=pending else{return .cancelled}
        guard allowed,!interrupted,delta.isFinite,(0...0.25).contains(delta),camera.isFinite,
              let target,(0..<3).allSatisfy({feet[$0].isFinite && target.feet[$0].isFinite}),
              abs(target.feet.z-feet.z)<1.5 else{cancel();return .cancelled}
        let direct=SIMD2(target.feet.x-feet.x,target.feet.y-feet.y),distance=simd_length(direct)
        guard [target.staging,target.waypoint].compactMap({$0}).allSatisfy({point in
            (0..<3).allSatisfy({point[$0].isFinite})
        }) else{cancel();return .cancelled}
        guard distance<=10 else{cancel();return .cancelled}
        if distance<=0.16 {cancel();return .arrived(task)}
        if let stage=target.staging,simd_distance(SIMD2(feet.x,feet.y),SIMD2(stage.x,stage.y))<=0.16 {task.atDoorStage=true}
        if task.atDoorStage,distance>2.5 {task.atDoorStage=false}
        let next=task.atDoorStage || target.staging==nil ? target.feet:target.waypoint ?? target.staging!
        guard (0..<3).allSatisfy({next[$0].isFinite}),abs(next.z-feet.z)<1.5 else{cancel();return .cancelled}
        let travel=SIMD2(next.x-feet.x,next.y-feet.y),length=simd_length(travel)
        guard length>0.0001 else{cancel();return .cancelled}
        task.elapsed+=delta
        // Accumulate small steps against an anchor, rather than treating
        // every high-refresh movement step as stationary.
        if simd_distance(feet,task.observed)>=0.04 {task.stalled=0;task.observed=feet}
        else{task.stalled+=delta}
        guard task.elapsed<12,task.stalled<1.5 else{cancel();return .cancelled}
        pending=task
        let direction=travel/length
        let forward=SIMD2(sin(camera),cos(camera)),right=SIMD2(cos(camera),-sin(camera))
        // PC point tasks request up to blend 2, falling to 1 at half a metre.
        // Intermediate route corners retain the RUN state's 1.8 blend: easing
        // to an exact corner can stall asymptotically before clearing a bumper.
        var blend=min(2,2*length)
        if !task.atDoorStage,let stage=target.staging,
           simd_distance(SIMD2(next.x,next.y),SIMD2(stage.x,stage.y))>0.0001 {blend=1.8}
        // Convert to the normal locomotion owner's 128/60 stick scale. That
        // owner and the character motor still supply all actual travel.
        let push=blend*(60.0/128)
        return .waiting(SIMD2(simd_dot(direction,right),simd_dot(direction,forward))*push)
    }
}

/// A visibility graph around the original vehicle bounds, expanded for the
/// character capsule. This routes around the vehicle itself; the normal motor
/// still owns world obstacles, support and contact. It grants no seat access.
enum NativeVehicleDoorRoute {
    static func staging(door:SIMD2<Float>,side:Int,minimum:SIMD2<Float>,maximum:SIMD2<Float>)->SIMD2<Float> {
        SIMD2(side<0 ? min(door.x,minimum.x-0.6):max(door.x,maximum.x+0.6),door.y)
    }
    static func waypoint(from:SIMD2<Float>,to:SIMD2<Float>,minimum:SIMD2<Float>,maximum:SIMD2<Float>)->SIMD2<Float>? {
        let low=minimum-SIMD2(repeating:0.6),high=maximum+SIMD2(repeating:0.6)
        guard (0..<2).allSatisfy({from[$0].isFinite && to[$0].isFinite && low[$0].isFinite && high[$0].isFinite && low[$0]<high[$0]}) else{return nil}
        if from.x>low.x+0.0001 && from.x<high.x-0.0001 && from.y>low.y+0.0001 && from.y<high.y-0.0001 {
            // A player already touching a bumper first steps away from it.
            return [SIMD2(low.x,from.y),SIMD2(high.x,from.y),SIMD2(from.x,low.y),SIMD2(from.x,high.y)]
                .min{simd_distance_squared($0,from)<simd_distance_squared($1,from)}
        }
        func clear(_ a:SIMD2<Float>,_ b:SIMD2<Float>)->Bool {
            var enter:Float=0,leave:Float=1
            for axis in 0..<2 {
                let d=b[axis]-a[axis],lo=low[axis]+0.0001,hi=high[axis]-0.0001
                if abs(d)<0.000001 {if a[axis]<=lo || a[axis]>=hi{return true}}
                else {
                    let x=(lo-a[axis])/d,y=(hi-a[axis])/d
                    enter=max(enter,min(x,y));leave=min(leave,max(x,y))
                    if enter>leave{return true}
                }
            }
            return false
        }
        let nodes=[from,to,low,SIMD2(high.x,low.y),high,SIMD2(low.x,high.y)]
        var cost=[Float](repeating:.infinity,count:nodes.count),previous=[Int](repeating:-1,count:nodes.count),visited=Set<Int>()
        cost[0]=0
        for _ in nodes.indices {
            guard let at=nodes.indices.filter({!visited.contains($0)}).min(by:{cost[$0]<cost[$1]}),cost[at].isFinite else{break}
            if at==1 {break}
            visited.insert(at)
            for next in nodes.indices where !visited.contains(next) && clear(nodes[at],nodes[next]) {
                let distance=cost[at]+simd_distance(nodes[at],nodes[next])
                if distance<cost[next] {cost[next]=distance;previous[next]=at}
            }
        }
        guard cost[1].isFinite else{return nil}
        var path=[1],index=1
        while previous[index]>=0 {index=previous[index];path.append(index);if index==0 {break}}
        guard path.last==0 else{return nil}
        return path.reversed().dropFirst().map{nodes[$0]}.first{simd_distance_squared($0,from)>0.000001} ?? to
    }
}
