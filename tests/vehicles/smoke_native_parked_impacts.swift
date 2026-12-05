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
    static func checkOfflineBlast() {
        let world = SwiftRapierWorld(gravity: SIMD3(0, -18, 0))!
        world.enableArchivedStepping()
        let floor = world.addBox(halfExtents: SIMD3(50, 0.1, 50), position: SIMD3(0, -0.1, 0), friction: 0.8)!
        world.setColliderGroups(floor, collision: 131071, solver: 0xffffffff)
        let pool = NativeOtherVehicles(world: world)
        pool.load(["900": definition()])
        pool.random = { 0.37 }
        let cars: [NativeOtherVehicles.Pose] = [
            .init(id: "exposed", code: "900", position: SIMD3(0, 0, 0.55), heading: 0, pitch: 0, roll: 0, offlineDamage: true),
            .init(id: "covered", code: "900", position: SIMD3(6, 0, 0.55), heading: 0, pitch: 0, roll: 0, offlineDamage: true),
            .init(id: "replica", code: "900", position: SIMD3(-5, 0, 0.55), heading: 0, pitch: 0, roll: 0),
            .init(id: "far", code: "900", position: SIMD3(17, 0, 0.55), heading: 0, pitch: 0, roll: 0, offlineDamage: true)
        ]
        pool.synchronize(cars, excluding: nil, near: .zero, now: 0)
        check(cars.allSatisfy { pool.snapshot($0.id)?.dynamic == false }, "Parked blast fixtures must start kinematic")
        var castTargets: [SIMD3<Float>] = []
        pool.applyOfflineBlast(centre: SIMD3(2, 0, 1.1), radius: 9) { target, excluded in
            check(!excluded.isEmpty, "A target's own chassis must be excluded from its cover cast")
            castTargets.append(target)
            return target.x < 1
        }
        check(castTargets.count == 2, "Only in-range owned cars should reach the cover test")
        check(pool.snapshot("exposed")?.dynamic == true, "Accepted blast did not promote the exposed parked body")
        let body = pool.bodyID("exposed")!
        check(simd_length(world.bodyState(body)!.angularVelocity) > 0, "Accepted blast did not transfer angular impulse")
        var wrecks = 0
        var terminalConditionPublished = false
        pool.onOfflineWreck = { _ in wrecks += 1 }
        pool.onMove = { id, packet in
            if id == "exposed", packet["hp"] as? Int == 0 { terminalConditionPublished = true }
        }
        for frame in 0..<420 {
            pool.synchronize(cars, excluding: nil, near: .zero, delta: 1 / 60, now: Double(frame) * 1000 / 60)
            pool.beforeStep(delta: 1 / 60)
            check(world.step(), "Parked blast Rapier step failed")
            pool.afterStep(delta: 1 / 60)
            if frame == 0 {
                check(pool.snapshot("exposed")?.burning == true, "A critical hit must start the engine fire")
            }
        }
        check(wrecks == 1 && terminalConditionPublished && pool.snapshot("exposed")?.health == 0,
              "Engine fire must complete exactly one wreck and publish the terminal condition")
        check(cars.dropFirst().allSatisfy { pool.snapshot($0.id)?.health == 1000 },
              "Cover, replica authority, and distance must protect the other cars")
        pool.clear()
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
        checkOfflineBlast()
        print("PASS \(checks) actual Rapier contact, parked blast, and terminal damage checks; authored geometry, no retail or hardware claim")
    }
}
