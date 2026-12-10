let root=URL(fileURLWithPath:CommandLine.arguments[1])
let library=NativeSkeletalAnimationLibrary(data:try Data(contentsOf:root.appendingPathComponent("local-only/site/game/native/models/animations.clips.bin")))!
let profiles=try NativeFootWeaponAnimation.load(data:Data(contentsOf:root.appendingPathComponent("local-only/site/game/native/foot-animation.json")))
let riders=try JSONDecoder().decode(NativeRiderDefinitions.self,from:Data(contentsOf:root.appendingPathComponent("local-only/site/game/native/riders.json")))
var checks=0
func check(_ ok:Bool,_ message:String){checks+=1;if !ok{print("FAIL exit runtime:",message);exit(1)}}
func instance(_ model:String="420",metadata:Bool=true)throws->BikeExitRenderer {
 let app=try BikeExitRenderer(root:root,model:model,library:library,profile:profiles[0]!)
 let floor=app.groundVehicle!.world.addBox(halfExtents:SIMD3(100,0.25,100),position:SIMD3(0,-0.25,0))!
 app.groundVehicle!.world.setColliderGroups(floor,collision:131071,solver:0xffffffff)
 app.riderDefinitions=metadata ? riders:nil
 app.character!.otherColliders=app.groundVehicle!.otherColliders
 return app
}
// A trailer can have a collision hull without a driver seat.
for admitted in [false,true] {for notify in [false,true] {
    let app=try instance("411"),controller=BikeExitController()
    controller.renderer=app;controller.acceptsHeldInput=admitted
    controller.heldKeys=Set([26,44,225,224,9,82].map{ExitHID(rawValue:$0)})
    let owner=GCController();controller.activeGameController=owner;controller.admittedInputController=owner
    owner.extendedGamepad!.leftThumbstick.yAxis.value=0.7;controller.stick.moving=true
    controller.voluntaryExit(notify:notify)
    check(controller.currentVehicle==nil && !app.driving,"Movement handoff did not complete exit")
    check(controller.heldKeys==Set((admitted ? [26,82]:[]).map{ExitHID(rawValue:$0)}),"Actual exit retained actions or dropped admitted movement keys")
    check(controller.stick.moving==admitted && controller.stick.preserved==(admitted ? 1:0),"Actual exit did not scope touch preservation to admitted voluntary exit")
    check(controller.exitControllerCarry.pending==admitted && (controller.carriedMovementController === owner)==admitted,"Actual exit lost admitted controller movement owner")
    check(controller.network.legacyExitNotifications==(notify ? 1:0),"Movement carry changed legacy exit notification ownership")
}}
for cause in ["forced","dead","water","wreck"] {
    let app=try instance(),controller=BikeExitController();controller.renderer=app
    controller.heldKeys=[ExitHID(rawValue:26)];controller.stick.moving=true
    if cause=="dead"{controller.network.health=0;controller.voluntaryExit()}
    else if cause=="water"{controller.waterExit()}
    else if cause=="wreck"{controller.wreck()}
    else{controller.leave(nil)}
    check(controller.heldKeys.isEmpty && !controller.stick.moving && !controller.exitControllerCarry.pending,"Forced/dead exit retained input: "+cause)
}
do {
    let app = try instance("403")
    check(!app.groundVehicle!.enter(model: "610", modelPosition: app.position, heading: 0),
          "The farm trailer incorrectly accepted a driver")
}
for model in ["420","411","522","481","430","519","487","406","403","407"] {for metadata in [true,false] {
 let app=try instance(model,metadata:metadata)
 app.ownRiderPlayback=nil;app.ownRiderFeet=nil
 let controller=BikeExitController();controller.renderer=app
 guard case .ready(let first?)=app.resolve(wanted:nil) else{check(false,"Known scene did not yield a placement");fatalError()}
 let old=app.camera,world=app.groundVehicle!.world,body=app.groundVehicle!.chassisColliders.first.flatMap{world.colliderInfo($0)?.body}!
 let physical=SwiftRapierWorld.gtaToRapier(first)
 check(app.character!.motor.fits(SIMD3<Double>(physical),widening:0.2,excludingBody:body),"Placement overlaps static geometry")
 check(abs(first.z)<0.00001,"Flat ground placement did not use actual downward query")
 let wall=world.addBox(halfExtents:SIMD3(0.4,2,0.4),position:physical+SIMD3(0,1,0))!
 world.setColliderGroups(wall,collision:131071,solver:0xffffffff)
 var completions=0
 controller.leave(nil,afterExit:{
  completions+=1
  check(!app.driving && controller.currentVehicle==nil && controller.network.packets.count==1,"Completion preceded vehicle/network commit")
  check(controller.gameHUD.hidden && !controller.drivingControls && controller.radio.stops==1,"Completion preceded UI/radio commit")
 })
 check(!app.driving && controller.currentVehicle==nil,"Normal/missing-metadata exit did not complete")
 check(simd_distance(app.camera,first)>0.4,"Blocked first exit was reused")
 check(app.character!.motor.fits(SIMD3<Double>(SwiftRapierWorld.gtaToRapier(app.camera)),excludingBody:body),"Exit ended inside the wall")
 check(app.characterActive && simd_distance(app.character!.state.feet,app.camera)<0.00001,"Placed foot/motor state differ")
 check(controller.network.packets.count==1 && controller.network.packets[0].feet==app.camera,"Exit packet differs from placed feet")
 check(app.pendingExitPlacement==nil && !controller.drivingControls && controller.gameHUD.hidden,"Exit retained pending ownership or UI")
 check(simd_distance(old,app.camera)>0.1,"Missing metadata left actor at seated origin")
 check(completions==1,"Normal exit completion was not exactly once")
}}
for mode in ["normal","bike","wreck","water"] {
 let app=try instance(mode=="bike" ? "522":"420")
 let controller=BikeExitController();controller.renderer=app
 var losses:[Int]=[];app.onLocalHealth={losses.append($0)}
 app.geometryReady=false
 let event:NativeBikeEjection.Event?=mode=="bike" ? .init(force:100,velocity:SIMD3(12,0,0)):nil
 var completions=0
 let completed={completions+=1;check(!app.driving && controller.currentVehicle==nil && controller.network.packets.count==1 && controller.gameHUD.hidden && !controller.drivingControls,"Deferred completion preceded full commit")}
 if mode=="wreck"{controller.wreck(afterExit:completed)}else if mode=="water"{controller.waterExit(afterExit:completed)}else{controller.leave(event,afterExit:completed)}
 check(app.driving && app.groundVehicle!.active && controller.currentVehicle != nil,"Unknown geometry released the hull")
 check(controller.network.packets.isEmpty && controller.drivingControls && !controller.gameHUD.hidden,"Unknown geometry changed transport/UI")
 check(app.health==100 && losses.isEmpty && !app.footAnimator!.dead,"Deferred forced exit applied damage early")
 check(app.pendingExitPlacement != nil && !app.requestedCells.isEmpty,"Unknown cells were not requested/retried")
 check(completions==0,"Completion ran before geometry became available")
 let retry=app.pendingExitPlacement;app.pendingExitPlacement=nil;app.geometryReady=true;retry?()
 check(!app.driving && !app.groundVehicle!.active && controller.currentVehicle==nil,"Loaded retry failed to complete")
 check(controller.network.packets.count==1,"Deferred exit did not publish exactly once")
 check(app.health==(mode=="wreck" ? 0:mode=="bike" ? 95:100),"Deferred exit lost its damage cause")
 check(app.pendingExitPlacement==nil,"Completed exit retained a replay")
 retry?();check(controller.network.packets.count==1 && completions==1,"Consumed retry replayed exit or completion")
}
for changed in ["renderer","vehicleID","sameIDnewGeneration","discard"] {
 let app=try instance(),controller=BikeExitController();controller.renderer=app;app.geometryReady=false
 var completions=0;controller.leave(nil,afterExit:{completions+=1})
 let retry=app.pendingExitPlacement
 if changed=="renderer" {controller.renderer=try instance()}
 else if changed=="vehicleID" {controller.currentVehicle=ExitVehicle(id:"other",code:"420.0.0.0.")}
 else if changed=="sameIDnewGeneration" {app.vehicleExitSerial &+= 1}
 else {app.discard()}
 app.geometryReady=true;retry?()
 check(controller.network.packets.isEmpty,"Stale exit released replacement ownership: "+changed)
 check(changed=="discard" || app.driving,"Stale retry exited old live vehicle: "+changed)
 check(completions==0,"Discarded vehicle identity ran completion: "+changed)
}
// Place the preferred side just inside a loaded cell. Only its widened
// capsule corner crosses the boundary; unknown space must still defer.
do {
 let app=try instance(metadata:false);app.ownRiderSide=1;app.ownRiderPlayback=nil
 guard case .ready(let first?)=app.resolve(wanted:nil) else{fatalError()}
 let position=app.groundVehicle!.modelPosition+SIMD3(-first.x-0.1,0,0)
 check(app.groundVehicle!.enter(model:"420",modelPosition:position,heading:0.7),"Boundary setup")
 guard case .ready(let feet?)=app.resolve(wanted:nil) else{fatalError()}
 check(feet.x<0 && feet.x > -0.3,"Boundary exit not just inside cell")
 let corner=feet+SIMD3(0.55,-0.55,0)
 let cells=NativeWorldRay.coverage(from:corner,to:corner+SIMD3(0,0,0.001),interior:false,loaded:{_ in true})!.cells
 app.missingCells=cells;app.requestedCells=[]
 let controller=BikeExitController();controller.renderer=app;controller.leave(nil)
 check(app.driving && controller.network.packets.isEmpty && app.pendingExitPlacement != nil,"Capsule corner crossed missing geometry")
 check(cells.isSubset(of:app.requestedCells),"Missing capsule corner cell was not requested")
}
for seatIndex in [0, 1] {
    let app = try instance("400")
    let vehicle = app.groundVehicle!
    let expectedSide = riders.models["400"]!.seats[seatIndex].side
    app.ownRiderSide = -expectedSide
    let transform = vehicle.modelTransform
    if seatIndex != 0 {
        vehicle.parkCurrentVehicle(id: "bike", code: "400.0.0.0.", health: 875, damage: "", work: 0)
        app.passengerSeat = seatIndex
        app.character!.otherColliders = vehicle.otherColliders
    }
    guard case .ready(let feet?) = app.resolve(wanted: nil) else { fatalError("Missing occupied-seat exit") }
    let localFeet = transform.inverse * SIMD4(feet, 1)
    check(localFeet.x * Float(expectedSide) > 0.9, "Placement followed the approach side instead of the occupied seat")
    let controller = BikeExitController()
    controller.renderer = app
    controller.leave(nil)
    check(!app.driving && simd_distance(app.camera, feet) < 0.001, "Actual exit did not land outside the occupied seat")
}
// Simulate a gap beside either door that admits the character's normal capsule
// but offers no extra clearance. The other side has room for both probe sizes.
for side in [-1, 1] {
    let app = try instance("411")
    let vehicle = app.groundVehicle!
    let transform = vehicle.modelTransform
    let seat = riders.models["411"]!.seats[side == -1 ? 0 : 1].position.map(SIMD3<Double>.init)
    let door = transform * SIMD4<Float>(Float(side) * 1.65, 0, 0, 1)
    let wanted = SIMD3(door.x, door.y, 0)
    func place(animated: Bool, sealed: Bool, occupiedDoorOnly: Bool = false) throws -> Float {
        let feet = try vehicle.exitPosition(wanted: wanted, seat: seat, side: side,
                                           requireClearance: true, animatedExit: animated, occupiedDoorOnly: occupiedDoorOnly,
                                           below: { point, limit in (0...limit).contains(point.y) ? point.y : nil },
                                           along: { _, _, _ in nil },
                                           fits: { point, widening, _ in
            let local = transform.inverse * SIMD4(SwiftRapierWorld.rapierToGTA(SIMD3<Float>(point)), 1)
            return local.x * Float(side) < 0 || (!sealed && widening == 0)
        })!
        return (transform.inverse * SIMD4(feet, 1)).x * Float(side)
    }
    let generic = try place(animated: false, sealed: false)
    let animated = try place(animated: true, sealed: false)
    let blocked = try place(animated: true, sealed: true)
    check(generic < -0.9, "The wide generic candidate should select the open side")
    check(animated > 0.9, "The animated exit crossed the car despite a safe gap beside its door")
    check(blocked < -0.9, "The animated exit did not recover from a fully blocked door")
    let strict = try place(animated: false, sealed: false, occupiedDoorOnly: true)
    check(strict > 0.9, "The occupied door skipped a narrow but walkable gap")
    do {
        _ = try place(animated: false, sealed: true, occupiedDoorOnly: true)
        check(false, "A strictly blocked exit still selected the opposite door")
    } catch NativeVehicleExitPlanner.QueryError.noClearance {
        check(true, "A clear opposite door does not permit a blocked occupied door exit")
    }
}
for seatIndex in [0, 1, 2, 3] {
    let app = try instance("400")
    let vehicle = app.groundVehicle!, world = vehicle.world
    let transform = vehicle.modelTransform
    let collider = vehicle.chassisColliders.first!
    let rotation = world.bodyState(world.colliderInfo(collider)!.body!)!.rotation
    let expectedSide = Float(riders.models["400"]!.seats[seatIndex].side)
    if seatIndex != 0 {
        vehicle.parkCurrentVehicle(id: "bike", code: "400.0.0.0.", health: 875, damage: "", work: 0)
        app.passengerSeat = seatIndex
        app.character!.otherColliders = vehicle.otherColliders
    }
    guard case .ready(let open?) = app.resolve(wanted: nil, occupiedDoorOnly: true) else {
        fatalError("A clear occupied door should admit a landing")
    }
    let centre = transform * SIMD4<Float>(expectedSide * 2.8, 0, 0, 1)
    let wall = world.addBox(halfExtents: SIMD3(1.4, 3, 5),
                            position: SwiftRapierWorld.gtaToRapier(SIMD3(centre.x, centre.y, 1)), rotation: rotation)!
    world.setColliderGroups(wall, collision: 131071, solver: 0xffffffff)
    if case .unavailable = app.resolve(wanted: open, occupiedDoorOnly: true) {} else {
        check(false, "The selected exit crossed a real wall or picked a different door")
    }
    guard case .ready(let fallback?) = app.resolve(wanted: open) else { fatalError("Missing unrestricted fallback") }
    check((transform.inverse * SIMD4(fallback, 1)).x * expectedSide < -0.9,
          "Aligned wall fixture did not leave the other side open for seat \(seatIndex)")
    _ = world.removeCollider(wall)
    guard case .ready(let clear?) = app.resolve(wanted: open, occupiedDoorOnly: true) else { fatalError("The cleared occupied door should reopen") }
    check(simd_distance(clear, open) < 0.01, "Retry did not reuse the original occupied door landing")
}
print("PASS actual native exit runtime: \(checks) checks; real Rapier walls/floors, ten models with/without rider metadata, normal/crash/wreck/water deferred exits, stale identities and capsule-cell edges")
// A delayed normal exit can become a wreck before geometry arrives. Resolve
// the current stronger cause before choosing living foot animation/damage.
do {
 let app=try instance(),controller=BikeExitController();controller.renderer=app
 var losses:[Int]=[];app.onLocalHealth={losses.append($0)}
 app.geometryReady=false;controller.leave(nil)
 let retry=app.pendingExitPlacement
 app.groundVehicle!.damageController!.state.blowUp(random:{0.37});app.vehicleHealth=0
 app.geometryReady=true;retry?()
 check(!app.driving && app.health==0 && app.footAnimator!.dead,"Deferred normal exit ignored a completed wreck")
 check(losses==[0] && controller.network.packets.count==1,"Stronger delayed exit duplicated health/transport")
}
do {
 let app=try instance(),controller=BikeExitController();controller.renderer=app
 app.geometryReady=false;controller.leave(nil);app.geometryReady=true;app.dispatch()
 RunLoop.current.run(until:Date(timeIntervalSinceNow:0.1))
 check(!app.driving && controller.network.packets.count==1,"Display dispatch did not run deferred exit")
}
do {
 let app=try instance(),controller=BikeExitController();controller.renderer=app
 app.ownRiderPlayback!.state = .stood
 app.ownRiderFeet=ExitFeet(position:app.camera,heading:1.9)
 controller.leave(nil)
 check(!app.driving && abs(app.actorHeading-1.9)<0.00001,"Placement overwrote completed exit facing")
 check(app.characterActive && simd_distance(app.camera,app.character!.state.feet)<0.00001,"Completed animation root was not reconciled with the motor")
}
print("PASS delayed cause, display retry and completed-animation facing: \(checks) combined runtime checks")

