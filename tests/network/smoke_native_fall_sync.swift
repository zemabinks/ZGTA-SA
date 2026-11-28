// SPDX-License-Identifier: AGPL-3.0-only
@main enum NaturalFallWireProbe {
 static func main() throws {
  let root=URL(fileURLWithPath:CommandLine.arguments[1]),output=URL(fileURLWithPath:CommandLine.arguments[2])
  let before=CommandLine.arguments.last=="historical",marker="ped/fall_fall/h/0"
  var rows=[[String:Any]](),differences=0,checks=0
  for hz in [15,30,60,120,144] {
   let task=try ClimbRuntimeHarness(root:root,top:0.1,depth:2);task.footLaunchRemaining=nil
   let platform=task.world.addBox(halfExtents:SIMD3(2,0.2,1),position:SIMD3(50,4.2,0))!
   task.world.setColliderGroups(platform,collision:0x0087ffff,solver:0xffffffff)
   task.world.setColliderQueryMetadata(platform,surface:2,material:0);task.world.step()
   task.character!.reset(feet:SIMD3(50,0,4.42),active:true,grounded:true)
   let receiver=NativeRemoteFootAnimation(library:task.skeletalLibrary!,style:NativeFootAnimationStyle(),weapons:task.footWeaponDefinitions,random:{0.37})
   var state=NativeRemoteFootAnimation.Snapshot();state.weapon=task.equippedWeapon
   for i in 0..<hz/2 {
    let physics=task.frame(1/Double(hz));precondition(physics.grounded)
    state.position=SIMD3<Double>(physics.feet);_=receiver.update(at:Double(i)/Double(hz),active:true,snapshot:state)
   }
   var captured=false
   for i in 0..<(3*hz) {
    let physics=task.frame(1/Double(hz),forward:1)
    state.position=SIMD3<Double>(physics.feet);state.heading=Double(task.actorHeading)
    state.velocity=SIMD3<Double>(SwiftRapierWorld.rapierToGTA(SIMD3<Float>(task.character!.currentVelocity)))
    state.movement=task.footLocomotion.reportedRatio;state.airborne=task.footWireAirborne
    state.action=task.footWireAction;state.script=task.footWireAnimation;state.life=Double(task.health)
    let actual=receiver.update(at:0.5+Double(i+1)/Double(hz),active:true,snapshot:state)!
    if !captured,let local=task.footAnimationFrame?.blends.first(where:{$0.clip=="ped/fall_fall" && $0.weight>0.5}),state.airborne {
     let clips=actual.blends.filter{$0.weight>0}.map(\.clip),differs = !clips.contains("ped/fall_fall")
     if differs{differences += 1}
     if !before{precondition(!differs && receiver.animator.tagged==nil && state.script==marker)}
     rows.append(["hz":hz,"localClip":local.clip,"localTime":local.time,"actualAction":state.action,"actualScript":state.script.map{$0 as Any} ?? NSNull(),"actualRemoteClips":clips,"differs":differs]);captured=true
    }
   }
   precondition(captured && task.firstLaunch==nil && task.character!.state.grounded,"Actual no-jump walkoff/fall did not complete")
   precondition(task.footWireAnimation==nil && receiver.animator.tagged==nil,"Landed fall retained a wire/script task")
   if !before {
    for context in ["riding","dead"] {
     let remote=NativeRemoteFootAnimation(library:task.skeletalLibrary!,style:NativeFootAnimationStyle(),weapons:task.footWeaponDefinitions,random:{0.37})
     var stale=NativeRemoteFootAnimation.Snapshot();stale.script=marker
     stale.airborne=context != "grounded";stale.riding=context=="riding";stale.life=context=="dead" ? 0:100;stale.action=context=="coughing" ? 31:0
     _=remote.update(at:0,active:true,snapshot:stale)
     let frame=remote.update(at:0.2,active:true,snapshot:stale)!
     precondition(remote.animator.tagged==nil && !frame.blends.contains{$0.clip=="ped/fall_fall" && $0.weight>0},"Stale fall marker escaped its foot owner")
     checks += 1
    }
    // The existing generic hold script remains valid outside ordinary air
    // movement. Coherent native senders clear their marker on touchdown.
    for context in ["grounded","coughing"] {
     let remote=NativeRemoteFootAnimation(library:task.skeletalLibrary!,style:NativeFootAnimationStyle(),weapons:task.footWeaponDefinitions,random:{0.37})
     var authored=NativeRemoteFootAnimation.Snapshot();authored.script=marker
     authored.airborne=context=="coughing";authored.action=context=="coughing" ? 31:0
     _=remote.update(at:0,active:true,snapshot:authored);_=remote.update(at:0.2,active:true,snapshot:authored)
     precondition(remote.animator.tagged==marker,"Existing generic hold script lost its non-air owner")
     checks += 1
    }
    let manual=NativeRemoteFootAnimation(library:task.skeletalLibrary!,style:NativeFootAnimationStyle(),weapons:task.footWeaponDefinitions,random:{0.37})
    var authored=NativeRemoteFootAnimation.Snapshot();authored.script="ped/fall_fall/h/1"
    _=manual.update(at:0,active:true,snapshot:authored);_=manual.update(at:0.2,active:true,snapshot:authored)
    precondition(manual.animator.tagged==authored.script,"Unreserved fall script changed ownership")
    checks += 1
   }
   checks += 2
  }
  precondition(rows.count==5 && differences==(before ? 5:0))
  let result:[String:Any]=["status":before ? "ACTUAL_REMOTE_FALL_DIFFERENCES":"PASS","cases":rows,"differences":differences,"checks":checks,"scope":"Actual native local foot/wire owners, original CLP/motor/Rapier and complete remote animation receiver. Ordinary held walking input off an authored fixed physical platform. Snapshot delivery is authored; no socket, rendered browser or retail/hardware claim."]
  try JSONSerialization.data(withJSONObject:result,options:[.prettyPrinted,.sortedKeys]).write(to:output)
  if before{exit(42)}
 }
}
