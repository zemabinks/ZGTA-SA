// SPDX-License-Identifier: AGPL-3.0-only
@main enum ForwardJumpSmoke {
 static func main() throws {
  let root=URL(fileURLWithPath:CommandLine.arguments[1])
  let output=URL(fileURLWithPath:CommandLine.arguments[2])
  let legacy=CommandLine.arguments.dropFirst(3).contains("legacy")
  let momentumBefore=CommandLine.arguments.dropFirst(3).contains("momentum-before")
  var rows=[[String:Any]](),differences=0
  var momentumDifferences=0
  var takeoffs = [[String:Any]](), landings = [[String:Any]]()
  var assistance = [[String:Any]]()
  #if INSTALLED_PLAYER_MODE
  if !legacy {
   for mode in [NativeInstalledPlayerMode.offline, .classicMultiplayer, .hostedMultiplayer] {
    let classic = mode != .hostedMultiplayer
    let interrupted = try ClimbRuntimeHarness(root:root, top:0.1, depth:2)
    interrupted.installedPlayerMode = mode
    let walker = interrupted.character!
    walker.reset(feet:[50,0,0],active:true,grounded:true)
    for delay in [0,5] {
     interrupted.jump()
     precondition(interrupted.footLaunchRemaining != nil, "Jump was never queued")
     for _ in 0..<delay { _ = interrupted.frame(1.0/60) }
     interrupted.cancelGameplayInput()
     for _ in 0..<30 { _ = interrupted.frame(1.0/60) }
     precondition(interrupted.firstLaunch == nil && walker.state.grounded && interrupted.footLaunchRemaining == nil,
                  "Revoking input during wind-up produced an unrequested jump")
    }
    interrupted.jump()
    for _ in 0..<40 {
     _ = interrupted.frame(1.0/60)
     if interrupted.firstLaunch != nil { break }
    }
    precondition(!walker.state.grounded && walker.state.rising > 0, "New input failed after cancellation")
    let atLaunch = walker.state.feet.z
    interrupted.cancelGameplayInput()
    _ = interrupted.frame(1.0/60)
    precondition(!walker.state.grounded && walker.state.feet.z > atLaunch, "Input cancellation erased an existing airborne trajectory")

    for heldAtContact in [false, true] {
     let task = try ClimbRuntimeHarness(root:root, top:0.1, depth:2)
     task.installedPlayerMode = mode
     task.character!.reset(feet:[50,0,0],active:true,grounded:true)
     let dt = 1.0 / 60
     task.pendingSprintTap = true
     for _ in 0..<45 { _ = task.frame(dt, forward:1, running:true) }
     task.jump()
     var contact = false
     for _ in 0..<240 {
      if task.character!.state.grounded && task.footAirTime > 0 {
       _ = task.frame(dt, forward:1, running:heldAtContact)
       guard let pose = task.footAnimationFrame?.blends.first(where: { $0.clip == "ped/jump_land" }) else {
        preconditionFailure("No moving landing in \(mode)")
       }
       var expectedRate:Double=heldAtContact || !classic ? 2:1
       #if ORIGINAL_LANDING_BODY_RATE
       if classic {expectedRate=heldAtContact ? 2.010526418685913:1.0052632093429565}
       #endif
       let expectedTime = dt*expectedRate
       precondition(abs(pose.time - expectedTime) < 1e-8 && task.footSprintPace >= 1,
                    "Landing speed for \(mode), held=\(heldAtContact), time=\(pose.time), pace=\(task.footSprintPace)")
       landings.append(["mode":String(describing:mode), "heldAtContact":heldAtContact,
                        "clip":pose.clip, "clipTime":pose.time, "expectedTime":expectedTime, "weight":pose.weight])
       contact = true
       break
      }
      _ = task.frame(dt, forward:1, running:true)
     }
     precondition(contact, "Jump never reached ground contact")
    }
    // Authored witnesses straddle the original 5 m/s target, including
    // the observed approximately5.875 m/s takeoff and a two-axis vector.
    // Explicit outcomes avoid copying the production comparison into the gate.
    for (incomingGTA, support, runWeight, sprintWeight, originalRetains) in [
     (SIMD2(2.0, 0), false, 0.0, 0.0, false),
     (SIMD2(4.9, 0), false, 0.0, 0.0, false),
     (SIMD2(5.1, 0), false, 0.0, 0.0, true),
     (SIMD2(5.875, 0), false, 0.0, 0.0, true),
     (SIMD2(-3.6, -3.6), false, 0.0, 0.0, true),
     (SIMD2(15.7, 0), false, 0.0, 0.0, true),
     (SIMD2(15.9, 0), false, 0.0, 0.0, true),
     (SIMD2(-19.0, -9), false, 0.0, 0.0, true),
     (SIMD2(22.0, 0), true, 0.0, 0.0, false),
     (SIMD2(0.0, 0), false, 0.75, 0.0, false),
     (SIMD2(0.0, 0), false, 1.0, 0.4, false),
     (SIMD2(0.0, 0), false, 1.0, 1.0, false)
    ] {
     let task = try ClimbRuntimeHarness(root:root, top:0.1, depth:2)
     task.installedPlayerMode = mode
     let character = task.character!
     character.reset(feet:[50,0,0], active:true, grounded:true)
     _ = character.update(delta:1.0/60, displacement:[Float(incomingGTA.x/60),Float(incomingGTA.y/60),0], geometryReady:true)
     let incoming = SIMD2(character.currentVelocity.x, -character.currentVelocity.z)
     precondition(simd_distance(incoming,incomingGTA)<0.02 && character.state.grounded)
     character.takeSupportVelocity = { jump in jump && support ? [3,0] : nil }
     var gait = NativeFootAnimation.Input()
     gait.ratio = 1 + runWeight
     gait.sprint = sprintWeight > 0
     _ = task.footAnimator!.update(delta:sprintWeight/5, input:gait)
     task.footLaunchRemaining = 0
     _ = task.frame(1.0/60)
     guard let launch = task.firstLaunch else { preconditionFailure("Expected a committed jump") }
     var pcSpeed = sprintWeight > 0 ? 8.5 + 2.5*sprintWeight : 5 + 3.5*runWeight
     #if ORIGINAL_JUMP_BODY
     // Independently calculated fat0/muscle0 stock multiplier, not the
     // production helper. Float32 storage differences fit this carrier's
     // existing root/contact tolerance; the separate numeric gate is exact.
     pcSpeed *= 191.0/190
     precondition(abs(launch.z-(classic ? 6.103383377194405:6.07))<0.000001,"Wrong world-owned jump impulse")
     #endif
     let hostedSprint = max(0, sprintWeight - 5.0/60)
     let hostedSpeed = hostedSprint > 0 ? 8.5 + 2.5*hostedSprint : 5
     let retainsMomentum = classic && originalRetains
     let expected = retainsMomentum ? incoming : SIMD2(support ? 3 : 0, classic ? pcSpeed : hostedSpeed)
     let mismatch = simd_distance(SIMD2(launch.x,launch.y),expected)>=0.11
     if mismatch {
      momentumDifferences += 1
      precondition(momentumBefore,"Wrong original launch momentum for incoming \(incomingGTA), mode=\(mode): \(launch) expected \(expected)")
     }
     takeoffs.append(["mode":String(describing:mode),"carrier":support,"incoming":[incoming.x,incoming.y],
                      "run":runWeight,"sprint":sprintWeight,"expected":[expected.x,expected.y],
                      "actual":[launch.x,launch.y],"differs":mismatch])
    }
   }
  }
  #endif
  #if INSTALLED_PLAYER_MODE && ORIGINAL_AIR_ASSIST_BUDGET
  if !legacy {
   for mode in [NativeInstalledPlayerMode.offline,.classicMultiplayer,.hostedMultiplayer] {
    let task=try ClimbRuntimeHarness(root:root,top:0.1,depth:2)
    task.installedPlayerMode=mode
    precondition(task.world.setOriginalGravityProfile(true) && task.world.setLegacyGravity(0))
    let walker=task.character!;walker.reset(feet:[50,0,0],active:true,grounded:true)
    task.actorHeading=0;task.heading=0;task.footLocomotion.reset(heading:0)
    task.footLaunchRemaining=0
    for _ in 0..<97 {_=task.frame(1/60)}
    precondition(task.firstLaunch != nil && !walker.state.grounded && task.climb==nil)
    let original=mode != .hostedMultiplayer,before=task.footJumpMinimum
    precondition(original ? abs(before)<1e-10:abs(before-1)<1e-10,"Unassisted original flight spent the minimum-force budget")
    let position=SwiftRapierWorld.gtaToRapier(walker.state.feet)+SIMD3(0,10,-2)
    let wall=task.world.addBox(halfExtents:SIMD3(3,30,0.15),position:position)!
    task.world.setColliderGroups(wall,collision:0x0087ffff,solver:0xffffffff)
    task.world.setColliderQueryMetadata(wall,surface:2,material:17)
    var correctionFrame:Int?
    for frame in 0..<90 {
     _=task.frame(1/60)
     if original && task.footJumpMinimum>before+1e-10 {correctionFrame=frame;break}
     if !original && frame==60 {break}
    }
    precondition(!walker.state.grounded && task.climb==nil,"Authored late wall replaced the air task")
    if original {precondition(correctionFrame != nil && task.footJumpMinimum<0.1,"Real late wall contact did not acquire retained assistance")}
    else {precondition(abs(task.footJumpMinimum-before)<1e-10,"Hosted air acquired original assistance lifetime")}
    assistance.append(["mode":String(describing:mode),"unassistedTicks":97,"beforeWall":before,"afterWall":task.footJumpMinimum,"correctionFrame":correctionFrame.map{$0 as Any} ?? NSNull()])
   }
  }
  #endif
  for hz in [15,30,60,120,144] {
   for angle in [0.0,Double.pi/2,Double.pi,-Double.pi/2] {
    for kind in ["open","front-beam","rear-beam","disabled-beam","high-beam","vehicle-beam","ped-beam"] {
     let task=try ClimbRuntimeHarness(root:root,top:0.1,depth:2)
     task.footLaunchRemaining=nil
     let feet=SIMD3<Float>(50,0,0)
     task.character!.reset(feet:feet,active:true,grounded:true)
     task.actorHeading=Float(angle);task.heading=Float(angle);task.footLocomotion.reset(heading:angle)
     let forward=SIMD3<Float>(Float(sin(angle)),0,Float(-cos(angle)))
     let origin=SwiftRapierWorld.gtaToRapier(feet)
     if kind != "open" {
      let height:Float=kind == "high-beam" ? 3.5:1.85
      let direction:Float=kind == "rear-beam" ? -1:1
      let position=origin+forward*(0.48*direction)+SIMD3(0,height,0)
      let rotation=simd_quatf(angle:Float(-angle),axis:SIMD3(0,1,0))
      let body=kind == "vehicle-beam" ? task.world.addBody(kind:.kinematicPosition,position:position,rotation:rotation):nil
      let beam=task.world.addBox(halfExtents:SIMD3(2,0.025,0.035),body:body,position:body == nil ? position:.zero,rotation:body == nil ? rotation:simd_quatf(ix:0,iy:0,iz:0,r:1))!
      task.world.setColliderGroups(beam,collision:0x0087ffff,solver:0xffffffff)
      task.world.setColliderQueryMetadata(beam,surface:2,material:kind == "ped-beam" ? 62:17)
      if body != nil {task.character!.otherColliders.insert(beam)}
      if kind == "disabled-beam" {task.world.setCollider(beam,enabled:false)}
      // Removed only after the actual launch query/motion is observed.
      // This authored boundary isolates in-air force from later beam contact.
      task.launchBeam=beam
     }
     task.world.step()
     let excluded:Set<UInt64>=[task.character!.queries.walker,task.character!.queries.probe]
     let forwardHits=task.world.sphereIntersections(center:origin+forward*0.25+SIMD3(0,1.85,0),radius:0.25,flags:8,excludingColliders:excluded).filter{$0.material != 62}
     let expectVertical=kind == "front-beam" || kind == "vehicle-beam"
     precondition(!forwardHits.isEmpty == expectVertical,"Forward-sphere fixture geometry did not match its control")
     precondition(task.character!.hasJumpClearance(feet:feet),"The separate raised body clearance must remain free")
     task.jump()
     precondition(task.footLaunchRemaining != nil,"Actual input did not start its actual original CLP launch")
     for _ in 0..<hz {
      _=task.frame(1/Double(hz))
      if task.launchMotorRows.count>=8 {break}
     }
     precondition(task.climb==nil,"This is an unaccepted ledge, not a rooted climb task")
     guard let launch=task.firstLaunch,let clips=task.firstLaunchClips else{preconditionFailure("No actual first launch tick")}
     precondition(task.launchMotorRows.count>=8)
     let speed=hypot(launch.x,launch.y)
     let velocityCorrect=expectVertical ? speed<0.000001:speed>4.9
     let poseCorrect=expectVertical ? clips.contains("ped/climb_jump") && !clips.contains("ped/jump_glide"):clips.contains("ped/jump_glide") && !clips.contains("ped/climb_jump")
     let profile=Array(task.launchMotorRows.prefix(8))
     let expectedAcceleration=expectVertical ? 13.0:20.0
     var forceCorrect=true
     for index in 1..<profile.count {
      // Keep the already-tested motor's velocity drag. This gate verifies
      // which task force reaches it, not a drag-free substitute trajectory.
      let expectedVelocity=NativeCharacterMotor.gravity(profile[index-1][1],1/60,acceleration:expectedAcceleration)
      forceCorrect = forceCorrect && abs(profile[index][1]-expectedVelocity)<0.000000001
     }
     precondition(abs(launch.z-6.07)<0.000001,"Unrelated vertical launch impulse changed")
     if !expectVertical {precondition(velocityCorrect && poseCorrect && forceCorrect,"Normal launch control changed")}
     let differs = !velocityCorrect || !poseCorrect || !forceCorrect
     if differs{differences += 1}
     var retirement="normal-second-jump"
     if kind == "front-beam" {
      // Health is an authored server-acknowledgement boundary in this CPU
      // carrier. The actual foot task must stop the upward assist on death.
      retirement="death"
      task.health=0
      let start=task.launchMotorRows.count
      for _ in 0..<hz {
       _=task.frame(1/Double(hz))
       if task.launchMotorRows.count>=start+4 {break}
      }
      for index in start..<task.launchMotorRows.count {
       let expected=NativeCharacterMotor.gravity(task.launchMotorRows[index-1][1],1/60,acceleration:20)
       precondition(abs(task.launchMotorRows[index][1]-expected)<0.000000001,"Dead foot owner retained obstacle-jump assistance")
      }
     } else {
      for _ in 0..<(5*hz) {
       let state=task.frame(1/Double(hz))
       if state.grounded && task.footAirTime==0 && task.footAnimator?.busy==false {break}
      }
      precondition(task.character!.state.grounded && task.footAirTime==0 && task.footAnimator?.busy==false,"Jump did not complete its actual landing task")
      task.firstLaunch=nil;task.firstLaunchClips=nil;task.launchMotorRows=[]
      task.jump()
      precondition(task.footLaunchRemaining != nil,"Normal second jump did not accept actual input")
      for _ in 0..<hz {
       _=task.frame(1/Double(hz))
       if task.launchMotorRows.count>=4 {break}
      }
      guard let second=task.firstLaunch,let secondClips=task.firstLaunchClips else{preconditionFailure("No normal second launch")}
      precondition(hypot(second.x,second.y)>4.9 && secondClips.contains("ped/jump_glide") && !secondClips.contains("ped/climb_jump"),"Obstacle-jump pose or velocity leaked into a normal second jump")
      for index in 1..<task.launchMotorRows.count {
       let expected=NativeCharacterMotor.gravity(task.launchMotorRows[index-1][1],1/60,acceleration:20)
       precondition(abs(task.launchMotorRows[index][1]-expected)<0.000000001,"Obstacle-jump assistance leaked past normal landing/relaunch")
      }
     }
     rows.append(["hz":hz,"heading":angle,"kind":kind,"forwardSphereHits":forwardHits.count,"expectedObstacleJump":expectVertical,"actualInitialHorizontalSpeed":speed,"actualVerticalLaunch":launch.z,"actualLaunchClips":clips,"actualMotorRows":profile,"velocityCorrect":velocityCorrect,"poseCorrect":poseCorrect,"forceCorrect":forceCorrect,"retirement":retirement,"retirementChecked":true,"differs":differs])
    }
   }
  }
  let report:[String:Any]=["status":differences+momentumDifferences>0 ? "ACTUAL_NATIVE_FORWARD_JUMP_DIFFERENCES":"PASS","cases":rows,"momentum":takeoffs,"landings":landings,"assistance":assistance,"differences":differences,"momentumDifferences":momentumDifferences,"scope":"Actual byte-preserved Renderer, local original CLP, native controller/motor and Rapier. Authored beam removal isolates later gravity; a separate zero-gravity flight/late-wall scenario exercises assistance ownership. Original-binary analysis qualifies the squared momentum comparison; no original-PC timing, complete collision policy, normal App, hardware or full1:1 acceptance."]
  try JSONSerialization.data(withJSONObject:report,options:[.prettyPrinted,.sortedKeys]).write(to:output)
  print("Actual forward jump:",rows.count,"cases;",differences,"differences")
  precondition(differences==(legacy ? 40:0),"Unexpected actual-owner result")
  precondition(momentumDifferences==(momentumBefore ? 8:0),"Unexpected original-momentum witness result")
  exit(differences+momentumDifferences>0 ? 42:0)
 }
}
