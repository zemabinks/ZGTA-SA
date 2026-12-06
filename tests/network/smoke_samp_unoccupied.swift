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
let senderAdapter=NativeSAMPWorldConnection(client:sender,requiresInstalledResources:true)
let senderWorld=NativeMultiplayerClient(server:.installedResources,automaticRecoveryTimer:false,legacy:senderAdapter)
let coordinates=try NativeSAMPVehicleCoordinates(installedOrigins:[411:0.625,525:0.75])
let skins=try NativeSAMPSkinCatalog(installedModels:[7:"authored_test_identity"])
guard adapter.bindOriginalMetadata(skins:skins,coordinates:coordinates) else{throw UnoccupiedFailure(description:"Original-origin adapter binding failed")}
guard senderAdapter.bindOriginalMetadata(skins:skins,coordinates:coordinates)else{throw UnoccupiedFailure(description:"Sender original-origin binding failed")}
var rows=[RemoteVehicle](),messages=[String](),feet=[SIMD3<Float>(1510,-1720,13.5),SIMD3<Float>(1510,-1720,13.5)]
var seat:Int?,phase="spawn",driver=false,last=Date.distantPast
var keepCar=NativeSAMPProtocol.Car(id:1,position:SIMD3(1512,-1720,13.5),quaternion:SIMD4(1,0,0,0))
adapter.onVehicles={rows=$0}
for (i,c) in [sender,observer].enumerated() {
    c.onClass={_ in _=c.requestSpawn()};c.onSpawn={feet[i]=$0.position}
    c.onPosition={p,_,_ in feet[i]=p}
}
sender.onChat={messages.append($0)}
observer.onChat={messages.append($0)}
sender.onEnter={id,at in
    seat=Int(at);driver=at==0
    if id != keepCar.id,let car=sender.vehicles[id] {
        keepCar = .init(id:id,position:car.position,quaternion:SIMD4(1,0,0,0))
    }
}
sender.onExit={_ in seat=nil;driver=false}
func tick() {
    sender.poll();observer.poll()
    if Date().timeIntervalSince(last)>0.05 {
        if sender.state == .spawned {
            if driver {keepCar.trailer=sender.vehicles[keepCar.id]?.trailerID ?? 0;_=sender.sendCar(keepCar)}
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
        abs(row.pitch-f.angles.pitch)<0.001 && abs(row.roll-f.angles.roll)<0.001 &&
        row.legacyUnoccupiedMotion?.velocity==f.velocity*50 && row.legacyUnoccupiedMotion?.spin==f.angularVelocity*50
}
func nativeMove(_ f:NativeSAMPProtocol.Unoccupied)throws->[String:Any] {
    let a=f.angles,q=try NativeSAMPVehicleCoordinates.rotation(heading:a.heading,pitch:a.pitch,roll:a.roll)
    let p=try coordinates.body(f.position,model:411,rotation:q)
    func array(_ p:SIMD3<Float>)->[Float]{[p.x,p.y,p.z]}
    return ["position":array(p),"rotation":[q.x,q.y,q.z,q.w],
            "velocity":array(f.velocity*50),"angularVelocity":array(f.angularVelocity*50),"hp":f.health]
}
func publish(_ f:NativeSAMPProtocol.Unoccupied)throws {
    senderWorld.sendVehicleMove(String(f.id),state:try nativeMove(f))
}
func sendUntil(_ f:NativeSAMPProtocol.Unoccupied)throws {
    let end=Date().addingTimeInterval(10);var next=Date.distantPast
    while Date()<end {
        tick()
        if Date().timeIntervalSince(next)>0.08 {try publish(f);next=Date()}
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
phase="nearer actual peer revokes outside ownership"
try command(observer,"/near","UNOCCUPIED_NEAR")
try until{sender.eligibleUnoccupiedSeat(for:1)==nil}
guard !senderWorld.canSimulateUnoccupiedVehicle("1")else{throw UnoccupiedFailure(description:"NMP retained a farther local physics owner")}
var forbidden=frame;forbidden.position.x+=20
guard !sender.sendUnoccupied(forbidden)else{throw UnoccupiedFailure(description:"Farther native API queued motion")}
try publish(forbidden)
guard sender.vehicles[1]?.position==frame.position else{throw UnoccupiedFailure(description:"Denied NMP vmove changed local vehicle cache")}
phase="nearer actual peer sends209 back"
frame.position.x+=1
try until{observer.eligibleUnoccupiedSeat(for:1)==0}
guard observer.sendUnoccupied(frame)else{throw UnoccupiedFailure(description:"Nearer peer could not publish")}
try until{sender.vehicles[1]?.position==frame.position && sender.vehicles[1]?.unoccupiedMotion != nil}
try command(observer,"/far","UNOCCUPIED_FAR")
try until{sender.eligibleUnoccupiedSeat(for:1)==0}
guard senderWorld.canSimulateUnoccupiedVehicle("1")else{throw UnoccupiedFailure(description:"Eligible outside physics owner did not resume")}
let outside=frame.position
phase="server callback rejects209"
try command(sender,"/deny","UNOCCUPIED_DENY")
frame.position.x+=2
let end=Date().addingTimeInterval(0.7)
while Date()<end {tick();try publish(frame)}
guard observer.vehicles[1]?.position==outside else{throw UnoccupiedFailure(description:"Rejected209 moved observer")}
try command(sender,"/allow","UNOCCUPIED_ALLOW")
phase="server reallows209";try sendUntil(frame)
phase="passenger owns unoccupied motion"
sender.sendChat("/passenger");try until{seat==1 && !driver}
try until{observer.players[sender.localID!]?.passenger?.seat==1}
frame.seat=1;frame.position+=SIMD3(3,1,0);frame.health=850;keepCar.position=frame.position
try sendUntil(frame)
try until{observer.players[sender.localID!]?.passenger?.seat==1 && observer.vehicles[1]?.health==850}
try command(sender,"/snapshot","UNOCCUPIED_SNAPSHOT")
phase="actual driver handoff"
sender.sendChat("/driver");try until{driver}
try until{observer.players[sender.localID!]?.vehicle==1 && observer.vehicles[1]?.unoccupiedMotion==nil}
var late=frame;late.seat=0;late.position.x+=20
guard !sender.sendUnoccupied(late) else{throw UnoccupiedFailure(description:"Current driver API emitted unoccupied sync")}
let invalidOwner=try NativeSAMPProtocol.unoccupied(late),blockedUntil=Date().addingTimeInterval(0.7)
while Date()<blockedUntil {tick();_=sender.send(invalidOwner,reliability:7,channel:1)}
guard observer.vehicles[1]?.unoccupiedMotion==nil,simd_distance(observer.vehicles[1]!.position,keepCar.position)<0.01 else{throw UnoccupiedFailure(description:"209 stole live driver authority")}
phase="coupled solver stays with cab driver and uses210"
try command(sender,"/tow","UNOCCUPIED_TOW")
try until{sender.lastQueuedCar?.id==2 && sender.vehicles[2]?.trailerID==1 && observer.players[sender.localID!]?.vehicle==2}
try command(observer,"/near","UNOCCUPIED_NEAR")
try until{sender.players[observer.localID!].map{simd_distance($0.position,sender.vehicles[1]!.position)<0.01} ?? false}
guard senderWorld.canSimulateUnoccupiedVehicle("1"),sender.eligibleUnoccupiedSeat(for:1)==nil,
      !sender.sendUnoccupied(late)else{throw UnoccupiedFailure(description:"Coupled body lost cab physics or admitted detaching209")}
try publish(late)
guard sender.vehicles[2]?.trailerID==1 else{throw UnoccupiedFailure(description:"NMP unoccupied move detached the cab")}
let trailerRoot=sender.vehicles[1]!.position+SIMD3<Float>(0,1,0),trailerRotation=SIMD4<Float>(1,0,0,0)
let trailerBody=try coordinates.body(trailerRoot,model:411,rotation:trailerRotation)
let trailer=NativeSAMPProtocol.Trailer(id:1,position:trailerBody,rotation:trailerRotation,velocity:SIMD3(0,0.02,0),angularVelocity:.zero)
guard senderAdapter.sendTrailerBody(trailer,cab:2)else{throw UnoccupiedFailure(description:"Cab owner could not queue actual210")}
try until{simd_distance(observer.vehicles[1]!.position,trailerRoot)<0.001 && observer.vehicles[2]?.trailerID==1}
try command(sender,"/tow-snapshot","UNOCCUPIED_TOW_SNAPSHOT")
let result:[String:Any]=["status":"PASS","profile":profile,"actualOwnedServer":true,"outsidePosition":[outside.x,outside.y,outside.z],"passengerPosition":[frame.position.x,frame.position.y,frame.position.z],"passengerHealth":850,"serverCallbackBlockHonored":true,"driverHandoffHonored":true,"normalNativeVehicleAdapterUsed":true,"outboundNMPVehicleMoveUsed":true,"bodyOriginAndMomentumBoundaryUsed":true,"actualNearerPeerHandoffUsed":true,"coupledSolverAnd210Preserved":true,"limitations":"Scripted original-coordinate poses through real native NMP/adapter/client on owned stock server. Separate solver and rendered gameplay acceptance required; no retail timing claim."]
try JSONSerialization.data(withJSONObject:result,options:[.prettyPrinted,.sortedKeys]).write(to:output)
print("PASS real\(profile)209 forwarding, callback rejection, passenger motion and driver handoff")
