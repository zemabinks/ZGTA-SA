// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import simd

private var checks=0
private struct Failure:Error {let message:String}
private func near(_ actual:Double,_ expected:Double,_ label:String,tolerance:Double=1e-8)throws {
    checks+=1
    if !actual.isFinite || abs(actual-expected)>tolerance {throw Failure(message:label+": \(actual) expected \(expected)")}
}
private final class AirOwner {
    final class Character {
        final class World {var legacyGravityAcceleration:Double?=20}
        let world=World()
    }
    var character:Character?=Character()
    var usesClassicPlayerMovement=true
    var footAirVelocity=SIMD2<Double>.zero
    func apply(delta:Double,state:NativeCharacterController.Output,
               motion:inout NativeCharacterController.Motion,jumping:Bool) {
        // ACTUAL_RENDERER_AIR_DRAG
    }
}
private func step(dt:Double,gravity:Double,initialVertical:Double,horizontal:SIMD2<Double>,
                  jumping:Bool=false,original:Bool=true,override:Double?=nil,
                  held:Bool=false,upward:Double=0)throws -> (Double,SIMD2<Double>,Double?) {
    let owner=AirOwner();owner.usesClassicPlayerMovement=original
    owner.character?.world.legacyGravityAcceleration=gravity
    owner.footAirVelocity=horizontal
    let motor=NativeCharacterMotor(world:FreeQueries());motor.setActive(true)
    var position=SIMD3<Double>(0,5,0)
    if jumping {motor.stand()}
    else {motor.step(position:&position,displacement:.zero,jump:0,delta:0.000001,held:false,verticalOverride:initialVertical)}
    let state=NativeCharacterController.Output(feet:.zero,grounded:jumping,rising:motor.rising,eased:0,propped:false,pressed:[])
    var motion=NativeCharacterController.Motion(displacement:.zero)
    motion.jump=jumping ? initialVertical:0;motion.applyGravityOnLaunch=jumping && original
    motion.verticalOverride=override;motion.held=held;motion.upwardAcceleration=upward
    owner.apply(delta:dt,state:state,motion:&motion,jumping:jumping)
    let before=position
    motor.gravityAcceleration=gravity-upward
    motor.step(position:&position,displacement:SIMD3(owner.footAirVelocity.x*dt,0,-owner.footAirVelocity.y*dt),
               jump:motion.jump,delta:dt,held:held,verticalOverride:override,
               applyGravityOnLaunch:motion.applyGravityOnLaunch,airResistanceHorizontalSpeed:motion.airResistanceHorizontalSpeed)
    try near(position.x-before.x,owner.footAirVelocity.x*dt,"horizontal displacement changed after drag")
    try near(position.z-before.z,-owner.footAirVelocity.y*dt,"second horizontal axis changed after drag")
    try near(position.y-before.y,motor.rising*dt,"vertical displacement preceded force")
    return(motor.rising,owner.footAirVelocity,motion.airResistanceHorizontalSpeed)
}

@main enum OriginalAirDrag {
    static func main() {
        do {
            // Authored 3-4-5 velocity triangle, expressed in legacy units:
            // speed .1/frame, resistance .4/70, one-tick multiplier1749/1750.
            let launch=try step(dt:0.02,gravity:0,initialVertical:4,horizontal:SIMD2(3,0),jumping:true)
            try near(launch.1.x,2.998285714285714,"horizontal post-gravity drag")
            try near(launch.0,3.997714285714286,"vertical full-vector drag")
            try near(launch.2 ?? -1,3,"undamped horizontal speed not forwarded")
            // Independent expected multipliers for the same post-force 3-4-5
            // triangle at four physical step durations. These are authored
            // numerical witnesses, not captured retail trajectories.
            let rows:[(Double,Double)]=[(1/15,0.998096507614024),(1/30,0.9990478004650348),
                                       (1/60,0.999523786843032),(1/120,0.999761865067393)]
            for(dt,factor)in rows {
                for gravity in [-20.0,0,20,40] {
                    for jumping in [false,true] {
                        let r=try step(dt:dt,gravity:gravity,initialVertical:4+gravity*dt,horizontal:SIMD2(3,0),jumping:jumping)
                        try near(r.0,4*factor,"vertical full-vector drag")
                        try near(r.1.x,3*factor,"horizontal post-gravity drag")
                        try near(r.0/4,r.1.x/3,"axis drag factors differ")
                    }
                }
            }
            let diagonal=try step(dt:0.02,gravity:20,initialVertical:12.4,horizontal:SIMD2(3,4))
            try near(diagonal.0,12*(8737.0/8750),"diagonal vertical magnitude")
            try near(diagonal.1.x,3*(8737.0/8750),"diagonal first axis")
            try near(diagonal.1.y,4*(8737.0/8750),"diagonal second axis")
            let falling=try step(dt:0.02,gravity:20,initialVertical:-3.6,horizontal:SIMD2(3,0))
            try near(falling.0,-3.997714285714286,"fall drag changed sign")
            try near(falling.1.x,2.998285714285714,"fall horizontal magnitude")
            let upward=try step(dt:0.02,gravity:20,initialVertical:4.3,horizontal:SIMD2(3,0),upward:5)
            try near(upward.0,3.997714285714286,"task upward force ignored")
            let browser=try step(dt:0.02,gravity:20,initialVertical:4,horizontal:SIMD2(3,0),original:false)
            try near(browser.0,3.6*(8746.4/8750),"browser vertical policy changed")
            try near(browser.1.x,2.998285714285714,"browser horizontal policy changed")
            try near(browser.2 ?? -1,-1,"browser acquired original drag input")
            for override in [-2.0,0,2] {
                let r=try step(dt:0.02,gravity:20,initialVertical:4,horizontal:SIMD2(3,0),override:override)
                try near(r.0,override,"override lost force ownership")
                try near(r.2 ?? -1,-1,"override acquired original drag input")
            }
            let held=try step(dt:0.02,gravity:20,initialVertical:4,horizontal:SIMD2(3,0),held:true)
            try near(held.0,0,"held root acquired gravity")
            try near(held.2 ?? -1,-1,"held root acquired original drag input")
            let owner=AirOwner();var motion=NativeCharacterController.Motion(displacement:.zero)
            motion.airResistanceHorizontalSpeed=50;owner.usesClassicPlayerMovement=false
            owner.apply(delta:0.02,state:.init(feet:.zero,grounded:false,rising:4,eased:0,propped:false,pressed:[]),motion:&motion,jumping:false)
            try near(motion.airResistanceHorizontalSpeed ?? -1,-1,"profile switch retained previous drag owner")
            for invalid in [Double.nan,.infinity,-1] {
                let motor=NativeCharacterMotor(world:FreeQueries());motor.setActive(true);motor.stand()
                var p=SIMD3<Double>(0,5,0)
                motor.step(position:&p,displacement:SIMD3(1,0,0),jump:4,delta:0.02,held:false,
                           applyGravityOnLaunch:true,airResistanceHorizontalSpeed:invalid)
                try near(p.x,0,"invalid horizontal speed moved motor")
                try near(motor.rising,0,"invalid horizontal speed changed vertical state")
            }
            print("PASS original vector drag: \(checks) checks; no full trajectory or hardware claim")
        } catch {print("FAIL original vector drag: \(error)");exit(42)}
    }
}
