// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import simd
@main enum BMXHopSmoke {
 static func main() throws {
  let duration=Double(CommandLine.arguments[1])!,output=URL(fileURLWithPath:CommandLine.arguments[2])
  var rows=[[String:Any]]()
  for hz in [15,30,60,120,144] {for mode in ["full","partial","fall","cancel-charge","cancel-release","missing-clip","clip-retired"] {
   let world=SwiftRapierWorld()!
   let floor=world.addBox(halfExtents:SIMD3(20,0.1,20),position:SIMD3(0,-0.1,0))!
   world.setColliderGroups(floor,collision:0x0087ffff,solver:0xffffffff);world.setColliderQueryMetadata(floor,surface:2,material:0);world.step()
   let table=NativeVehicleDynamics.Table(model:900,values:["mass":180.0,"turnMass":300.0])
   let config=NativeBikeDynamics.Configuration(table:table,origin:0,front:.init(at:SIMD3(0,1,-0.4),radius:0.35),rear:.init(at:SIMD3(0,-1,-0.4),radius:0.35),parameters:["maxLean":0.5,"desLean":0.95,"speedSteer":1],pedalled:true)
   let bike=NativeBikeDynamics(configuration:config,random:{0.37})!,control=NativeBikeDynamics(configuration:config,random:{0.37})!
   bike.configureHopAnimation(duration:mode=="missing-clip" ? nil:duration);control.configureHopAnimation(duration:duration)
   let body=NativeVehicleDynamics.BodyState(position:SIMD3(0,0.6,0),rotation:simd_quatd(angle:0,axis:SIMD3(0,1,0)),linearVelocity:.zero,angularVelocity:.zero)
   let ray:(SIMD3<Double>,SIMD3<Double>,Double)->NativeVehicleDynamics.RayHit?={p,d,n in
    guard let h=world.raycast(origin:SIMD3<Float>(p),direction:SIMD3<Float>(d),distance:Float(n))else{return nil}
    return .init(distance:Double(h.distance),normal:SIMD3<Double>(h.normal),surface:h.coarseSurface,material:h.coarseMaterial)
   }
   let animator=NativeRiderAnimation(duration:{_ in duration})
   let rider=NativeRiderAnimation.Configuration(astride:true,clips:["still":"bmx/bmx_ride","pedal":"bmx/bmx_pedal","bunnyhop":"bmx/bmx_bunnyhop"])
   for _ in 0..<4 {_=bike.step(delta:1/60,input:.init(),body:body,raycast:ray);_=control.step(delta:1/60,input:.init(),body:body,raycast:ray)}
   var elapsed=0.0,accumulator=0.0,heldSteps=0,releaseSteps=0,cancelled=false,removed=false,events=[[String:Any]]()
   let holding=mode=="partial" ? 0.25:0.5
   for _ in 0..<hz*2 {
    let held=elapsed<holding;elapsed += 1/Double(hz);accumulator += 1/Double(hz)
    while accumulator+1e-10>=1/60 {
     accumulator=max(0,accumulator-1/60)
     if held {heldSteps += 1}else{releaseSteps += 1}
     if !cancelled && ((mode=="cancel-charge" && heldSteps>=12)||(mode=="cancel-release" && releaseSteps==2)) {bike.cancelPendingHop();cancelled=true}
     if mode=="clip-retired" && releaseSteps==2 {bike.configureHopAnimation(duration:nil)}
     if mode=="fall" && releaseSteps==1 && !removed {world.removeCollider(floor);world.step();removed=true}
     var input=NativeVehicleDynamics.Input();input.hop=held && !cancelled
     let actual=bike.step(delta:1/60,input:input,body:body,raycast:ray),base=control.step(delta:1/60,input:.init(),body:body,raycast:ray)
     var poseInput=NativeRiderAnimation.Input(pedal:0,crank:0,hop:bike.hop)
     poseInput.hopClipTime=bike.hopClipTime;poseInput.hopClipWeight=bike.hopClipWeight
     let pose=animator.update(delta:1/60,configuration:rider,input:poseInput)
     let impulse=actual.linearVelocity.y-base.linearVelocity.y
     if impulse>1 {
      events.append(["releaseStep":releaseSteps,"verticalImpulse":impulse,"poseTime":pose.mixes.first{$0.clip=="bmx/bmx_bunnyhop"}?.time ?? -1])
     }
    }
   }
   let ratio=min(1,Double(heldSteps+1)*(50.0/60)/25),wait=ratio*(duration-0.2)/1.5
   let expected=Int(ceil(wait*60-1e-8))
   let noLaunch=["fall","cancel-charge","cancel-release","missing-clip","clip-retired"].contains(mode)
   let differs=noLaunch ? !events.isEmpty:events.count != 1 || (events.first?["releaseStep"]as? Int) != expected || abs((events.first?["poseTime"]as? Double ?? -1)-duration)>1e-7
   rows.append(["hz":hz,"mode":mode,"heldSteps":heldSteps,"expectedReleaseStep":expected,"noLaunchExpected":noLaunch,"events":events,"differs":differs])
  }}
  // A press on the association-removal tick must arm immediately; a held
  // button whose edge occurred during the fade must not create an auto-hop.
  for fresh in [false,true] {
   var clock=NativeBicycleHopClock(duration:duration)
   for _ in 0..<30 {_=clock.advance(delta:1/60,held:true)}
   var launches=0
   for _ in 0..<30 {
    if clock.advance(delta:1/60,held:false)>0 {launches += 1;break}
   }
   for tick in 0..<15 {_=clock.advance(delta:1/60,held:fresh ? tick==14:true)}
   let rearmed=clock.signal>0
   let differs=launches != 1 || rearmed != fresh
   rows.append(["mode":fresh ? "fresh-press-on-fade-end":"held-through-fade","differs":differs,"launches":launches,"rearmed":rearmed])
  }
  let differences=rows.filter{$0["differs"]as? Bool==true}.count
  try JSONSerialization.data(withJSONObject:["status":differences==0 ? "PASS":"FAIL","cases":rows,"differences":differences,"scope":"Actual bike force and rider planner with real Rapier floor queries and authored repeated body states. Actual local CLP duration; fixed60 force schedule grouped at15–144Hz. No integrated normal App, original retail timing or rendered-pose claim."],options:[.prettyPrinted,.sortedKeys]).write(to:output)
  precondition(differences==0,"BMX launch escaped its original clip/contact/input owner")
  print("PASS \(rows.count) BMX clip/force/cancellation/rearm contexts")
 }
}
