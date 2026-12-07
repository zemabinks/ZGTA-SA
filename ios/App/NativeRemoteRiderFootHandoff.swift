// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import simd

/// A presentation owner only. Network feet and heading remain authoritative;
/// a recent, observed normal door exit supplies the first on-foot visual pose.
final class NativeRemoteRiderFootHandoff {
    private struct Capture {
        let actor:NativeSkeletalActor,name:String
        let pose:NativeSkeletalActor.Pose,model:simd_float4x4,feet:SIMD3<Float>,at:Double
    }
    private struct Blend {
        let actor:NativeSkeletalActor,name:String,pose:NativeSkeletalActor.Pose
        let root:(turn:simd_quatf,place:SIMD3<Float>),feet:SIMD3<Float>,at:Double
    }
    private var pending:[String:Capture]=[:]
    private var active:[String:Blend]=[:]

    func reset(){pending.removeAll();active.removeAll()}
    func remove(_ id:String){pending[id]=nil;active[id]=nil}
    func retain(_ ids:Set<String>,at time:Double) {
        guard time.isFinite else{reset();return}
        pending=pending.filter{ids.contains($0.key) && Self.recent(time,$0.value.at,limit:0.5)}
        active=active.filter{ids.contains($0.key) && Self.recent(time,$0.value.at,limit:0.25)}
    }
    func observe(id:String,name:String,actor:NativeSkeletalActor,
        pose:NativeSkeletalActor.Pose,model:simd_float4x4,feet:SIMD3<Float>?,
        normalExit:Bool,alive:Bool,at time:Double) {
        remove(id)
        guard normalExit,alive,!id.isEmpty,!name.isEmpty,time.isFinite,
              let feet,Self.finite(feet),Self.valid(model) else{return}
        pending[id] = .init(actor:actor,name:name,pose:pose,model:model,feet:feet,at:time)
    }
    func pose(id:String,name:String,actor:NativeSkeletalActor,library:NativeSkeletalAnimationLibrary,
        frame:NativeFootAnimation.Frame,feet:SIMD3<Float>,heading:Float,allow:Bool,at time:Double)->NativeSkeletalActor.Pose {
        if !allow || !time.isFinite || !heading.isFinite || !Self.finite(feet) {remove(id)}
        if let source=pending.removeValue(forKey:id),allow,time.isFinite,heading.isFinite,Self.finite(feet),
           source.name==name,(source.actor === actor || source.actor.matchesRig(actor)),
           Self.recent(time,source.at,limit:0.5),simd_distance(feet,source.feet)<2,
           let root=actor.footRootPose(fromRider:source.pose,model:source.model,
               feet:feet,heading:heading,library:library),Self.finite(root.place),
           (0..<4).allSatisfy({root.turn.vector[$0].isFinite}) {
            active[id] = .init(actor:actor,name:name,pose:source.pose,root:root,feet:feet,at:time)
        }
        var previous:NativeSkeletalActor.Pose?,root:(turn:simd_quatf,place:SIMD3<Float>)?,transition:Float=1
        if let blend=active[id] {
            if allow,blend.name==name,(blend.actor === actor || blend.actor.matchesRig(actor)),
               Self.recent(time,blend.at,limit:0.25),simd_distance(feet,blend.feet)<2 {
                previous=blend.pose;root=blend.root;transition=Float((time-blend.at)/0.25)
            } else {active[id]=nil}
        }
        return actor.originalPose(blends:frame.blends,library:library,aim:frame.aim,hiddenBones:frame.hiddenBones,
            previous:previous,transition:transition,previousRoot:root,
            figurePitch:frame.figurePitch,figureRoll:frame.figureRoll,legBend:frame.legBend)
    }
    private static func recent(_ time:Double,_ start:Double,limit:Double)->Bool {
        let age=time-start
        return age.isFinite && age>=0 && age<limit
    }
    private static func finite(_ value:SIMD3<Float>)->Bool{(0..<3).allSatisfy{value[$0].isFinite}}
    private static func valid(_ value:simd_float4x4)->Bool {
        let determinant=simd_determinant(value)
        return determinant.isFinite && abs(determinant)>0.000001 &&
            abs(value.columns.0.w)<0.000001 && abs(value.columns.1.w)<0.000001 &&
            abs(value.columns.2.w)<0.000001 && abs(value.columns.3.w-1)<0.000001 &&
            (0..<4).allSatisfy{c in (0..<4).allSatisfy{value[c][$0].isFinite}}
    }
}
