// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import simd
final class Mode {
    struct Rider {var cabinEntered:Bool}
    var ownRiderPlayback:Rider?
    var driving=true,seatPlacedByServer=false,controllingRCVehicle=false,boardingInProgress=true
    struct Selection {var vehicleView=2}
    var gameCamera=Selection()
    var usesInstalledGameplay=true,isPassenger=false
    var currentVehicleID:String?="car",vehicleExitSerial:UInt64=1
    var camera=SIMD3<Float>.zero,heading:Float=0,vehiclePitch:Float=0,vehicleFallbackRoll:Float=0
    var entryOrigin=SIMD3<Float>.zero,nativeVehicleTransform:simd_float4x4?
    var boardingCameraAnchor:NativeBoardingCameraAnchor?
    // ACTUAL_BOARDING_CAMERA_ANCHOR
    // ACTUAL_CAMERA_MODE_GATE
}
var checks=0
func check(_ value:Bool,_ message:String){precondition(value,message);checks+=1}
func near(_ a:SIMD3<Float>,_ b:SIMD3<Float>,_ tolerance:Float=0.00005)->Bool{simd_distance(a,b)<tolerance}
// Reconstruct from the actual render ray, independently of camera angles.
func visibleFocus(_ frame:NativeGameCamera.Frame)->SIMD3<Float> {
    guard let depth=frame.focusDistance else{return frame.target}
    return frame.source+simd_normalize(frame.target-frame.source)*Float(depth)
}
func camera()->NativeGameCamera {
    let c=NativeGameCamera(persistViews:false);c.setInstalledWorldProfile(true)
    c.resetFoot(heading:1.6,pitch:-0.1);return c
}
let mode=Mode()
check(mode.vehicleFollowCameraActive,"Exterior boarding did not start its seeded vehicle framing")
for view in [4,5,6] {
    mode.gameCamera.vehicleView=view
    check(!mode.vehicleFollowCameraActive,"Non-exterior camera entered the cabin before the rider")
}
mode.gameCamera.vehicleView=2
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
    let reset=camera();reset.beginVehicle();let cut=reset.followVehicle(car,delta:0)!
    // The stationary terminal camera must retain the incoming orbit. Warm an
    // independent owner beyond entry before comparing the expired transport.
    baseline.beginVehicle(from:seed)
    for _ in 0..<hz { _=baseline.followVehicle(car,delta:1/Float(hz)) }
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
    for owner in [liveA,liveB] {
        owner.beginVehicle(from:seed)
        for _ in 0..<120 { _=owner.followVehicle(car,delta:1/120) }
    }
    a.lookPixels(x:50,y:-20,driving:true);liveA.lookPixels(x:50,y:-20,driving:true)
    let moved=a.followVehicle(car,delta:1/Float(hz))!,still=b.followVehicle(car,delta:1/Float(hz))!
    let liveMoved=liveA.followVehicle(car,delta:1/Float(hz))!,liveStill=liveB.followVehicle(car,delta:1/Float(hz))!
    check(simd_distance(moved.source,still.source)>0.01,"Entry swallowed current look input")
    check(near(moved.source-still.source,liveMoved.source-liveStill.source),"Entry attenuated live look displacement")
    check(near(visibleFocus(moved)-visibleFocus(still),visibleFocus(liveMoved)-visibleFocus(liveStill)),"Entry delayed live target movement")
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
    baseline.beginVehicle(from:seed)
    for _ in 0..<120 { _=baseline.followVehicle(car,delta:1/120) }
    let before=baseline.followVehicle(car,delta:0)!
    baseline.lookPixels(x:50,y:-20,driving:true)
    let after=baseline.followVehicle(car,delta:0)!
    c.lookPixels(x:50,y:-20,driving:true);c.beginVehicle(from:seed)
    let first=c.followVehicle(car,delta:0)!
    check(near(first.source-seed.source,after.source-before.source),"Mode boundary swallowed the current frame's look")
    check(simd_distance(first.source,seed.source)>0.01,"First-frame look was hidden by entry offset initialization")
}
// Discrete glances are current input too. Their first visible displacement
// must not become part of the baseline offset that entry then cancels.
for angle:Float in [-1.2,0,2.4] {for look in ["left","right","behind"] {
    let c=camera(),normal=camera(),glance=camera()
    c.resetFoot(heading:angle,pitch:-0.15)
    let seed=c.followFoot(subject,delta:0)!
    for owner in [normal,glance] {
        owner.beginVehicle(from:seed)
        for _ in 0..<120 {_=owner.followVehicle(car,delta:1/120)}
    }
    let a=normal.followVehicle(car,delta:0)!,b=glance.followVehicle(car,delta:0,look:look)!
    check(simd_distance(a.source,b.source)>1,"Glance fixture has no visible displacement")
    c.beginVehicle(from:seed)
    let first=c.followVehicle(car,delta:0,look:look)!
    check(near(first.source-seed.source,b.source-a.source),"Mode entry swallowed the first held \(look) glance")
    check(near(visibleFocus(first)-visibleFocus(seed),visibleFocus(b)-visibleFocus(a)),"Mode entry swallowed the current \(look) focus change")
}}
// The original car's side glance moves around the hull without lowering the
// ordinary solved eye to the roof. A level, unobstructed authored hull isolates
// this from the separate final-eye collision/streaming solve.
for hz in [15,30,60,120] {for look in ["left","right"] {
    let c=camera(),normal=camera()
    c.beginVehicle();normal.beginVehicle()
    for _ in 0..<hz {_=c.followVehicle(car,delta:1/Float(hz));_=normal.followVehicle(car,delta:1/Float(hz))}
    let before=normal.followVehicle(car,delta:0)!
    check(before.source.z>car.position.z+car.bounds.maxZ+0.1,"Glance-height fixture does not witness the former roof clamp")
    for _ in 0..<hz {
        let frame=c.followVehicle(car,delta:1/Float(hz),look:look)!
        let ordinary=normal.followVehicle(car,delta:1/Float(hz))!
        check(abs(frame.source.z-ordinary.source.z)<0.00005,"Original car side glance lowered the solved eye")
    }
    let released=c.followVehicle(car,delta:1/Float(hz))!
    check(abs(released.source.z-normal.followVehicle(car,delta:1/Float(hz))!.source.z)<0.00005,"Glance release changed the level car eye height")
}}
// Remaining shares measured in two owned original-PC car transitions.
// Independent source/target phases must not collapse into one native curve.
let originalCarEntryShares:[(time:Double,source:Float,target:Float)] = [
    (0.075,1,0.96194),(0.153,0.9674,0.8479),(0.248,0.8465,0.6345),
    (0.355,0.6322,0.3581),(0.573,0.1603,0.0051),(0.6,0.11698,0),(0.75,0,0)
]
func remainingShare(_ value:SIMD3<Float>,_ live:SIMD3<Float>,_ seed:SIMD3<Float>)->Float {
    let difference=seed-live
    precondition(simd_length_squared(difference)>0.001)
    return simd_dot(value-live,difference)/simd_length_squared(difference)
}
for hz in [15,30,60,120] {
    let c=camera(),terminal=camera();let seed=c.followFoot(subject,delta:0)!
    terminal.beginVehicle(from:seed)
    for _ in 0..<120 { _=terminal.followVehicle(car,delta:1/120) }
    let live=terminal.followVehicle(car,delta:0)!
    c.beginVehicle(from:seed);var current=c.followVehicle(car,delta:0)!,elapsed=0.0
    for observed in originalCarEntryShares {
        while elapsed<observed.time-0.00000001 {
            let step=min(1/Double(hz),observed.time-elapsed)
            current=c.followVehicle(car,delta:Float(step))!;elapsed+=step
        }
        check(abs(remainingShare(current.source,live.source,seed.source)-observed.source)<0.0003,"Source phase differs from original-PC car entry")
        check(abs(remainingShare(visibleFocus(current),visibleFocus(live),visibleFocus(seed))-observed.target)<0.0003,"Target phase differs from original-PC car entry")
        if observed.time==0.6 {check(near(visibleFocus(current),visibleFocus(live)),"Target did not finish its separate600ms transition")}
        if observed.time==0.75 {check(near(current.source,live.source),"Source did not finish its750ms transition")}
    }
}
// A projection point ten metres away is not the subject pivot. Changing only
// its arbitrary depth must leave the visible entry trajectory unchanged.
for pitch:Float in [-1.2,-0.15,0.6] {
    let c=camera(),other=camera();c.resetFoot(heading:0.7,pitch:pitch)
    let seed=c.followFoot(subject,delta:0)!
    check(seed.focusDistance != nil,"Installed foot view lost its physical focus")
    check(near(visibleFocus(seed),subject.position+SIMD3(0,0,1.6)),"Foot focus does not follow the subject")
    check(abs(simd_distance(seed.target,seed.source)-10)<0.0001,"Normal render look depth changed")
    let alternate=NativeGameCamera.Frame(source:seed.source,target:seed.source+(seed.target-seed.source)*3,
        verticalFov:seed.verticalFov,heading:seed.heading,pitch:seed.pitch,hidesPlayer:false,aimSource:seed.aimSource,
        focusDistance:seed.focusDistance)
    c.beginVehicle(from:seed);other.beginVehicle(from:alternate)
    for _ in 0..<90 {
        let a=c.followVehicle(car,delta:1/120)!,b=other.followVehicle(car,delta:1/120)!
        check(near(a.source,b.source) && abs(a.heading-b.heading)<0.00001 && abs(a.pitch-b.pitch)<0.00001,
            "Arbitrary render look depth changed physical entry framing")
    }
}
// Zero streamed coverage still uses the far ray to preserve view precision;
// it must not manufacture a zero-depth focus or a nonfinite transition.
do {
    let c=camera();c.unavailableDistance={_,_,_ in 0}
    let frame=c.followFoot(subject,delta:0)!
    check(frame.focusDistance==nil,"Compressed eye acquired a degenerate physical focus")
    check(simd_distance(frame.target,frame.source)>9.9,"Compression collapsed the render view ray")
    c.beginVehicle(from:frame)
    let entered=c.followVehicle(car,delta:1/60)!
    check(entered.heading.isFinite && entered.pitch.isFinite,"Compressed handoff became nonfinite")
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
// Observed original-PC rule: normal stationary car entry keeps the incoming
// azimuth instead of forcing the view behind the car. An explicit reset and
// unrelated vehicle families retain their existing behind-vehicle behavior.
for angle:Float in [-2.8,-1.2,0,0.8,2.4] {
    for hz in [15,30,60,120] {
        let c=camera();c.resetFoot(heading:angle,pitch:-0.15)
        let seed=c.followFoot(subject,delta:0)!
        c.beginVehicle(from:seed)
        var settled:NativeGameCamera.Frame?
        for _ in 0..<(hz*2) {settled=c.followVehicle(car,delta:1/Float(hz))}
        check(abs(NativeGameCamera.shortestAngle(settled!.heading-angle))<0.002,"Stationary entry forced the view behind the car")
        c.resetVehicle();let reset=c.followVehicle(car,delta:0)!
        check(abs(NativeGameCamera.shortestAngle(reset.heading))<0.002,"Explicit reset retained the entry orbit")
        var bike=car;bike.kind="bike"
        let other=camera();other.beginVehicle(from:seed)
        for _ in 0..<(hz*2) {settled=other.followVehicle(bike,delta:1/Float(hz))}
        check(abs(NativeGameCamera.shortestAngle(settled!.heading))<0.002,"Car entry rule changed the unverified bike behavior")
    }
}
print("PASS vehicle entry camera: \(checks) checks; old first-eye cut \(firstCut)m, mode gate, exact zero-time continuity, 15/30/60/120Hz, live input, collision, streaming, invalid seed and lifecycle. No exact retail-timing claim.")

// Actual renderer binding follows the vehicle, while root motion into its
// cabin cannot drag the outside foot-camera target inside the hull.
for angle:Float in [0,0.7,Float.pi,-1.2] {
    for side:Float in [-1,1] {
        let owner=Mode()
        var start=simd_float4x4(simd_quatf(angle:angle,axis:SIMD3(0,0,1)))
        start.columns.3=SIMD4(2039,-1610,12,1)
        let local=SIMD3<Float>(side*1.8,-0.4,0)
        let world=start*SIMD4(local,1)
        owner.entryOrigin=SIMD3(world.x,world.y,world.z);owner.nativeVehicleTransform=start
        owner.captureBoardingCameraOrigin()
        check(near(owner.boardingCameraFeet,owner.entryOrigin,0.0005),"Accepted door camera anchor changed world position")
        var moved=simd_float4x4(simd_quatf(angle:angle+0.4,axis:SIMD3(0,0,1)))
        moved *= simd_float4x4(simd_quatf(angle:0.1,axis:SIMD3(1,0,0)))
        moved.columns.3=SIMD4(2040,-1608,12.2,1);owner.nativeVehicleTransform=moved
        let expected=moved*SIMD4(local,1)
        check(near(owner.boardingCameraFeet,SIMD3(expected.x,expected.y,expected.z),0.0006),"Boarding camera left the moving/rotating vehicle door")
        owner.currentVehicleID="other"
        check(owner.boardingCameraFeet==owner.entryOrigin,"Different vehicle inherited a door anchor")
        owner.currentVehicleID="car";owner.vehicleExitSerial+=1
        check(owner.boardingCameraFeet==owner.entryOrigin,"Later seat lifetime inherited a door anchor")
        owner.seatPlacedByServer=true;owner.captureBoardingCameraOrigin()
        check(owner.boardingCameraAnchor==nil,"Forced seat placement invented a door approach")
    }
}
func boxRay(_ origin:SIMD3<Double>,_ direction:SIMD3<Double>,_ limit:Double)->Double? {
    let low=SIMD3<Double>(-1.2,-2.2,0),high=SIMD3<Double>(1.2,2.2,2.4)
    var enter=0.0,leave=limit
    for axis in 0..<3 {
        if abs(direction[axis])<1e-10 {
            if origin[axis]<low[axis] || origin[axis]>high[axis] {return nil}
        } else {
            let a=(low[axis]-origin[axis])/direction[axis],b=(high[axis]-origin[axis])/direction[axis]
            enter=max(enter,min(a,b));leave=min(leave,max(a,b))
            if enter>leave{return nil}
        }
    }
    return enter<=limit ? enter:nil
}
let doorOwner=Mode();doorOwner.entryOrigin=SIMD3(1.8,-0.4,0)
doorOwner.nativeVehicleTransform=matrix_identity_float4x4;doorOwner.captureBoardingCameraOrigin()
let stable=camera(),rootFollowing=camera()
for c in [stable,rootFollowing] {c.resetFoot(heading:0,pitch:-0.1);c.trace={boxRay(SIMD3<Double>($0),SIMD3<Double>($1),Double($2)).map(Float.init)}}
let outside=stable.followFoot(.init(position:doorOwner.boardingCameraFeet,planarSpeed:0),delta:0)!
let inside=rootFollowing.followFoot(.init(position:SIMD3(0.5,-0.4,0),planarSpeed:0),delta:0)!
check(simd_distance(outside.source,doorOwner.boardingCameraFeet)>3,"Outside door target collapsed into the authored vehicle hull")
check(simd_distance(inside.source,SIMD3(0.5,-0.4,1.6))<1,"Authored scene did not witness the old root-following camera collapse")
stable.lookPixels(x:50,y:-20,driving:false)
let looked=stable.followFoot(.init(position:doorOwner.boardingCameraFeet,planarSpeed:0),delta:1/60)!
check(simd_distance(looked.source,outside.source)>0.05,"Outside anchor swallowed boarding look input")
for invalid in 0..<3 {
    var value=matrix_identity_float4x4
    switch invalid {case 0:value.columns.0 = .zero;case 1:value.columns.3.x = .nan;default:value.columns.3.w=2}
    check(NativeBoardingCameraAnchor(feet:.zero,vehicle:value,vehicleID:"car",serial:1)==nil,"Invalid transform bound a camera anchor")
}
print("PASS boarding outside-target anchor: moving/rotating car, both sides, identity/lifetime/placement, real camera with authored box-ray obstruction and live look. Total checks=\(checks); actual phone framing acceptance remains separate.")
