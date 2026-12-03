// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import simd
@main enum TowRestSmoke {
 static func main() throws {
  let output=URL(fileURLWithPath:CommandLine.arguments[1]);var rows=[[String:Any]]();var differences=0
  for parentSpeed:Float in [0,0.1,-0.1] {
   let scene=NativeGroundVehicle()!,world=scene.world
   func model(_ id:Int,_ kind:String)->[String:Any] {
    let wheels=[(true,true),(false,true),(true,false),(false,false)].map{pair->[String:Any] in
     let (front,left)=pair
     return ["centre":[left ? -0.92:0.92,-0.35,front ? -1.63719:1.64388],"radius":0.35,"front":front,"left":left]
    }
    return ["id":id,"solverSupported":true,"kind":kind,"origin":0.0,"table":[:],"wheels":wheels,
      "chassis":[["kind":"box","centre":[0.0,0.0,0.0],"halfExtents":[0.8,0.2,1.7],"friction":0.5]],
      "bounds":["box":["min":[-0.8,-1.7,-0.2],"max":[0.8,1.7,0.2]]]]
   }
   func coupling(_ id:Int,_ kind:String)->[String:Any] {
    ["id":id,"kind":kind,"origin":0.0,"minimum":[-0.8,-1.7,-0.2],"maximum":[0.8,1.7,0.2],
     "frontAnchor":[0.0,0.0,-2.0],"rearAnchor":[0.0,0.0,2.0],"trailerAnchor":[0.0,0.0,-2.0],"targets":[901]]
   }
   let data=try JSONSerialization.data(withJSONObject:["models":["900":model(900,"car"),"901":model(901,"trailer")]])
   let profiles=try JSONSerialization.data(withJSONObject:["version":1,"models":["900":coupling(900,"car"),"901":coupling(901,"trailer")]])
   precondition(scene.loadDefinitions(data)==2 && scene.loadCouplingDefinitions(profiles)==2)
   let floor=world.addBox(halfExtents:SIMD3(100,0.1,100),position:SIMD3(0,-0.1,0))!
   world.setColliderGroups(floor,collision:0x0087ffff,solver:0xffffffff);world.setColliderQueryMetadata(floor,surface:2,material:0)
   precondition(scene.enter(model:"900",modelPosition:SIMD3(0,0,0.8),heading:0,bodyPose:.init(position:SIMD3(0,0.8,0),rotation:simd_quatd(angle:0,axis:SIMD3(0,1,0)))))
   let parent=scene.ownedCouplingVehicle(id:"cab")!.body!
   let source=NativeOtherVehicles.Pose(id:"tail",code:"901",position:SIMD3(0,-4,0.8),heading:0,pitch:0,roll:0)
   scene.synchronizeOtherVehicles([source],excluding:"cab",near:source.position,promoteNear:source.position,delta:0)
   let coupler=NativeVehicleCoupling(ground:scene);coupler.reset(connection:"authored");coupler.setOwnedVehicle("cab")
   let link=NativeVehicleCoupling.Link(parent:"cab",trailer:"tail",kind:.trailer)
   precondition(coupler.applyTopology([link],revision:1,connection:"authored",nowMilliseconds:1) && coupler.activeJointCount==1,"Actual confirmed tow did not create a joint")
   var child=scene.otherCouplingVehicle(id:"tail")!.body!
   world.step()
   var clock=1.0
   scene.onCouplingStep={_ in clock += 1;coupler.update(nowMilliseconds:clock)}
   func checkForce(_ phase:String,reset:Bool) {
    world.setBodyState(.init(position:SIMD3(0,0.8,4),rotation:simd_quatf(angle:0,axis:SIMD3(0,1,0)),linearVelocity:SIMD3(0,0,0.1)),for:child)
    // Observe the real unattended force write before joint integration.
    world.beforeStep?(1/60)
    let velocity=world.bodyState(child)!.linearVelocity
    let passed=reset ? velocity == .zero:simd_length(velocity)>0.01
    if !passed {differences += 1}
    rows.append(["phase":phase,"parentSpeed":parentSpeed,"expectedIdleReset":reset,"passed":passed,"childAfterForce":[velocity.x,velocity.y,velocity.z],"confirmedJoints":coupler.activeJointCount,"childHauled":scene.otherCouplingVehicle(id:"tail")!.hauled])
   }
   world.setVelocities(parent,linear:SIMD3(0,0,parentSpeed),angular:.zero)
   checkForce("initial",reset:parentSpeed==0)
   world.setVelocities(parent,linear:.zero,angular:SIMD3(0,0.3,0))
   checkForce("parent-rotation-only",reset:true)
   world.setVelocities(parent,linear:SIMD3(0,0,0.1),angular:.zero)
   checkForce("parent-restart",reset:false)
   precondition(coupler.applyTopology([],revision:2,connection:"authored",nowMilliseconds:clock+1) && coupler.activeJointCount==0)
   checkForce("unhooked",reset:true)
   precondition(coupler.applyTopology([link],revision:3,connection:"authored",nowMilliseconds:clock+2) && coupler.activeJointCount==1)
   child=scene.otherCouplingVehicle(id:"tail")!.body!
   checkForce("rehooked",reset:false)
   world.removeBody(parent)
   checkForce("parent-removed",reset:true)
   precondition(coupler.activeJointCount==0 && !scene.otherCouplingVehicle(id:"tail")!.hauled,"Removed tow parent retained physical ownership")
   coupler.reset()
  }
  try JSONSerialization.data(withJSONObject:["status":differences==0 ? "PASS":"FAIL","differences":differences,"cases":rows,"scope":"Authored car/trailer definitions and physical states; actual confirmed topology/joint, pool and unattended force callback before joint integration. No original assets, normal App, complete tow simulation or retail claim."],options:[.prettyPrinted,.sortedKeys]).write(to:output)
  precondition(differences==0,"The actual tow parent did not govern the classic idle reset")
  print("PASS \(rows.count) actual tow idle/reset/release ownership contexts")
 }
}
