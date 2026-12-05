// SPDX-License-Identifier: AGPL-3.0-only
// Entirely authored CPU fixtures. No original meshes, palette, tables or
// recorded gameplay samples are embedded in this gate.
import Foundation
import simd
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

final class PresentationClock {
    static let processInfo=PresentationClock()
    var systemUptime=10.0
}

@main enum VehiclePresentationGate {
    struct Failure:Error,CustomStringConvertible {let description:String}
    static var checks=0
    static func check(_ value:Bool,_ message:String)throws {
        checks+=1;if !value{throw Failure(description:message)}
    }
    static func close(_ a:Double,_ b:Double,_ message:String,tolerance:Double=1e-9)throws {
        try check(a.isFinite && b.isFinite && abs(a-b)<tolerance,message+" (\(a) versus \(b))")
    }
    static func matrix(_ a:simd_double4x4,_ b:simd_double4x4,_ message:String)throws {
        for column in 0..<4 {for row in 0..<4 {try close(a[column][row],b[column][row],message)}}
    }
    static func main(){
        do {try run();print("PASS authored vehicle presentation: \(checks) checks; literal renderer, remote aircraft defaults, explicit source precedence, compact lamps, parked phase, owner clocks and retained cap")}
        catch {fputs("FAIL \(error)\n",stderr);exit(1)}
    }
    static func run()throws {
        let data=try Data(contentsOf:URL(fileURLWithPath:CommandLine.arguments[1]))
        let document=try JSONSerialization.jsonObject(with:data) as! [String:Any]
        let rigRows=document["rigs"] as! [String:[String:Any]]
        var rigs:[String:NativeVehicleRig]=[:]
        for (kind,row) in rigRows {
            let bytes=try JSONSerialization.data(withJSONObject:row)
            guard let rig=NativeVehicleRig(data:bytes)else{throw Failure(description:"Authored rig schema rejected: \(kind)")}
            rigs[kind]=rig
        }
        guard let suspension=NativeRemoteSuspension.Configuration(document["suspension"] as! [String:Any])else{throw Failure(description:"Authored suspension schema")}
        typealias H=VehiclePresentationHarness
        func context(_ source:H.VehicleDrawContext.Source,_ token:String,code:String="400.1.0")->H.VehicleDrawContext {
            .init(source:source,token:token,appearanceCode:code,roll:0,origin:0,exactTransform:nil,heldDoorID:nil)
        }
        func remote(_ token:String,speed:Float=0)->H.VehicleDrawContext {
            var player=H.RemotePlayer(id:token);player.speed=speed
            return context(.remote(player),token)
        }
        func own(_ token:String,rotor:Double,gearUp:Bool=false)->H.VehicleDrawContext {
            var input=NativeVehicleRig.Input();input.rotor=rotor;input.gearUp=gearUp
            let state=H.OwnVehicleDrawSnapshot(input:input,doors:nil,wheelOffsets:[:],wheelAngles:[],speed:0,steering:0,rearSteering:0,fallbackSteering:0)
            return context(.own(state),token)
        }
        func parked(_ token:String,rotor:Double,dynamic:Bool,front:Double=0,rear:Double=0,offsets:[Double]=[])->H.VehicleDrawContext {
            let sample=H.ParkedVehicleDrawSnapshot(work:0,rotor:rotor,gearUp:false,dynamic:dynamic,frontSpin:front,rearSpin:rear,offsets:offsets)
            return context(.parked(H.RemoteVehicle(),sample),token)
        }
        @discardableResult func draw(_ host:H,_ kind:String,_ source:H.VehicleDrawContext,_ time:Double)->NativeVehicleRig.Frame {
            PresentationClock.processInfo.systemUptime=time
            return host.vehicleRigFrame(position:.zero,modelTransform:matrix_identity_float4x4,rig:rigs[kind]!,context:source)
        }
        func rotorMatrix(_ phase:Double)->simd_double4x4 {
            simd_double4x4(simd_quatd(angle:-phase,axis:SIMD3(0,0,1)))
        }
        // The first assertion is intentionally the historical rejection oracle.
        let heli=H(),heliSource=remote("heli")
        draw(heli,"heli",heliSource,10);let heliFrame=draw(heli,"heli",heliSource,10.1)
        try close(heli.vehicleRigStates["heli"]!.rotorSpin,1.1,"remote helicopter presentation default")
        try matrix(heliFrame.matrices[1],rotorMatrix(1.1),"remote helicopter rotor matrix")
        let plane=H(),planeSource=remote("plane")
        draw(plane,"plane",planeSource,10);let planeFrame=draw(plane,"plane",planeSource,10.1)
        try close(plane.vehicleRigStates["plane"]!.rotorSpin,0.9,"remote plane presentation default")
        try matrix(planeFrame.matrices[1],rotorMatrix(0.9),"remote plane rotor matrix")
        // Paint is real production decoding on an authored black/white palette.
        try check(heliFrame.draws.first?.paint==SIMD4<Float>(1,1,1,1),"actual paint source did not consume authored appearance")
        for kind in ["heli","plane"] {
            for rate in [0.0,0.07] {
                for source in [own("explicit",rotor:rate),parked("explicit",rotor:rate,dynamic:true),parked("explicit",rotor:rate,dynamic:false)] {
                    let host=H();draw(host,kind,source,10);let frame=draw(host,kind,source,10.1)
                    try close(host.vehicleRigStates["explicit"]!.rotorSpin,rate*5,"explicit own/parked rotor precedence")
                    try matrix(frame.matrices[1],rotorMatrix(rate*5),"explicit rotor matrix precedence")
                }
            }
            let host=H(),unowned=context(.parked(H.RemoteVehicle(),nil),"no-physical")
            draw(host,kind,unowned,10);draw(host,kind,unowned,10.1)
            try close(host.vehicleRigStates["no-physical"]!.rotorSpin,0,"parked source without sample invented an active rotor")
        }
        for kind in ["car","boat","bike","train"] {
            let host=H(),source=remote("unrelated")
            draw(host,kind,source,10);let frame=draw(host,kind,source,10.1)
            try close(host.vehicleRigStates["unrelated"]!.rotorSpin,0,"unrelated vehicle kind gained aircraft clock")
            try matrix(frame.matrices[1],matrix_identity_double4x4,"unrelated rotor node changed")
        }
        // Keep the existing 100ms cap at both the renderer and rig boundary.
        let capped=H();var capPlayer=H.RemotePlayer(id:"cap");capPlayer.kit=[0,0,0,0,0,0,1]
        let capSource=context(.remote(capPlayer),"cap")
        draw(capped,"heli",capSource,10);draw(capped,"heli",capSource,10.35)
        try close(capped.vehicleRigStates["cap"]!.rotorSpin,1.1,"retained renderer/rig cap changed")
        try close(capped.vehicleRigStates["cap"]!.gearShare,0.1,"retained gear cap changed")
        let wheels=H(),wheelSource=remote("wheel-cap",speed:9)
        draw(wheels,"car",wheelSource,10);draw(wheels,"car",wheelSource,10.35)
        try close(wheels.vehicleRigSpins["wheel-cap"]!.x,-9*0.1/0.36,"retained wheel phase cap changed")
        // A physical parked sample owns its phase even after solver demotion.
        let parkedHost=H();parkedHost.remoteSuspensionConfigurations[400]=suspension
        parkedHost.query={ray in .hit(distance:ray.distance/2,normal:SIMD3(0,0,1))}
        let dynamic=parked("parked",rotor:0,dynamic:true,front:0.7,rear:-1.1,offsets:[0.15,0.15,0,0])
        let first=draw(parkedHost,"car",dynamic,10)
        try check(parkedHost.queryCount==0,"physical suspension lost precedence")
        let demoted=parked("parked",rotor:0,dynamic:false,front:0.7,rear:-1.1)
        let second=draw(parkedHost,"car",demoted,10.05)
        try check(parkedHost.queryCount==2,"demoted suspension did not use the actual projection helper")
        try matrix(first.matrices[2],second.matrices[2],"front wheel matrix jumped on demotion")
        try matrix(first.matrices[3],second.matrices[3],"rear wheel matrix jumped on demotion")
        try close(parkedHost.vehicleRigSpins["parked"]!.x,0.7,"front phase cache ignored physical sample")
        try close(parkedHost.vehicleRigSpins["parked"]!.y,-1.1,"rear phase cache ignored physical sample")
        let fallback=context(.parked(H.RemoteVehicle(),nil),"parked")
        let third=draw(parkedHost,"car",fallback,10.1)
        try matrix(second.matrices[2],third.matrices[2],"front fallback cache forgot parked phase")
        try matrix(second.matrices[3],third.matrices[3],"rear fallback cache forgot parked phase")
        // Existing owner-token partition must isolate clocks, phase and paint.
        let owners=H(),ownerA=remote("A"),ownerB=remote("B")
        draw(owners,"heli",ownerA,10);draw(owners,"heli",ownerA,10.1)
        let savedA=owners.vehicleRigStates["A"]!.rotorSpin
        draw(owners,"heli",ownerB,10.1)
        try close(owners.vehicleRigStates["B"]!.rotorSpin,0,"new token inherited another owner's elapsed")
        draw(owners,"heli",ownerB,10.15)
        try close(owners.vehicleRigStates["B"]!.rotorSpin,0.55,"owner B phase")
        try close(owners.vehicleRigStates["A"]!.rotorSpin,savedA,"owner B mutated owner A phase")
        try close(owners.vehicleRigTimes["A"]!,10.1,"owner B mutated owner A clock")
        let phaseA=parked("phase-A",rotor:0,dynamic:false,front:0.31,rear:0.52)
        let phaseB=parked("phase-B",rotor:0,dynamic:false,front:-0.4,rear:0.2)
        draw(owners,"car",phaseA,10.2);draw(owners,"car",phaseB,10.2)
        try close(owners.vehicleRigSpins["phase-A"]!.x,0.31,"owner A wheel phase isolation")
        try close(owners.vehicleRigSpins["phase-B"]!.x,-0.4,"owner B wheel phase isolation")
        let black=context(.remote(H.RemotePlayer(id:"black")),"black",code:"400.0.1")
        let blackFrame=draw(owners,"car",black,10.2)
        try check(blackFrame.draws.first?.paint==SIMD4<Float>(0,0,0,1),"authored owner paint isolation")
        // Exercise actual damage decoding and resulting rig wheel visibility.
        var damaged=H.RemotePlayer(id:"damaged");var wire=Array(repeating:"0",count:19);wire[15]="2";damaged.vehicleDamage=wire.joined()
        let damagedFrame=draw(owners,"car",context(.remote(damaged),"damaged"),10.2)
        try check(!damagedFrame.visible[2] && damagedFrame.visible[3],"actual damage/rig tyre visibility boundary")
        // Traffic's authoritative presentation owns wheel phase/steering;
        // the generic remote-driver clock must not override these values.
        func traffic(_ id:UInt16,phase:Double,steer:Double,health:Double)->NativeAmbientTrafficScene.Frame {
            .init(identity:.init(id:id,model:400,first:1,second:0),generation:1,
                body:.init(position:.zero,heading:0,pitch:0,steering:steer,spin:0,wheelPhase:phase),
                speed:-2,health:health,flags:0,crewCount:0,deadSeats:0,plate:"AUTHORED")
        }
        let trafficHost=H(),trafficA=traffic(17,phase:0.7,steer:0.25,health:500)
        let trafficContext=context(.traffic(trafficA),"traffic17")
        let trafficFrame=draw(trafficHost,"car",trafficContext,20)
        let front=simd_double4x4(simd_quatd(angle:-0.25,axis:SIMD3(0,0,1))*simd_quatd(angle:0.7,axis:SIMD3(1,0,0)))
        let rear=simd_double4x4(simd_quatd(angle:0.7,axis:SIMD3(1,0,0)))
        try matrix(trafficFrame.matrices[2],front,"traffic front wheel binding")
        try matrix(trafficFrame.matrices[3],rear,"traffic rear wheel binding")
        let trafficLater=draw(trafficHost,"car",trafficContext,25)
        try matrix(trafficLater.matrices[2],front,"generic remote clock replaced traffic wheel phase")
        let trafficB=traffic(18,phase:-0.4,steer:0,health:0)
        let zeroHealth=draw(trafficHost,"car",context(.traffic(trafficB),"traffic18"),25)
        try matrix(zeroHealth.matrices[2],simd_double4x4(simd_quatd(angle:-0.4,axis:SIMD3(1,0,0))),"traffic same-model owner isolation")
        try check(zeroHealth.draws.first?.scorched==false && trafficFrame.draws.first?.scorched==false,"compact health alone invented scorched materials")
        var remoteWreck=H.RemotePlayer(id:"authored-remote-wreck");remoteWreck.vehicleHealth=0
        let remoteWreckFrame=draw(trafficHost,"car",context(.remote(remoteWreck),"remote-wreck"),25)
        try check(remoteWreckFrame.draws.first?.scorched==true,"compact appearance policy changed remote wreck materials")
        var parkedWreck=H.RemoteVehicle();parkedWreck.health=0
        let parkedWreckFrame=draw(trafficHost,"car",context(.parked(parkedWreck,nil),"parked-wreck"),25)
        try check(parkedWreckFrame.draws.first?.scorched==true,"compact appearance policy changed parked wreck materials")
        // Every authored kind has a rotor node here on purpose. The compact
        // helper supplies its omitted-option default; the production rig also
        // requires an aircraft kind before animating rotor/propeller geometry.
        for kind in ["heli","plane","car","boat","bike","train"] {
            let host=H(),source=context(.traffic(traffic(30,phase:0,steer:0,health:1000)),"compact-rotor")
            draw(host,kind,source,30);let frame=draw(host,kind,source,30.1)
            let expected=kind=="heli" ? 1.1:kind=="plane" ? 0.9:0
            try close(host.vehicleRigStates["compact-rotor"]!.rotorSpin,expected,"compact \(kind) rotor default")
            try matrix(frame.matrices[1],rotorMatrix(expected),"compact applicable rotor matrix")
        }
        func lens(_ frame:NativeVehicleRig.Frame,_ first:Int)->NativeVehicleRig.Draw {
            frame.draws.first{$0.start<=first && first<$0.start+$0.count}!
        }
        let lampHost=H();lampHost.gameHour=23
        var lampVehicle=traffic(0,phase:0,steer:0,health:1000)
        let nightFrame=draw(lampHost,"car",context(.traffic(lampVehicle),"lamp-night"),40)
        try check(lens(nightFrame,3).emissive && lens(nightFrame,3).layerOverride==1,"compact nighttime headlamp")
        try check(lens(nightFrame,6).emissive && lens(nightFrame,6).layerOverride==2,"compact nighttime rear lamp")
        lampHost.gameHour=12
        let dayFrame=draw(lampHost,"car",context(.traffic(lampVehicle),"lamp-day"),41)
        try check(!lens(dayFrame,3).emissive && !lens(dayFrame,6).emissive,"compact daytime lamps remained on")
        lampVehicle.braking=true
        let brakeFrame=draw(lampHost,"car",context(.traffic(lampVehicle),"lamp-brake"),42)
        try check(!lens(brakeFrame,3).emissive && lens(brakeFrame,6).emissive,"compact secondary lamp was not rear-only")
        lampVehicle.braking=false;lampHost.roadWetness=0.5
        let rainFrame=draw(lampHost,"car",context(.traffic(lampVehicle),"lamp-weather"),43)
        try check(lens(rainFrame,3).emissive && lens(rainFrame,6).emissive,"compact weather scalar not consumed by renderer")
        var explicitLamp=NativeVehicleRig.Input();explicitLamp.lights=false;explicitLamp.braking=true
        let explicitSource=context(.own(.init(input:explicitLamp,doors:nil,wheelOffsets:[:],wheelAngles:[],speed:0,steering:0,rearSteering:0,fallbackSteering:0)),"lamp-explicit")
        let explicitFrame=draw(lampHost,"car",explicitSource,44)
        try check(!lens(explicitFrame,3).emissive && lens(explicitFrame,6).emissive,"compact lamps overrode explicit own input")
        var remoteLamp=H.RemotePlayer(id:"lamp-human");remoteLamp.lights=false
        let remoteDark=draw(lampHost,"car",context(.remote(remoteLamp),"lamp-remote-dark"),45)
        try check(!lens(remoteDark,3).emissive && !lens(remoteDark,6).emissive,"compact weather leaked into remote lights")
        remoteLamp.lights=true
        let remoteBright=draw(lampHost,"car",context(.remote(remoteLamp),"lamp-remote-bright"),46)
        try check(lens(remoteBright,3).emissive && lens(remoteBright,6).emissive,"compact lamps replaced remote command")
        let parkedDark=draw(lampHost,"car",context(.parked(H.RemoteVehicle(),nil),"lamp-parked"),47)
        try check(!lens(parkedDark,3).emissive && !lens(parkedDark,6).emissive,"compact weather leaked into parked lights")

        // Server controls pass through the literal renderer for each owner.
        var controlled=H.RemoteVehicle();controlled.id="server-controls";controlled.legacyLights=true
        lampHost.remoteVehicles=[controlled]
        let sources:[H.VehicleDrawContext.Source]=[.own(.init(input:NativeVehicleRig.Input(),doors:nil,wheelOffsets:[:],wheelAngles:[],speed:0,steering:0,rearSteering:0,fallbackSteering:0)),.remote(remoteLamp),.parked(controlled,nil)]
        for (index,source) in sources.enumerated() {
            let bound=H.VehicleDrawContext(source:source,token:"server-\(index)",appearanceCode:"400.0.0",roll:0,origin:0,exactTransform:nil,heldDoorID:controlled.id)
            let bright=draw(lampHost,"car",bound,48+Double(index))
            try check(lens(bright,3).emissive && lens(bright,6).emissive,"server lights did not reach owner \(index)")
            lampHost.remoteVehicles[0].legacyLights=false
            let dark=draw(lampHost,"car",bound,51+Double(index))
            try check(!lens(dark,3).emissive && !lens(dark,6).emissive,"server OFF did not override owner \(index)")
            lampHost.remoteVehicles[0].legacyLights=true
            lampHost.remoteVehicles[0].legacyAlarm=true
            let alarmBase=64+Double(index)*1.024
            let alarmDark=draw(lampHost,"car",bound,alarmBase+0.1)
            try check(!lens(alarmDark,3).emissive && !lens(alarmDark,6).emissive,"alarm OFF phase did not override owner \(index)")
            let alarmBright=draw(lampHost,"car",bound,alarmBase+0.3)
            try check(lens(alarmBright,3).emissive && lens(alarmBright,6).emissive,"alarm ON phase did not reach owner \(index)")
            lampHost.remoteVehicles[0].legacyAlarm=nil
            let alarmReleased=draw(lampHost,"car",bound,alarmBase+0.4)
            try check(lens(alarmReleased,3).emissive && lens(alarmReleased,6).emissive,"alarm release lost normal lamp command for owner \(index)")
        }
        let limits:[(closed:Double,open:Double,axis:Int)]=(0..<6).map { (index:Int) in
            (closed:Double(index)*0.01,open:Double(index+1)*0.3,axis:index%3)
        }
        var doorInput=NativeVehicleRig.Input()
        doorInput.applyServerControls(lights:true,doors:[true,false,nil,true,nil,false],limits:limits)
        try check(doorInput.lights && doorInput.doorAngles.count==6,"server door owner did not initialize limits")
        for index in 0..<6 {
            let open=index==0 || index==3
            try close(doorInput.doorAngles[index],open ? limits[index].open:limits[index].closed,"server door index \(index)")
            try check(doorInput.doorAxes[index]==limits[index].axis,"server hinge axis \(index)")
        }
        let retainedAngles=doorInput.doorAngles
        doorInput.applyServerControls(lights:nil,doors:Array(repeating:nil,count:6),limits:limits)
        try check(doorInput.lights && doorInput.doorAngles==retainedAngles,"unset server states changed native state")
        for length in [0,1,5,7] {
            doorInput.applyServerControls(lights:nil,doors:Array(repeating:true,count:length),limits:limits)
            try check(doorInput.doorAngles==retainedAngles,"malformed server door count escaped bounds")
        }
        var invalidLimits=limits;invalidLimits[2].open = .infinity
        doorInput.applyServerControls(lights:nil,doors:Array(repeating:true,count:6),limits:invalidLimits)
        try check(doorInput.doorAngles==retainedAngles,"invalid server hinge limit changed state")
        doorInput.scorched=true
        doorInput.applyServerControls(lights:true,doors:[],limits:[])
        try check(!doorInput.lights,"server lights relit a scorched vehicle")
    }
}