// The completed original get-out clip sets on-foot facing independently of camera yaw.
for passenger in [false, true] {
    for animated in [false, true] {
        let app = try instance("400")
        if passenger {
            let vehicle = app.groundVehicle!
            vehicle.parkCurrentVehicle(id: "bike", code: "400.0.0.0.", health: 875, damage: "", work: 0)
            app.passengerSeat = 1
            app.ownRiderSide = 1
            app.character!.otherColliders = vehicle.otherColliders
        }
        guard case .ready(let door?) = app.resolve(wanted: nil) else { fatalError("Missing open door") }
        let wanted = door + SIMD3<Float>(0, 0.6, 0)
        guard case .ready(let endpoint?) = app.resolve(wanted: wanted) else { fatalError("Missing clear standing pose") }
        check(simd_distance(door, endpoint) > 0.3, "Test requires distinguishable measured endpoints")
        app.ownRiderPlayback!.state = .stood
        app.ownRiderFeet = ExitFeet(position: wanted, heading: 1.9)
        app.ownRiderPrevious=123
        app.heading = 0.7
        app.gameCamera.resumedHeading = -2.4
        app.releaseServerVehicle(useStandingPose: animated)
        check(simd_distance(app.camera, animated ? endpoint : door) < 0.001, "Incorrect foot position after server removal")
        check(abs(app.actorHeading - (animated ? 1.9 : 0.7)) < 0.001, "Lost actor facing at seat handoff")
        check(abs(app.heading + 2.4) < 0.001, "Seat handoff moved the resumed camera")
        check(app.footExitBlendAllows == (animated ? [true]:[]) && app.footExitPrimeCount == (animated ? 1:0),"Server release lost completed-pose handoff or blended a forced removal")
        if animated {check(app.footExitBlendSources.last! == 123,"Server release discarded the pose before handing it to the foot task")}
    }
}

