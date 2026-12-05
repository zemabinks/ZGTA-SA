import Foundation
import simd
final class SupportAnimatorProbe {
 var floored=false,knocks:[String]=[]
 func knock(_ value:String)->Bool{knocks.append(value);return true}
}
struct SupportModeProbe {var on=false}
struct RemotePlayer {let id:String,vehicleID:String?;var velocity=SIMD3<Float>.zero,angularVelocity=SIMD3<Float>.zero;var ridingVehicleID:String?,supportVehicleID:String?,supportOffset=SIMD3<Float>.zero;var legacyFootSupport:NativeSAMPProtocol.FootSupport?,packetReceivedAt=Double.infinity}
final class SupportRuntime {
 let groundVehicle:NativeGroundVehicle?,character:NativeCharacterController?
 let supportScene:NativeVehicleSupportScene?,movingSupport:NativeMovingSupport?
 lazy var legacyCollisionWorld=groundVehicle.flatMap{try?NativeRenderWareCollisionWorld(world:$0.world)}
 var legacyCollisionHandles:[UInt16:[NativeRenderWareCollisionWorld.Handle]]=[:]
 var legacyObjectCreatedAt:[UInt16:Double]=[:]
 var ambientTrafficBodies:NativeAmbientTrafficBodies?
 var legacyObjectClock=NativeSAMPObjectSimulationClock()
 var stepProbeHandle:NativeRenderWareCollisionWorld.Handle?,stepProbeOrigin:Double?
 var stepProbeTimes:[Double]=[],stepProbeOrder:[String]=[]
 var health=100,driving=false,climb:Int?,swimController=SupportModeProbe(),personalFlight=SupportModeProbe()
 let footLocomotion=NativeFootLocomotion()
 var actorHeading:Float=0,crouching=false,footAnimator:SupportAnimatorProbe?=SupportAnimatorProbe()
 var remotePlayers:[RemotePlayer]=[],currentVehicleID:String?
 struct PresentedVehicle { let transform: simd_float4x4 }
 var renderedVehicles: [String: PresentedVehicle] = [:]
 func sharedVehicleFrame(id: String) -> PresentedVehicle? { renderedVehicles[id] }
 func displaceClosingInstalledTraffic(delta: Double) { precondition(ambientTrafficBodies == nil) }
 init(_ root:URL) throws {
  let ground=NativeGroundVehicle()!,scene=NativeVehicleSupportScene(world:ground.world)
  groundVehicle=ground;character=NativeCharacterController(world:ground.world)!;supportScene=scene;movingSupport=NativeMovingSupport(scene:scene)
  let physics=try Data(contentsOf:root.appendingPathComponent("local-only/site/game/native/vehicles.physics.json"));precondition(ground.loadDefinitions(physics)==212)
  let coupling=try Data(contentsOf:root.appendingPathComponent("local-only/selfhost/coupling-catalog.json"));precondition(ground.loadCouplingDefinitions(coupling)==212)
  let treads=try Data(contentsOf:root.appendingPathComponent("local-only/selfhost/tread-catalog.json"));precondition(scene.load(treads))
  ground.onOtherCollidersChanged = {[weak self] in self?.character?.otherColliders=ground.otherColliders}
  configureMovingSupport()
 }
 func sync(_ id:String,model:String,x:Float=0,heading:Float=0,work:Int=0) {
  let poses:[NativeOtherVehicles.Pose]=[.init(id:id,code:model,position:SIMD3(x,0,3),heading:heading,pitch:0,roll:0,work:work,occupied:true)]
  groundVehicle!.synchronizeOtherVehicles(poses,excluding:nil,near:SIMD3(x,0,3),delta:1/60)
  character!.otherColliders=groundVehicle!.otherColliders;synchronizeMovingSupport()
 }
 func tick(_ delta:Double=1/60,displacement:SIMD3<Float> = .zero,jump:Double=0,ready:Bool=true)->NativeCharacterController.Output {
  character!.update(delta:delta,displacement:displacement,jump:jump,geometryReady:ready)
 }
 func remoteAt(_ player:RemotePlayer)->SIMD3<Float>?{remoteSupportPosition(player)}
 func boundClimbBody(_ body:UInt64)->(()->UInt64?)?{climbBodyResolver(for:body)}
 func installAuthoredObject(_ id:UInt16=900,localX:Float=0)throws->NativeRenderWareCollisionWorld.Handle {
  let surface=NativeRenderWareCollision.Surface(material:0,flags:nil,brightness:nil,lighting:255)
  let mesh=NativeRenderWareCollision.Mesh(vertices:[SIMD3(localX-4,-4,0),SIMD3(localX+4,-4,0),SIMD3(localX+4,4,0),SIMD3(localX-4,4,0)],
   faces:[.init(a:0,b:1,c:2,surface:surface),.init(a:0,b:2,c:3,surface:surface)])
  let model=NativeRenderWareCollision.Model(version:.col3,name:"own_support_fixture",modelID:0,
   bounds:.init(minimum:SIMD3(localX-4,-4,0),maximum:SIMD3(localX+4,4,0),center:SIMD3(localX,0,0),radius:6),flags:2,
   spheres:[],boxes:[],mesh:mesh,faceGroups:[],shadowMesh:nil)
  let part=UInt64(legacyCollisionHandles[id]?.count ?? 0)
  let handle=try legacyCollisionWorld!.insert(.init(id:UInt64(id)<<32 | part,model:model,transform:.init(position:SIMD3(0,0,3)),cameraCollision:false))
  legacyCollisionHandles[id,default:[]].append(handle)
  legacyObjectCreatedAt[id]=0
  precondition(groundVehicle!.world.step());synchronizeMovingSupport();return handle
 }
 func moveAuthoredObject(_ handle:NativeRenderWareCollisionWorld.Handle,x:Float,yaw:Float)throws {
  try legacyCollisionWorld!.move(handle,to:.init(position:SIMD3(x,0,3),rotation:simd_quatf(angle:yaw,axis:SIMD3(0,0,1))))
 }
 func removeAuthoredObject(_ id:UInt16=900) {
  legacyObjectCreatedAt.removeValue(forKey:id)
  for handle in legacyCollisionHandles.removeValue(forKey:id) ?? []{precondition(legacyCollisionWorld!.remove(handle))}
  synchronizeMovingSupport()
 }
 func configureObjectStepProbe(_ handle:NativeRenderWareCollisionWorld.Handle) {
  stepProbeHandle=handle;stepProbeOrigin=nil;legacyObjectClock.reset()
  // ACTUAL_KINEMATIC_CALLBACK
  let prior=groundVehicle!.onCouplingStep
  groundVehicle!.onCouplingStep = {[weak self] delta in self?.stepProbeOrder.append("coupling");prior?(delta)}
 }
 /// Narrow staging delegate: the Renderer callback and fixed-step dispatcher
 /// remain actual source. Full Store/import resolution has its own gates.
 private func synchronizeLegacyObjectPhysics(at timestamp:Double) {
  stepProbeTimes.append(timestamp);stepProbeOrder.append("kinematic")
  if stepProbeOrigin==nil{stepProbeOrigin=timestamp}
  guard let handle=stepProbeHandle else{return}
  let elapsed=Float(timestamp-stepProbeOrigin!)
  try! legacyCollisionWorld!.move(handle,to:.init(position:SIMD3(elapsed*0.2,0,3),rotation:simd_quatf(angle:elapsed*0.05,axis:SIMD3(0,0,1))))
 }
 // ACTUAL_CALLBACKS
}
@main enum SupportRuntimeGate {
 static func main() throws {
  let root=URL(fileURLWithPath:CommandLine.arguments[1]);var checks=0
  func check(_ ok:Bool,_ message:String){checks+=1;precondition(ok,message)}
  for model in ["411","429","541"] {
   let app=try SupportRuntime(root),ground=app.groundVehicle!,character=app.character!,support=app.movingSupport!
   app.remotePlayers=[.init(id:"driver",vehicleID:"hood")]
   app.sync("hood",model:model)
   let body=ground.supportFrames().first!.body
   let floor=ground.world.addBox(halfExtents:SIMD3(30,0.1,30),position:SIMD3(0,2.9,0))!
   ground.world.setColliderGroups(floor,collision:131071,solver:0xffffffff)
   precondition(ground.world.step())
   character.reset(feet:SIMD3(1.62,0,3.015),grounded:true)
   _ = app.tick()
   check(app.footWireSupport==nil,"Standing next to model \(model) acquired vehicle support from the road")
   character.reset(feet:SIMD3(1.62,0,3.015),grounded:true)
   var groundedContact=false
   for frame in 0..<48 {
    _ = app.tick(displacement:frame<17 ? SIMD3(-0.06,0,0):.zero,jump:frame==0 ? 6.07:0)
    groundedContact = groundedContact || character.motor.groundContactBody==body
    if app.footWireSupport != nil{break}
   }
   check(app.footWireSupport?.id=="hood" && support.through==body,
         "A ground jump never acquired model \(model); grounded on chassis: \(groundedContact)")
   if model=="429" {
    check(groundedContact && support.excludedFromMotor==nil,"Banshee edge did not use the actual capsule ground contact")
   }
   let acquired=character.state.feet
   let startBody=ground.supportFrames().first!.position
   let startOffset=app.footWireSupport!.offset
   for step in 1...27 {
    app.sync("hood",model:model,x:Float(step)/60,heading:Float(step)/240)
    _ = app.tick()
    check(app.footWireSupport?.id=="hood" && character.state.grounded,"Model \(model) dropped the rider during a turn")
   }
   let bodyTravel=simd_distance(ground.supportFrames().first!.position,startBody)
   check(bodyTravel>0.05 && simd_distance(character.state.feet,acquired)>0.05,
         "Model \(model) body and rider did not both move: \(bodyTravel), \(acquired), \(character.state.feet)")
   check(simd_distance(app.footWireSupport!.offset,startOffset)<0.075,"Standing actor drifted on model \(model)")
   _ = app.tick(displacement:SIMD3(0.08,0,0),jump:6.07)
   check(app.footWireSupport==nil && character.state.rising>0,"Jump away from model \(model) kept its attachment")
  }
  for rate in [15,30,60,120] {
   let app=try SupportRuntime(root),ground=app.groundVehicle!,character=app.character!
   app.remotePlayers=[.init(id:"driver",vehicleID:"banshee")]
   app.sync("banshee",model:"429")
   let floor=ground.world.addBox(halfExtents:SIMD3(30,0.1,30),position:SIMD3(0,2.9,0))!
   ground.world.setColliderGroups(floor,collision:131071,solver:0xffffffff)
   precondition(ground.world.step())
   character.reset(feet:SIMD3(1.62,0,3.015),grounded:true)
   let delta=1/Double(rate)
   for frame in 0..<rate {
    _ = app.tick(delta,displacement:Double(frame)*delta<17.0/60 ? SIMD3(Float(-3.6*delta),0,0):.zero,
                 jump:frame==0 ? 6.07:0)
    if app.footWireSupport != nil{break}
   }
   check(app.footWireSupport?.id=="banshee","Street jump missed Banshee at \(rate) Hz")
   for _ in 0..<rate*2 {
    _ = app.tick(delta,displacement:SIMD3(Float(3.6*delta),0,0))
    if app.footWireSupport==nil{break}
   }
   check(app.footWireSupport==nil,"Walking off Banshee retained support at \(rate) Hz")
   for _ in 0..<rate*2 { _ = app.tick(delta) }
   check(character.state.grounded && character.state.feet.z<3.1 && app.footWireSupport==nil,
         "Walk-off failed to settle on the road at \(rate) Hz: \(character.state.feet)")
  }
  for rate in [20,30,60,90,120] {
   let app=try SupportRuntime(root),ground=app.groundVehicle!,character=app.character!,scene=app.supportScene!,support=app.movingSupport!
   app.remotePlayers=[.init(id:"driver",vehicleID:"truck",velocity:SIMD3(1,0,0))]
   app.sync("truck",model:"403")
   let frame=ground.supportFrames().first!,origin=frame.position+SIMD3(0,8,0)
   guard let distance=scene.treadRay(body:frame.body,origin:origin,distance:20) else{preconditionFailure("Imported truck has no central support surface")}
   let feet=origin-SIMD3(0,distance-0.02,0)
   character.reset(feet:SwiftRapierWorld.rapierToGTA(SIMD3<Float>(feet)),grounded:true)
   for _ in 0..<5{_ = app.tick()}
   check(support.riding && support.held,"Actual Renderer callbacks failed to acquire occupied vehicle support")
   let attached=support.attachment!.at
   for index in 0..<rate*2 {
    app.sync("truck",model:"403",x:Float(index+1)/Float(rate),heading:Float(index+1)/Float(rate)*0.15)
    _ = app.tick(1/Double(rate))
    check(support.riding && support.held,"Moving support detached without a source release condition")
    check(simd_distance(support.attachment!.at,attached)<0.003,"Stationary character slides in vehicle-local axes")
    check(character.supportFeet != nil && simd_distance(character.supportFeet!,SwiftRapierWorld.rapierToGTA(SIMD3<Float>(support.drawnAt!)))<1e-6,"Post-step support presentation is stale")
    let wire=app.footWireSupport!
    check(wire.id=="truck" && simd_distance(wire.offset,SIMD3<Float>(support.attachment!.at))<1e-6,"Native wire lost body-local origin/axes")
    let remote=RemotePlayer(id:"walker",vehicleID:nil,supportVehicleID:wire.id,supportOffset:wire.offset)
    check(app.remoteAt(remote).map{simd_distance($0,character.supportFeet!)<0.00001} == true,"Remote support presentation disagrees with native carried character")
   }
   check(abs(app.actorHeading)>0.1,"Platform yaw was not applied to character facing")
   check(abs(NativeHeadingContinuity.difference(Double(app.actorHeading),from:app.footLocomotion.heading))<1e-6,"Locomotion kept a stale heading after platform rotation")
   let saved=character.state.feet;_ = app.tick(ready:false)
   check(character.state.feet==saved && !character.movementAvailable,"Missing terrain replayed carry or gameplay input")
   _ = app.tick(jump:6.07)
   check(!support.riding && character.state.rising>0,"Jump launch retained vehicle attachment")
   // The ordinary support task must relinquish both display and network
   // attachment when another gameplay owner takes control.
   for mode in ["climb","swim","flight","death","drive"] {
    app.sync("truck",model:"403")
    let body=ground.supportFrames().first!,origin=body.position+SIMD3(0,8,0)
    let down=scene.treadRay(body:body.body,origin:origin,distance:20)!
    character.reset(feet:SwiftRapierWorld.rapierToGTA(SIMD3<Float>(origin-SIMD3(0,down-0.02,0))),grounded:true)
    for _ in 0..<5{_ = app.tick()}
    check(support.riding,"Task transition fixture did not acquire vehicle")
    switch mode {
    case "climb":app.climb=1
    case "swim":app.swimController.on=true
    case "flight":app.personalFlight.on=true
    case "death":app.health=0
    default:app.driving=true
    }
    _ = app.tick()
    check(!support.riding && character.supportFeet==nil && app.footWireSupport==nil,"New gameplay owner retained old support: \(mode)")
    app.climb=nil;app.swimController.on=false;app.personalFlight.on=false;app.health=100;app.driving=false
   }
   character.reset(feet:SIMD3(20,20,10));check(!support.riding && character.supportFeet==nil && !character.supportAfloat,"Teleport retained support presentation")
   check(app.footWireSupport==nil,"Teleport retained network support attachment")
   // Source tumble selection and momentum are dispatched by the actual
   // callback; clip playback remains independently tested by the animator.
   app.crouching=true;character.onSupportMotion?(0,SIMD3(8,0,0))
   check(!app.crouching && app.footAnimator!.knocks==["koSpinR"],"Support knock dispatch lost original side/crouch ownership")
   check(app.footLocomotion.groundMomentum(delta:1/60).x>0,"Support throw failed to seed ground momentum")
   app.footAnimator!.floored=true;character.onSupportMotion?(0,SIMD3(-8,0,0))
   check(app.footAnimator!.knocks.count==1,"Already floored actor was knocked again")
  }
  let poseApp = try SupportRuntime(root)
  poseApp.sync("truck", model: "403")
  let simulatedPose = poseApp.groundVehicle!.otherVehicle("truck")!.transform
  let relative = SIMD3<Float>(1, 2, 3)
  var walker = RemotePlayer(id: "walker", vehicleID: nil, supportVehicleID: "truck", supportOffset: relative)
  poseApp.renderedVehicles["truck"] = .init(transform: simd_float4x4(columns: (
   SIMD4(0, -1, 0, 0), SIMD4(1, 0, 0, 0), SIMD4(0, 0, 1, 0), SIMD4(50, 60, 7, 1))))
  check(poseApp.remoteAt(walker) == SIMD3<Float>(52, 59, 10),
        "A walking passenger used the collision body's pose instead of the rendered vehicle")
  walker.legacyFootSupport = .init(id: 1, offset: relative)
  let origin = simulatedPose.columns.3
  let visibleLegacyFeet = NativeSAMPPedCoordinates.feet(SIMD3<Float>(50, 60, 7) + relative)
  check(poseApp.remoteAt(walker) == visibleLegacyFeet, "Legacy surfing rotated its world-axis offset or lost the visible origin")
  poseApp.renderedVehicles.removeAll()
  let simulatedLegacyFeet = NativeSAMPPedCoordinates.feet(SIMD3(origin.x, origin.y, origin.z) + relative)
  check(poseApp.remoteAt(walker) == simulatedLegacyFeet, "Legacy surfing lost its collision-only support fallback")
  let app=try SupportRuntime(root)
  app.sync("boat",model:"453");let frame=app.groundVehicle!.supportFrames().first!
  check(frame.kind=="boat","Imported boat kind missing")
  let head=frame.position+SIMD3(0,8,0)
  if let distance=app.supportScene!.treadRay(body:frame.body,origin:head,distance:20){
   app.remotePlayers=[.init(id:"captain",vehicleID:"boat")]
   app.character!.reset(feet:SwiftRapierWorld.rapierToGTA(SIMD3<Float>(head-SIMD3(0,distance-0.02,0))),grounded:true)
   for _ in 0..<5{_ = app.tick()}
   check(app.character!.supportAfloat,"Boat support failed to publish water-entry suppression")
   app.swimController.on=true;_ = app.tick()
   check(!app.movingSupport!.riding && app.character!.supportFeet==nil,"Swimming retained a vehicle support task")
  }else{preconditionFailure("Imported boat has no central support surface")}
  // Use the actual updated Renderer callback to discover an authored COL object,
  // then carry/turn the real controller on its true parented Rapier triangles.
  let objectApp=try SupportRuntime(root),objectCharacter=objectApp.character!,objectSupport=objectApp.movingSupport!
  let objectHandle=try objectApp.installAuthoredObject(),objectWorld=objectApp.legacyCollisionWorld!
  let objectBody=objectWorld.bodyID(for:objectHandle.entityID)!,objectColliders=objectWorld.colliderIDs(for:objectHandle)!
  objectCharacter.reset(feet:SIMD3(0.75,0.25,3.02),grounded:true)
  for _ in 0..<6{_ = objectApp.tick()}
  check(objectSupport.riding && !objectSupport.held,"Actual object callback failed to acquire ordinary standing support")
  check(objectApp.supportScene!.entries.contains{$0.id=="object:900" && $0.handle==objectBody && $0.standing && $0.vehicle==nil},"Actual callback omitted authored object body")
  check(objectApp.footWireSupport?.id=="object:900","Standing object attachment lost its separate wire identity")
  let objectOffset=objectApp.footWireSupport!.offset
  for frame in 1...120 {
   try objectApp.moveAuthoredObject(objectHandle,x:Float(frame)*0.01,yaw:Float(frame)*0.003)
   _ = objectApp.tick()
   check(objectSupport.riding && objectSupport.through==objectBody,"Authored moving object lost its real support body")
   let wire=objectApp.footWireSupport!,motion=objectWorld.motion(entityID:objectHandle.entityID)!
   let expected=motion.transform.rotation.act(wire.offset)+motion.transform.position
   check(simd_distance(wire.offset,objectOffset)<0.003,"Stationary character slides in authored object local coordinates")
   check(objectCharacter.supportFeet.map{simd_distance($0,expected)<0.00002} == true,"Object carry presentation disagrees with native body pose")
   check(!objectCharacter.supportAfloat,"Ordinary authored object acquired boat water suppression")
  }
  check(abs(objectApp.actorHeading)>0.2,"Authored object rotation did not carry character facing")
  check(objectWorld.cameraExcludedColliderIDs==Set(objectColliders),"Camera-only exclusion disturbed standing support")
  objectApp.removeAuthoredObject()
  for _ in 0..<4{_ = objectApp.tick()}
  check(!objectSupport.riding && objectCharacter.supportFeet==nil && objectApp.footWireSupport==nil,"Removed authored object retained controller/presentation/wire attachment")
  check(objectApp.groundVehicle!.world.bodyState(objectBody)==nil && objectColliders.allSatisfy{objectApp.groundVehicle!.world.colliderInfo($0)==nil},"Object support removal leaked native body/collider")
  let replacement=try objectApp.installAuthoredObject()
  check(replacement.generation != objectHandle.generation && !objectWorld.remove(objectHandle),"Reused object ID accepted stale support handle")
  objectCharacter.reset(feet:SIMD3(0.75,0.25,3.02),grounded:true)
  for _ in 0..<6{_ = objectApp.tick()}
  check(objectSupport.riding && objectSupport.through==objectWorld.bodyID(for:replacement.entityID),"Reused object ID did not acquire its fresh native body")
  objectApp.removeAuthoredObject()
  do {
   let app=try SupportRuntime(root),character=app.character!,world=app.legacyCollisionWorld!
   let unrelated=try app.installAuthoredObject(899,localX:-15)
   let firstPart=try app.installAuthoredObject(localX:8)
   let secondPart=try app.installAuthoredObject()
   let support=app.movingSupport!,body=world.bodyID(for:secondPart.entityID)!
   character.reset(feet:SIMD3(0.75,0.25,3.02),grounded:true)
   for _ in 0..<6 {_ = app.tick()}
   check(support.through==body,"Fixture did not stand on the second collision body")
   check(app.footWireSupport?.id=="object:900","Rider published a different object's ID from an adjacent collision origin")
   try app.moveAuthoredObject(unrelated,x:3,yaw:0.2)
   try app.moveAuthoredObject(firstPart,x:0.1,yaw:0)
   try app.moveAuthoredObject(secondPart,x:0.1,yaw:0)
   for _ in 0..<5 {_ = app.tick()}
   check(app.footWireSupport?.id=="object:900","Moving an unrelated object stole the rider's attachment")
   check(character.supportFeet.map{simd_distance($0,character.state.feet)<0.0001} == true,"Rider is drawn at the unrelated object's position")
   app.removeAuthoredObject()
   _ = try app.installAuthoredObject(localX:20)
   check(app.footWireSupport==nil && support.drawnAt==nil,"Reused object ID inherited the previous attachment before the next simulation tick")
   _ = app.tick()
   check(app.footWireSupport==nil,"A replacement object that the rider cannot touch kept an attachment")
   app.removeAuthoredObject(899)
   app.removeAuthoredObject()
  }
  for rate in [15,20,30,60,90,120,144] {
   let stepped=try SupportRuntime(root),handle=try stepped.installAuthoredObject(),ground=stepped.groundVehicle!
   stepped.configureObjectStepProbe(handle)
   stepped.character!.reset(feet:SIMD3(100,100,10))
   var velocities:[Float]=[]
   let originalAfter=ground.world.afterStep
   ground.world.afterStep = {[weak stepped] delta in
    originalAfter?(delta)
    if let value=stepped?.legacyCollisionWorld?.motion(entityID:handle.entityID){velocities.append(value.linearVelocity.x)}
   }
   for _ in 0..<(rate*2){_ = stepped.tick(1/Double(rate))}
   check(stepped.stepProbeTimes.count==120 && velocities.count==120,"Actual kinematic callback lost/doubled native ticks at \(rate)Hz")
   check(stepped.stepProbeOrder==Array(repeating:["kinematic","coupling"],count:120).flatMap{$0},"Kinematic staging ran after coupling at \(rate)Hz")
   for index in 1..<120 {
    check(abs(stepped.stepProbeTimes[index]-stepped.stepProbeTimes[index-1]-1/60.0)<1e-8,"Catch-up ticks consumed wall/display time at \(rate)Hz")
    check(abs(velocities[index]-0.2)<0.0001,"Kinematic target jumped then stopped within catch-up steps at \(rate)Hz")
   }
   stepped.removeAuthoredObject()
  }
  do {
   let app=try SupportRuntime(root),ground=app.groundVehicle!
   app.sync("carrier",model:"403")
   let original=ground.supportFrames().first!.body,resolve=app.boundClimbBody(original)!
   check(resolve()==original,"Actual Renderer/delegate lost its live vehicle carrier")
   // Use the production ownership transition, which can replace its solver.
   ground.synchronizeOtherVehicles([.init(id:"carrier",code:"403",position:SIMD3(0,0,3),heading:0,pitch:0,roll:0,occupied:false)],excluding:nil,near:.zero,delta:1/60)
   let before=ground.supportFrames().first!.body
   guard let hauled=ground.haulOtherVehicle(id:"carrier"),let replacement=hauled.body else{preconditionFailure("Actual production haul must first be accepted")}
   check(replacement != before && ground.world.bodyState(before)==nil,"Fixture did not actually replace its solver")
   check(resolve()==replacement,"Renderer carrier failed same-entry solver replacement")
   check(ground.removeOtherVehicle(id:"carrier"),"Actual vehicle removal failed")
   app.sync("carrier",model:"403")
   check(resolve()==nil,"Renderer retained a removed/recreated vehicle with the same string ID")
   let handle=try app.installAuthoredObject(),scene=app.legacyCollisionWorld!,body=scene.bodyID(for:handle.entityID)!
   let object=app.boundClimbBody(body)!
   check(object()==body,"Actual Renderer did not bind an imported object's existing handle")
   try app.moveAuthoredObject(handle,x:1,yaw:0.2);_=app.tick()
   check(object()==body,"Ordinary object movement invalidated a bound handhold")
   app.removeAuthoredObject();let newer=try app.installAuthoredObject()
   check(newer.generation != handle.generation && object()==nil,"Reused object ID inherited an old generation's task")
   check(app.boundClimbBody(scene.bodyID(for:newer.entityID)!)?()==scene.bodyID(for:newer.entityID),"New object generation cannot acquire its own handhold")
  }
  print("PASS native support runtime: \(checks) physical/controller/Renderer dispatch checks across five display rates plus authored object carry, exact logical climb-carrier generation, and fixed kinematic ticks at seven display rates")
 }
}
