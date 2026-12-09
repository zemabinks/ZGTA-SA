// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import simd

// Empty query space isolates force integration. Grounded is an initial
// condition; collision and real-app acceptance belong to separate gates.
private final class FreeQueries: NativeCharacterQueries {
    let walker:UInt64=1, probe:UInt64=2
    func setEnabled(_ collider:UInt64,_ enabled:Bool) {}
    func setTranslation(_ collider:UInt64,_ position:V) {}
    func intersections(center:V,halfHeight:Double,radius:Double,excludingCollider:UInt64?,excludingBody:UInt64?)->[NativeCharacterCollider] { [] }
    func contact(_ first:UInt64,_ second:UInt64,prediction:Double)->NativeCharacterContact? { nil }
    func movement(center:V,desired:V,excludingColliders:Set<UInt64>,excludingBodies:Set<UInt64>)->NativeCharacterMovement {
        .init(translation:desired,normals:[])
    }
    func ray(origin:V,distance:Double,groups:UInt32,excludingBodies:Set<UInt64>)->NativeCharacterHit? { nil }
    func castBall(origin:V,radius:Double,distance:Double,groups:UInt32,excludingColliders:Set<UInt64>,excludingBodies:Set<UInt64>,requireBody:Bool)->NativeCharacterHit? { nil }
    func project(_ collider:UInt64,point:V)->V? { nil }
}
private enum Failure:Error { case failed(String) }
private var checks=0
private func near(_ a:Double,_ b:Double,_ label:String)throws {
    checks+=1
    if !a.isFinite || abs(a-b)>1e-8 { throw Failure.failed(label+": \(a) expected \(b)") }
}

@main enum OriginalLaunchForces {
    static func main() {
        do {
            // Authored 6.07m/s impulse. Expected values were independently
            // calculated in legacy 50Hz force units (gravity .008, mass70,
            // air resistance .4/70), with force before position integration.
            // This table is not a measured retail trajectory.
            let rows:[(Double,Double)] = [
                (1/15,4.728125011454250), (1/30,5.397773333151490),
                (1/60,5.733532272104529), (1/120,5.901673514073150)
            ]
            for (dt,expected) in rows {
                for original in [true,false] {
                    let motor=NativeCharacterMotor(world:FreeQueries());motor.setActive(true);motor.stand()
                    var position=SIMD3<Double>(0,5,0)
                    motor.step(position:&position,displacement:.zero,jump:6.07,delta:dt,held:false,applyGravityOnLaunch:original)
                    let rising=original ? expected:6.07
                    try near(motor.rising,rising,"original launch gravity delivery")
                    try near(position.y,5+rising*dt,"launch moved before forces")
                }
            }
            for (gravity,expected) in [(0.0,6.066490758994195),(-20.0,6.399428078190267),(40.0,5.400552617723044)] {
                let m=NativeCharacterMotor(world:FreeQueries());m.setActive(true);m.stand()
                m.gravityAcceleration=gravity
                var p=SIMD3<Double>(0,5,0)
                m.step(position:&p,displacement:.zero,jump:6.07,delta:1/60,held:false,applyGravityOnLaunch:true)
                try near(m.rising,expected,"launch ignored active gravity")
            }
            let motor=NativeCharacterMotor(world:FreeQueries());motor.setActive(true);motor.stand()
            var position=SIMD3<Double>(0,5,0)
            motor.step(position:&position,displacement:.zero,jump:6.07,delta:1/60,held:false,applyGravityOnLaunch:true)
            motor.step(position:&position,displacement:.zero,jump:6.07,delta:1/60,held:false,applyGravityOnLaunch:true)
            try near(motor.rising,5.397421448412977,"airborne input replayed the launch impulse")
            for original in [false,true] {
                for override in [-2.0,0,2] {
                    let m=NativeCharacterMotor(world:FreeQueries());m.setActive(true);m.stand()
                    var p=SIMD3<Double>(0,5,0)
                    m.step(position:&p,displacement:.zero,jump:6.07,delta:1/60,held:false,verticalOverride:override,applyGravityOnLaunch:original)
                    try near(m.rising,override,"override inherited launch gravity")
                }
                let m=NativeCharacterMotor(world:FreeQueries());m.setActive(true);m.stand()
                var p=SIMD3<Double>(0,5,0)
                m.step(position:&p,displacement:.zero,jump:0,delta:1/60,held:false,applyGravityOnLaunch:original)
                try near(m.rising,0,"standing acquired launch gravity")
                m.step(position:&p,displacement:.zero,jump:6.07,delta:0,held:false,applyGravityOnLaunch:original)
                try near(m.rising,0,"zero-time launch acquired force")
            }
            print("PASS original launch forces: \(checks) checks; no retail trajectory or hardware claim")
        } catch { print("FAIL original launch forces: \(error)");exit(42) }
    }
}
