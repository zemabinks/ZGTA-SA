// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import simd
var checks=0
func check(_ value:Bool,_ message:String){precondition(value,message);checks+=1}
let destination=SIMD3<Float>(3,4,0)
// The external mover here is an explicit constant-speed boundary. Verify the
// task's camera-relative intent, timing and cancellation, not Rapier or clips.
for rate in [15,30,60,120,144] {
    for angle:Float in [0,0.7,Float.pi,-Float.pi/2] {
        var task=NativeVehicleDoorApproach(),feet=SIMD3<Float>.zero,arrived=false
        task.begin(vehicle:"owned-target",seat:1,passengerOnly:true,feet:feet)
        for _ in 0..<(rate*10) {
            let before=feet
            switch task.step(delta:1/Double(rate),feet:feet,target:destination,camera:angle,allowed:true,interrupted:false) {
            case .waiting(let input):
                let world=SIMD2(sin(angle),cos(angle))*input.y+SIMD2(cos(angle),-sin(angle))*input.x
                let wanted=simd_normalize(SIMD2(destination.x-feet.x,destination.y-feet.y))
                check(simd_distance(world,wanted)<0.00001,"Approach used actor heading or reversed the camera axes")
                check(simd_distance(before,feet)==0,"The task teleported the character")
                feet+=SIMD3(world.x,world.y,0)*(1.6/Float(rate))
            case .arrived(let done):
                check(done.vehicle=="owned-target" && done.seat==1 && done.passengerOnly,"Walking changed the requested seat identity")
                check(simd_distance(feet,destination)<=0.16,"Boarding requested before reaching the door")
                arrived=true
            case .cancelled:preconditionFailure("Valid walking task expired at \(rate) Hz")
            }
            if arrived{break}
        }
        check(arrived && task.pending==nil,"Completed task retained ownership")
    }
}
for rate in [15,30,60,120,144] {
    var task=NativeVehicleDoorApproach(),cancelled=false
    task.begin(vehicle:"blocked",seat:0,passengerOnly:false,feet:.zero)
    for _ in 0..<(rate*2) {
        if case .cancelled=task.step(delta:1/Double(rate),feet:.zero,target:destination,camera:0,allowed:true,interrupted:false){cancelled=true;break}
    }
    check(cancelled && task.pending==nil,"Blocked motor led to a seat request or endless walking")
}
for reason in 0..<8 {
    var task=NativeVehicleDoorApproach()
    task.begin(vehicle:"changing",seat:0,passengerOnly:false,feet:.zero)
    let delta=reason==0 ? Double.nan:reason==1 ? -0.1:0.02
    let target:SIMD3<Float>?=reason==2 ? nil:reason==3 ? SIMD3(.nan,0,0):reason==4 ? SIMD3(0,0,10):reason==5 ? SIMD3(20,0,0):destination
    if case .cancelled=task.step(delta:delta,feet:.zero,target:target,camera:0,allowed:reason != 6,interrupted:reason==7){}else{preconditionFailure("Invalid task survived case \(reason)")}
    check(task.pending==nil,"Cancelled approach retained a target")
}
var paused=NativeVehicleDoorApproach()
paused.begin(vehicle:"paused",seat:0,passengerOnly:false,feet:.zero)
for _ in 0..<1000 {_=paused.step(delta:0,feet:.zero,target:destination,camera:0,allowed:true,interrupted:false)}
check(paused.pending?.elapsed==0 && paused.pending?.stalled==0,"Zero-time presentation consumed the walking deadline")
paused.cancel();check(paused.pending==nil,"Explicit cancel kept a target")
print("PASS pre-seat walking task: \(checks) assertions at 15/30/60/120/144 Hz; no motor, asset, network or rendered parity claim")
