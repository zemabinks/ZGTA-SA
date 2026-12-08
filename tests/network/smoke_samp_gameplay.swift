// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
var checks=0
func check(_ condition:Bool,_ message:String){checks+=1;if !condition{fputs("FAIL \(message)\n",stderr);exit(2)}}
func hex(_ value:String)->Data{let a=Array(value);return Data(stride(from:0,to:a.count,by:2).map{UInt8(String(a[$0...$0+1]),radix:16)!})}
typealias C=NativeSAMPGameplayCommands.Command
let golden:[(UInt8,String,Int,C)]=[
 (15,"00",8,.controllable(false)),(15,"01",8,.controllable(true)),
 (146,"00000000",32,.gravity(0)),(146,"6f12833b",32,.gravity(0.004)),
 (146,"6f12033c",32,.gravity(0.008)),(146,"6f12833c",32,.gravity(0.016)),
 (146,"6f1203bc",32,.gravity(-0.008)),(146,"00004842",32,.gravity(50)),(146,"000048c2",32,.gravity(-50)),
 (159,"01000000803f0000004000004040",112,.vehiclePosition(1,SIMD3(1,2,3))),
 (160,"01000000b442",48,.vehicleHeading(1,-.pi/2)),
 (160,"01000000e143",48,.vehicleHeading(1,-.pi/2)),
 (91,"000000803f0000004000004040",104,.vehicleVelocity(angular:false,SIMD3(1,2,3))),
 (91,"010000803f0000004000004040",104,.vehicleVelocity(angular:true,SIMD3(1,2,3))),
 (157,"0000803f0000004000004040",96,.cameraPosition(SIMD3(1,2,3))),
 (158,"0000803f000000400000404002",104,.cameraLookAt(SIMD3(1,2,3),.cut)),
 (162,"",0,.cameraBehind),
 (124,"01000000",32,.spectating(true)),(124,"00000000",32,.spectating(false)),
 (126,"000001",24,.spectatePlayer(0,.normal)),(127,"010003",24,.spectateVehicle(1,.side)),
 (82,"8000401f80000020000020200000402000005020000060206e0280000080",233,
    .cameraInterpolation(position:true,from:SIMD3(1,2,3),to:SIMD3(4,5,6),milliseconds:1500,cut:.move))]
