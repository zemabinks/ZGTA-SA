// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import simd
import ZGTARapier

@main enum PointVelocityGate {
    static var checks=0
    static func check(_ condition:Bool,_ message:String) {
        checks += 1;precondition(condition,message)
    }
    static func near(_ value:SIMD3<Float>?,_ expected:SIMD3<Float>,_ label:String) {
        check(value != nil,label+" missing velocity")
        check(simd_distance(value!,expected)<0.0001,label+" used an incorrect coordinate/COM: \(value!)")
    }
    static func main() {
        let world=SwiftRapierWorld(gravity:.zero)!
        let body=world.addBody(position:SIMD3(10,20,30),
            rotation:simd_quatf(angle:Float.pi/2,axis:SIMD3(0,0,1)),
            mass:.init(value:2,centre:SIMD3(1,2,3),inertia:SIMD3(4,5,6)))!
        check(world.recomputeMassProperties(body),"Mass recomputation failed")
        check(world.setVelocities(body,linear:SIMD3(3,4,5),angular:SIMD3(0,0,2)),"Velocity setup failed")
        let before=world.bodyState(body)!,mass=world.mass(of:body)!
        // Rotating the local mass centre by90degrees around Z puts the world
        // centre at(8,21,33), which deliberately differs from body.position.
        near(world.velocity(at:SIMD3(8,21,33),of:body),SIMD3(3,4,5),"World centre")
        near(world.velocity(at:SIMD3(10,21,33),of:body),SIMD3(3,8,5),"World X offset")
        near(world.velocity(at:SIMD3(8,18,33),of:body),SIMD3(9,4,5),"World Y offset")
        near(world.velocity(at:SIMD3(8,21,43),of:body),SIMD3(3,4,5),"Rotation-axis offset")
        near(world.velocity(at:before.position,of:body),SIMD3(5,8,5),"Body origin is not COM")
        let after=world.bodyState(body)!
        check(before.position==after.position && before.rotation.vector==after.rotation.vector &&
            before.linearVelocity==after.linearVelocity && before.angularVelocity==after.angularVelocity,
            "Read-only point query changed pose or momentum")
        check(world.mass(of:body)==mass,"Read-only point query changed mass")
        check(world.velocity(at:.zero,of:0)==nil,"Unknown body accepted")
        for value in [Float.nan,Float.infinity,-Float.infinity] {
            check(world.velocity(at:SIMD3(value,0,0),of:body)==nil,"Nonfinite point accepted")
        }
        check(world.velocity(at:SIMD3(repeating:Float.greatestFiniteMagnitude),of:body)==nil,"Nonfinite result accepted")
        check(world.removeBody(body),"Body removal failed")
        check(world.velocity(at:.zero,of:body)==nil,"Removed body accepted")
        check(zgtaphys_body_velocity_at_point(nil,0,nil,nil)==0,"Null world accepted")
        let raw=zgtaphys_world_new(0,0,0)!
        defer {zgtaphys_world_free(raw)}
        let transform:[Float]=[0,0,0,0,0,0,1],properties:[Float]=[2,1,2,3,4,5,6]
        let id=zgtaphys_body_new(raw,1,transform,properties,0)
        check(id != 0,"Raw body setup failed")
        var point:[Float]=[1,2,3],output:[Float]=[19,23,29]
        check(zgtaphys_body_velocity_at_point(raw,id,nil,&output)==0 && output==[19,23,29],"Null input wrote output")
        check(zgtaphys_body_velocity_at_point(raw,id,&point,nil)==0,"Null output accepted")
        check(zgtaphys_body_velocity_at_point(raw,0,&point,&output)==0 && output==[19,23,29],"Unknown raw body wrote output")
        print("PASS \(checks) actual COM-aware point-velocity and read-only C/Swift boundary checks")
    }
}