// A forced release removes a seat immediately, even during a queued local exit.
for passenger in [false, true] {
    for layout in ["open", "blocked door", "enclosed", "unloaded"] {
        let app = try instance("400")
        let vehicle = app.groundVehicle!, world = vehicle.world
        let recovery = SIMD3<Float>(-12, 21, 0)
        app.installedWalkSafeFeet = recovery
        if passenger {
            vehicle.parkCurrentVehicle(id: "bike", code: "400.0.0.0.", health: 875, damage: "", work: 0)
            app.passengerSeat = 1
            app.ownRiderSide = 1
            app.character!.otherColliders = vehicle.otherColliders
        }
        let chassis = passenger ? vehicle.otherColliders : vehicle.chassisColliders
        guard let body = chassis.first.flatMap({ world.colliderInfo($0)?.body }) else { fatalError("Missing chassis") }
        let before = world.bodyState(body)!
        guard case .ready(let first?) = app.resolve(wanted: nil) else { fatalError("Missing open exit") }
        if layout == "blocked door" || layout == "enclosed" {
            let extents = layout == "enclosed" ? SIMD3<Float>(12, 12, 12) : SIMD3(0.4, 2, 0.4)
            let wall = world.addBox(halfExtents: extents, position: SwiftRapierWorld.gtaToRapier(first) + SIMD3(0, 1, 0))!
            world.setColliderGroups(wall, collision: 131071, solver: 0xffffffff)
        }
        app.geometryReady = layout != "unloaded"
        var replayed = false
        app.deferVehicleExit { replayed = true }
        let queued = app.pendingExitPlacement
        app.releaseServerVehicle()
        queued?()
        check(!app.driving && app.currentVehicleID == nil && !replayed, "Revoked seat kept authority or completed an obsolete exit")
        check(simd_distance(app.character!.state.feet, app.camera) < 0.00001, "Released actor and capsule disagree")
        if layout == "enclosed" || layout == "unloaded" {
            check(app.camera == recovery, "Unusable exit lost the last verified foot position")
        } else {
            check(app.camera != recovery, "Unobstructed placement used the recovery point: \(layout), passenger=\(passenger), first=\(first)")
            let feet = SIMD3<Double>(SwiftRapierWorld.gtaToRapier(app.camera))
            check(app.character!.motor.fits(feet, excludingBody: body), "Released capsule overlaps the scene at \(feet)")
            check(layout == "open" ? app.camera == first : simd_distance(app.camera, first) > 0.4, "Did not resolve the actual door obstruction")
        }
        if passenger {
            check(world.bodyState(body)?.position == before.position, "Passenger release displaced the server hull")
        } else {
            check(!vehicle.active && vehicle.otherColliders.isEmpty, "Revoked driver manufactured a parked vehicle")
        }
    }
}
print("PASS server-directed driver and passenger exits in open, obstructed, enclosed and unloaded geometry")

