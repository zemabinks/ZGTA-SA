// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import simd
// Explicit non-rendering boundaries: authored actor rows/model readiness,
// clear world coverage and no vehicle/physics owners. Actual resolver follows.
private struct Person {
 let id:String,position:SIMD3<Float>
 var code="s7",skin=7,life:Float=100,heading:Float=0,crouching=false
 var ridingVehicleID:String?,vehicleID:String?
 var passive=false
}
private struct NPC {
 struct State{let mood:Int}
 let targetID:String,position:SIMD3<Double>,heading:Double,dead:Bool,state:State?
 var id:UInt16{UInt16(targetID.dropFirst()) ?? 0}
}
private final class Bodies {
 let colliders=Set<UInt64>()
 var otherColliders=Set<UInt64>(),chassisColliders=Set<UInt64>()
 var shotColliders: [String: Set<UInt64>] = [:]
 func shotVehicleColliders(id:String)->Set<UInt64>{shotColliders[id] ?? []}
 func colliderIDs(id:UInt16,generation:UInt64)->Set<UInt64>{[]}
}
private final class Renderer {
 enum LocalShotPersonKey:Hashable {case player(String),ambient(UInt16)}
 var posedBodies:[LocalShotPersonKey:[NativeLocalShots.BodySphere]]=[:]
 func currentLocalShotPersonBody(_ key:LocalShotPersonKey)->[NativeLocalShots.BodySphere]?{posedBodies[key]}
 struct Frame {var source=SIMD3<Float>(0,-3,1.6),aimSource:SIMD3<Float>?,hidesPlayer=true}
 struct VehicleFrame {
  enum Owner {case player(String,String),registered(String,String),traffic(UInt16,UInt64)}
  let owner: Owner, mesh: Int?, body: simd_double4x4, low: SIMD3<Double>, high: SIMD3<Double>
  var key: String {
   if case .registered(let id, _) = owner { return "vehicle:\(id)" }
   return ""
  }
 }
 var shotVehicles: [VehicleFrame] = []
 enum World {struct Hit{let distance:Float};case clear,hit(Hit),unavailable(Float)}
 var equippedWeapon=34,gameCameraFrame:Frame?=Frame(),shotFeet=SIMD3<Float>.zero
 var installedOffline=false,driving=false,isPassenger=false,currentVehicleID:String?
 var camera=SIMD3<Float>.zero,scenePosition=SIMD3<Float>.zero
 // Authored completed-pose inputs, not an animation implementation. Tests
 // can remove a pose after admitting its visible actor to exercise readiness.
 var presentedRemotePlayers:[Person]=[] {didSet{
  for player in presentedRemotePlayers {
   posedBodies[.player(player.id)]=[.init(center:SIMD3<Double>(player.position)+SIMD3(0,0,1.6),radius:0.15,piece:9,bone:5)]
  }
 }}
 var presentedAmbientPedestrians:[NPC]=[]
 var skeletalActors=["authored":1],pedModels=["7":"authored"]
 struct CivilianPopulation {
  struct Walker {
   let id: UInt64, model: Int, health: Double, feet: SIMD3<Double>, heading: Double
   var isDown = false
  }
  let walkers: [Walker]
 }
 struct Avatar {
  struct GPU { let actor = 1 }
  let gpu = GPU()
 }
 var installedCivilianPopulation: CivilianPopulation?
 var installedActors: [String: Avatar] = [:]
 var installedPopulationSeconds: Double = 0
 func installedCivilianPose(for walker: CivilianPopulation.Walker, avatar: Avatar, time: Double)
     -> (pose: SIMD4<Float>, walk: String)? {
  (SIMD4(0,0,walker.isDown ? 0.26:1.6,1),"fixture")
 }
 func shotSpheres(actor: Int, pose: SIMD4<Float>, transform: simd_float4x4) -> [NativeLocalShots.BodySphere] {
  let point = transform * pose
  return [.init(center: SIMD3(Double(point.x),Double(point.y),Double(point.z)),radius:0.16,piece:9,bone:5)]
 }
 static func translation(_ p: SIMD3<Float>) -> simd_float4x4 {
  var transform = matrix_identity_float4x4
  transform.columns.3 = SIMD4(p,1)
  return transform
 }
 static func rotationZ(_ angle: Float) -> simd_float4x4 {
  simd_float4x4(simd_quatf(angle: angle, axis: SIMD3(0,0,1)))
 }
 var ambientBodies:Bodies?,ambientTrafficBodies:Bodies?,groundVehicle:Bodies?
 let localShots=NativeLocalShots()
 var remotePlayers:[Person]{presentedRemotePlayers}
 func actorName(code:String)->String?{code=="s7" ? "authored":nil}
 func visibleCharacterPosition(_ person:Person)->SIMD3<Float>?{person.position}
 func remoteSupportPosition(_ person:Person)->SIMD3<Float>?{nil}
 func currentLocalShotVehicleFrames()->[VehicleFrame]{shotVehicles}
 var bulletVehicleHits: [NativeLocalShots.Hit] = []
 func localVehicleShotHits(_ ray:NativeLocalShots.Ray,frames:[VehicleFrame])->[NativeLocalShots.Hit]{frames.isEmpty ? []:bulletVehicleHits}
 var bulletCover: World = .clear
 var vehicleProxy: UInt64?
 var rayExclusions: [Set<UInt64>] = []
 func worldRay(from:SIMD3<Float>,direction:SIMD3<Float>,distance:Float,groups:UInt32,excluding:Set<UInt64>)->World{
  rayExclusions.append(excluding)
  if let vehicleProxy, !excluding.contains(vehicleProxy) {return .hit(.init(distance:4))}
  return bulletCover
 }
 // ACTUAL_FOOT_ROLE
 // ACTUAL_DRAW_RADIUS
 // ACTUAL_PASSIVE_ADMISSION
 // ACTUAL_RESOLVE
 // ACTUAL_CIVILIAN_SHOT_PERSON
 func demandedModels()->Set<String>{var names=Set<String>();
 // ACTUAL_RESOURCE_DEMAND
 return names}
 func canDraw(_ player:Person)->Bool {
 // ACTUAL_DRAW_GUARD
 return true}
}
@main private enum Main {
 static func main(){
  var checks=0
  func check(_ condition:Bool,_ why:String){checks+=1;if !condition{print("FAIL \(why)");exit(1)}}
  func input(_ scoped:Bool=true, height: Double = 1.6)->NativeLocalShots.Input{
   .init(weapon:34,range:100,pellets:1,accuracy:1,damage:0,feet:.zero,heading:0,crouched:false,
     camera:SIMD3(0,-3,height),forward:SIMD3(0,1,0),up:SIMD3(0,0,1),verticalFov:55,aspect:2,
     muzzle:SIMD3(0,0,height),hipOrigin:nil,scoped:scoped,hip:false,milliseconds:1000)
  }
  let renderer=Renderer()
  renderer.shotVehicles=[.init(owner:.registered("test","411"),mesh:nil,body:matrix_identity_double4x4,low:SIMD3(-1,5,0),high:SIMD3(1,8,2))]
  let waiting=renderer.resolveLocalShot(input())
  check(waiting?.collisionComplete==false && waiting?.claims.allSatisfy{$0.target==nil}==true,"An unresolved installed hull allowed a fabricated hit or miss")
  do {
   let muzzle = SIMD3<Double>(0, 0, 1.6)
   var seated = NativeLocalShots.Input(weapon:29,range:25,pellets:1,accuracy:1,damage:25,feet:.zero,
       heading:0,crouched:false,camera:muzzle,forward:SIMD3(0,1,0),up:SIMD3(0,0,1),verticalFov:50,
       aspect:1,muzzle:muzzle,hipOrigin:muzzle,scoped:false,hip:true,milliseconds:1000)
   seated.firingVehicle = "test"
   check(renderer.resolveLocalShot(seated) == nil, "Client outside the owned offline seat admitted a drive-by")
   renderer.installedOffline = true;renderer.driving = true;renderer.currentVehicleID = "test"
   renderer.groundVehicle = Bodies();renderer.groundVehicle?.chassisColliders = [12]
   renderer.presentedRemotePlayers = [Person(id:"other",position:SIMD3(0,9,0))]
   let shot = renderer.resolveLocalShot(seated)
   check(shot?.collisionComplete == true && shot?.claims.first?.target?.id == "other" &&
         shot?.pellets.first?.ray.origin == muzzle, "Own hull shielded a shot from the admitted seated muzzle")
   check(renderer.rayExclusions.last == [12], "The drive-by road ray must exclude only the firing chassis here")
   renderer.bulletCover = .hit(.init(distance:3))
   check(renderer.resolveLocalShot(seated)?.pellets.first?.world == true, "Excluding the firing car also removed a wall")
   renderer.bulletCover = .clear
   renderer.isPassenger = true
   check(renderer.resolveLocalShot(seated) == nil, "Passenger acquired offline driver shot authority")
   renderer.isPassenger = false;renderer.driving = false;renderer.installedOffline = false;renderer.currentVehicleID = nil
   renderer.groundVehicle = nil
  }
  do {
   renderer.installedOffline = true
   renderer.presentedRemotePlayers = []
   renderer.groundVehicle = Bodies()
   renderer.groundVehicle?.otherColliders = [55]
   renderer.groundVehicle?.shotColliders["test"] = [55]
   renderer.vehicleProxy = 55
   renderer.shotVehicles = [.init(owner:.registered("test","411"),mesh:1,body:matrix_identity_double4x4,
       low:SIMD3(-1,5,0),high:SIMD3(1,8,2))]
   let target = NativeLocalShots.Target(id:"test",kind:3,wheel:0,offlineVehicle:.parked(id:"test",incarnation:3))
   renderer.bulletVehicleHits = [.init(distance:6,target:target)]
   check(renderer.resolveLocalShot(input())?.offlineVehicleDamage(perPellet:30).first?.tyres == [0],
         "A parked physics proxy in the world mask shadowed its exact wheel target")
   renderer.bulletCover = .hit(.init(distance:2))
   check(renderer.resolveLocalShot(input())?.pellets.first?.world == true, "Excluding a vehicle proxy also removed wall cover")
   renderer.bulletCover = .clear
   renderer.shotVehicles = []
   check(renderer.resolveLocalShot(input())?.collisionComplete == false,
         "A vehicle lacking a shot mesh did not block the unresolved part of the ray")
   renderer.bulletVehicleHits = []
   renderer.vehicleProxy = nil
   renderer.groundVehicle = nil
   renderer.installedOffline = false
  }
  renderer.shotVehicles.removeAll()
  for distance in [Float(150),500,799] {
   renderer.presentedRemotePlayers=[Person(id:"far",position:SIMD3(0,distance,0))]
   check(renderer.canDraw(renderer.presentedRemotePlayers[0]),"Scoped drawing retained the near-only distance gate at \(distance)")
   check(renderer.demandedModels()==["authored"],"Scoped resource demand omitted an admitted far model")
   let frame=renderer.resolveLocalShot(input())
   check(frame?.claims.contains{$0.target?.id=="far"}==true,"Actual resolver discarded a loaded scoped human at \(distance)")
  }
  renderer.presentedRemotePlayers=[Person(id:"protected",position:SIMD3(0,20,0),passive:true)]
  check(renderer.resolveLocalShot(input())?.claims.allSatisfy{$0.target==nil}==true,"Actual ordinary resolver selected a passive human")
  check(renderer.presentedRemotePlayers.count==1 && renderer.canDraw(renderer.presentedRemotePlayers[0]) && renderer.demandedModels()==["authored"],"Protection removed visual/resource admission")
  renderer.presentedRemotePlayers[0].passive=false
  check(renderer.resolveLocalShot(input())?.claims.contains{$0.target?.id=="protected"}==true,"Actual ordinary resolver retained cleared protection")
  renderer.presentedRemotePlayers=[Person(id:"outside",position:SIMD3(0,900,0))]
  check(renderer.resolveLocalShot(input())?.claims.allSatisfy{$0.target==nil}==true,"Scope invented a target beyond its ray")
  renderer.presentedRemotePlayers=[Person(id:"far",position:SIMD3(0,200,0))]
  renderer.equippedWeapon=0
  check(renderer.resolveLocalShot(input())?.claims.contains{$0.target?.id=="far"}==true,"Captured final scoped marker depended on post-spend equipment")
  let completed=renderer.posedBodies.removeValue(forKey:.player("far"))!
  check(renderer.resolveLocalShot(input())?.claims.allSatisfy{$0.target==nil}==true,
        "Missing completed geometry invented a replacement capsule")
  renderer.posedBodies[.player("far")]=completed
  renderer.equippedWeapon=34;renderer.gameCameraFrame?.hidesPlayer=false
  check(!renderer.canDraw(renderer.presentedRemotePlayers[0])&&renderer.demandedModels().isEmpty,"Ordinary view changed its existing resource/draw budget")
  check(renderer.resolveLocalShot(input(false))?.claims.allSatisfy{$0.target==nil}==true,"Ordinary short ray invented a distant hit")
  renderer.gameCameraFrame?.hidesPlayer=true;renderer.skeletalActors=[:]
  check(renderer.resolveLocalShot(input())?.claims.allSatisfy{$0.target==nil}==true,"Unloaded resource became an invented human target")
  renderer.skeletalActors=["authored":1];renderer.presentedRemotePlayers[0].life=0
  check(renderer.resolveLocalShot(input())?.claims.allSatisfy{$0.target==nil}==true,"Dead remote became a live bullet target")
  renderer.presentedRemotePlayers[0].life=100;renderer.presentedRemotePlayers[0].ridingVehicleID="car"
  check(renderer.resolveLocalShot(input())?.claims.allSatisfy{$0.target==nil}==true,"Seated actor acquired a second standing target")
  renderer.presentedRemotePlayers.removeAll()
  renderer.presentedAmbientPedestrians=[.init(targetID:"p1",position:SIMD3(0,8,0),heading:0,dead:false,state:nil)]
  check(renderer.resolveLocalShot(input())?.claims.allSatisfy{$0.target==nil}==true,
        "Unready hosted NPC invented an upright capsule")
  renderer.posedBodies[.ambient(1)]=[.init(center:SIMD3(0,8,1.6),radius:0.15,piece:9,bone:5)]
  check(renderer.resolveLocalShot(input())?.claims.contains{$0.target?.id=="p1" && $0.target?.piece==9}==true,
        "Completed hosted NPC geometry did not reach the resolver")
  renderer.presentedAmbientPedestrians=[]
  renderer.installedActors["authored"] = Renderer.Avatar()
  renderer.installedCivilianPopulation = .init(walkers:[.init(id:11,model:7,health:70,feet:SIMD3(0,8,0),heading:0,isDown:true)])
  check(renderer.resolveLocalShot(input())?.claims.allSatisfy{$0.target==nil}==true,"Downed civilian retained a standing capsule")
  check(renderer.resolveLocalShot(input(height:0.26))?.claims.contains{$0.target?.id=="offline-civilian/11" && $0.target?.piece==9}==true,
        "Resolver skipped the rendered civilian pose")
  renderer.installedCivilianPopulation = .init(walkers:[.init(id:11,model:7,health:70,feet:SIMD3(0,8,0),heading:0)])
  check(renderer.resolveLocalShot(input())?.claims.contains{$0.target?.id=="offline-civilian/11" && $0.target?.piece==9}==true,
        "Standing civilian skipped its actual pose boundary")
  check(renderer.resolveLocalShot(input(height:0.26))?.claims.allSatisfy{$0.target==nil}==true,
        "Standing civilian pose was supplemented by an invented upright capsule")
  check(NativeLocalShots.scopedRange(camera:SIMD3(.nan,0,0),feet:.zero)==nil,"Invalid scope source produced a range")
  print("PASS \(checks) actual scoped target/draw/resource predicates and gun geometry; explicit actor/world/vehicle boundaries, no GPU/App/server/retail claim")
 }
}
