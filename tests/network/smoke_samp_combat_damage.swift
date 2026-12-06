// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import simd

enum DamageFailure:Error {case failed(String)}
var checks=0
func require(_ value:Bool,_ message:String)throws {checks+=1;if !value{throw DamageFailure.failed(message)}}
func units() throws {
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
try units()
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
    var heldWeapon=22
    var notes:[String]=[]
    network.onLegacyEvent={event in
        if event["t"]as?String=="class"{_=adapter.send(["t":"spawn"])}
        if event["t"]as?String=="position",let p=event["point"]as?SIMD3<Float>{feet=p}
    }
    network.onStatus={notes.append($0)}
    peer.onClass={_ in _=peer.requestSpawn()};peer.onSpawn={peerRoot=$0.position}
    func tick() {
        wire.poll();peer.poll()
        if Date().timeIntervalSince(last)>0.08 {
            if network.isReady{network.sendPosition(feet,heading:0,moving:false,running:false,weapon:heldWeapon)}
            if peer.state == .spawned{_ = peer.sendFoot(.init(position:peerRoot,heading:0,health:100,armour:0))}
            last=Date()
        }
        RunLoop.current.run(until:Date().addingTimeInterval(0.01))
    }
    func wait(_ seconds:Double,_ ready:()->Bool)throws {
        let until=Date().addingTimeInterval(seconds)
        while !ready() && Date()<until{tick()}
        try require(ready(),"Live combat test timed out: "+notes.suffix(3).joined(separator:";"))
    }
    func settle(_ seconds:Double) {let until=Date().addingTimeInterval(seconds);while Date()<until{tick()}}
    network.connect();peer.connect();defer{network.disconnect();peer.disconnect()}
    try wait(12){network.isReady && peer.state == .spawned && peer.localID.flatMap{wire.players[$0]} != nil}
    guard let target=peer.localID else{throw DamageFailure.failed("Peer identity missing")}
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
    settle(0.4)
    let report:[String:Any]=["status":"NATIVE_SENT","profile":profile,"name":name,"checks":checks,
                            "expected":expected,"limits":"Live native NMP/adapter/transport; independent server callbacks must verify receipt. No gameplay, retail or hardware claim."]
    try JSONSerialization.data(withJSONObject:report,options:[.prettyPrinted,.sortedKeys]).write(to:URL(fileURLWithPath:CommandLine.arguments[3]))
    print("Native combat reports sent on \(profile); independent server confirmation required")
}
