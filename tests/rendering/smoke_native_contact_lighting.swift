// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import simd

typealias V = SIMD3<Double>
typealias LightingLookup = (UInt64, Int?) -> UInt8?
final class QueryWorld {
    struct Hit {
        var distance: Float = 0.3
        var normal=SIMD3<Float>(0,1,0)
        var point=SIMD3<Float>(1,2,3)
        var body: UInt64? = 21
        var collider: UInt64 = 19
        var triangle: Int? = 7
        var surface=2,material=1,coarseSurface=2
    }
    var hit: Hit? = Hit()
    func raycast(origin: SIMD3<Float>, direction: SIMD3<Float>, distance: Float, excludingBody: UInt64) -> Hit? {hit}
    func velocity(at: SIMD3<Float>, of: UInt64) -> SIMD3<Float>? {SIMD3(0.5,0.25,-1)}
}
final class MetadataOwner {
    struct Surface {var lighting: UInt8}
    struct Metadata {var surface: Surface?}
    var value: UInt8? = 0
    var queries: [(UInt64,Int?)] = []
    func metadata(collider: UInt64, triangle: Int?) -> Metadata? {
        queries.append((collider,triangle))
        return value.map {Metadata(surface: .init(lighting:$0))}
    }
}
struct Section {let owner: MetadataOwner}
final class Driver {var collisionLighting: LightingLookup?}
final class RendererBinding {
    var groundVehicle: Driver? = Driver()
    var installedSectionCollision: Section?
    func bind() {
LITERAL_METADATA_BINDING
    }
}
func drivenRay(world: QueryWorld, collisionLighting: LightingLookup?, rigid: UInt64) -> NativeVehicleDynamics.RayHit? {
LITERAL_DRIVEN_RAY
    return cast(.zero,V(0,-1,0),1)
}
func unattendedRay(world: QueryWorld, collisionLighting: LightingLookup?, body: UInt64) -> NativeVehicleDynamics.RayHit? {
LITERAL_UNATTENDED_RAY
    return ray(.zero,V(0,-1,0),1)
}