do {
    let app = try instance("400")
    app.releaseServerVehicle()
    let actor = app.footAnimator!
    check(actor.act("ped/idle_stance", loop: true), "Cannot start the original foot animation")
    app.manualAnimation = true
    app.actionTimeRemaining = 10
    app.footReloadRequested = true
    var reloadCancellations = 0
    app.onReloadTaskCancelled = { reloadCancellations += 1 }
    let feet = app.position
    app.clearLegacyActorTasks()
    check(!actor.acting && !app.manualAnimation && app.actionTimeRemaining == 0, "Server task clear left a scripted gesture active")
    check(app.cancelled && !app.footReloadRequested && app.position == feet, "Clearing foot tasks moved the player or kept a pending reload")
    app.clearLegacyActorTasks()
    check(reloadCancellations == 1, "The active reload should stop its sound once")
}
// Preserve three separate roles at an ordinary exit: physical chassis yaw,
// final actor root facing and the player's resumed camera orbit.
do {
 let app=try instance(),controller=BikeExitController();controller.renderer=app
 app.heading=0.7;app.actorHeading=0.7;app.gameCamera.resumedHeading = -2.4
 app.ownRiderPlayback!.state = .stood
 app.ownRiderFeet=ExitFeet(position:app.camera,heading:1.9)
 controller.leave(nil)
 check(controller.network.packets.count==1,"Normal exit did not publish once")
 let packet=controller.network.packets[0]
 check(abs(packet.heading-0.7)<0.00001,"Foot facing overwrote parked body yaw")
 check(packet.footHeading.map{abs($0-1.9)<0.00001} == true,"Exit packet lost the final actor facing")
 check(abs(app.heading-(-2.4))<0.00001 && abs(app.actorHeading-1.9)<0.00001,"Camera/actor heading roles collapsed")
}
print("PASS first exit packet facing: \(checks) combined runtime checks; separate actor/body/camera angles")

