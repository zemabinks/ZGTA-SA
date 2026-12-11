// SPDX-License-Identifier: AGPL-3.0-only
// Actual decoder/adapter regressions. Packet fixtures are not a live join.
import Foundation
import simd
var checks=0
func check(_ value:@autoclosure()->Bool,_ message:String){checks+=1;precondition(value(),message)}
func payload(_ fill:(inout NativeSAMPProtocol.Writer)->Void)->NativeSAMPProtocol.Writer{var w=NativeSAMPProtocol.Writer();fill(&w);return w}
func rpc(_ client:NativeSAMPClient,_ id:UInt8,_ fill:(inout NativeSAMPProtocol.Writer)->Void)throws{try client.receive(NativeSAMPProtocol.rpc(id,payload(fill)))}
func introduce(_ client:NativeSAMPClient,manual:Bool)throws {
    try rpc(client,139) { w in
        for _ in 0..<4 { w.bit(false) };w.float(0);w.bit(false);w.float(0)
        w.bit(false);w.bit(false);w.bit(manual)
        w.integer(1,size:4);w.integer(7,size:2);w.bit(false);w.integer(0,size:4)
        w.integer(12,size:1);w.integer(10,size:1);w.float(0.008)
    }
}
func remoteFoot(_ id:UInt16,_ point:SIMD3<Float>,action:UInt32=0,keys:UInt16=0,animation:UInt16?=nil,surfing:Bool=false,supportID:UInt16=17,supportOffset:SIMD3<Float>=SIMD3(0,0,1.5),velocity:SIMD3<Float> = .zero,axes:SIMD2<Int16> = .zero,weapon:UInt32=24)->Data{
    var w=NativeSAMPProtocol.Writer();w.integer(207,size:1);w.integer(UInt32(id),size:2)
    for axis in [axes.x, axes.y] {
        w.bit(axis != 0)
        if axis != 0 { w.integer(UInt32(UInt16(bitPattern: axis)), size: 2) }
    }
    w.integer(UInt32(keys),size:2);w.vector(point)
    for _ in 0..<4{w.bit(false)};for _ in 0..<3{w.integer(0,size:2)}
    w.integer(255,size:1);w.integer(weapon,size:1);w.integer(action,size:1)
    let length = sqrt(velocity.x*velocity.x + velocity.y*velocity.y + velocity.z*velocity.z)
    w.float(length)
    if length > 0.00001 {
        for i in 0..<3 { w.integer(UInt32(((velocity[i]/length+1)*32767.5).rounded()),size:2) }
    }
    w.bit(surfing)
    if surfing { w.integer(UInt32(supportID),size:2);w.vector(supportOffset) }
    w.bit(animation != nil)
    if let animation { w.integer(UInt32(animation),size:2);w.integer(0x1234,size:2) }
    return w.data
}
func remoteCar(_ id: UInt16, _ point: SIMD3<Float>, steering: Int16 = 0, keys: UInt16 = 0,
               siren: Bool = false, velocity: SIMD3<Float> = .zero, rotation: SIMD4<Float> = SIMD4(1,0,0,0)) -> Data {
    var w = NativeSAMPProtocol.Writer()
    w.integer(200,size:1); w.integer(UInt32(id),size:2); w.integer(1,size:2)
    w.integer(UInt32(UInt16(bitPattern:steering)),size:2); w.integer(0,size:2); w.integer(UInt32(keys),size:2)
    for i in 0..<4 { w.bit(rotation[i] < 0) }
    for i in 1..<4 { w.integer(UInt32((abs(rotation[i])*65535).rounded()),size:2) }
    w.vector(point)
    let length = sqrt(velocity.x*velocity.x + velocity.y*velocity.y + velocity.z*velocity.z)
    w.float(length)
    if length > 0.00001 {
        for i in 0..<3 { w.integer(UInt32(((velocity[i]/length+1)*32767.5).rounded()),size:2) }
    }
    w.integer(900,size:2); w.integer(255,size:1); w.integer(28,size:1)
    w.bit(siren); w.bit(false); w.bit(false); w.bit(false)
    return w.data
}
func remotePassenger(seat: UInt8 = 2) -> Data {
    // Tag 211, player 22, vehicle 1, seat/cuffed/drive-by flags, packed
    // weapon and key, separate health and armour, axes/keys, then position.
    Data([211, 22, 0, 1, 0, 0xc0 | seat, 0x9c, 93, 34, 0x80, 0xff, 0, 0, 4, 0,
          0, 0, 0x20, 0x41, 0, 0, 0xa0, 0x41, 0, 0, 0xf0, 0x41])
}
for version in [NativeSAMPProtocol.Version.v037,.dl] {
    let client=NativeSAMPClient(address:"127.0.0.1:1",nickname:"Rail_Lifecycle",version:version,installationID:"A")
    let adapter=NativeSAMPWorldConnection(client:client)
    var rows=[RemoteVehicle]()
    adapter.onVehicles={rows=$0}
    func stream()throws {
        try rpc(client,164) { w in
            w.integer(1,size:2);w.integer(537,size:4);w.vector(SIMD3(1725,-1954,13.55));w.float(90)
            w.integer(1,size:1);w.integer(1,size:1);w.float(1000)
        }
    }
    try rpc(client,32) { w in
        w.integer(17,size:2);w.integer(0,size:1);w.integer(7,size:4)
        if version == .dl {w.integer(0,size:4)}
        w.vector(SIMD3(1725,-1950,14.2));w.float(0);w.integer(0,size:4)
    }
    try stream()
    check(rows.first?.legacyRailSpawn==true && client.vehicles[1]?.hasDriverPose==false,"Initial locomotive stream lost rail admission")
    try rpc(client,147) { $0.integer(1,size:2);$0.float(900) }
    check(rows.first?.legacyRailSpawn==true,"Condition-only train update acquired driver authority")
    do {try client.receive(Data(remoteCar(17,SIMD3(1725,-1954,15)).dropLast()));preconditionFailure("Truncated driver accepted")}
    catch NativeSAMPProtocol.Error.truncated {}
    check(rows.first?.legacyRailSpawn==true && client.vehicles[1]?.hasDriverPose==false,"Truncated driver revoked the initial train placement")
    try client.receive(remoteCar(17,SIMD3(1726,-1954,15)))
    check(rows.first?.legacyRailSpawn==false && client.vehicles[1]?.hasDriverPose==true,"Actual remote driver retained initial train placement")
    try client.receive(remoteFoot(17,SIMD3(1726,-1950,15)))
    check(rows.first?.legacyRailSpawn==false,"Remote driver exit reinterpreted its final parked pose")
    try rpc(client,165) {$0.integer(1,size:2)}
    try stream()
    check(rows.first?.legacyRailSpawn==true && client.vehicles[1]?.hasDriverPose==false,"Restreamed train ID inherited the old driver's pose ownership")
    client.disconnect()
}
do {
    let skins = try NativeSAMPSkinCatalog(installedModels: [7: "verified_a", 105: "verified_b"])
    let fleet = try NativeSAMPVehicleCoordinates(installedOrigins: [411: 0.625])
    check(skins.nativeSkin(forLegacy: 105) == 105 && skins.model(forLegacy: 105) == "verified_b", "The ISO renderer preserves its exact source ID and rig mapping")
    check(skins.nativeSkin(forLegacy: 195) == nil, "A partial installation must not alias another skin")
    let root = SIMD3<Float>(10, 20, 30)
    let body = try fleet.body(root, model: 411, rotation: SIMD4(1, 0, 0, 0))
    check(body == SIMD3(10, 20, 29.375), "Installed DFF origin was not applied exactly once")
    let roundTrip = try fleet.root(body, model: 411, rotation: SIMD4(1, 0, 0, 0))
    check(roundTrip == root, "Outgoing installed body lost its legacy model root")
    let missingOrigin = try? fleet.offset(model: 420, rotation: SIMD4(1, 0, 0, 0))
    check(missingOrigin == nil, "An absent vehicle must not acquire a substitute origin")
    for version in [NativeSAMPProtocol.Version.v037, .dl] {
        let client = NativeSAMPClient(address: "127.0.0.1:1", nickname: "ISO_QA", version: version, installationID: "A")
        let adapter = NativeSAMPWorldConnection(client: client, requiresInstalledResources: true)
        var status = ""
        adapter.onStatus = { status = $0 }
        adapter.connect()
        check(client.state == .stopped && status.contains("verified original ISO"), "An unbound ISO session must not open the UDP socket")
        check(adapter.bindOriginalMetadata(skins: skins, coordinates: fleet), "The closed transport did not accept its verified metadata")
        var remoteBullets: [(UInt16, NativeSAMPCombatSync.Bullet, Bool)] = []
        adapter.onEvent = { event in
            if let packet = event["bullet"] as? NativeSAMPCombatSync.Remote<NativeSAMPCombatSync.Bullet>,
               let foot = event["usesFootMarker"] as? Bool { remoteBullets.append((packet.player,packet.value,foot)) }
        }
        var visible: [RemotePlayer] = []
        var playerSnapshots = 0
        adapter.onPlayers = { visible = $0; playerSnapshots += 1 }
        try rpc(client,32) { w in
            w.integer(17,size:2);w.integer(0,size:1);w.integer(105,size:4)
            if version == .dl { w.integer(0,size:4) }
            w.vector(SIMD3(10,20,31));w.float(0);w.integer(0,size:4)
            w.integer(4, size: 1)
            for index in 0..<11 { w.integer(UInt32(index * 100), size: 2) }
        }
        for surfing in [false,true] {
            for (id, clip) in [(UInt16(1195),"ped/jump_glide/l/1"),(1130,"ped/fall_fall/h/0"),(1132,"ped/fall_glide/l/1")] {
                let position = SIMD3<Float>(10,20,31)
                try client.receive(remoteFoot(17,position,animation:id,surfing:surfing))
                check(visible.first?.airborne == true && visible.first?.legacyAirClip == clip, "Standing at apex despite a stock air animation")
                check(client.players[17]?.footAnimation.flags == 0x1234, "Animation flags lost after optional surfing offset")
                check(NativeSAMPProtocol.AirAnimation(clip:clip)?.rawValue == id, "Return packet used another animation ID")
                let incomplete=remoteFoot(17,position+SIMD3(2,0,0),animation:id,surfing:surfing).dropLast(2)
                do { try client.receive(incomplete);preconditionFailure("Accepted incomplete animation flags") }
                catch NativeSAMPProtocol.Error.truncated {}
                check(client.players[17]?.position == position, "Partial motion packet changed the live pose")
            }
        }
        try client.receive(remoteFoot(17,SIMD3(10,20,31),animation:1189))
        check(visible.first?.airborne == false && visible.first?.legacyAirClip == nil,"Standing packet retained the previous jump")
        for (id,kind) in [(UInt16(1197),"launch"),(1198,"launchR"),(1196,"land"),(1133,"fallLand"),(1129,"collapse")] {
            try client.receive(remoteFoot(17,SIMD3(10,20,31),keys:8,animation:id))
            check(visible.first?.legacyJumpTransition == kind && visible.first?.airborne == false,
                  "Original ground transition was discarded or marked airborne")
            check(visible.first?.legacyMeleeKeys == 8,"Landing lost the separately held sprint key")
            try client.receive(remoteFoot(17,SIMD3(10,20,31),action:2,animation:id))
            check(visible.first?.legacyJumpTransition == nil,"Jetpack inherited an ordinary ground task")
        }
        try client.receive(remoteFoot(17,SIMD3(10,20,31),animation:1189))
        check(visible.first?.legacyJumpTransition == nil,"Ground transition survived a fresh idle packet")
        for (id,kind) in [(UInt16(1052),"rolloutLeft"),(1053,"rolloutRight")] {
            try client.receive(remoteFoot(17,SIMD3(10,20,31),animation:id))
            check(visible.first?.legacyJumpTransition == kind && visible.first?.airborne == false,
                  "Original car rollout was lost on a native observer")
        }
        // Independently observed original launch/air/contact/idle contract.
        // Check the production selection AND encoded bytes, not a local mock.
        var transitionFoot = NativeSAMPProtocol.Foot(position:.zero,heading:0)
        for (wire,id,flags) in [("ped/jump_launch/h/0",UInt16(1197),UInt16(0x8008)),
                               ("ped/jump_launch_r/h/0",1198,0x8008),
                               ("ped/jump_glide/l/1",1195,0x8008),
                               ("ped/fall_land/h/0",1133,0x8064),
                               ("ped/jump_land/h/0",1196,0x8064),
                               ("ped/car_rollout_lhs/h/0",1052,0x80e8),
                               ("ped/car_rollout_rhs/h/0",1053,0x80e8),
                               ("ped/idle_stance/l/1",1189,0x80e8)] {
            transitionFoot.setAutomaticAnimation(wire)
            check(transitionFoot.animation == id && transitionFoot.animationFlags == flags,
                  "Automatic association ID/flags disagree with the original client")
            let bytes=try NativeSAMPProtocol.onFoot(transitionFoot)
            check(Array(bytes.suffix(4)) == [UInt8(truncatingIfNeeded:id),UInt8(id>>8),UInt8(truncatingIfNeeded:flags),UInt8(flags>>8)],
                  "On-foot encoder lost the automatic association flags")
        }
        transitionFoot.setAutomaticAnimation("ped/handsup/l/1")
        check(transitionFoot.animation == 0 && transitionFoot.animationFlags == 0,
              "Unsupported scripted action retained the preceding jump metadata")
        for (i, id) in [1543,1538,1539,1540,1544,1541,1542].enumerated() {
            let index = UInt16(id)
            try client.receive(remoteFoot(17, SIMD3(10,20,31), animation:index))
            check(visible.first?.swimState == i+1 && visible.first?.airborne == false,
                  "Stock swimming association was presented as land movement")
            check(visible.first?.animation.hasPrefix("swim/") == true && visible.first?.aim == nil,
                  "Swimmer retained a standing fallback clip or aim pose")
            check(NativeSAMPProtocol.SwimAnimation(rawValue: i+10)?.association.index == index,
                  "Native swim task sent the wrong stock association")
        }
        try client.receive(remoteFoot(17, SIMD3(10,20,31), animation:1250))
        check(visible.first?.swimState == 1, "PED fallback tread lost its surface pose")
        for special: UInt32 in [1,2] {
            try client.receive(remoteFoot(17, SIMD3(10,20,31), action:special, animation:1539))
            check(visible.first?.swimState == 0, "Stale stroke overrode a special action")
        }
        try client.receive(remoteFoot(17, SIMD3(10,20,31), animation:1539, surfing:true))
        check(visible.first?.swimState == 0, "Vehicle support was presented as swimming")
        try client.receive(remoteFoot(17,SIMD3(10,20,31)))
        check(visible.first?.swimState == 0, "Stroke survived leaving the water")
        check(client.players[17]?.footAnimation.id == 0,"Omitted animation retained a stale ID")
        try client.receive(remoteFoot(17,SIMD3(10,20,31),action:2,animation:1195))
        check(visible.first?.action == 60 && visible.first?.airborne == false, "Equipped stock jetpack was lost or became an ordinary jump")
        try client.receive(remoteFoot(17,SIMD3(10,20,31),action:1))
        check(visible.first?.action == 0 && visible.first?.crouching == true, "Jetpack attachment survived a change to crouch")
        try client.receive(remoteFoot(17,SIMD3(10,20,31)))
        check(visible.first?.action == 0 && visible.first?.crouching == false, "Remote equipment or crouch survived clearing special action")
        try rpc(client,164) { w in
            w.integer(1,size:2); w.integer(411,size:4); w.vector(SIMD3(104,205,306)); w.float(0)
            w.integer(1,size:1); w.integer(1,size:1); w.float(900)
        }
        let roofOffset = SIMD3<Float>(2,-3,1.5)
        for id: UInt16 in [1, 0, 2000, 2001, 3999, 4000, .max] {
            try client.receive(remoteFoot(17,SIMD3(104,205,310),animation:1195,surfing:true,supportID:id,supportOffset:roofOffset,velocity:SIMD3(0.3,0,0)))
            check(visible.first?.supportVehicleID == (id == 1 ? "1" : nil), "Object or absent vehicle surfing became a native car attachment")
            let object = (2000..<4000).contains(id) ? id - 2000 : nil
            check(client.players[17]?.footSupport?.objectID == object, "Object support ID used the wrong pool")
            if let object {
                check(NativeSAMPProtocol.FootSupport.wireObjectID(object) == id, "Object support encoded into a different pool")
            }
            if id == 1 || object != nil {
                check(visible.first?.movementRatio == 0, "A stationary rider started running with the platform")
                check(visible.first?.legacyFootSupport?.id == id && visible.first?.legacyFootSupport?.offset == roofOffset,
                      "Stock world-axis support offset was rotated or discarded")
            } else {
                check(visible.first?.legacyFootSupport == nil, "An invalid support ID survived decoding")
            }
            check(client.players[17]?.footAnimation.id == 1195, "The support tail hid the following animation")
        }
        check(NativeSAMPProtocol.FootSupport.wireObjectID(2000) == nil, "Out-of-pool object support was encoded")
        try client.receive(remoteFoot(17,SIMD3(104,205,310),animation:1195,surfing:true,supportID:1,supportOffset:roofOffset))
        try client.receive(remoteFoot(17,SIMD3(104,205,310),surfing:true,supportID:1,supportOffset:roofOffset,velocity:SIMD3(0.3,0,0),axes:SIMD2(-128,64)))
        check(client.players[17]?.footAxes == SIMD2(-128,64) && (visible.first?.movementRatio ?? 0)>0,
              "Roof movement discarded its signed stick axes")
        let retained = client.players[17]?.footSupport
        do {
            try client.receive(Data(remoteFoot(17,SIMD3(114,215,320),animation:1195,surfing:true,supportID:1,supportOffset:roofOffset+SIMD3(1,1,1)).dropLast(2)))
            preconditionFailure("Incomplete support animation accepted")
        } catch NativeSAMPProtocol.Error.truncated {}
        check(client.players[17]?.footSupport == retained && visible.first?.position == SIMD3(104,205,309),
              "Partial optional tail changed the attachment or live feet")
        check(retained?.root(vehicleRoot: SIMD3(108,210,312)) == SIMD3(110,207,313.5), "Stock support is a world-axis offset")
        try client.receive(remoteFoot(17,SIMD3(104,205,310),action:2,surfing:true,supportID:1))
        check(visible.first?.supportVehicleID == nil, "A flying jetpack stayed stuck to a vehicle")
        try client.receive(remoteFoot(17,SIMD3(104,205,310),surfing:true,supportID:1))
        try rpc(client,165) { $0.integer(1,size:2) }
        check(client.players[17]?.footSupport == nil && visible.first?.supportVehicleID == nil, "A removed vehicle retained its roof passenger")
        try rpc(client,164) { w in
            w.integer(1,size:2); w.integer(411,size:4); w.vector(SIMD3(104,205,306)); w.float(0)
            w.integer(1,size:1); w.integer(1,size:1); w.float(900)
        }
        check(visible.first?.supportVehicleID == nil, "A reused vehicle ID acquired an obsolete roof passenger")
        try client.receive(remoteFoot(17,SIMD3(104,205,310)))
        check(client.players[17]?.footSupport == nil, "A plain foot update retained surfing")
        let panels: UInt32 = 0x03020031, doors: UInt32 = 0x03040201
        let masks = NativeSAMPProtocol.VehicleDamage(panels: panels, doors: doors, lights: 69, tyres: 5)
        check(masks.nativeAppearance == "3124001210211110101", "Stock panel, door, rear lamp or tyre order does not match the native rig")
        check(NativeSAMPProtocol.VehicleDamage(nativeAppearance:masks.nativeAppearance,previous:masks) == masks,
              "An unchanged native appearance changed precise stock damage")
        let preserved = NativeSAMPProtocol.VehicleDamage(panels:0x00002300,doors:0,lights:0,tyres:0)
        let changed = NativeSAMPProtocol.VehicleDamage(nativeAppearance:"3124001210211110101",previous:preserved)!
        check(changed.panels & 0xFF00 == preserved.panels & 0xFF00, "Native damage erased unsupported rear-quarter state")
        check(NativeSAMPProtocol.VehicleDamage(nativeAppearance:"wrong",previous:masks) == nil,
              "Malformed local appearance reached the network damage packet")
        var observedVehicles = [RemoteVehicle]()
        adapter.onVehicles = { observedVehicles = $0 }
        try rpc(client,106) { w in
            w.integer(1,size:2);w.integer(panels,size:4);w.integer(doors,size:4);w.integer(69,size:1);w.integer(5,size:1)
        }
        check(client.vehicles[1]?.damage == masks && observedVehicles.first?.damage == masks.nativeAppearance,
              "A server damage update did not reach the native parked vehicle")
        try client.receive(remoteCar(17,SIMD3(104,205,306)))
        check(visible.first?.vehicleDamage == masks.nativeAppearance, "Driver presentation lost the vehicle's component damage")
        do {
            try rpc(client,106) { w in
                w.integer(1,size:2);w.integer(0,size:4);w.integer(0,size:4);w.integer(0,size:1)
            }
            preconditionFailure("Incomplete tyre status accepted")
        } catch NativeSAMPProtocol.Error.truncated {}
        check(client.vehicles[1]?.damage == masks && visible.first?.vehicleDamage == masks.nativeAppearance,
              "A truncated update partly repaired a live vehicle")
        try rpc(client,106) { w in
            w.integer(1,size:2);w.integer(0,size:4);w.integer(0,size:4);w.integer(0,size:1);w.integer(0,size:1)
        }
        check(observedVehicles.first?.damage == String(repeating:"0",count:19) && visible.first?.vehicleDamage == String(repeating:"0",count:19),
              "Repair did not restore the driver and vehicle appearance")
        try rpc(client,164) { w in
            w.integer(1,size:2);w.integer(411,size:4);w.vector(SIMD3(104,205,306));w.float(0)
            w.integer(1,size:1);w.integer(1,size:1);w.float(900);w.integer(0,size:1)
            w.integer(doors,size:4);w.integer(panels,size:4);w.integer(69,size:1);w.integer(5,size:1);w.integer(0,size:1)
        }
        check(client.vehicles[1]?.damage == masks && observedVehicles.first?.damage == masks.nativeAppearance,
              "A streamed vehicle swapped its door and panel masks")
        try client.receive(remoteFoot(17,SIMD3(104,205,306)))
        let carPoint = SIMD3<Float>(104,205,306)
        let straight = NativeSAMPProtocol.SteeringSample(start: 0, target: 0, changedAt: 0)
        let turning = straight.updating(to: 1, at: 2)
        for hz in [30, 60, 120] {
            var held = turning
            for frame in 1...hz { held = held.updating(to: 1, at: 2 + Double(frame) / Double(hz)) }
            check(held.changedAt == 2 && abs(held.value(at: 2.02) - 0.2) < 0.00001, "Repeated driver packets restarted steering")
            let reverse = held.updating(to: -1, at: 2.02)
            check(abs(reverse.value(at: 2.02) - 0.2) < 0.00001 && abs(reverse.value(at: 2.04) + 0.04) < 0.00001,
                  "Steering reversal snapped or changed with the presentation rate")
        }
        let tilted = try NativeSAMPVehicleCoordinates.rotation(heading: .pi/2, pitch: .pi/6)
        for flags in 0...3 {
            let before = playerSnapshots
            try client.receive(remoteCar(17,carPoint,steering:-64,keys:flags & 1 == 1 ? 2 : 0,
                                         siren:flags & 2 != 0,velocity:SIMD3(0,0,-0.4),rotation:tilted))
            check(playerSnapshots == before + 1, "A single driving packet must publish exactly one occupant snapshot")
            let driver = visible.first
            check(driver?.horn == flags && driver?.legacySteering?.target == -0.5, "Independent driver horn, siren or steering was lost")
            check(abs((driver?.speed ?? 0) + 10) < 0.002, "Vehicle forward speed ignored its pitch or lost the sign")
        }
        try client.receive(remoteCar(17,carPoint,steering:128,velocity:SIMD3(0.25,0,0)))
        check(abs(visible.first?.speed ?? 1) < 0.002 && visible.first?.legacySteering?.target == 1, "A sideways slide became forward motion")
        try client.receive(remoteCar(17,carPoint,steering:-32768,keys:2,siren:true))
        check(visible.first?.legacySteering?.target == -1, "Out-of-range steering reached the rider")
        let driverEpoch=visible.first!.legacyDriverEpoch
        check(driverEpoch>0,"Actual driver sync did not establish a presentation lifetime")
        for held:UInt16 in [256,64,256|4,64|4,0] {
            try client.receive(remoteCar(17,carPoint,keys:held))
            check(visible.first?.legacyVehicleKeys==held && client.players[17]?.driverKeys==held,
                  "Driver side/fire keys were discarded between wire and native presentation")
            check(visible.first?.legacyDriverEpoch==driverEpoch && visible.first?.legacyDriveBy==false,
                  "Repeated driver sync reset aim lifetime or became passenger BulletSync")
        }
        try client.receive(remoteFoot(17,carPoint,keys:2))
        check(visible.first?.horn == 0 && visible.first?.legacySteering?.target == nil, "Driver controls leaked into on-foot presentation")
        check(visible.first?.legacyVehicleKeys==0 && visible.first?.legacyDriverEpoch==0 && client.players[17]?.driverKeys==0,
              "Driver key/epoch ownership leaked into foot mode")
        try client.receive(remoteCar(17,carPoint,keys:256))
        check(visible.first!.legacyDriverEpoch>driverEpoch,"Re-entering the same car retained the previous driver aim lifetime")
        try client.receive(remoteFoot(17,SIMD3(10,20,31)))
        let expectedSkills: [UInt16] = [0,100,200,300,400,500,600,700,800,900,999]
        check(visible.first?.weaponSkills == expectedSkills, "Streamed player lost its server skills on the way to presentation")
        var changedSkills = expectedSkills
        changedSkills[3] = 740
        try rpc(client, 34) { w in w.integer(17,size:2); w.integer(3,size:4); w.integer(740,size:2) }
        check(visible.first?.weaponSkills == changedSkills && client.localWeaponSkills.isEmpty,
              "Remote skill RPC changed a different player or failed to publish the stationary actor")
        // A partially delivered style/skill list must never replace a live actor.
        let validPrefix = payload { w in
            w.integer(17,size:2); w.integer(2,size:1); w.integer(7,size:4)
            if version == .dl { w.integer(0,size:4) }
            w.vector(.zero); w.float(180); w.integer(0,size:4)
        }
        let tail = payload { w in w.integer(4,size:1); for _ in 0..<11 { w.integer(501,size:2) } }
        for bits in [1,7,8,16,48,167,176,183] {
            var partial = validPrefix
            partial.bytes(tail.data, bits: bits)
            do { try client.receive(NativeSAMPProtocol.rpc(32, partial)); preconditionFailure("Partial skill tail accepted") }
            catch NativeSAMPProtocol.Error.invalid {}
            check(visible.first?.weaponSkills == changedSkills && client.players[17]?.skin == 105,
                  "Failed stream-in partially replaced existing actor")
        }
        for action: UInt32 in [1,0,10,1] {
            try client.receive(remoteFoot(17,SIMD3(10,20,31),action:action))
            check(visible.first?.crouching == (action==1) && visible.first?.swimState == 0,
                  "Original SA-MP foot state did not preserve duck, or turned an unrelated server action into swimming")
        }
        check(visible.first?.weaponSkills == changedSkills, "On-foot sync erased a server-owned skill")
        let front = SIMD3<Float>(0.5,0.5,sqrt(0.5))
        let aim = NativeSAMPCombatSync.Aim(cameraMode: 53,front: front,position: SIMD3(10,20,31),
                                           aimZ: -0.3,zoom: 28,weaponState: 2,aspectRatio: 77)
        let aimPacket = try NativeSAMPCombatSync.aim(aim,sender:17)
        try client.receive(aimPacket)
        check(visible.first?.aim == nil, "Camera sync alone left the character aiming")
        try client.receive(remoteFoot(17,SIMD3(10,20,31),keys:128))
        check(abs((visible.first?.aim ?? -10) + 0.3) < 0.0001 && abs((visible.first?.legacyAimYaw ?? 10) + .pi/4) < 0.0001,
              "Remote look pitch was conflated with camera front, or relative yaw was incorrect")
        let shot = NativeSAMPCombatSync.Bullet(hitType:.none,hitID:.max,origin:SIMD3(11,21,31),
                                               position: SIMD3(11,41,25),offset:.zero,weapon:24)
        let fired = try NativeSAMPCombatSync.bullet(shot,sender:17)
        try client.receive(fired)
        check(remoteBullets.count == 1 && remoteBullets[0].0 == 17 && remoteBullets[0].1 == shot && remoteBullets[0].2,
              "The incoming physical shot was not attributed to its streamed sender")
        check(visible.first?.shotCount == 1 && visible.first?.life == 100 && visible.first?.weapon == 24,
              "A presentation-only shot changed another authority or missed the active weapon")
        var other = shot
        other.weapon = 22
        try client.receive(NativeSAMPCombatSync.bullet(other,sender:17))
        check(remoteBullets.count == 2 && !remoteBullets[1].2 && visible.first?.shotCount == 1,
              "A late bullet animated a different held weapon")
        try client.receive(remoteFoot(17,SIMD3(10,20,31),keys:0))
        check(visible.first?.aim == nil && visible.first?.shotCount == 1,
              "Releasing aim left a stale posture or replayed a shot")
        for packet in [aimPacket,fired] {
            do { try client.receive(Data(packet.dropLast())); preconditionFailure("Truncated combat packet accepted") }
            catch NativeSAMPCombatSync.Failure.truncated {}
        }
        try client.receive(NativeSAMPCombatSync.bullet(shot,sender:987))
        try client.receive(NativeSAMPCombatSync.aim(aim,sender:987))
        check(remoteBullets.count == 2 && client.players[987] == nil, "An offstream packet fabricated a remote actor or bullet")
        try rpc(client,163) { $0.integer(17,size:2) }
        try rpc(client, 34) { w in w.integer(17,size:2); w.integer(3,size:4); w.integer(7,size:2) }
        check(client.players[17] == nil && visible.isEmpty, "Offstream skill update recreated a player")
        try client.receive(NativeSAMPProtocol.rpc(32, validPrefix))
        check(visible.first?.weaponSkills == [UInt16](repeating: 999, count: 11),
              "Compact restream inherited the departed actor's skills")
        try rpc(client,163) { $0.integer(17,size:2) }
        let verified = NativeSAMPClient.Player(id: 1, name: "Verified", skin: 105)
        let missing = NativeSAMPClient.Player(id: 2, name: "Missing", skin: 195)
        let composite = NativeSAMPClient.Player(id: 3, name: "Composite", skin: 0)
        let custom = NativeSAMPClient.Player(id: 4, name: "Custom", skin: 105, customSkin: 20001)
        client.onPlayers?([verified, missing, composite, custom])
        check(visible.map(\.id) == ["1"] && visible.first?.code == "s105", "Imported ISO rows must omit absent original and unprepared custom appearances")
        let idleStarted = visible[0].animationStarted
        let secondActor = NativeSAMPClient.Player(id: 5, name: "Other", skin: 7)
        client.onPlayers?([secondActor, verified])
        check(visible.last?.animationStarted == idleStarted, "Another player's update restarted the standing clip")
        var runner = verified
        runner.velocity.x = 2
        let changedAt = ProcessInfo.processInfo.systemUptime
        client.onPlayers?([runner])
        let runStarted = visible[0].animationStarted
        check(visible[0].animation == "run_player/l/1" && runStarted >= changedAt, "Changing gait retained the idle clock")
        runner.position.x += 1
        client.onPlayers?([runner, secondActor])
        check(visible.first?.animationStarted == runStarted, "A position update restarted the running clip")
        runner.skin = 7
        let skinChangedAt = ProcessInfo.processInfo.systemUptime
        client.onPlayers?([runner])
        check(visible[0].animationStarted >= skinChangedAt, "A replacement model inherited the old model's clip phase")
        client.onPlayers?([])
        let streamedAt = ProcessInfo.processInfo.systemUptime
        client.onPlayers?([runner])
        check(visible[0].animationStarted >= streamedAt, "A restreamed player ID inherited the previous actor's phase")
        var dead = runner
        dead.serverReportedDeath = true
        client.onPlayers?([dead])
        let revivedAt = ProcessInfo.processInfo.systemUptime
        client.onPlayers?([runner])
        check(visible[0].animationStarted >= revivedAt, "A respawn inherited the pre-death clip phase")
        client.onGameplayCommand?(.init(generation: client.gameplayGeneration, sequence: 0, command: .reset))
        let newSessionAt = ProcessInfo.processInfo.systemUptime
        client.onPlayers?([runner])
        check(visible[0].animationStarted >= newSessionAt, "A new game session inherited a previous actor's clip phase")
        var ready: Set<Int> = [20002]
        adapter.importedPedestrianAvailable = { ready.contains($0) }
        client.onPlayers?([custom])
        check(visible.isEmpty, "A different uploaded custom model must never substitute for the requested skin")
        ready.insert(20001)
        client.onPlayers?([custom])
        if version == .dl {
            check(visible.count == 1 && visible.first?.skin == 20001 && visible.first?.code == "s20001", "0.3.DL must admit the exact uploaded custom actor")
        } else {
            check(visible.isEmpty, "0.3.7 must never borrow 0.3.DL artwork")
        }
        ready.removeAll()
        client.onPlayers?([custom])
        check(visible.isEmpty, "Resetting session-owned artwork must remove the remote skin")
        if version == .dl {
            try rpc(client, 32) { writer in
                writer.integer(4,size:2); writer.integer(0,size:1); writer.integer(105,size:4)
                writer.integer(20001,size:4); writer.vector(SIMD3(10,20,31))
                writer.float(90); writer.integer(0,size:4)
            }
            check(visible.isEmpty && client.players[4]?.customSkin==20001, "Pending .DL appearance must retain the actual incoming player")
            ready.insert(20001)
            adapter.refreshImportedPedestrians()
            check(visible.first?.id=="4" && visible.first?.skin==20001, "Completed GPU import must redraw a stationary streamed custom peer without another network packet")
            ready.removeAll()
            adapter.refreshImportedPedestrians()
            check(visible.isEmpty, "Resetting the verified GPU catalog must remove a stationary custom peer")
        }
    }
}
for version in [NativeSAMPProtocol.Version.v037,.dl] {
    let peer = NativeSAMPClient(address:"127.0.0.1:1",nickname:"QA_Reject",version:version,installationID:"A")
    let connection = NativeSAMPWorldConnection(client:peer)
    connection.connect()
    try rpc(peer,130) { $0.integer(1,size:1) }
    let generation = peer.gameplayGeneration
    connection.tick(now:ProcessInfo.processInfo.systemUptime+120)
    check(peer.gameplayGeneration == generation && peer.state == .failed && connection.state == .stopped,
          "Explicit server refusal reopened the connection")
    check(peer.terminalJoinFailure?.contains("REJECTED") == true, "Lost the server refusal")
    connection.disconnect()
    check(peer.terminalJoinFailure == nil, "A new session retained an old refusal")
}
for version in [NativeSAMPProtocol.Version.v037,.dl] {
    for manual in [false,true] {
        let client=NativeSAMPClient(address:"127.0.0.1:1",nickname:"Power_QA",version:version,installationID:"A")
        let adapter=NativeSAMPWorldConnection(client:client,skinCatalog:try NativeSAMPSkinCatalog(installedModels:[7:"authored_power"]))
        let multiplayer=NativeMultiplayerClient(server:ServerAddress("http://127.0.0.1:1")!,automaticRecoveryTimer:false,legacy:adapter)
        try introduce(client,manual:manual)
        check(client.manualVehicleEngineAndLights==manual,"InitGame bit72 lost manual engine/lights authority")
        func stream()throws {
            try rpc(client,164) { w in
                w.integer(1,size:2);w.integer(411,size:4);w.vector(SIMD3(10,20,30));w.float(0)
                w.integer(1,size:1);w.integer(1,size:1);w.float(900)
            }
        }
        try stream()
        let defaultPower:Bool?=manual ? false:nil
        check(multiplayer.vehicles["1"]?.legacyEngine==defaultPower && multiplayer.vehicles["1"]?.legacyLights==defaultPower,
              "A fresh vehicle ignored server manual mode or invented an automatic override")
        var actors=[RemotePlayer]()
        multiplayer.onPlayers={actors=$0}
        try rpc(client,32) { w in
            w.integer(21,size:2);w.integer(0,size:1);w.integer(7,size:4)
            if version == .dl {w.integer(0,size:4)}
            w.vector(SIMD3(10,20,30));w.float(0);w.integer(0,size:4)
        }
        try client.receive(remoteCar(21,SIMD3(10,20,30)))
        check(actors.count==1 && actors.first?.vehicleID=="1","Authored driver fixture was not admitted by its explicit skin catalog")
        check(actors.first?.legacyEngine==defaultPower,"Remote driver lost manual engine default")
        for running in [true,false,true] {
            try rpc(client,24) { w in
                w.integer(1,size:2);w.integer(running ? 1:0,size:1)
                for _ in 1..<16 { w.integer(255,size:1) }
            }
            check(multiplayer.vehicles["1"]?.legacyEngine==running,"Server engine update lost at actual multiplayer owner")
            check(actors.first?.legacyEngine==running,"A stationary driver's audio owner did not receive the engine RPC")
            try rpc(client,24) { w in w.integer(1,size:2);for _ in 0..<16 { w.integer(255,size:1) } }
            check(multiplayer.vehicles["1"]?.legacyEngine==running,"Unset engine state overwrote the latest authoritative value")
        }
        try rpc(client,165) { $0.integer(1,size:2) };try stream()
        check(multiplayer.vehicles["1"]?.legacyEngine==defaultPower,"Reused vehicle inherited the old stream's engine state")
        let bad=payload { w in
            for _ in 0..<4 {w.bit(false)};w.float(0);w.bit(false);w.float(0)
            w.bit(false);w.bit(false);w.bit(!manual)
        }
        do {try client.receive(NativeSAMPProtocol.rpc(139,bad));preconditionFailure("Truncated InitGame accepted")}
        catch NativeSAMPProtocol.Error.truncated {}
        check(client.manualVehicleEngineAndLights==manual,"A partial introduction mutated engine authority")
        client.disconnect()
        check(!client.manualVehicleEngineAndLights,"Manual engine authority leaked into another connection")
    }
}
for version in [NativeSAMPProtocol.Version.v037,.dl] {
    let client=NativeSAMPClient(address:"127.0.0.1:1",nickname:"Siren_QA",version:version,installationID:"A")
    let adapter=NativeSAMPWorldConnection(client:client,skinCatalog:try NativeSAMPSkinCatalog(installedModels:[7:"authored_siren"]))
    let multiplayer=NativeMultiplayerClient(server:ServerAddress("http://127.0.0.1:1")!,automaticRecoveryTimer:false,legacy:adapter)
    try introduce(client,manual:false)
    func streamSiren(_ flag:UInt32)throws {
        try rpc(client,164) { w in
            w.integer(1,size:2);w.integer(411,size:4);w.vector(SIMD3(10,20,30));w.float(0)
            w.integer(1,size:1);w.integer(1,size:1);w.float(900);w.integer(0,size:1)
            w.integer(0,size:4);w.integer(0,size:4);w.integer(0,size:1);w.integer(0,size:1);w.integer(flag,size:1)
        }
    }
    try streamSiren(1)
    let streamRevision=client.vehicles[1]!.sirenRevision
    check(client.vehicles[1]?.sirenInstalled == true && multiplayer.vehicles["1"]?.legacySirenInstalled == true,
          "A real stream's added-siren capability was discarded")
    var actors=[RemotePlayer]();multiplayer.onPlayers={actors=$0}
    try rpc(client,32) { w in
        w.integer(21,size:2);w.integer(0,size:1);w.integer(7,size:4)
        if version == .dl {w.integer(0,size:4)}
        w.vector(SIMD3(10,20,30));w.float(0);w.integer(0,size:4)
    }
    try client.receive(remoteCar(21,SIMD3(10,20,30),keys:2,siren:false))
    check(actors.first?.legacySirenInstalled == true && actors.first?.horn == 1,"Added siren capability or held horn was lost at the driver audio owner")
    func sirenCommand(_ flag:UInt32)throws {
        try rpc(client,24) { w in
            w.integer(1,size:2)
            for index in 0..<16 {w.integer(index==7 ? flag:255,size:1)}
        }
    }
    for (offset,active) in [true,false,false,true].enumerated() {
        try sirenCommand(active ? 1:0)
        let revision=streamRevision+UInt64(offset+1)
        check(multiplayer.vehicles["1"]?.legacySiren?.value==active && multiplayer.vehicles["1"]?.legacySiren?.revision==revision,
              "Explicit or repeated siren command did not reach the live control owner")
        check(actors.first?.horn==(active ? 3:1),"Stationary driver's signal audio did not receive the command")
        try sirenCommand(255)
        check(client.vehicles[1]?.sirenRevision==revision && client.vehicles[1]?.parameters.siren==active,
              "Unset state invented a command or cleared the signal")
    }
    try client.receive(remoteCar(21,SIMD3(10,20,30),siren:false))
    check(client.vehicles[1]?.sirenRevision==streamRevision+4 && client.vehicles[1]?.parameters.siren==false && actors.first?.horn==0,
          "Fresh driver sync failed to update signal state or invented a server command")
    do {try sirenCommand(2);preconditionFailure("Invalid siren accepted")}
    catch NativeSAMPProtocol.Error.invalid {}
    check(client.vehicles[1]?.sirenRevision==streamRevision+4,"Malformed siren changed the command epoch")
    do {try streamSiren(2);preconditionFailure("Invalid installed flag accepted")}
    catch NativeSAMPProtocol.Error.invalid {}
    check(client.vehicles[1]?.sirenInstalled==true && client.vehicles[1]?.sirenRevision==streamRevision+4,"Malformed stream replaced a current signal owner")
    try rpc(client,165) { $0.integer(1,size:2) };try streamSiren(0)
    check(multiplayer.vehicles["1"]?.legacySiren?.value==false && multiplayer.vehicles["1"]!.legacySiren!.revision>streamRevision+4 && multiplayer.vehicles["1"]?.legacySirenInstalled==false,
          "Reused vehicle inherited the old siren installation or command")
    client.disconnect()
    check(multiplayer.vehicles.isEmpty,"Disconnected signal remained in the native vehicle owner")
}
for version in [NativeSAMPProtocol.Version.v037,.dl]{
    let client=NativeSAMPClient(address:"127.0.0.1:1",nickname:"Local_QA",version:version,installationID:"A")
    let adapter=NativeSAMPWorldConnection(client:client)
    let multiplayer=NativeMultiplayerClient(server:ServerAddress("http://127.0.0.1:1")!,automaticRecoveryTimer:false,legacy:adapter)
    var vehicleObservations = [(String,Float?,String?)]()
    multiplayer.onVehicleCondition = { vehicleObservations.append(($0,$1,$2)) }
    try rpc(client,164) { w in
        w.integer(1,size:2);w.integer(411,size:4);w.vector(SIMD3(104,205,306));w.float(0)
        w.integer(1,size:1);w.integer(1,size:1);w.float(900)
    }
    check(client.vehicles[1]?.parameters == .init() && multiplayer.vehicles["1"]?.legacyLights == nil,
          "A fresh vehicle invented server parameter overrides")
    let parameterBytes: [UInt32] = [1,1,0,1,1,0,1,0,1,0,1,0,0,1,0,1]
    func params(_ id: UInt32, _ flags: [UInt32]) throws {
        try rpc(client,24) { w in w.integer(id,size:2);for flag in flags { w.integer(flag,size:1) } }
    }
    try params(1,parameterBytes)
    let parameters = client.vehicles[1]!.parameters
    check(parameters.engine == true && parameters.lights == true && parameters.alarm == false && parameters.locked == true,
          "Vehicle parameter primary byte order or signed states changed")
    check(parameters.bonnet == true && parameters.boot == false && parameters.objective == true && parameters.siren == false,
          "Vehicle accessory parameter order changed")
    check(parameters.doors == [true,false,true,false] && parameters.windows == [false,true,false,true],
          "Vehicle door/window order changed")
    check(multiplayer.vehicles["1"]?.legacyLights == true && multiplayer.vehicles["1"]?.legacyLocked == true &&
          multiplayer.vehicles["1"]?.legacyDoors == [true,false,true,false,true,false],
          "The real adapter and multiplayer owner dropped server presentation/lock controls")
    for length in 0..<16 {
        do { try params(1,Array(parameterBytes.prefix(length)));preconditionFailure("Truncated vehicle parameters accepted") }
        catch NativeSAMPProtocol.Error.truncated {}
        check(client.vehicles[1]?.parameters == parameters && multiplayer.vehicles["1"]?.legacyLocked == true,
              "A truncated parameter update partially changed the streamed vehicle")
    }
    for index in 0..<16 {
        var invalid=parameterBytes;invalid[index]=2
        do { try params(1,invalid);preconditionFailure("Invalid vehicle parameter state accepted") }
        catch NativeSAMPProtocol.Error.invalid {}
        check(client.vehicles[1]?.parameters == parameters,"Invalid signed parameter mutated state")
    }
    try params(1999,parameterBytes)
    check(client.vehicles.count == 1,"Unknown vehicle parameter RPC created a stream entity")
    try params(1,Array(repeating:255,count:16))
    check(client.vehicles[1]?.parameters == parameters && multiplayer.vehicles["1"]?.legacyLights == true &&
          multiplayer.vehicles["1"]?.legacyLocked == true,"Unset states overwrote already applied vehicle controls")
    try rpc(client,165) { $0.integer(1,size:2) }
    try rpc(client,164) { w in
        w.integer(1,size:2);w.integer(411,size:4);w.vector(SIMD3(104,205,306));w.float(0)
        w.integer(1,size:1);w.integer(1,size:1);w.float(900)
    }
    check(client.vehicles[1]?.parameters == .init() && multiplayer.vehicles["1"]?.legacyLocked == nil,
          "A reused vehicle stream inherited stale manual controls")
    try rpc(client,106) { w in
        w.integer(1,size:2);w.integer(0x03020031,size:4);w.integer(0x03040201,size:4);w.integer(69,size:1);w.integer(5,size:1)
    }
    check(vehicleObservations.last?.0 == "1" && vehicleObservations.last?.1 == nil && vehicleObservations.last?.2 == "3124001210211110101",
          "The normal multiplayer owner lost server component damage")
    try rpc(client,147) { $0.integer(1,size:2);$0.float(250.5) }
    check(vehicleObservations.last?.0 == "1" && vehicleObservations.last?.1 == 250.5 && vehicleObservations.last?.2 == nil,
          "The normal multiplayer owner lost a partial vehicle health update")
    var actors=[[RemotePlayer]](),presence=[Int](),events=[[String:Any]](),teleports=[SIMD3<Float>]()
    multiplayer.onPlayers={actors.append($0)};multiplayer.onPresence={count,_ in presence.append(count)}
    multiplayer.onLegacyEvent={events.append($0)}
    multiplayer.onTeleport={point,_ in teleports.append(point)}
    var compatibilityVitals=[(Int?,Int?)]()
    client.onVitals={compatibilityVitals.append(($0,$1))}
    try rpc(client,14){$0.float(1000.5)};try rpc(client,66){$0.float(1000.25)}
    check(client.preciseHealth==1000.5 && client.preciseArmour==1000.25 && multiplayer.legacyHealth==1000.5 && multiplayer.legacyArmour==1000.25,"Actual RPC14/66 lost high fractional values")
    check(multiplayer.health==1001 && multiplayer.armour==1001 && compatibilityVitals.last?.1==1000,"HUDceil or existing integer callback changed")
    for id in [UInt8(14),66]{for value in [Float.nan,.infinity,-.infinity,-1,1_000_001]{
        do{try rpc(client,id){$0.integer(value.bitPattern,size:4)};preconditionFailure("Invalid precise vital RPC accepted")}
        catch NativeSAMPProtocol.Error.invalid{}
        check(client.preciseHealth==1000.5 && client.preciseArmour==1000.25 && multiplayer.legacyHealth==1000.5 && multiplayer.legacyArmour==1000.25,"Rejected precise vital RPC mutated state")
    }}
    func join(_ id:UInt16,_ name:String)throws{try rpc(client,137){$0.integer(UInt32(id),size:2);$0.integer(0,size:4);$0.integer(0,size:1);$0.text8(Data(name.utf8))}}
    func stream(_ id:UInt16,base:Int=287,custom:Int=20001)throws{
        try rpc(client,32){w in w.integer(UInt32(id),size:2);w.integer(0,size:1);w.integer(UInt32(base),size:4)
            if version == .dl{w.integer(UInt32(bitPattern:Int32(custom)),size:4)}
            w.vector(SIMD3(100,200,300));w.float(90);w.integer(0,size:4)}
    }
    func skin(_ id:UInt16,base:Int=287,custom:Int)throws{
        try rpc(client,153){w in w.integer(UInt32(id),size:version == .dl ? 2:4);w.integer(UInt32(base),size:4)
            if version == .dl{w.integer(UInt32(bitPattern:Int32(custom)),size:4)}}
    }
    try join(21,"Persistent_Name")
    check(client.roster[21]=="Persistent_Name" && client.players.isEmpty,"137 created a phantom origin actor")
    check(actors.isEmpty,"Roster-only update published a renderer actor callback")
    try client.receive(remoteFoot(21,SIMD3(1,2,3)));try client.receive(remoteCar(21,SIMD3(4,5,6)))
    check(client.players.isEmpty,"Sync before32 created an actor")
    try stream(21)
    check(client.players[21]?.name=="Persistent_Name" && client.players[21]?.position==SIMD3(100,200,300),"Stream32 failed to reuse persistent roster")
    check(client.players[21]?.customSkin==(version == .dl ? 20001:nil),"Stream32 custom skin lost/introduced in wrong version")
    if version == .dl{
        check(actors.last?.first?.skin==20001,"Valid custom skin silently became a stock fallback")
        check(actors.last?.first?.position==SIMD3(100,200,299),"Remote onfoot root was not converted to native feet")
    }
    try client.receive(remoteFoot(21,SIMD3(101,202,303)))
    let impact = SIMD3<Float>(102,202,304)
    let barrel = SIMD3<Float>(96,201,303)
    func bullet(_ kind: Int, _ id: UInt16?) throws -> NativeSAMPCombatSync.Bullet {
        guard let result = adapter.ordinaryBullet(weapon: 22, origin: barrel, hit: impact, kind: kind, owner: id) else {
            preconditionFailure("A streamed ordinary contact lost its shot")
        }
        return try NativeSAMPCombatSync.clientBullet(NativeSAMPCombatSync.bullet(result))
    }
    let footImpact = try bullet(1,21)
    check(footImpact.hitType == .player && footImpact.hitID == 21 && footImpact.offset == SIMD3(1,0,1),
          "Use the streamed pedestrian root for a standing-player impact")
    let sceneryImpact = try bullet(4,nil), clearRay = try bullet(0,nil)
    check(sceneryImpact.hitType == .none && sceneryImpact.offset == impact && clearRay.offset == .zero,
          "Static scenery and a shot into the air have different callback coordinates")
    check(client.players[21]?.position==SIMD3(101,202,303) && client.players[21]?.name=="Persistent_Name","Real decoded foot sync lost actor/identity")
    check(client.players[21]?.customSkin==(version == .dl ? 20001:nil),"Onfoot sync discarded custom skin")
    try rpc(client,164){w in w.integer(1,size:2);w.integer(411,size:4);w.vector(SIMD3(104,205,306));w.float(0);w.integer(1,size:1);w.integer(1,size:1);w.float(900)}
    check(multiplayer.orderedVehicles.first?.position==SIMD3(104,205,306),"Vehicle body received a pedestrian height correction")
    try client.receive(remoteCar(21,SIMD3(104,205,306)))
    check(client.players[21]?.vehicle==1 && client.players[21]?.weapon==28,"Real decoded car sync lost driver/weapon")
    for (kind, id) in [(2, UInt16(21)), (3, 1)] {
        let hull = try bullet(kind,id)
        check(hull.hitType == .vehicle && hull.hitID == 1 && hull.offset == impact - SIMD3(104,205,306),
              "Driver hull and parked hull must resolve the server's vehicle ID and origin")
    }
    let missingDriverRoot=try bullet(1,21)
    check(missingDriverRoot.hitType == .none,"Missing original driver root became a guessed vehicle/player claim")
    let driverRoot=SIMD3<Float>(103.6,205.2,306.1)
    adapter.remoteDriverRoot={id in id==21 ? driverRoot:nil}
    let driverBody=try bullet(1,21)
    check(driverBody.hitType == .player && driverBody.hitID==21 && driverBody.offset==impact-driverRoot,
          "Original driver body contact was converted to chassis damage or the car-origin offset")
    adapter.remoteDriverRoot={_ in SIMD3(.nan,0,0)}
    let invalidDriverRoot=try bullet(1,21)
    check(invalidDriverRoot.hitType == .none,"Nonfinite original driver root authorized a claim")
    adapter.remoteDriverRoot={id in id==21 ? driverRoot:nil}
    let departed = try bullet(3,55), wrongOwner = try bullet(2,1)
    check(departed.hitType == .none && wrongOwner.hitType == .none, "A missing hull must not become a player impact")
    check(client.players[21]?.customSkin==(version == .dl ? 20001:nil),"InCar sync discarded custom skin")
    if version == .dl{check(actors.last?.first?.position==SIMD3(104,205,306),"Remote driver body received pedestrian correction")}

    func passengerRow() -> RemotePlayer? { actors.last?.first { $0.id == "22" } }
    func vehicle(_ at: SIMD3<Float>) throws {
        try rpc(client,164) { w in
            w.integer(1,size:2);w.integer(411,size:4);w.vector(at);w.float(0)
            w.integer(1,size:1);w.integer(1,size:1);w.float(900)
        }
    }
    try join(22,"Passenger_QA")
    try client.receive(remotePassenger())
    check(client.players[22] == nil && passengerRow() == nil, "Passenger sync spawned an offstream player")
    try stream(22,base:0,custom:20002)
    try client.receive(remotePassenger())
    let passengerSkin = version == .dl ? 20002 : 0
    let seatedImpact = try bullet(1,22)
    check(seatedImpact.hitType == .player && seatedImpact.hitID == 22 && seatedImpact.offset == impact - SIMD3(10,20,30),
          "Passenger body contact must use its synchronized CPed root and retain player identity")
    check(passengerRow()?.code == "s\(passengerSkin)" && passengerRow()?.vehicleID == nil,
          "Passenger rendered as a second driver")
    check(passengerRow()?.ridingVehicleID == "1" && passengerRow()?.ridingSeat == 2,
          "Packed flags changed the passenger seat identity")
    check(passengerRow()?.life == 93 && passengerRow()?.armour == 34 && passengerRow()?.weapon == 28,
          "Passenger health, armour or weapon fields were decoded incorrectly")
    check(client.players[22]?.passengerDriveBy==true && client.players[22]?.passengerCuffed==true &&
          client.players[22]?.passengerKeys==4 && client.players[22]?.passengerAxes==SIMD2(-128,0),"Passenger combat controls were discarded")
    check(passengerRow()?.legacyDriveBy==true && passengerRow()?.legacyCuffed==true && passengerRow()?.legacyVehicleKeys==4,"Passenger combat flags did not reach presentation")
    let seatedAim=NativeSAMPCombatSync.Aim(cameraMode:55,front:SIMD3(1,0,0),position:SIMD3(10,20,31),aimZ:0.25,zoom:28,weaponState:2,aspectRatio:77)
    try client.receive(NativeSAMPCombatSync.aim(seatedAim,sender:22))
    check(passengerRow()?.legacyCameraFront==seatedAim.front && passengerRow()?.aim==0.25,"Passenger camera sync did not reach the seated presentation")
    check(passengerRow()?.legacyCameraMode==55 && passengerRow()?.legacyVehicleWeaponReady==true,"Passenger camera/weapon state was discarded")
    var uncuffed=remotePassenger();uncuffed[5]&=0x7f
    try client.receive(uncuffed)
    let passengerEpoch=client.players[22]!.passengerEpoch
    let beforeShots=client.players[22]!.shotCount
    let driveShot=NativeSAMPCombatSync.Bullet(hitType:.none,hitID:65535,origin:SIMD3(11,20,31),position:SIMD3(20,20,31),offset:.zero,weapon:28)
    try client.receive(NativeSAMPCombatSync.bullet(driveShot,sender:22))
    check(client.players[22]?.shotCount==beforeShots+1,"Accepted passenger bullet did not reach its presentation counter")
    check(events.last(where:{$0["t"]as?String=="sampBullet"})?["usesFootMarker"]as?Bool==false,
          "Passenger bullet was queued for an on-foot animator instead of immediate vehicle effects")
    var emptyAim=seatedAim;emptyAim.weaponState=0
    try client.receive(NativeSAMPCombatSync.aim(emptyAim,sender:22))
    check(passengerRow()?.legacyVehicleWeaponReady==false,"Unchanged camera direction hid the empty-magazine update")
    check(passengerRow()?.position == SIMD3(104,205,306) && client.players[22]?.position == SIMD3(10,20,30),
          "Passenger did not use the shared vehicle origin")
    try client.receive(remoteCar(21,SIMD3(110,205,306)))
    check(passengerRow()?.position == SIMD3(110,205,306), "Driver movement did not carry the passenger")
    do {
        try client.receive(remotePassenger(seat: 0))
        preconditionFailure("Seat zero accepted as passenger sync")
    } catch NativeSAMPProtocol.Error.invalid {}
    do {
        try client.receive(Data(remotePassenger().dropLast()))
        preconditionFailure("Truncated passenger sync accepted")
    } catch NativeSAMPProtocol.Error.truncated {}
    check(passengerRow()?.ridingSeat == 2, "Invalid packet mutated a valid seat")
    try rpc(client,165) { $0.integer(1,size:2) }
    check(passengerRow() == nil, "Vehicle removal retained passenger appearance")
    try client.receive(remotePassenger())
    try vehicle(SIMD3(200,201,202))
    check(passengerRow() == nil, "Reused vehicle ID revived an old passenger sync")
    try client.receive(remotePassenger(seat: 1))
    check(passengerRow()?.ridingSeat == 1 && passengerRow()?.position == SIMD3(200,201,202),
          "Fresh passenger sync did not attach to the replacement vehicle")
    check(passengerRow()?.legacyCameraFront==nil,"A replacement vehicle retained the previous passenger camera")
    check((client.players[22]?.passengerEpoch ?? 0)>passengerEpoch,"Reused vehicle/seat retained its old passenger animation epoch")
    try client.receive(remoteFoot(22,SIMD3(201,202,203)))
    check(passengerRow()?.ridingVehicleID == nil && passengerRow()?.position == SIMD3(201,202,202),
          "Foot sync did not clear the seat and restore pedestrian coordinates")
    check(passengerRow()?.legacyDriveBy==false && passengerRow()?.legacyCuffed==false && passengerRow()?.legacyCameraFront==nil,"Leaving the seat retained drive-by controls")
    try client.receive(remotePassenger())
    try client.receive(remoteFoot(21,SIMD3(200,200,200)))
    try client.receive(remoteCar(22,SIMD3(203,204,205)))
    check(passengerRow()?.ridingVehicleID == nil && passengerRow()?.vehicleID == "1",
          "Driver sync retained the earlier passenger attachment")
    try rpc(client,165) { $0.integer(1,size:2) }
    check(client.players[22]?.vehicle == nil && passengerRow() == nil,
          "Vehicle stream-out kept a stale driver assignment")
    try client.receive(remoteCar(22,SIMD3(205,206,207)))
    try vehicle(SIMD3(300,301,302))
    check(client.players[22]?.vehicle == nil && passengerRow() == nil,
          "An out-of-stream driver packet claimed a replacement vehicle")
    try client.receive(remoteCar(22,SIMD3(302,303,304)))
    check(passengerRow()?.vehicleID == "1" && passengerRow()?.position == SIMD3(302,303,304),
          "Fresh driver sync did not take ownership of the replacement vehicle")
    try stream(22,base:0,custom:20002)
    check(passengerRow()?.vehicleID == nil && passengerRow()?.ridingVehicleID == nil &&
          passengerRow()?.position == SIMD3(100,200,299) && passengerRow()?.weapon == 0,
          "A new player spawn reused the preceding driver's pose or weapon")
    try client.receive(remoteCar(22,SIMD3(302,303,304)))
    do {
        try rpc(client,166) { $0.integer(22,size:1) }
        preconditionFailure("Truncated remote death was accepted")
    } catch NativeSAMPProtocol.Error.truncated {}
    check(passengerRow()?.life == 100, "Malformed death modified a streamed player")
    try rpc(client,166) { $0.integer(22,size:2) }
    check(passengerRow()?.life == 0 && passengerRow()?.vehicleID == nil &&
          passengerRow()?.velocity == .zero, "Authoritative death retained a live driver")
    try client.receive(remoteCar(22,SIMD3(501,502,503)))
    try client.receive(remoteFoot(22,SIMD3(10,20,30)))
    try client.receive(remotePassenger())
    check(passengerRow()?.life == 0 && client.vehicles[1]?.position == SIMD3(302,303,304),
          "Late movement revived the dead actor or moved the vehicle")
    try rpc(client,163) { $0.integer(22,size:2) }
    try rpc(client,166) { $0.integer(22,size:2) }
    check(passengerRow() == nil && client.roster[22] != nil, "An offstream death created an actor")
    try stream(22,base:0,custom:20002)
    try client.receive(remoteFoot(22,SIMD3(201,202,203)))
    check(passengerRow()?.life == 100 && passengerRow()?.position == SIMD3(201,202,202),
          "Remote respawn retained the death state")
    try client.receive(remotePassenger())
    try client.receive(remoteCar(21,SIMD3(310,311,312)))
    try rpc(client,166) { $0.integer(22,size:2) }
    check(passengerRow()?.life == 0 && passengerRow()?.ridingVehicleID == nil &&
          passengerRow()?.position == SIMD3(310,311,311),
          "Passenger death used stale coordinates or retained its vehicle seat")
    try rpc(client,138) { $0.integer(22,size:2) }
    try client.receive(remotePassenger())
    check(client.players[22] == nil && passengerRow() == nil, "Disconnected passenger was revived")

    let countBefore=presence.count
    try rpc(client,163){$0.integer(21,size:2)}
    check(client.players.isEmpty && client.roster[21]=="Persistent_Name","163 removed persistent metadata or retained streamed actor")
    check(presence.count==countBefore,"Stream-out overwrote full-server presence")
    try client.receive(remoteFoot(21,SIMD3(7,8,9)));try client.receive(remoteCar(21,SIMD3(7,8,9)))
    check(client.players.isEmpty,"Offstream delayed sync resurrected an actor")
    try stream(21,base:285,custom:20002)
    check(client.players[21]?.name=="Persistent_Name","Stream-in lost cached name")
    check(client.players[21]?.customSkin==(version == .dl ? 20002:nil),"Stream-in lost new custom skin")
    try skin(21,custom:0);check(client.players[21]?.customSkin==nil && client.players[21]?.skin==287,"Zero custom ID did not preserve stock skin")
    try skin(21,custom:30000);check(client.players[21]?.customSkin==(version == .dl ? 30000:nil),"Remote153 custom boundary lost")
    try join(21,"Renamed_Player");check(client.players[21]?.name=="Renamed_Player","137 update did not rename streamed entity")
    try rpc(client,138){$0.integer(21,size:2)}
    check(client.players.isEmpty && client.roster[21]==nil,"138 retained disconnected metadata/entity")
    try client.receive(remoteFoot(21,SIMD3(1,1,1)));check(client.players.isEmpty,"Disconnected sync created placeholder actor")
    // Minimal complete InitGame establishes real local identity once; no
    // transport is open, so this fixture cannot fabricate a live join.
    try rpc(client,139){w in
        for _ in 0..<4{w.bit(false)};w.float(0);w.bit(false);w.float(0)
        for _ in 0..<3{w.bit(false)};w.integer(1,size:4);w.integer(7,size:2);w.bit(false);w.integer(0,size:4)
        w.integer(12,size:1);w.integer(10,size:1);w.float(0.008)
    }
    check(client.roster==[7:"Local_QA"] && presence.last==1,"Local identity missing/duplicated")
    let defaults = [UInt16](repeating: 999, count: 11)
    func localSkills() -> [[UInt16]] {
        events.filter { $0["t"] as? String == "weaponSkills" }.compactMap { $0["levels"] as? [UInt16] }
    }
    check(localSkills() == [defaults] && client.localWeaponSkills == defaults, "InitGame omitted initial local skills")
    let skillPacket = payload { w in w.integer(7,size:2); w.integer(6,size:4); w.integer(201,size:2) }
    try client.receive(NativeSAMPProtocol.rpc(34, skillPacket))
    var expected = defaults
    expected[6] = 201
    check(localSkills().last == expected && client.localWeaponSkills == expected, "Local skill RPC did not reach gameplay")
    try client.receive(NativeSAMPProtocol.rpc(34, skillPacket))
    check(localSkills().count == 2, "Duplicate skill update republished the same local state")
    for bits in [0,1,16,32,48,63,65] {
        var malformed = NativeSAMPProtocol.Writer()
        malformed.bytes(skillPacket.data, bits: min(bits,64))
        if bits == 65 { malformed.bit(true) }
        do { try client.receive(NativeSAMPProtocol.rpc(34, malformed)); preconditionFailure("Incorrectly sized skill RPC accepted") }
        catch NativeSAMPProtocol.Error.invalid {}
        check(client.localWeaponSkills == expected && localSkills().count == 2, "Malformed RPC changed local state")
    }
    for (player, index) in [(UInt32(65535), UInt32(6)), (7, 11), (7, UInt32.max)] {
        do { try rpc(client, 34) { w in w.integer(player,size:2); w.integer(index,size:4); w.integer(12,size:2) }; preconditionFailure("Invalid skill identity accepted") }
        catch NativeSAMPProtocol.Error.invalid {}
    }
    check(client.players.isEmpty && client.localWeaponSkills == expected, "Bad skill index or player escaped admission")
    let beforeSpawnPosition=teleports.count
    try rpc(client,19){$0.float(180)}
    check(teleports.count==beforeSpawnPosition && events.last?["t"]as?String=="facing",
          "A heading before the first spawn fabricated a local position")
    try rpc(client,12){$0.vector(SIMD3(10,20,30))}
    check(teleports.last==SIMD3(10,20,29),"Server SetPlayerPos root was not converted once")
    let priorPlacements=teleports.count
    try rpc(client,19){$0.float(90)}
    check(teleports.count==priorPlacements && events.last?["point"]==nil,"SetPlayerFacingAngle fabricated a teleport")
    check(events.last?["t"]as?String=="facing" && abs((events.last?["heading"]as?Float ?? 0) + .pi/2)<0.00001,
          "SetPlayerFacingAngle dropped or reversed the west-facing angle")
    for custom in [0,-1,20000,20001,30000,30001]{
        try skin(7,custom:custom)
        let expected=version == .dl && (20001...30000).contains(custom) ? custom:287
        check(events.last? ["t"]as?String=="skin" && events.last?["id"]as?Int==expected,"Local153 effective skin range/fallback failed")
    }
    for custom in [0,20003]{
        try rpc(client,68){w in w.integer(0,size:1);w.integer(287,size:4)
            if version == .dl{w.integer(UInt32(custom),size:4)}
            w.integer(0,size:1);w.vector(SIMD3(1,2,3));w.float(0)}
        let expected=version == .dl && custom>0 ? custom:287
        check(events.last?["t"]as?String=="spawnInfo" && events.last?["skin"]as?Int==expected,"Next-spawn effective custom skin lost")
        check(events.last?["selection"]as?Bool==true && events.last?["point"]==nil,"Spawn metadata became an actor placement")
        client.onSpawn?(.init(team:0,skin:287,customSkin:version == .dl ? Int32(custom):nil,position:SIMD3(1,2,3),heading:0))
        check(events.contains{$0["t"]as?String=="spawn" && $0["skin"]as?Int==expected},"Spawn callback effective custom skin lost")
        check(teleports.last==SIMD3(1,2,2),"Spawn root conversion was lost or doubled")
    }
    try join(22,"Offstream_Join")
    check(presence.last==2 && client.players.isEmpty,"137-only roster included an origin actor or missed full presence")
    client.disconnect()
    check(client.roster.isEmpty && client.players.isEmpty,"Transport reset retained roster/entities")
    check(client.localWeaponSkills.isEmpty && localSkills().last == [], "Transport reset retained local skill state")
}
// RPC89 and the stream tail retain style separately from inventory/skills.
for version in [NativeSAMPProtocol.Version.v037,.dl] {
    let client=NativeSAMPClient(address:"127.0.0.1:1",nickname:"Style_Lifecycle",version:version,installationID:"A")
    let adapter=NativeSAMPWorldConnection(client:client,skinCatalog:try NativeSAMPSkinCatalog(installedModels:[7:"authored_ped"]))
    var events=[[String:Any]](),people=[RemotePlayer]()
    adapter.onEvent={events.append($0)};adapter.onPlayers={people=$0}
    client.setState(.accepted) // isolated decoder fixture, no live handshake claim
    try rpc(client,89){$0.integer(7,size:2);$0.integer(6,size:1)}
    try introduce(client,manual:false)
    check(client.localFightingStyle==6 && events.contains{$0["t"]as?String=="fightingStyle" && $0["style"]as?UInt8==6},"Pre-InitGame local style was lost")
    for style:UInt32 in [4,5,6,7,15,16] {
        try rpc(client,89){$0.integer(7,size:2);$0.integer(style,size:1)}
        check(client.localFightingStyle==UInt8(style),"RPC89 lost valid local style")
    }
    let before=events.count
    try rpc(client,89){$0.integer(7,size:2);$0.integer(16,size:1)}
    check(events.count==before,"Duplicate local style generated an event")
    let valid=payload{$0.integer(7,size:2);$0.integer(5,size:1)}
    for bits in Array(0..<24)+[25,32] {
        var malformed=NativeSAMPProtocol.Writer();malformed.bytes(valid.data,bits:min(bits,24));if bits>24{malformed.integer(0,size:1)}
        do {try client.receive(NativeSAMPProtocol.rpc(89,malformed));preconditionFailure("Malformed style RPC accepted")}catch NativeSAMPProtocol.Error.invalid {}
        check(client.localFightingStyle==16 && events.count==before,"Malformed style mutated accepted state")
    }
    for style:UInt32 in [0,3,8,14,17,255] {
        do {try rpc(client,89){$0.integer(7,size:2);$0.integer(style,size:1)};preconditionFailure("Unknown style accepted")}catch NativeSAMPProtocol.Error.invalid {}
    }
    try rpc(client,32){w in
        w.integer(17,size:2);w.integer(0,size:1);w.integer(7,size:4)
        if version == .dl{w.integer(0,size:4)}
        w.vector(.zero);w.float(0);w.integer(0,size:4);w.integer(5,size:1)
        for _ in 0..<11{w.integer(999,size:2)}
    }
    check(people.first?.legacyFightingStyle==5,"Original stream style did not reach render snapshot")
    try rpc(client,89){$0.integer(17,size:2);$0.integer(15,size:1)}
    check(people.first?.legacyFightingStyle==15 && client.localFightingStyle==16,"Remote style changed local player")
    try client.receive(remoteFoot(17,.zero,keys:144))
    check(people.first?.legacyMeleeKeys==144 && people.first?.legacyFightingStyle==15,"Aim+secondary keys or style were lost")
    try client.receive(remoteFoot(17,.zero,velocity:SIMD3(0,7,0),axes:SIMD2(0,-128)))
    check(people.first?.legacyFootMovementRequested==true,"Stock movement axes did not reach the foot owner")
    try client.receive(remoteFoot(17,.zero,velocity:SIMD3(0,7,0)))
    check(people.first?.legacyFootMovementRequested==false && (people.first?.movementRatio ?? 0)>0,
          "Neutral input was inferred from stopping velocity")
    for action:UInt32 in [1,2] {
        try client.receive(remoteFoot(17,.zero,action:action,velocity:SIMD3(0,7,0)))
        check(people.first?.legacyFootMovementRequested==nil,"Special task retained the ordinary foot input owner")
    }
    try client.receive(remoteFoot(17,.zero,animation:NativeSAMPProtocol.AirAnimation.jump.rawValue,velocity:SIMD3(0,7,0)))
    check(people.first?.legacyFootMovementRequested==nil,"Airborne peer fabricated a grounded sprint release")
    try client.receive(remoteFoot(17,.zero,keys:144))
    var streamAim = NativeSAMPCombatSync.Aim(cameraMode: 53, front: SIMD3(0,1,0), position: .zero,
                                             aimZ: 0.1, zoom: 28, weaponState: 2, aspectRatio: 77)
    for weapon: UInt32 in [37, 41, 42] {
        try client.receive(remoteFoot(17, .zero, keys: 4, weapon: weapon))
        check(people.first?.legacyStream?.firing == false, "Borrowed aim data from another weapon")
        try client.receive(NativeSAMPCombatSync.aim(streamAim, sender: 17))
        check(people.first?.legacyStream?.firing == true && people.first?.shotCount == 0,
              "Held stream needed a bullet packet or changed the shot count")
        try client.receive(remoteFoot(17, .zero, keys: 128, weapon: weapon))
        check(people.first?.legacyStream?.firing == false, "Releasing fire while aiming left the stream running")
        try client.receive(remoteFoot(17, .zero, action: 1, keys: 4, weapon: weapon))
        check(people.first?.legacyStream?.firing == (weapon == 41), "Incorrect crouched stream")
        try client.receive(remoteFoot(17, .zero, keys: 4, weapon: weapon))
        for magazine: UInt8 in [3, 0, 1, 2] {
            streamAim.weaponState = magazine
            try client.receive(NativeSAMPCombatSync.aim(streamAim, sender: 17))
            check(people.first?.legacyStream?.firing == (magazine == 1 || magazine == 2),
                  "Empty or reloading peer emitted particles")
        }
    }
    try rpc(client,163){$0.integer(17,size:2)}
    try rpc(client,89){$0.integer(17,size:2);$0.integer(6,size:1)}
    check(people.isEmpty && client.players[17]==nil,"Style update recreated a streamed-out actor")
    client.disconnect()
    check(client.localFightingStyle==4 && events.last(where:{$0["t"]as?String=="fightingStyle"})?["style"]as?UInt8==4,"Disconnect retained local style")
}
for z:Float in [-100,0,9.8203125,1006.171875,1051.53125]{
    let feet=SIMD3<Float>(12,34,z),root=NativeSAMPPedCoordinates.root(feet)
    check(root.z==z+1 && NativeSAMPPedCoordinates.feet(root)==feet,"Ped coordinate boundary failed exact roundtrip")
}
//209 is a physical vehicle pose, not a new driver/passenger announcement.
do {
    let golden=Data([209,17,0,1,0,0,0,0,128,63,0,0,0,0,0,0,0,0,0,0,0,0,0,0,128,63,0,0,0,0,
                     0,0,202,66,0,0,74,195,0,128,151,67,205,204,204,61,205,204,76,190,154,153,153,62,
                     0,0,0,0,10,215,35,60,0,0,0,0,0,128,59,68])
    let (sender,original)=try NativeSAMPProtocol.remoteUnoccupied(golden)
    check(sender==17 && original.id==1 && original.seat==0 && original.position==SIMD3(101,-202,303),"209 golden layout/model origin changed")
    check(original.velocity==SIMD3(0.1,-0.2,0.3) && original.angularVelocity==SIMD3(0,0.01,0) && original.health==750,"209 vectors/health lost")
    let outgoing=try NativeSAMPProtocol.unoccupied(original)
    check(outgoing.count==68 && outgoing==Data([209])+golden.dropFirst(3),"209 client packet added a player ID or compressed a vector")
    for count in [0,1,69,71] {
        let short=count>golden.count ? golden+Data([0]):Data(golden.prefix(count))
        check((try?NativeSAMPProtocol.remoteUnoccupied(short))==nil,"209 accepted wrong extent")
    }
    for offset in stride(from:6,through:66,by:4) {
        var invalid=golden;invalid.replaceSubrange(offset..<offset+4,with:[0,0,192,127])
        check((try?NativeSAMPProtocol.remoteUnoccupied(invalid))==nil,"209 accepted nonfinite component at\(offset)")
    }
    var invalid=original;invalid.right=SIMD3(2,0,0)
    check((try?NativeSAMPProtocol.unoccupied(invalid))==nil,"209 admitted nonunit right")
    invalid=original;invalid.forward=invalid.right
    check((try?NativeSAMPProtocol.unoccupied(invalid))==nil,"209 admitted parallel basis")
    invalid=original;invalid.angularVelocity.z=1.01
    check((try?NativeSAMPProtocol.unoccupied(invalid))==nil,"209 exceeded server turn-velocity bounds")
    for heading:Float in [-2.4,0,1.3] {
        for pitch:Float in [-Float.pi/2,-0.4,0.5,Float.pi/2] {
            for roll:Float in [-0.8,0,0.9] {
                let expected=try NativeSAMPVehicleCoordinates.rotation(heading:heading,pitch:pitch,roll:roll)
                let native=simd_quatd(angle:-Double(heading),axis:SIMD3(0,1,0))*simd_quatd(angle:Double(pitch),axis:SIMD3(1,0,0))*simd_quatd(angle:-Double(roll),axis:SIMD3(0,0,1))
                let exact=try NativeSAMPVehicleCoordinates.rotation(native:native)
                check(exact==expected,"Exact native quaternion changed the established coordinate boundary")
                let physical=simd_quatf(ix:-expected.y,iy:-expected.z,iz:-expected.w,r:expected.x)
                var frame=original;frame.right=physical.act(SIMD3(1,0,0));frame.forward=physical.act(SIMD3(0,1,0))
                check(frame.valid,"Canonical vehicle basis failed209 bounds")
                let angles=frame.angles,actual=try NativeSAMPVehicleCoordinates.rotation(heading:angles.heading,pitch:angles.pitch,roll:angles.roll)
                check(abs(simd_dot(expected,actual))>0.99999,"209 right/forward basis changed physical rotation")
            }
        }
    }
    func packet(_ frame:NativeSAMPProtocol.Unoccupied,sender:UInt16=17)throws->Data {
        let raw=try NativeSAMPProtocol.unoccupied(frame)
        return Data([209,UInt8(truncatingIfNeeded:sender),UInt8(truncatingIfNeeded:sender>>8)])+raw.dropFirst()
    }
    for version in [NativeSAMPProtocol.Version.v037,.dl] {
        let client=NativeSAMPClient(address:"127.0.0.1:1",nickname:"Unoccupied_QA",version:version,installationID:"A")
        let adapter=NativeSAMPWorldConnection(client:client,requiresInstalledResources:true)
        var rows=[RemoteVehicle]();adapter.onVehicles={rows=$0}
        let fleet=try NativeSAMPVehicleCoordinates(installedOrigins:[411:0.625])
        let skins=try NativeSAMPSkinCatalog(installedModels:[7:"authored_test_identity"])
        check(adapter.bindOriginalMetadata(skins:skins,coordinates:fleet),"209 metadata binding failed")
        func stream()throws {
            try rpc(client,164){w in w.integer(1,size:2);w.integer(411,size:4);w.vector(.zero);w.float(0);w.integer(1,size:1);w.integer(2,size:1);w.float(1000)}
        }
        try stream()
        try rpc(client,32){w in w.integer(17,size:2);w.integer(0,size:1);w.integer(7,size:4)
            if version == .dl{w.integer(0,size:4)}
            w.vector(SIMD3(10,20,30));w.float(0);w.integer(0,size:4)}
        let peerBefore=client.players[17]!
        try client.receive(golden)
        check(client.vehicles[1]?.position==original.position && client.vehicles[1]?.unoccupiedMotion?.velocity==original.velocity,"Actual receiver dropped209")
        check(rows.first?.position==SIMD3(101,-202,302.375) && rows.first?.health==750,"209 bypassed normal installed-origin/world adapter")
        check(rows.first?.legacyUnoccupiedMotion?.velocity==original.velocity*50 && rows.first?.legacyUnoccupiedMotion?.spin==original.angularVelocity*50,"209 adapter lost per-second momentum")
        check(client.players[17]?.occupancy==peerBefore.occupancy && client.players[17]?.position==peerBefore.position && client.players[17]?.health==peerBefore.health,"209 invented a driver or moved its syncer")
        var next=original;next.position+=SIMD3(8,4,2)
        try client.receive(packet(next,sender:900))
        check(client.vehicles[1]?.position==original.position,"Unknown209 sender mutated a vehicle")
        try rpc(client,137){w in w.integer(18,size:2);w.integer(0,size:4);w.integer(0,size:1);w.text8(Data("DistantSyncer".utf8))}
        try client.receive(packet(next,sender:18))
        check(client.vehicles[1]?.position==next.position && client.players[18]==nil,"Known out-of-ped-stream syncer lost vehicle movement")
        try client.receive(golden)
        var partial=try packet(next);partial.removeLast()
        do{try client.receive(partial);preconditionFailure("Truncated209 accepted")}catch NativeSAMPProtocol.Error.truncated{}
        check(client.vehicles[1]?.position==original.position,"Partial209 changed committed pose")
        try client.receive(remoteCar(17,SIMD3(30,40,50)))
        check(client.vehicles[1]?.unoccupiedMotion==nil,"Driver handoff kept209 motion")
        try client.receive(packet(next))
        check(client.vehicles[1]?.position==SIMD3(30,40,50),"Late209 stole an occupied driver pose")
        try client.receive(remoteFoot(17,SIMD3(30,40,51)))
        try client.receive(packet(next))
        check(client.vehicles[1]?.position==next.position && client.players[17]?.vehicle==nil,"Released vehicle never accepted209 again")
        try rpc(client,166){$0.integer(17,size:2)}
        var afterDeath=next;afterDeath.position.x+=1
        try client.receive(packet(afterDeath))
        check(client.vehicles[1]?.position==afterDeath.position && client.players[17]?.serverReportedDeath==true,"Vehicle motion depended on a living syncer or resurrected its actor")
        try rpc(client,165){$0.integer(1,size:2)}
        try client.receive(golden)
        check(client.vehicles[1]==nil && rows.isEmpty,"209 resurrected a streamed-out vehicle")
        try stream()
        check(client.vehicles[1]?.unoccupiedMotion==nil && client.vehicles[1]?.position == .zero,"Vehicle ID reuse retained209 state")
        client.disconnect()
    }
}
do {
    let car=NativeSAMPClient.Vehicle(id:1,model:411,position:.zero,heading:0,health:1000,colors:[1,2])
    var peer=NativeSAMPClient.Player(id:17,name:"NearbySyncer");peer.position=SIMD3(10,0,0)
    var peers: [UInt16:NativeSAMPClient.Player]=[17:peer]
    func seat(_ root:SIMD3<Float>,_ role:NativeSAMPClient.VehicleOccupancy,_ vehicle:NativeSAMPClient.Vehicle=car)->UInt8? {
        NativeSAMPClient.unoccupiedSeat(local:.init(root:root,occupancy:role),localID:7,vehicle:vehicle,players:peers.values)
    }
    check(seat(SIMD3(2,0,0),.onFoot)==0,"Closest outside client lost eligibility")
    peers[17]?.position=SIMD3(1,0,0)
    check(seat(SIMD3(2,0,0),.onFoot)==nil,"Farther outside client took syncer authority")
    peers[17]?.serverReportedDeath=true
    check(seat(SIMD3(2,0,0),.onFoot)==nil,"Distance election ignored a known dead comparable")
    peers[17]?.position=SIMD3(2,0,0)
    check(seat(SIMD3(2,0,0),.onFoot)==0,"Equal distance contradicted strict server comparison")
    check(seat(SIMD3(100,0,0),.seated(vehicle:1,seat:2))==2,"Passenger did not bypass outside distance selection")
    check(seat(.zero,.seated(vehicle:2,seat:1))==nil,"Passenger emitted outside sync for another car")
    check(seat(.zero,.driving(vehicle:1))==nil,"Current driver was eligible for unoccupied sync")
    check(seat(.zero,.driving(vehicle:2))==0,"Driver could not sync a separate nearby unoccupied hull")
    check(seat(.zero,.awaitingPosition)==nil,"Unplaced local actor acquired authority")
    peers[17]?.occupancy = .driving(vehicle:1)
    check(seat(.zero,.onFoot)==nil,"Remote driver lost authority to an outside syncer")
    peers[17]?.occupancy = .onFoot
    let train=NativeSAMPClient.Vehicle(id:2,model:537,position:.zero,heading:0,health:1000,colors:[1,2])
    check(seat(.zero,.onFoot,train)==nil,"Train acquired ordinary unoccupied sync")
    check(seat(SIMD3(.infinity,0,0),.onFoot)==nil,"Invalid local distance acquired authority")
}
print("PASS: \(checks) actual client/adapter roster, stream lifecycle, passenger sync and DL custom-skin regressions")
