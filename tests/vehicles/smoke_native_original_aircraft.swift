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
