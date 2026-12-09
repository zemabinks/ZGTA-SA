// SPDX-License-Identifier: AGPL-3.0-only
// Portable authored geometry only. No original game/archive fixture.
import Foundation
import simd
var checks=0
func check(_ value:Bool,_ label:String){checks+=1;precondition(value,label)}
func near(_ value:Double,_ expected:Double,_ label:String,_ epsilon:Double=0.00001){check(value.isFinite && abs(value-expected)<=epsilon,label)}
final class Ground {
 let world=SwiftRapierWorld(gravity:.zero)!
 var otherColliders=Set<UInt64>(),chassisColliders=Set<UInt64>(),ready=true
 func isCellLoaded(_ name:String)->Bool{ready}
}
final class Person {struct Queries{let walker:UInt64,probe:UInt64};var queries:Queries?}
final class LightingOwner {
 struct Surface {let lighting:UInt8}
 struct Metadata {let surface:Surface?}
 var byte:UInt8?=0xA5
 var owned=Set<UInt64>()
 func metadata(collider:UInt64,triangle:Int?)->Metadata? {owned.contains(collider) ? byte.map{.init(surface:.init(lighting:$0))}:nil}
}
struct LightingSection {
 let owner:LightingOwner
 var coverage=Float.greatestFiniteMagnitude
 func residentCoveredDistance(from:SIMD3<Float>,direction:SIMD3<Float>,distance:Float)->Float{min(distance,coverage)}
}
final class Carrier {
 var groundVehicle:Ground?=Ground(),remoteSuspensionRayBudget=64,isInterior=false
 var vehicleLightingRayBudget=16,pedestrianLightingRayBudget=8,installedSectionCollision:LightingSection?
 var character:Person?,collisionRequests=NativeCollisionRequests(),activeDetails=Set<String>(),desiredPhysicsCells=Set<String>(),loads=[String]()
 func loadCollision(name:String){loads.append(name)}
 func retireUnretainedCollisionLoads(){}
 // ACTUAL_CONTACT_METHOD
 func query(_ ray:NativeRemoteSuspension.Ray)->NativeRemoteSuspension.Contact{remoteSuspensionContact(ray)}
 func lightQuery(_ ray:NativeRemoteSuspension.Ray)->NativeRemoteSuspension.Contact{remoteSuspensionContact(ray,lighting:true)}
 func pedestrianQuery(_ ray:NativeRemoteSuspension.Ray)->NativeRemoteSuspension.Contact{remoteSuspensionContact(ray,pedestrianLighting:true)}
}
enum Transform {
 // ACTUAL_TRANSFORM_METHOD
}
let wheelRows:[[String:Any]]=[(true,true),(false,true),(true,false),(false,false)].map{front,left in
 ["centre":[left ? -0.9:0.9,0.45,front ? -1.6:1.6],"radius":0.35,"front":front,"left":left]
}
let row:[String:Any]=["id":420,"kind":"car","origin":0.8,"table":["flags":0,"upper":0.25,"lower": -0.15],"wheels":wheelRows]
let config=NativeRemoteSuspension.Configuration(row)!
for angle in [0.0,0.12,-0.18] {
 let carrier=Carrier(),world=carrier.groundVehicle!.world
 let rotation=simd_quatd(angle:angle,axis:SIMD3(0,0,1)),normal=SIMD3<Float>(rotation.act(SIMD3(0,1,0)))
 _=world.addBox(halfExtents:SIMD3(10,0.1,10),position: -normal*0.1,rotation:simd_quatf(vector:SIMD4<Float>(rotation.vector)))
 let selfBody=world.addBody(kind:.kinematicPosition,position:SIMD3(0,0.5,0))!
 _=world.addBox(halfExtents:SIMD3(2,0.05,3),body:selfBody)
 let dynamicBody=world.addBody(kind:.dynamic,position:SIMD3(0,0.3,0))!
 _=world.addBox(halfExtents:SIMD3(2,0.025,3),body:dynamicBody)
 world.step()
 let bodyBefore=world.bodyState(selfBody)!
 let matrix=Transform.transform(position:SIMD3(0,0.001,0),rotation:rotation,origin:config.origin)
 let frame=NativeRemoteSuspension.sample(config,model:matrix,query:carrier.query)!
 let n=SIMD3<Double>(SwiftRapierWorld.rapierToGTA(normal))
 for wheel in config.wheels {
  let local=wheel.centre+SIMD3(0,0,frame.offsets[wheel.index])
  let point=matrix*SIMD4<Float>(SIMD3<Float>(local),1)
  // Independent geometric contact condition, without reproducing the travel
  // formula: the posed tire sphere is tangent to the authored plane.
  near(simd_dot(n,SIMD3<Double>(Double(point.x),Double(point.y),Double(point.z)))-wheel.radius,0,"Posed tire is not tangent to plane")
 }
 let bodyAfter=world.bodyState(selfBody)!
 check(bodyBefore.position==bodyAfter.position && bodyBefore.rotation.vector==bodyAfter.rotation.vector,"Visual query changed authoritative body")
 for fps in [15,30,60,120,144] {for _ in 0..<3 {
  carrier.remoteSuspensionRayBudget=64
  let repeated=NativeRemoteSuspension.sample(config,model:matrix,query:carrier.query)!
  check(repeated.offsets==frame.offsets,"Frame schedule \(fps) altered travel")
 }}
 carrier.groundVehicle!.ready=false;carrier.remoteSuspensionRayBudget=64
 check(NativeRemoteSuspension.sample(config,model:matrix,query:carrier.query)==nil,"Unloaded collision manufactured ground")
 carrier.groundVehicle=nil
 check(NativeRemoteSuspension.sample(config,model:matrix,query:carrier.query)==nil,"No world manufactured ground")
}
let carrier=Carrier(),world=carrier.groundVehicle!.world
let baseCollider=world.addBox(halfExtents:SIMD3(10,0.1,10),position:SIMD3(0,-0.1,0))!
let curbCollider=world.addBox(halfExtents:SIMD3(2,0.075,0.3),position:SIMD3(0,0.075,-1.6))!;world.step()
let matrix=Transform.transform(position:SIMD3(0,0.001,0),rotation:simd_quatd(angle:0,axis:SIMD3(0,1,0)),origin:config.origin)
let curb=NativeRemoteSuspension.sample(config,model:matrix,query:carrier.query)!
near(curb.offsets[0]-curb.offsets[1],0.15,"Independent front curb travel")
near(curb.offsets[2]-curb.offsets[3],0.15,"Independent opposite curb travel")
var airborne=matrix;airborne.columns.3.z+=3;carrier.remoteSuspensionRayBudget=64
let air=NativeRemoteSuspension.sample(config,model:airborne,query:carrier.query)!
check(air.contacts.allSatisfy{!$0},"Airborne contact invented")
for wheel in config.wheels{near(air.offsets[wheel.index],config.lower,"Airborne travel is not full droop",0)}
for kind in ["bike","boat","train","plane","heli"] {var unsupported=row;unsupported["kind"]=kind;check(NativeRemoteSuspension.Configuration(unsupported)==nil,"Unsupported rig class")}
var hydraulic=row;hydraulic["hydraulics"]=true;check(NativeRemoteSuspension.Configuration(hydraulic)==nil,"Hydraulic owner replaced")
var invalid=row;invalid["table"]=["flags":0,"upper": -1,"lower":1];check(NativeRemoteSuspension.Configuration(invalid)==nil,"Invalid travel metadata")
for contact:NativeRemoteSuspension.Contact in [.hit(distance:.nan,normal:SIMD3(0,0,1)),.hit(distance: -1,normal:SIMD3(0,0,1)),.hit(distance:100,normal:SIMD3(0,0,1)),.hit(distance:0,normal:.zero)] {
 check(NativeRemoteSuspension.sample(config,model:matrix,query:{_ in contact})==nil,"Malformed contact accepted")
}
var upsideDown=matrix;upsideDown.columns.1.y = -1;upsideDown.columns.2.z = -1
check(NativeRemoteSuspension.sample(config,model:upsideDown,query:{_ in .clear})==nil,"Upside-down car projected")
carrier.remoteSuspensionRayBudget=0
if case .unavailable=carrier.query(.init(origin:SIMD3(0,0,1),direction:SIMD3(0,0,-1),distance:2)){checks+=1}else{fatalError("Query budget bypassed")}
let obstructed=Carrier(),obstructedWorld=obstructed.groundVehicle!.world
_=obstructedWorld.addBox(halfExtents:SIMD3(2,0.05,2),position:SIMD3(0,-0.05,0))
for index in 0..<17 {
 let body=obstructedWorld.addBody(kind:.kinematicPosition,position:SIMD3(0,0.9-Float(index)*0.025,0))!
 _=obstructedWorld.addBox(halfExtents:SIMD3(1,0.005,1),body:body)
}
obstructedWorld.step()
if case .unavailable=obstructed.query(.init(origin:SIMD3(0,0,1),direction:SIMD3(0,0,-1),distance:2)){checks+=1}else{fatalError("Obstruction limit fabricated known-clear coverage")}
let flat=NativeRemoteSuspension.sample(config,model:matrix,tyres:[1,0,0,0],query:{_ in .hit(distance:0.6,normal:SIMD3(0,0,1))})!
near(flat.offsets[0],config.upper+0.35*0.75-0.6,"Flat tire effective radius")
let missing=NativeRemoteSuspension.sample(config,model:matrix,tyres:[2,0,0,0],query:{_ in .hit(distance:0.6,normal:SIMD3(0,0,1))})!
near(missing.offsets[0],config.lower,"Missing wheel cannot claim support",0)
check(!missing.contacts[0],"Missing wheel marked contact")
let metadata=LightingOwner();metadata.owned=[baseCollider,curbCollider];carrier.installedSectionCollision=LightingSection(owner:metadata)
let lightFrame=NativeRemoteSuspension.sample(config,model:matrix,query:carrier.lightQuery)!
check(lightFrame.lightingSamples==Array(repeating:0xA5,count:4),"Actual bounded static ray lost the COL metadata byte")
check(lightFrame.offsets==curb.offsets,"Metadata projection changed suspension travel: \(lightFrame.offsets) vs \(curb.offsets)")
carrier.vehicleLightingRayBudget=16;carrier.groundVehicle!.ready=false
check(NativeRemoteSuspension.sample(config,model:matrix,query:carrier.lightQuery)?.lightingSamples==lightFrame.lightingSamples,"Installed COL incorrectly depended on prepared-browser cell residency")
carrier.installedSectionCollision?.coverage=0;carrier.vehicleLightingRayBudget=16
check(NativeRemoteSuspension.sample(config,model:matrix,query:carrier.lightQuery)==nil,"Missing installed coverage invented a lit floor")
carrier.installedSectionCollision?.coverage=Float.greatestFiniteMagnitude
carrier.vehicleLightingRayBudget=0
if case .unavailable=carrier.lightQuery(.init(origin:SIMD3(0,0,1),direction:SIMD3(0,0,-1),distance:2)){checks+=1}else{fatalError("Lighting query budget bypassed")}
check(carrier.remoteSuspensionRayBudget==0,"Lighting changed the independently exhausted visual-suspension budget")
// Original installed COL placements use kinematicPosition bodies. Membership
// in that exact owner, rather than the body kind alone, certifies map support.
let mapBody=world.addBody(kind:.kinematicPosition,position:SIMD3(0,0.25,0))!
let mapCollider=world.addBox(halfExtents:SIMD3(3,0.02,3),body:mapBody)!
metadata.owned.insert(mapCollider);world.step();carrier.vehicleLightingRayBudget=16
let mapFrame=NativeRemoteSuspension.sample(config,model:matrix,query:carrier.lightQuery)!
check(mapFrame.lightingSamples==Array(repeating:0xA5,count:4),"Installed kinematic COL support was rejected")
check(mapFrame.offsets != lightFrame.offsets,"Kinematic COL was skipped for a lower fixed surface")
let pedRay=NativeRemoteSuspension.Ray(origin:SIMD3(0,0,1),direction:SIMD3(0,0,-1),distance:2)
let carBudget=carrier.vehicleLightingRayBudget,visualBudget=carrier.remoteSuspensionRayBudget
if case .hit(_,let normal,let byte)=carrier.pedestrianQuery(pedRay) {
 check(byte==0xA5 && normal.z>0.99,"Actual pedestrian ray lost the owned COL lighting/normal")
} else {fatalError("Actual pedestrian ray did not reach owned map support")}
check(carrier.vehicleLightingRayBudget==carBudget && carrier.remoteSuspensionRayBudget==visualBudget,
      "Pedestrian contact consumed a vehicle projection budget")
