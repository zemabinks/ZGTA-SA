// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import simd
enum Failure:Error {case failed(String)}
var checks=0
func check(_ value:Bool,_ message:String)throws {checks+=1;if !value{throw Failure.failed(message)}}
typealias V=SIMD3<Double>
func step(_ velocity:V,delta:Double,original:Bool?)throws->V {
    let task=NativePersonalFlightController();task.wear(true);task.takeOff(heading:0,velocity:velocity)
    task.steer(stop:true)
    let frame:NativePersonalFlightController.Step?
    if let original {frame=task.step(delta:delta,gravityAcceleration:20,originalJetpack:original)}
    else {frame=task.step(delta:delta,gravityAcceleration:20)}
    try check(frame != nil && task.flying,"Brake unexpectedly ended the airborne task")
    return task.linearVelocity
}
// Numerical outcomes derived from the qualified PC stop-force decision, in
// metres/second before the existing speed-dependent drag. No original data.
let anchors:[(Double,Double,Double)]=[
    (1/60,0.10,0),(1/60,0.13,0.005),(1/60,0.15,0.025),
    (1/50,0.18,0.03),(1/30,0.21,0),(1/120,0.1,1/60),
    (1/60,1,5/6),(1/60,0,0)
]
struct World {var legacyGravityAcceleration:Double?=20}
struct Character {var world=World()}
struct MotorState {var grounded=false}
final class FlightSpy {
    var flying=true
    func step(delta:Double,grounded:Bool,heading:Double,height:Double?,gravityAcceleration:Double,
              originalJetpack:Bool=false)->Bool {originalJetpack}
}
func rendererSelection(original:Bool)->Bool {
    let personalFlight=FlightSpy(),usesClassicPlayerMovement=original
    let delta=1.0/60,state=MotorState(),heading:Float=0,height:Double?=30
    let character:Character? = .init()
    // ACTUAL_RENDERER_CALL
    return stepped
}
func checkOriginalCoast() throws {
    // One 60 ms game step, starting with both horizontal and vertical momentum.
    let cases: [(Double, V)] = [
        (20, V(2.9758165670, 1.7474675125, -3.9677554227)),
        (10, V(2.9748701009, 2.3419278527, -3.9664934679)),
        (0, V(2.9736688838, 2.9357790615, -3.9648918451))
    ]
    for (gravity, expected) in cases {
        let task = NativePersonalFlightController()
        task.wear(true)
        task.takeOff(heading: 0, velocity: V(3, 2, -4))
        _ = task.step(delta: 0.06, gravityAcceleration: gravity, originalJetpack: true)
        try check(simd_distance(task.linearVelocity, expected) < 1e-8,
                  "Original airborne coast applied gravity, body drag or thrust out of order")
    }
}
func run()throws {
    for (delta,speed,remaining) in anchors {
        let actual=try step(V(speed,0,0),delta:delta,original:true)
        let drag=pow(1-remaining/50*0.02,50*delta)
        try check(abs(actual.x-remaining*drag)<1e-10 && actual.y==0 && actual.z==0,"Original brake threshold/impulse differs from the qualified PC outcome")
    }
    for hz in [15,30,50,60,75,120,144] {
        let delta=1/Double(hz)
        for speed in [0.001,0.03,0.10,0.14,0.18,0.21,0.3,1,8] {
            for direction in [V(1,0,0),V(0,0,-1),simd_normalize(V(2,3,4))] {
                let before=direction*speed,after=try step(before,delta:delta,original:true)
                try check(simd_dot(before,after)>=0,"Original brake reversed low-speed motion")
                try check(simd_length(after)<=speed+1e-12,"Original brake accelerated the character")
                try check(simd_length(simd_cross(before,after))<1e-10,"Original brake changed travel direction")
                let explicit=try step(before,delta:delta,original:false),implicit=try step(before,delta:delta,original:nil)
                try check(explicit==implicit,"Original policy escaped into the browser/default mode")
            }
        }
        let task=NativePersonalFlightController();task.wear(true);task.takeOff(heading:0,velocity:V(1,0,0));task.steer(stop:true)
        for _ in 0..<hz {
            _=task.step(delta:delta,gravityAcceleration:20,originalJetpack:true)
            try check(task.linearVelocity.x>=0 && task.linearVelocity.y==0 && task.linearVelocity.z==0,"Repeated stopping reversed or changed axis")
        }
        try check(task.linearVelocity == .zero,"Original brake failed to settle")
    }
    try check(rendererSelection(original:true),"Original renderer did not select the original brake")
    try check(!rendererSelection(original:false),"Hosted renderer selected the original brake")
    try checkOriginalCoast()
    let worn = NativePersonalFlightController()
    worn.wear(true)
    worn.steer(y: 1)
    try check(!worn.canTakeOff(grounded: true, original: true), "Walking started original jetpack flight")
    try check(worn.canTakeOff(grounded: true, original: false), "Browser forward takeoff changed")
    try check(worn.canTakeOff(grounded: false, original: true), "Airborne forward thrust was lost")
    worn.steer(up: true)
    try check(worn.canTakeOff(grounded: true, original: true), "Explicit lift did not start original flight")
    worn.takeOff(heading: 0)
    worn.steer(y: 1)
    let landed = worn.step(delta: 1/60, grounded: true, originalJetpack: true)
    try check(landed == nil && !worn.flying && worn.worn, "Forward input relaunched the pilot on landing")
}
do {try run();print("PASS \(checks) actual jetpack stopping/profile and literal renderer checks; authored inputs, no live-retail timing claim")}
catch {print("FAIL:",error);exit(2)}