for(id,bytes,bits,command)in golden {
 let data=hex(bytes),packet=NativeSAMPProtocol.RPC(id:id,data:data,bits:bits)
 check(try NativeSAMPGameplayCommands.decode(packet)==command,"Official command \(id) field/bit layout mismatch: \(bytes)")
 for length in 0..<bits{check((try?NativeSAMPGameplayCommands.decode(.init(id:id,data:data,bits:length)))==nil,"Truncated command accepted/mutated authority")}
 var extended=data;extended.append(0)
 check((try?NativeSAMPGameplayCommands.decode(.init(id:id,data:extended,bits:bits+1)))==nil,"Trailing command data accepted")
}
for(id,bytes)in [(UInt8(15),"02"),(124,"01"),(124,"02000000"),(158,"0000803f000000400000404000"),(126,"ffff01"),(126,"010004"),(127,"000001"),(157,"0000c07f0000004000004040")] {
 let d=hex(bytes);check((try?NativeSAMPGameplayCommands.decode(.init(id:id,data:d,bits:d.count*8)))==nil,"Malformed typed command accepted")
}
check(try NativeSAMPGameplayCommands.decode(.init(id:250,data:Data(),bits:0))==nil,"Unrelated RPC swallowed")
for bytes in ["020000803f0000004000004040","000000c07f0000004000004040","00ffff7f7f0000004000004040"] {
 let data=hex(bytes)
 check((try?NativeSAMPGameplayCommands.decode(.init(id:91,data:data,bits:104)))==nil,"Invalid/overflowing vehicle motion accepted")
}
for data in ["0000807f","000080ff","0100c07f","00004c42","00004cc2"] {
 check((try?NativeSAMPGameplayCommands.decode(.init(id:146,data:hex(data),bits:32)))==nil,"Invalid/unsupported gravity accepted or clamped")
}
let spectator=try NativeSAMPGameplayCommands.spectator(position:SIMD3(1,2,3),keys:0x1234,axes:SIMD2(-128,128))
check(spectator==hex("d480ff800034120000803f0000004000004040"),"Spectator212 layout or physical point changed")
check((try?NativeSAMPGameplayCommands.spectator(position:SIMD3(.nan,0,0)))==nil,"Nonfinite spectator position accepted")
check((try?NativeSAMPGameplayCommands.spectator(position:.zero,axes:SIMD2(129,0)))==nil,"Invalid spectator analog axis accepted")
var authority=NativeSAMPGameplayCommands.Authority()
func event(_ generation:UInt64,_ sequence:UInt64,_ command:C)->NativeSAMPGameplayCommands.Event{.init(generation:generation,sequence:sequence,command:command)}
check(!authority.apply(event(4,1,.controllable(false))),"Authority accepted command before session reset")
check(authority.apply(event(4,0,.reset)) && !authority.inputBlocked,"Fresh reset failed")
check(authority.apply(event(4,1,.controllable(false))) && authority.inputBlocked,"Server freeze not authoritative")
check(authority.apply(event(4,2,.cameraBehind)) && authority.inputBlocked,"Camera reset unfroze controls")
check(authority.apply(event(4,3,.spectating(true))) && authority.inputBlocked,"Spectating failed to block input")
check(authority.apply(event(4,4,.controllable(true))) && authority.inputBlocked,"Unfreeze bypassed spectator input block")
check(!authority.apply(event(3,0,.reset)) && authority.inputBlocked,"Old reset released replacement authority")
check(authority.apply(event(5,0,.reset)) && !authority.inputBlocked,"New session retained old freeze/spectator")
check(!authority.apply(event(4,100,.spectating(true))) && !authority.inputBlocked,"Old generation retargeted camera/input")
check(authority.apply(event(5,1,.controllable(false))) && !authority.apply(event(5,1,.controllable(true))) && authority.inputBlocked,"Duplicate callback changed authority")
check(!authority.apply(event(5,0,.reset)) && authority.inputBlocked,"Duplicate reset released current freeze")
check(authority.apply(event(5,2,.gravity(0.004))) && authority.gravity==0.004 && authority.inputBlocked,"Gravity changed input ownership or was lost")
check(!authority.apply(event(5,100,.gravity(.nan))) && authority.sequence==2 && authority.gravity==0.004,"Invalid gravity advanced authority")
check(!authority.apply(event(4,999,.gravity(0.016))) && authority.gravity==0.004,"Stale gravity crossed session")
check(authority.apply(event(5,3,.gravity(0))) && authority.gravity==0,"Zero gravity lost")
check(authority.apply(event(6,0,.reset)) && authority.gravity==nil,"Retired gravity leaked into replacement connection")
for command:C in [.vehiclePosition(0,.zero),.vehiclePosition(1,SIMD3(.nan,0,0)),.vehicleHeading(.max,0),.vehicleHeading(1,.infinity)] {
 check(!authority.apply(event(6,1,command)) && authority.sequence==0,"Invalid vehicle transform advanced authority")
}
check(authority.apply(event(6,1,.vehiclePosition(1,SIMD3(1,2,3)))) && !authority.inputBlocked,"Vehicle relocation changed input ownership")
check(!authority.apply(event(5,999,.vehicleHeading(1,0))) && authority.sequence==1,"Retired vehicle command crossed sessions")

// Player gait policy shares connection sequence ownership without altering input.
do {
 var a=NativeSAMPGameplayCommands.Authority()
 check(a.apply(event(20,0,.reset)) && a.usePlayerPedAnimations==nil,"Fresh session invented a gait policy")
 check(a.apply(event(20,1,.playerPedAnimations(true))) && a.usePlayerPedAnimations==true && !a.inputBlocked,"Player gait policy was dropped or froze input")
 check(!a.apply(event(19,99,.playerPedAnimations(false))) && a.usePlayerPedAnimations==true,"Old gait policy crossed sessions")
 check(!a.apply(event(20,1,.playerPedAnimations(false))) && a.usePlayerPedAnimations==true,"Duplicate gait policy overwrote current state")
 check(a.apply(event(20,2,.playerPedAnimations(false))) && a.usePlayerPedAnimations==false,"Explicit skin gait was not retained")
 check(a.apply(event(21,0,.reset)) && a.usePlayerPedAnimations==nil,"Gait policy leaked into a replacement session")
}

