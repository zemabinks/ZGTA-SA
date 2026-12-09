// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

private enum Failure: Error { case failed(String) }
private var checks = 0
private func check(_ value: Bool, _ why: String) throws {
    checks += 1
    if !value { throw Failure.failed(why) }
}
private func near(_ a: Double, _ b: Double, _ why: String) throws {
    try check(a.isFinite && abs(a-b) < 1e-8, why)
}
private func stroke(_ frame: NativeSwimAnimation.Frame) throws -> NativeSkeletalBlend {
    guard let row = frame.blends.first(where: { $0.clip == "swim/swim_under" }) else {
        throw Failure.failed("Missing actual stroke association")
    }
    return row
}

@main enum OriginalSwimClockSmoke {
    static func main() {
        do { try run() }
        catch { print("FAIL \(checks) \(error)"); exit(2) }
    }
    static func run() throws {
        let owner = NativeSwimAnimation { _ in 1.5 }
        owner.usesOriginalPlayerTiming = true
        var frame = owner.update(delta:0.25,input:.init(state:5,pace:2))
        try near(try stroke(frame).time,0.25,"Original first stroke used current sprint rate")
        try near(owner.strokeSpeed,1,"Fresh association did not use default playback rate")
        for pace in [1.8,1.3,2.0,1.1,2.0] {
            frame = owner.update(delta:0.25,input:.init(state:5,pace:pace))
        }
        try near(try stroke(frame).time,1.5,"Original stroke wrapped before its end pose")
        frame = owner.update(delta:0,input:.init(state:5,pace:2))
        try near(try stroke(frame).time,1.5,"Zero-time observation restarted a stroke")
        try near(owner.strokeSpeed,1,"Zero-time observation changed stored rate")
        frame = owner.update(delta:0.1,input:.init(state:5,pace:1.8))
        try near(try stroke(frame).time,0.18,"Completed stroke did not sample next cycle rate")
        frame = owner.update(delta:0.2,input:.init(state:5,pace:1.1))
        try near(try stroke(frame).time,0.54,"Mid-cycle pace change retimed the playing stroke")
        try near(owner.strokeSpeed,1.8,"Playing stroke lost its stored rate")
        frame = owner.update(delta:0.1,input:.init(state:6,pace:1))
        try near(try stroke(frame).time,0.72,"Releasing swim changed fading stroke speed")
        try near(owner.strokeSpeed,1.8,"Glide replaced fading stroke rate")
        _ = owner.update(delta:1,input:nil)
        try near(owner.strokeSpeed,1,"Retired swim retained its old rate")
        frame = owner.update(delta:0.1,input:.init(state:5,pace:2))
        try near(try stroke(frame).time,0.1,"New swim inherited the previous cycle")

        // A stopped association holds its end while fading; reselecting it
        // samples the new rate once, without affecting the browser owner.
        let fading = NativeSwimAnimation { _ in 1.5 }
        fading.usesOriginalPlayerTiming = true
        _ = fading.update(delta:1.5,input:.init(state:5,pace:2))
        frame = fading.update(delta:0.1,input:.init(state:6,pace:1))
        try near(try stroke(frame).time,1.5,"Fading completed stroke looped on its own")
        frame = fading.update(delta:0.1,input:.init(state:5,pace:1.25))
        try near(try stroke(frame).time,0.125,"Reselected completed stroke kept stale rate")
        let browser = NativeSwimAnimation { _ in 1.5 }
        frame = browser.update(delta:0.25,input:.init(state:5,pace:2))
        try near(try stroke(frame).time,0.5,"Browser continuous pace changed")
        frame = browser.update(delta:0.25,input:.init(state:5,pace:1.2))
        try near(try stroke(frame).time,0.8,"Browser mid-cycle pace was latched")

        // The running original PC reference holds counter1/rate1 during the
        // normal twelve-second underwater hold. Its surface hold also stays1.
        // A held button must not manufacture repeated presses in these modes.
        for mode in [NativeSprintController.Mode.water,.underwater] {
            for hz in [15,30,60,120] {
                let counter = NativeSprintController()
                let original = NativeSprintController.Profile.forMode(mode,originalPlayer:true)
                var rate = 0.0
                for tick in 0..<(hz*12) {
                    rate = counter.control(original,ticks:50/Double(hz),tapped:tick==0,held:true,
                        staminaLeft:1000,take:{ _ in true })
                }
                try near(rate,1,"Original water held input manufactured tap boost")
                try near(counter.counter,1,"Original water hold did not retain counter1")
                for _ in 0..<20 {
                    rate = counter.control(original,ticks:1,tapped:true,held:true,staminaLeft:1000,take:{ _ in true })
                }
                try check(rate>1,"Original explicit repeated presses lost their boost")
            }
        }

        // All displays feed this owner the same fixed motor ticks. Variable
        // display schedules must preserve the rendered pose and stored rate.
        var baseline: (Double,Double)?
        for schedule in [[1.0/15],[1.0/30],[1.0/60],[1.0/120],[0.011,0.029,0.017,0.023]] {
            let a = NativeSwimAnimation { _ in 1.5 }; a.usesOriginalPlayerTiming = true
            var elapsed = 0.0, carry = 0.0, index = 0, ticks = 0
            var last: NativeSwimAnimation.Frame?
            while elapsed < 12-1e-10 {
                let dt = min(schedule[index % schedule.count],12-elapsed)
                elapsed += dt; carry += dt; index += 1
                while carry+1e-10 >= 1.0/60 {
                    carry -= 1.0/60
                    let pace = ticks % 120 < 50 ? 1.0 : 2.0
                    last = a.update(delta:1.0/60,input:.init(state:5,pace:pace)); ticks += 1
                }
            }
            let time = try stroke(last!).time
            try check(ticks == 720,"Display cadence changed motor tick count")
            if let baseline {
                try near(time,baseline.0,"Display cadence changed stroke pose")
                try near(a.strokeSpeed,baseline.1,"Display cadence changed cycle rate")
            } else { baseline = (time,a.strokeSpeed) }
        }
        print("PASS \(checks) actual swim association clock checks; original runtime/device acceptance separate")
    }
}
