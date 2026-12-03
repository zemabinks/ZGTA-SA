// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import simd

enum PoseFailure:Error {case failed(String)}
let address=CommandLine.arguments[1],report=URL(fileURLWithPath:CommandLine.arguments[2])
var checks=0,cases=[[String:Any]]()
func require(_ value:Bool,_ text:String)throws{checks+=1;if !value{throw PoseFailure.failed(text)}}
func exercise(_ version:NativeSAMPProtocol.Version)throws->[String:Any] {
    let profile=version == .dl ? "dl":"037",nickname="VehiclePose_"+(version == .dl ? "dl":"037")
    let wire=NativeSAMPClient(address:address,nickname:nickname,version:version,
        installationID:try NativeSAMPProtocol.installationID(source:Data("0123456789ABCDEFGHIJ".utf8)))
    let adapter=NativeSAMPWorldConnection(client:wire,vehicleCoordinates:try NativeSAMPVehicleCoordinates(installedOrigins:[411:0.625]))
    let game=NativeMultiplayerClient(server:ServerAddress("http://127.0.0.1:8801")!,automaticRecoveryTimer:false,legacy:adapter)
    var point=SIMD3<Float>(1510,-1720,12.5),commands=[NativeSAMPGameplayCommands.Command](),notes=[String](),footHeading:Float=0
    game.onStatus={notes.append($0)}
    game.onLegacyEvent={event in
        if event["t"]as?String=="class"{_=adapter.send(["t":"spawn"])}
        if let position=event["point"]as?SIMD3<Float>{point=position}
        if let command=event["event"]as?NativeSAMPGameplayCommands.Event{commands.append(command.command)}
    }
    defer{game.disconnect()}
    var lastFoot=Date.distantPast
    func tick() {
        wire.poll();game.tickConnection(now:ProcessInfo.processInfo.systemUptime)
        if game.isReady,wire.lastQueuedCar==nil,Date().timeIntervalSince(lastFoot)>0.08 {
            game.sendPosition(point,heading:footHeading,moving:false,running:false);lastFoot=Date()
        }
        RunLoop.current.run(until:Date().addingTimeInterval(0.005))
    }
    func wait(_ seconds:Double,_ condition:()->Bool)throws {
        let end=Date().addingTimeInterval(seconds);while Date()<end && !condition(){tick()}
        try require(condition(),profile+": timeout "+notes.suffix(4).joined(separator:"; "))
    }
    func car()throws->RemoteVehicle {
        guard let value=game.orderedVehicles.first(where:{$0.code.hasPrefix("411.")})else{throw PoseFailure.failed("Missing original-class stock vehicle")}
        return value
    }
    func drive(_ vehicle:RemoteVehicle,_ rotation:SIMD4<Float>,velocity:SIMD3<Float> = .zero) {
        game.sendPosition(vehicle.position,heading:vehicle.heading,moving:false,running:false,vehicle:vehicle,
            speed:0,velocity:velocity,legacyRotation:rotation)
    }
    func readback(_ root:SIMD3<Float>,angle:Float)throws->[Float] {
        for _ in 0..<4 {
            game.sendChat("/pose_read");let end=Date().addingTimeInterval(0.3);while Date()<end{tick()}
            for line in game.chatMessages.reversed() where line.contains("ZGTA_POSE_READ "+nickname+" ") {
                let values=line.components(separatedBy:"ZGTA_POSE_READ "+nickname+" ").last!.split(separator:" ").compactMap{Float($0)}
                if values.count==4,simd_distance(SIMD3(values[0],values[1],values[2]),root)<0.001,
                   abs((values[3]-angle).truncatingRemainder(dividingBy:360))<0.001 {return values}
            }
        }
        throw PoseFailure.failed("Actual server did not retain corrected driver/parked root and angle")
    }
    game.connect();try wait(18,{game.isReady && game.orderedVehicles.contains{$0.code.hasPrefix("411.")}})
    let initial=try car(),id=UInt16(initial.id)!,foot=point
    game.requestEnter(initial)
    let end=Date().addingTimeInterval(0.4);while Date()<end{drive(initial,SIMD4(1,0,0,0));tick()}
    try require(wire.lastQueuedCar?.id==id,"Actual local driver did not enter")
    let root=SIMD3<Float>(1515,-1710,15)
    game.sendChat("/pose_warp")
    try wait(6,{commands.contains(.vehiclePosition(id,root)) && commands.contains(.vehicleHeading(id,-.pi/2))})
    let warped=try car()
    try require(warped.position==root-SIMD3(0,0,0.625) && warped.heading == -.pi/2,"Actual RPC did not reach NMP body/orientation once")
    try require(wire.lastQueuedCar?.position==root && wire.lastQueuedCar?.velocity == .zero,"Queued local driver retained old root/velocity")
    let rotation=wire.lastQueuedCar!.quaternion
    try require(abs(NativeSAMPProtocol.nativeAngles(rotation).heading+Float.pi/2)<0.00001,"Queued local driver retained old quaternion")
    let after=Date().addingTimeInterval(0.4);while Date()<after{drive(warped,rotation);tick()}
    let drivenRead=try readback(root,angle:90)
    let velocity=SIMD3<Float>(0.2,-0.4,0.6),spin=SIMD3<Float>(0.01,-0.02,0.03)
    game.sendChat("/pose_velocity")
    try wait(6,{commands.contains(.vehicleVelocity(angular:false,velocity))})
    try require(wire.lastQueuedCar?.velocity==velocity,"Server motion did not correct the queued driver velocity")
    game.sendChat("/pose_spin")
    try wait(6,{commands.contains(.vehicleVelocity(angular:true,spin))})
    try require(wire.lastQueuedCar?.velocity==velocity,"Angular server motion replaced the queued linear velocity")
    let movingEnd=Date().addingTimeInterval(0.4)
    while Date()<movingEnd{drive(warped,rotation,velocity:velocity*50);tick()}
    game.sendChat("/pose_motion")
    try wait(6,{game.chatMessages.contains{line in
        guard line.contains("ZGTA_VELOCITY_READ "+nickname+" ")else{return false}
        let values=line.components(separatedBy:"ZGTA_VELOCITY_READ "+nickname+" ").last!.split(separator:" ").compactMap{Float($0)}
        return values.count==3 && simd_distance(SIMD3(values[0],values[1],values[2]),velocity)<0.0001
    }})
    game.sendExit(point,parked:warped.position,heading:warped.heading,pitch:0,roll:0,vehicle:warped,vehicleHealth:1000)
    try require(wire.lastQueuedCar==nil,"Actual driver exit retained the old pose owner")
    let settled=Date().addingTimeInterval(0.3);while Date()<settled{tick()}
    let parkedRoot=SIMD3<Float>(1518,-1705,16)
    game.sendChat("/pose_parked")
    try wait(6,{commands.contains(.vehiclePosition(id,parkedRoot)) && commands.contains(.vehicleHeading(id,-.pi))})
    let parked=try car()
    try require(parked.position==parkedRoot-SIMD3(0,0,0.625) && parked.heading == -.pi,"Unoccupied server transform was dropped")
    try require(point==foot && wire.lastQueuedCar==nil,"Vehicle command moved the foot actor or fabricated driver ownership")
    let parkedRead=try readback(parkedRoot,angle:180)
    var footAngles=[Float]()
    for (heading,angle):(Float,Float) in [(-.pi/2,90),(.pi/2,270)] {
        footHeading=heading
        let end=Date().addingTimeInterval(0.35);while Date()<end{tick()}
        game.sendChat("/pose_foot")
        try wait(4,{game.chatMessages.contains{line in
            guard line.contains("ZGTA_POSE_FOOT "+nickname+" "),let value=line.split(separator:" ").last.flatMap({Float($0)})else{return false}
            return abs((value-angle).truncatingRemainder(dividingBy:360))<0.001
        }})
        footAngles.append(angle)
    }
    return ["profile":profile,"nickname":nickname,"driverRoot":Array(drivenRead),"parkedRoot":Array(parkedRead),
        "driverQueueCorrected":true,"nativeOriginOnce":true,"footOwnerPreserved":true,"footAngles":footAngles,
        "linearVelocityReadback":[velocity.x,velocity.y,velocity.z],"angularVelocityDelivered":true]
}
do {
    for version in [NativeSAMPProtocol.Version.v037,.dl]{cases.append(try exercise(version))}
    try JSONSerialization.data(withJSONObject:["status":"PASS","checks":checks,"cases":cases],options:[.prettyPrinted,.sortedKeys]).write(to:report)
    print("PASS \(checks) actual037/DL owned-server vehicle pose, driver readback and native origin/authority checks")
} catch {
    try? JSONSerialization.data(withJSONObject:["status":"FAIL","checks":checks,"cases":cases,"error":String(describing:error)],options:[.prettyPrinted,.sortedKeys]).write(to:report)
    fputs("FAIL \(error)\n",stderr);exit(2)
}
