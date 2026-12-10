// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import simd
import Darwin

enum StartFailure: Error { case failed(String) }
var checks = 0
func require(_ value: Bool, _ message: String) throws {
    checks += 1
    if !value { throw StartFailure.failed(message) }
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
func authoredLibrary(start: Bool = true, packIdle: Bool = true) throws -> NativeSkeletalAnimationLibrary {
    var clips = [("idle_stance",0.0),("walk_player",2),("run_player",4),("sprint_civi",7),("ko_shot_front",0)]
    if packIdle { clips.append(("jetpack_idle",0)) }
    if start { clips.append(("walk_start",0.3)) }
    var data = Data()
    [UInt32(0x31504c43),UInt32(clips.count),0,1].forEach { word($0, &data) }
    for (name, distance) in clips {
        let length: Float = name == "walk_start" ? 0.4 : 1
        text("ped/" + name, &data); scalar(length, &data)
        [UInt32(1),0,2,1].forEach { word($0, &data) }
        for at: Float in [0,1] {
            [at*length,0,0,0,1,0,Float(Double(at)*distance),0].forEach { scalar($0, &data) }
        }
    }
    guard let library = NativeSkeletalAnimationLibrary(data: data) else { throw StartFailure.failed("Actual CLP decoder rejected the authored tracks") }
    return library
}
func start(_ frame: NativeFootAnimation.Frame) -> NativeSkeletalBlend? {
    frame.blends.last { $0.clip == "ped/walk_start" && $0.weight > 0 }
}
func selectedInput(original: Bool) -> NativeFootLocomotion.Input {
    let usesClassicPlayerMovement = original
    var control = NativeFootLocomotion.Input()
    /* ACTUAL_ORIGINAL_INPUT_PROFILE */
    return control
}
func run() throws {
    let library = try authoredLibrary()
    let schedules = [[1.0/15],[1.0/30],[1.0/60],[1.0/120],[0.007,0.013,0.031,0.009]]
    for schedule in schedules {
        let owner=NativeFootLocomotion()
        var control=selectedInput(original:true);control.stick=SIMD2(0,1)
        var elapsed=0.0,index=0
        while elapsed < 0.2-1e-10 {
            let dt=min(schedule[index%schedule.count],0.2-elapsed)
            let frame=owner.update(delta:dt,input:control);elapsed+=dt;index+=1
            try near(frame.ratio,3.5*elapsed,"Original input retained an idle kick or extra smoothing")
        }
        control.stick = .zero
        try near(owner.update(delta:0.02,input:control).ratio,0,"Original neutral request did not release immediately")
        control.stick=SIMD2(0,1)
        try near(owner.update(delta:0.02,input:control).ratio,0.07,"Original restart inherited browser momentum")
    }
    let hostedInput=NativeFootLocomotion();var hostedControl=selectedInput(original:false);hostedControl.stick=SIMD2(0,1)
    try near(hostedInput.update(delta:0.02,input:hostedControl).ratio,0.12,"Original input profile changed the hosted browser")
    for mode in 0..<9 {
        var a=selectedInput(original:true);a.stick=SIMD2(0,1)
        switch mode {
        case 0:a.air=true
        case 1:a.crouching=true
        case 2:a.guardStance=true
        case 3:a.poise=true
        case 4:a.throwing=true
        case 5:a.aiming=true
        case 6:a.busy=true
        case 7:a.stunned=true
        default:a.rolling=true
        }
        var b=a;b.originalPlayerMovement=false
        try near(NativeFootLocomotion().update(delta:0.02,input:a).ratio,
                 NativeFootLocomotion().update(delta:0.02,input:b).ratio,
                 "Ordinary original input changed a special movement owner")
    }
    func engine(original: Bool = true, library: NativeSkeletalAnimationLibrary = library) -> NativeFootAnimation {
        NativeFootAnimation(library: library, style: NativeFootAnimationStyle().usingOriginalPlayerTiming(original),random: { 0.73 })
    }
    var idle = NativeFootAnimation.Input(); idle.originalMovementRequested = false
    var moving = idle; moving.originalMovementRequested = true; moving.ratio = 1
    for state in [11,12,13] {
        let wearer = engine()
        var resting = idle; resting.fly = .init(state: state)
        let first = wearer.update(delta: 0.02,input: resting)
        try require(first.blends.contains { $0.clip == "ped/jetpack_idle" && $0.weight > 0.99 }, "Original pack lost its idle pose")
        var walking = moving; walking.fly = resting.fly
        let step = wearer.update(delta: 0.02,input: walking)
        try require((start(step) != nil) == (state == 11), "Only a grounded pack can start a foot gait")
        let removed = wearer.update(delta: 1,input: idle)
        try require(!removed.blends.contains { $0.clip == "ped/jetpack_idle" }, "Removing the pack kept the equipped idle pose")
    }
    var equippedIdle = idle; equippedIdle.fly = .init(state:11)
    let fallbackPack = engine(library:try authoredLibrary(packIdle:false))
    try require(fallbackPack.update(delta:0.02,input:equippedIdle).blends.contains { $0.clip == "ped/idle_stance" }, "Incomplete library hid the resting player")
    let civilianStyle = NativeFootAnimationStyle(originalPlayerTiming:true,walk:"ped/run_player",run:"ped/walk_player")
    let civilian = NativeFootAnimation(library:library,style:civilianStyle)
    _=civilian.update(delta:0.02,input:equippedIdle)
    var equippedMove=moving; equippedMove.fly = .init(state:11)
    try require(start(civilian.update(delta:0.02,input:equippedMove)) != nil, "Pack inherited the civilian skin's ordinary gait")
    var lifting=equippedIdle; lifting.originalMovementRequested=nil; lifting.fly = .init(state:13)
    try require(start(civilian.update(delta:0.02,input:lifting)) == nil, "Walking retained the feet after lift took control")
    try require(civilian.style.walk == civilianStyle.walk && civilian.style.run == civilianStyle.run, "Pack changed the character's saved gait")
    let hostedPack = engine(original:false)
    var hostedIdle = idle; hostedIdle.fly = .init(state:11)
    try require(hostedPack.update(delta:0.02,input:hostedIdle).blends.contains { $0.clip == "ped/idle_stance" }, "Pack pose changed hosted animation policy")
    for schedule in schedules {
        let e = engine(); _ = e.update(delta: 0.01,input: idle)
        let length = library.duration(of:"ped/walk_start")!
        var elapsed = 0.0, travel = 0.0, index = 0
        while elapsed < length - 1e-10 {
            let dt = min(schedule[index % schedule.count],length - elapsed)
            let frame = e.update(delta: dt,input: moving)
            try require(start(frame) != nil,"Original idle-to-movement omitted WALK_START")
            try near(start(frame)!.weight,1,"Original WALK_START did not own the full pose")
            try require(!frame.blends.contains { ["ped/walk_player","ped/run_player","ped/sprint_civi"].contains($0.clip) && $0.weight > 0 },
                        "Hidden gait advanced during the original start")
            travel += frame.travel.y; elapsed += dt; index += 1
        }
        try near(travel,0.3,"Original start did not complete exactly its own root track")
        let first = e.update(delta: 0.05,input: moving)
        try require(start(first) == nil,"Completed start retained its full pose")
        let walk = first.blends.first { $0.clip == "ped/walk_player" }!
        try near(walk.time,0.05,"Walk inherited an advanced or random start phase")
        try near(first.travel.y,0.1,"Start-to-walk handoff replayed root motion")
        for ratio in [1.0,1.5,2.0] {
            let coasting=engine()
            var motion=moving;motion.ratio=ratio
            _ = coasting.update(delta:0.2,input:motion) // unknown stream-in is already moving
            var neutral=idle;neutral.ratio=0
            var elapsed=0.0,travel=0.0,index=0
            while elapsed < 0.3-1e-10 {
                let dt=min(schedule[index%schedule.count],0.3-elapsed)
                travel += coasting.update(delta:dt,input:neutral).travel.y
                elapsed += dt;index += 1
            }
            try near(travel,ratio==1 ? 0.25:ratio==1.5 ? 0.375:0.5,"Original release lost its4/s root coast or depends on frame partition")
            try near(coasting.update(delta:0.1,input:neutral).travel.y,0,"Idle retained an ended gait coast")
        }
    }
    let preparing=engine(); _ = preparing.update(delta:0.01,input:idle)
    var sprintRequest=moving;sprintRequest.sprint=true
    let startLength=library.duration(of:"ped/walk_start")!
    let starting=preparing.update(delta:startLength,input:sprintRequest)
    try near(starting.sprintShare,0,"Sprint blended underneath the full original start")
    let halfRun=preparing.update(delta:0.125,input:sprintRequest)
    try near(halfRun.blends.first{$0.clip=="ped/run_player"}?.weight ?? 0,0.5,
             "Original sprint preparation still follows ordinary requested-ratio acceleration")
    try near(halfRun.sprintShare,0,"Sprint began before the run association completed")
    let fullRun=preparing.update(delta:0.125,input:sprintRequest)
    try near(fullRun.blends.first{$0.clip=="ped/run_player"}?.weight ?? 0,1,
             "Original preparation did not reach full run at4/s")
    try near(fullRun.sprintShare,0,"Original full-run boundary was skipped")
    try near(preparing.update(delta:0.1,input:sprintRequest).sprintShare,0.2,
             "Original completed preparation did not enter sprint at2/s")
    for schedule in schedules {
        let e=engine(); _ = e.update(delta:0.01,input:idle)
        _ = e.update(delta:startLength,input:sprintRequest)
        var elapsed=0.0,index=0
        while elapsed < 0.25-1e-10 {
            let dt=min(schedule[index%schedule.count],0.25-elapsed)
            let frame=e.update(delta:dt,input:sprintRequest)
            elapsed += dt;index += 1
            try near(frame.blends.first{$0.clip=="ped/run_player"}?.weight ?? 0,4*elapsed,
                     "Run preparation changed with display-frame partition")
            try near(frame.sprintShare,0,"Sprint skipped preparation at another frame rate")
        }
        elapsed=0;index=0
        while elapsed < 0.3-1e-10 {
            let dt=min(schedule[index%schedule.count],0.3-elapsed)
            let frame=e.update(delta:dt,input:sprintRequest)
            elapsed += dt;index += 1
            try near(frame.sprintShare,2*elapsed,"Prepared sprint blend changed with display-frame partition")
        }
        e.resetMovementTask(); _ = e.update(delta:0.01,input:idle)
        try near(e.update(delta:startLength,input:sprintRequest).sprintShare,0,
                 "Replacement movement task inherited completed sprint preparation")
    }
    var fullSprint=moving;fullSprint.ratio=2;fullSprint.sprint=true
    var runRequest=fullSprint;runRequest.sprint=false
    for schedule in schedules {
        let e=engine(); _ = e.update(delta:0.5,input:fullSprint)
        var elapsed=0.0,index=0
        while elapsed < 0.65-1e-10 {
            let dt=min(schedule[index%schedule.count],0.65-elapsed)
            let frame=e.update(delta:dt,input:runRequest)
            elapsed += dt;index += 1
            try near(frame.sprintShare,1-elapsed,"Original forward-held sprint release did not fade at1/s")
            try near(frame.blends.first{$0.clip=="ped/run_player"}?.weight ?? 0,elapsed,
                     "Original run contribution did not replace the retiring sprint proportionally")
        }
        try near(e.update(delta:0.1,input:fullSprint).sprintShare,0.55,
                 "Resuming sprint lost the live association or changed its2/s entry rate")
    }
    for replacement in 0..<6 {
        let e=engine(); _ = e.update(delta:0.5,input:fullSprint)
        var next=runRequest
        switch replacement {
        case 0:next.originalMovementRequested=false;next.ratio=0
        case 1:next.originalMovementRequested=nil
        case 2:next.gun = .init(pitch:0,yaw:0)
        case 3:next.air="jump"
        case 4:next.poise=true
        default:next.crouch=true
        }
        try near(e.update(delta:0.2,input:next).sprintShare,0,
                 "Ordinary original sprint-to-run timing leaked into a different task")
    }
    let browserRelease=engine(original:false); _ = browserRelease.update(delta:0.5,input:fullSprint)
    try near(browserRelease.update(delta:0.1,input:runRequest).sprintShare,0.5,
             "Original sprint-to-run timing changed the hosted browser")
    let short = engine(); _ = short.update(delta:0.01,input:idle)
    _ = short.update(delta:0.1,input:moving)
    let released = short.update(delta:0.05,input:idle)
    try near(start(released)!.weight,0.8,"Short start did not retire at the observed4/s")
    try require(released.travel.y >= 0,"Short release fabricated backwards root travel")
    for _ in 0..<5 {_ = short.update(delta:0.05,input:idle)}
    try require(start(short.update(delta:0,input:idle)) == nil,"Cancelled start retained its task")
    let resume=engine(); _ = resume.update(delta:0.2,input:moving)
    let fading=resume.update(delta:0.05,input:idle)
    try near(fading.blends.first{$0.clip=="ped/walk_player"}!.weight,0.8,"Original ordinary gait did not fade at4/s")
    let resumed=resume.update(delta:0.05,input:moving)
    try require(start(resumed) == nil,"Quick resume replayed WALK_START over a live gait")
    try near(resumed.travel.y,0.1,"Quick resume lost or replayed a gait cycle")
    _ = resume.update(delta:0.05,input:idle)
    resume.setModelStyle(NativeFootAnimationStyle())
    _ = resume.update(delta:0.05,input:idle)
    resume.setModelStyle(NativeFootAnimationStyle().usingOriginalPlayerTiming(true))
    try near(resume.update(delta:0.05,input:idle).travel.y,0,"Profile change retained an old original coast")
    let mixed=engine();var mixedInput=moving;mixedInput.ratio=1.5
    _ = mixed.update(delta:0.2,input:mixedInput)
    let mixedRelease=mixed.update(delta:0.05,input:idle)
    for clip in ["ped/walk_player","ped/run_player"] {
        try near(mixedRelease.blends.first{$0.clip==clip}!.weight,0.4,
                 "Original mixed release did not preserve the observed proportional fade")
    }

    for replacement in 0..<9 {
        let e = engine(); _ = e.update(delta:0.01,input:idle); _ = e.update(delta:0.05,input:moving)
        var next = moving
        switch replacement {
        case 0:next.originalMovementRequested=nil
        case 1:next.air="jump"
        case 2:next.crouch=true
        case 3:next.swimming=true
        case 4:next.fly = .init(state:1)
        case 5:next.strafe=SIMD2(0,1)
        case 6:e.die()
        case 7:var style=NativeFootAnimationStyle().usingOriginalPlayerTiming(true);style.walk="ped/walk_civi";e.setModelStyle(style)
        default:e.setModelStyle(NativeFootAnimationStyle())
        }
        try require(start(e.update(delta:0.05,input:next)) == nil,"WALK_START survived losing its ordinary player owner")
    }
    let discontinuity=engine(); _ = discontinuity.update(delta:0.01,input:idle); _ = discontinuity.update(delta:0.05,input:moving)
    discontinuity.resetMovementTask()
    try require(start(discontinuity.update(delta:0,input:idle)) == nil,"Reset retained an old start association")
    try require(start(discontinuity.update(delta:0.05,input:moving)) != nil,"Fresh task could not acquire its own start")
    let streamIn=engine()
    try require(start(streamIn.update(delta:0.05,input:moving)) == nil,"Unknown peer input fabricated an idle-to-start transition")
    let hosted=engine(original:false); _ = hosted.update(delta:0.01,input:idle)
    try require(start(hosted.update(delta:0.05,input:moving)) == nil,"Original start replaced the hosted-browser policy")
    let missing=engine(library:try authoredLibrary(start:false)); _ = missing.update(delta:0.01,input:idle)
    let fallback=missing.update(delta:0.05,input:moving)
    try require(start(fallback) == nil && fallback.travel.y > 0,"Missing original start blocked ordinary movement")
}
do {
    try run()
    print("PASS \(checks) actual WALK_START selection, complete root track, gait-clock handoff and replacement checks; authored tracks, not retail or GPU acceptance")
} catch {
    print("FAIL:",error)
    exit(42)
}
