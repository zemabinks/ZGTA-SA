// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import simd
var checks=0
func require(_ value:Bool,_ reason:String){checks+=1;precondition(value,reason)}
func near(_ a:SIMD3<Float>,_ b:SIMD3<Float>,_ tolerance:Float=0.0001)->Bool{simd_distance(a,b)<tolerance}
func camera()->NativeGameCamera {
    let c=NativeGameCamera(persistViews:false);c.setInstalledWorldProfile(true);return c
}
let feet=SIMD3<Float>(1710,-2495,12.57)
let foot=NativeGameCamera.Foot(position:feet,planarSpeed:0)
var cuts:[Float]=[]
for kind in ["car","bike","boat","plane","heli"] {for hz in [15,30,60,120,144] {
    let c=camera(),raw=camera()
    let vehicle=NativeGameCamera.Vehicle(kind:kind,position:feet+SIMD3(2,0,1.1),forward:SIMD3(0,1,0),right:SIMD3(1,0,0),up:SIMD3(0,0,1),
        bounds:.init(maxX:1,minY:-2.2,maxZ:1.6))
    let seed=c.followVehicle(vehicle,delta:0)!
    let direction=c.resumeFoot(from:seed,fallbackHeading:0,fallbackPitch:0,transition:true,bike:kind=="bike")
    raw.resetFoot(heading:direction.x,pitch:direction.y)
    let old=raw.followFoot(foot,delta:0)!
    cuts.append(simd_distance(seed.source,old.source))
    let first=c.followFoot(foot,delta:0)!
    require(near(first.source,seed.source) && near(first.target,seed.target),"First foot frame discarded rendered vehicle view: \(kind)")
    require(abs(first.verticalFov-seed.verticalFov)<0.0001,"Exit FOV cut")
    let paused=c.followFoot(foot,delta:0)!
    require(near(paused.source,first.source),"Zero elapsed time advanced exit")
    let duration:Float=kind=="bike" ? 0.8:1.35
    var previous=first,largest:Float=0
    for _ in 0..<hz*2 {
        let frame=c.followFoot(foot,delta:1/Float(hz))!
        largest=max(largest,simd_distance(frame.source,previous.source));previous=frame
        require([frame.source.x,frame.source.y,frame.source.z,frame.heading,frame.pitch,frame.verticalFov].allSatisfy(\.isFinite),"Invalid transition")
    }
    let settled=c.followFoot(foot,delta:0)!,ordinary=raw.followFoot(foot,delta:2)!
    require(near(settled.source,ordinary.source) && near(settled.target,ordinary.target),"Exit retained an expired offset after \(duration)s")
    require(largest<max(0.5,cuts.last!*0.35),"Exit still moved the whole camera in one frame")
}}
require(cuts.max()!>2,"Negative witness did not reproduce old positional cut")
let vehicle=NativeGameCamera.Vehicle(position:feet+SIMD3(2,0,1.1),forward:SIMD3(0,1,0),right:SIMD3(1,0,0),bounds:.init(maxX:1,minY:-2.2,maxZ:1.6))
// After the independently measured 600ms target phase, the visible ray must
// face the foot subject, even while the 1350ms eye phase is still running.
for hz in [15,30,60,120,144] {
    let c=camera(),raw=camera(),start=c.followVehicle(vehicle,delta:0)!
    let direction=c.resumeFoot(from:start,fallbackHeading:0,fallbackPitch:0,transition:true)
    raw.resetFoot(heading:direction.x,pitch:direction.y)
    let normal=raw.followFoot(foot,delta:0)!
    _=c.followFoot(foot,delta:0)
    var elapsed=0.0,frame=normal
    while elapsed<0.6-0.00000001 {
        let step=min(1/Double(hz),0.6-elapsed)
        frame=c.followFoot(foot,delta:Float(step))!;elapsed+=step
    }
    let visible=simd_normalize(frame.target-frame.source)
    let subjectRay=simd_normalize(feet+SIMD3(0,0,1.6)-frame.source)
    require(simd_dot(visible,subjectRay)>0.999999,"Exit blended an arbitrary far look point instead of the subject focus")
    require(simd_distance(frame.source,normal.source)>0.5,"Fixture did not separate the target and eye phase endpoints")
}
// Handoffs can happen during another handoff. Its declared focus depth must
// survive rather than adopting the previous mode's arbitrary render depth.
do {
    let a=camera(),b=camera();let start=a.followVehicle(vehicle,delta:0)!
    var physical=start;physical.focusDistance=Double(simd_distance(start.source,start.target))
    let far=NativeGameCamera.Frame(source:start.source,target:start.source+(start.target-start.source)*4,
        verticalFov:start.verticalFov,heading:start.heading,pitch:start.pitch,hidesPlayer:false,aimSource:nil,
        focusDistance:physical.focusDistance)
    _=a.resumeFoot(from:physical,fallbackHeading:0,fallbackPitch:0,transition:true)
    _=b.resumeFoot(from:far,fallbackHeading:0,fallbackPitch:0,transition:true)
    for _ in 0..<120 {
        let x=a.followFoot(foot,delta:1/120)!,y=b.followFoot(foot,delta:1/120)!
        require(near(x.source,y.source) && abs(x.heading-y.heading)<0.00001 && abs(x.pitch-y.pitch)<0.00001,
            "Prior mode's render look depth changed the visible exit")
    }
}
func seed(_ c:NativeGameCamera)->NativeGameCamera.Frame {
    let frame=c.followVehicle(vehicle,delta:0)!
    _=c.resumeFoot(from:frame,fallbackHeading:0,fallbackPitch:0,transition:true)
    return frame
}
// Sample the same elapsed instant across display rates. A phase advanced
// after rendering would silently lag by one whole display tick.
var cadence:[NativeGameCamera.Frame]=[]
for hz in [15,30,60,120,144] {
    let c=camera();_=seed(c);_=c.followFoot(foot,delta:0)
    var frame=c.followFoot(foot,delta:0)!
    for _ in 0..<(hz*2/3) {frame=c.followFoot(foot,delta:1/Float(hz))!}
    cadence.append(frame)
}
for frame in cadence {
    require(near(frame.source,cadence[0].source,0.001),"Exit eye phase depends on display rate")
    require(near(frame.target,cadence[0].target,0.001),"Exit target phase depends on display rate")
    require(abs(frame.verticalFov-cadence[0].verticalFov)<0.0001,"Exit FOV phase depends on display rate")
}
// Manual input on the FIRST foot draw remains live, rather than becoming part
// of an initial difference which the transition then cancels.
for source in ["touch","analog","mouse"] {
    let c=camera(),neutral=camera();let start=seed(c);_=seed(neutral)
    if source=="touch" {c.lookTouch(x:30,y:9)}
    else if source=="analog" {c.lookAnalog(x:0.5,y:0.15,delta:1/30)}
    else {c.lookPixels(x:50,y:15)}
    let frame=c.followFoot(foot,delta:0)!,still=neutral.followFoot(foot,delta:0)!
    require(simd_distance(frame.source,still.source)>0.01,"First \(source) input swallowed by exit seed")
    require(abs(NativeGameCamera.shortestAngle(frame.heading-start.heading))>0.001,"First \(source) look did not change display direction")
}
// Actual movement continues during the handoff; the transition only transports
// the view difference, not a recorded pose which can pin the player or camera.
do {
    let a=camera(),b=camera();_=seed(a);_=seed(b)
    _=a.followFoot(foot,delta:0);_=b.followFoot(foot,delta:0)
    let offset=SIMD3<Float>(0.25,0.12,0)
    let moved=a.followFoot(.init(position:feet+offset,planarSpeed:2),delta:0)!,still=b.followFoot(foot,delta:0)!
    require(near(moved.source-still.source,offset,0.0005),"Foot translation froze during exit")
}
// A momentary glance must release back to the same point in the ongoing exit.
// Compare the visible frame against a second camera with the same input clock.
for hz in [15,30,60,120,144] {
    let glanced=camera(), ordinary=camera()
    _=seed(glanced);_=seed(ordinary)
    let dt=1/Float(hz)
    for tick in 0..<(hz*2) {
        let held=tick<hz/5 || (tick>=hz/2 && tick<hz*3/4)
        let baseline=ordinary.followFoot(foot,delta:dt)!
        let shown=glanced.followFoot(foot,delta:dt,look:held ? "behind":nil)!
        if held {
            require(simd_distance(shown.source,baseline.source)>1,"Held glance did not change the view")
        } else {
            require(near(shown.source,baseline.source) && near(shown.target,baseline.target),
                "Releasing look-behind discarded the remaining exit transition")
        }
        require(abs(NativeGameCamera.shortestAngle(glanced.radarHeading-ordinary.radarHeading))<0.0001,
            "Glance changed the underlying exit camera heading")
    }
}
// Every new lifecycle drops the old vehicle seed. A valid wall/streaming query
// may shorten the intended eye immediately; continuity cannot bypass collision.
for boundary in ["reset","vehicle","scope","lookBehind"] {
    let c=camera(),reference=camera();_=seed(c)
    if boundary=="reset" {
        c.resetFoot(heading:1,pitch:-0.2);reference.resetFoot(heading:1,pitch:-0.2)
        require(near(c.followFoot(foot,delta:0)!.source,reference.followFoot(foot,delta:0)!.source),"Teleport reused exit history")
    } else if boundary=="vehicle" {
        c.beginVehicle();reference.beginVehicle()
        require(near(c.followVehicle(vehicle,delta:0)!.source,reference.followVehicle(vehicle,delta:0)!.source),"Re-entry reused exit history")
    } else if boundary=="scope" {
        let frame=c.followFoot(.init(position:feet,weapon:34,aiming:true,sight:"scope",planarSpeed:0),delta:0)!
        require(frame.hidesPlayer,"Exit transition delayed scope authority")
    } else {
        let frame=c.followFoot(foot,delta:0,look:"behind")!
        require(frame.source.x.isFinite,"Reverse look lost camera authority")
    }
}
do {
    let c=camera();_=seed(c)
    c.volumeTrace={_,_,_,_ in 0.2}
    let actual=c.followFoot(foot,delta:0)!
    require(simd_distance(actual.source,feet+SIMD3(0,0,1.6))<0.201,"Mode handoff bypassed volume collision")
    c.volumeTrace=nil;c.trace={_,_,_ in 0.4}
    let wall=c.followFoot(foot,delta:0)!
    require(simd_distance(wall.source,feet+SIMD3(0,0,1.6))<0.151,"Mode handoff bypassed centre-ray world collision")
    c.trace=nil;c.unavailableDistance={_,_,_ in 0.1}
    let unavailable=c.followFoot(foot,delta:0)!
    require(simd_distance(unavailable.source,feet+SIMD3(0,0,1.6))<0.101,"Mode handoff crossed streamed coverage")
}
print("PASS native camera exit: \(checks) checks; actual camera with authored geometry, 15–144Hz; largest former cut \(cuts.max()!)m; rendered/device/retail acceptance separate")


