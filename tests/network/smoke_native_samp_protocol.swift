import Foundation
var checks=0
func check(_ value:Bool,_ message:String){checks+=1;if !value{fatalError(message)}}
let rows=try JSONSerialization.jsonObject(with:Data(contentsOf:URL(fileURLWithPath:CommandLine.arguments[1])))as![[String:Any]]
for row in rows {
 let id=UInt8(row["id"]as!Int),data=Data(base64Encoded:row["payload"]as!String)!,bits=row["bits"]as!Int,expected=Data(base64Encoded:row["packet"]as!String)!
 var w=NativeSAMPProtocol.Writer();w.bytes(data,bits:bits)
 check(NativeSAMPProtocol.rpc(id,w)==expected,"Actual Go RPC encoding")
 let parsed=try NativeSAMPProtocol.rpc(expected);check(parsed.id==id && parsed.bits==bits,"RPC header")
 var original=try NativeSAMPProtocol.Reader(data,bits:bits),native=try NativeSAMPProtocol.Reader(parsed.data,bits:bits)
 for _ in 0..<bits {check(try original.bit()==native.bit(),"RPC payload bit")}
 if expected.count>1 {check((try?NativeSAMPProtocol.rpc(expected.dropLast()))==nil || bits==0,"RPC truncation rejected")}
}
let key=NativeSAMPProtocol.auth(Data("6C407EC29DE59E2".utf8));check(String(decoding:key.dropFirst(2),as:UTF8.self)=="D9412F235647BAA582089C6F66817F8B8811C057","Published challenge transform")
let gpci=try NativeSAMPProtocol.installationID(source:Data("ABCDEFGHIJKLMNOPQRST".utf8));check(!gpci.isEmpty && gpci.count<=64,"Installation identifier")
for h in stride(from:-3.1,through:3.1,by:0.31){for p in [-1.58,-1.0,-0.3,0.0,0.5,1.58]{for r in [-2.8,-0.8,0.0,1.4,3.0]{
 let q=Reference.rotation(heading:h,pitch:p,roll:r),reference=Reference.euler(q),gta=SIMD4<Float>(Float(q.real),-Float(q.imag.x),Float(q.imag.z),-Float(q.imag.y)),actual=NativeSAMPProtocol.nativeAngles(gta)
 func angle(_ a:Double,_ b:Double)->Double{atan2(sin(a-b),cos(a-b))}
 check(abs(angle(Double(actual.heading),-reference.heading))<0.0001,"Full vehicle heading")
 check(abs(Double(actual.pitch)-reference.pitch)<0.0001,"Full vehicle pitch")
 check(abs(angle(Double(actual.roll),-reference.roll))<0.0001,"Full vehicle roll")
}}}
var foot=NativeSAMPProtocol.Foot(position:SIMD3(12,34,56),heading:1.25);foot.velocity=SIMD3(0.1,-0.2,0.3);foot.weapon=24;foot.keys=40
var equipped = foot
equipped.action = 2
let equippedCases: [(String?, Bool, [UInt8])] = [
    ("ped/jetpack_idle/l/1", true, [0xa8, 0x04, 0xe8, 0x80]),
    ("ped/run_player/l/1", true, [0xcf, 0x04, 0xe8, 0x80]),
    (nil, true, [0, 0, 0, 0]),
    ("ped/jetpack_idle/l/1", true, [0xa8, 0x04, 0x04, 0x80]),
    ("ped/jetpack_idle/l/1", false, [0xa8, 0x04, 0x04, 0x80]),
    ("ped/run_player/l/1", false, [0xcf, 0x04, 0x04, 0x80]),
    ("ped/walk_player/l/1", false, [0, 0, 0, 0])
]
var recovery = NativeSAMPProtocol.Foot(position: .zero, heading: 0)
recovery.setAutomaticAnimation("ped/getup_front/h/0")
check(recovery.animation == 1156 && recovery.animationFlags == 33000, "Stock prone get-up wire association or blend changed")
check(NativeSAMPProtocol.GroundAnimation(rawValue: 1156)?.transition == "getUpFront", "Received prone get-up did not reach the native recovery task")
for (clip, grounded, expected) in equippedCases {
    equipped.setAutomaticAnimation(clip, groundedJetpack: grounded, previousEquipped: equipped.lastEquippedAnimation)
    let wire = try NativeSAMPProtocol.onFoot(equipped)
    check(Array(wire.suffix(4)) == expected, "Equipped association on the wire")
}
equipped.action = 0
equipped.setAutomaticAnimation("ped/jetpack_idle/l/1", groundedJetpack: true)
check(equipped.animation == 0 && equipped.animationFlags == 0, "Equipment pose leaked into ordinary movement")
check(equipped.lastEquippedAnimation == nil, "Removing the pack retained the previous blend")
equipped.action = 2
equipped.setAutomaticAnimation("ped/jetpack_idle/l/1", groundedJetpack: true)
check(equipped.animationFlags == 0x80e8, "Equipping again must start the fresh idle blend")
equipped.setAutomaticAnimation("ped/jetpack_idle/l/1", groundedJetpack: false, previousEquipped: equipped.lastEquippedAnimation)
check(equipped.animationFlags == 0x8004, "A direct lift must change the blend even without a ground run")
equipped.health = 0
equipped.setAutomaticAnimation("ped/jetpack_idle/l/1", groundedJetpack: false, previousEquipped: equipped.lastEquippedAnimation)
check(equipped.animation == 0 && equipped.lastEquippedAnimation == nil, "Death retained an equipped association")
let packet=try NativeSAMPProtocol.onFoot(foot);check(packet.count==69,"Onfoot wire length")
var input=try NativeSAMPProtocol.Reader(packet);check(try input.integer(1)==207,"Onfoot packet ID");_=try input.integer(2);_=try input.integer(2);check(try input.integer(2)==40,"Real held keys");check(try input.vector()==foot.position,"Unchanged GTA coordinates")
check(NativeSAMPAddress("samp://127.0.0.1:7777")?.display=="127.0.0.1:7777","Endpoint parsing")
for heading: Float in [-2.4, -0.5, 0, 1.8] {
    for pitch: Float in [-1.4, -0.2, 0, 0.35, 1.25] {
        var swimmer = foot
        swimmer.heading = heading
        swimmer.pitch = pitch
        let data = try NativeSAMPProtocol.onFoot(swimmer)
        var packed = try NativeSAMPProtocol.Reader(Data(data[19..<35]))
        let rotation = try SIMD4<Float>(packed.float(), packed.float(), packed.float(), packed.float())
        let received = NativeSAMPProtocol.nativeAngles(rotation)
        check(abs(received.heading-heading)<0.0001 && abs(received.pitch-pitch)<0.0001 && abs(received.roll)<0.0001,
              "On-foot quaternion lost the swimmer's facing or body pitch")
    }
}
var invalidPitch = foot
invalidPitch.pitch = .nan
check((try? NativeSAMPProtocol.onFoot(invalidPitch)) == nil, "Nonfinite swim pitch reached the wire")
for invalid in ["https://server:7777","samp://user:password@server:7777","server:0","server:65536","server/path","[::1]:7777","server:7777?secret=x"]{check(NativeSAMPAddress(invalid)==nil,"Reject unsupported endpoint")}
let passenger=try NativeSAMPProtocol.passenger(vehicleID:1,seat:2,position:SIMD3(10,20,30),health:93,armour:34,
    weapon:28,driveBy:true,cuffed:true,keys:132,lr:-128,ud:128,specialKeys:2)
