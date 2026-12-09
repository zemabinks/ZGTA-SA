// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

private struct Failure:Error {let message:String}
private var checks=0
private func near(_ a:Double,_ b:Double,_ label:String)throws {
    checks+=1
    if !a.isFinite || abs(a-b)>1e-10 {throw Failure(message:label+": \(a) expected \(b)")}
}
private final class Admission {
    struct Motion {var jump:Double=0}
    final class Animator {var originalJumpHorizontalSpeed:Double=5}
    var usesClassicPlayerMovement=true
    let animator=Animator()
    func force()->Double {
        var motion=Motion();var jumping=false
        // ACTUAL_JUMP_FORCE
        _=jumping
        return motion.jump
    }
    func target(jumping:Bool)->Double? {
        return /* ACTUAL_JUMP_TARGET */
    }
}
@main enum OriginalJumpBody {
    static func main() {
        do {
            let owner=Admission()
            try near(owner.force(),6.103383377194405,"original player jump default")
            try near(owner.target(jumping:true) ?? -1,5.026315897703171,"original player horizontal default")
            try near(owner.target(jumping:false) ?? -1,-1,"non-launch acquired original target")
            owner.usesClassicPlayerMovement=false
            try near(owner.force(),6.07,"browser jump impulse changed")
            try near(owner.target(jumping:true) ?? -1,-1,"browser acquired original target")
            // Independent stock case2 table: Float32 coefficients, fat's
            // argument store, final force store and velocity-vector division.
            // These are numeric source witnesses, not captured trajectories.
            let rows:[(Float,Float,Double,Double,[Double])]=[
                (0,0,1.005263157973164,6.103383377194405,[5.026315897703171,8.544737100601196,11.057894676923752]),
                (200,50,1,6.071428582072258,[5.000000074505806,8.500000089406967,10.999999940395355]),
                (0,1000,0.8999999985098839,5.464285612106323,[4.500000178813934,7.6499998569488525,9.89999994635582]),
                (1000,0,0.8052631549929318,4.889097809791565,[4.026315733790398,6.844736635684967,8.85789468884468]),
                (1000,50,0.800000011920929,4.857143014669418,[4.000000283122063,6.800000369548798,8.799999952316284]),
                (1000,1000,0.800000011920929,4.857143014669418,[4.000000283122063,6.800000369548798,8.799999952316284]),
                (600,500,0.8526315767514079,5.176691710948944,[4.263157770037651,7.24736824631691,9.37894731760025])
            ]
            for(fat,muscle,modifier,vertical,horizontal)in rows {
                guard let profile=NativeOriginalJumpProfile(fat:fat,muscle:muscle)else{throw Failure(message:"valid body stats rejected")}
                try near(profile.modifier,modifier,"body multiplier")
                try near(profile.verticalVelocity,vertical,"force/mass Float32 boundary")
                for(base,expected)in zip([5.0,8.5,11],horizontal) {
                    try near(profile.horizontalVelocity(unmodified:base),expected,"horizontal Float32 boundary")
                }
            }
            for invalid in [Float.nan,.infinity,-1,1001] {
                checks+=1;if NativeOriginalJumpProfile(fat:invalid,muscle:0) != nil {throw Failure(message:"invalid fat accepted")}
                checks+=1;if NativeOriginalJumpProfile(fat:0,muscle:invalid) != nil {throw Failure(message:"invalid muscle accepted")}
            }
            for invalid in [Double.nan,.infinity,-1,Double.greatestFiniteMagnitude] {
                try near(NativeOriginalJumpProfile.initial.horizontalVelocity(unmodified:invalid),0,"invalid target escaped")
            }
            print("PASS original jump body: \(checks) checks; no full stat progression or trajectory claim")
        }catch{print("FAIL original jump body: \(error)");exit(42)}
    }
}
