// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import simd
@main enum OriginProbe {
 typealias V=SIMD3<Double>
 static func main()throws {
  var cases=[[String:Any]]()
  for centre:SIMD3<Float> in [.zero,SIMD3(0.4,0.15,-0.3)] {
   for spin:Float in [-0.7,0,0.7] {
    for yaw:Float in [0,0.6,1.4] {
     let world=SwiftRapierWorld(gravity:.zero)!
     let rotation=simd_quatf(angle:yaw,axis:SIMD3(0,1,0))
     let body=world.addBody(position:.zero,rotation:rotation,mass:.init(value:20,centre:centre,turnMass:8))!
     let shape=world.addBox(halfExtents:SIMD3(4,0.2,4),body:body)!
     precondition(world.setColliderGroups(shape,collision:0x0002ffff,solver:0xffffffff))
     world.step()
     var state=world.bodyState(body)!;state.linearVelocity=SIMD3(1,0,0);state.angularVelocity=SIMD3(0,spin,0)
     precondition(world.setBodyState(state,for:body))
     let scene=NativeVehicleSupportScene(world:world),owner=NativeMovingSupport(scene:scene)
     var head=V(0.8,1.92,0.3)
     let actor=NativeMovingSupport.Actor(grounded:true,rising:0,fits:{_,_ in true},stand:{})
     owner.settle(actor:actor,head:&head)
     precondition(owner.riding,"Actual native support ray required")
     let feet=head-V(0,1.7,0)
     var expected=V(world.velocity(at:SIMD3<Float>(feet),of:body)!);expected.y=0
     _=owner.carry(delta:1.0/60,actor:actor,head:&head)
     // Leave the actual support mesh. No jump request retires this ride.
     head.x += 5
     let falling=NativeMovingSupport.Actor(grounded:false,rising:-1,fits:{_,_ in true},stand:{})
     owner.settle(actor:falling,head:&head)
     let actual=owner.takeAirVelocity(jumping:false)!
     let error=simd_length(actual-expected)
     cases.append(["kind":"support-natural-release","centre":[centre.x,centre.y,centre.z],"spin":spin,"yaw":yaw,"error":error,"differs":error>0.00001])
     // Original jump inheritance deliberately retains COM linear speed.
     let jump=NativeMovingSupport(scene:scene);head=feet+V(0,1.7,0)
     jump.settle(actor:actor,head:&head)
     let launch=jump.takeAirVelocity(jumping:true)!
     precondition(simd_length(launch-V(1,0,0))<0.00001,"Jump linear-speed contract changed")
    }
   }
  }
  for centre:SIMD3<Float> in [.zero,SIMD3(0.4,0.15,-0.3)] {
   for spin:Float in [-0.7,0,0.7] {
    let world=SwiftRapierWorld(gravity:.zero)!
    let body=world.addBody(position:SIMD3(0,1.35,-1.8),mass:.init(value:20,centre:centre,turnMass:8))!
    let shape=world.addBox(halfExtents:SIMD3(1,1.35,1),body:body)!
    precondition(world.setColliderGroups(shape,collision:0x0087ffff,solver:0xffffffff))
    world.step()
    var state=world.bodyState(body)!;state.linearVelocity=SIMD3(0.2,0,0);state.angularVelocity=SIMD3(0,spin,0)
    precondition(world.setBodyState(state,for:body))
    let queries=NativeRapierClimbQueries(world:world,excluded:[])
    let ledge=queries.find(feet:.zero,heading:0)!
    let frame=ledge.carrier!.current()!
    let point=ledge.hold+V(0.2,0.4,0.1)
    let expected=V(world.velocity(at:SIMD3<Float>(point),of:body)!)
    let error=simd_length(frame.pointVelocity(at:point)-expected)
    cases.append(["kind":"accepted-climb-point","centre":[centre.x,centre.y,centre.z],"spin":spin,"error":error,"differs":error>0.00001])
   }
  }
  let differences=cases.filter{$0["differs"]as! Bool}.count
  precondition(differences==0,"Offset mass centre changed support/climb point speed")
  let output:[String:Any]=["status":"PASS","cases":cases,"differences":differences]
  try JSONSerialization.data(withJSONObject:output,options:[.prettyPrinted,.sortedKeys]).write(to:URL(fileURLWithPath:CommandLine.arguments[1]))
 }
}