// A passenger exits the existing shared hull without acquiring, parking or
// removing it, using the same actual collision/clearance search as a driver.
for model in ["420","411","522"] {
 let app=try instance(model);app.groundVehicle!.parkCurrentVehicle(id:"bike",code:model+".0.0.0.",health:875,damage:"",work:0)
 app.passengerSeat=1;app.passengerFrame=1;app.passengerAccumulator=0.125;app.ownRiderSide=1;app.ownRiderPlayback=nil;app.ownRiderFeet=nil
 app.character!.otherColliders=app.groundVehicle!.otherColliders
 let controller=BikeExitController();controller.renderer=app
 let shared=app.groundVehicle!.otherColliders.first.flatMap{app.groundVehicle!.world.colliderInfo($0)?.body}!
 let before=app.groundVehicle!.world.bodyState(shared)!
 let cameraExcluded=app.groundVehicle!.otherVehicleColliders(id:"bike")
 check(!cameraExcluded.isEmpty && cameraExcluded.allSatisfy{app.groundVehicle!.world.colliderInfo($0)?.body==shared},"Passenger camera excludes foreign walls/vehicles or misses shared colliders")
 check(app.groundVehicle!.otherVehicleColliders(id:"missing").isEmpty,"Missing seat vehicle excludes unrelated physical geometry")
 let centre=app.groundVehicle!.world.colliderInfo(cameraExcluded.first!)!.translation
 let start=centre-SIMD3<Float>(10,0,0),direction=SIMD3<Float>(1,0,0)
 check(app.groundVehicle!.world.raycast(origin:start,direction:direction,distance:20,groups:0xffff0083) != nil,"Shared chassis ceased physical/query collision")
 let wall=app.groundVehicle!.world.addBox(halfExtents:SIMD3(0.25,2,2),position:centre+SIMD3(6,0,0))!
 app.groundVehicle!.world.setColliderGroups(wall,collision:131071,solver:0xffffffff)
 app.configureCameraTrace()
 let cameraHit=app.gameCamera.trace!(SwiftRapierWorld.rapierToGTA(start),SwiftRapierWorld.rapierToGTA(direction),20)
 check(cameraHit != nil && cameraHit!>12,"Actual passenger camera hit its own car or ignored an unrelated wall")
 _=app.groundVehicle!.world.removeCollider(wall)
 controller.leave(nil)
 check(!app.driving && !app.isPassenger && app.passengerFrame==nil && app.passengerAccumulator==0,"Passenger exit retained seat or stale frame")
 check(!app.groundVehicle!.active && app.groundVehicle!.world.bodyState(shared) != nil,"Passenger exit acquired or removed shared chassis")
 let after=app.groundVehicle!.world.bodyState(shared)!
 check(before.position==after.position && before.rotation==after.rotation,"Passenger exit moved shared chassis")
 check(controller.network.packets.isEmpty && controller.network.passengerPackets==[app.camera],"Passenger exit published a driver parked snapshot")
 check(app.character!.motor.fits(SIMD3<Double>(SwiftRapierWorld.gtaToRapier(app.camera)),excludingBody:shared),"Passenger exits into original hull or wall")
}
// A player on foot has no promotion centre. Releasing a moving car on a
// gap in the centre ray must still leave a dynamic chassis moving nearby.
do {
 let app = try instance("420")
 let fleet = app.groundVehicle!
 let source = NativeOtherVehicles.Pose(id: "coasting", code: "420.0.0.0.", position: SIMD3(900, 0, 3), heading: 0, pitch: 0, roll: 0)
 let position = SIMD3<Double>(SwiftRapierWorld.gtaToRapier(source.position))
 fleet.others.park(source, physicalPose: .init(position: position, rotation: .init(angle: 0, axis: SIMD3(0,1,0))), linear: SIMD3(23,0,0))
 let first = fleet.others.bodyID(source.id)!
 check(fleet.world.raycast(origin: SIMD3<Float>(position), direction: SIMD3(0,-1,0), distance: 400, groups: 0xffff0001) == nil, "Coast fixture needs a missing centre ray")
 for tick in 0..<12 {
     fleet.others.synchronize([source], excluding: nil, near: source.position, delta: 1.0/60, now: Double(tick)*1000/60)
     fleet.world.step()
 }
 let moved = fleet.otherVehicle(source.id)!
 check(fleet.others.bodyID(source.id) == first && moved.dynamic && moved.position.x > source.position.x + 2, "A nearby moving car stopped at release while its driver rolled away")
 fleet.others.synchronize([source], excluding: nil, near: source.position + SIMD3(200,0,0), delta: 1.0/60, now: 1000)
 check(fleet.otherVehicle(source.id)?.dynamic == false, "A distant unsupported vehicle stayed active")
}
// Match the two resource profiles on the same road, chassis and release
// velocity. Original tyre friction acts before the low-speed brake takes over.
do {
 func coastingSpeeds(original: Bool) throws -> [Float] {
     let app = try instance("411")
     let fleet = app.groundVehicle!
     fleet.exit()
     check(fleet.world.setOriginalGravityProfile(original), "Could not switch vehicle physics profile")
     check(fleet.world.setLegacyGravity(0.008), "Both coast runs need identical gravity")
     let source = NativeOtherVehicles.Pose(id:"runway", code:"411.0.0.0.", position:SIMD3(0,0,0.65), heading:0, pitch:0, roll:0)
     let pose = NativeUnattendedVehicle.Pose(position:SIMD3(0,0.65,0), rotation:.init(angle:0,axis:SIMD3(0,1,0)))
     fleet.others.park(source, physicalPose:pose, linear:SIMD3(0,0,25.7))
     var speeds:[Float] = []
     for tick in 1...180 {
         fleet.world.step()
         fleet.others.synchronize([source],excluding:nil,near:source.position,delta:1.0/60,now:Double(tick)*1000/60)
         if tick.isMultiple(of:60) {
             let velocity = fleet.otherVehicle(source.id)!.velocity
             speeds.append(hypot(velocity.x,velocity.y))
         }
     }
     return speeds
 }
 let stock = try coastingSpeeds(original:true)
 let browser = try coastingSpeeds(original:false)
 for i in stock.indices {
     check(stock[i] > 0 && stock[i] < browser[i]-1, "Original unattended friction did not slow the coasting car at second \(i+1): \(stock), \(browser)")
 }
}
// A driver from displaced traffic checks the registered hull while the
// player is on foot. Unavailable geometry keeps that hull and its occupant.
do {
 let app = try instance("420")
 let vehicle = app.groundVehicle!
 let transform = vehicle.modelTransform
 let world = vehicle.world
 let collider = vehicle.chassisColliders.first!
 let rotation = world.bodyState(world.colliderInfo(collider)!.body!)!.rotation
 vehicle.parkCurrentVehicle(id: "offline-traffic", code: "420.0.0.0.", health: 200, damage: "", work: 0)
 app.driving = false
 app.installedOffline = true
 let seat = riders.models["420"]!.seats[0]
 let anchor = SIMD3<Double>(seat.position!)
 let physical = vehicle.others.bodyID("offline-traffic")!
 app.geometryReady = false
 if case .unavailable = app.resolveTraffic(id: "offline-traffic", model: "420", seat: anchor, side: seat.side) {} else {
  check(false, "Offline traffic driver passed through unavailable exit geometry")
 }
 app.geometryReady = true
 guard case .ready(let feet?) = app.resolveTraffic(id: "offline-traffic", model: "420", seat: anchor, side: seat.side) else {
  check(false, "Offline traffic driver could not find a clear door on loaded ground")
  fatalError()
 }
 check(abs(feet.z) < 0.00001 && vehicle.others.bodyID("offline-traffic") == physical,
       "Driver exit must use the original ground and retain the same chassis")
 let centre = transform * SIMD4<Float>(Float(seat.side) * 2.8, 0, 0, 1)
 let wall = world.addBox(halfExtents: SIMD3(1.4, 3, 5),
                         position: SwiftRapierWorld.gtaToRapier(SIMD3(centre.x, centre.y, 1)), rotation: rotation)!
 world.setColliderGroups(wall, collision: 131071, solver: 0xffffffff)
 if case .unavailable = app.resolveTraffic(id: "offline-traffic", model: "420", seat: anchor,
                                           side: seat.side, occupiedDoorOnly: true) {} else {
     check(false, "Pull-out preflight sold a blocked door as an exit via the opposite side")
 }
 _ = world.removeCollider(wall)
 guard case .ready(let clear?) = app.resolveTraffic(id: "offline-traffic", model: "420", seat: anchor,
                                                     side: seat.side, occupiedDoorOnly: true) else {
     fatalError("Opening the occupied traffic door should allow a supported landing")
 }
 check((transform.inverse * SIMD4(clear, 1)).x * Float(seat.side) > 0.9 && vehicle.others.bodyID("offline-traffic") == physical,
       "Pull-out preflight changed the registered chassis or chose the wrong side")
}
print("PASS passenger exit keeps shared chassis and publishes foot/seat release only: \(checks) total actual runtime checks")