@main enum ContactLightingSmoke {
    static var checks=0
    static func check(_ condition: Bool, _ label: String) {
        checks+=1;guard condition else {fatalError(label)}
    }
    static func compare(_ a: NativeVehicleDynamics.Output, _ b: NativeVehicleDynamics.Output) {
        check(a.linearVelocity==b.linearVelocity && a.angularVelocity==b.angularVelocity,"lighting changed physical forces")
        check(a.steering==b.steering && a.rearSteering==b.rearSteering && a.gear==b.gear,"lighting changed controls/transmission")
        for (x,y) in zip(a.wheels,b.wheels) {
            check(x.compression==y.compression && x.counts==y.counts && x.spin==y.spin && x.point==y.point && x.normal==y.normal,"lighting changed wheel physics")
        }
    }
    static func main() {
        let binding=RendererBinding(),first=MetadataOwner(),second=MetadataOwner(),world=QueryWorld()
        binding.bind()
        check(drivenRay(world:world,collisionLighting:binding.groundVehicle?.collisionLighting,rigid:1)?.lighting==nil,"missing section invented light")
        binding.installedSectionCollision=Section(owner:first)
        for byte: UInt8 in [0,1,15,16,128,255] {
            first.value=byte
            for hit in [drivenRay(world:world,collisionLighting:binding.groundVehicle?.collisionLighting,rigid:1),
                        unattendedRay(world:world,collisionLighting:binding.groundVehicle?.collisionLighting,body:1)] {
                check(hit?.lighting==byte,"COL byte was reclassified or zero treated as missing")
                check(hit?.distance==Double(world.hit!.distance) && hit?.surface==2 && hit?.material==1,"lighting changed existing road hit fields")
                check(hit?.surfaceVelocity==V(0.5,0.25,-1),"lighting changed moving surface velocity")
            }
        }
        check(first.queries.allSatisfy{$0.0==19 && $0.1==7},"lookup lost exact collider/triangle")
        second.value=0x5A;binding.installedSectionCollision=Section(owner:second)
        check(drivenRay(world:world,collisionLighting:binding.groundVehicle?.collisionLighting,rigid:1)?.lighting==0x5A,"section change retained previous owner")
        second.value=nil
        check(unattendedRay(world:world,collisionLighting:binding.groundVehicle?.collisionLighting,body:1)?.lighting==nil,"unowned collider retained stale light")
        world.hit=nil
        check(drivenRay(world:world,collisionLighting:binding.groundVehicle?.collisionLighting,rigid:1)==nil,"missing collision invented contact")

        let table=NativeVehicleDynamics.Table(model:400,values:[:])
        let wheels=[(true,true),(false,true),(true,false),(false,false)].map { front,left in
            NativeVehicleDynamics.WheelSpecification(centre:V(left ? -0.5:0.5,0,front ? -1:1),radius:0.3,front:front,left:left)
        }
        let config=NativeVehicleDynamics.Configuration(table:table,origin:0,wheels:wheels)
        let car=NativeVehicleDynamics(configuration:config,random:{0.37})!,control=NativeVehicleDynamics(configuration:config,random:{0.37})!
        let bikeConfig=NativeBikeDynamics.Configuration(table:table,origin:0,front:.init(at:V(0,1,0),radius:0.3),rear:.init(at:V(0,-1,0),radius:0.3),parameters:[:])
        let bike=NativeBikeDynamics(configuration:bikeConfig,random:{0.37})!,bikeControl=NativeBikeDynamics(configuration:bikeConfig,random:{0.37})!
        let body=NativeVehicleDynamics.BodyState(position:.zero,rotation:simd_quatd(angle:0,axis:V(0,1,0)),linearVelocity:V(1,0,-2),angularVelocity:.zero)
        let bytes:[UInt8]=[0xF0,0x0F,0,0xA5]
        var expected:[UInt8?]=Array(repeating:nil,count:4)
        for frame in 0..<18 {
            let airborne=frame%3==1,unknown=frame%3==2
            if !airborne {expected=unknown ? Array(repeating:nil,count:4):bytes.map(Optional.some)}
            func ray(lit: Bool)->(V,V,Double)->NativeVehicleDynamics.RayHit? {
                var index=0
                return { _,_,_ in
                    defer {index+=1}
                    if airborne {return nil}
                    return .init(distance:0.3,normal:V(0,1,0),surface:2,material:1,lighting:lit && !unknown ? bytes[index]:nil)
                }
            }
            var input=NativeVehicleDynamics.Input();input.steer=0.25;input.throttle=0.4
            let a=car.step(delta:1/60,input:input,body:body,raycast:ray(lit:true))
            let b=control.step(delta:1/60,input:input,body:body,raycast:ray(lit:false))
            compare(a,b);check(a.wheels.map(\.lighting)==expected,"car wheel light capture/airborne retention/unknown replacement failed")
            let c=bike.step(delta:1/60,input:input,body:body,raycast:ray(lit:true))
            let d=bikeControl.step(delta:1/60,input:input,body:body,raycast:ray(lit:false))
            compare(c,d);check(c.wheels.map(\.lighting)==expected,"bike wheel light capture/airborne retention/unknown replacement failed")
        }
        let fresh=NativeVehicleDynamics(configuration:config,random:{0.37})!
        check(fresh.step(delta:1/60,input:.init(),body:body,raycast:{_,_,_ in nil}).wheels.allSatisfy{$0.lighting==nil},"new vehicle inherited another body's stored light")
        let lit: (V,V,Double)->NativeVehicleDynamics.RayHit? = {_,_,_ in .init(distance:0.3,normal:V(0,1,0),lighting:255)}
        _=car.step(delta:1/60,input:.init(),body:body,raycast:lit)
        _=bike.step(delta:1/60,input:.init(),body:body,raycast:lit)
        car.resetSuspensionContacts();bike.resetSuspensionContacts()
        check(car.step(delta:1/60,input:.init(),body:body,raycast:{_,_,_ in nil}).wheels.allSatisfy{$0.lighting==nil},"car reset retained previous contact light")
        check(bike.step(delta:1/60,input:.init(),body:body,raycast:{_,_,_ in nil}).wheels.allSatisfy{$0.lighting==nil},"bike reset retained previous contact light")
        let cache=NativeVehicleLightingContacts(),worldOwner=NSObject(),asset=NSObject()
        let identity=matrix_identity_float4x4,stored:[UInt8?]=[0,15,240,255]
        let unknown: (NativeRemoteSuspension.Ray)->NativeRemoteSuspension.Contact = {_ in fatalError("Valid cached physical contacts requested geometry")}
        check(cache.samples(token:"car",world:worldOwner,asset:asset,pose:identity,physical:stored,configuration:nil,now:1,query:unknown)==stored,"Physical sample cache lost zero")
        check(cache.samples(token:"car",world:worldOwner,asset:asset,pose:identity,physical:[],configuration:nil,now:1.1,query:unknown)==stored,"Driver-to-parked transition lost lighting")
        check(cache.samples(token:"car",world:NSObject(),asset:asset,pose:identity,physical:[],configuration:nil,now:1.2,query:unknown).isEmpty,"New world borrowed cached lighting")
        _=cache.samples(token:"car",world:worldOwner,asset:asset,pose:identity,physical:stored,configuration:nil,now:2,query:unknown)
        check(cache.samples(token:"car",world:worldOwner,asset:NSObject(),pose:identity,physical:[],configuration:nil,now:2.1,query:unknown).isEmpty,"New resource borrowed cached lighting")
        print("{\"status\":\"PASS\",\"checks\":\(checks),\"scope\":\"literal metadata/ray bindings and actual car/bike solvers; authored query boundaries, no GPU/App/retail acceptance\"}")
    }
}
