// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import simd

/// Keep the locally owned pedestrian's committed seat and original car draw
/// geometry under the physical body lifetime, even in a remote driver's car.
/// This target snapshot grants no chassis mutation authority to a passenger.
final class NativeOwnedVehicleShotScene {
    typealias Matrix=simd_double4x4
    struct Owner:Equatable {
        let source:String,vehicle:String,body:UInt64,model:Int,skin:Int
        let actor:ObjectIdentifier,car:ObjectIdentifier
        var seat:Int=0
    }
    struct Vehicle {
        let mesh:NativeLocalShotMesh?
        let matrices:[Matrix],visible:[Bool],low:SIMD3<Double>,high:SIMD3<Double>
        let tyres:[NativeLocalShots.Tyre]
    }
    struct Snapshot {
        let owner:Owner,person:NativeLocalShots.Person,body:Matrix,vehicle:Vehicle
        func pendingCover(_ ray:NativeLocalShots.Ray)->NativeLocalShots.World? {
            guard vehicle.mesh==nil else{return nil}
            return NativeLocalShots.pendingVehicleCover(ray:ray,body:body,low:vehicle.low,high:vehicle.high).map{.unavailable($0)}
        }
        func hits(_ ray:NativeLocalShots.Ray)->[NativeLocalShots.Hit] {
            guard let mesh=vehicle.mesh,let spheres=person.posed else{return []}
            let identity=NativeLocalShots.OfflineVehicle.driven(id:owner.vehicle,body:owner.body)
            let occupant=NativeLocalShots.Occupant(id:person.id,spheres:spheres,offlineVehicle:identity)
            guard let hit=NativeLocalShots.vehicle(ray:ray,
                bounds:NativeLocalShots.bounds(ray:ray,body:body,low:vehicle.low,high:vehicle.high),
                target:.init(id:owner.vehicle,kind:3,offlineVehicle:identity),occupants:[occupant],hull:{
                    mesh.hit(ray:ray,body:body,matrices:vehicle.matrices,visible:vehicle.visible).map{
                        .init(distance:$0.distance,transparent:$0.transparent)
                    }
                }) else{return []}
            guard hit.target.kind != 1 else{return [hit]}
            let tyres=vehicle.tyres.map { tyre -> NativeLocalShots.Tyre in
                let at=body*SIMD4(tyre.center,1)
                return .init(index:tyre.index,center:SIMD3(at.x,at.y,at.z),radius:tyre.radius)
            }
            var target=hit.target
            target.wheel=NativeLocalShots.tyre(ray:ray,hullDistance:hit.distance,tyres:tyres)
            return [.init(distance:hit.distance,target:target)]
        }
    }
    private var owner:Owner?
    private var rider:(NativeLocalShots.Person,Matrix)?
    private var vehicle:Vehicle?
    func beginFrame(owner:Owner?) {self.owner=owner;rider=nil;vehicle=nil}
    func recordRider(_ person:NativeLocalShots.Person,body:Matrix,owner:Owner) {
        guard self.owner==owner else{return}
        rider=(person,body)
    }
    func recordVehicle(_ vehicle:Vehicle,owner:Owner) {
        guard self.owner==owner else{return}
        self.vehicle=vehicle
    }
    func snapshot(owner:Owner,currentBody:Matrix)->Snapshot? {
        guard self.owner==owner,let (person,previous)=rider,let vehicle,
              let live=NativeLocalShots.relocated(person,from:previous,to:currentBody),live.aimPoint != nil else{return nil}
        return .init(owner:owner,person:live,body:currentBody,vehicle:vehicle)
    }
}
