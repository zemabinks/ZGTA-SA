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
@main enum FlightCollisionWitness {
 static func main() throws {
    let root=URL(fileURLWithPath:CommandLine.arguments[1]),output=URL(fileURLWithPath:CommandLine.arguments[2])
    let library=NativeSkeletalAnimationLibrary(data:try Data(contentsOf:root.appendingPathComponent("local-only/site/game/native/models/animations.clips.bin")))!
    var rows=[[String:Any]](),differences=0
    for kind in ["jet-wall","jet-ceiling","closed-chute-wall","jet-slide","closed-chute-slide","jet-wall-pause","jet-ceiling-pause","closed-chute-wall-pause"] {for hz in (kind.hasSuffix("pause") ? [60]:[15,30,60,120,144]) {
        let chute=kind.hasPrefix("closed-chute"),sliding=kind.hasSuffix("slide"),ceiling=kind.contains("ceiling"),pause=kind.hasSuffix("pause")
        let task=FixedVelocityHarness(library:library,mode:chute ? "parachute":"jetpack"),motor=task.character!,world=motor.world
        motor.reset(feet:SIMD3(1480,0,60),grounded:false)
        if chute {
            _=motor.update(delta:1/60,displacement:.zero,verticalOverride:-12,geometryReady:true)
            task.personalFlight.dive(velocity:SIMD3(8,0,sliding ? -3:0),rising:-12,heading:-Double(task.actorHeading))
        } else {task.personalFlight.takeOff(heading:-Double(task.actorHeading),velocity:SIMD3(ceiling ? 0:8,3,sliding ? -3:0))}
        let wall=world.addBox(halfExtents:ceiling ? SIMD3(10,0.1,10):SIMD3(0.1,40,10),position:ceiling ? SIMD3(1480,64,0):SIMD3(1481.2,60,0))!
        world.setColliderGroups(wall,collision:0x0087ffff,solver:0xffffffff);world.setColliderQueryMetadata(wall,surface:2,material:0);world.step()
        var blocked=0,maximumLatent=0.0,contacts=0
        for _ in 0..<hz {
            _=task.gravityFrame(1/Double(hz),up:ceiling,record:{_,_,_ in
                contacts += motor.motor.collisionNormals.count
            })
            let actual=motor.stepVelocity,internalVelocity=task.personalFlight.linearVelocity
            let committed=ceiling ? actual.y:actual.x,latent=ceiling ? internalVelocity.y:internalVelocity.x
            if abs(committed)<0.1 && latent>1 {blocked += 1;maximumLatent=max(maximumLatent,latent)}
            if pause,!motor.motor.collisionNormals.isEmpty {contacts += motor.motor.collisionNormals.count;break}
        }
        let before=motor.state.feet
        precondition(contacts>0,"\(kind)/\(hz): authored obstacle did not produce an actual motor contact")
        precondition(!sliding || abs(before.y)>1,"Collision erased tangential flight movement")
        if pause {
            let rising=motor.state.rising
            _=motor.update(delta:1/60,displacement:.zero,geometryReady:false)
            precondition(motor.state.feet==before && motor.state.rising==rising,"Streaming pause changed the physical snapshot")
        }
        world.removeCollider(wall);world.step()
        var firstClearSpeed:Double?
        for _ in 0..<4 where firstClearSpeed==nil {
            _=task.gravityFrame(1/Double(hz),up:ceiling,record:{dt,_,motion in
                if firstClearSpeed==nil {firstClearSpeed=ceiling ? motion.verticalOverride!:Double(motion.displacement.x)/dt}
            })
        }
        let differs=firstClearSpeed!>1
        if differs {differences += 1}
        precondition(task.health==100 && task.personalFlight.on && motor.state.feet.z>10)
        rows.append(["kind":kind,"hz":hz,"blockedSamplesWithLatentMomentum":blocked,"geometryPause":pause,"actualContacts":contacts,"tangentialTravel":abs(before.y),"maximumLatentSpeed":maximumLatent,"firstUnblockedSpeed":firstClearSpeed!,"positionBeforeRemoval":[before.x,before.y,before.z],"differs":differs])
    }}
    let result:[String:Any]=["status":differences>0 ? "ACTUAL_LATENT_FLIGHT_COLLISION_MOMENTUM":"PASS","cases":rows,"differences":differences,"scope":"Actual renderer/flight/CLP/controller/Rapier against authored static wall/ceiling. Initial high-air velocity and barrier removal are explicit fixture boundaries. No player steering into the wall; thrust remains held only for the ceiling case. No retail contact coefficient, rendered App, socket or physical-device claim."]
    try JSONSerialization.data(withJSONObject:result,options:[.prettyPrinted,.sortedKeys]).write(to:output)
    precondition(differences==0,"Blocked flight momentum escaped after the barrier cleared")
    print("PASS \(rows.count) actual flight collision/slide contexts")
 }
}
