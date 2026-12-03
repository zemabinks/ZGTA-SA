// SPDX-License-Identifier: AGPL-3.0-only
// Actual local owners and actual remote receiver; snapshot delivery is authored.
@main enum ObstacleJumpSyncSmoke {
 static func main() throws {
  let root=URL(fileURLWithPath:CommandLine.arguments[1]),output=URL(fileURLWithPath:CommandLine.arguments[2])
  let historical=CommandLine.arguments.last == "historical",marker="ped/climb_jump/o/0"
  var rows=[[String:Any]](),snapshots=[[String:Any]](),differences=0,checks=0
  func check(_ condition:Bool,_ message:String){precondition(condition,message);checks += 1}
  for hz in [15,30,60,120,144] {
   let task=try ClimbRuntimeHarness(root:root,top:0.1,depth:2)
   task.footLaunchRemaining=nil;task.character!.reset(feet:SIMD3(50,0,0),active:true,grounded:true)
   let beam=task.world.addBox(halfExtents:SIMD3(2,0.025,0.035),position:SIMD3(50,1.85,-0.48))!
   task.world.setColliderGroups(beam,collision:0x0087ffff,solver:0xffffffff)
   task.world.setColliderQueryMetadata(beam,surface:2,material:17);task.launchBeam=beam;task.world.step()
   let remote=NativeRemoteFootAnimation(library:task.skeletalLibrary!,style:NativeFootAnimationStyle(),weapons:task.footWeaponDefinitions,random:{0.37})
   var state=NativeRemoteFootAnimation.Snapshot();state.weapon=task.equippedWeapon
   _=remote.update(at:0,active:true,snapshot:state)
   task.jump();var captured=false,sent=false
   for index in 0..<(3*hz) {
    let physics=task.frame(1/Double(hz)),time=Double(index+1)/Double(hz)
    state.position=SIMD3<Double>(physics.feet);state.heading=Double(task.actorHeading)
    state.velocity=SIMD3<Double>(SwiftRapierWorld.rapierToGTA(SIMD3<Float>(task.character!.currentVelocity)))
    state.movement=task.footLocomotion.reportedRatio;state.airborne=task.footWireAirborne
    state.action=task.footWireAction;state.script=task.footWireAnimation
    let actual=remote.update(at:time,active:true,snapshot:state)!
    sent = sent || state.script == marker
    snapshots.append(["hz":hz,"time":time,"position":[state.position.x,state.position.y,state.position.z],
      "velocity":[state.velocity.x,state.velocity.y,state.velocity.z],"heading":state.heading,
      "movement":state.movement,"airborne":state.airborne,"action":state.action,
      "script":state.script.map{$0 as Any} ?? NSNull(),"life":state.life])
    if !captured,let local=task.footAnimationFrame?.blends.first(where:{$0.clip=="ped/climb_jump" && $0.weight>0.5}),local.time>0.2,state.airborne {
     let clips=actual.blends.filter{$0.weight>0}.map(\.clip),differs = !clips.contains("ped/climb_jump")
     if differs{differences += 1}
     check(state.action==0,"Airborne obstacle jump became a rooted ledge action")
     if !historical {
      check(state.script==marker,"Actual sender did not publish the obstacle jump")
      check(remote.animator.tagged==nil,"Remote airborne jump acquired a generic script owner")
     }
     rows.append(["hz":hz,"localClip":local.clip,"actualAction":state.action,
       "actualScript":state.script.map{$0 as Any} ?? NSNull(),"actualRemoteClips":clips,"differs":differs]);captured=true
    }
   }
   check(captured,"Actual obstacle-jump comparison phase was not reached")
   check(!state.airborne && task.character!.state.grounded,"Actual jump did not return to the floor")
   check(state.script==nil && remote.animator.tagged==nil,"Landing retained an airborne wire/script owner")
   if !historical {check(sent,"No actual obstacle-jump marker was observed")}

   // An ordinary jump must keep the existing inferred remote air animation.
   let normal=try ClimbRuntimeHarness(root:root,top:0.1,depth:2)
   normal.footLaunchRemaining=nil;normal.character!.reset(feet:SIMD3(50,0,0),active:true,grounded:true)
   normal.jump();var ordinaryAir=false
   for _ in 0..<(2*hz) {
    _=normal.frame(1/Double(hz));ordinaryAir = ordinaryAir || normal.footWireAirborne
    check(normal.footWireAnimation==nil,"Ordinary jump published an obstacle marker")
   }
   check(ordinaryAir,"Ordinary jump control did not become airborne")
   // Preserve independently requested scripts, including the same original
   // clip under a different tag; only the exact reserved marker is airborne.
   _=normal.footAnimator!.act("ped/handsup",loop:true,tag:"ped/handsup/l/7")
   check(normal.footWireAnimation=="ped/handsup/l/7","Existing script publication changed")
   normal.health=0;check(normal.footWireAnimation==nil,"Death retained a script/obstacle publication")
   normal.health=100;normal.originalCoughing=true
   check(normal.footWireAnimation==nil,"A higher-priority coughing action leaked an animation marker")
   let manual=NativeRemoteFootAnimation(library:task.skeletalLibrary!,style:NativeFootAnimationStyle(),weapons:task.footWeaponDefinitions,random:{0.37})
   var authored=NativeRemoteFootAnimation.Snapshot();authored.script="ped/climb_jump/o/1"
   _=manual.update(at:0,active:true,snapshot:authored)
   _=manual.update(at:0.2,active:true,snapshot:authored)
   check(manual.animator.tagged==authored.script,"An ordinary manual script was consumed as the reserved marker")
   if !historical {
    for context in ["grounded","riding","dead"] {
     let receiver=NativeRemoteFootAnimation(library:task.skeletalLibrary!,style:NativeFootAnimationStyle(),weapons:task.footWeaponDefinitions,random:{0.37})
     var stale=NativeRemoteFootAnimation.Snapshot();stale.script=marker
     stale.airborne=context != "grounded";stale.riding=context == "riding";stale.life=context == "dead" ? 0:100
     _=receiver.update(at:0,active:true,snapshot:stale)
     let frame=receiver.update(at:0.2,active:true,snapshot:stale)!
     check(receiver.animator.tagged==nil,"Stale marker became a rooted/manual task")
     check(!frame.blends.contains{$0.clip=="ped/climb_jump" && $0.weight>0},"Stale marker survived its movement owner")
    }
   }
  }
  let result:[String:Any]=["status":historical ? "EXPECTED_PREVIOUS_DIFFERENCES":"PASS","cases":rows,"differences":differences,"checks":checks,"snapshots":snapshots,
    "scope":"Actual local Renderer/CLP/motor/Rapier and production wire getters feed the complete actual native remote receiver. Authored snapshot delivery and beam removal after admission; no socket, rendered browser, original-PC or physical-device claim."]
  try JSONSerialization.data(withJSONObject:result,options:[.prettyPrinted,.sortedKeys]).write(to:output)
  check(differences==(historical ? 5:0),"Unexpected sender/receiver animation differences")
  print("PASS obstacle-jump sender/receiver:",rows.count,"rates;",differences,"differences;",checks,"checks")
  if historical{exit(42)}
 }
}
