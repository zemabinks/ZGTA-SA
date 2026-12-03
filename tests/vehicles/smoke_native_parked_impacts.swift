// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import simd

@main struct ParkedImpactCheck {
    static var checks = 0
    static func check(_ condition: @autoclosure () -> Bool, _ message: String) {
        checks += 1
        precondition(condition(), message)
    }
    static func definition() -> NativeGroundVehicle.Definition {
        var wheels = [[String:Any]]()
        for front in [true,false] { for left in [true,false] {
            wheels.append(["centre":[left ? -0.65:0.65,0.0,front ? 1.0:-1.0],"radius":0.36,"front":front,"left":left])
        }}
        // Authored handling deliberately makes non-contact drag observable.
        let row: [String:Any] = ["id":900,"solverSupported":true,"kind":"car","origin":0.55,"collisionDamage":1.0,
            "table":["mass":1100.0,"turnMass":2600.0,"springs":1.1,"damping":0.12,"traction":0.7,"drag":12.0],
            "wheels":wheels,"chassis":[["kind":"box","centre":[0.0,0,0],"halfExtents":[0.7,0.32,1.3],"friction":0.5]],
            "bounds":["box":["min":[-0.7,-1.3,-0.32],"max":[0.7,1.3,0.32]]]]
        return NativeGroundVehicle.Definition(row)!
    }
    static func main() {
        let gravities: [Float?] = [nil,0,0.008,-0.008]
        for gravity in gravities {
            for speed in [0.0,35,110,200] {
                let world = SwiftRapierWorld(gravity: SIMD3(0,-18,0))!
                world.enableArchivedStepping()
                check(world.setLegacyGravity(gravity), "Gravity profile rejected")
                let rig = NativeUnattendedVehicle(world:world,definition:definition(),pose:.init(position:SIMD3(0,1000,0),rotation:.init(angle:0,axis:SIMD3(0,1,0))),
                    linear:SIMD3(0,0,-speed),health:1000,damage:"")!
                rig.random = {0.37}
                var peakSolverChange = 0.0
                for _ in 0..<90 {
                    let state = rig.state!
                    let reference = NativeUnattendedVehicle.Pose(position:SIMD3<Double>(state.position),rotation:NativeUnattendedVehicle.quaternion(state.rotation))
                    rig.beforeStep(delta:1.0/60)
                    let predicted = rig.state!.linearVelocity
                    check(world.step(), "Actual Rapier step failed")
                    peakSolverChange = max(peakSolverChange,Double(simd_length(rig.state!.linearVelocity-predicted)))
                    rig.afterStep(delta:1.0/60,reference:reference)
                    check(rig.damage.health == 1000, "Non-contact native forces were interpreted as an impact")
                }
                check(peakSolverChange == 0, "The force-only case unexpectedly contains a solver contact")
                rig.dispose()
            }
        }
        for speed in [25.0,50] {
            let world = SwiftRapierWorld(gravity:SIMD3(0,-18,0))!
            world.enableArchivedStepping()
            let wall = world.addBox(halfExtents:SIMD3(20,20,0.1),position:SIMD3(0,20,-8))!
            world.setColliderGroups(wall,collision:131071,solver:0xffffffff)
            let rig = NativeUnattendedVehicle(world:world,definition:definition(),pose:.init(position:SIMD3(0,20,0),rotation:.init(angle:0,axis:SIMD3(0,1,0))),
                linear:SIMD3(0,0,-speed),health:1000,damage:"")!
            rig.random = {0.37}
            var collided = false
            for _ in 0..<90 {
                let state = rig.state!
                let reference = NativeUnattendedVehicle.Pose(position:SIMD3<Double>(state.position),rotation:NativeUnattendedVehicle.quaternion(state.rotation))
                rig.beforeStep(delta:1.0/60)
                let predicted = rig.state!.linearVelocity
                check(world.step(), "Wall-control Rapier step failed")
                let changed = simd_length(rig.state!.linearVelocity-predicted)
                rig.afterStep(delta:1.0/60,reference:reference)
                if changed > 1,rig.damage.health < 1000 {
                    let health = rig.damage.health
                    rig.afterStep(delta:0,reference:reference)
                    check(rig.damage.health == health, "A second condition drain replayed a consumed collision")
                    collided = true
                    break
                }
            }
            check(collided, "The fix suppressed real rigid-body collision damage")
            rig.dispose()
        }
        print("PASS \(checks) actual Rapier free-force/contact damage checks; authored geometry, no retail or hardware claim")
    }
}