// Actual Client→adapter→NMP callback and generation admission. No socket is
// opened in this decoder test; the live owned-server gate is separate.
for version:NativeSAMPProtocol.Version in [.v037,.dl] {
 let clockClient=NativeSAMPClient(address:"127.0.0.1:1",nickname:"Clock_QA",version:version,installationID:"Clock")
 let clockAdapter=NativeSAMPWorldConnection(client:clockClient)
 let clockNetwork=NativeMultiplayerClient(server:ServerAddress("http://127.0.0.1:1")!,automaticRecoveryTimer:false,legacy:clockAdapter)
 var clockEvents=[(Double?,Double?)]()
 var weatherEvents=[Int?]()
 clockNetwork.onEnvironment={weather,shift,hold in clockEvents.append((shift,hold));weatherEvents.append(weather)}
 clockClient.disconnect()
 for hour:UInt32 in [23,12,0,23] {
  var message=NativeSAMPProtocol.Writer();message.integer(hour,size:1)
  let count=clockEvents.count
  try clockClient.receive(NativeSAMPProtocol.rpc(94,message))
  check(clockEvents.count==count+1 && clockEvents.last?.1==Double(hour)*60_000,"Actual legacy world-time update did not reach NMP's held clock")
 }
 let count=clockEvents.count
 for (bytes,bits) in [("",0),("0c",7),("1800",8),("ff",8),("0c00",16)] {
  do {try clockClient.receive(NativeSAMPProtocol.rpc(94,{var w=NativeSAMPProtocol.Writer();w.bytes(hex(bytes),bits:bits);return w}()));check(false,"Malformed world-time update accepted")}
  catch NativeSAMPProtocol.Error.invalid {}
  check(clockEvents.count==count,"Malformed world-time update mutated the live clock")
 }
 for weather:UInt32 in [0,8,16,22,255] {
  var message=NativeSAMPProtocol.Writer();message.integer(weather,size:1)
  let count=clockEvents.count
  try clockClient.receive(NativeSAMPProtocol.rpc(152,message))
  check(clockEvents.count==count+1 && weatherEvents.last! == Int(weather),"Actual legacy weather byte did not reach NMP")
  check(clockEvents.last?.1==23*60_000,"Weather update changed the authoritative clock")
 }
 let weatherCount=clockEvents.count
 for (bytes,bits) in [("",0),("08",7),("0800",16)] {
  do {try clockClient.receive(NativeSAMPProtocol.rpc(152,{var w=NativeSAMPProtocol.Writer();w.bytes(hex(bytes),bits:bits);return w}()));check(false,"Malformed weather update accepted")}
  catch NativeSAMPProtocol.Error.invalid {}
  check(clockEvents.count==weatherCount,"Malformed weather update mutated environment state")
 }
}
let client=NativeSAMPClient(address:"127.0.0.1:1",nickname:"Local_QA",version:.v037,installationID:"A")
let adapter=NativeSAMPWorldConnection(client:client)
let network=NativeMultiplayerClient(server:ServerAddress("http://127.0.0.1:1")!,automaticRecoveryTimer:false,legacy:adapter)
var received=[NativeSAMPGameplayCommands.Event]()
network.onLegacyEvent={if let e=$0["event"]as?NativeSAMPGameplayCommands.Event{received.append(e)}}
client.disconnect();let generation=client.gameplayGeneration
func receive(_ id:UInt8,_ bytes:Data,_ bits:Int?=nil)throws{var w=NativeSAMPProtocol.Writer();w.bytes(bytes,bits:bits);try client.receive(NativeSAMPProtocol.rpc(id,w))}
try receive(15,hex("00"));check(network.serverInputBlocked && network.originalInputBlocked && !client.controllable,"Actual NMP legacy freeze gate ignored15")
try receive(157,hex("0000803f0000004000004040"));check(received.last?.command == .cameraPosition(SIMD3(1,2,3)),"Camera world point received a pedestrian offset")
try receive(124,hex("01000000"));check(network.legacySpectating && network.serverInputBlocked,"Actual NMP spectator authority ignored124U32")
try receive(15,hex("01"));check(network.serverInputBlocked,"Controllable true erased independent spectator gate")
try receive(146,hex("6f12833b"));check(client.gravity==0.004 && received.last?.command == .gravity(0.004) && network.serverInputBlocked,"Actual Client/adapter/NMP dropped gravity or released spectator freeze")
let beforeInvalidGravity=received.count
do {try receive(146,hex("0100c07f"));preconditionFailure("Malformed gravity accepted by actual Client")}catch NativeSAMPProtocol.Error.invalid{}
check(received.count==beforeInvalidGravity && client.gravity==0.004,"Malformed gravity mutated actual Client/adapter")
let before=received.count
adapter.onEvent?(["t":"sampGameplay","event":event(generation-1,1000,.cameraBehind)])
check(received.count==before && network.legacySpectating,"NMP forwarded stale camera event")
client.disconnect();check(!network.serverInputBlocked && !network.legacySpectating,"Reconnect retained old server input authority")
check(client.gravity==nil,"Client disconnect retained server gravity")
adapter.onEvent?(["t":"sampGameplay","event":event(generation,9999,.controllable(false))])
check(!network.serverInputBlocked,"Delayed prior-session freeze crossed reset")
// Minimal authored InitGame bits reach the real Client/adapter/NMP before
// class/state/environment callbacks. This decoder fixture opens no socket.
func introduction(_ gravity:Float,playerAnimations:Bool=false)->NativeSAMPProtocol.Writer {
 var w=NativeSAMPProtocol.Writer()
 w.bit(false);w.bit(playerAnimations);w.bit(false);w.bit(false);w.float(0);w.bit(false);w.float(0)
 for _ in 0..<3{w.bit(false)};w.integer(2,size:4);w.integer(7,size:2);w.bit(false);w.integer(0,size:4)
 w.integer(12,size:1);w.integer(10,size:1);w.float(gravity);return w
}
for version in [NativeSAMPProtocol.Version.v037,.dl] {for playerAnimations in [false,true] {
 let c=NativeSAMPClient(address:"127.0.0.1:1",nickname:"Gravity_QA",version:version,installationID:"A")
 let a=NativeSAMPWorldConnection(client:c)
 let n=NativeMultiplayerClient(server:ServerAddress("http://127.0.0.1:1")!,automaticRecoveryTimer:false,legacy:a)
 var log=[String](),last:NativeSAMPGameplayCommands.Event?,initialGravity=false
 n.onLegacyEvent={if let e=$0["event"]as?NativeSAMPGameplayCommands.Event{last=e;if e.command == .gravity(0.016){initialGravity=true};log.append("command")}}
 c.disconnect();log=[];initialGravity=false
 c.onPlayers={_ in check(c.gravity==0.016 && initialGravity && last?.command == .playerPedAnimations(playerAnimations),"Initial gravity arrived after a physical/class callback");log.append("players")}
 c.onVehicles={_ in check(c.gravity==0.016,"Initial vehicle snapshot preceded gravity");log.append("vehicles")}
 c.onEnvironment={_,_,_,_ in check(c.gravity==0.016,"Initial environment preceded gravity");log.append("environment")}
 try c.receive(NativeSAMPProtocol.rpc(139,introduction(0.016,playerAnimations:playerAnimations)))
 check(log.first=="command" && log.contains("environment") && c.gravity==0.016,"Actual InitGame dropped/reordered gravity")
 c.onPlayers=nil;c.onVehicles=nil;c.onEnvironment=nil
 var afterRetirement=0
 c.onEnvironment={_,_,_,_ in afterRetirement+=1}
 n.onLegacyEvent={if let e=$0["event"]as?NativeSAMPGameplayCommands.Event,case .gravity=e.command{c.disconnect()}}
 let oldEpoch=c.gameplayGeneration
 try c.receive(NativeSAMPProtocol.rpc(139,introduction(0.004)))
 check(c.gameplayGeneration>oldEpoch && c.gravity==nil && c.localID==nil && afterRetirement==0,"Retired initial-gravity callback resumed stale InitGame work")
 n.onLegacyEvent={if let e=$0["event"]as?NativeSAMPGameplayCommands.Event,case .playerPedAnimations=e.command{c.disconnect()}}
 let policyEpoch=c.gameplayGeneration
 try c.receive(NativeSAMPProtocol.rpc(139,introduction(0.004,playerAnimations:playerAnimations)))
 check(c.gameplayGeneration>policyEpoch && c.gravity==nil && c.localID==nil && afterRetirement==0,"Retired player-animation callback resumed stale InitGame work")
}}
for version in [NativeSAMPProtocol.Version.v037,.dl] {
 let c=NativeSAMPClient(address:"127.0.0.1:1",nickname:"Pose_QA",version:version,installationID:"A")
 let a=NativeSAMPWorldConnection(client:c,vehicleCoordinates:try NativeSAMPVehicleCoordinates(installedOrigins:[411:0.625]),
     skinCatalog:try NativeSAMPSkinCatalog(installedModels:[7:"authored_skin"]))
 let n=NativeMultiplayerClient(server:ServerAddress("http://127.0.0.1:1")!,automaticRecoveryTimer:false,legacy:a)
 var commands=[C](),footTeleports=0
 n.onLegacyEvent={if let e=$0["event"]as?NativeSAMPGameplayCommands.Event{commands.append(e.command)}}
 n.onTeleport={_,_ in footTeleports+=1}
 c.disconnect()
 func rpc(_ id:UInt8,_ fill:(inout NativeSAMPProtocol.Writer)->Void)throws {
  var w=NativeSAMPProtocol.Writer();fill(&w);try c.receive(NativeSAMPProtocol.rpc(id,w))
 }
 try rpc(164){w in
  w.integer(1,size:2);w.integer(411,size:4);w.vector(SIMD3(10,20,30));w.float(0)
  w.integer(1,size:1);w.integer(1,size:1);w.float(1000)
 }
 try rpc(32){w in
  w.integer(17,size:2);w.integer(0,size:1);w.integer(7,size:4)
  if version == .dl{w.integer(0,size:4)}
  w.vector(SIMD3(10,20,31));w.float(0);w.integer(0,size:4)
 }
 var driver=NativeSAMPProtocol.Writer();driver.integer(200,size:1);driver.integer(17,size:2);driver.integer(1,size:2)
 for _ in 0..<3{driver.integer(0,size:2)}
 for _ in 0..<4{driver.bit(false)};for _ in 0..<3{driver.integer(0,size:2)}
 driver.vector(SIMD3(10,20,30));driver.float(0);driver.integer(900,size:2);driver.integer(255,size:1);driver.integer(24,size:1)
 for _ in 0..<4{driver.bit(false)}
 try c.receive(driver.data)
 check(c.vehicles[1]?.hasDriverPose==true,"Remote driver setup failed")
 let root=SIMD3<Float>(50,60,70)
 try rpc(159){$0.integer(1,size:2);$0.vector(root)}
 check(c.vehicles[1]?.position==root && c.players[17]?.position==root,"Script relocation left the driver/vehicle caches behind")
 check(n.vehicles["1"]?.position==SIMD3(50,60,69.375) && n.players["17"]?.position==SIMD3(50,60,69.375),
       "Vehicle relocation used a pedestrian offset or applied the DFF origin twice")
 check(commands.last == .vehiclePosition(1,root) && footTeleports==0,"Vehicle command was lost or teleported the pedestrian owner")
 try rpc(160){$0.integer(1,size:2);$0.float(450)}
 check(c.vehicles[1]?.heading == -.pi/2 && c.vehicles[1]?.pitch==0 && c.vehicles[1]?.roll==0,"Script heading did not wrap degrees and clear bank")
 check(commands.last == .vehicleHeading(1,-.pi/2) && n.players["17"]?.heading == -.pi/2,"Driver/vehicle heading command diverged")
 try rpc(91){$0.integer(0,size:1);$0.vector(SIMD3(0.2,-0.4,0.6))}
 check(commands.last == .vehicleVelocity(angular:false,SIMD3(0.2,-0.4,0.6)) && footTeleports==0,
       "Vehicle motion was dropped, scaled early or retargeted to the pedestrian")
 let count=commands.count
 try rpc(159){$0.integer(1234,size:2);$0.vector(.zero)}
 check(commands.count==count && c.vehicles.count==1,"Unknown vehicle command fabricated an entity or event")
 for(id,bytes)in [(UInt8(159),"01000000803f000000400000c07f"),(160,"01000000c07f"),(159,"00000000803f0000004000004040"),(160,"ffff00000000")] {
  do{try receivePosePacket(c,id,hex(bytes));preconditionFailure("Invalid vehicle pose accepted")}catch{}
  check(commands.count==count && c.vehicles[1]?.position==root,"Malformed transform partly mutated the actual client")
 }
 var retired=false
 a.onVehicles={_ in if !retired{retired=true;c.disconnect()}}
 try rpc(159){$0.integer(1,size:2);$0.vector(SIMD3(90,90,90))}
 check(retired && c.vehicles.isEmpty && commands.last == .reset,"Retired vehicle callback resumed stale transform work")
}
func receivePosePacket(_ client:NativeSAMPClient,_ id:UInt8,_ bytes:Data)throws {
 var w=NativeSAMPProtocol.Writer();w.bytes(bytes);try client.receive(NativeSAMPProtocol.rpc(id,w))
}
let independent=NativeMultiplayerClient(server:ServerAddress("http://127.0.0.1:1")!,automaticRecoveryTimer:false)
check(!independent.serverInputBlocked && !independent.originalInputBlocked,"Legacy authority contaminated selfhost")
print("PASS: \(checks) primary command goldens, truncations, spectator212 and actual NMP generation/input ownership checks")
