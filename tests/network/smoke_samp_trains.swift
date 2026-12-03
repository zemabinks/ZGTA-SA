// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import simd

// Actual NMP -> legacy adapter -> UDP -> owned open.mp readback. The renderer
// supplies signed m/s; the train union uses original game units (m/s / 50).
enum TrainFailure: Error { case failed(String) }
let address=CommandLine.arguments[1], report=URL(fileURLWithPath:CommandLine.arguments[2])
var checks=0, cases=[[String:Any]]()
func require(_ value:@autoclosure()->Bool,_ message:String)throws {
    checks+=1;if !value(){throw TrainFailure.failed(message)}
}
func exercise(_ version:NativeSAMPProtocol.Version)throws->[String:Any] {
    let profile=version == .dl ? "dl":"037"
    let identity=try NativeSAMPProtocol.installationID(source:Data("0123456789ABCDEFGHIJ".utf8))
    let wire=NativeSAMPClient(address:address,nickname:"Train_"+profile,version:version,installationID:identity)
    let adapter=NativeSAMPWorldConnection(client:wire)
    let game=NativeMultiplayerClient(server:ServerAddress("http://127.0.0.1:8801")!,automaticRecoveryTimer:false,legacy:adapter)
    var point=SIMD3<Float>(1510,-1720,12.5),notes=[String]()
    game.onStatus={notes.append($0)}
    game.onLegacyEvent={event in
        if event["t"] as? String == "class"{_=adapter.send(["t":"spawn"])}
        if let position=event["point"] as? SIMD3<Float>{point=position}
    }
    defer {game.disconnect()}
    var lastFoot=Date.distantPast
    func tick() {
        wire.poll();game.tickConnection(now:ProcessInfo.processInfo.systemUptime)
        if game.isReady,wire.lastQueuedCar == nil,Date().timeIntervalSince(lastFoot) > 0.08 {
            game.sendPosition(point,heading:0,moving:false,running:false);lastFoot=Date()
        }
        RunLoop.current.run(until:Date().addingTimeInterval(0.005))
    }
    func wait(_ seconds:Double,_ condition:()->Bool)throws {
        let end=Date().addingTimeInterval(seconds)
        while Date()<end && !condition(){tick()}
        try require(condition(),profile+": timeout "+notes.suffix(4).joined(separator:"; "))
    }
    game.connect()
    try wait(18,{game.isReady && [537,520,411].allSatisfy{model in wire.vehicles.values.contains{$0.model==model}}})
    func vehicle(_ model:Int)throws->RemoteVehicle {
        guard let car=game.orderedVehicles.first(where:{$0.code.split(separator:".").first==Substring(String(model))})
        else {throw TrainFailure.failed("Missing streamed model \(model)")}
        return car
    }
    func drive(_ vehicle:RemoteVehicle,speed:Float,kit:[Double]?=nil) {
        game.sendPosition(vehicle.position,heading:0,moving:speed != 0,running:false,vehicle:vehicle,speed:speed,
                          velocity:SIMD3(0,speed,0),kit:kit,legacyRotation:SIMD4(1,0,0,0))
    }
    let train=try vehicle(537)
    try require(train.legacyRailSpawn,"New legacy train stream did not request original rail placement")
    let initialHydra=try vehicle(520),initialRoad=try vehicle(411)
    try require(!initialHydra.legacyRailSpawn && !initialRoad.legacyRailSpawn,
                "Road/aircraft stream was mistaken for a train")
    game.requestEnter(train)
    var observed=[Float]()
    for speed in [Float(12.5),-25,0,50] {
        let end=Date().addingTimeInterval(0.4)
        while Date()<end{drive(train,speed:speed);tick()}
        try require(wire.lastQueuedCar?.trainSpeed == speed/50,"Signed native train speed was not queued")
        try require(wire.vehicles[UInt16(train.id)!]?.hasDriverPose==true,"Queued driver pose retained initial train placement")
        let expected=String(format:"ZGTA_TRAIN_SPEED %.6f",speed/50)
        game.sendChat("/train_speed")
        try wait(5,{game.chatMessages.contains{$0.contains(expected)}})
        observed.append(speed/50)
    }
    game.sendExit(point,parked:train.position,heading:0,pitch:0,roll:0,vehicle:train,vehicleHealth:1000)
    let releasedTrain=try vehicle(537)
    try require(!releasedTrain.legacyRailSpawn,"Driver release requested a second initial train placement")
    // Sharing the union must not leak train state into aircraft or road sync.
    let hydra=try vehicle(520);game.requestEnter(hydra)
    drive(hydra,speed:37.5,kit:[0,0,0,0,0,0.45,1])
    try require(wire.lastQueuedCar?.hydraThrust==2250 && wire.lastQueuedCar?.trainSpeed==0 && wire.lastQueuedCar?.gear==1,
                "Train union contaminated Hydra thrust/landing gear")
    game.sendExit(point,parked:hydra.position,heading:0,pitch:0,roll:0,vehicle:hydra,vehicleHealth:1000)
    let road=try vehicle(411);game.requestEnter(road);drive(road,speed:-12.5)
    try require(wire.lastQueuedCar?.hydraThrust==nil && wire.lastQueuedCar?.trainSpeed==0 && wire.lastQueuedCar?.gear==0,
                "Road vehicle acquired aircraft or train union state")
    return ["profile":profile,"serverTrainSpeeds":observed,"hydraThrust":2250,"roadUnionZero":true]
}
do {
    for version in [NativeSAMPProtocol.Version.v037,.dl]{cases.append(try exercise(version))}
    try JSONSerialization.data(withJSONObject:["status":"PASS","checks":checks,"cases":cases],options:[.prettyPrinted,.sortedKeys]).write(to:report)
    print("PASS \(checks) actual 037/DL signed train speed readbacks and aircraft/road union checks")
} catch {
    try? JSONSerialization.data(withJSONObject:["status":"FAIL","checks":checks,"cases":cases,"error":String(describing:error)],options:[.prettyPrinted,.sortedKeys]).write(to:report)
    throw error
}
