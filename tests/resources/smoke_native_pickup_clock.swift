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
 struct Assets { var pickupDrawDistances: [Int: Float] }
 struct Region { var weaponAssets: Assets }
 let region = Region(weaponAssets: Assets(pickupDrawDistances: [22: 30, 38: 50, 1242: 100, 999: 150]))
 // ACTUAL_VISIBILITY
 var goodies:[NativeOriginalZoneInitialization.GoodiePickup]=[]
 func goodiePickups()->[NativeOriginalZoneInitialization.GoodiePickup]{goodies}
 var weapon = 4
 func weaponPickups()->[NativeInstalledWorldSection.WeaponPickup]{[.init(source:.init(id:123,position:.zero,ammunition:1),weapon:weapon)]}
}
private final class Owner {
 var installedOffline=true
 var installedPopulationSeconds:Double=0
 var offlineWorldClock:NativeInstalledWalkResume.WorldClock? = .init(restored:0,epochMilliseconds:0)
 var installedSection:Section?=Section()
 var installedWeaponPickups:[NativeInstalledWorldSection.WeaponPickup]=[]
 var installedGoodiePickups:[NativeOriginalZoneInitialization.GoodiePickup]=[]
 var collectedWeaponPickups:[Int:Double]=[:]
 var position=SIMD3<Float>.zero
 var installedWalkGrounded=true,driving=false,swimming=false,isClimbing=false
 var vehicleWirePosition=SIMD3<Float>.zero, clearSight=true
 struct Animation { let arm: Bool }
 var installedWeaponAnimations: [Int: [Int: Animation]] = [22: [1: .init(arm: true)], 25: [0: .init(arm: true), 1: .init(arm: false)]]
 struct Flight { var worn=false, flying=false, chuting=false; var on:Bool { flying || chuting } }
 var personalFlight=Flight()
 var installedGameplayArea=0
 var health:Float=100
 func hasInstalledFirearmAnimation(_ id:Int)->Bool{[22,25].contains(id)}
 func hasInstalledMeleeAnimation(_ id:Int)->Bool{id==4}
 func hasClearShot(from:SIMD3<Float>,to:SIMD3<Float>)->Bool{clearSight}
 // TEST_COLLECTION_ADAPTER
 // ACTUAL_METHODS
 func angle()->Float {
  // ACTUAL_SPIN
  return angle
 }
}
@main enum Check {
 static func checkSpin(_ require: (Bool, String) -> Void) {
  let owner = Owner()
  func angle(at seconds: Double) -> Float {
   owner.installedPopulationSeconds = seconds
   return owner.angle()
  }
  require(angle(at: 0.0009) == 0, "submillisecond spin")
  require(abs(angle(at: 0.512) - 1.565) < 0.0001, "quarter revolution")
  require(angle(at: 2.047) > 6.25 && angle(at: 2.048) == 0, "rotation wrap")
  require(abs(angle(at: 2.560) - angle(at: 0.512)) < 0.0001, "second period")
 }
 static func main() throws {
  var failures:[String]=[]
  func require(_ ok:Bool,_ text:String){if !ok{failures.append(text)}}
  // RETAIL_SPIN_CHECK
  let section = Section()
  for (id, range): (Int, Float) in [(22, 30), (38, 50), (1242, 100), (0, 45)] {
   require(section.pickupVisible(id, at: SIMD3(range - 0.01, 0, 0), eye: .zero), "inside draw range \(id)")
   require(!section.pickupVisible(id, at: SIMD3(range + 0.01, 0, 0), eye: .zero), "outside draw range \(id)")
  }
  require(section.pickupVisible(999, at: SIMD3(0, 0, 110), eye: .zero), "planar cap allows altitude")
  require(!section.pickupVisible(999, at: SIMD3(100, 0, 0), eye: .zero), "horizontal cap")
  require(!section.pickupVisible(22, at: SIMD3(29, 0, 10), eye: .zero), "3D model distance")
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
  for hz in [15,30,60,120] {
   let owner=Owner()
   owner.installedSection!.goodies=[.init(id:201,kind:.health,position:.zero),.init(id:202,kind:.armour,position:.zero)]
   owner.enableInstalledWeaponPickups(resuming:[])
   var vitals=NativeInstalledWalkResume.Vitals(health:100,armour:0,damageRemainder:0)
   func accept(_ kind:NativeOriginalZoneInitialization.Goodie)->Bool {
    guard let next=kind == .health ? vitals.restoringHealth():vitals.restoringArmour() else{return false}
    vitals=next;return true
   }
   owner.collectInstalledGoodiePickup(at:1000,accept:accept)
   require(vitals.armour==100 && vitals.health==100 && owner.collectedWeaponPickups[201]==nil && owner.collectedWeaponPickups[202] != nil,"full health skipped, armour collected \(hz)")
   vitals = .init(health:99,armour:100,damageRemainder:0.25)
   owner.collectInstalledGoodiePickup(at:1000,accept:accept)
   require(vitals.health==100 && vitals.damageRemainder==0 && owner.collectedWeaponPickups.count==2,"health refill and fractional injury \(hz)")
   let saved=owner.installedPickupCooldowns
   ProcessInfo.processInfo.systemUptime += 300
   require(owner.installedPickupCooldowns==saved,"goodie pause \(hz)")
   let cold=Owner();cold.installedSection!.goodies=owner.installedSection!.goodies
   cold.enableInstalledWeaponPickups(resuming:saved)
   require(cold.installedPickupCooldowns==saved,"goodie cold deadlines \(hz)")
   owner.health=0;owner.position=SIMD3(20,0,0)
   for _ in 0..<(hz*37){owner.advanceOfflineClock(by:1/Double(hz))}
   owner.collectInstalledGoodiePickup(at:1000){_ in fatalError("dead actor collected")}
   owner.position = .zero
   owner.collectInstalledGoodiePickup(at:1000){_ in fatalError("dead actor collected")}
   owner.health=100
   owner.collectInstalledGoodiePickup(at:.nan){_ in fatalError("nonfinite goodie time")}
   owner.installedGameplayArea=1
   owner.collectInstalledGoodiePickup(at:1000){_ in fatalError("unowned interior goodie collected")}
   owner.installedGameplayArea=0
   owner.installedOffline=false
   owner.collectInstalledGoodiePickup(at:1000){_ in fatalError("live server received local goodie")}
  }
  for hz in [15,30,60,120] {
   // The native anchor is feet; original pickups compare the pedestrian
   // origin one unit above it. Boundary coordinates are deliberately authored.
   for (z,expected) in [(Float(0),true),(0.99,true),(1,false),(-2.99,true),(-3,false)] {
    for grounded in [true,false] {
     let owner=Owner();owner.position.z=z;owner.installedWalkGrounded=grounded
     owner.enableInstalledWeaponPickups(resuming:[])
     var weapons=0;owner.collectInstalledWeaponPickup(at:1000){_,_ in weapons+=1;return true}
     require((weapons==1)==expected,"weapon origin/jump z=\(z) grounded=\(grounded) \(hz)")
     owner.installedSection!.goodies=[.init(id:201,kind:.health,position:.zero)]
     owner.enableInstalledWeaponPickups(resuming:[])
     var goodies=0;owner.collectInstalledGoodiePickup(at:1000){_ in goodies+=1;return true}
     require((goodies==1)==expected,"goodie origin/jump z=\(z) grounded=\(grounded) \(hz)")
    }
   }
   for task in ["walk","swim","climb","parachute","jetpack worn","jetpack flying","vehicle","dead","interior"] {
    let owner=Owner()
    owner.installedWalkGrounded = task=="walk"
    owner.swimming = task=="swim"; owner.isClimbing = task=="climb"
    owner.personalFlight.worn = task.hasPrefix("jetpack"); owner.personalFlight.flying = task=="jetpack flying"
    owner.personalFlight.chuting = task=="parachute"; owner.driving = task=="vehicle"
    owner.health = task=="dead" ? 0 : 100; owner.installedGameplayArea = task=="interior" ? 3 : 0
    owner.clearSight=false
    let ordinary = !["vehicle","dead","interior"].contains(task)
    for weapon in [4,22,25] {
     for owned in [false,true] {
      owner.installedSection!.weapon=weapon
      owner.enableInstalledWeaponPickups(resuming:[])
      var collected=0
      owner.advanceOfflineClock(by:1 / Double(hz))
      owner.collectInstalledWeaponPickup(at:1000,ownsWeapon:{ owned && $0==weapon }) { _,_ in collected+=1;return true }
      let expected=ordinary && (!owner.personalFlight.worn || owned || weapon==22)
      require((collected==1)==expected && (!owner.collectedWeaponPickups.isEmpty)==expected,"offline weapon task/same-slot/arm gate \(task) id=\(weapon) owned=\(owned) \(hz)")
     }
    }
    for kind in NativeOriginalZoneInitialization.Goodie.allCases {
     owner.installedSection!.goodies=[.init(id:201,kind:kind,position:.zero)]
     owner.enableInstalledWeaponPickups(resuming:[])
     var collected=0
     owner.collectInstalledGoodiePickup(at:1000) { _ in collected+=1;return true }
     require((collected==1)==ordinary,"ordinary goodie task gate \(task) \(kind) \(hz)")
    }
   }
   let transit=Owner()
   transit.installedSection!.goodies=[.init(id:201,kind:.health,position:.zero)]
   transit.enableInstalledWeaponPickups(resuming:[])
   var weaponCount=0,goodieCount=0
   func transitTick() {
    transit.advanceOfflineClock(by:1 / Double(hz))
    transit.collectInstalledWeaponPickup(at:1000){_,_ in weaponCount+=1;return true}
    transit.collectInstalledGoodiePickup(at:1000){_ in goodieCount+=1;return true}
   }
   transitTick()
   transit.driving=true;transit.vehicleWirePosition=SIMD3(10,0,0);transit.installedPopulationSeconds=37
   transitTick()
   require(transit.collectedWeaponPickups.count==2,"exact vehicle distance rearmed a pickup \(hz)")
   transit.vehicleWirePosition.x=11;transitTick()
   require(transit.collectedWeaponPickups.isEmpty && weaponCount==1 && goodieCount==1,"driving past 10m failed to rearm without collecting \(hz)")
   transit.vehicleWirePosition = .zero;transitTick()
   require(weaponCount==1 && goodieCount==1,"vehicle collected before exit \(hz)")
   transit.driving=false;transitTick()
   require(weaponCount==2 && goodieCount==2,"vehicle exit did not restore ordinary pickup \(hz)")
   for blocked in ["airborne","swimming","climbing","flight","driving","dead","wall"] {
    let owner=Owner(); owner.installedOffline=false
    owner.installedWalkGrounded=blocked != "airborne";owner.swimming=blocked=="swimming";owner.isClimbing=blocked=="climbing"
    owner.personalFlight.chuting=blocked=="flight";owner.driving=blocked=="driving";owner.health=blocked=="dead" ? 0:100
    owner.clearSight=blocked != "wall";owner.enableInstalledWeaponPickups(resuming:[])
    owner.collectInstalledWeaponPickup(at:1000){_,_ in fatalError("live policy changed for \(blocked) at \(hz)")}
   }
   for goodie in [false,true] {
    let owner=Owner();owner.installedSection!.goodies=goodie ? [.init(id:201,kind:.health,position:.zero)]:[]
    owner.enableInstalledWeaponPickups(resuming:[])
    var accepted=0
    func collect() {
     if goodie {owner.collectInstalledGoodiePickup(at:1000){_ in accepted+=1;return true}}
     else {owner.collectInstalledWeaponPickup(at:1000){_,_ in accepted+=1;return true}}
    }
    collect();require(accepted==1,"expiry setup \(hz)")
    owner.position.x=20;owner.installedPopulationSeconds=36;collect()
    owner.position.x=0;collect()
    require(accepted==1 && owner.collectedWeaponPickups.count==1,"exact deadline must stay disabled \(goodie) \(hz)")
    owner.position.x=20;owner.installedPopulationSeconds=36+1/Double(hz);collect()
    owner.position.x=0;collect()
    require(accepted==2,"post-deadline leave and re-entry \(goodie) \(hz)")
   }
  }
  let liveAir=Owner();liveAir.installedOffline=false;liveAir.installedWalkGrounded=false
  liveAir.enableInstalledWeaponPickups(resuming:[])
  liveAir.collectInstalledWeaponPickup(at:1000){_,_ in fatalError("offline jump change altered live rules")}
  let full=NativeInstalledWalkResume.Vitals(health:100,armour:100,damageRemainder:0)
  require(full.restoringHealth()==nil && full.restoringArmour()==nil,"full vitals control")
  require(NativeInstalledWalkResume.Vitals(health:100,armour:0,damageRemainder:0.1).restoringHealth()==nil,"health saturation tolerance")
  require(NativeInstalledWalkResume.Vitals(health:100,armour:0,damageRemainder:0.25).restoringHealth()?.health==100,"fractional-only injury refill")
  let dead=NativeInstalledWalkResume.Vitals(health:0,armour:0,damageRemainder:0)
  require(dead.restoringHealth()==nil && dead.restoringArmour()==nil,"pickups do not respawn dead actors")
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
