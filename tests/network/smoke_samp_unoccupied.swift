// SPDX-License-Identifier: AGPL-3.0-only
// Real owned-server forwarding. Scripted poses do not prove native physics.
import Foundation
import simd

struct UnoccupiedFailure:Error,CustomStringConvertible {let description:String}
let profile=CommandLine.arguments[1],address=CommandLine.arguments[2]
let version:NativeSAMPProtocol.Version=profile=="dl" ? .dl:.v037
let output=URL(fileURLWithPath:CommandLine.arguments[3])
let sender=NativeSAMPClient(address:address,nickname:"ZGTAUnoccSender",version:version,installationID:try NativeSAMPProtocol.installationID(source:Data("ZGTA560UNOCSENDER000".utf8)))
let observer=NativeSAMPClient(address:address,nickname:"ZGTAUnoccObserver",version:version,installationID:try NativeSAMPProtocol.installationID(source:Data("ZGTA560UNOCWATCHER00".utf8)))
let adapter=NativeSAMPWorldConnection(client:observer,requiresInstalledResources:true)
let coordinates=try NativeSAMPVehicleCoordinates(installedOrigins:[411:0.625])
let skins=try NativeSAMPSkinCatalog(installedModels:[7:"authored_test_identity"])
guard adapter.bindOriginalMetadata(skins:skins,coordinates:coordinates) else{throw UnoccupiedFailure(description:"Original-origin adapter binding failed")}
var rows=[RemoteVehicle](),messages=[String](),feet=[SIMD3<Float>(1510,-1720,13.5),SIMD3<Float>(1510,-1720,13.5)]
var seat:Int?,phase="spawn",driver=false,last=Date.distantPast
adapter.onVehicles={rows=$0}
for (i,c) in [sender,observer].enumerated() {
    c.onClass={_ in _=c.requestSpawn()};c.onSpawn={feet[i]=$0.position}
    c.onPosition={p,_,_ in feet[i]=p}
}
sender.onChat={messages.append($0)}
observer.onChat={messages.append($0)}
sender.onEnter={_,at in seat=Int(at);driver=at==0}
sender.onExit={_ in seat=nil;driver=false}
var keepCar=NativeSAMPProtocol.Car(id:1,position:SIMD3(1512,-1720,13.5),quaternion:SIMD4(1,0,0,0))
func tick() {
    sender.poll();observer.poll()
    if Date().timeIntervalSince(last)>0.05 {
        if sender.state == .spawned {
            if driver {_=sender.sendCar(keepCar)}
            else if let seat {_=sender.sendPassenger(vehicleID:1,seat:seat,position:keepCar.position,health:100,armour:0)}
            else {_=sender.sendFoot(.init(position:feet[0],heading:0,health:100,armour:0))}
        }
        if observer.state == .spawned {_=observer.sendFoot(.init(position:feet[1],heading:0,health:100,armour:0))}
        last=Date()
    }
    RunLoop.current.run(until:Date().addingTimeInterval(0.008))
}
func until(_ seconds:Double=10,_ condition:()->Bool)throws {
    let end=Date().addingTimeInterval(seconds)
    while Date()<end {tick();if condition(){return}}
    throw UnoccupiedFailure(description:"Timeout during\(phase); sender\(sender.state) observer\(observer.state)")
}
func command(_ c:NativeSAMPClient,_ text:String,_ ack:String)throws {
    let before=messages.count;c.sendChat(text)
    try until{messages.dropFirst(before).contains(ack)}
}
func received(_ f:NativeSAMPProtocol.Unoccupied)->Bool {
    guard let v=observer.vehicles[f.id],let row=rows.first(where:{$0.id==String(f.id)}),
          let wire=try?NativeSAMPVehicleCoordinates.rotation(heading:f.angles.heading,pitch:f.angles.pitch,roll:f.angles.roll),
          let body=try?coordinates.body(f.position,model:411,rotation:wire) else{return false}
    return simd_distance(v.position,f.position)<0.001 && v.unoccupiedMotion?.seat==f.seat &&
        simd_distance(row.position,body)<0.001 && abs(row.heading-f.angles.heading)<0.001 &&
        abs(row.pitch-f.angles.pitch)<0.001 && abs(row.roll-f.angles.roll)<0.001
}
func sendUntil(_ f:NativeSAMPProtocol.Unoccupied)throws {
    let raw=try NativeSAMPProtocol.unoccupied(f)
    let end=Date().addingTimeInterval(10);var next=Date.distantPast
    while Date()<end {
        tick()
        if Date().timeIntervalSince(next)>0.08 {_=sender.send(raw,reliability:7,channel:1);next=Date()}
        if received(f){return}
    }
    throw UnoccupiedFailure(description:"No actual209 forwarding during\(phase)")
}
defer{sender.disconnect();observer.disconnect()}
sender.connect();observer.connect()
try until{sender.state == .spawned && observer.state == .spawned && sender.vehicles[1] != nil && observer.players[sender.localID ?? .max] != nil}
phase="observer farther than outside syncer"
try command(observer,"/far","UNOCCUPIED_FAR")
try until{feet[1].x>1530}
let q=try NativeSAMPVehicleCoordinates.rotation(heading:0.4,pitch:-0.13,roll:0.2)
let physical=simd_quatf(ix:-q.y,iy:-q.z,iz:-q.w,r:q.x)
var frame=NativeSAMPProtocol.Unoccupied(id:1,right:physical.act(SIMD3(1,0,0)),forward:physical.act(SIMD3(0,1,0)),position:SIMD3(1514,-1720,14.2),velocity:SIMD3(0.04,-0.03,0.01),angularVelocity:SIMD3(0,0.01,0))
phase="outside209 reaches real observer and native adapter"
try sendUntil(frame)
guard observer.players[sender.localID!]?.occupancy == .onFoot else{throw UnoccupiedFailure(description:"Syncer acquired occupant identity")}
let outside=frame.position
phase="server callback rejects209"
try command(sender,"/deny","UNOCCUPIED_DENY")
frame.position.x+=2
let rejected=try NativeSAMPProtocol.unoccupied(frame),end=Date().addingTimeInterval(0.7)
while Date()<end {tick();_=sender.send(rejected,reliability:7,channel:1)}
guard observer.vehicles[1]?.position==outside else{throw UnoccupiedFailure(description:"Rejected209 moved observer")}
try command(sender,"/allow","UNOCCUPIED_ALLOW")
phase="server reallows209";try sendUntil(frame)
phase="passenger owns unoccupied motion"
sender.sendChat("/passenger");try until{seat==2 && !driver}
frame.seat=2;frame.position+=SIMD3(3,1,0);frame.health=850;keepCar.position=frame.position
try sendUntil(frame)
try until{observer.players[sender.localID!]?.passenger?.seat==2 && observer.vehicles[1]?.health==850}
try command(sender,"/snapshot","UNOCCUPIED_SNAPSHOT")
phase="actual driver handoff"
sender.sendChat("/driver");try until{driver}
try until{observer.players[sender.localID!]?.vehicle==1 && observer.vehicles[1]?.unoccupiedMotion==nil}
var late=frame;late.seat=0;late.position.x+=20
let invalidOwner=try NativeSAMPProtocol.unoccupied(late),blockedUntil=Date().addingTimeInterval(0.7)
while Date()<blockedUntil {tick();_=sender.send(invalidOwner,reliability:7,channel:1)}
guard observer.vehicles[1]?.unoccupiedMotion==nil,simd_distance(observer.vehicles[1]!.position,keepCar.position)<0.01 else{throw UnoccupiedFailure(description:"209 stole live driver authority")}
let result:[String:Any]=["status":"PASS","profile":profile,"actualOwnedServer":true,"outsidePosition":[outside.x,outside.y,outside.z],"passengerPosition":[frame.position.x,frame.position.y,frame.position.z],"passengerHealth":850,"serverCallbackBlockHonored":true,"driverHandoffHonored":true,"normalNativeVehicleAdapterUsed":true,"limitations":"Scripted original-coordinate poses on native protocol clients. No rendered client, physics syncer election or retail timing acceptance."]
try JSONSerialization.data(withJSONObject:result,options:[.prettyPrinted,.sortedKeys]).write(to:output)
print("PASS real\(profile)209 forwarding, callback rejection, passenger motion and driver handoff")
