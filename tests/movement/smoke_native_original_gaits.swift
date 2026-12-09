// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import simd
import Darwin

enum GaitFailure: Error { case failed(String) }
var checks = 0
func require(_ value: Bool, _ message: String) throws {
    checks += 1
    if !value { throw GaitFailure.failed(message) }
}
func near(_ value: Double, _ expected: Double, _ message: String) throws {
    try require(value.isFinite && abs(value - expected) < 0.00002, message)
}
func word(_ n: UInt32, _ data: inout Data) {
    var n = n.littleEndian
    withUnsafeBytes(of: &n) { data.append(contentsOf: $0) }
}
func scalar(_ n: Float, _ data: inout Data) { word(n.bitPattern, &data) }
func text(_ value: String, _ data: inout Data) {
    var n = UInt16(value.utf8.count).littleEndian
    withUnsafeBytes(of: &n) { data.append(contentsOf: $0) }
    data.append(contentsOf: value.utf8)
}
func authoredLibrary(runLength: Float = 1) throws -> NativeSkeletalAnimationLibrary {
    let clips: [(String, Float)] = [("idle_stance",0),("walk_player",2),("run_player",4),("sprint_civi",7)]
    var data = Data()
    [UInt32(0x31504c43),4,0,1].forEach { word($0, &data) }
    for (name, distance) in clips {
        let length: Float = name == "run_player" ? runLength : 1
        text("ped/" + name, &data); scalar(length, &data)
        [UInt32(1),0,2,1].forEach { word($0, &data) }
        for at: Float in [0,1] {
            [at * length,0,0,0,1,0,at * distance,0].forEach { scalar($0, &data) }
        }
    }
    guard let library = NativeSkeletalAnimationLibrary(data: data) else { throw GaitFailure.failed("Actual CLP decoder rejected the authored tracks") }
    return library
}
func selectedProfile(original: Bool) -> NativeSprintController.Profile {
    let usesClassicPlayerMovement = original
    return /* ACTUAL_FOOT_SPRINT_PROFILE */
}
func checkSwimMotionReset() throws {
    // Invented nonlinear root tracks exercise the actual CLP decoder and
    // foot-task owner. A direct SwimAnimation test cannot catch dependencies
    // lost when the owning foot task is reset on a normal player spawn.
    var data = Data()
    [UInt32(0x31504c43),3,0,1].forEach { word($0,&data) }
    for (name, keys) in [
        ("ped/idle_stance",[(Float(0),Float(0)),(1.5,0)]),
        ("swim/swim_tread",[(Float(0),Float(0)),(1.5,0)]),
        ("swim/swim_under",[(Float(0),Float(0)),(0.25,0.1),(0.75,1.3),(1.5,2.4)])
    ] {
        text(name,&data);scalar(1.5,&data)
        [UInt32(1),0,UInt32(keys.count),1].forEach { word($0,&data) }
        for (at,position) in keys {
            [at,0,0,0,1,0,position,0].forEach { scalar($0,&data) }
        }
    }
    guard let library=NativeSkeletalAnimationLibrary(data:data) else {
        throw GaitFailure.failed("Actual CLP decoder rejected authored swimming tracks")
    }
    for original in [true,false] {
        for schedule in [[1.0/15],[1.0/30],[1.0/60],[1.0/120],[0.007,0.013,0.031,0.009]] {
            let owner=NativeFootAnimation(library:library,
                style:NativeFootAnimationStyle().usingOriginalPlayerTiming(original),random:{0.5})
            var input=NativeFootAnimation.Input()
            input.swimming=true;input.swim=NativeSwimAnimation.Input(state:5)
            func observe() throws -> [SIMD2<Double>] {
                var elapsed=0.0,index=0,velocities:[SIMD2<Double>]=[]
                while elapsed < 2-1e-10 {
                    let dt=min(schedule[index%schedule.count],2-elapsed)
                    _=owner.update(delta:dt,input:input)
                    if original {
                        guard let velocity=owner.originalSwimRootVelocity else {
                            throw GaitFailure.failed("Foot-task reset dropped the original swimming root sampler")
                        }
                        try require(velocity.y.isFinite,"Swimming root velocity became nonfinite")
                        velocities.append(velocity)
                    } else {
                        try require(owner.originalSwimRootVelocity == nil,"Hosted foot task acquired original swimming motion")
                    }
                    elapsed+=dt;index+=1
                }
                return velocities
            }
            let before=try observe()
            for _ in 0..<3 {
                owner.resetMovementTask()
                try require(owner.originalSwimRootVelocity == nil,"Foot-task reset retained stale root velocity")
                _=owner.update(delta:0,input:input)
                try require(owner.originalSwimRootVelocity == nil,"Zero-time spawn invented root velocity")
                let after=try observe()
                try require(after.count == before.count,"Reset changed the root observation schedule")
                for (a,b) in zip(before,after) {
                    try near(a.x,b.x,"Reset changed swimming lateral root motion")
                    try near(a.y,b.y,"Reset changed swimming stroke phase motion")
                }
            }
            if original {
                let values=before.map(\.y)
                try require((values.max() ?? 0)-(values.min() ?? 0)>0.5,
                            "Nonlinear swimming track collapsed to an average speed")
            }
        }
    }
}
func total(_ engine: NativeFootAnimation, ratio: Double, pace: Double = 1,
           schedule: [Double], seconds: Double = 2) -> Double {
    var input = NativeFootAnimation.Input(); input.ratio = ratio; input.pace = pace
    var elapsed = 0.0, distance = 0.0, index = 0
    while elapsed < seconds - 1e-10 {
        let dt = min(schedule[index % schedule.count], seconds - elapsed)
        distance += engine.update(delta: dt, input: input).travel.y
        elapsed += dt; index += 1
    }
    return distance
}
func run() throws {
    let library = try authoredLibrary()
    let schedules = [[1.0/15],[1.0/30],[1.0/60],[1.0/120],[0.007,0.013,0.031,0.009]]
    for original in [false,true] {
        let style = NativeFootAnimationStyle().usingOriginalPlayerTiming(original)
        for schedule in schedules {
            func engine(_ style: NativeFootAnimationStyle) -> NativeFootAnimation {
                NativeFootAnimation(library: library, style: style, random: { 0.5 })
            }
            try near(total(engine(style), ratio: 1, schedule: schedule), 4, "Walking root travel changed")
            try near(total(engine(style), ratio: 2, schedule: schedule), original ? 8 : 8.96,
                     "Original running retained the browser playback boost")
            var shared = style; shared.sprint = shared.run
            try near(total(engine(shared), ratio: 2, pace: 1.17, schedule: schedule), 9.36,
                     "Shared armed run/sprint identity lost its explicit pace")
            let mixed = NativeFootAnimation(library: try authoredLibrary(runLength: 2), style: style, random: { 0.5 })
            // Both authored clips travel2m/s. Their original blend must keep
            // that common velocity, even with different cycle lengths.
            try near(total(mixed, ratio: 1.5, schedule: schedule), original ? 4 : 4.68,
                     "Mixed original clips changed a common metres-per-second velocity")
        }
        let engine = NativeFootAnimation(library: library, style: style, random: { 0.5 })
        var input = NativeFootAnimation.Input(); input.ratio = 1.5; input.sprint = true
        try near(engine.update(delta: 0.1, input: input).sprintShare, original ? 0 : 0.5,
                 "Original sprint began before full run")
        engine.resetMovementTask(); input.ratio = 2
        try near(engine.update(delta: 0.1, input: input).sprintShare, original ? 0.2 : 0.5,
                 "Original sprint entry did not use the observed2/s blend")
        let frozen = engine.update(delta: 0, input: input)
        try near(frozen.sprintShare, original ? 0.2 : 0.5, "Zero-time update changed sprint blend")
        try near(frozen.travel.y, 0, "Zero-time update moved the root")
        for schedule in schedules {
            let counter = NativeSprintController(); var elapsed = 0.0, index = 0, peak = 0.0
            while elapsed < 3 - 1e-10 {
                let dt = min(schedule[index % schedule.count], 3 - elapsed)
                let pace = counter.control(selectedProfile(original: original), ticks: 50 * dt,
                    tapped: index == 0, held: true, staminaLeft: 150, take: { _ in true })
                peak = max(peak, pace)
                if original { try near(pace, 1, "Held original sprint acquired the browser tap boost") }
                elapsed += dt; index += 1
            }
            try near(peak, original ? 1 : 1.3, "Hosted/original sprint profile was not separated")
        }
    }
    for mode in [NativeSprintController.Mode.bike,.water,.underwater] {
        let a = NativeSprintController.Profile.forMode(mode)
        let b = NativeSprintController.Profile.forMode(mode, originalPlayer: true)
        try require(a.gain == b.gain && a.costHeld == b.costHeld && a.costTapped == b.costTapped &&
                    a.press == b.press && a.held == b.held && a.loose == b.loose && a.over == b.over && a.most == b.most,
                    "Original water hold changed shared sprint values")
        switch mode {
        case .bike:
            try require(a.hook == b.hook && a.tapGraceTicks == b.tapGraceTicks,
                        "Original water hold changed bicycle input policy")
        case .water,.underwater:
            // Qualified original surface/underwater holds stay at counter1.
            // Only explicit presses may request the faster water stroke.
            try require(!b.hook && b.tapGraceTicks == 0 && a.hook && a.tapGraceTicks == 2,
                        "Original swimming retained the browser hold/tap reservation")
        case .foot: break
        }
    }
    let original = selectedProfile(original: true)
    let hosted = selectedProfile(original: false)
    for schedule in schedules {
        let counter = NativeSprintController()
        _ = counter.control(original,ticks:0.5,tapped:true,held:true,staminaLeft:150,take:{ _ in true })
        var elapsed = 0.0, index = 0
        while elapsed < 0.4 - 1e-10 {
            let dt = min(schedule[index % schedule.count],0.4-elapsed)
            elapsed += dt;index += 1
            let pace = counter.control(original,ticks:50*dt,tapped:false,held:false,staminaLeft:150,take:{ _ in true })
            let expected = max(0,4-10*elapsed)
            try near(counter.counter,expected,"Original short sprint tap retained the browser reservation")
            if expected > 1e-8 { try near(pace,1,"Original released tap ended before its counter") }
        }
        // A stored floating-point counter can retain a sub-ulp remainder at
        // the mathematical endpoint; it must expire on the next positive tick.
        try near(counter.control(original,ticks:0.001,tapped:false,held:false,staminaLeft:150,take:{ _ in true }),0,
                 "Original released tap did not expire after its counter")
    }
    let browser = NativeSprintController()
    _ = browser.control(hosted,ticks:0.5,tapped:true,held:true,staminaLeft:150,take:{ _ in true })
    _ = browser.control(hosted,ticks:1,tapped:false,held:false,staminaLeft:150,take:{ _ in true })
    try near(browser.counter,4,"Original change removed the browser tap reservation")
    let transfer = NativeSprintController()
    _ = transfer.control(hosted,ticks:0.5,tapped:true,held:true,staminaLeft:150,take:{ _ in true })
    _ = transfer.control(original,ticks:1,tapped:false,held:false,staminaLeft:150,take:{ _ in true })
    try near(transfer.counter,3.8,"Original owner inherited an obsolete browser tap reservation")
    let held = NativeSprintController()
    _ = held.control(original,ticks:1,tapped:true,held:true,staminaLeft:150,take:{ _ in true })
    _ = held.control(original,ticks:50,tapped:false,held:true,staminaLeft:150,take:{ _ in true })
    for index in 1...5 {
        _ = held.control(original,ticks:1,tapped:false,held:false,staminaLeft:150,take:{ _ in true })
        try near(held.counter,max(0,1-Double(index)*0.2),"Original held-sprint release lost its genuine counter continuation")
    }
}
do {
    try run()
    try checkSwimMotionReset()
    print("PASS \(checks) actual original/hosted gait, root travel, sprint entry and held-input checks; authored tracks, not retail or GPU acceptance")
} catch {
    print("FAIL:", error)
    exit(42)
}
