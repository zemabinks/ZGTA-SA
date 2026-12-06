// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import simd

struct TrailerTestFailure: Error, CustomStringConvertible { let description: String }
let address = CommandLine.arguments[1]
let coordinates = try NativeSAMPVehicleCoordinates(metadata: Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[3])))
let installation = try NativeSAMPProtocol.installationID(source: Data("0123456789ABCDEFGHIJ".utf8))
func exercise(_ version: NativeSAMPProtocol.Version, towTruck: Bool) throws -> [String: Any] {
    let profile = version == .dl ? "dl" : "037"
    let cabModel = towTruck ? 525 : 403
    let loadModel = towTruck ? 411 : 435
    let driverName = (towTruck ? "TowHook_" : "TowDriver_") + profile
    let driver = NativeSAMPClient(address: address, nickname: driverName, version: version, installationID: installation)
    let observer = NativeSAMPClient(address: address, nickname: "TowViewer_" + profile, version: version, installationID: installation)
    let skins = try NativeSAMPSkinCatalog(installedModels: [7: "male01"])
    let input = NativeSAMPWorldConnection(client: driver, vehicleCoordinates: coordinates, skinCatalog: skins)
    let view = NativeSAMPWorldConnection(client: observer, vehicleCoordinates: coordinates, skinCatalog: skins)
    let objects = NativeSAMPObjects.Store()
    func platform() -> NativeSAMPObjects.Instance? {
        try? objects.sampledInstances(at: ProcessInfo.processInfo.systemUptime).first { $0.model == 1655 }
    }
    view.supportedObjectRoot = { id in
        guard let object = platform(), object.id == id else { return nil }
        return object.position
    }
    var rows = [RemoteVehicle](), phase = "stream both original models"
    var players = [RemotePlayer](), roofPlayers = [RemotePlayer]()
    input.onPlayers = { roofPlayers = $0 }
    view.onPlayers = { players = $0 }
    var errors = [String]()
    driver.onStatus = { errors.append($0) }; observer.onStatus = { errors.append($0) }
    driver.onClass = { _ in driver.requestSpawn() }; observer.onClass = { _ in observer.requestSpawn() }
    var observedLinks = [NativeCouplingLink]()
    view.onEvent = { event in
        if let links = event["links"] as? [NativeCouplingLink] { observedLinks = links }
        if event["t"] as? String == "rpc", let id = event["id"] as? Int, let byte = UInt8(exactly: id),
           let data = event["data"] as? Data, let bits = event["bits"] as? Int,
           let object = try? NativeSAMPObjects.decode(.init(id: byte, data: data, bits: bits)) {
            try? objects.apply(object, at: ProcessInfo.processInfo.systemUptime)
        }
    }
    view.onVehicles = { rows = $0 }
    driver.connect(automaticPolling: false); observer.connect(automaticPolling: false)
    defer { driver.disconnect(); observer.disconnect(); withExtendedLifetime(view) {} }
    let foot = NativeSAMPProtocol.Foot(position: SIMD3(1510,-1720,13.5), heading: 0)
    var tick = -Double.infinity, driving = false
    var submit: () -> Void = {}
    var submitObserver: () -> Void = { _ = observer.sendFoot(foot) }
    func until(_ predicate: () -> Bool) throws {
        let end = ProcessInfo.processInfo.systemUptime + 16
        while !predicate() && ProcessInfo.processInfo.systemUptime < end {
            driver.poll(); observer.poll()
            let now = ProcessInfo.processInfo.systemUptime
            if now-tick > 0.07 {
                if !driving { _ = driver.sendFoot(foot) }
                submitObserver(); submit(); tick = now
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.004))
        }
        guard predicate() else { throw TrailerTestFailure(description: "\(profile) \(phase) \(errors.suffix(4)); driver \(driver.vehicles), observer \(observer.vehicles)") }
    }
    try until { driver.state == .spawned && observer.state == .spawned && rows.contains { $0.code.hasPrefix("\(loadModel).") } && driver.vehicles.values.contains { $0.model == loadModel } }
    guard let cab = driver.vehicles.values.first(where: { $0.model == cabModel }), let trailer = driver.vehicles.values.first(where: { $0.model == loadModel }) else {
        throw TrailerTestFailure(description:"Missing original vehicle")
    }
    driving = true
    let rotation = try NativeSAMPVehicleCoordinates.rotation(heading: 0.42, pitch: -0.12, roll: 0.08)
    var root = trailer.position + SIMD3<Float>(3,-1,0.4)
    let cabBody = try coordinates.body(cab.position, model: cabModel, rotation: SIMD4(1,0,0,0))
    func position() { _ = input.send(["t":"me","driving":true,"vehicle":String(cab.id),"x":cabBody.x,"y":cabBody.y,"z":cabBody.z,"health":1000,"life":100,"rotation":[1,0,0,0]]) }
    guard driver.enterVehicle(cab.id) else { throw TrailerTestFailure(description:"Driver entry failed") }
    submit = position
    phase = "remote driver"; try until { driver.localID.flatMap { observer.players[$0]?.vehicle } == cab.id }
    func remoteDriver() -> RemotePlayer? { players.first { $0.name == driverName && $0.vehicleID == String(cab.id) } }
    phase = "server locks vehicle and opens original components"
    driver.sendChat("/params")
    try until {
        guard let parameters=driver.vehicles[cab.id]?.parameters,
              let other=observer.vehicles[cab.id]?.parameters,
              let row=rows.first(where: { $0.id == String(cab.id) }) else { return false }
        return parameters==other && parameters.engine==true && parameters.lights==true && parameters.locked==true &&
            parameters.bonnet==true && parameters.boot==true && parameters.doors == [true,false,true,false] &&
            parameters.windows == [true,false,true,false] && row.legacyLights==true && row.legacyLocked==true &&
            row.legacyDoors == [true,true,true,false,true,false]
    }
    guard !driver.enterVehicle(cab.id), !observer.enterVehicle(cab.id,passenger:true) else {
        throw TrailerTestFailure(description:"A player-initiated entry ignored the streamed server lock")
    }
    phase = "server unlocks and closes vehicle components"
    driver.sendChat("/paramsreset")
    try until {
        guard let parameters=observer.vehicles[cab.id]?.parameters,
              let row=rows.first(where: { $0.id == String(cab.id) }) else { return false }
        return driver.vehicles[cab.id]?.parameters==parameters && parameters.lights==false && parameters.locked==false &&
            parameters.nativeDoors == Array(repeating:false,count:6) && row.legacyLocked==false && row.legacyLights==false
    }
    guard observer.enterVehicle(cab.id,passenger:true) else { throw TrailerTestFailure(description:"An unlocked server vehicle retained its old lock") }
    phase = "signed reverse speed, steering and horn on observed driver"
    submit = {
        _ = input.send(["t":"me","driving":true,"vehicle":String(cab.id),
                        "x":cabBody.x,"y":cabBody.y,"z":cabBody.z,"rotation":[1,0,0,0],
                        "vx":0,"vy":-4,"vz":0,"health":1000,"life":100,"keys":2,"lr":-64])
    }
    try until {
        guard let row = remoteDriver() else { return false }
        return abs(row.speed + 4) < 0.01 && row.legacySteering?.target == -0.5 && row.horn == 1
    }
    phase = "release of driver input on observed driver"
    submit = position
    try until { remoteDriver().map { $0.speed == 0 && $0.legacySteering?.target == 0 && $0.horn == 0 } ?? false }
    let damagedAppearance = "3124001210211110101"
    if towTruck {
        guard rows.first(where: { $0.id == String(trailer.id) })?.damage == damagedAppearance else {
            throw TrailerTestFailure(description: "Initial vehicle damage was discarded or decoded in the wrong order")
        }
    }
    phase = "server damages panels, doors, lights and tyres"
    driver.sendChat("/damage")
    try until { remoteDriver()?.vehicleDamage == damagedAppearance && rows.first(where: { $0.id == String(cab.id) })?.damage == damagedAppearance }
    phase = "server restores vehicle components"
    driver.sendChat("/repair")
    try until { remoteDriver()?.vehicleDamage == String(repeating:"0",count:19) && rows.first(where: { $0.id == String(cab.id) })?.damage == String(repeating:"0",count:19) }
    phase = "driver reports native component damage"
    submit = {
        _ = input.send(["t":"me","driving":true,"vehicle":String(cab.id),
                        "x":cabBody.x,"y":cabBody.y,"z":cabBody.z,"rotation":[1,0,0,0],
                        "health":1000,"life":100,"damage":damagedAppearance])
    }
    try until { remoteDriver()?.vehicleDamage == damagedAppearance }
    phase = "driver reports native component restoration"
    submit = {
        _ = input.send(["t":"me","driving":true,"vehicle":String(cab.id),
                        "x":cabBody.x,"y":cabBody.y,"z":cabBody.z,"rotation":[1,0,0,0],
                        "health":1000,"life":100,"damage":String(repeating:"0",count:19)])
    }
    try until { remoteDriver()?.vehicleDamage == String(repeating:"0",count:19) }
    submit = position
    driver.sendChat("/attach")
    phase = "scripted attachment"; try until { driver.vehicles[cab.id]?.trailerID == trailer.id }
    var body = try coordinates.body(root, model: loadModel, rotation: rotation)
    submit = {
        position()
        _ = input.sendTrailerBody(.init(id:trailer.id,position:body,rotation:rotation,velocity:SIMD3(0.03,0,0),angularVelocity:SIMD3(0,0,0.01)),cab:cab.id)
    }
    func observed() -> Bool {
        guard let row=rows.first(where: { $0.id == String(trailer.id) }) else { return false }
        let link = NativeCouplingLink(parent:String(cab.id), trailer:String(trailer.id), kind:towTruck ? "tow":"trailer")
        return observedLinks.contains(link) && row.externallyTowed && simd_distance(row.position,body)<0.01 && abs(row.heading-0.42)<0.002 && abs(row.pitch+0.12)<0.002 && abs(row.roll-0.08)<0.002
    }
    phase = "remote trailer body and full rotation"; try until(observed)
    guard let own = driver.vehicles[trailer.id], simd_distance(own.position, root) < 0.001 else {
        throw TrailerTestFailure(description: "Driver retained a stale trailer model origin")
    }
    driver.sendChat("/detach")
    phase = "scripted release"; try until { driver.vehicles[cab.id]?.trailerID == nil && observer.vehicles[cab.id]?.trailerID == nil }
    guard driver.changeDriverTrailer(cab:cab.id,trailer:trailer.id) else {throw TrailerTestFailure(description:"Driver could not reacquire hitch")}
    root.x += 8
    body = try coordinates.body(root,model:loadModel,rotation:rotation)
    phase = "driver acquired and moved trailer"; try until(observed)
    guard driver.changeDriverTrailer(cab:cab.id,trailer:nil) else {throw TrailerTestFailure(description:"Driver could not release hitch")}
    phase = "driver released"; try until { observer.vehicles[cab.id]?.trailerID == nil && rows.first(where: { $0.id==String(trailer.id) })?.externallyTowed == false }
    guard driver.changeDriverTrailer(cab:cab.id,trailer:trailer.id) else { throw TrailerTestFailure(description:"Cannot reattach before driver leaves") }
    phase = "observer sees controlled trailer before driver exit"; try until(observed)
    submit = {}; driving = false
    phase = "departed driver releases remote trailer control"
    try until {
        guard let id = driver.localID, observer.players[id]?.occupancy == .onFoot else { return false }
        return rows.first(where: { $0.id == String(trailer.id) })?.externallyTowed == false
    }
    var result: [String: Any] = ["observedServerVehicleParameters":true,"lockedEntryRejected":true,"observedServerDamageRepair":true,"observedDriverDamageRepair":true,"observedReverseAndInputRelease":true,"driverExitReleasedControl":true,"profile":profile,"cab":cab.model,"trailer":trailer.model,"observedMetres":8,"scriptedAttachDetach":true,"driverAttachDetach":true]
    if !towTruck {
        phase = "vehicle roof attachment"
        guard driver.enterVehicle(cab.id) else { throw TrailerTestFailure(description: "Roof test cab unavailable") }
        driving = true
        let roofOffset = SIMD3<Float>(0.3,-0.4,1.7)
        var vehicleRoot = cab.position
        let cabRotation = try NativeSAMPVehicleCoordinates.rotation(heading: 1.2, pitch: 0.3, roll: -0.2)
        submit = {
            let at = try! coordinates.body(vehicleRoot, model: cab.model, rotation: cabRotation)
            _ = input.send(["t":"me","driving":true,"vehicle":String(cab.id),
                            "x":at.x,"y":at.y,"z":at.z,"rotation":[cabRotation.x,cabRotation.y,cabRotation.z,cabRotation.w],
                            "health":1000,"life":100])
        }
        try until { driver.localID.flatMap { observer.players[$0]?.vehicle } == cab.id }
        submitObserver = {
            let at = NativeSAMPPedCoordinates.feet(vehicleRoot + roofOffset)
            _ = view.send(["t":"me","x":at.x,"y":at.y,"z":at.z,"health":100,"vx":12,
                           "on":["v":String(cab.id),"x":0,"y":0,"z":0]])
        }
        func roofRider() -> RemotePlayer? { roofPlayers.first { $0.name == "TowViewer_" + profile } }
        func attached() -> Bool {
            guard let rider = roofRider(), rider.supportVehicleID == String(cab.id),
                  let offset = rider.legacyFootSupport?.offset else { return false }
            return rider.movementRatio == 0 && simd_distance(offset,roofOffset)<0.001 && simd_distance(rider.position,NativeSAMPPedCoordinates.feet(vehicleRoot+roofOffset))<0.001
        }
        try until(attached)
        phase = "moving roof and unrotated stock offset"
        vehicleRoot += SIMD3(8,3,1)
        try until(attached)
        phase = "roof jump releases support"
        submitObserver = {
            let at = NativeSAMPPedCoordinates.feet(vehicleRoot+roofOffset)+SIMD3(0,0,2)
            _ = view.send(["t":"me","x":at.x,"y":at.y,"z":at.z,"health":100,"anim":"ped/jump_glide/l/1"])
        }
        try until { roofRider().map { $0.supportVehicleID == nil && $0.legacyAirClip == "ped/jump_glide/l/1" } ?? false }
        result["observedRoofAttachMoveRelease"] = true
        phase = "global object streamed before attachment"
        driver.sendChat("/platformhome")
        try until { platform()?.position == SIMD3(1517,-1720,13) }
        let platformID = platform()!.id
        let offset = SIMD3<Float>(0.6, -0.75, 2)
        submitObserver = {
            guard let object = platform() else { return }
            let feet = NativeSAMPPedCoordinates.feet(object.position + offset)
            _ = view.send(["t":"me", "x":feet.x, "y":feet.y, "z":feet.z, "health":100,
                           "on":["v":"object:\(object.id)", "x":0, "y":0, "z":0]])
        }
        func onPlatform(minimumX: Float) -> Bool {
            guard let rider = roofRider(), let held = rider.legacyFootSupport, rider.supportVehicleID == nil,
                  let id = NativeSAMPProtocol.FootSupport(id: held.id, offset: held.offset).objectID
            else { return false }
            return id == platformID && simd_distance(held.offset, offset) < 0.001 && rider.position.x >= minimumX
        }
        phase = "relayed global object attachment"
        try until { onPlatform(minimumX: 1517) }
        driver.sendChat("/platformmove")
        phase = "relayed rider follows the moving server object"
        try until { onPlatform(minimumX: 1520) }
        submitObserver = { _ = observer.sendFoot(foot) }
        phase = "stepping off clears the relayed object attachment"
        try until { roofRider().map { $0.legacyFootSupport == nil } ?? false }
        result["observedObjectAttachMoveRelease"] = true
        // Resume ordinary foot updates before reusing the observer for emergency signals.
        submitObserver = { _ = observer.sendFoot(foot) }
        submit = {}; driving = false
        try until { driver.localID.flatMap { observer.players[$0]?.occupancy } == .onFoot }
        phase = "police car entry"
        guard let police = driver.vehicles.values.first(where: { $0.model == 596 }),
              driver.enterVehicle(police.id) else { throw TrailerTestFailure(description: "Police car unavailable") }
        let body = try coordinates.body(police.position, model: police.model, rotation: SIMD4(1,0,0,0))
        driving = true
        for signals in [2, 3, 1, 0] {
            phase = "emergency driver horn and siren mask \(signals)"
            submit = {
                _ = input.send(["t":"me","driving":true,"vehicle":String(police.id),
                                "x":body.x,"y":body.y,"z":body.z,"rotation":[1,0,0,0],
                                "health":1000,"life":100,"keys":signals & 1 == 1 ? 2 : 0,"horn":signals])
            }
            try until { players.contains { $0.name == driverName && $0.vehicleID == String(police.id) && $0.horn == signals } }
        }
        result["observedPoliceHornAndSiren"] = true
    }
    return result
}
let results = try [false,true].flatMap { tow in try [exercise(.v037,towTruck:tow),exercise(.dl,towTruck:tow)] }
try JSONSerialization.data(withJSONObject: results, options:.prettyPrinted).write(to:URL(fileURLWithPath:CommandLine.arguments[2]), options:.atomic)
print(results)
