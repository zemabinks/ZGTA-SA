// SPDX-License-Identifier: AGPL-3.0-only
extension FixedVelocityHarness {
    func wallSwimFrame(_ delta:Double,push:Double=1,running:Bool=false,record:((Double,NativeCharacterController.Motion)->Void)?=nil)->NativeCharacterController.Output {
        character!.update(delta:delta,displacement:.zero,geometryReady:true,motion:{[self]step,state,intended in
            lastFootVelocity=character!.stepVelocity
            let result=swimmingMotion(delta:step,state:state,intended:intended,push:push,running:running)
            record?(step,result);return result
        })
    }
}
@main enum SwimCollisionWitness {
 static func main() throws {
    let root=URL(fileURLWithPath:CommandLine.arguments[1]),output=URL(fileURLWithPath:CommandLine.arguments[2])
    let library=NativeSkeletalAnimationLibrary(data:try Data(contentsOf:root.appendingPathComponent("local-only/site/game/native/models/animations.clips.bin")))!
    var rows=[[String:Any]](),movement=[[String:Any]](),differences=0
    for mode in [NativeInstalledPlayerMode.offline, .classicMultiplayer, .hostedMultiplayer] {
        let task = FixedVelocityHarness(library:library, mode:"water"), motor = task.character!
        task.installedPlayerMode = mode
        task.waterEdge = 1470
        task.cameraPitch = 0
        motor.reset(feet:[1480,0,90], grounded:false)
        func travel(frames: Int, push: Double, running: Bool) -> Float {
            let start = motor.state.feet
            for _ in 0..<frames { _ = task.wallSwimFrame(1.0/60, push:push, running:running) }
            let end = motor.state.feet
            return hypot(end.x-start.x,end.y-start.y)
        }
        let directionOnly = travel(frames:60, push:1, running:false)
        let classic = mode != .hostedMultiplayer
        precondition(task.swimController.state == (classic ? .glide : .under))
        precondition(classic ? directionOnly < 0.001 : directionOnly > 0.1)
        task.pendingSprintTap = true
        let stroke = travel(frames:60, push:0, running:true)
        precondition(task.swimController.state == .under && stroke > 0.1)
        _ = travel(frames:90, push:0, running:false)
        precondition(task.swimController.state == .glide)
        movement.append(["mode":String(describing:mode), "directionMetres": directionOnly,
                         "strokeMetres": stroke, "releasedState": task.swimController.state.rawValue])
    }
    for underwater in [false,true] {for sliding in [false,true] {for hz in [15,30,60,120,144] {
        let task=FixedVelocityHarness(library:library,mode:"water"),motor=task.character!,world=motor.world
        task.waterEdge=1470;task.actorHeading=Float(sliding ? Double.pi/4:Double.pi/2);task.heading=task.actorHeading;task.swimHeadingTarget=task.actorHeading
        if underwater {motor.reset(feet:SIMD3(1480,0,90),grounded:false);task.cameraPitch = -0.4}
        let wall=world.addBox(halfExtents:SIMD3(0.1,20,10),position:SIMD3(1482,100,0))!
        world.setColliderGroups(wall,collision:0x0087ffff,solver:0xffffffff);world.setColliderQueryMetadata(wall,surface:2,material:0);world.step()
        var contacts=0
        let prior=world.beforeStep
        world.beforeStep={[weak motor]dt in prior?(dt);if let motor{contacts += motor.motor.collisionNormals.filter{abs($0.x)>0.7 && abs($0.y)<0.2}.count}}
        for _ in 0..<3*hz {_=task.wallSwimFrame(1/Double(hz))}
        let before=motor.state.feet,latent=task.footAirVelocity.x
        precondition(contacts>0 && task.swimController.on && task.swimController.under==underwater && task.health==100,"Actual swimmer did not contact the authored wall in the expected water state")
        precondition(!sliding || before.y>1,"Water collision erased tangential movement")
        world.removeCollider(wall);world.step()
        var first:Double?
        for _ in 0..<4 where first==nil {_=task.wallSwimFrame(1/Double(hz),record:{dt,motion in if first==nil{first=Double(motion.displacement.x)/dt}})}
        let differs=first!>1;if differs{differences += 1}
        precondition(motor.state.feet.x>before.x && task.swimController.on && task.health==100)
        rows.append(["underwater":underwater,"hz":hz,"sliding":sliding,"contacts":contacts,"latentNormalSpeed":latent,"firstRequestedSpeedAfterClearance":first!,"actualReleasedStepSpeed":motor.stepVelocity.x,"tangentialTravel":before.y,"differs":differs])
    }}
    }
    try JSONSerialization.data(withJSONObject:["status":differences>0 ? "ACTUAL_LATENT_SWIM_WALL_MOMENTUM":"PASS","cases":rows,"movement":movement,"differences":differences,"scope":"Actual renderer swim method, original CLP, swim controller and native Rapier. Authored water plane and static barrier; initial normal high-water placement only, no seeded velocity or post-setup actor mutation. Held ordinary swimming and barrier removal. No normal-App, retail drag/timing, socket or physical-device claim."],options:[.prettyPrinted,.sortedKeys]).write(to:output)
    precondition(differences==0,"Swimmer retained blocked wall momentum")
    print("PASS \(rows.count) actual swim wall/slide contexts")
 }
}
