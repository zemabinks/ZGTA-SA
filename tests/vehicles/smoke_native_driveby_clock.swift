// SPDX-License-Identifier: AGPL-3.0-only
var checks=0
func check(_ value:Bool,_ message:String){checks+=1;precondition(value,message)}
let left="drivebys/gang_drivebylhs",right="drivebys/gang_drivebyrhs"
for path in NativeDriveByResources.requiredClips {check(duration(path).map{$0>NativeDriveByAnimation.loopEnd} ?? false,"Required original drive-by clip is unavailable")}
for hz in [15,30,50,60,120] {
    let dt=1/Double(hz),owner=NativeDriveByAnimation(duration:duration)
    var time=0.0,delivered=0
    func step(clip:String=left,identity:String="1:2:28",active:Bool=true,allowed:Bool=true,aiming:Bool=true,firing:Bool=false,ready:Bool=true)->NativeDriveByAnimation.Frame {
        owner.update(at:time,presentationActive:active,identity:identity,clip:clip,allowed:allowed,aiming:aiming,firing:firing,ready:ready,emitShot:{delivered+=1;return true})
    }
    _ = step()
    var pose=NativeDriveByAnimation.Frame()
    for _ in 0..<hz {time+=dt;pose=step()}
    check(pose.samples.last?.time==NativeDriveByAnimation.loopStart,"Aimed association did not freeze at the original aim time")
    check(delivered==0,"Aiming manufactured a shot")
    for _ in 0..<hz {time+=dt;_ = step(firing:true)}
    check(delivered==6,"Original held drive-by loop cadence changed with frame rate")
    let before=delivered
    for _ in 0..<hz/5 {time+=dt;_ = step(clip:right,firing:true)}
    check(delivered==before,"Direction replacement fired before its association was blended")
    for _ in 0..<hz {time+=dt;_ = step(aiming:false,firing:true)}
    check(delivered==before && step(aiming:false).samples.isEmpty,"Ending the aim task retained a shot or pose")
    time+=dt;_ = step(identity:"replacement",firing:true)
    check(delivered==before,"Replacement seat inherited a previous shot marker")
    time+=0.2;_ = step(identity:"replacement",firing:true)
    time+=0.2;_ = step(identity:"replacement",active:false,firing:true)
    time+=40;_ = step(identity:"replacement",active:false,firing:true)
    time+=dt;_ = step(identity:"replacement",firing:true)
    check(delivered==before,"Suspension replayed missed weapon time")
    let duplicate=step(identity:"replacement",firing:true)
    check(duplicate.shots==0 && delivered==before,"A second renderer pass repeated a marker")
    time+=dt;check(step(allowed:false,firing:true).samples.isEmpty,"A forbidden/dead/cuffed owner retained its association")
}
let quota=NativeDriveByAnimation(duration:duration)
var accepted=0
func limited(_ now:Double)->NativeDriveByAnimation.Frame {
    quota.update(at:now,presentationActive:true,identity:"quota",clip:left,allowed:true,aiming:true,firing:true,ready:true,emitShot:{guard accepted<1 else{return false};accepted+=1;return true})
}
_ = limited(0)
let batch=limited(0.5)
check(accepted==1 && batch.shots==1,"One remaining round became multiple accepted shots in a slow frame")
let lastRound=NativeDriveByAnimation(duration:duration)
func round(_ now:Double,_ ready:Bool)->NativeDriveByAnimation.Frame {
    lastRound.update(at:now,presentationActive:true,identity:"last-round",clip:left,allowed:true,aiming:true,firing:ready,ready:ready,emitShot:{true})
}
_ = round(0,true);let fired=round(0.31,true)
check(fired.shots==1,"Last-round positive control did not cross the original fire time")
let recovery=round(0.34,false)
check(recovery.shots==0 && (recovery.samples.last?.time ?? 0)>0.31,"An empty magazine rewound the accepted last shot's recovery")
let settled=round(0.5,false)
check(settled.shots==0 && settled.samples.last?.time==NativeDriveByAnimation.loopStart,"Last shot did not finish in the ordinary aim pose")
let missing=NativeDriveByAnimation(duration:{_ in nil})
check(missing.update(at:0,presentationActive:true,identity:"missing",clip:left,allowed:true,aiming:true,firing:true,ready:true,emitShot:{preconditionFailure("Missing resources emitted a shot")}).samples.isEmpty,"Missing resources acquired a pose")
print("PASS \(checks) source-guided drive-by phase, cadence, blending, ownership, pause and accepted-shot controls")
