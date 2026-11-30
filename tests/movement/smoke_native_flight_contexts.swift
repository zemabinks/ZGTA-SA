// SPDX-License-Identifier: AGPL-3.0-only
extension FixedVelocityHarness {
    func gravityFrame(_ delta:Double,up:Bool,record:((Double,Double,NativeCharacterController.Motion)->Void)?=nil)->NativeCharacterController.Output {
        character!.update(delta:delta,displacement:.zero,geometryReady:true,motion:{[self]step,state,intended in
            lastFootVelocity=character!.stepVelocity
            let before=personalFlight.on ? personalFlight.linearVelocity.y:state.rising
            let result=personalFlightMotion(delta:step,state:state,intended:intended,forward:0,sideways:0,running:up) ?? intended
            record?(step,before,result)
            return result
        })
    }
}
@main enum FlightGravityWitness {
 static func main() throws {
    let animations=URL(fileURLWithPath:CommandLine.arguments[1]),output=URL(fileURLWithPath:CommandLine.arguments[2])
    let library=NativeSkeletalAnimationLibrary(data:try Data(contentsOf:animations))!
    var rows=[[String:Any]](),differences=0
    for kind in ["parachute","jetpack"] {for value:Float? in [nil,0.008,0,0.004,0.016,-0.008] {for hz in [15,30,60,120,144] {
        let task=FixedVelocityHarness(library:library,mode:kind),motor=task.character!,world=motor.world
        motor.reset(feet:SIMD3(1480,0,60),grounded:false)
        world.setLegacyGravity(value)
        if kind=="parachute" {_=motor.update(delta:1/60,displacement:.zero,verticalOverride:-12,geometryReady:true)}
        var peakError=0.0,ticks=0,firstHeading:Double?
        for _ in 0..<hz {
            _=task.gravityFrame(1/Double(hz),up:kind=="jetpack",record:{dt,before,motion in
                let g=value.map{Double($0)*2500} ?? 20,actual=motion.verticalOverride!
                let unresisted=before+((kind=="jetpack" ? 28:0)-g)*dt
                let expected=kind=="jetpack" ? unresisted*pow(max(0,1-abs(unresisted)/50*0.02),50*dt):max(-30,unresisted*pow(max(0,1-abs(unresisted)/8750),50*dt))
                peakError=max(peakError,abs(actual-expected));ticks += 1
                precondition(abs(motor.state.rising-before)<0.00001,"Motion callback changed the receiving motor before integration")
                precondition(motion.jump==0 && task.personalFlight.on && task.health==100)
                if firstHeading==nil{firstHeading=Double(task.actorHeading)}
                precondition(abs(Double(task.actorHeading)-firstHeading!)<0.00001,"Gravity changed physical facing")
            })
        }
        precondition(ticks==60 && motor.state.feet.z>10 && !motor.state.grounded)
        let differs=peakError>0.00001;if differs{differences += 1}
        rows.append(["kind":kind,"gravity":value.map{Double($0) as Any} ?? NSNull(),"hz":hz,"ticks":ticks,"maximumForceError":peakError,"differs":differs,"finalRise":motor.state.rising,"finalHeight":motor.state.feet.z])
    }}}
    for hz in [15,30,60,120,144] {
        let task=FixedVelocityHarness(library:library,mode:"jetpack"),motor=task.character!
        motor.reset(feet:SIMD3(1480,0,60),grounded:false)
        _=motor.update(delta:1/60,displacement:SIMD3(2.0/60,0,0),verticalOverride:-12,geometryReady:true)
        let committed=motor.stepVelocity,inherited=SIMD3(committed.x,motor.state.rising,committed.z)
        var firstError:Double?
        for _ in 0..<4 where firstError==nil {
        _=task.gravityFrame(1/Double(hz),up:true,record:{dt,_,motion in
            if firstError==nil {
                var expected=inherited+SIMD3(0,8*dt,0)
                expected *= pow(max(0,1-simd_length(expected)/50*0.02),50*dt)
                let actual=SIMD3(Double(motion.displacement.x)/dt,motion.verticalOverride!,-Double(motion.displacement.y)/dt)
                firstError=simd_distance(actual,expected)
                precondition(task.personalFlight.flying && motion.jump==0 && task.health==100)
            }
        })
        }
        precondition(firstError != nil)
        let differs=firstError!>0.00001;if differs{differences += 1}
        rows.append(["kind":"jetpack-momentum-handoff","hz":hz,"firstVelocityError":firstError!,"differs":differs])
    }
    for hz in [30, 60, 120] {
        for openingHeight: Float? in [nil, 9, 60] {
            for typed in [false, true] {
                let task = FixedVelocityHarness(library: library, mode: "wall")
                let motor = task.character!
                motor.reset(feet: SIMD3(task.startX, 0, 65), grounded: false)
                task.hasParachute = true
                var deaths: [Int] = [], healthUpdates: [Int] = [], canopies = 0
                if typed { task.onLocalFatal = { deaths.append($0) } }
                task.onLocalHealth = { healthUpdates.append($0) }
                task.onParachuteUsed = { canopies += 1 }
                var opened = false
                for _ in 0..<(hz * 20) {
                    if let openingHeight, !opened, task.personalFlight.chuting,
                       motor.state.feet.z <= openingHeight {
                        task.pendingParachuteOpen = true
                        opened = true
                    }
                    _ = task.gravityFrame(1 / Double(hz), up: false)
                }
                let fatal = openingHeight != 60
                let differs = !motor.state.grounded || opened != (openingHeight != nil)
                    || canopies != (opened ? 1 : 0) || task.health != (fatal ? 0 : 100)
                    || deaths != (fatal && typed ? [54] : [])
                    || healthUpdates != (fatal && !typed ? [0] : [])
                if differs { differences += 1 }
                rows.append(["kind": "parachute-ground-impact", "hz": hz, "typed": typed,
                             "openingHeight": openingHeight.map { $0 as Any } ?? NSNull(),
                             "grounded": motor.state.grounded, "health": task.health,
                             "canopies": canopies, "deaths": deaths, "healthUpdates": healthUpdates,
                             "differs": differs])
            }
        }
    }
    let result:[String:Any]=["status":differences>0 ? "ACTUAL_FLIGHT_GRAVITY_DIFFERENCES":"PASS","cases":rows,"differences":differences,"scope":"Actual renderer flight method, personal-flight owner, original CLP and Rapier motor. Includes fatal and safe ground contacts from authored heights. No retail executable, live server or device comparison."]
    try JSONSerialization.data(withJSONObject:result,options:[.prettyPrinted,.sortedKeys]).write(to:output)
    precondition(differences==0,"Flight force or handoff differs from the active physical context")
    print("PASS \(rows.count) actual flight force/momentum contexts")
 }
}
