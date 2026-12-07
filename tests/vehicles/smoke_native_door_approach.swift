// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import simd
var checks=0
func check(_ value:Bool,_ message:String){
    checks+=1;if !value{fputs("FAIL door approach: \(message)\n",stderr);exit(1)}
}
let destination=SIMD3<Float>(3,4,0)
// The external mover here is an explicit linear unit-input speed boundary. Verify the
// task's camera-relative intent, timing and cancellation, not Rapier or clips.
for rate in [15,30,60,120,144] {
    for angle:Float in [0,0.7,Float.pi,-Float.pi/2] {
        var task=NativeVehicleDoorApproach(),feet=SIMD3<Float>.zero,arrived=false
        task.begin(vehicle:"owned-target",seat:1,passengerOnly:true,feet:feet)
        for _ in 0..<(rate*10) {
            let before=feet
            switch task.step(delta:1/Double(rate),feet:feet,target:.init(feet:destination,side:-1),camera:angle,allowed:true,interrupted:false) {
            case .waiting(let input):
                let world=SIMD2(sin(angle),cos(angle))*input.y+SIMD2(cos(angle),-sin(angle))*input.x
                let wanted=simd_normalize(SIMD2(destination.x-feet.x,destination.y-feet.y))
                check(simd_distance(simd_normalize(world),wanted)<0.00001,"Approach used actor heading or reversed the camera axes")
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
        if case .cancelled=task.step(delta:1/Double(rate),feet:.zero,target:.init(feet:destination,side:-1),camera:0,allowed:true,interrupted:false){cancelled=true;break}
    }
    check(cancelled && task.pending==nil,"Blocked motor led to a seat request or endless walking")
}
for reason in 0..<8 {
    var task=NativeVehicleDoorApproach()
    task.begin(vehicle:"changing",seat:0,passengerOnly:false,feet:.zero)
    let delta=reason==0 ? Double.nan:reason==1 ? -0.1:0.02
    let target:SIMD3<Float>?=reason==2 ? nil:reason==3 ? SIMD3(.nan,0,0):reason==4 ? SIMD3(0,0,10):reason==5 ? SIMD3(20,0,0):destination
    if case .cancelled=task.step(delta:delta,feet:.zero,target:target.map{.init(feet:$0,side:-1)},camera:0,allowed:reason != 6,interrupted:reason==7){}else{preconditionFailure("Invalid task survived case \(reason)")}
    check(task.pending==nil,"Cancelled approach retained a target")
}
var paused=NativeVehicleDoorApproach()
paused.begin(vehicle:"paused",seat:0,passengerOnly:false,feet:.zero)
for _ in 0..<1000 {_=paused.step(delta:0,feet:.zero,target:.init(feet:destination,side:-1),camera:0,allowed:true,interrupted:false)}
check(paused.pending?.elapsed==0 && paused.pending?.stalled==0,"Zero-time presentation consumed the walking deadline")
paused.cancel();check(paused.pending==nil,"Explicit cancel kept a target")
let low=SIMD2<Float>(-1,-2.5),high=SIMD2<Float>(1,2.5)
var routed=0,blockedDirect=0
for side in [-1,1] {
    let door=SIMD2<Float>(Float(side)*1.5,0.3)
    for start in [SIMD2<Float>(0,2.86),SIMD2(0,-2.86),SIMD2(-Float(side)*1.36,0.3),SIMD2(Float(side)*3,0.3),SIMD2(0,5.5)] {
        if (1..<100).contains(where:{let p=start+(door-start)*(Float($0)/100);return abs(p.x)<1.35 && abs(p.y)<2.85}) {blockedDirect+=1}
        for rate in [15,30,60,120] {
            var task=NativeVehicleDoorApproach(),point=start,arrived=false
            task.begin(vehicle:"original-bounds-route",seat:0,passengerOnly:false,feet:SIMD3(point.x,point.y,0),side:side)
            for _ in 0..<(rate*12) {
                let stage=NativeVehicleDoorRoute.staging(door:door,side:side,minimum:low,maximum:high)
                guard let next=NativeVehicleDoorRoute.waypoint(from:point,to:stage,minimum:low,maximum:high) else{preconditionFailure("No route around finite vehicle bounds")}
                let target=NativeVehicleDoorApproach.Door(feet:SIMD3(door.x,door.y,0),side:side,
                    staging:SIMD3(stage.x,stage.y,0),waypoint:SIMD3(next.x,next.y,0))
                switch task.step(delta:1/Double(rate),feet:SIMD3(point.x,point.y,0),target:target,camera:0,allowed:true,interrupted:false) {
                case .waiting(let input):
                    // This is an explicit constant-speed movement boundary.
                    // Reject routes that would require the capsule to enter
                    // the vehicle, rather than pretending collision succeeded.
                    point+=input*(1.2/Float(rate))
                    check(!(abs(point.x)<1.35 && abs(point.y)<2.85),"Route cut through the capsule-expanded vehicle hull")
                case .arrived:
                    check(simd_distance(point,door)<=0.16,"Staging corner was mistaken for a reached door")
                    arrived=true
                case .cancelled:preconditionFailure("Valid bounded route stalled at \(rate) Hz, \(point)")
                }
                if arrived{break}
            }
            check(arrived,"Original-bounds route never reached its door")
            routed+=1
        }
    }
}
check(blockedDirect>=6,"Bumper cases did not witness the old obstructed direct path")
print("PASS vehicle-bound navigation: \(routed) routes and \(blockedDirect) old blocked-path witnesses; authored bounds/movement boundary, actual original vehicle acceptance is separate")
print("PASS pre-seat walking task: \(checks) assertions at 15/30/60/120/144 Hz; no motor, asset, network or rendered parity claim")

// Compile the actual controller expression, then feed its result and the real
// approach intent through NativeFootLocomotion. The former forced-walk binding
// caps this at1 and fails the far-target assertions below.
private final class PaceReceiver {
    var walkHeld=false
    var originalCoughing=false
}
private struct PaceKeyboard {var walk:Bool;var sprint:Bool}
private func controllerPace(approaching:Bool,walk:Bool=false,sprint:Bool=false,
                            active:Bool=true,coughing:Bool=false)->(walking:Bool,sprinting:Bool) {
    let receiver=PaceReceiver();receiver.originalCoughing=coughing
    let renderer:PaceReceiver?=receiver
    let acceptsInput=active
    let currentVehicle:String?=nil
    let approachingDoor=approaching
    let keyboard=PaceKeyboard(walk:walk,sprint:sprint)
    let touchRun=false,gamepadRunning=false
    // ACTUAL_APPROACH_PACE_BINDING
    return (receiver.walkHeld,running)
}
for rate in [15,30,60,120,144] {
    // Independent PC target-point blend observations: far run, blend1 at0.5m,
    // blend0.4 at0.2m. Native acceleration remains separately qualified.
    for (distance,expected) in [(0.2,0.4),(0.5,1.0),(1.0,2.0),(3.0,2.0)] as [(Float,Double)] {
        var task=NativeVehicleDoorApproach()
        let motion=NativeFootLocomotion()
        task.begin(vehicle:"pace-witness",seat:0,passengerOnly:false,feet:.zero)
        var last:NativeFootLocomotion.Frame?
        for _ in 0..<rate {
            guard case .waiting(let stick)=task.step(delta:1/Double(rate),feet:.zero,
                target:.init(feet:SIMD3(distance,0,0),side:-1),camera:0,allowed:true,interrupted:false)
                else{preconditionFailure("Valid stationary pace witness cancelled")}
            var input=NativeFootLocomotion.Input()
            input.stick=SIMD2<Double>(stick)
            input.walking=controllerPace(approaching:true).walking
            last=motion.update(delta:1/Double(rate),input:input)
        }
        check(abs(last!.ratio-expected)<0.00002,"Task/controller/locomotion pace differs at \(rate)Hz, \(distance)m: \(last!.ratio)")
    }
}
check(controllerPace(approaching:false,walk:true).walking,"Manual walk input changed")
check(!controllerPace(approaching:true,walk:true).walking,"A manual modifier overrode task-owned approach pace")
check(controllerPace(approaching:true,sprint:true).sprinting,"Approach swallowed the player's held sprint")
check(!controllerPace(approaching:true).sprinting,"Approach generated automatic sprint input")
check(!controllerPace(approaching:true,sprint:true,active:false).sprinting,"Blocked input generated sprint")
check(!controllerPace(approaching:true,sprint:true,coughing:true).sprinting,"Coughing failed to suppress sprint")
print("PASS literal controller pace and real locomotion owner, including near-door deceleration; total \(checks) checks. No Rapier/GPU/retail timing claim")
