// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import simd

/// A forwarded206 is a shot, not a health setter. Resolve its entity-relative
/// endpoint against the native victim's committed original body and cover.
/// Shotgun spread, non-lag-compensated firing and seated victims need their
/// respective replay paths; a guessed pellet count or capsule is not a hit.
enum NativeSAMPBulletReplay {
    static let singleBulletWeapons = Set([22,23,24,28,29,30,31,32,33,34,38])
    struct Hit {
        let shooter:UInt16,weapon:Int,body:Int,amount:Float
        let origin:SIMD3<Double>
        var reaction:NativeOriginalWorldVitals.Hit {
            .init(damage:Double(amount),weapon:weapon,source:String(shooter),point:origin,piece:body)
        }
    }
    static func player(_ remote:NativeSAMPCombatSync.Remote<NativeSAMPCombatSync.Bullet>,
                       localID:UInt16,root:SIMD3<Float>,person:NativeLocalShots.Person,
                       intensity:Float,world:(NativeLocalShots.Ray)->NativeLocalShots.World)->Hit? {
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
        guard let contact=NativeLocalShots.personHit(ray:ray,person:person),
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
}
