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
try units()
try replayUnits()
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
    var heldWeapon=22,peerWeapon:UInt8=0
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
            if network.isReady{network.sendPosition(feet,heading:0,moving:false,running:false,weapon:heldWeapon)}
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
    wire.sendChat("/enemy")
    try wait(3){wire.localTeam==17 && wire.players[target]?.team==18 && wire.canDamageLocalPlayer(from:target)}
    wire.sendChat("/incoming");peerWeapon=22
    try wait(3){network.legacyArmour==10 && !wire.controllable}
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
                            "incoming":["count":received.count,"source":Int(target),"weapon":22,"body":6,"amount":8.25,"health":network.legacyHealth,"armour":network.legacyArmour],
                            "expected":expected,"limits":"Live native NMP/adapter/transport; independent server callbacks must verify receipt. No gameplay, retail or hardware claim."]
    try JSONSerialization.data(withJSONObject:report,options:[.prettyPrinted,.sortedKeys]).write(to:URL(fileURLWithPath:CommandLine.arguments[3]))
    print("Native combat reports sent on \(profile); independent server confirmation required")
}
