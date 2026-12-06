// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import simd

enum DamageFailure:Error {case failed(String)}
var checks=0
func require(_ value:Bool,_ message:String)throws {checks+=1;if !value{throw DamageFailure.failed(message)}}
func units() throws {
    func intro(lag:UInt32,friendly:UInt32)throws->NativeSAMPProtocol.Introduction {
        var w=NativeSAMPProtocol.Writer()
        for _ in 0..<4{w.bit(false)};w.float(0);w.bit(false);w.float(70)
        for _ in 0..<3{w.bit(false)};w.integer(2,size:4);w.integer(7,size:2);w.bit(true);w.integer(1,size:4)
        w.integer(12,size:1);w.integer(10,size:1);w.float(0.008)
        w.bit(false);w.integer(0,size:4);w.bit(false)
        for _ in 0..<3{w.integer(30,size:4)}
        w.integer(1,size:4);w.integer(lag,size:4);w.integer(5,size:1)
        for byte in "owned".utf8{w.integer(UInt32(byte),size:1)}
        for _ in 0..<212{w.integer(0,size:1)}
        w.integer(friendly,size:4)
        let rpc=try NativeSAMPProtocol.rpc(NativeSAMPProtocol.rpc(139,w))
        var reader=try NativeSAMPProtocol.Reader(rpc.data,bits:rpc.bits)
        return try NativeSAMPProtocol.introduction(&reader)
    }
    for lag in UInt32(0)...2 {for friendly in UInt32(0)...1 {
        let parsed=try intro(lag:lag,friendly:friendly)
        try require(parsed.lagCompensation==Int(lag) && parsed.vehicleFriendlyFire==(friendly != 0),"Full InitGame trailer lost lag/vehicle-friendly-fire policy")
    }}
    try require((try?intro(lag:3,friendly:0))==nil,"Unknown lag mode accepted")
    try require((try?intro(lag:1,friendly:2))==nil,"Nonboolean vehicle-friendly-fire trailer accepted")
    for (raw,count,expected) in [(Float(25),1,Float(8.25)),(140,1,46.2),(10,15,49.5),(10,3,9.9)] {
        let value=NativeSAMPWorldConnection.playerDamage(intensity:raw,pellets:count)
        try require(value.map{abs($0-expected)<0.00001}==true,"Player factor/pellet intensity")
        let packet=try NativeSAMPProtocol.damage(taking:false,player:17,amount:value!,weapon:count==1 ? 22:25,body:6)
        let rpc=try NativeSAMPProtocol.rpc(packet)
        var r=try NativeSAMPProtocol.Reader(rpc.data,bits:rpc.bits)
        try require(try !r.bit(),"Outgoing damage changed direction")
        try require(try r.integer(2)==17,"Outgoing damage changed victim")
        try require(try r.float()==value,"Outgoing damage changed Float intensity")
        _=try r.integer(4)
        try require(try r.integer(4)==6,"Outgoing damage lost body part")
    }
    for raw in [Float.nan,.infinity,-.infinity,-1,0,Float.greatestFiniteMagnitude] {
        try require(NativeSAMPWorldConnection.playerDamage(intensity:raw)==nil,"Invalid intensity authorized damage")
    }
    for count in [-1,0,16,Int.max] {
        try require(NativeSAMPWorldConnection.playerDamage(intensity:25,pellets:count)==nil,"Invalid pellet count authorized damage")
    }
}
func replayUnits() throws {
    let root=SIMD3<Float>(100,50,5),center=SIMD3<Double>(100,50,5.3)
    var person=NativeLocalShots.Person(id:"7",feet:SIMD3(100,50,4),heading:0,crouched:false,
        posed:[.init(center:center,radius:0.15,piece:6,bone:22)])
    var shot=NativeSAMPCombatSync.Bullet(hitType:.player,hitID:7,origin:SIMD3(90,50,5.3),
        position:SIMD3(99.85,50,5.3),offset:SIMD3(-0.15,0,0.3),weapon:22)
    func resolve(_ value:NativeSAMPCombatSync.Bullet,body:NativeLocalShots.Person?=nil,
                 intensity:Float=25,world:NativeLocalShots.World = .clear)->NativeSAMPBulletReplay.Hit? {
        NativeSAMPBulletReplay.player(.init(player:9,value:value),localID:7,root:root,
            person:body ?? person,intensity:intensity,world:{_ in world})
    }
    let hit=resolve(shot)
    try require(hit?.amount==8.25 && hit?.body==6 && hit?.shooter==9,"Original posed right-arm contact/intensity lost")
    try require(hit?.reaction.source=="9" && hit?.reaction.point==SIMD3<Double>(shot.origin),"Hit reaction lost source")
    for boundary in [NativeLocalShots.World.hit(2),.unavailable(2),.unavailable(.nan)] {
        try require(resolve(shot,world:boundary)==nil,"A blocked/unloaded world granted a player hit")
    }
    try require(resolve(shot,world:.unavailable(20)) != nil,"Unknown geometry beyond the victim swallowed a real contact")
    shot.position=SIMD3(-100,0,0)
    try require(resolve(shot) != nil,"Old absolute impact overrode the victim-relative endpoint")
    for piece in 3...9 {
        person.posed=[.init(center:center,radius:0.15,piece:piece,bone:3)]
        try require(resolve(shot)?.body==piece,"Pose body piece changed")
    }
    person.posed=nil
    try require(resolve(shot)==nil,"Missing original pose fell back to an approximate capsule")
    person.posed=[.init(center:center,radius:0.15,piece:6,bone:22)]
    for weapon in 0...46 {
        shot.weapon=UInt8(weapon)
        try require((resolve(shot) != nil)==NativeSAMPBulletReplay.singleBulletWeapons.contains(weapon),"Unsupported weapon guessed bullet damage")
    }
    shot.weapon=22
    for raw in [Float.nan,.infinity,-1,0,.greatestFiniteMagnitude] {
        try require(resolve(shot,intensity:raw)==nil,"Invalid incoming intensity caused injury")
    }
    for kind in [NativeSAMPCombatSync.HitType.none,.vehicle,.object,.playerObject] {
        shot.hitType=kind;try require(resolve(shot)==nil,"Non-player claim became a foot injury")
    }
    shot.hitType = .player;shot.hitID=8
    try require(resolve(shot)==nil,"Another player's claim damaged us")
    shot.hitID=7;shot.offset=SIMD3(0,4,0.3)
    try require(resolve(shot)==nil,"A ray missing the posed body caused injury")
    shot.offset=SIMD3(.nan,0,0)
    try require(resolve(shot)==nil,"Nonfinite endpoint reached geometry")
}
func vehicleReplayUnits()throws {
    typealias Replay=NativeSAMPBulletReplay
    let owner=Replay.VehicleOwner(id:12,body:45,model:411,installation:"authored-scene")
    let root=SIMD3<Float>(100,50,5)
    var shot=NativeSAMPCombatSync.Bullet(hitType:.vehicle,hitID:12,origin:SIMD3(90,50,5),
        position:SIMD3(99,50,5),offset:SIMD3(-1,0,0),weapon:22)
    let hull=NativeLocalShots.Hit(distance:9,target:.init(id:"12",kind:3,offlineVehicle:.driven(id:"12",body:45)))
    func resolve(_ contacts:[NativeLocalShots.Hit],world:NativeLocalShots.World = .clear)->Replay.VehicleHit? {
        Replay.vehicle(.init(player:9,value:shot),localID:7,owner:owner,root:root,intensity:25,contacts:{_ in contacts},world:{_ in world})
    }
    let hit=resolve([hull])
    try require(hit?.owner==owner && hit?.intensity==25 && hit?.shooter==9 && hit?.wheel==nil,"Vehicle intensity/lifetime became player damage")
    try require(resolve([])==nil,"Missing original hull authorized vehicle injury")
    let rider=NativeLocalShots.Hit(distance:8,target:.init(id:"7",kind:1,piece:3))
    try require(resolve([hull,rider])==nil,"A nearer occupant was damaged as the chassis")
    for boundary in [NativeLocalShots.World.hit(2),.unavailable(2),.unavailable(.nan)] {
        try require(resolve([hull],world:boundary)==nil,"Blocked/unloaded world granted a hull hit")
    }
    var tyre=hull.target;tyre.wheel=2
    try require(resolve([.init(distance:9,target:tyre)])?.wheel==2,"Selected original tyre lost its identity")
    tyre.offlineVehicle = .driven(id:"12",body:46)
    try require(resolve([.init(distance:9,target:tyre)])==nil,"Replacement physical body inherited a hit")
    shot.position=SIMD3(-100,0,0)
    try require(resolve([hull]) != nil,"Stale absolute impact overrode current model-relative hull")
    shot.hitID=13;try require(resolve([hull])==nil,"Other vehicle claim damaged the local car")
    shot.hitID=12;shot.weapon=25;try require(resolve([hull])==nil,"Shotgun guessed single-bullet vehicle injury")
}
func seatedReplayUnits()throws {
    typealias Scene=NativeOwnedVehicleShotScene
    let actor=NSObject(),car=NSObject(),scene=Scene()
    let owner=Scene.Owner(source:"authored-seats",vehicle:"12",body:45,model:411,skin:7,
        actor:ObjectIdentifier(actor),car:ObjectIdentifier(car),seat:1)
    var vehicle=matrix_identity_float4x4;vehicle.columns.3=SIMD4(100,50,5,1)
    let seat=SIMD3<Float>(0.4,0.2,0.1)
    let root=NativeSAMPBulletReplay.seatedRoot(vehicle:vehicle,seat:seat)!
    try require(simd_distance(root,SIMD3(100.4,50.2,5.1))<0.00001,"Seated root did not use original seat dummy")
    var yaw=matrix_identity_float4x4
    yaw.columns.0=SIMD4(0,1,0,0);yaw.columns.1=SIMD4(-1,0,0,0);yaw.columns.3=vehicle.columns.3
    try require(simd_distance(NativeSAMPBulletReplay.seatedRoot(vehicle:yaw,seat:seat)!,SIMD3(99.8,50.4,5.1))<0.00001,"Seated root lost vehicle rotation")
    var bad=vehicle;bad.columns.3.x = .nan
    try require(NativeSAMPBulletReplay.seatedRoot(vehicle:bad,seat:seat)==nil,"Invalid seated transform authorized a root")
    let body=simd_double4x4(columns:(SIMD4<Double>(vehicle.columns.0),SIMD4<Double>(vehicle.columns.1),
        SIMD4<Double>(vehicle.columns.2),SIMD4<Double>(vehicle.columns.3)))
    // The projected exit-feet plane deliberately differs from the CPed root.
    let person=NativeLocalShots.Person(id:"7",feet:SIMD3(100.4,50.2,3.8),heading:0,crouched:false,
        posed:[.init(center:SIMD3<Double>(root)+SIMD3(0,0,0.3),radius:0.15,piece:6,bone:22)],
        aimPoint:SIMD3<Double>(root)+SIMD3(0,0,0.3))
    let shot=NativeSAMPCombatSync.Bullet(hitType:.player,hitID:7,origin:root+SIMD3(5,0,0.3),
        position:root+SIMD3(0.15,0,0.3),offset:SIMD3(0.15,0,0.3),weapon:22)
    func geometry(glass:Bool,missing:Bool=false)->Scene.Vehicle {
        let panel:[SIMD3<Float>]=[SIMD3(0.8,-2,-1),SIMD3(0.8,2,-1),SIMD3(0.8,0,3)]
        let mesh=NativeLocalShotMesh(positions:panel,indices:[0,1,2],surfaces:[
            .init(node:0,start:0,count:3,side:2,transparent:glass,opacity:glass ? 0.5:1,additive:false)])!
        return .init(mesh:missing ? nil:mesh,matrices:[matrix_identity_double4x4],visible:[true],
            low:SIMD3(-1,-2,-1),high:SIMD3(1,2,3),tyres:[])
    }
    scene.beginFrame(owner:owner);scene.recordRider(person,body:body,owner:owner)
    func replay(glass:Bool,missing:Bool=false,world:NativeLocalShots.World = .clear)->NativeSAMPBulletReplay.Hit? {
        scene.recordVehicle(geometry(glass:glass,missing:missing),owner:owner)
        let snapshot=scene.snapshot(owner:owner,currentBody:body)!
        return NativeSAMPBulletReplay.player(.init(player:9,value:shot),localID:7,root:root,person:snapshot.person,
            intensity:25,contacts:snapshot.hits,world:{NativeLocalShots.cover(world:world,unresolved:snapshot.pendingCover($0))})
    }
    try require(replay(glass:false)==nil,"Opaque original car surface failed to protect seated player")
    try require(replay(glass:true)?.body==6 && replay(glass:true)?.amount==8.25,"Glass did not expose actual posed seated body")
    try require(replay(glass:true,missing:true)==nil,"Missing car mesh authorized a seated injury")
    try require(replay(glass:true,world:.hit(1))==nil,"World cover failed ahead of seated body")
    var otherSeat=owner;otherSeat.seat=2
    try require(scene.snapshot(owner:otherSeat,currentBody:body)==nil,"A different passenger seat inherited the prior pose")
}
try units()
try replayUnits()
try vehicleReplayUnits()
try seatedReplayUnits()
if CommandLine.arguments.count==2 && CommandLine.arguments[1]=="--unit" {
    print("PASS \(checks) actual adapter/player-intensity/RPC checks; no server or rendering claim")
} else {
    guard CommandLine.arguments.count==4 else{throw DamageFailure.failed("address profile output required")}
    let address=CommandLine.arguments[1],profile=CommandLine.arguments[2]
    let version:NativeSAMPProtocol.Version=profile=="dl" ? .dl:.v037
    let nonce=String(UUID().uuidString.prefix(6))
    let name="Damage_"+profile+"_"+nonce
    let subjectID=try NativeSAMPProtocol.installationID(source:Data("0123456789ABCDEFGHIJ".utf8))
    let peerID=try NativeSAMPProtocol.installationID(source:Data("ABCDEFGHIJ0123456789".utf8))
    let wire=NativeSAMPClient(address:address,nickname:name,version:version,installationID:subjectID)
    let peer=NativeSAMPClient(address:address,nickname:"Victim_"+nonce,version:version,installationID:peerID)
    let adapter=NativeSAMPWorldConnection(client:wire)
    let network=NativeMultiplayerClient(server:ServerAddress("http://127.0.0.1:1")!,automaticRecoveryTimer:false,legacy:adapter)
    var feet=SIMD3<Float>(1510,-1720,12.5),peerRoot=SIMD3<Float>(1511,-1720,13.5),last=Date.distantPast
    var heldWeapon=22,peerWeapon:UInt8=0,drivingID:UInt16?
    var hullHealth:Float=1000,carRoot=SIMD3<Float>.zero
    var syncingPassenger=false,passengerRoot=SIMD3<Float>.zero
    var seatedVictim:NativeOwnedVehicleShotScene.Snapshot?,seatedRoot:SIMD3<Float>?
    var notes:[String]=[],bulletPolicies:[Bool]=[]
    network.onLegacyEvent={event in
        if event["t"]as?String=="class"{_=adapter.send(["t":"spawn"])}
        if event["t"]as?String=="position",let p=event["point"]as?SIMD3<Float>{feet=p}
        if event["t"]as?String=="sampBullet"{notes.append("received bullet206");bulletPolicies.append(event["canDamageLocalPlayer"]as?Bool ?? false)}
    }
    network.onStatus={notes.append($0)}
    peer.onClass={_ in _=peer.requestSpawn()};peer.onSpawn={peerRoot=$0.position}
    peer.onPosition={point,_,_ in peerRoot=point}
    func tick() {
        wire.poll();peer.poll()
        if Date().timeIntervalSince(last)>0.08 {
            if network.isReady {
                if let drivingID {
                    var car=NativeSAMPProtocol.Car(id:drivingID,position:carRoot,quaternion:SIMD4(1,0,0,0))
                    car.health=hullHealth;car.playerHealth=UInt8(max(0,min(100,Int(network.legacyHealth))));car.weapon=UInt8(heldWeapon)
                    _=wire.sendCar(car)
                }else if syncingPassenger {
                    network.sendPassengerPosition(feet,heading:0,action:0,velocity:.zero,paused:false,weapon:heldWeapon,legacyRoot:passengerRoot)
                }else{network.sendPosition(feet,heading:0,moving:false,running:false,weapon:heldWeapon)}
            }
            if peer.state == .spawned{_ = peer.sendFoot(.init(position:peerRoot,heading:0,health:100,armour:0,weapon:peerWeapon))}
            last=Date()
        }
        RunLoop.current.run(until:Date().addingTimeInterval(0.01))
    }
    func wait(_ seconds:Double,_ ready:()->Bool)throws {
        let until=Date().addingTimeInterval(seconds)
        while !ready() && Date()<until{tick()}
        try require(ready(),"Live combat timed out: state=\(wire.state),peer=\(peer.state),hp=\(network.legacyHealth),armour=\(network.legacyArmour),controllable=\(wire.controllable),notes="+notes.suffix(8).joined(separator:";"))
    }
    func settle(_ seconds:Double) {let until=Date().addingTimeInterval(seconds);while Date()<until{tick()}}
    network.connect();peer.connect();defer{network.disconnect();peer.disconnect()}
    try wait(12){network.isReady && peer.state == .spawned && peer.localID.flatMap{wire.players[$0]} != nil}
    guard let target=peer.localID else{throw DamageFailure.failed("Peer identity missing")}
    try require(wire.localTeam==255 && wire.players[target]?.team==255 && wire.canDamagePlayer(target),"NO_TEAM must default to255 and allow ordinary combat")
    try require(wire.lagCompensation==1 && wire.vehicleFriendlyFire==(profile=="dl"),"Actual stock server InitGame flags decoded incorrectly")
    adapter.weaponDamage={id in id==22 ? 25:id==25 ? 10:nil}
    adapter.meleeIntensity={weapon,attack,aside in
        guard weapon==0,aside==nil,(1...3).contains(attack)else{return nil}
        return [Float(11),23,37][attack-1] // Authored marker values, not retail data.
    }
    var expected:[[String:Any]]=[]
    for (phase,weapon,pellets,body,attack) in [("pistol_arm",22,1,6,0),("shotgun_leg",25,3,7,0),
                                             ("melee_first",0,1,3,1),("melee_third",0,1,3,3)] {
        heldWeapon=weapon
        wire.sendChat("/phase "+phase);settle(0.2)
        let sent:Bool
        let intensity:Float
        if weapon==0 {
            intensity=attack==1 ? 11:37
            sent=network.sendMeleeHit(to:String(target),weapon:0,attack:attack)
        }else{
            intensity=weapon==22 ? 25:10
            sent=network.sendWeaponShot(weapon:weapon,from:feet+SIMD3(0,0,1.3),to:peerRoot,
                player:String(target),hitType:1,pellets:pellets,piece:body)
        }
        try require(sent,"Actual client refused a valid combat report")
        expected.append(["phase":phase,"weapon":weapon,"selected":weapon,"body":body,"target":Int(target),
                         "amount":Double(NativeSAMPWorldConnection.playerDamage(intensity:intensity,pellets:pellets)!)])
        settle(0.25)
    }
    try require(!network.sendMeleeHit(to:String(target),weapon:0,attack:99),"Invalid combo marker authorized damage")
    try require(!network.sendWeaponShot(weapon:22,from:feet,to:peerRoot,player:String(target),pellets:2),"Pistol accepted a shotgun hit count")
    guard let localID=wire.localID else{throw DamageFailure.failed("Subject identity missing")}
    var received:[NativeIncomingHit]=[],resolved=0
    network.onIncomingHit={received.append($0)}
    network.resolveLegacyBullet={remote in
        resolved+=1
        if let seatedVictim,let seatedRoot {
            return NativeSAMPBulletReplay.player(remote,localID:localID,root:seatedRoot,person:seatedVictim.person,
                intensity:25,contacts:seatedVictim.hits,world:{NativeLocalShots.cover(world:.clear,unresolved:seatedVictim.pendingCover($0))})
        }
        let root=NativeSAMPPedCoordinates.root(feet),center=SIMD3<Double>(root)+SIMD3(0,0,0.3)
        // Authored geometry isolates the actual native packet/damage owners.
        // Original skin/GPU acceptance is a separate application test.
        let person=NativeLocalShots.Person(id:String(localID),feet:SIMD3<Double>(feet),heading:0,crouched:false,
            posed:[.init(center:center,radius:0.15,piece:6,bone:22)])
        return NativeSAMPBulletReplay.player(remote,localID:localID,root:root,person:person,intensity:25,world:{_ in .clear})
    }
    peerWeapon=22;heldWeapon=22
    wire.sendChat("/friendly")
    try wait(3){wire.localTeam==17 && wire.players[target]?.team==17 && peer.localTeam==17 && peer.players[localID]?.team==17}
    try require(!wire.canDamagePlayer(target) && !wire.canDamageLocalPlayer(from:target),"Same-team players remained damageable")
    try require(wire.canDamageLocalDrivenVehicle(from:target)==(profile=="dl"),"Vehicle-friendly-fire leaked into player protection")
    try require(network.sendWeaponShot(weapon:22,from:NativeSAMPPedCoordinates.root(feet),to:peerRoot,player:String(target),piece:6),"Friendly shot presentation was discarded")
    try require(!network.sendMeleeHit(to:String(target),weapon:0),"Ordinary friendly melee sent a damage report")
    settle(0.2)
    let friendRoot=NativeSAMPPedCoordinates.root(feet),friendEnd=friendRoot+SIMD3<Float>(0,0,0.3)
    let friendly=NativeSAMPCombatSync.Bullet(hitType:.player,hitID:localID,origin:peerRoot+SIMD3(0,0,0.3),position:friendEnd,offset:friendEnd-friendRoot,weapon:22)
    try require(peer.send(try NativeSAMPCombatSync.bullet(friendly)),"Friendly source shot failed")
    try wait(3){!bulletPolicies.isEmpty}
    try require(bulletPolicies==[false] && received.isEmpty && resolved==0 && network.legacyHealth==100 && network.legacyArmour==0,"Friendly shot reached damage/reaction or disappeared from presentation")
    guard let vehicleID=wire.vehicles.keys.sorted().first,let vehicle=wire.vehicles[vehicleID] else{throw DamageFailure.failed("Actual server vehicle missing")}
    var vehicleHits=0
    let carOwner=NativeSAMPBulletReplay.VehicleOwner(id:vehicleID,body:123,model:411,installation:"authored-network-car")
    network.resolveLegacyVehicleBullet={remote in
        NativeSAMPBulletReplay.vehicle(remote,localID:localID,owner:carOwner,root:carRoot,intensity:25,contacts:{ray in
            [.init(distance:simd_distance(ray.origin,SIMD3<Double>(carRoot))-1,
                   target:.init(id:String(vehicleID),kind:3,offlineVehicle:.driven(id:String(vehicleID),body:123))) ]
        },world:{_ in .clear})
    }
    network.onLegacyVehicleHit={hit in
        if hit.owner==carOwner {hullHealth-=Float(hit.intensity);vehicleHits+=1}
    }
    drivingID=vehicleID;carRoot=vehicle.position;wire.sendChat("/vehicle");settle(0.35)
    func shootCar()throws {
        let origin=carRoot+SIMD3<Float>(5,0,0),end=carRoot+SIMD3<Float>(1,0,0)
        try require(peer.send(try NativeSAMPCombatSync.bullet(.init(hitType:.vehicle,hitID:vehicleID,
            origin:origin,position:end,offset:end-carRoot,weapon:22))),"Actual peer refused vehicle shot")
        settle(0.4)
    }
    try shootCar()
    try require(vehicleHits==(profile=="dl" ? 1:0) && hullHealth==(profile=="dl" ? 975:1000),"Friendly vehicle policy was not enforced")
    try require(network.legacyHealth==100 && received.isEmpty && resolved==0,"Hull shot reached player vitals/reaction")
    wire.sendChat("/enemy")
    try wait(3){wire.localTeam==17 && wire.players[target]?.team==18 && wire.canDamageLocalPlayer(from:target)}
    try shootCar()
    try require(vehicleHits==(profile=="dl" ? 2:1) && hullHealth==(profile=="dl" ? 950:975),"Enemy vehicle bullet did not reach actual native hull owner")
    let acceptedHullHealth=hullHealth
    let seatedScene=NativeOwnedVehicleShotScene(),seatActor=NSObject(),seatCar=NSObject()
    let seatOwner=NativeOwnedVehicleShotScene.Owner(source:"authored-network-car",vehicle:String(vehicleID),body:123,model:411,skin:7,
        actor:ObjectIdentifier(seatActor),car:ObjectIdentifier(seatCar))
    var carMatrix=matrix_identity_float4x4;carMatrix.columns.3=SIMD4(carRoot,1)
    let seatRoot=NativeSAMPBulletReplay.seatedRoot(vehicle:carMatrix,seat:SIMD3(-0.4,0.2,0.1))!
    let seatBody=simd_double4x4(columns:(SIMD4<Double>(carMatrix.columns.0),SIMD4<Double>(carMatrix.columns.1),
        SIMD4<Double>(carMatrix.columns.2),SIMD4<Double>(carMatrix.columns.3)))
    let seatPerson=NativeLocalShots.Person(id:String(localID),feet:SIMD3<Double>(carRoot)-SIMD3(0,0,1.3),heading:0,crouched:false,
        posed:[.init(center:SIMD3<Double>(seatRoot)+SIMD3(0,0,0.3),radius:0.15,piece:6,bone:22)],
        aimPoint:SIMD3<Double>(seatRoot)+SIMD3(0,0,0.3))
    let pane=NativeLocalShotMesh(positions:[SIMD3(-3,-2,-2),SIMD3(3,-2,-2),SIMD3(0,-2,4)],indices:[0,1,2],surfaces:[
        .init(node:0,start:0,count:3,side:2,transparent:true,opacity:0.5,additive:false)])!
    seatedScene.beginFrame(owner:seatOwner);seatedScene.recordRider(seatPerson,body:seatBody,owner:seatOwner)
    seatedScene.recordVehicle(.init(mesh:pane,matrices:[matrix_identity_double4x4],visible:[true],
        low:SIMD3(-3,-3,-2),high:SIMD3(3,3,4),tyres:[]),owner:seatOwner)
    seatedVictim=seatedScene.snapshot(owner:seatOwner,currentBody:seatBody);seatedRoot=seatRoot
    wire.sendChat("/phase seated");settle(0.2)
    let seatEnd=seatRoot+SIMD3<Float>(0,0,0.3)
    try require(peer.send(try NativeSAMPCombatSync.bullet(.init(hitType:.player,hitID:localID,
        origin:peerRoot+SIMD3(0,0,0.3),position:seatEnd,offset:seatEnd-seatRoot,weapon:22))),"Actual peer refused seated-player shot")
    try wait(2){received.count==1 && peer.players[localID]?.health==91}
    try require(network.legacyHealth==91.75 && network.legacyArmour==0 && hullHealth==acceptedHullHealth,"Seated player injury changed chassis health or was lost")
    try require(received[0].piece==6 && received[0].sourceID==String(target),"Seated player reaction lost source/body")
    received.removeAll();resolved=0;seatedVictim=nil;seatedRoot=nil
    drivingID=nil;wire.sendChat("/leave");settle(0.3)
    passengerRoot=seatRoot+SIMD3(0.8,0,0)
    wire.sendChat("/passenger")
    try wait(3){network.passengerSeat?.index==1}
    // This projected feet plane is intentionally not CPedRoot-1. The explicit
    // original seat root must survive the actual NMP/adapter/server boundary.
    feet=NativeSAMPPedCoordinates.feet(passengerRoot)-SIMD3(0,0,0.7);syncingPassenger=true
    try wait(3){peer.players[localID]?.position==passengerRoot && peer.players[localID]?.passenger?.seat==1}
    let observedPassengerRoot=peer.players[localID]!.position
    syncingPassenger=false;wire.sendChat("/leave")
    try wait(3){network.passengerSeat==nil};settle(0.2)
    wire.sendChat("/incoming");peerWeapon=22
    try wait(3){network.legacyHealth==100 && network.legacyArmour==10 && !wire.controllable}
    settle(0.25)
    try require(simd_distance(NativeSAMPPedCoordinates.root(feet),peerRoot)>0.5,"Test peer did not honor the server's distinct spawn position")
    for index in 1...14 {
        let root=NativeSAMPPedCoordinates.root(feet),end=root+SIMD3<Float>(0,0,0.3)
        let shot=NativeSAMPCombatSync.Bullet(hitType:.player,hitID:localID,origin:peerRoot+SIMD3(0,0,0.3),
            position:end,offset:end-root,weapon:22)
        try require(peer.send(try NativeSAMPCombatSync.bullet(shot)),"Actual peer refused incoming shot")
        try wait(2){received.count==index}
        if index==1 {try require(network.legacyHealth==100 && network.legacyArmour==1.75,"First hit did not consume fractional armour")}
        if index==2 {try require(network.legacyHealth==93.5 && network.legacyArmour==0,"Armour overflow did not reach health exactly once")}
    }
    try require(network.health==0 && network.legacyDeathReason==22 && network.legacyDeathKiller==target,"Incoming fatal shot lost killer/reason")
    try require(received.allSatisfy{$0.sourceID==String(target) && $0.piece==6 && $0.damage==8.25},"Incoming reactions lost source, piece or raw-scaled amount")
    settle(0.4)
    let report:[String:Any]=["status":"NATIVE_SENT","profile":profile,"name":name,"checks":checks,
                            "teamProtection":["friendlyShotPresented":bulletPolicies.first==false,"vehicleFriendlyFire":wire.vehicleFriendlyFire,"resolvedHits":resolved],
                            "vehicle":["id":Int(vehicleID),"health":acceptedHullHealth,"hits":vehicleHits],
                            "seated":["count":1,"source":Int(target),"weapon":22,"body":6,"amount":8.25],
                            "passengerRoot":["expected":[passengerRoot.x,passengerRoot.y,passengerRoot.z],
                                             "observed":[observedPassengerRoot.x,observedPassengerRoot.y,observedPassengerRoot.z]],
                            "incoming":["count":received.count,"source":Int(target),"weapon":22,"body":6,"amount":8.25,"health":network.legacyHealth,"armour":network.legacyArmour],
                            "expected":expected,"limits":"Live native NMP/adapter/transport; independent server callbacks must verify receipt. No gameplay, retail or hardware claim."]
    try JSONSerialization.data(withJSONObject:report,options:[.prettyPrinted,.sortedKeys]).write(to:URL(fileURLWithPath:CommandLine.arguments[3]))
    print("Native combat reports sent on \(profile); independent server confirmation required")
}
