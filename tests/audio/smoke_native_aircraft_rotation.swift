// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import simd

// Only the voice backend is inert. Physics, flight spool state, audio snapshots,
// the complete local consumer and its layer planner are production code.
final class AircraftAudioWitness {
    var suspended=false,vehicleModel:Int?
    var aircraftPitch = -1.0
    var aircraft:[String:[Any]]=[:],road:[String:[NSNumber]]=[:],boats:[String:NSNumber]=[:]
    var special:[String:[Any]]=[:],trains:[String:[NSNumber]]=[:]
    struct Sample {let rate:Int,frames:Int,loop:Int}
    var samples:[String:Sample]=[:]
    let boatEngine=NativeVehicleAudioDynamics.Boat(),specialEngine=NativeVehicleAudioDynamics.Special()
    let roadEngine=NativeVehicleAudioDynamics.RoadEngine(),reverseEngine=NativeVehicleAudioDynamics.Reverse()
    var plan=NativeVehicleAudioDynamics.Plan(layers:[])
    func clearVehicle(){vehicleModel=nil}
    func preloadVehicle(_ model:Int){}
    func once(_ sound:String,rate:Float,gain:Float){}
    func applyVehiclePlan(_ value:NativeVehicleAudioDynamics.Plan){plan=value}
    // ACTUAL_LOCAL_AUDIO_CONSUMER
}