// A transferred driver can drive the same damaged chassis once its wheels
// have settled, and relinquishes pedals when the seat owner is removed.
do {
 let app = try instance("420")
 let vehicle = app.groundVehicle!, world = vehicle.world
 let point = SIMD3<Float>(25, 10, 0)
 let initial = SwiftRapierWorld.gtaToRapier(point)
 // Start outside both the fixture floor and the vehicle world's seabed.
 let beyondFloor = SIMD3<Float>(170, 0, 0)
 let unloadedPosition = initial + beyondFloor - SIMD3(0, 1, 0)
 let roadBody = world.addBody(kind: .kinematicPosition, position: unloadedPosition)!
 let roadHull = world.addBox(halfExtents: SIMD3(1, 0.4, 2), body: roadBody)!
 let source = NativeOtherVehicles.Pose(id: "offline-contact", code: "420.0.0.0.", position: point, heading: 0,
                                       pitch: 0, roll: 0, health: 875, offlineDamage: true)
 var laneOpen = false
 var pedalSteps = 0
 let accepted = vehicle.others.displaceOfflineTraffic(source, wheelPhase: 1.4, colliders: [roadHull],
     transition: .collision(world.bodyState(roadBody)!), roadDriver: { _, _, stable, _ in
         guard stable && laneOpen else { return nil }
         pedalSteps += 1
         return .init(throttle: 0.42, steer: 0, handbrake: false, pedals: SIMD2(0.42, 0))
     }) { world.removeBody(roadBody) }
 check(accepted, "The original road chassis was not handed to the driver")
 let replacement = vehicle.others.bodyID(source.id)!
 let observer = point + SIMD3(24, 0, 0)
 world.step()
 var supported = world.bodyState(replacement)!
 let centerProbe = world.raycast(origin: supported.position, direction: SIMD3(0, -1, 0), distance: 400, groups: 0xffff0001)
 check(centerProbe == nil, "The center probe fixture unexpectedly found support: \(String(describing: centerProbe?.body))")
 vehicle.others.synchronize([source], excluding: nil, near: observer + beyondFloor,
                            delta: 1.0 / 60, now: 1_000)
 check(vehicle.others.bodyID(source.id) == replacement && vehicle.otherVehicle(source.id)?.dynamic == true,
       "A missing center probe demoted a nearby chassis with an active driver")
 supported.position = initial
 supported.linearVelocity = .zero
 check(world.setBodyState(supported, for: replacement), "Could not return the road surface under the recovering chassis")
 for step in 0..<240 {
     world.step()
     vehicle.others.synchronize([source], excluding: nil, near: observer, delta: 1.0 / 60,
                                now: 1_000 + Double(step) * 1_000 / 60)
 }
 check(vehicle.others.bodyID(source.id) == replacement && vehicle.otherVehicle(source.id)?.dynamic == true,
       "A driver waiting for a closed lane lost the physical chassis while the player was still nearby")
 check(pedalSteps == 0, "A waiting driver commanded pedals before the lane opened")
 laneOpen = true
 for _ in 0..<230 { world.step() }
 let recovered = vehicle.otherVehicle(source.id)!
 check(pedalSteps > 30 && recovered.position.y > point.y + 3 && recovered.followingRoad,
       "A stable driver did not accelerate its own chassis through the physical solver")
 check(vehicle.others.bodyID(source.id) == replacement && recovered.health == 875,
       "Road recovery replaced the chassis or reset its collision damage")
 vehicle.others.releaseOfflineDriver(id: source.id)
 let beforeRelease = pedalSteps
 for _ in 0..<3 { world.step() }
 check(pedalSteps == beforeRelease && vehicle.otherVehicle(source.id)?.followingRoad == false,
       "An exited driver retained vehicle control")
}
print("PASS offline pedal handoff with retained damage, same Rapier body, and driver release: \(checks) total")