// Automatic helicopter chase elevation is not the player's foot look choice.
// Exercise the real camera across a complete authored ascent/descent at each
// display rate, including the rendered seed and a seat-release-style reset.
for hz in [15,30,60,120,144] {for remembered:Float in [-0.15,-0.5,0.2] {
    let c=camera();c.resetFoot(heading:0,pitch:remembered);c.beginVehicle()
    var last:NativeGameCamera.Frame?
    for tick in 0...hz*55 {
        let t=Double(tick)/Double(hz)
        let z=t<4 ? 13.65+9*t:t<44 ? max(13.65,49.65-(t-4)*0.9):13.65
        last=c.followVehicle(.init(kind:"heli",position:SIMD3(1716,-2495,Float(z)),forward:SIMD3(0,1,0),right:SIMD3(1,0,0),up:SIMD3(0,0,1),
            moveSpeed:SIMD3(0,0,Float(t<4 ? 9.0/50:t<44 ? -0.9/50:0)),wheels:0,bounds:.init(maxX:1,minY:-3,maxZ:1.6)),delta:1/Float(hz))
    }
    let frame=last!
    require(frame.pitch < -1,"Descent witness no longer exercises steep automatic framing")
    require(frame.preferredFootPitch==remembered,"Automatic vertical follow rewrote the foot look preference")
    // Legacy seat release clears the camera before consuming the prior draw.
    c.resetFoot(heading:2,pitch:0.4)
    let resumed=c.resumeFoot(from:frame,fallbackHeading:0,fallbackPitch:0.4,transition:true)
    require(abs(resumed.y-remembered)<0.00001,"Normal helicopter exit inherited automatic downward pitch")
    let initial=c.followFoot(foot,delta:0)!
    require(near(initial.source,frame.source) && near(initial.target,frame.target),"Pitch correction cut the first rendered exit view")
    for _ in 0..<hz*2 {_=c.followFoot(foot,delta:1/Float(hz))}
    require(abs(c.followFoot(foot,delta:0)!.pitch-remembered)<0.0001,"Foot look remained at the descent angle after transition")
    _=c.resumeFoot(from:frame,fallbackHeading:0,fallbackPitch:0,transition:false)
    require(abs(c.pitch-frame.pitch)<0.0001,"Emergency/script reset unexpectedly used normal-exit metadata")
}}
do {
    let c=camera();c.resetFoot(heading:0,pitch:-0.15);c.beginVehicle()
    let heli=NativeGameCamera.Vehicle(kind:"heli",position:feet+SIMD3(0,0,20),forward:SIMD3(0,1,0),right:SIMD3(1,0,0),up:SIMD3(0,0,1),wheels:0,bounds:.init(maxX:1,minY:-3,maxZ:1.6),eye:SIMD3(0,0,1.2))
    _=c.followVehicle(heli,delta:0)
    c.lookPixels(x:0,y:18,driving:true)
    let chosen=c.followVehicle(heli,delta:1/60)!
    require(chosen.preferredFootPitch != nil && abs(chosen.preferredFootPitch!+0.15)>0.001,"Explicit vertical look was discarded")
    let wanted=chosen.preferredFootPitch!
    c.shake(at:heli.position,strength:1,nowMilliseconds:0)
    let shaken=c.followVehicle(heli,delta:1/60,nowMilliseconds:1,random:{0.9})!
    require(shaken.preferredFootPitch==wanted,"Final camera shake replaced logical exit pitch")
    for _ in 0..<240 {_=c.followVehicle(heli,delta:1/60)}
    let settled=c.followVehicle(heli,delta:0)!
    require(settled.preferredFootPitch==wanted,"Automatic camera updates replaced the manual preference")
    _=c.resumeFoot(from:settled,fallbackHeading:0,fallbackPitch:0,transition:true)
    require(abs(c.pitch-wanted)<0.0001,"Normal exit erased explicit helicopter look")
    c.resetFoot(heading:0,pitch:0.25);c.beginVehicle()
    require(c.followVehicle(heli,delta:0)!.preferredFootPitch==0.25,"Another vehicle lifetime inherited stale look metadata")
    var invalid=chosen;invalid.preferredFootPitch = .nan
    _=c.resumeFoot(from:invalid,fallbackHeading:0,fallbackPitch:0,transition:true)
    require(c.pitch.isFinite && abs(c.pitch-invalid.pitch)<0.0001,"Invalid optional preference poisoned the existing view")
    c.beginVehicle();c.setVehicleView(4)
    require(c.followVehicle(heli,delta:0)!.preferredFootPitch==nil,"Cockpit camera was silently assigned chase-only exit metadata")
    c.setVehicleView(1);c.beginVehicle()
    require(c.followVehicle(vehicle,delta:0)!.preferredFootPitch==nil,"Helicopter metadata leaked into an ordinary car")
}
print("PASS helicopter normal-exit pitch ownership and existing camera gates: \(checks) checks; authored geometry, no retail/hardware parity claim")
