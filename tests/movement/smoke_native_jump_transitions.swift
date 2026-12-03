// SPDX-License-Identifier: AGPL-3.0-only
@main enum JumpTransitionSmoke {
 static func main() throws {
  let root=URL(fileURLWithPath:CommandLine.arguments[1]),output=URL(fileURLWithPath:CommandLine.arguments[2])
  let historical=CommandLine.arguments.last=="before"
  var rows=[[String:Any]](),differences=0
  for context in ["death","knock","roll","flinch","unchanged"] {for hz in [15,30,60,120,144] {
   let task=try ClimbRuntimeHarness(root:root,top:0.1,depth:2);task.footLaunchRemaining=nil
   task.character!.reset(feet:SIMD3(50,0,0),active:true,grounded:true)
   task.jump()
   precondition(task.footLaunchRemaining != nil && task.footLaunchRemaining!>0.1,"Actual input did not start a launch")
   // Deliver a task change while its genuine launch animation is pending.
   // This is the event boundary; movement, clip evaluation and forces below
   // remain owned by the actual Renderer/animator/controller/Rapier code.
   _=task.frame(1/Double(hz))
   precondition(task.firstLaunch==nil && task.footLaunchRemaining != nil)
   switch context {
   case "death":task.health=0
   case "knock":precondition(task.footAnimator!.knock())
   case "roll":precondition(task.footAnimator!.roll(1))
   case "flinch":task.footAnimator!.flinch()
   default:break
   }
   var peak:Float=task.character!.state.feet.z
   for _ in 0..<hz {let state=task.frame(1/Double(hz));peak=max(peak,state.feet.z)}
   let interrupted=["death","knock","roll"].contains(context),launched=task.firstLaunch != nil
   let differs=launched==interrupted
   if differs{differences += 1}
   if !interrupted {precondition(launched,"An unchanged launch or partial flinch was cancelled")}
   if !historical {
    precondition(!differs,"A replaced launch task retained its delayed physical impulse")
    if interrupted {
     precondition(peak<0.05 && task.footLaunchRemaining==nil && !task.footJumped,"A dead/replaced task still jumped")
     if context != "death" {
      for _ in 0..<(4*hz) {_=task.frame(1/Double(hz))}
      precondition(task.character!.state.grounded && !task.footAnimator!.busy && !task.footAnimator!.rolling)
      task.firstLaunch=nil;task.firstLaunchClips=nil;task.launchMotorRows=[]
      task.jump();for _ in 0..<hz{_=task.frame(1/Double(hz))}
      precondition(task.firstLaunch != nil,"Task retirement prevented a subsequent genuine jump")
     }
    }
   }
   rows.append(["context":context,"hz":hz,"interrupted":interrupted,"launched":launched,"peak":peak,"differs":differs])
  }}
  precondition(rows.count==25 && differences==(historical ? 15:0),"Unexpected launch transition coverage")
  let result:[String:Any]=["status":historical ? "EXPECTED_STALE_LAUNCH_DIFFERENCES":"PASS","cases":rows,"differences":differences,"scope":"Actual selected Renderer foot and jump methods, local original CLP, animator, controller and Rapier. Authored health/task-event boundary. No actual socket, normal App, hardware or retail timing claim."]
  try JSONSerialization.data(withJSONObject:result,options:[.prettyPrinted,.sortedKeys]).write(to:output)
  print("PASS",rows.count,"actual launch transitions;",differences,"expected differences")
  if historical{exit(42)}
 }
}
