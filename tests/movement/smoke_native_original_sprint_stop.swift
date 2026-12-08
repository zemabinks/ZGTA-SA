// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import simd
import Darwin

enum StopFailure: Error { case failed(String) }
var checks = 0
func require(_ value: Bool, _ message: String) throws {
    checks += 1
    if !value { throw StopFailure.failed(message) }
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
func authoredLibrary(stops: Bool = true) throws -> NativeSkeletalAnimationLibrary {
    var clips = [("idle_stance",0.0),("walk_player",2),("run_player",4),("sprint_civi",7),("ko_shot_front",0)]
    if stops { clips += [("run_stop",0.25),("run_stopr",0.25)] }
    var data = Data()
    [UInt32(0x31504c43),UInt32(clips.count),0,1].forEach { word($0, &data) }
    for (name, distance) in clips {
        let stopping = name.hasPrefix("run_stop")
        let length: Float = name == "run_stop" ? 0.9 : name == "run_stopr" ? 0.6 : 1
        let times: [Float] = stopping ? [0,length/2,length] : [0,1]
        text("ped/" + name, &data); scalar(length, &data)
        [UInt32(1),0,UInt32(times.count),1].forEach { word($0, &data) }
        for at in times {
            let y = stopping ? (at == 0 ? 0 : at == times[1] ? 0.5 : distance) : Double(at) * distance
            [at,0,0,0,1,0,Float(y),0].forEach { scalar($0, &data) }
        }
    }
    guard let library = NativeSkeletalAnimationLibrary(data: data) else { throw StopFailure.failed("Actual CLP decoder rejected the authored tracks") }
    return library
}
func localIntent(original: Bool, airborne: Bool, pushing: Bool) -> Bool? {
    let usesClassicPlayerMovement = original
    let locomotion = (pushing: pushing, unused: 0)
    var animation = NativeFootAnimation.Input()
    /* ACTUAL_LOCAL_INTENT */
    return animation.originalMovementRequested
}
func stopped(_ frame: NativeFootAnimation.Frame) -> NativeSkeletalBlend? {
    frame.blends.last { $0.clip.hasPrefix("ped/run_stop") && $0.weight > 0 }
}
func run() throws {
    let library = try authoredLibrary()
    let schedules = [[1.0/15],[1.0/30],[1.0/60],[1.0/120],[0.007,0.013,0.031,0.009]]
    for original in [false,true] {
        for airborne in [false,true] {
            for pushing in [false,true] {
                try require(localIntent(original: original, airborne: airborne, pushing: pushing) ==
                    (original && !airborne ? pushing : nil), "Local input acquired the wrong movement owner")
            }
        }
    }
    for schedule in schedules {
        for startPhase in [0.25,0.75] {
            func engine(original: Bool = true, library: NativeSkeletalAnimationLibrary = library) -> NativeFootAnimation {
                NativeFootAnimation(library: library, style: NativeFootAnimationStyle().usingOriginalPlayerTiming(original), random: { 0 })
            }
            func warmed(original: Bool = true) -> (NativeFootAnimation,NativeFootAnimation.Input) {
                let e = engine(original: original)
                var input = NativeFootAnimation.Input()
                input.ratio = 2; input.sprint = true; input.originalMovementRequested = true
                _ = e.update(delta: 1, input: input)
                _ = e.update(delta: startPhase, input: input)
                return (e,input)
            }
            let (e, running) = warmed()
            var released = running; released.sprint = false; released.originalMovementRequested = false
            var elapsed = 0.0, index = 0, travel = 0.0, frame: NativeFootAnimation.Frame?
            let length = library.duration(of:startPhase < 0.5 ? "ped/run_stop" : "ped/run_stopr")!
            while elapsed < length - 1e-10 {
                let dt = min(schedule[index % schedule.count],length - elapsed)
                let result = e.update(delta: dt, input: released)
                let stop = stopped(result)
                try require(stop != nil, "Original stop did not acquire released input before the gait ratio settled")
                try require(stop?.clip == (startPhase < 0.5 ? "ped/run_stop" : "ped/run_stopr"), "Stop used the wrong supporting foot")
                try near(stop!.weight,1,"Original stop faded before its final frame")
                travel += result.travel.y; elapsed += dt; index += 1; frame = result
            }
            try near(travel,0.25,"Stop root did not preserve forward and backward travel")
            let atEnd = stopped(frame!)!
            frame = e.update(delta: 0.04, input: released)
            try near(stopped(frame!)!.weight,0.68,"Original completed stop did not auto-remove at8/s")
            try near(stopped(frame!)!.time,atEnd.time,"Stop replayed root motion after its final frame")
            _ = e.update(delta: 0.1,input: released)
            try require(stopped(e.update(delta: 0,input: released)) == nil,"Completed stop retained or reacquired its task")

            let (resume, next) = warmed()
            _ = resume.update(delta: 0.04,input: released)
            let rejoining = resume.update(delta: 0.04,input: next)
            try near(stopped(rejoining)!.weight,0.68,"Resuming movement did not retire the skid")
            let moving = resume.update(delta: 0.2,input: next)
            try require(stopped(moving) == nil && moving.travel.y > 0,"Resume lost the continuing gait")

            for task in 0..<7 {
                let (interrupted, _) = warmed()
                _ = interrupted.update(delta: 0.04,input: released)
                var replacement = released
                switch task {
                case 0: replacement.originalMovementRequested = nil
                case 1: replacement.air = "jump"
                case 2: replacement.crouch = true
                case 3: replacement.swimming = true
                case 4: replacement.fly = .init(state: 1)
                case 5: replacement.strafe = SIMD2(0,1)
                default: interrupted.die()
                }
                try require(stopped(interrupted.update(delta: 0.04,input: replacement)) == nil,
                            "Sprint stop survived losing its ordinary foot task")
            }
            let (hosted, _) = warmed(original: false)
            try require(stopped(hosted.update(delta: 0.04,input: released)) == nil,
                        "Original input release changed hosted browser timing")
            let (unknown, _) = warmed()
            var unavailable = released; unavailable.originalMovementRequested = nil
            try require(stopped(unknown.update(delta: 0.04,input: unavailable)) == nil,
                        "Unknown peer input fabricated a neutral release")
        }
    }
    let missing = NativeFootAnimation(library: try authoredLibrary(stops: false),
        style: NativeFootAnimationStyle().usingOriginalPlayerTiming(true),random: { 0 })
    var input = NativeFootAnimation.Input(); input.ratio = 2; input.sprint = true; input.originalMovementRequested = true
    _ = missing.update(delta: 1,input: input)
    input.sprint = false; input.originalMovementRequested = false
    let fallback = missing.update(delta: 0.02,input: input)
    try require(stopped(fallback) == nil && fallback.travel.y.isFinite,"Missing original stop clip fabricated a resource or invalid motion")
}
do {
    try run()
    print("PASS \(checks) actual sprint-stop intent, root motion, complete-clip lifetime and replacement checks; authored tracks, not retail or GPU acceptance")
} catch {
    print("FAIL:",error)
    exit(42)
}
