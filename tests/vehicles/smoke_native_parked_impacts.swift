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
    static func checkOfflineBlast(owner: String?) {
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
        pool.applyOfflineBlast(centre: SIMD3(2, 0, 1.1), radius: 9, owner: owner) { target, excluded in
            check(!excluded.isEmpty, "A target's own chassis must be excluded from its cover cast")
            castTargets.append(target)
            return target.x < 1
        }
        check(castTargets.count == 2, "Only in-range owned cars should reach the cover test")
        check(pool.snapshot("exposed")?.dynamic == true, "Accepted blast did not promote the exposed parked body")
        let body = pool.bodyID("exposed")!
        check(simd_length(world.bodyState(body)!.angularVelocity) > 0, "Accepted blast did not transfer angular impulse")
        var wrecks: [String?] = []
        var terminalConditionPublished = false
        pool.onOfflineWreck = { _, cause in wrecks.append(cause) }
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
                pool.applyOfflineBlast(centre: SIMD3(2, 0, 1.1), radius: 9,
                    owner: owner == nil ? "fixture-player" : nil, visible: { target, _ in target.x < 1 })
            }
        }
        check(wrecks == [owner] && terminalConditionPublished && pool.snapshot("exposed")?.health == 0,
              "Engine fire must publish one wreck with the original ignition owner")
        check(cars.dropFirst().allSatisfy { pool.snapshot($0.id)?.health == 1000 },
              "Cover, replica authority, and distance must protect the other cars")
        pool.clear()
    }
    static func checkMovingTrafficBlast() {
        let world = SwiftRapierWorld(gravity: SIMD3(0, -18, 0))!
        let pool = NativeOtherVehicles(world: world)
        pool.load(["900": definition()])
        let trafficBody = world.addBody(kind: .kinematicPosition, position: SIMD3(0, 0.55, 0))!
        let chassis = world.addBox(halfExtents: SIMD3(0.7, 0.32, 1.3), body: trafficBody, position: .zero, friction: 0.5)!
        var source = NativeOtherVehicles.Pose(id: "local-traffic/1", code: "900.0.0.0.",
            position: SIMD3(0, 0, 0.55), heading: 0.25, pitch: 0.10, roll: 0, offlineDamage: true)
        let velocity = SIMD3<Float>(3, 10, 0.4)
        var releases = 0
        func attempt(centre: SIMD3<Float>, uncovered: Bool = true, canRelease: Bool = true) -> Bool {
            pool.displaceOfflineTraffic(source, wheelPhase: -7.25, colliders: [chassis],
                transition: .blast(velocity: velocity, yawRate: 0.35, centre: centre, radius: 9,
                                  owner: "fixture-player", visible: { _, excluded in
                    check(excluded == [chassis], "Cover must exclude exactly the traffic chassis")
                    return uncovered
                }), releaseTraffic: {
                releases += 1
                if canRelease { world.removeBody(trafficBody) }
                return canRelease
            })
        }
        check(!attempt(centre: SIMD3(25, 0, 0)), "Remote blast must leave traffic on its route")
        let centre = SIMD3<Float>(4, 1, 0.75)
        check(!attempt(centre: centre, uncovered: false), "Cover must leave traffic on its route")
        source.offlineDamage = false
        check(!attempt(centre: centre), "Replica must retain server ownership")
        source.offlineDamage = true
        source.occupied = true
        check(!attempt(centre: centre), "Occupied car cannot transfer to this solver")
        source.occupied = false
        check(releases == 0 && pool.snapshot(source.id) == nil, "Rejected traffic must not stage a persistent hull")
        check(!attempt(centre: centre, canRelease: false), "Retired generation must abort the transfer")
        check(releases == 1 && pool.colliders.isEmpty && world.colliderInfo(chassis)?.body == trafficBody,
              "Failed handoff must release only the new solver")
        check(attempt(centre: centre), "Exposed, owned moving traffic should transfer successfully")
        check(releases == 2 && world.bodyState(trafficBody) == nil && pool.colliders.count == 1,
              "Successful handoff must leave exactly one chassis")
        let snapshot = pool.snapshot(source.id)!
        check(snapshot.dynamic && snapshot.velocity == velocity, "Traffic momentum must survive the blast handoff")
        check(snapshot.position == source.position && abs(snapshot.heading - source.heading) < 0.0001 &&
              abs(snapshot.pitch - source.pitch) < 0.0001, "Original posed chassis was re-aligned during handoff")
        check(snapshot.frontSpin == -7.25 && snapshot.rearSpin == -7.25, "Wheels lost their animation phase")
        let state = pool.bodyState(source.id)!
        check(simd_length(state.angularVelocity - SIMD3(0, 0.35, 0)) > 0.01, "Blast failed to add angular impulse")
        check(!attempt(centre: centre) && releases == 2, "Same displaced identity transferred twice")
        pool.synchronize([source], excluding: nil, near: .zero, now: 0)
        check(pool.snapshot(source.id)?.dynamic == true, "First installed registry refresh dropped the dynamic owner")
        pool.clear()
    }

    static func checkNetworkOwnership() {
        let world=SwiftRapierWorld(gravity:.zero)!,pool=NativeOtherVehicles(world:world)
        pool.load(["900":definition()])
        var source=NativeOtherVehicles.Pose(id:"network",code:"900",position:SIMD3(1,2,10),
            heading:0,pitch:0,roll:0,localSimulation:false,velocity:SIMD3(3,5,0.2),angularVelocity:SIMD3(0.1,0.2,0.3))
        var moves=0;pool.onMove={_,_ in moves+=1}
        func sync(_ t:Double=0){pool.synchronize([source],excluding:nil,near:source.position,promoteNear:source.position,delta:0,now:t)}
        func shove(){pool.shove(body:pool.bodyID(source.id)!,direction:SIMD2(1,0),point:SIMD3(1,10,-2),speed:1.4)}
        sync();shove()
        check(pool.snapshot(source.id)?.dynamic==false && moves==0,"A replica acquired local press/nearby physics")
        check(pool.snapshot(source.id)?.position==source.position,"An actual network motion pose was floor-aligned")
        source.localSimulation=true;sync(100)
        check(pool.snapshot(source.id)?.dynamic==true,"Eligible nearest owner did not promote")
        let initial=pool.snapshot(source.id)!
        check(simd_distance(initial.velocity,source.velocity!)<0.000001 && simd_distance(initial.angularVelocity,source.angularVelocity!)<0.000001,
              "Incoming network momentum was lost or axes changed on promotion")
        for _ in 0..<12 {pool.beforeStep(delta:1/60);check(world.step(),"Network parked step failed");pool.afterStep(delta:1/60)}
        let current=pool.snapshot(source.id)!
        source.localSimulation=false;sync(300)
        let released=pool.snapshot(source.id)!
        check(!released.dynamic && simd_distance(released.position,current.position)<0.000001,"Authority loss rewound the actual body to an old source pose")
        shove();check(pool.snapshot(source.id)?.dynamic==false,"A revoked owner reacquired physics through shove")
        source.localSimulation=true;sync(400)
        let resumed=pool.snapshot(source.id)!
        check(resumed.dynamic && simd_distance(resumed.position,current.position)<0.000001,"Ownership resumption lost its preserved body pose")
        check(simd_distance(resumed.velocity,current.velocity)<0.000001 && simd_distance(resumed.angularVelocity,current.angularVelocity)<0.000001,
              "A temporary queue/authority gap zeroed parked momentum")
        source = .init(id:source.id,code:source.code,position:source.position+SIMD3(20,0,0),heading:0,pitch:0,roll:0,
            localSimulation:false,velocity:SIMD3(-4,2,1),angularVelocity:SIMD3(0.3,-0.2,0.1));sync(500)
        check(pool.snapshot(source.id)?.dynamic==false && simd_distance(pool.snapshot(source.id)!.position,source.position)<0.000001,
              "A new authoritative remote pose did not replace local prediction")
        source.localSimulation=true;sync(600)
        check(simd_distance(pool.snapshot(source.id)!.velocity,source.velocity!)<0.000001 &&
              simd_distance(pool.snapshot(source.id)!.angularVelocity,source.angularVelocity!)<0.000001,
              "Next syncer inherited stale momentum instead of the remote owner's actual motion")
        source.occupied=true;sync(700);shove()
        check(pool.snapshot(source.id)?.dynamic==false,"A driver handoff retained an unoccupied dynamic hull")
        pool.clear()
        source.occupied=false;source.localSimulation=false
        pool.park(source,linear:SIMD3(8,1,-2),angular:SIMD3(0.2,0.3,0.4))
        check(pool.snapshot(source.id)?.dynamic==false,"Explicit parking ignored a non-owner")
        source.localSimulation=true;sync(800)
        check(simd_distance(pool.bodyState(source.id)!.linearVelocity,SIMD3(8,1,-2))<0.000001,"Parked owner handoff lost actual exit velocity")
        pool.clear()
        let ordinary=NativeOtherVehicles.Pose(id:"ordinary",code:"900",position:SIMD3(1,2,10),heading:0,pitch:0.1,roll:0)
        pool.park(ordinary,linear:SIMD3(0.1,0,0))
        pool.synchronize([ordinary],excluding:nil,near:ordinary.position,promoteNear:SIMD3(100,0,10),delta:0,now:1000)
        check(pool.snapshot(ordinary.id)?.dynamic==false,"Ordinary distant parked body did not demote")
        pool.synchronize([ordinary],excluding:nil,near:ordinary.position,promoteNear:ordinary.position,delta:0,now:1200)
        check(pool.snapshot(ordinary.id)?.velocity == .zero,"Legacy handoff support changed ordinary rest re-promotion")
        pool.clear()
    }
    static func main() {
        checkNetworkOwnership()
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
        checkOfflineBlast(owner: "fixture-player")
        checkOfflineBlast(owner: nil)
        checkMovingTrafficBlast()
        print("PASS \(checks) actual Rapier contact, parked blast, and terminal damage checks; authored geometry, no retail or hardware claim")
    }
}
