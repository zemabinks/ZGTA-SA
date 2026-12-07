// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import simd
final class Mode {
    struct Rider {var cabinEntered:Bool}
    var ownRiderPlayback:Rider?
    var driving=true,seatPlacedByServer=false,controllingRCVehicle=false,boardingInProgress=true
    // ACTUAL_CAMERA_MODE_GATE
}
var checks=0
func check(_ value:Bool,_ message:String){precondition(value,message);checks+=1}
func near(_ a:SIMD3<Float>,_ b:SIMD3<Float>,_ tolerance:Float=0.00005)->Bool{simd_distance(a,b)<tolerance}
func camera()->NativeGameCamera {
    let c=NativeGameCamera(persistViews:false);c.setInstalledWorldProfile(true)
    c.resetFoot(heading:1.6,pitch:-0.1);return c
}
let mode=Mode()
check(!mode.vehicleFollowCameraActive,"Entering driver prematurely selected car camera")
mode.ownRiderPlayback = .init(cabinEntered:true)
check(mode.vehicleFollowCameraActive && mode.boardingInProgress,"Door close delayed cabin framing until input authority changed")
mode.ownRiderPlayback=nil
mode.seatPlacedByServer=true;check(mode.vehicleFollowCameraActive,"Server placement waited for a nonexistent entry")
mode.seatPlacedByServer=false;mode.controllingRCVehicle=true;check(mode.vehicleFollowCameraActive,"Remote-control car selected foot camera")
mode.controllingRCVehicle=false;mode.boardingInProgress=false
check(mode.vehicleFollowCameraActive,"Seated driver retained entry camera")
mode.driving=false;check(!mode.vehicleFollowCameraActive,"On-foot player retained vehicle camera")
let subject=NativeGameCamera.Foot(position:SIMD3(2,-1,0),planarSpeed:0)
let car=NativeGameCamera.Vehicle(position:SIMD3(0,0,1.3),forward:SIMD3(0,1,0),right:SIMD3(1,0,0),
    bounds:.init(maxX:1,minY:-2.2,maxZ:1.2))
