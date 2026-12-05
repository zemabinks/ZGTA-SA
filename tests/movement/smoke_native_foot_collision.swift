// SPDX-License-Identifier: AGPL-3.0-only
@main enum FootCollisionWitness {
 static func checkKnockRecovery(root: URL) throws {
    let recoveries = Set(["ped/getup", "ped/getup_front"])
    for moving in [false, true] {
       for hz in [30, 60, 120] {
          let task = try ClimbRuntimeHarness(root: root, top: 0.1, depth: 2)
          task.footLaunchRemaining = nil
          task.usesClassicPlayerMovement = true
          let world = task.world
          let controller = task.character!
          let animator = task.footAnimator!
          controller.reset(feet: SIMD3(50, 0, 0.02), grounded: true)
          let position = SIMD3<Float>(50, 1.65, 0)
          let body = moving ? world.addBody(kind: .kinematicPosition, position: position) : nil
          let obstruction = world.addBox(halfExtents: SIMD3(0.7, 0.2, 0.7), body: body,
                                         position: body == nil ? position : .zero)!
          world.setColliderGroups(obstruction, collision: 0x0087ffff, solver: 0xffffffff)
          if moving { controller.otherColliders = [obstruction] }
          world.step()
          precondition(!controller.hasStandingClearance(feet: controller.state.feet))
          precondition(animator.knock("koSkidBack"))
          let delta = 1.0 / Double(hz)
          for frame in 0..<(hz * 3) {
             task.frame(delta, forward: 1)
             let recovering = task.footAnimationFrame?.blends.contains { recoveries.contains($0.clip) } ?? false
             precondition(!recovering, "Get-up started under obstruction at \(hz) Hz, frame \(frame), moving \(moving), feet \(controller.state.feet)")
          }
          precondition(controller.state.grounded && animator.floored && animator.awaitingKnockRecovery)
          let resting = task.footAnimationFrame?.blends.first { $0.clip == "ped/ko_skid_back" }
          precondition(resting?.time == task.skeletalLibrary?.duration(of: "ped/ko_skid_back"),
                       "The obstructed player lost the terminal knockdown pose")
          if let body {
             world.setNextKinematicPose(body, position: position + SIMD3(4, 0, 0))
          } else {
             world.removeCollider(obstruction)
          }
          world.step()
          precondition(controller.hasStandingClearance(feet: controller.state.feet))
          for _ in 0..<4 { task.frame(delta) }
          precondition(task.footAnimationFrame?.blends.contains { $0.clip == "ped/getup_front" } == true,
                       "The player did not start the matched recovery as soon as the obstruction cleared")
       }
    }
    print("PASS standing clearance under fixed geometry and a moving body, downed pose, and immediate recovery at 30/60/120 Hz")
 }

 static func main() throws {
    let root=URL(fileURLWithPath:CommandLine.arguments[1]),output=URL(fileURLWithPath:CommandLine.arguments[2])
    var rows=[[String:Any]](),differences=0
    for kind in ["static","registered-still","registered-moving"] {for sliding in [false,true] {for hz in [15,30,60,120,144] {
        let task=try ClimbRuntimeHarness(root:root,top:0.1,depth:2);task.footLaunchRemaining=nil
        let world=task.world,motor=task.character!
        let platform=world.addBox(halfExtents:SIMD3(2,0.2,1),position:SIMD3(50,19.8,0))!
        world.setColliderGroups(platform,collision:0x0087ffff,solver:0xffffffff);world.setColliderQueryMetadata(platform,surface:2,material:0)
        let speed:Float=kind=="registered-moving" ? 1:0,start=SIMD3<Float>(50,10,-2.5)
        let body=kind=="static" ? nil:world.addBody(kind:.kinematicPosition,position:start)!
        let wall=world.addBox(halfExtents:SIMD3(10,20,0.1),body:body,position:body==nil ? start:.zero)!
        if body != nil {motor.otherColliders=[wall]}
        world.setColliderGroups(wall,collision:0x0087ffff,solver:0xffffffff);world.setColliderQueryMetadata(wall,surface:2,material:0);world.step()
        motor.reset(feet:SIMD3(50,0,20.02),grounded:true)
        for _ in 0..<hz/2 {_=task.frame(1/Double(hz))}
        var contact=false,elapsed=0.0
        let previousStep=world.beforeStep
        world.beforeStep={[weak motor,weak world]delta in
            previousStep?(delta)
            elapsed += delta
            if let motor,!motor.state.grounded {
                contact = contact || (body==nil ? motor.motor.collisionNormals.contains(where:{$0.z>0.7 && abs($0.y)<0.2}):motor.motor.pressed.contains(where:{$0.body==body}))
            }
            if let body,let world,world.bodyState(body) != nil {world.setNextKinematicPose(body,position:start+SIMD3(0,0,-speed*Float(elapsed)))}
        }
        for _ in 0..<hz*3 {
            _=task.frame(1/Double(hz),forward:1,sideways:sliding ? 0.4:0)
            if contact {break}
        }
        precondition(contact && task.firstLaunch==nil && task.climb==nil && task.health==100,"Ordinary no-jump walking departure did not hit the authored wall in air")
        let firstContact=motor.state.feet
        for _ in 0..<max(1,hz/10) {_=task.frame(1/Double(hz))}
        let before=motor.state.feet,latent=task.footAirVelocity.y
        precondition(!motor.state.grounded && before.z>5 && task.health==100)
        precondition(!sliding || (before.x-firstContact.x>0.05 && task.footAirVelocity.x>1),"Wall contact erased tangential airborne movement")
        if let body {world.removeBody(body)} else {world.removeCollider(wall)}
        world.step()
        var stepped=false
        for _ in 0..<4 where !stepped {
            let ticks=task.fixedSteps;_=task.frame(1/Double(hz));stepped=task.fixedSteps>ticks
        }
        precondition(stepped && task.firstLaunch==nil && task.climb==nil && task.health==100)
        let freeSpeed=Double(motor.state.feet.y-before.y)*60/Double(hz<60 ? 60/hz:1),differs=freeSpeed>Double(speed)+1 || (speed>0 && freeSpeed<Double(speed)-0.5)
        if differs {differences += 1}
        rows.append(["kind":kind,"bodySpeed":speed,"sliding":sliding,"blockedTangentialTravel":before.x-firstContact.x,"hz":hz,"latentSpeedBeforeRemoval":latent,"actualFirstFreeSpeed":freeSpeed,"height":before.z,"differs":differs])
    }}
    }
    try JSONSerialization.data(withJSONObject:["status":differences>0 ? "ACTUAL_LATENT_ORDINARY_FALL_MOMENTUM":"PASS","cases":rows,"differences":differences,"scope":"Original CLP and actual Renderer foot method/controller/Rapier. Ordinary held walking off an authored fixed platform, wall contact, input release, then authored barrier removal. Initial placement only; no seeded velocity, jump, post-setup actor mutation, normal-App, retail, socket or physical-device claim."],options:[.prettyPrinted,.sortedKeys]).write(to:output)
    precondition(differences==0,"Airborne foot retained blocked wall momentum")
    try checkKnockRecovery(root: root)
    print("PASS \(rows.count) actual ordinary walkoff/wall contexts")
 }
}
