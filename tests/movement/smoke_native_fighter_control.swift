// SPDX-License-Identifier: AGPL-3.0-only
// Analytic PC fighter-axis controls; no retail animation or timing claim.
var checks=0
func check(_ value:Bool,_ message:String) {checks+=1;precondition(value,message)}
func close(_ a:SIMD2<Double>?,_ b:SIMD2<Double>,_ message:String) {
    check(a.map{simd_distance($0,b)<1e-10} ?? false,message)
}
func input(_ stick:SIMD2<Double>,original:Bool=true)->NativeFootLocomotion.Input {
    var value=NativeFootLocomotion.Input()
    value.stick=stick;value.guardStance=true;value.originalFightingMovement=original;value.isGun=false
    return value
}
for hz in [15,30,50,60,120,240] {
    let dt=1/Double(hz),owner=NativeFootLocomotion()
    // At .1s, .2s, etc. each axis has advanced by 3.5 times elapsed
    // seconds, independently of the display sampling frequency.
    for tick in 1...hz {
        let frame=owner.update(delta:dt,input:input(SIMD2(1,0)))
        close(frame.strafe,SIMD2(min(1,3.5*Double(tick)*dt),0),"Guard acceleration changed with frame rate")
    }
    for tick in 1...hz {
        let frame=owner.update(delta:dt,input:input(SIMD2(-1,0)))
        close(frame.strafe,SIMD2(max(-1,1-3.5*Double(tick)*dt),0),"Guard reversal skipped the existing axis velocity")
    }
    for tick in 1...hz {
        let frame=owner.update(delta:dt,input:input(.zero))
        close(frame.strafe,SIMD2(min(0,-1+3.5*Double(tick)*dt),0),"Guard release did not decelerate")
    }
    let diagonal=SIMD2(1.0,1.0)/sqrt(2.0)
    for tick in 1...hz {
        let frame=owner.update(delta:dt,input:input(diagonal))
        close(frame.strafe,SIMD2(repeating:min(diagonal.x,3.5*Double(tick)*dt)),"Fight axes were incorrectly normalized after easing")
    }
    for tick in 1...hz {
        let frame=owner.update(delta:dt,input:input(SIMD2(0,-0.25)))
        close(frame.strafe,SIMD2(max(0,diagonal.x-3.5*Double(tick)*dt),max(-0.25,diagonal.y-3.5*Double(tick)*dt)),"Partial input lost axis-wise easing")
    }
    // A replacement task must not replay old lateral motion on return.
    var other=input(.zero);other.guardStance=false
    _ = owner.update(delta:dt,input:other)
    close(owner.update(delta:dt,input:input(.zero)).strafe,.zero,"Leaving guard retained old fight motion")
    _ = owner.update(delta:dt,input:input(SIMD2(1,0)))
    owner.reset(heading:1.75)
    close(owner.update(delta:dt,input:input(.zero)).strafe,.zero,"Teleport/reset retained fight motion")
    _ = owner.update(delta:dt,input:input(SIMD2(1,0)))
    owner.cancelFightingMovement()
    close(owner.update(delta:dt,input:input(.zero)).strafe,.zero,"Input/task cancellation retained fight motion")
    // The existing browser behavior stays immediate and owns no PC state.
    close(owner.update(delta:dt,input:input(SIMD2(1,0),original:false)).strafe,SIMD2(1,0),"Browser guard behavior changed")
    close(owner.update(delta:dt,input:input(SIMD2(-1,0),original:false)).strafe,SIMD2(-1,0),"Browser direction reversal changed")
    close(owner.update(delta:dt,input:input(.zero)).strafe,.zero,"Browser/PC handoff replayed fight motion")
    // Whole-body gun aiming has its own existing axis state.
    var gun=input(SIMD2(0,1));gun.guardStance=false;gun.aiming=true;gun.gunUp=true;gun.isGun=true
    close(owner.update(delta:dt,input:gun).strafe,SIMD2(0,min(1,3.5*dt)),"Fighter motion contaminated the gun-aim owner")
    close(owner.update(delta:dt,input:input(.zero)).strafe,.zero,"Gun/guard handoff replayed gun movement")
}
print("PASS \(checks) PC fighter-axis acceleration, reversal, release, reset and browser/gun ownership checks at15/30/50/60/120/240Hz")
