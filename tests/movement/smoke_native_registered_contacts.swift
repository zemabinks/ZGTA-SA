// SPDX-License-Identifier: AGPL-3.0-only
extension FixedVelocityHarness {
    func registeredSwimFrame(_ delta:Double,record:((Double,NativeCharacterController.Motion)->Void)?=nil)->NativeCharacterController.Output {
        character!.update(delta:delta,displacement:.zero,geometryReady:true,motion:{[self]step,state,intended in
            lastFootVelocity=character!.stepVelocity
            let result=swimmingMotion(delta:step,state:state,intended:intended,push:1,running:false)
            record?(step,result);return result
        })
    }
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
@main enum VehicleContactWitness {
 static func main() throws {
    let root=URL(fileURLWithPath:CommandLine.arguments[1]),output=URL(fileURLWithPath:CommandLine.arguments[2])
    let library=NativeSkeletalAnimationLibrary(data:try Data(contentsOf:root.appendingPathComponent("local-only/site/game/native/models/animations.clips.bin")))!
    var rows=[[String:Any]](),differences=0
    for mode in ["plain","rotate","pause","remove"] {for speed:Float in (mode=="rotate" ? [3]:[0,3]) {for hz in ((mode=="pause" || mode=="remove") ? [60]:[15,30,60,120,144]) {
        let spin:Float=mode=="rotate" ? 0.4:0
        let task=FixedVelocityHarness(library:library,mode:"jetpack"),motor=task.character!,world=motor.world
        motor.reset(feet:SIMD3(1480,0,60),grounded:false)
        task.personalFlight.takeOff(heading:-Double(task.actorHeading),velocity:SIMD3(8,3,0))
        let start=SIMD3<Float>(1481.2,60,0)
        let body=world.addBody(kind:.kinematicPosition,position:start)!
        let wall=world.addBox(halfExtents:SIMD3(0.1,40,10),body:body)!
        world.setColliderGroups(wall,collision:0x0087ffff,solver:0xffffffff);world.setColliderQueryMetadata(wall,surface:2,material:0)
        motor.otherColliders=[wall];world.step()
        var elapsed=0.0,presses=0,observedBodySpeed=0.0
        let prior=world.beforeStep
        world.beforeStep={[weak motor,weak world]dt in
            prior?(dt)
            guard let motor,let world else{return}
            presses += motor.motor.pressed.filter{$0.body==body}.count
            elapsed += dt
            if let state=world.bodyState(body) {
                observedBodySpeed=Double(state.linearVelocity.x)
                world.setNextKinematicPose(body,position:start+SIMD3(speed*Float(elapsed),0,0),rotation:simd_quatf(angle:spin*Float(elapsed),axis:SIMD3(0,1,0)))
            }
        }
        for _ in 0..<hz {
            _=task.gravityFrame(1/Double(hz),up:false)
            if (mode=="pause" || mode=="remove"),motor.motor.pressed.contains(where:{$0.body==body}) {break}
        }
        let before=motor.state.feet,committed=motor.stepVelocity.x,latent=task.personalFlight.linearVelocity.x
        precondition(presses>0 && task.personalFlight.flying && task.health==100,"Registered body did not produce actual motor pressure")
        precondition(abs(observedBodySpeed-Double(speed))<Double(start.x.ulp)*60+0.000001,"Authored body trajectory did not produce expected native velocity")
        if mode=="pause" {
            let rising=motor.state.rising
            _=motor.update(delta:1/60,displacement:.zero,geometryReady:false)
            precondition(motor.state.feet==before && motor.state.rising==rising,"Pause changed the physical snapshot")
        }
        if mode=="remove" {world.removeBody(body)} else {world.removeCollider(wall)}
        world.step()
        var first:Double?
        for _ in 0..<4 where first==nil {_=task.gravityFrame(1/Double(hz),up:false,record:{dt,_,motion in if first==nil{first=Double(motion.displacement.x)/dt}})}
        let differs=mode=="rotate" ? abs(first!-Double(speed))>1 : speed==0 ? abs(first!)>0.01 : abs(first!-Double(speed))>0.5;if differs{differences += 1}
        rows.append(["task":"flight","mode":mode,"spin":spin,"hz":hz,"bodySpeed":speed,"observedBodySpeed":observedBodySpeed,"actualPressureEvents":presses,"committedSpeedBeforeClearance":committed,"latentSpeedBeforeClearance":latent,"firstRequestedSpeedAfterClearance":first!,"height":before.z,"differs":differs])
    }}}
    for underwater in [false,true] {for speed:Float in [0,0.5] {for hz in [15,30,60,120,144] {
        let task=FixedVelocityHarness(library:library,mode:"water"),motor=task.character!,world=motor.world
        task.waterEdge=1470;task.actorHeading=Float(Double.pi/2);task.heading=task.actorHeading;task.swimHeadingTarget=task.actorHeading
        if underwater {motor.reset(feet:SIMD3(1480,0,90),grounded:false);task.cameraPitch = -0.4}
        let start=SIMD3<Float>(1482,100,0),body=world.addBody(kind:.kinematicPosition,position:start)!
        let wall=world.addBox(halfExtents:SIMD3(0.1,20,10),body:body)!
        world.setColliderGroups(wall,collision:0x0087ffff,solver:0xffffffff);world.setColliderQueryMetadata(wall,surface:2,material:0)
        motor.otherColliders=[wall];world.step()
        var elapsed=0.0,contacts=0
        let prior=world.beforeStep
        world.beforeStep={[weak motor,weak world]dt in
            prior?(dt);elapsed += dt
            guard let motor,let world else{return}
            contacts += motor.motor.pressed.filter{$0.body==body}.count
            if world.bodyState(body) != nil {world.setNextKinematicPose(body,position:start+SIMD3(speed*Float(elapsed),0,0))}
        }
        for _ in 0..<4*hz {
            _=task.registeredSwimFrame(1/Double(hz))
            if contacts>0 {break}
        }
        precondition(contacts>0 && task.swimController.on && task.swimController.under==underwater && task.health==100,"Swimmer did not pressure the registered body in the expected state")
        world.removeBody(body);world.step()
        var first:Double?
        for _ in 0..<4 where first==nil {_=task.registeredSwimFrame(1/Double(hz),record:{dt,motion in if first==nil{first=Double(motion.displacement.x)/dt}})}
        let differs=first!>Double(speed)+0.4 || (speed>0 && first!<Double(speed)-0.2)
        if differs {differences += 1}
        rows.append(["task":"swim","underwater":underwater,"hz":hz,"bodySpeed":speed,"actualPressureEvents":contacts,"firstRequestedSpeedAfterClearance":first!,"differs":differs])
    }}}
    try JSONSerialization.data(withJSONObject:["status":differences>0 ? "ACTUAL_LATENT_REGISTERED_BODY_MOMENTUM":"PASS","cases":rows,"differences":differences,"scope":"Actual renderer/flight/swim/CLP/controller/Rapier registered-body pressure. Authored kinematic body trajectory, initial flight velocity/water placement and barrier removal. No native state mutation after setup, no driving-physics/mass/retail/rendered-App/socket/hardware claim."],options:[.prettyPrinted,.sortedKeys]).write(to:output)
    precondition(differences==0,"Registered body released an old task-owned impulse")
    print("PASS \(rows.count) actual registered-body relative-contact contexts")
 }
}