let passengerGolden=Data([211,1,0,0xc2,0x9c,93,34,0x80,0xff,0x80,0,0x84,0,
    0,0,0x20,0x41,0,0,0xa0,0x41,0,0,0xf0,0x41])
check(passenger==passengerGolden,"Passenger weapon, drive-by, cuffed, additional key and signed axes packing")
var broadcast=Data([211,22,0]);broadcast.append(passenger.dropFirst())
let seated=try NativeSAMPProtocol.remotePassenger(broadcast)
check(seated.playerID==22 && seated.seat==2 && seated.weapon==28 && seated.driveBy && seated.cuffed,"Remote passenger identity/flags")
check(seated.axes==SIMD2(-128,128) && seated.keys==132 && seated.specialKeys==2 && seated.position==SIMD3(10,20,30),"Remote passenger controls")
for invalid in [
    {try NativeSAMPProtocol.passenger(vehicleID:1,seat:0,position:.zero,health:100,armour:0)},
    {try NativeSAMPProtocol.passenger(vehicleID:1,seat:1,position:.zero,health:100,armour:0,weapon:47)},
    {try NativeSAMPProtocol.passenger(vehicleID:1,seat:1,position:.zero,health:100,armour:0,lr:129)},
    {try NativeSAMPProtocol.passenger(vehicleID:1,seat:1,position:.zero,health:100,armour:0,specialKeys:4)}
] {check((try?invalid())==nil,"Invalid passenger controls were accepted")}
check((try?NativeSAMPProtocol.remotePassenger(Data(broadcast.dropLast())))==nil,"Truncated passenger accepted")
check((try?NativeSAMPProtocol.remotePassenger(broadcast+Data([0])))==nil,"Oversized passenger accepted")
print("PASS native legacy codecs: \(rows.count) actual Go RPC cases, \(checks) checks, passenger combat fields, full tilted poses and published auth")
