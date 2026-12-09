// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import simd

private enum Failure: Error { case failed(String) }
private var checks = 0
private func check(_ value: Bool, _ why: String) throws {
    checks += 1
    if !value { throw Failure.failed(why) }
}
private func near(_ a: Double, _ b: Double, _ why: String) throws {
    try check(a.isFinite && abs(a-b)<1e-7,why)
}
private func position(_ clip:String,_ time:Double)->SIMD2<Double> {
    guard clip == "swim/swim_under" else { return .zero }
    // Independently authored nonlinear root, not an original animation.
    return SIMD2(time*0.5,time<=0.5 ? time*4 : 2+(time-0.5)*2)
}
private func motor(_ original:Bool = true)->NativeSwimController {
    let c=NativeSwimController();c.usesOriginalStrokeControl=original
    c.enter(velocity:.zero,rising:0,depth:8);c.steer(sprint:1,pitch:0)
    return c
}

@main enum OriginalSwimRootSmoke {
    static func main() {
        do { try run() }
        catch { print("FAIL \(checks) \(error)");exit(2) }
    }
    static func run() throws {
        let a=NativeSwimAnimation(rootPosition:position,duration:{ _ in 1 })
        a.usesOriginalPlayerTiming=true
        _=a.update(delta:0.25,input:.init(state:5,pace:2))
        try check(a.rootVelocity != nil,"Original root interval was not sampled")
        try near(a.rootVelocity!.y,4,"First nonlinear root phase was averaged")
        try near(a.rootVelocity!.x,0.5,"Lateral authored root was discarded")
        _=a.update(delta:0.25,input:.init(state:5,pace:2))
        _=a.update(delta:0.25,input:.init(state:5,pace:2))
        try near(a.rootVelocity!.y,2,"Second nonlinear root phase was averaged")
        _=a.update(delta:0.25,input:.init(state:5,pace:2))
        _=a.update(delta:0.25,input:.init(state:5,pace:2))
        try near(a.rootVelocity!.y,8,"Restart invented backward root displacement")
        let before=a.rootVelocity!
        _=a.update(delta:0,input:.init(state:5,pace:1))
        try near(a.rootVelocity!.y,before.y,"Zero-time observation spent root movement")
        _=a.update(delta:0.1,input:.init(state:6,pace:1))
        try check(a.rootVelocity!.y>0,"Released stroke lost its fading root movement")
        _=a.update(delta:1,input:nil)
        try check(a.rootVelocity==nil,"Retired swim retained root velocity")
        let fallback=NativeSwimAnimation { _ in 1 }
        fallback.usesOriginalPlayerTiming=true
        _=fallback.update(delta:0.25,input:.init(state:5,pace:1))
        try check(fallback.rootVelocity==nil,"Missing original resource invented root motion")
        let hosted=NativeSwimAnimation(rootPosition:position,duration:{ _ in 1 })
        _=hosted.update(delta:0.25,input:.init(state:5,pace:2))
        try check(hosted.rootVelocity==nil,"Original root policy escaped into hosted mode")

        let fast=motor(),slow=motor()
        let f=fast.step(delta:0.02,depth:8,originalMoveVelocity:SIMD2(0,4))!
        let s=slow.step(delta:0.02,depth:8,originalMoveVelocity:SIMD2(0,1))!
        try check(simd_length(f.move)>simd_length(s.move),"Original resistance ignored its animation root interval")
        let right=motor(),left=motor()
        let r=right.step(delta:0.02,depth:8,heading:0,originalMoveVelocity:SIMD2(2,0))!
        let l=left.step(delta:0.02,depth:8,heading:0,originalMoveVelocity:SIMD2(-2,0))!
        try check(r.move.x>0 && l.move.x<0,"Original lateral root axes were reversed")
        try near(r.move.x,-l.move.x,"Lateral root magnitude was asymmetric")
        let bad=motor(),missing=motor()
        let b=bad.step(delta:0.02,depth:8,originalMoveVelocity:SIMD2(.nan,4))!
        let m=missing.step(delta:0.02,depth:8)!
        try near(simd_distance(b.move,m.move),0,"Invalid root poisoned or replaced fallback motion")
        let h1=motor(false),h2=motor(false)
        let x=h1.step(delta:0.02,depth:8,originalMoveVelocity:SIMD2(2,4))!
        let y=h2.step(delta:0.02,depth:8)!
        try near(simd_distance(x.move,y.move),0,"Hosted physics consumed original root input")

        var baseline:SIMD3<Double>?
        for schedule in [[1.0/15],[1.0/30],[1.0/60],[1.0/120],[1.0/144],[0.011,0.029,0.017,0.023]] {
            let animation=NativeSwimAnimation(rootPosition:position,duration:{ _ in 1 })
            animation.usesOriginalPlayerTiming=true
            let c=motor()
            var elapsed=0.0,carry=0.0,index=0,ticks=0,point=SIMD3<Double>.zero
            while elapsed<12-1e-10 {
                let dt=min(schedule[index % schedule.count],12-elapsed)
                elapsed+=dt;carry+=dt;index+=1
                while carry+1e-10>=1.0/60 {
                    carry-=1.0/60
                    let output=c.step(delta:1.0/60,depth:8,originalMoveVelocity:animation.rootVelocity)!
                    point+=output.move;point.y+=output.rise/60
                    _=animation.update(delta:1.0/60,input:.init(state:5,pace:ticks % 120 < 50 ? 1:2))
                    ticks+=1
                }
            }
            try check(ticks==720,"Display cadence changed root/motor tick count")
            if let baseline {try near(simd_distance(point,baseline),0,"Display cadence changed root-driven movement")}
            else {baseline=point}
        }

        if CommandLine.arguments.count>1 {
            let data=try Data(contentsOf:URL(fileURLWithPath:CommandLine.arguments[1]))
            guard let library=NativeSkeletalAnimationLibrary(data:data,requiresPedestrianRoot:false) else {throw Failure.failed("Owned CLP did not decode")}
            let clip="swim/swim_under",length=library.duration(of:"swim/swim_under")!
            let original=NativeSwimAnimation(rootPosition:{library.travel($0,at:$1)},duration:{library.duration(of:$0)})
            original.usesOriginalPlayerTiming=true
            var minimum=Double.infinity,maximum = -Double.infinity,previous=SIMD2<Double>.zero
            for index in 0..<90 {
                let frame=original.update(delta:1.0/60,input:.init(state:5,pace:1))
                let blend=frame.blends.first{$0.clip==clip}!
                let point=library.travel(clip,at:blend.time)
                let expected=(point-previous)*60*blend.weight
                try near(original.rootVelocity!.y,expected.y,"Actual owned root did not follow the playing clip")
                if blend.weight>0.99 {minimum=min(minimum,original.rootVelocity!.y);maximum=max(maximum,original.rootVelocity!.y)}
                previous=point
            }
            try check(length>1 && maximum-minimum>1,"Owned original phase audit became constant speed")
        }
        print("PASS \(checks) actual animation-root and resistance checks; device/retail trajectory verification separate")
    }
}