carrier.pedestrianLightingRayBudget=0
if case .unavailable=carrier.pedestrianQuery(pedRay){checks+=1}else{fatalError("Pedestrian query budget bypassed")}
let foreign=world.addBody(kind:.kinematicPosition,position:SIMD3(0,0.35,0))!
_=world.addBox(halfExtents:SIMD3(3,0.02,3),body:foreign);world.step();carrier.vehicleLightingRayBudget=16
let foreignFrame=NativeRemoteSuspension.sample(config,model:matrix,query:carrier.lightQuery)!
check(foreignFrame.offsets==mapFrame.offsets,"Foreign kinematic vehicle became floor support")
metadata.owned.remove(mapCollider);carrier.vehicleLightingRayBudget=16
let retired=NativeRemoteSuspension.sample(config,model:matrix,query:carrier.lightQuery)!
check(retired.offsets==lightFrame.offsets,"Retired map owner retained kinematic support authority")
check(NativeRemoteSuspension.Configuration(hydraulic,lightingOnly:true) != nil,"Read-only lighting rejected hydraulic wheel metadata")
let cache=NativeVehicleLightingContacts(),source=NSObject(),asset=NSObject()
var rays=0
func cached(_ time:Double,_ samples:[UInt8?]=[],world:NSObject=source,model:NSObject=asset,pose:simd_float4x4=matrix)->[UInt8?] {
 cache.samples(token:"registered-car",world:world,asset:model,pose:pose,physical:samples,configuration:config,now:time) {_ in
  rays+=1;return .hit(distance:0.6,normal:SIMD3(0,0,1),lighting:0x0F)
 }
}
let owned:[UInt8?]=[0,0xF0,0x0F,255]
check(cached(1,owned)==owned && rays==0,"Physical contact owner needlessly queried or lost zero")
check(cached(1.1)==owned && rays==0,"Driver-to-parked handoff lost original lighting")
check(cached(1.6)==Array(repeating:0x0F,count:4) && rays==4,"Expired projection did not refresh")
_ = cached(1.7,world:NSObject());check(rays==8,"New world reused previous-world lighting")
_ = cached(1.8,model:NSObject());check(rays==12,"New asset reused previous-resource lighting")
var moved=matrix;moved.columns.3.x+=2
_ = cached(1.9,pose:moved);check(rays==16,"Moved vehicle reused unrelated floor lighting")
_ = cached(1.0);check(rays==20,"Backward clock preserved an old projection")
let unknown=cache.samples(token:"missing",world:source,asset:asset,pose:matrix,physical:[],configuration:config,now:2,query:{_ in .unavailable})
check(unknown.isEmpty,"Unavailable coverage invented contact lighting")
weak var released:NSObject?
do {let temporary=NSObject();released=temporary;_ = cache.samples(token:"weak",world:temporary,asset:asset,pose:matrix,physical:owned,configuration:nil,now:2,query:{_ in .unavailable})}
check(released==nil,"Lighting cache retained the previous installed world")
print("PASS portable authored remote-suspension: \(checks) checks; real native Rapier, planes/curb, moving self-colliders, unloaded world and frame schedules. No original game input.")
