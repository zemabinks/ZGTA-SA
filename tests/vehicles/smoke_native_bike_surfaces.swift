// SPDX-License-Identifier: AGPL-3.0-only
// Authored stationary car on a moving physical deck; actual native ray and force owners.
@main enum BikeSurfaceSmoke {
 typealias V=SIMD3<Double>
 static func main() throws {
  let output=URL(fileURLWithPath:CommandLine.arguments[1]);var rows=[[String:Any]]();var differences=0
  for pedalled in [false,true] {for owner in ["driven","unattended"] {for dt in [1.0/30,1.0/60,1.0/120] {for speed:Float in [0,4,-4] {for spin:Float in [0,0.4] {
   let world=SwiftRapierWorld()!,rigid=world.addBody(kind:.dynamic,position:SIMD3(0,0.6,0))!
   let deck=world.addBody(kind:.kinematicVelocity,position:SIMD3(0,-0.1,0))!
   let collider=world.addBox(halfExtents:SIMD3(20,0.1,20),body:deck)!
   world.setColliderGroups(collider,collision:0x0087ffff,solver:0xffffffff);world.setColliderQueryMetadata(collider,surface:2,material:0)
   world.setVelocities(deck,linear:SIMD3(speed,0,0),angular:SIMD3(0,spin,0));world.step()
   let table=NativeVehicleDynamics.Table(model:900,values:["mass":180.0,"turnMass":300.0])
   let solver=NativeBikeDynamics(configuration:.init(table:table,origin:0,front:.init(at:SIMD3(0,1,-0.4),radius:0.35),rear:.init(at:SIMD3(0,-1,-0.4),radius:0.35),parameters:["maxLean":0.5,"desLean":0.95,"speedSteer":1],pedalled:pedalled),random:{0.37})!
   let state=NativeVehicleDynamics.BodyState(position:SIMD3(0,0.6,0),rotation:simd_quatd(ix:0,iy:0,iz:0,r:1),linearVelocity:.zero,angularVelocity:.zero)
   let body=rigid
   // ACTUAL_NATIVE_WHEEL_CAST
   let query=owner=="driven" ? cast:ray
   var input=NativeVehicleDynamics.Input();input.throttle=0.2
   var result:NativeVehicleDynamics.Output!
   for _ in 0..<4 {result=solver.step(delta:dt,input:input,body:state,raycast:query)}
   let p=world.velocity(at:SIMD3(0,0,0),of:deck)!
   precondition(result.wheels.filter{$0.compression<1}.count==4,"Authored physical deck missed the actual wheel rays")
   let responds = speed != 0 ? result.linearVelocity.x*Double(speed)>0.1 : spin != 0 ? result.angularVelocity.y*Double(spin)>0.005 : abs(result.linearVelocity.x)<1e-6 && abs(result.angularVelocity.y)<1e-6
   world.removeBody(deck);world.step()
   let released=solver.step(delta:dt,input:input,body:state,raycast:query)
   let clears = abs(released.linearVelocity.x)<1e-6 && abs(released.angularVelocity.y)<1e-6
   if !responds || !clears {differences += 1}
   rows.append(["pedalled":pedalled,"owner":owner,"responds":responds,"clearedRemovedSurface":clears,"delta":dt,"deckSpeed":speed,"deckSpin":spin,"actualPointVelocity":[p.x,p.y,p.z],"carVelocity":[result.linearVelocity.x,result.linearVelocity.y,result.linearVelocity.z],"carAngular":[result.angularVelocity.x,result.angularVelocity.y,result.angularVelocity.z],"contactWheels":result.wheels.filter{$0.compression<1}.count])
  }}}}}
  try JSONSerialization.data(withJSONObject:["status":differences==0 ? "PASS":"FAIL","differences":differences,"cases":rows,"scope":"Authored standalone motorcycle/bicycle/deck states with real Rapier raycasts and actual NativeGroundVehicle cast, actual force solver. No integrated driving, original handling, mass parity, normal App or retail claim."],options:[.prettyPrinted,.sortedKeys]).write(to:output)
  precondition(differences==0,"Wheel contact ignored physical surface motion or retained it after removal")
  print("PASS \(rows.count) actual motorcycle/bicycle moving-wheel force and surface-removal contexts")
 }
}
