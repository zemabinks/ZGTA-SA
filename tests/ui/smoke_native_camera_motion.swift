import Foundation
import simd

// Only rendering dependencies unrelated to this actual camera call are spies.
final class CameraMotionHarness {
    final class Flight {var chuting=false,flying=false,state=0}
    final class Swim {var hauled:Int?}
    let gameCamera:NativeGameCamera
    let personalFlight=Flight(),swimController=Swim()
    var gameCameraFrame:NativeGameCamera.Frame?
    var camera=SIMD3<Float>.zero,actorHeading:Float=0
    var equippedWeapon=0,aiming=false,crouching=true,climb:Int?
    struct WeaponDefinition { var aims:Bool;var arm=false }
    var footWeaponDefinitions:[Int:WeaponDefinition]=[:]
    var health=100,driving=false
    var legacySpectating=false,characterActive=true
    var swimming:Bool {false}
    // ACTUAL_RENDERER_AIM_PREDICATES
    var cameraLookDirection:String?
    var lastFootVelocity=SIMD3<Double>.zero
    var character:NativeCharacterController?
    // Actual renderer publication getter, backed by the complete native
    // coordinator and real motor/physics used below. Other camera owners
    // stay explicit inactive boundaries in this on-foot fixture.
    // ACTUAL_RENDERER_PRESENTATION
    // ACTUAL_RENDERER_CURRENT_VELOCITY
    init(data:Data)throws {gameCamera=try NativeGameCamera(data:data);gameCamera.setDirection(heading:0,pitch:0)}
    func render(step:Double)->NativeGameCamera.Frame {
        // ACTUAL_RENDERER_CAMERA_CALL
        return gameCameraFrame!
    }
}

