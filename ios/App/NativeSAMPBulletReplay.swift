// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import simd

/// A forwarded206 is a shot, not a health setter. Resolve its entity-relative
/// endpoint against the native victim's committed original body and cover.
/// Shotgun spread, non-lag-compensated firing and special seated activities
/// need their own replay paths; a guessed pellet count or capsule is not a hit.
enum NativeSAMPBulletReplay {
    static let singleBulletWeapons = Set([22,23,24,28,29,30,31,32,33,34,38])
    struct VehicleOwner:Equatable {
        let id:UInt16,body:UInt64,model:Int,installation:String
    }
    struct VehicleHit {
        let owner:VehicleOwner,shooter:UInt16,weapon:Int,intensity:Double,wheel:Int?
    }
    struct Hit {
        let shooter:UInt16,weapon:Int,body:Int,amount:Float
        let origin:SIMD3<Double>
        var reaction:NativeOriginalWorldVitals.Hit {
            .init(damage:Double(amount),weapon:weapon,source:String(shooter),point:origin,piece:body)
        }
    }
    static func player(_ remote:NativeSAMPCombatSync.Remote<NativeSAMPCombatSync.Bullet>,
                       localID:UInt16,root:SIMD3<Float>,person:NativeLocalShots.Person,
                       intensity:Float,contacts:((NativeLocalShots.Ray)->[NativeLocalShots.Hit])?=nil,
                       world:(NativeLocalShots.Ray)->NativeLocalShots.World)->Hit? {
        let shot=remote.value
        guard localID != .max,remote.player != .max,remote.player != localID,
              shot.hitType == .player,shot.hitID == localID,
              singleBulletWeapons.contains(Int(shot.weapon)),
              intensity.isFinite,intensity>0,
              [root,shot.origin,shot.position,shot.offset].allSatisfy({NativeLocalShots.finite(SIMD3<Double>($0))}),
              let posed=person.posed,!posed.isEmpty,
              posed.allSatisfy({NativeLocalShots.finite($0.center) && $0.radius.isFinite && $0.radius>0 && (3...9).contains($0.piece)}) else{return nil}
        // The wire offset is relative to the CPed root, not native feet. Keep
        // the f32 addition boundary used by the legacy entity coordinates.
        let end=root+shot.offset,origin=SIMD3<Double>(shot.origin),toward=SIMD3<Double>(end)-origin
        let distance=simd_length(toward)
        guard distance.isFinite,distance>0 else{return nil}
        // A transmitted f32 contact can round just outside its original sphere.
        // Admit numerical endpoint error, without expanding the victim's body.
        let epsilon=Double(max(end.x.ulp,max(end.y.ulp,end.z.ulp)))*2+1e-6
        let ray=NativeLocalShots.Ray(origin:origin,direction:toward/distance,range:distance+epsilon,minimum:0)
        let selected:NativeLocalShots.Hit?
        if let contacts {
            selected=contacts(ray).filter{$0.distance.isFinite && $0.distance>=0 && $0.distance<=ray.range}
                .min(by:{$0.distance<$1.distance})
        }else{selected=NativeLocalShots.personHit(ray:ray,person:person)}
        guard let contact=selected,contact.target.kind==1,contact.target.id==person.id,
              let body=contact.target.piece,(3...9).contains(body) else{return nil}
        switch world(ray) {
        case .clear:break
        case .hit(let at),.unavailable(let at):
            guard at.isFinite,at>contact.distance+epsilon else{return nil}
        }
        let amount=intensity*0.33
        guard amount.isFinite,amount>0,amount<=10000 else{return nil}
        return .init(shooter:remote.player,weapon:Int(shot.weapon),body:body,amount:amount,origin:origin)
    }

    /// An inside-car CPed is placed at the original seat dummy in the vehicle
    /// matrix. Animated toe/exit feet do not supply this protocol root.
    static func seatedRoot(vehicle:simd_float4x4,seat:SIMD3<Float>)->SIMD3<Float>? {
        guard NativeLocalShots.finite(SIMD3<Double>(seat)),
              (0..<4).allSatisfy({i in (0..<4).allSatisfy({vehicle[i][$0].isFinite})}) else{return nil}
        let at=vehicle*SIMD4(seat,1),point=SIMD3(at.x,at.y,at.z)
        return NativeLocalShots.finite(SIMD3<Double>(point)) ? point:nil
    }

    /// Vehicle sync is owned by its driver. A wire claim alone must not reduce
    /// its health: replay against the committed original hull, before cover.
    /// The caller retains the physical/resource lifetime through application.
    static func vehicle(_ remote:NativeSAMPCombatSync.Remote<NativeSAMPCombatSync.Bullet>,
                        localID:UInt16,owner:VehicleOwner,root:SIMD3<Float>,intensity:Float,
                        contacts:(NativeLocalShots.Ray)->[NativeLocalShots.Hit],
                        world:(NativeLocalShots.Ray)->NativeLocalShots.World)->VehicleHit? {
        let shot=remote.value
        guard localID != .max,remote.player != .max,remote.player != localID,owner.id != .max,
              shot.hitType == .vehicle,shot.hitID==owner.id,
              singleBulletWeapons.contains(Int(shot.weapon)),intensity.isFinite,intensity>0,intensity<=10000,
              [root,shot.origin,shot.position,shot.offset].allSatisfy({NativeLocalShots.finite(SIMD3<Double>($0))}) else{return nil}
        let end=root+shot.offset,origin=SIMD3<Double>(shot.origin),toward=SIMD3<Double>(end)-origin
        let distance=simd_length(toward)
        guard distance.isFinite,distance>0 else{return nil}
        let epsilon=Double(max(end.x.ulp,max(end.y.ulp,end.z.ulp)))*2+1e-6
        let ray=NativeLocalShots.Ray(origin:origin,direction:toward/distance,range:distance+epsilon,minimum:0)
        guard let contact=contacts(ray).filter({$0.distance.isFinite && $0.distance>=0 && $0.distance<=ray.range})
                .min(by:{$0.distance<$1.distance}),
              contact.target.kind==3,contact.target.id==String(owner.id),
              contact.target.offlineVehicle == .driven(id:String(owner.id),body:owner.body),
              contact.target.wheel.map({(0...3).contains($0)}) ?? true else{return nil}
        switch world(ray) {
        case .clear:break
        case .hit(let at),.unavailable(let at):
            guard at.isFinite,at>contact.distance+epsilon else{return nil}
        }
        return .init(owner:owner,shooter:remote.player,weapon:Int(shot.weapon),intensity:Double(intensity),wheel:contact.target.wheel)
    }
}
