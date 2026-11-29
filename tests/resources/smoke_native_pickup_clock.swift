// SPDX-License-Identifier: AGPL-3.0-only
// Actual renderer methods in an authored scene and wall-clock context.
// This tests clock ownership; native assets and retail timings are separate.
import Foundation
import simd

final class ProcessInfo {
 static let processInfo=ProcessInfo()
 var systemUptime:Double=1000
}
enum NativeInstalledWorldSection {
 struct Source {let id:Int;let position:SIMD3<Float>;let ammunition:Int}
 struct WeaponPickup {let source:Source;let weapon:Int}
}
private final class Section {
 func weaponPickups()->[NativeInstalledWorldSection.WeaponPickup]{[.init(source:.init(id:123,position:.zero,ammunition:1),weapon:4)]}
}
private final class Owner {
 var installedOffline=true
 var installedPopulationSeconds:Double=0
 var offlineWorldClock:NativeInstalledWalkResume.WorldClock? = .init(restored:0,epochMilliseconds:0)
 var installedSection:Section?=Section()
 var installedWeaponPickups:[NativeInstalledWorldSection.WeaponPickup]=[]
 var collectedWeaponPickups:[Int:Double]=[:]
 var position=SIMD3<Float>.zero
 var installedWalkGrounded=true,driving=false,swimming=false,isClimbing=false
 struct Flight{var on=false};var personalFlight=Flight()
 var health:Float=100
 func hasInstalledFirearmAnimation(_ id:Int)->Bool{id==22}
 func hasInstalledMeleeAnimation(_ id:Int)->Bool{id==4}
 func hasClearShot(from:SIMD3<Float>,to:SIMD3<Float>)->Bool{true}
 // ACTUAL_METHODS
 func angle()->Float {
  // ACTUAL_SPIN
  return angle
 }
}
@main enum Check {
 static func main() throws {
  var failures:[String]=[]
  func require(_ ok:Bool,_ text:String){if !ok{failures.append(text)}}
  for hz in [15,30,60,120] {
   ProcessInfo.processInfo.systemUptime=1000
   let owner=Owner();owner.enableInstalledWeaponPickups(resuming:[])
   var accepted=0
   owner.collectInstalledWeaponPickup(at:1000){_,_ in accepted+=1;return true}
   require(accepted==1,"collection control")
   require(abs(owner.installedPickupCooldowns.first!.remaining-36)<1e-8,"initial cooldown")
   let angle=owner.angle()
   ProcessInfo.processInfo.systemUptime += 91.1
   require(abs(owner.installedPickupCooldowns.first!.remaining-36)<1e-8,"paused cooldown \(hz)")
   require(abs(owner.angle()-angle)<1e-6,"paused spin \(hz)")
   for _ in 0..<(hz*10) {
    ProcessInfo.processInfo.systemUptime += 1/Double(hz)
    owner.advanceOfflineClock(by:1/Double(hz))
   }
   require(abs(owner.installedPickupCooldowns.first!.remaining-26)<1e-7,"active game-time deadline \(hz)")
   let data=try JSONEncoder().encode([NativeInstalledWalkResume.Inventory.PickupCooldown(id:123,remaining:19)])
   let saved=try JSONDecoder().decode([NativeInstalledWalkResume.Inventory.PickupCooldown].self,from:data)
   let cold=Owner();cold.enableInstalledWeaponPickups(resuming:saved)
   let before=cold.installedPickupCooldowns.first!.remaining
   ProcessInfo.processInfo.systemUptime += 300
   require(abs(cold.installedPickupCooldowns.first!.remaining-before)<1e-7,"cold loading hold \(hz)")
   ProcessInfo.processInfo.systemUptime=1000
   let gate=Owner();gate.enableInstalledWeaponPickups(resuming:[])
   var collections=0
   gate.collectInstalledWeaponPickup(at:1000){_,_ in collections+=1;return true}
   ProcessInfo.processInfo.systemUptime += 91.1
   gate.position=SIMD3(20,0,0)
   gate.collectInstalledWeaponPickup(at:ProcessInfo.processInfo.systemUptime){_,_ in collections+=1;return true}
   gate.position = .zero
   gate.collectInstalledWeaponPickup(at:ProcessInfo.processInfo.systemUptime){_,_ in collections+=1;return true}
   require(collections==1,"paused expiry and re-entry \(hz)")
   for _ in 0..<(hz*37) {
    ProcessInfo.processInfo.systemUptime += 1/Double(hz)
    gate.advanceOfflineClock(by:1/Double(hz))
   }
   gate.collectInstalledWeaponPickup(at:ProcessInfo.processInfo.systemUptime){_,_ in collections+=1;return true}
   require(collections==1 && gate.installedPickupCooldowns.first!.remaining==0,"expired pickup waits for player to leave \(hz)")
   gate.position=SIMD3(20,0,0)
   gate.collectInstalledWeaponPickup(at:ProcessInfo.processInfo.systemUptime){_,_ in collections+=1;return true}
   gate.position = .zero
   gate.collectInstalledWeaponPickup(at:ProcessInfo.processInfo.systemUptime){_,_ in collections+=1;return true}
   require(collections==2 && abs(gate.installedPickupCooldowns.first!.remaining-36)<1e-8,"active expiry and re-entry \(hz)")
  }
  ProcessInfo.processInfo.systemUptime=1000
  let live=Owner();live.installedOffline=false
  live.enableInstalledWeaponPickups(resuming:[.init(id:123,remaining:20)])
  ProcessInfo.processInfo.systemUptime += 5
  require(abs(live.installedPickupCooldowns.first!.remaining-15)<1e-8,"live uptime control")
  live.advanceOfflineClock(by:0.5)
  require(abs(live.installedPickupCooldowns.first!.remaining-15)<1e-8,"live ignores offline clock")
  let invalid=Owner();invalid.enableInstalledWeaponPickups(resuming:[])
  invalid.collectInstalledWeaponPickup(at:.nan){_,_ in fatalError("nonfinite accepted")}
  require(invalid.installedPickupCooldowns.isEmpty,"nonfinite timestamp control")
  print(String(data:try JSONSerialization.data(withJSONObject:["failures":failures],options:[.sortedKeys]),encoding:.utf8)!)
  if !failures.isEmpty{exit(42)}
 }
}