for stoppedTransition: NativeOtherVehicles.OfflineTrafficTransition in [.parkedPatrol, .stoppedForEntry] {
 let app = try instance("420")
 let vehicle = app.groundVehicle!, world = vehicle.world
 let point = SIMD3<Float>(25, 10, 0)
 let roadBody = world.addBody(kind: .kinematicPosition, position: SwiftRapierWorld.gtaToRapier(point))!
 let roadHull = world.addBox(halfExtents: SIMD3(1, 0.4, 2), body: roadBody)!
 let source = NativeOtherVehicles.Pose(id: "offline-parked-patrol", code: "420.0.0.0.", position: point, heading: 0,
                                       pitch: 0, roll: 0, health: 923, offlineDamage: true)
 func park(release: Bool) -> Bool {
     vehicle.others.displaceOfflineTraffic(source, wheelPhase: 1.4, colliders: [roadHull], transition: stoppedTransition,
                                            roadDriver: { _, _, _, _ in nil }) {
         release && world.removeBody(roadBody)
     }
 }
 check(!park(release: false) && vehicle.others.bodyID(source.id) == nil && world.bodyState(roadBody) != nil,
       "A failed stopped-patrol handoff removed the compact vehicle or published a replacement")
 check(park(release: true) && world.bodyState(roadBody) == nil, "The stopped patrol did not have a single physics owner")
 let replacement = vehicle.others.bodyID(source.id)!
 let frame = world.bodyState(replacement)!
 check(frame.linearVelocity == .zero && frame.angularVelocity == .zero && vehicle.otherVehicle(source.id)?.health == 923,
       "Voluntary stopping changed velocity or damage during the transfer")
 for _ in 0..<90 { world.step() }
 guard let seat = app.riderDefinitions?.models["420"]?.seats.first, let anchor = seat.position,
       case .ready(let feet?) = app.resolveTraffic(id: source.id, model: "420", seat: SIMD3<Double>(anchor), side: seat.side) else {
     throw NSError(domain: "A stopped patrol could not resolve a supported driver exit", code: 1)
 }
 vehicle.others.releaseOfflineDriver(id: source.id)
 world.step()
 check(abs(feet.z - point.z) < 0.001 && vehicle.others.bodyID(source.id) == replacement
       && vehicle.others.offlineDriverDiagnostics(id: source.id)?.attached == false,
       "The driver exit removed the chassis, kept its controls or lost the floor")
}
print("PASS stationary patrol transfer, supported door exit and one parked Rapier body: \(checks) total")