var firstCut:Float=0
var quarterSources=[SIMD3<Float>]()
for hz in [15,30,60,120] {
    let c=camera(),baseline=camera()
    let seed=c.followFoot(subject,delta:0)!
    baseline.beginVehicle();let cut=baseline.followVehicle(car,delta:0)!
    firstCut=max(firstCut,simd_distance(cut.source,seed.source))
    c.beginVehicle(from:seed)
    let first=c.followVehicle(car,delta:0)!
    check(near(first.source,seed.source) && near(first.target,seed.target),"First seated frame cut away from last boarding view")
    check(abs(first.verticalFov-seed.verticalFov)<0.0001,"Entry FOV snapped")
    let repeated=c.followVehicle(car,delta:0)!
    check(near(first.source,repeated.source),"Repeated zero-time draw advanced pullback")
    var end=first
    for i in 1...hz {
        end=c.followVehicle(car,delta:1/Float(hz))!
        let normal=baseline.followVehicle(car,delta:1/Float(hz))!
        check([end.source.x,end.source.y,end.source.z,end.heading,end.pitch,end.verticalFov].allSatisfy(\.isFinite),"Nonfinite entry view")
        if i==hz/3 {quarterSources.append(end.source)}
        if i>=Int(ceil(Double(hz)*0.81)) {
            check(near(end.source,normal.source) && near(end.target,normal.target),"Expired entry view changed normal camera")
        }
    }
    // A real input changes both cameras by the same live displacement. The
    // fading initial difference must not swallow a new mouse/controller delta.
    let a=camera(),b=camera(),liveA=camera(),liveB=camera()
    for owner in [a,b] {owner.beginVehicle(from:seed);_=owner.followVehicle(car,delta:0)}
    for owner in [liveA,liveB] {owner.beginVehicle();_=owner.followVehicle(car,delta:0)}
    a.lookPixels(x:50,y:-20,driving:true);liveA.lookPixels(x:50,y:-20,driving:true)
    let moved=a.followVehicle(car,delta:1/Float(hz))!,still=b.followVehicle(car,delta:1/Float(hz))!
    let liveMoved=liveA.followVehicle(car,delta:1/Float(hz))!,liveStill=liveB.followVehicle(car,delta:1/Float(hz))!
    check(simd_distance(moved.source,still.source)>0.01,"Entry swallowed current look input")
    check(near(moved.source-still.source,liveMoved.source-liveStill.source),"Entry attenuated live look displacement")
    check(near(moved.target-still.target,liveMoved.target-liveStill.target),"Entry delayed live target movement")
    // A new teleport/session reset has no optional seed and cannot inherit an
    // old player's pending camera offset.
    a.beginVehicle();liveA.beginVehicle()
    check(near(a.followVehicle(car,delta:0)!.source,liveA.followVehicle(car,delta:0)!.source),"New vehicle retained old entry view")
}
check(firstCut>2,"Fixture failed to witness old immediate entry cut")
// Current input may arrive after the rider enters the cabin but before the
// first display update changes camera modes. Preserve and display that delta.
do {
    let c=camera(),baseline=camera()
    let seed=c.followFoot(subject,delta:0)!
    baseline.beginVehicle();let before=baseline.followVehicle(car,delta:0)!
    baseline.lookPixels(x:50,y:-20,driving:true)
    let after=baseline.followVehicle(car,delta:0)!
    c.lookPixels(x:50,y:-20,driving:true);c.beginVehicle(from:seed)
    let first=c.followVehicle(car,delta:0)!
    check(near(first.source-seed.source,after.source-before.source),"Mode boundary swallowed the current frame's look")
    check(simd_distance(first.source,seed.source)>0.01,"First-frame look was hidden by entry offset initialization")
}
// Use common absolute sample times, not integer-frame approximations.
var checkpoints=[[SIMD3<Float>]]()
for hz in [15,30,60,120] {
    let c=camera();let seed=c.followFoot(subject,delta:0)!
    c.beginVehicle(from:seed);_=c.followVehicle(car,delta:0)
    var elapsed=0.0,rows=[SIMD3<Float>]()
    for target in [0.2,0.4,0.6,0.8] {
        var frame:NativeGameCamera.Frame?
        while elapsed<target-0.0000001 {
            let step=min(1/Double(hz),target-elapsed)
            frame=c.followVehicle(car,delta:Float(step));elapsed+=step
        }
        rows.append(frame!.source)
    }
    checkpoints.append(rows)
}
for row in checkpoints.dropFirst() {
    for (a,b) in zip(row,checkpoints[0]) {check(near(a,b,0.002),"Pullback duration depended on frame rate")}
}
// New walls and missing streamed cells must constrain the interpolated eye,
// including its very first frame; safe endpoints alone are insufficient.
for streaming in [false,true] {
    let c=camera();let seed=c.followFoot(subject,delta:0)!
    if streaming {c.unavailableDistance={_,_,_ in 0.8}} else {c.trace={_,_,_ in 0.8}}
    var observed:NativeGameCamera.VehicleObservation?
    c.onVehicleObservation={observed=$0};c.beginVehicle(from:seed)
    let frame=c.followVehicle(car,delta:0)!
    let around=SIMD3<Float>(observed!.around[0],observed!.around[1],observed!.around[2])
    check(simd_distance(frame.source,around)<=0.5001,"Entry crossed new collision/streaming boundary")
}
for invalid in [Float.nan,0,180] {
    let c=camera(),normal=camera();let bad=NativeGameCamera.Frame(source:SIMD3(4,5,6),target:.zero,
        verticalFov:invalid,heading:0,pitch:0,hidesPlayer:false,aimSource:nil)
    c.beginVehicle(from:bad);normal.beginVehicle()
    check(near(c.followVehicle(car,delta:0)!.source,normal.followVehicle(car,delta:0)!.source),"Invalid seed reached entry renderer")
}
print("PASS vehicle entry camera: \(checks) checks; old first-eye cut \(firstCut)m, mode gate, exact zero-time continuity, 15/30/60/120Hz, live input, collision, streaming, invalid seed and lifecycle. No exact retail-timing claim.")