@main struct CameraMotionCheck {
    static var checks=0
    static func check(_ value:Bool,_ reason:String){
        checks+=1
        if !value {FileHandle.standardError.write(Data(("FAIL camera motion: "+reason+"\n").utf8));exit(1)}
    }
    static func main() throws {
        let data=try Data(contentsOf:URL(fileURLWithPath:CommandLine.arguments[1]))
        var results:[[String:Any]]=[]
        for hz in [15,30,60,120,144,0] {
            let world=SwiftRapierWorld()!,motor=NativeCharacterController(world:world)!
            let floor=world.addBox(halfExtents:SIMD3(100,0.1,100),position:SIMD3(0,-0.1,0))!
            world.setColliderGroups(floor,collision:0x0087ffff,solver:0xffffffff)
            motor.reset(feet:SIMD3(0,0,0.03),grounded:true)
            let fixed=try CameraMotionHarness(data:data),legacy=try NativeGameCamera(data:data)
            fixed.character=motor
            legacy.setDirection(heading:0,pitch:0)
            var clock=NativeGameFrameClock();_=clock.advance(timestamp:0,active:true)
            let pattern=hz==0 ? [1.0/144,1.0/30,1.0/120,1.0/15,1.0/60]:[1.0/Double(hz)]
            var t=0.0,frames=0,newZ:[Float]=[],oldZ:[Float]=[],last=SIMD3<Float>.zero,repeated=0
            while t<6-1e-8 {
                let dt=min(pattern[frames%pattern.count],6-t);t+=dt;frames+=1
                let timing=clock.advance(timestamp:t,active:true)
                for step in timing.steps {_=motor.update(delta:step,displacement:SIMD3(Float(step),0,0),geometryReady:true)}
                let pose=motor.state.feet
                if pose==last {repeated+=1};last=pose
                fixed.camera=pose;fixed.lastFootVelocity=motor.stepVelocity
                for step in timing.steps {
                    let actual=fixed.render(step:step)
                    let old=legacy.followFoot(.init(position:pose,crouching:true),delta:Float(step))!
                    check(actual.source.x.isFinite && actual.source.y.isFinite && actual.source.z.isFinite,"nonfinite camera")
                    if t>5 {
                        newZ.append(actual.source.z-pose.z);oldZ.append(old.source.z-pose.z)
                        check(abs(actual.source.z-pose.z-1.4)<0.00002,"repeated fixed pose changed moving crouch height at \(hz)Hz")
                    }
                }
            }
            check(abs(motor.stepVelocity.x-1)<0.00005,"test did not measure committed motor velocity")
            if hz>=120 {check(repeated>0,"high-rate case did not include no-tick frames")}
            if hz != 60 {check(oldZ.contains{abs($0-1.4)>0.05},"legacy path did not reproduce cadence-dependent crouch depression")}
            results.append(["displayHz":hz==0 ? "jitter":String(hz),"frames":frames,"repeatedPoses":repeated,
                            "legacyHeightMin":oldZ.min()!,"legacyHeightMax":oldZ.max()!,
                            "fixedHeightMin":newZ.min()!,"fixedHeightMax":newZ.max()!])
            // Standing still must use actual blocked/resting motion, not held input.
            for _ in 0..<120 {
                _=motor.update(delta:1/60,displacement:.zero,geometryReady:true)
                fixed.camera=motor.state.feet;fixed.lastFootVelocity=motor.stepVelocity
                _=fixed.render(step:1/60)
            }
            check(abs(fixed.gameCameraFrame!.source.z-fixed.camera.z-0.9)<0.00003,"stationary crouch failed to settle")
            // A zero-tick resumed display retains the last physical movement state.
            _=motor.update(delta:1/60,displacement:SIMD3(1.0/60,0,0),geometryReady:true)
            fixed.lastFootVelocity=motor.stepVelocity;fixed.camera=motor.state.feet
            fixed.gameCamera.resetFoot(heading:0,pitch:0)
            check(abs(fixed.render(step:0).source.z-fixed.camera.z-1.4)<0.00003,"reset discarded current committed motion")
            motor.reset(feet:SIMD3(0,0,0.03),grounded:true)
            fixed.lastFootVelocity=motor.stepVelocity;fixed.camera=motor.state.feet
            fixed.gameCamera.resetFoot(heading:0,pitch:0)
            check(abs(fixed.render(step:0).source.z-fixed.camera.z-0.9)<0.00003,"teleport retained obsolete camera motion")
            _=motor.update(delta:1/60,displacement:SIMD3(1.0/60,0,0),geometryReady:true)
            let committed=motor.stepVelocity
            _=motor.update(delta:1/60,displacement:SIMD3(1.0/60,0,0),geometryReady:false)
            check(motor.stepVelocity==committed && fixed.currentFootVelocity == .zero,"streaming suspension destroyed momentum or exported movement")
            fixed.camera=motor.state.feet;fixed.gameCamera.resetFoot(heading:0,pitch:0)
            check(abs(fixed.render(step:0).source.z-fixed.camera.z-0.9)<0.00003,"unavailable movement retained moving-camera stance")
        }
        // Installed original worlds must use the same three ordinary zooms
        // as the owner-supplied browser table, not a legacy custom distance.
        for zoom in 1...3 {
            for hz in [15,30,60,120] {
                let installed=NativeGameCamera(persistViews:false)
                installed.setInstalledWorldProfile(true)
                let browser=try NativeGameCamera(data:data)
                for camera in [installed,browser] {
                    camera.setFootZoom(zoom);camera.resetFoot(heading:0,pitch:0)
                }
                let feet=SIMD3<Float>(2046,-1613,12.4)
                let idle=NativeGameCamera.Foot(position:feet,planarSpeed:0)
                let expected:Float=[1.45,3.5,5.6][zoom-1]
                for step in [Float(0),1/Float(hz)] {
                    let a=installed.followFoot(idle,delta:step)!,b=browser.followFoot(idle,delta:step)!
                    check(abs((feet.y-a.source.y)-expected)<0.0002,"Installed zoom disagrees with original clear-space range")
                    check(simd_distance(a.source,b.source)<0.0002 && simd_distance(a.target,b.target)<0.0002,
                          "Installed on-foot view diverges from owner browser zoom at \(hz)Hz")
                }
            }
        }
        // Nil/invalid hints preserve the archived camera path exactly.
        for invalid:Float? in [nil,-1,.nan,.infinity] {
            let a=try NativeGameCamera(data:data),b=try NativeGameCamera(data:data)
            for i in 0..<120 {
                let p=SIMD3<Float>(Float(i)/60,0,0)
                let actual=a.followFoot(.init(position:p,crouching:true,planarSpeed:invalid),delta:1/60)!
                let expected=b.followFoot(.init(position:p,crouching:true),delta:1/60)!
                check(actual.source==expected.source && actual.target==expected.target,"invalid hint changed archived contract")
            }
        }
        for hz in [30, 60, 120] {
            let installed = NativeGameCamera(persistViews: false)
            let feet = SIMD3<Float>(2046, -1613, 12.4)
            let idle = NativeGameCamera.Foot(position: feet, planarSpeed: 0)
            check(installed.followFoot(idle, delta: 0) == nil, "untuned camera unexpectedly owned the view")
            installed.setInstalledWorldProfile(true)
            installed.resetFoot(heading: 0.8, pitch: -0.12)
            let glance = installed.followFoot(idle, delta: 0, look: "behind")!
            check(abs(installed.radarHeading - 0.8) < 0.001 && cos(glance.heading - installed.radarHeading) < -0.99,
                  "Looking behind on foot rotated the gameplay radar")
            installed.resetFoot(heading: 0, pitch: 0)
            let normal = installed.followFoot(idle, delta: 0)!
            check(installed.hasFootProfile && !installed.isLoaded && abs(normal.source.y - feet.y + 3.5) < 0.001,
                  "installed foot profile lost the middle camera distance")
            var aim = idle
            aim.aiming = true
            aim.weapon = 22
            var frame = normal
            for _ in 0..<hz {
                frame = installed.followFoot(aim, delta: 1 / Float(hz))!
            }
            check(frame.source.x > feet.x + 0.19 && abs(frame.source.y - feet.y + 2.6) < 0.002 && frame.source.y > normal.source.y,
                  "installed aim remained centred or too far behind")
            check(frame.aimSource != nil && frame.target.x == frame.source.x && !frame.hidesPlayer,
                  "third-person installed aim lacks its real forward ray")
            installed.trace = { _, direction, distance in direction.y < -0.5 && distance > 0.8 ? 0.8 : nil }
            let occluded = installed.followFoot(aim, delta: 1 / Float(hz))!
            check(occluded.source.y > feet.y - 0.7 && occluded.source.y < feet.y,
                  "installed aiming camera crossed authored collision")
            installed.trace = nil
            _ = installed.followFoot(idle, delta: 1 / Float(hz))
            for _ in 0..<hz { frame = installed.followFoot(idle, delta: 1 / Float(hz))! }
            check(frame.aimSource == nil && abs(frame.source.x - feet.x) < 0.001,
                  "installed aim shoulder or ray survived release")
            let hosted = try NativeGameCamera(data: data)
            installed.resetFoot(heading: 0, pitch: 0)
            hosted.resetFoot(heading: 0, pitch: 0)
            var scoped = idle
            scoped.weapon = 34
            scoped.aiming = true
            scoped.sight = installed.sightForWeapon(scoped.weapon)
            check(scoped.sight == "scope" && installed.sightForWeapon(33) == nil,
                  "installed sniper and country rifle must use separate camera modes")
            let scope = installed.followFoot(scoped, delta: 0)!
            let baseline = hosted.followFoot(scoped, delta: 0)!
            check(scope.hidesPlayer && scope.source == baseline.source && scope.verticalFov == baseline.verticalFov,
                  "installed scope needs the same eye and initial zoom without a camera download")
            for _ in 0..<30 {
                installed.zoomSight(-2)
                hosted.zoomSight(-2)
            }
            var reference = baseline
            for _ in 0..<(2 * hz) {
                frame = installed.followFoot(scoped, delta: 1 / Float(hz))!
                reference = hosted.followFoot(scoped, delta: 1 / Float(hz))!
            }
            check(frame.hidesPlayer && frame.verticalFov < scope.verticalFov / 2 &&
                  abs(frame.verticalFov - reference.verticalFov) < 0.001, "installed scope zoom diverged from the configured view")
            scoped.aiming = false
            check(!installed.followFoot(scoped, delta: 1 / Float(hz))!.hidesPlayer,
                  "scope stayed active after aim release")
            installed.lookAnalog(x: 0, y: 0.7, delta: 1 / Float(hz))
            check(abs(installed.pitch) > 0.0001, "installed look input ignored camera pitch")
            installed.resetFoot(heading: 0, pitch: 0)
            var canopy = idle
            canopy.parachuting = true
            canopy.deployedCanopy = true
            for _ in 0..<(3 * hz) { frame = installed.followFoot(canopy, delta: 1 / Float(hz))! }
            check(frame.target.z > feet.z + 3.9 && simd_distance(frame.source, frame.target) > 9,
                  "installed canopy remained outside the walking camera")
            for _ in 0..<(5 * hz) { frame = installed.followFoot(idle, delta: 1 / Float(hz))! }
            check(simd_distance(frame.source, normal.source) < 0.01, "landing retained the canopy view")

            let car = NativeGameCamera.Vehicle(position: feet, forward: SIMD3(0, 1, 0), right: SIMD3(1, 0, 0),
                bounds: .init(maxX: 1, minY: -2.2, maxZ: 1), heightAboveRoad: 0.4, eye: SIMD3(-0.38, 0, 0.5))
            installed.beginVehicle()
            let step = 1 / Float(hz)
            var sources: [SIMD3<Float>] = []
            for view in 1...6 {
                installed.setVehicleView(view)
                for _ in 0..<(2 * hz) { frame = installed.followVehicle(car, delta: step)! }
                check(frame.source.x.isFinite && frame.source.y.isFinite && frame.source.z.isFinite &&
                      simd_distance(frame.source, frame.target) > 0.1, "invalid installed vehicle view \(view)")
                sources.append(frame.source)
                check(abs(frame.heading - installed.radarHeading) < 0.001, "Vehicle radar lost its forward view")
                if view < 6 {
                    let rear = installed.followVehicle(car, delta: step, look: "behind")!
                    check(cos(rear.heading - installed.radarHeading) < -0.97, "Rear glance flipped the vehicle radar")
                }
            }
            check(Set(sources).count == 6, "multiple installed vehicle views share a fallback")
            installed.setVehicleView(2)
            installed.beginVehicle()
            let behind = installed.followVehicle(car, delta: step)!
            installed.lookTouch(x: 64, y: 0, driving: true)
            let rotated = installed.followVehicle(car, delta: step)!
            check(abs(rotated.source.x - behind.source.x) > 0.1, "installed car ignored drag to orbit")
            installed.unavailableDistance = { _, _, _ in 2.5 }
            let boundary = installed.followVehicle(car, delta: step)!
            check(simd_distance(boundary.source, boundary.target) <= 2.201, "installed car camera crossed missing map")
            installed.trace = { _, _, _ in 1.5 }
            let wall = installed.followVehicle(car, delta: step)!
            check(simd_distance(wall.source, wall.target) <= 1.201, "installed car camera crossed a wall")
            installed.setInstalledWorldProfile(false)
            check(installed.followFoot(idle, delta: 0) == nil, "installed camera survived scene teardown")
            check(installed.followVehicle(car, delta: 0) == nil, "installed car profile survived scene teardown")
        }
        let shaken=try NativeGameCamera(data:data),normal=try NativeGameCamera(data:data)
        let vehicle=NativeGameCamera.Vehicle(position:SIMD3(0,0,1),forward:SIMD3(0,1,0),right:SIMD3(1,0,0),
            bounds:.init(maxX:1,minY:-2,maxZ:1.5))
        _=shaken.followVehicle(vehicle,delta:1/60,nowMilliseconds:1000,random:{0.9})
        _=normal.followVehicle(vehicle,delta:1/60,nowMilliseconds:1000,random:{0.9})
        shaken.shake(at:SIMD3(0,0,1),strength:0.6,nowMilliseconds:1000)
        let before=shaken.followVehicle(vehicle,delta:1/60,nowMilliseconds:1016,random:{0.9})!
        let expectedBefore=normal.followVehicle(vehicle,delta:1/60,nowMilliseconds:1016,random:{0.9})!
        check(before.source != expectedBefore.source,"shake reset fixture did not start an effect")
        shaken.cancelShake()
        let after=shaken.followVehicle(vehicle,delta:1/60,nowMilliseconds:1033,random:{preconditionFailure("old shake consumed randomness after world reset")})!
        let expectedAfter=normal.followVehicle(vehicle,delta:1/60,nowMilliseconds:1033,random:{0.9})!
        check(after.source==expectedAfter.source && after.target==expectedAfter.target,"previous peer camera shake survived world reset")
        let report:[String:Any]=["pass":true,"checks":checks,"cases":results,
                                "scope":"Native motor/render ownership; original retail-runtime parity remains unverified"]
        print(String(data:try JSONSerialization.data(withJSONObject:report,options:[.sortedKeys]),encoding:.utf8)!)
    }
}
