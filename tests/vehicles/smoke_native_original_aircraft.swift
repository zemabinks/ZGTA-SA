// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import simd

@main enum OriginalAircraftGate {
    static var checks=0
    static func near(_ value:Double,_ expected:Double,_ label:String) {
        checks += 1
        precondition(value.isFinite && abs(value-expected)<1e-10,"\(label): \(value) != \(expected)")
    }
    static func body(move:SIMD3<Double> = .zero)->NativeVehicleForces {
        .init(move:move,turn:.zero,right:SIMD3(1,0,0),forward:SIMD3(0,0,-1),up:SIMD3(0,1,0),
            middle:.zero,place:SIMD3(0,20,0),quaternion:simd_quatd(angle:0,axis:SIMD3(0,1,0)),mass:1000,turnMass:1500,wheels:0)
    }
    static func main() throws {
        let cases=try JSONSerialization.jsonObject(with:Data(contentsOf:URL(fileURLWithPath:CommandLine.arguments[1]))) as! [[String:Any]]
        func number(_ row:[String:Any],_ key:String)->Double { (row[key] as! NSNumber).doubleValue }
        func vector(_ row:[String:Any],_ key:String)->SIMD3<Double> { let a=row[key] as! [Double];return SIMD3(a[0],a[1],a[2]) }
        for row in cases {
            let model=row["model"] as! Int,kind=row["kind"] as! String
            let flight=NativeFlightDynamics(parameters:NativeFlightDynamics.Parameters(row["parameters"] as! [String:Any])!,
                kind:kind,rearExtent:-3,hover:model==539,model:model)
            flight.environment = .originalGTA(vector(row,"windGTA"),missionVehicle:row["missionVehicle"] as! Bool)
            flight.setTurning(0.22);flight.setGear(row["gearUp"] as! Bool)
            let b=NativeVehicleForces(move:vector(row,"move"),turn:vector(row,"turn"),right:vector(row,"right"),forward:vector(row,"forward"),
                up:vector(row,"up"),middle:vector(row,"middle"),place:SIMD3(0,number(row,"altitude"),0),
                quaternion:simd_quatd(angle:0,axis:SIMD3(0,1,0)),mass:1000,turnMass:1500,wheels:row["wheels"] as! Int)
            var input=NativeVehicleDynamics.Input(); input.throttle=number(row,"throttle")
            flight.step(b,input:input,step:number(row,"step"))
            let expected=row["expected"] as! [String:Any],move=vector(expected,"move"),turn=vector(expected,"turn")
            for axis in 0..<3 {
                near(b.move[axis],move[axis],"\(row["name"]!)/move\(axis)")
                near(b.turn[axis],turn[axis],"\(row["name"]!)/turn\(axis)")
            }
        }
        // The owned flight-school text defines forward=nose down and pull
        // back=nose up. Test the literal renderer mapping against real forces.
        var directions=Set<Int>()
        for row in cases {
            let model=row["model"] as! Int,kind=row["kind"] as! String
            guard ["plane","heli"].contains(kind),directions.insert(model).inserted else{continue}
            for axis:Float in [-1,1] {
                for nozzle in model==520 ? [0.0,5000.0]:[0.0] {
                    let flight=NativeFlightDynamics(parameters:NativeFlightDynamics.Parameters(row["parameters"] as! [String:Any])!,
                        kind:kind,rearExtent:-3,jets:model==520,model:model)
                    flight.setTurning(0.22);flight.setGear(true)
                    if model==520 {flight.restoreNozzle(nozzle)}
                    let b=body(move:SIMD3(0,0,-0.5))
                    let input=RendererAircraftInput.value(vehicleKind:kind=="heli" ? "helicopter":kind,lookVertical:axis)
                    flight.step(b,input:input,step:1)
                    checks += 1
                    precondition(Double(axis)*b.turn.x<0,"Original forward/pull-back pitch reversed for model\(model),nozzle\(nozzle)")
                }
            }
        }
        for kind in ["car","bike","bicycle","boat"] {
            near(RendererAircraftInput.value(vehicleKind:kind,lookVertical:0.6).pitch,Double(Float(0.6)),"Non-aircraft control changed")
        }
        let steering=NativeFlightDynamics.Parameters(["thrust":0.0,"thrustFallOff":1.0,"moveRes":1.0,
            "gearDownL":1.0,"pitch":0.001,"roll":0.001,"yaw":0.001,
            "turnRes":[1.0,1.0,1.0],"speedRes":[0.0,0.0,0.0]])!
        for rate in [15.0,30,50,60,120] {
            let ticks=50/rate
            for kind in ["plane","heli"] {
                for channel in ["pitch","roll","yaw"] {
                    let flight=NativeFlightDynamics(parameters:steering,kind:kind,rearExtent:-1)
                    flight.setTurning(0.22)
                    let b=body(move:SIMD3(0,0,-0.4))
                    var input=NativeVehicleDynamics.Input()
                    if channel=="pitch" {input.pitch=0.6}
                    if channel=="roll" {input.roll=0.6}
                    if channel=="yaw" {input.yaw=0.6}
                    flight.step(b,input:input,step:ticks)
                    let filtered=0.6*(kind=="heli" ? 1:0.2*ticks)
                    let scale=kind=="heli" ? (channel=="yaw" ? 2.0:1.0):0.4
                    let observed=channel=="pitch" ? b.turn.x:channel=="yaw" ? b.turn.y:-b.turn.z
                    near(observed,0.001*filtered*scale*ticks,"\(kind) first-tick \(channel) caller at\(rate)Hz")
                }
            }
        }
        // Constant axial force integrates the same elapsed time at each caller
        // frequency. Nonlinear handling still needs actual fixed-step flight QA.
        let p=NativeFlightDynamics.Parameters(["thrust":0.7,"thrustFallOff":1.0,"moveRes":1.0,"gearDownL":1.0,
            "turnRes":[1.0,1.0,1.0],"speedRes":[0.0,0.0,0.0]])!
        for rate in [15,30,50,60,120,144] {
            let flight=NativeFlightDynamics(parameters:p,kind:"plane",rearExtent:-3)
            let b=body();var input=NativeVehicleDynamics.Input();input.throttle=1
            for _ in 0..<rate { flight.step(b,input:input,step:50/Double(rate)) }
            near(b.move.z,-0.008*0.7*50,"elapsed-time thrust at\(rate)Hz")
            let saved=b.move
            for invalid in [0.0,-1.0,Double.nan,Double.infinity] {
                flight.step(b,input:input,step:invalid)
                for axis in 0..<3 {near(b.move[axis],saved[axis],"invalid tick mutated forces")}
            }
        }
        print("PASS original aircraft: \(cases.count) force contexts, \(checks) equation/time checks; no retail or rendered-flight claim")
    }
}
