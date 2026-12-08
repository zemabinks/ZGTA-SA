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
        try require(a.hook == b.hook && a.gain == b.gain && a.costHeld == b.costHeld && a.costTapped == b.costTapped,
                    "Foot policy changed another activity's sprint profile")
    }
}
do {
    try run()
    print("PASS \(checks) actual original/hosted gait, root travel, sprint entry and held-input checks; authored tracks, not retail or GPU acceptance")
} catch {
    print("FAIL:", error)
    exit(42)
}
