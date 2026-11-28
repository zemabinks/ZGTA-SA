// SPDX-License-Identifier: AGPL-3.0-only
// Actual movement/support owners; platform motion and delivery of gravity are
// authored environment inputs. No actor pose/velocity injection after setup.
@main enum JumpContextSmoke {
 static func main() throws {
  let root=URL(fileURLWithPath:CommandLine.arguments[1]),output=URL(fileURLWithPath:CommandLine.arguments[2])
  let historicalGravity=CommandLine.arguments.last=="gravity-before"
  var supportRows=[[String:Any]](),gravityRows=[[String:Any]](),gravityDifferences=0
  for context in ["ordinary","obstacle","turning","accelerating","static"] {for hz in [15,30,60,120,144] {
   let task=try ClimbRuntimeHarness(root:root,top:0.1,depth:2);task.footLaunchRemaining=nil
   let body=task.world.addBody(kind:.kinematicPosition,position:SIMD3(50,2,0))!
   let collider=task.world.addBox(halfExtents:SIMD3(3,0.2,3),body:body)!
   task.world.setColliderGroups(collider,collision:0x0087ffff,solver:0xffffffff)
   task.world.setColliderQueryMetadata(collider,surface:2,material:63)
   task.carrierBody=body;task.supportLinear=SIMD3(context=="static" ? 0:6,0,0)
   task.supportSpin=SIMD3(0,context=="turning" ? 0.4:0,0)
   if context=="obstacle" {
    let beam=task.world.addBox(halfExtents:SIMD3(2,0.025,0.035),body:body,position:SIMD3(0,2.07,-0.48))!
    task.world.setColliderGroups(beam,collision:0x0087ffff,solver:0xffffffff)
    task.world.setColliderQueryMetadata(beam,surface:2,material:17);task.launchBeam=beam
   }
   task.supportScene.otherColliders=[collider];task.synchronizeMovingSupport();task.configureSupportForTest()
   var x:Float=50,yaw=0.0,accelerated=false,firstIntegratedDifference:Double?
   var priorPhysicsFeet=SIMD3<Float>.zero,contactShift=SIMD3<Float>.zero
   var firstPublished:SIMD3<Float>?
   let previous=task.world.beforeStep
   task.world.beforeStep = {[unowned task] delta in
    previous?(delta);let feet=task.character!.state.feet
    if firstIntegratedDifference != nil,firstPublished==nil {firstPublished=SwiftRapierWorld.rapierToGTA(SIMD3<Float>(task.character!.currentVelocity))}
    if let first=task.firstLaunch,firstIntegratedDifference==nil {
     let contact=task.firstLaunchContact!,velocity=(feet-contact)*60
     firstIntegratedDifference=hypot(Double(velocity.x)-first.x,Double(velocity.y)-first.y)
     contactShift=contact-priorPhysicsFeet
    }
    priorPhysicsFeet=feet
    if context=="accelerating",!accelerated,let remaining=task.footLaunchRemaining,remaining<2.0/60 {
     task.supportLinear.x=12;accelerated=true
    }
    x += Float(task.supportLinear.x/60);yaw += task.supportSpin.y/60
    precondition(task.world.setNextKinematicPose(body,position:SIMD3(x,2,0),rotation:simd_quatf(angle:Float(yaw),axis:SIMD3(0,1,0))))
   }
   task.character!.reset(feet:SIMD3(context=="turning" ? 51:50,0,2.22),active:true,grounded:false)
   priorPhysicsFeet=task.character!.state.feet
   for _ in 0..<(hz/2){_=task.frame(1/Double(hz))}
   precondition(task.movingSupport!.riding && task.character!.state.grounded,"Support was not admitted")
   var priorDrawn=task.character!.supportFeet ?? task.character!.presentationFeet
   task.jump();var captured=false,maximumBackwardDraw=0.0
   for _ in 0..<(2*hz) {
    _=task.frame(1/Double(hz));let drawn=task.character!.supportFeet ?? task.character!.presentationFeet
    maximumBackwardDraw=max(maximumBackwardDraw,Double(priorDrawn.x-drawn.x));priorDrawn=drawn
    guard let launch=task.firstLaunch,task.footAirTime>0.2,!task.character!.state.grounded else{continue}
    let actual=SwiftRapierWorld.rapierToGTA(SIMD3<Float>(task.character!.currentVelocity)),owned=task.footAirVelocity
    let difference=hypot(Double(actual.x)-owned.x,Double(actual.y)-owned.y)
    guard let firstPublished else{preconditionFailure("First publication not observed")}
    let publicationDifference=hypot(Double(firstPublished.x)-launch.x,Double(firstPublished.y)-launch.y)
    precondition(publicationDifference<0.01,"First airborne publication retained the supported contact relocation")
    precondition(difference<0.01,"Separate support motion bypassed the airborne owner")
    precondition(firstIntegratedDifference != nil && firstIntegratedDifference!<0.01,"First force integration applied relative carry twice")
    precondition(maximumBackwardDraw<0.02,"Support-to-air presentation snapped backwards")
    precondition(!task.movingSupport!.riding,"Jump retained the support attachment")
    if context=="obstacle" {
     precondition(task.firstLaunchClips?.contains("ped/climb_jump")==true && simd_length(owned)<0.01,"Obstacle jump retained horizontal support velocity")
    }else{
     let h=Double(task.firstLaunchHeading!),expected=SIMD2(sin(h),cos(h))*5+SIMD2(task.supportLinear.x,-task.supportLinear.z)
     let velocity=SIMD2(launch.x,launch.y),cross=velocity.x*expected.y-velocity.y*expected.x
     precondition(abs(cross)<0.001 && simd_length(velocity)>0.9*simd_length(expected) && simd_length(velocity)<=simd_length(expected),"Launch did not inherit the linear entity velocity before ordinary drag")
    }
    supportRows.append(["context":context,"hz":hz,"firstPublished":[firstPublished.x,firstPublished.y,firstPublished.z],"firstLaunch":[launch.x,launch.y,launch.z],"publicationDifference":publicationDifference,"ownedVelocity":[owned.x,owned.y],"publishedVelocity":[actual.x,actual.y,actual.z],"difference":difference,"firstIntegratedDifference":firstIntegratedDifference!,"contactShift":[contactShift.x,contactShift.y,contactShift.z],"maximumBackwardDraw":maximumBackwardDraw]);captured=true;break
   }
   precondition(captured,"Actual jump did not reach the comparison phase")
  }}
  for raw:Float? in [nil,0.008,0.004,0,-0.004] {for hz in [15,30,60,120,144] {
   let task=try ClimbRuntimeHarness(root:root,top:0.1,depth:2);task.footLaunchRemaining=nil
   task.character!.reset(feet:SIMD3(50,0,0),active:true,grounded:true)
   let beam=task.world.addBox(halfExtents:SIMD3(2,0.025,0.035),position:SIMD3(50,1.85,-0.48))!
   task.world.setColliderGroups(beam,collision:0x0087ffff,solver:0xffffffff)
   task.world.setColliderQueryMetadata(beam,surface:2,material:17);task.launchBeam=beam;task.world.step()
   var changed=false,launchRising=0.0,captured=false
   let previous=task.world.beforeStep
   task.world.beforeStep = {[unowned task] delta in
    previous?(delta)
    if task.firstLaunch != nil,!changed {precondition(task.world.setLegacyGravity(raw));changed=true;launchRising=task.character!.motor.rising}
   }
   task.jump()
   for _ in 0..<(2*hz) {
    _=task.frame(1/Double(hz))
    guard changed,task.footAirTime>0.2,task.footAnimator!.climbJumpActive,!task.character!.state.grounded else{continue}
    let base=task.world.legacyGravityAcceleration ?? 20,expected=base*0.65,actual=task.character!.motor.gravityAcceleration
    let differs=abs(actual-expected)>0.00001
    if differs{gravityDifferences += 1}
    if !historicalGravity {
     precondition(!differs,"Obstacle assistance did not scale with active gravity")
     if raw==0 {precondition(task.character!.motor.rising<=launchRising,"Zero gravity acquired extra upward acceleration")}
    }
    gravityRows.append(["gravity":raw.map{Double($0)as Any} ?? NSNull(),"hz":hz,"expectedAcceleration":expected,"actualAcceleration":actual,"launchRising":launchRising,"rising":task.character!.motor.rising,"differs":differs]);captured=true;break
   }
   precondition(captured,"Actual obstacle-jump gravity phase was not reached")
  }}
  var fallRows=[[String:Any]]()
  for height:Float in [3.5,4.1,4.4,4.7,5.5] {for hz in [15,30,60,120,144] {
   let task=try ClimbRuntimeHarness(root:root,top:0.1,depth:2);task.footLaunchRemaining=nil
   task.character!.reset(feet:SIMD3(50,0,height),active:true,grounded:false)
   for _ in 0..<hz {_=task.frame(1/Double(hz));if task.fallQuery != nil{break}}
   guard var row=task.fallQuery else{preconditionFailure("Actual falling phase not reached")}
   precondition((row["expectedFall"]as!Bool)==(row["actualFall"]as!Bool),"Fall selector queried from feet instead of the CPed root")
   precondition((row["actualClips"]as![String]).contains("ped/fall_fall")==row["expectedFall"]as!Bool,"Fall classification did not select its original animation")
   row["height"]=height;row["hz"]=hz;fallRows.append(row)
  }}
  precondition(fallRows.count==25)
  var walkoffRows=[[String:Any]]()
  for context in ["linear","turning","accelerating","static"] {for hz in [15,30,60,120,144] {
   let task=try ClimbRuntimeHarness(root:root,top:0.1,depth:2);task.footLaunchRemaining=nil
   let body=task.world.addBody(kind:.kinematicPosition,position:SIMD3(50,2,0))!
   let collider=task.world.addBox(halfExtents:SIMD3(3,0.2,3),body:body)!
   task.world.setColliderGroups(collider,collision:0x0087ffff,solver:0xffffffff)
   task.world.setColliderQueryMetadata(collider,surface:2,material:63)
   task.carrierBody=body;task.supportLinear=SIMD3(context=="static" ? 0:6,0,0)
   task.supportSpin=SIMD3(0,context=="turning" ? 0.4:0,0)
   task.supportScene.otherColliders=[collider];task.synchronizeMovingSupport();task.configureSupportForTest()
   var x:Float=50,yaw=0.0,moving=false
   let previous=task.world.beforeStep
   task.world.beforeStep = {[unowned task] delta in
    previous?(delta)
    if context=="accelerating",moving{task.supportLinear.x=12}
    x += Float(task.supportLinear.x/60);yaw += task.supportSpin.y/60
    precondition(task.world.setNextKinematicPose(body,position:SIMD3(x,2,0),rotation:simd_quatf(angle:Float(yaw),axis:SIMD3(0,1,0))))
   }
   task.character!.reset(feet:SIMD3(50,0,2.22),active:true,grounded:false)
   for _ in 0..<(hz/2){_=task.frame(1/Double(hz))}
   precondition(task.movingSupport!.riding && task.character!.state.grounded)
   moving=true;var captured=false
   for _ in 0..<(4*hz) {
    let state=task.frame(1/Double(hz),forward:1)
    guard !task.movingSupport!.riding,!state.grounded,task.footAirTime>0.2 else{continue}
    let actual=SwiftRapierWorld.rapierToGTA(SIMD3<Float>(task.character!.currentVelocity)),owned=task.footAirVelocity
    let difference=hypot(Double(actual.x)-owned.x,Double(actual.y)-owned.y)
        precondition(difference<0.01,"Natural support departure retained separate undamped motion")
    precondition(task.firstLaunch==nil,"Walkoff must not inject a jump")
    walkoffRows.append(["context":context,"hz":hz,"feet":[state.feet.x,state.feet.y,state.feet.z],"ownedVelocity":[owned.x,owned.y],"publishedVelocity":[actual.x,actual.y,actual.z],"difference":difference]);captured=true;break
   }
   precondition(captured,"Actual walkoff did not reach its airborne comparison phase")
  }}
  precondition(walkoffRows.count==20)
  let result:[String:Any]=["status":historicalGravity ? "EXPECTED_GRAVITY_DIFFERENCES":"PASS","supportCases":supportRows,"walkoffCases":walkoffRows,"fallCases":fallRows,"gravityCases":gravityRows,"gravityDifferences":gravityDifferences,"scope":"Actual selected Renderer foot/support callbacks, original CLP, complete native moving-support scene, motor and Rapier. Authored platform motion, initial placement, beam removal after admission and delivery of gravity changes. First integration uses the actual synchronized launch contact, separate from frame-average publication. No normal App, complete vehicle handling, socket, retail timing or1:1 claim."]
  try JSONSerialization.data(withJSONObject:result,options:[.prettyPrinted,.sortedKeys]).write(to:output)
  precondition(supportRows.count==25 && gravityRows.count==25 && gravityDifferences==(historicalGravity ? 15:0),"Unexpected context coverage or gravity differences")
  print("PASS",supportRows.count,"support and",gravityRows.count,"gravity contexts and",fallRows.count,"fall-root and",walkoffRows.count,"natural-departure contexts;",gravityDifferences,"expected differences")
  if historicalGravity{exit(42)}
 }
}
