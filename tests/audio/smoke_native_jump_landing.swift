// SPDX-License-Identifier: AGPL-3.0-only
final class LandingAudioProbe {
 struct Played {let sample:String,rate:Float,gain:Float,start:Double}
 let footstepAudio:NativeFootstepAudio?
 var suspended=false,played=[Played]()
 init(configuration:NativeFootstepAudio.Configuration){footstepAudio=NativeFootstepAudio(configuration:configuration)}
 func once(_ sample:String,rate:Float,gain:Float,start:Double){played.append(.init(sample:sample,rate:rate,gain:gain,start:start))}
 // ACTUAL_AUDIO_DISPATCH
}
@main enum JumpLandingSmoke {
 static func main() throws {
  let root=URL(fileURLWithPath:CommandLine.arguments[1]),output=URL(fileURLWithPath:CommandLine.arguments[2])
  let before=CommandLine.arguments.last=="before"
  let data=try Data(contentsOf:root.appendingPathComponent("local-only/site/game/native/audio.json"))
  let document=try JSONSerialization.jsonObject(with:data)as![String:Any]
  let configuration=try JSONDecoder().decode(NativeFootstepAudio.Configuration.self,from:JSONSerialization.data(withJSONObject:document["footsteps"]!))
  var rows=[[String:Any]](),differences=0
  for moving in [false,true] {for hz in [15,30,60,120,144] {
   let task=try ClimbRuntimeHarness(root:root,top:0.1,depth:2);task.footLaunchRemaining=nil
   task.character!.reset(feet:SIMD3(50,0,0),active:true,grounded:true)
   let audio=LandingAudioProbe(configuration:configuration)
   var events=[String](),sounds=[LandingAudioProbe.Played]()
   task.footAnimator!.onStep={kind in
    audio.footstep(kind,material:0,surface:2,wading:false)
    if ["land","fallLand","collapse"].contains(kind){events.append(kind);sounds.append(audio.played.last!)}
   }
   let forward:Float=moving ? 1:0
   for _ in 0..<hz{_=task.frame(1/Double(hz),forward:forward)}
   task.jump();var sawLandingPose=false,sawAir=false
   for _ in 0..<(3*hz){
    let state=task.frame(1/Double(hz),forward:forward);sawAir = sawAir || !state.grounded
    let clip=moving ? "ped/jump_land":"ped/fall_land"
    sawLandingPose = sawLandingPose || task.footAnimationFrame?.blends.contains{$0.clip==clip && $0.weight>0}==true
   }
   precondition(sawAir && sawLandingPose && task.character!.state.grounded,"Actual jump/landing control did not complete")
   let expected=moving ? "land":"fallLand"
   let correct=events==[expected] && sounds.count==1 && sounds[0].sample=="0_6" && abs(sounds[0].gain-0.8)<0.00001
   if !correct{differences += 1}
   if !before{precondition(correct,"Landing animation lost or duplicated its original sound event")}
   rows.append(["moving":moving,"hz":hz,"events":events,"sounds":sounds.map{$0.sample},"correct":correct])
  }}
  var routes=[[String:Any]]()
  for water in [false,true] {
   let audio=LandingAudioProbe(configuration:configuration);audio.footstep("land",material:0,surface:2,wading:water)
   precondition(audio.played.count==1);let sound=audio.played[0]
   let correct=(water ? sound.sample.hasPrefix("128_") && sound.start==0.5:sound.sample=="0_6" && sound.start==0) && abs(sound.gain-0.8)<0.00001
   if !correct{differences += 1}
   if !before{precondition(correct,"Landing event was dispatched as a walking step")}
   routes.append(["water":water,"sample":sound.sample,"gain":sound.gain,"start":sound.start,"correct":correct])
  }
  precondition(differences==(before ? 7:0),"Unexpected landing sound coverage")
  let result:[String:Any]=["status":before ? "EXPECTED_MISSING_LANDING_SOUNDS":"PASS","cases":rows,"routes":routes,"differences":differences,"scope":"Actual selected Renderer, original CLP, animator, motor and Rapier landing plus actual GameAudio footstep method and original-config planner. Initial placement and material delivery are authored. Speaker once() is a recorder; no audible AVAudioEngine, normal App, hardware or retail timing claim."]
  try JSONSerialization.data(withJSONObject:result,options:[.prettyPrinted,.sortedKeys]).write(to:output)
  print("PASS10actual landing and2dispatch contexts;",differences,"expected differences")
  if before{exit(42)}
 }
}