@main enum AircraftRotationGate {
    static var checks=0
    static func check(_ condition:Bool,_ message:String) {
        checks+=1;precondition(condition,message)
    }
    static func authored(_ model:Int,kind:String)->NativeGroundVehicle.Definition {
        let row:[String:Any]=["id":model,"solverSupported":true,"kind":kind,"origin":0.0,
            "table":["mass":1000.0,"turnMass":2000.0,"drag":0.0],"wheels":[[String:Any]](),
            "chassis":[["kind":"box","centre":[0.0,0,0],"halfExtents":[0.5,0.5,1.0]]],
            "bounds":["box":["min":[-0.5,-1.0,-0.5],"max":[0.5,1.0,0.5]]],
            "flying":["thrust":0.2,"moveRes":1.0,"gearUpR":1.0,
                       "turnRes":[1.0,1.0,1.0],"speedRes":[0.0,0.0,0.0]]]
        return NativeGroundVehicle.Definition(row)!
    }
    static func run(_ definition:NativeGroundVehicle.Definition,model:Int,kind:String,route:String) {
        let owner=NativeGroundVehicle()!
        owner.installedDrivingCoverage={_ in true}
        owner.setInstalledRoadVehicles([String(model):definition])
        check(owner.enter(model:String(model),modelPosition:SIMD3(0,0,10000),heading:0),"Actual aircraft body admission")
        defer {owner.exit()}
        let audio=AircraftAudioWitness()
        if route=="rcPlane" || route=="hover" {audio.special[String(model)]=[route,123]}
        else {audio.aircraft[String(model)]=[route,123]}
        var input=NativeVehicleDynamics.Input();input.throttle=1
        for _ in 0..<120 {owner.update(delta:1/60,input:input,currentCell:"")}
        let spinning=owner.audioSnapshot()!
        check(spinning.rotorTurning>0.01,"Actual physical propeller/rotor did not spool up")
        audio.updateVehicle(model:model,kind:kind,speed:0,throttle:1,health:1000,delta:1/60,snapshot:spinning)
        check(!audio.plan.layers.isEmpty && audio.plan.layers.contains{$0.requiresEngine && $0.gain>0.001},"Spinning aircraft is silent in actual local consumer")
        if route=="prop" {
            var expected=NativeVehicleAudioDynamics.AircraftInput()
            expected.rotor=spinning.rotorTurning/0.34;expected.throttle=spinning.gas ?? 1
            let q=simd_quatd(vector:SIMD4<Double>(spinning.body.rotation.vector))
            expected.up=q.act(SIMD3(0,1,0)).y;expected.nose=q.act(SIMD3(0,0,-1)).y;expected.side=q.act(SIMD3(1,0,0)).y
            let offset=SIMD3<Double>(spinning.body.position)
            expected.behind=(simd_dot(offset,q.act(SIMD3(0,0,-1)))/simd_length(offset)+1)/2
            expected.away=simd_length(offset)
            let reference=NativeVehicleAudioDynamics.aircraft(kind:"prop",bank:123,input:expected,previousPitch:-1,delta:1/60)
            check(abs(audio.plan.layers.first!.gain-reference.layers.first!.gain)<1e-10,"Propeller uses helicopter normalization")
        } else if route=="rcPlane" || route=="hover" {
            var expected=NativeVehicleAudioDynamics.SpecialInput()
            expected.rotor=spinning.rotorTurning;expected.speed=spinning.speed
            expected.share=abs(spinning.speed)/max(spinning.top,1);expected.accel=max(0,spinning.gas ?? 1)
            let q=simd_quatd(vector:SIMD4<Double>(spinning.body.rotation.vector))
            expected.up=q.act(SIMD3(0,1,0)).y;expected.nose=q.act(SIMD3(0,0,-1)).y;expected.side=q.act(SIMD3(1,0,0)).y
            let reference=NativeVehicleAudioDynamics.Special().update(delta:1/60,kind:route,bank:123,input:expected)
            check(abs(audio.plan.layers.first!.gain-reference.first!.gain)<1e-10,"Special aircraft sound ignores physical blade clock")
        }
        input.engineRunning=false;input.throttle=0
        for _ in 0..<(["prop","rcPlane","hover"].contains(route) ? 120:1) {owner.update(delta:1/60,input:input,currentCell:"")}
        let coasting=owner.audioSnapshot()!
        check(coasting.rotorTurning>0 && coasting.rotorTurning<spinning.rotorTurning,"Engine-off physical spool did not wind down")
        audio.updateVehicle(model:model,kind:kind,speed:0,throttle:0,health:1000,delta:1/60,snapshot:coasting,engineRunning:false)
        check(audio.plan.layers.contains{$0.requiresEngine && $0.gain>0},"Engine-off cut actual propeller coast audio while blades still turn")
        for _ in 0..<1200 {owner.update(delta:1/60,input:input,currentCell:"")}
        let stopped=owner.audioSnapshot()!
        check(stopped.rotorTurning==0,"Engine-off rotor never reached rest")
        audio.updateVehicle(model:model,kind:kind,speed:0,throttle:0,health:1000,delta:1/60,snapshot:stopped,engineRunning:false)
        check(!audio.plan.layers.contains{$0.requiresEngine},"Stopped aircraft retained an engine voice")
    }
    static func main() throws {
        if CommandLine.arguments.count>1 {
            let root=URL(fileURLWithPath:CommandLine.arguments[1])
            let table=try Data(contentsOf:root.appendingPathComponent("handling.cfg"))
            let handling=try NativeOriginalVehicleHandling(table:table,identifier:"DODO")
            let flight=try NativeOriginalVehicleHandling.flightParameters(table:table,identifier:"DODO")
            let row=try NativeOriginalCarPhysics.make(ide:Data(contentsOf:root.appendingPathComponent("vehicles.ide")),
                dff:Data(contentsOf:root.appendingPathComponent("dodo.dff")),handling:handling,modelID:593,flightParameters:flight)
            run(NativeGroundVehicle.Definition(row)!,model:593,kind:"plane",route:"prop")
        }
        for (model,kind,route) in [(900,"plane","prop"),(901,"heli","heli"),(902,"plane","jet"),(903,"plane","rcPlane"),(904,"plane","hover")] {
            run(authored(model,kind:kind),model:model,kind:kind=="heli" ? "helicopter":"plane",route:route)
        }
        print("PASS \(checks) actual aircraft spool/snapshot/local-consumer checks; voice sink only, no acoustic or retail acceptance")
    }
}