// A settled rollover must retain its inverted damage clock while its driver
// waits. When the car catches fire it still needs valid ground beside the hull.
do {
 let app = try instance("401")
 let vehicle = app.groundVehicle!, world = vehicle.world
 let point = SIMD3<Float>(25, 10, 1)
 let roof = simd_quatf(angle: .pi, axis: SIMD3<Float>(0, 0, 1))
 let roadBody = world.addBody(kind: .kinematicPosition, position: SwiftRapierWorld.gtaToRapier(point), rotation: roof)!
 let roadHull = world.addBox(halfExtents: SIMD3(1, 0.4, 2), body: roadBody)!
 let source = NativeOtherVehicles.Pose(id: "offline-rollover", code: "401.0.0.0.", position: point, heading: 0,
                                       pitch: 0, roll: .pi, health: 895, offlineDamage: true)
 check(vehicle.others.displaceOfflineTraffic(source, wheelPhase: 0, colliders: [roadHull],
              transition: .collision(world.bodyState(roadBody)!), roadDriver: { _, _, _, _ in nil }) {
     world.removeBody(roadBody)
 }, "Could not hand the overturned car to the offline physics owner")
 let body = vehicle.others.bodyID(source.id)!
 var heldFireDelay = true
 for frame in 0..<900 {
     world.step()
     vehicle.others.synchronize([source], excluding: nil, near: point + SIMD3(20, 0, 0),
                                delta: 1.0 / 60, now: 1_000 + Double(frame) * 1_000 / 60)
     if frame < 500 {
         heldFireDelay = heldFireDelay && vehicle.otherVehicle(source.id)?.burning == false
     } else if vehicle.otherVehicle(source.id)?.burning == true { break }
 }
 check(heldFireDelay, "The overturned body skipped its fire delay")
 guard let burning = vehicle.otherVehicle(source.id) else { fatalError("Missing overturned vehicle") }
 check(burning.burning == true && burning.health == 249 && vehicle.others.bodyID(source.id) == body,
       "The resident body did not keep its rollover fire clock")
 let seat = SIMD3<Double>(riders.models["401"]!.seats[0].position!)
 app.geometryReady = false
 if case .unavailable = app.resolveTraffic(id:source.id,model:"401",seat:seat,side:-1) {} else {
     check(false, "An overturned seat selected landing in unloaded geometry")
 }
 app.geometryReady = true
 guard case .ready(let feet?) = app.resolveTraffic(id:source.id,model:"401",seat:seat,side:-1) else {
     check(false, "An overturned car on original collision could not find clear nearby ground"); fatalError()
 }
 check(abs(feet.z) < 0.02 && simd_distance(feet, burning.position) < 4,
       "The overturned car's selected landing is outside the near pavement")
 let hull = vehicle.shotVehicleColliders(id: source.id)
 // Query a path crossing the original hull and compare with its car excluded.
 let shape = world.colliderInfo(hull.sorted().first!)!
 let acrossHull = SwiftRapierWorld.rapierToGTA(shape.translation) - SIMD3(0, 0, 0.4)
 check(!app.clearCrawl(from: acrossHull, to: acrossHull + SIMD3(2, 0, 0), excluding: []),
       "The crawl ray failed to recognize the original vehicle collision group")
 check(app.clearCrawl(from: acrossHull, to: acrossHull + SIMD3(2, 0, 0), excluding: hull),
       "The overturned car blocked its own occupant's crawl")
 // A different vehicle clip can cross the original's 1.27 m crawl
 // without occupying the final landing.
 let crawlStart = feet + SIMD3(-1.265625, 0, 0)
 let blockAt = feet + SIMD3(-0.65, 0, 0.4)
 let doorBlocker = world.addBox(halfExtents: SIMD3(0.06, 0.25, 0.24), position: SwiftRapierWorld.gtaToRapier(blockAt))!
 world.setColliderGroups(doorBlocker, collision: 8454127, solver: 0xffffffff)
 check(!app.clearCrawl(from: crawlStart, to: feet, excluding: hull),
       "Ignoring the original chassis also ignored an independent obstacle")
 world.removeCollider(doorBlocker)
 app.geometryReady = false
 check(!app.clearCrawl(from: crawlStart, to: feet, excluding: hull), "The crawl crossed unavailable geometry")
}
print("PASS inverted body, delayed fire and collision-checked exit ground: \(checks) total")

// Captured boarding ray in model-relative GTA axes. The original owner-supplied
// Infernus chassis uses membership4; parking adapters use membership0x80.
// A compact parked-hull fixture cannot prove the promoted owned query works.
do {
    let app=try instance("411")
    let world=app.groundVehicle!.world
    app.driving=true;app.boardingInProgress=true;app.ownRiderPlayback=nil
    app.gameCamera.vehicleView=4 // Outside/cabin view boundary, not a drive-control gate.
    app.configureCameraTrace()
    check(world.step(),"Original owned chassis query indexing failed")
    let model=app.groundVehicle!.modelTransform
    func placed(_ local:SIMD3<Float>)->SIMD3<Float> {
        let point=model*SIMD4(local,1);return SIMD3(point.x,point.y,point.z)
    }
    let focus=placed(SIMD3<Float>(1.5860,-0.4716,0.8325))
    let eye=placed(SIMD3<Float>(-2.1708,-0.4664,0.4428))
    let direction=simd_normalize(eye-focus),distance=simd_distance(eye,focus)
    let ignored=Set([app.character!.queries.walker,app.character!.queries.probe])
    let old=world.queryRay(origin:SwiftRapierWorld.gtaToRapier(focus),direction:SwiftRapierWorld.gtaToRapier(direction),
        distance:distance,groups:0xffff0081,excludingColliders:ignored)
    let actual=app.gameCamera.trace!(focus,direction,distance)
    check(old==nil,"Original captured ray did not distinguish the old missing-owned mask")
    check(actual==nil,"Captured centre ray incorrectly hit above the original roof")
    let lower=focus-SIMD3<Float>(0,0,0.2)
    let oldLower=world.queryRay(origin:SwiftRapierWorld.gtaToRapier(lower),direction:SwiftRapierWorld.gtaToRapier(direction),
        distance:distance,groups:0xffff0081,excludingColliders:ignored)
    let actualLower=app.gameCamera.trace!(lower,direction,distance)
    check(oldLower==nil,"Lower original probe did not witness the old missing-owned filter")
    if actualLower==nil {
        let direct=world.queryRay(origin:SwiftRapierWorld.gtaToRapier(lower),direction:SwiftRapierWorld.gtaToRapier(direction),
            distance:distance,groups:0xffff0085,excludingColliders:ignored)
        print("OWNED_RAY_DIAGNOSTIC focus=\(lower) eye=\(eye) direct=\(String(describing:direct?.distance)) transform=\(model)")
    }
    check(actualLower != nil && actualLower!<distance,"Original owned chassis remained absent from the corrected foot mask")
}
print("PASS owned original camera membership: \(checks) total real runtime checks; captured model-relative boarding ray distinguishes membership4 from parked membership0x80")
