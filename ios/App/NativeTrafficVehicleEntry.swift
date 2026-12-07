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

/// A local walking task, before any seat request or vehicle ownership. The
/// ordinary character motor supplies motion, ground support and collisions;
/// reaching an obstructed door must never teleport the player into a seat.
struct NativeVehicleDoorApproach {
    struct Door {let feet:SIMD3<Float>,side:Int}
    struct Pending {
        let vehicle:String,seat:Int,passengerOnly:Bool,side:Int
        var elapsed:Double=0,stalled:Double=0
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
    mutating func step(delta:Double,feet:SIMD3<Float>,target:SIMD3<Float>?,camera:Float,
                       allowed:Bool,interrupted:Bool)->Result {
        guard var task=pending else{return .cancelled}
        guard allowed,!interrupted,delta.isFinite,(0...0.25).contains(delta),camera.isFinite,
              let target,(0..<3).allSatisfy({feet[$0].isFinite && target[$0].isFinite}),
              abs(target.z-feet.z)<1.5 else{cancel();return .cancelled}
        let travel=SIMD2(target.x-feet.x,target.y-feet.y),distance=simd_length(travel)
        guard distance<=10 else{cancel();return .cancelled}
        if distance<=0.16 {cancel();return .arrived(task)}
        task.elapsed+=delta
        // Accumulate small steps against an anchor, rather than treating
        // every high-refresh movement step as stationary.
        if simd_distance(feet,task.observed)>=0.04 {task.stalled=0;task.observed=feet}
        else{task.stalled+=delta}
        guard task.elapsed<12,task.stalled<1.5 else{cancel();return .cancelled}
        pending=task
        let direction=travel/distance
        let forward=SIMD2(sin(camera),cos(camera)),right=SIMD2(cos(camera),-sin(camera))
        return .waiting(SIMD2(simd_dot(direction,right),simd_dot(direction,forward)))
    }
}
