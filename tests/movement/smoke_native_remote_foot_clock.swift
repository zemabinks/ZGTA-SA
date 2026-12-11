// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import simd
import Darwin

enum ClockFailure:Error {case failed(String)}
var checks=0
func check(_ value:Bool,_ message:String)throws {
    checks+=1;if !value{throw ClockFailure.failed(message)}
}
func near(_ a:Double,_ b:Double,_ message:String,_ tolerance:Double=1e-8)throws {
    try check(a.isFinite && b.isFinite && abs(a-b)<tolerance,message)
}
func word(_ n:UInt32,_ data:inout Data){var n=n.littleEndian;withUnsafeBytes(of:&n){data.append(contentsOf:$0)}}
func number(_ n:Float,_ data:inout Data){word(n.bitPattern,&data)}
func string(_ s:String,_ data:inout Data){var n=UInt16(s.utf8.count).littleEndian;withUnsafeBytes(of:&n){data.append(contentsOf:$0)};data.append(contentsOf:s.utf8)}
func fixture()throws->NativeSkeletalAnimationLibrary {
    var names=["ped/idle_stance","ped/walk_player","ped/run_player","ped/sprint_civi",
        "ped/jump_launch","ped/jump_launch_r","ped/jump_glide","ped/fall_glide","ped/fall_fall","ped/fall_land","ped/jump_land","ped/fall_collapse",
        "ped/run_stop","ped/run_stopr","ped/walk_start","ped/climb_jump","ped/climb_idle","ped/climb_pull","ped/climb_stand","ped/climb_jump_b",
        "ped/climb_stand_finish","ped/climb_jump2fall","ped/swim_tread","ped/ko_shot_front",
        "ped/getup_front","ped/car_rollout_lhs","ped/car_rollout_rhs","ped/idle_armed","ped/handsup","invented/fire","invented/reload",
        "parachute/para_open_o","parachute/para_float_o","parachute/para_land_o"]
    names += ["fall_skydive","fall_skydive_accel","fall_skydive_l","fall_skydive_r","para_open","para_float","para_decel","para_steerl","para_steerr"].map{"parachute/"+$0}
    names += ["tread","breast","crawl","dive_under","under","glide","jumpout"].map { "swim/swim_" + $0 }
    names += ["fwd", "bwd", "l", "r"].map { "ped/gunmove_" + $0 }
    for i in 0..<14 {names += ["invented/walk\(i)","invented/run\(i)","invented/sprint\(i)"]}
    names=Array(Set(names)).sorted()
    var data=Data();[UInt32(0x31504c43),UInt32(names.count),0,1].forEach{word($0,&data)}
    for (index,name) in names.enumerated() {
        let length=Float(0.43+Double(index%9)*0.071),travel=Float(0.31+Double(index%7)*0.19)
        string(name,&data);number(length,&data);word(1,&data);word(0,&data);word(2,&data);word(1,&data)
        for (at,position) in [(Float(0),Float(0)),(length,travel)] {
            number(at,&data);[Float(0),0,0,1,0,position,0].forEach{number($0,&data)}
        }
    }
    guard let library=NativeSkeletalAnimationLibrary(data:data)else{throw ClockFailure.failed("authored CLP decode")}
    return library
}
func engine(_ library:NativeSkeletalAnimationLibrary,_ style:NativeFootAnimationStyle=NativeFootAnimationStyle(),_ weapons:[Int:NativeFootWeaponAnimation]=[:])->NativeRemoteFootAnimation {
    NativeRemoteFootAnimation(library:library,style:style,weapons:weapons,random:{0.173})
}
final class CanopySpy {
    var calls:[Double]=[]
    func canopyPose(clip:String,time:Double,easing:Double,pitch:Double,roll:Double,library:NativeSkeletalAnimationLibrary,previous:Double?)->Double {
        calls.append(time)
        // Invented moving target exposes loss of intermediate targets. This
        // is a dispatch spy, not a substitute for actual skeletal rendering.
        let target=time*time+pitch
        return previous.map{$0+(target-$0)*easing} ?? target
    }
}
struct CanopyDispatch {
    var flightCanopyMesh:Int?=1
    var flightCanopyActor:CanopySpy?=CanopySpy()
    var canopyActor:CanopySpy? { flightCanopyActor }
    var skeletalLibrary:NativeSkeletalAnimationLibrary?
    var flightCanopyPoses:[String:Double]=["remote":3.75]
    var flightCanopyLanded:[String:Double]=[:]
    mutating func sample(_ flight:NativeFlightAnimation.Frame,_ canopySamples:[NativeFlightAnimation.Canopy?],transform:Double=7) {
        let identity="remote"
        // ACTUAL_CANOPY_DISPATCH
    }
}
struct BarrelSnapshot { var ownFoot:Bool;var identity:String? }
struct BarrelRead {
    var minigunBarrel:NativeMinigunBarrel
    var remoteFootAnimations:[String:(String,NativeRemoteFootAnimation)]
    func sample(_ queued:BarrelSnapshot?)->NativeMinigunBarrel? {
        return // ACTUAL_BARREL_READ
    }
}
func advance(_ owner:DrawOwner,_ state:NativeRemoteFootAnimation.Snapshot,_ schedule:[Double],_ total:Double=2)throws->(SIMD2<Double>,[String],NativeFootAnimation.Frame) {
    var time=10.0,index=0,travel=SIMD2<Double>.zero,steps:[String]=[]
    guard var final=owner.sample(time,true,state)else{throw ClockFailure.failed("first pose")}
    while time<10+total-1e-10 {
        let dt=min(schedule[index%schedule.count],10+total-time);time+=dt;index+=1
        guard let frame=owner.sample(time,true,state)else{throw ClockFailure.failed("active pose")}
        travel+=frame.travel;steps+=frame.steps;final=frame
    }
    return(travel,steps,final)
}
#if LEGACY_AIR_ANIMATION
func checkStockGroundTransitions(_ library: NativeSkeletalAnimationLibrary) throws {
    let style=NativeFootAnimationStyle().usingOriginalPlayerTiming(true)
    for fps in [15,30,60,120] {
        for (kind,clip) in [("launch","ped/jump_launch"),("launchR","ped/jump_launch_r")] {
            let owner=DrawOwner(engine(library,style))
            var state=NativeRemoteFootAnimation.Snapshot(movement:3,originalMovementRequested:true,meleeKeys:8)
            state.originalBodyModifier=1.125
            var time=10.0
            _=owner.sample(time,true,state)
            for _ in 0..<fps {time+=1/Double(fps);_=owner.sample(time,true,state)}
            state.legacyJumpTransition=kind
            time+=1/Double(fps)
            let first=owner.sample(time,true,state)!
            try check(first.blends.contains{$0.clip==clip && $0.weight>0},"Stock grounded takeoff missing " + kind)
            try check(owner.engine.animator.tagged==nil,"Ground takeoff became a scripted task")
            let before=first.blends.first{$0.clip==clip}!.time
            time+=1/Double(fps)
            let next=owner.sample(time,true,state)!
            try near(next.blends.first{$0.clip==clip}!.time-before,1.125/Double(fps),"Repeated launch packet restarted the task")
            _=owner.sample(time,true,state)
            _=owner.sample(time+8,false,state)
            time+=9
            let resumed=owner.sample(time,true,state)!
            try near(resumed.blends.first{$0.clip==clip}!.time,next.blends.first{$0.clip==clip}!.time,"Suspension replayed a launch")
            state.legacyJumpTransition=nil;state.legacyAirClip="ped/jump_glide/l/1";state.airborne=true
            state.originalMovementRequested=nil;state.velocity=SIMD3(0,0,1)
            for _ in 0..<fps {time+=1/Double(fps);_=owner.sample(time,true,state)}
            state.airborne=false;state.legacyAirClip=nil;state.legacyJumpTransition="fallLand"
            state.velocity = .zero;state.movement=0;state.originalMovementRequested=false
            time+=1/Double(fps)
            let landed=owner.sample(time,true,state)!
            let landedTime=landed.blends.first{$0.clip=="ped/fall_land"}!.time
            try near(landedTime,2.25/Double(fps),"Released forward input lost retained sprint landing speed",1e-7)
            time+=1/Double(fps)
            let held=owner.sample(time,true,state)!
            try near(held.blends.first{$0.clip=="ped/fall_land"}!.time-landedTime,2.25/Double(fps),"Repeated landing packet restarted contact",1e-7)
            for _ in 0..<(fps*2) {time+=1/Double(fps);_=owner.sample(time,true,state)}
            let final=owner.sample(time,true,state)!
            try check(!final.blends.contains{$0.weight>0 && [clip,"ped/jump_glide","ped/fall_land"].contains($0.clip)},"Held ground packet kept a completed transition alive")
        }
    }
    for kind in ["land","fallLand","collapse"] {
        let actor=engine(library,style)
        var state=NativeRemoteFootAnimation.Snapshot(legacyJumpTransition:kind,meleeKeys:0)
        let frame=actor.update(delta:1/60,nowMilliseconds:1000,snapshot:state)
        try check(actor.animator.jumpTransitionClip != nil && !frame.blends.isEmpty,"A first-visible ground contact required an earlier air packet")
        state.paused=true;state.legacyJumpTransition="launchR"
        _=actor.update(delta:0,nowMilliseconds:1100,snapshot:state)
        state.paused=false
        let resumed=actor.update(delta:1/60,nowMilliseconds:1200,snapshot:state)
        try check(!resumed.blends.contains{$0.clip=="ped/jump_launch_r" && $0.weight>0},"Resume replayed a transition observed while paused")
    }
    for fps in [30,60,120] {
        let actor = engine(library, style)
        let state = NativeRemoteFootAnimation.Snapshot(legacyJumpTransition:"getUpFront", meleeKeys:0)
        var elapsed = 0.0
        for n in 1...8 {
            let frame = actor.update(delta:1/Double(fps), nowMilliseconds:1000+Double(n)*1000/Double(fps), snapshot:state)
            let pose = frame.blends.first { $0.clip == "ped/getup_front" && $0.weight > 0 }
            try check((pose?.time ?? 0) > elapsed, "Repeated stock get-up restarted or omitted the recovery")
            elapsed = pose!.time
        }
        try check(actor.animator.legacyRecoveryAssociation == "ped/getup_front/h/0", "Prone recovery lost the matching legacy association")
    }
    for (kind,clip) in [("rolloutLeft","ped/car_rollout_lhs"),("rolloutRight","ped/car_rollout_rhs")] {
        let actor = engine(library, style)
        let state = NativeRemoteFootAnimation.Snapshot(legacyJumpTransition:kind, meleeKeys:0)
        var previous = 0.0
        for n in 1...8 {
            let frame = actor.update(delta:1/60, nowMilliseconds:1000+Double(n)*1000/60, snapshot:state)
            guard let pose = frame.blends.first(where: { $0.clip == clip && $0.weight > 0 }) else {
                throw ClockFailure.failed("Remote vehicle rollout did not play its original clip")
            }
            try check(pose.time > previous, "Repeated SA-MP rollout packet restarted the remote actor")
            previous = pose.time
        }
        try check(actor.animator.legacyRecoveryAssociation == clip+"/h/0", "Rollout lost its matching wire association")
    }
    let scripted=engine(library,style)
    let manual=NativeRemoteFootAnimation.Snapshot(script:"ped/handsup/l/1",legacyJumpTransition:"launch",meleeKeys:8)
    let frame=scripted.update(delta:1/60,nowMilliseconds:1000,snapshot:manual)
    try check(scripted.animator.tagged=="ped/handsup/l/1" && !frame.blends.contains{$0.clip=="ped/jump_launch" && $0.weight>0},"Ground sync replaced a manual script owner")
    let packets=engine(library,style)
    var state=NativeRemoteFootAnimation.Snapshot(airborne:true,legacyAirClip:"ped/jump_glide/l/1",meleeKeys:0)
    _=packets.update(delta:0.2,nowMilliseconds:1000,snapshot:state)
    state.airborne=false;state.legacyAirClip=nil
    let inferred=packets.update(delta:0.05,nowMilliseconds:1050,snapshot:state)
    state.legacyJumpTransition="fallLand"
    let explicit=packets.update(delta:0.05,nowMilliseconds:1100,snapshot:state)
    try near(explicit.blends.first{$0.clip=="ped/fall_land"}!.time-inferred.blends.first{$0.clip=="ped/fall_land"}!.time,0.05,"Explicit contact rewound an inferred landing")
    state.legacyJumpTransition=nil;state.airborne=true;state.legacyAirClip="ped/jump_glide/l/1"
    _=packets.update(delta:0.2,nowMilliseconds:1300,snapshot:state)
    // Drop every contact packet and receive the next grounded takeoff.
    state.airborne=false;state.legacyAirClip=nil;state.legacyJumpTransition="launchR"
    let relaunched=packets.update(delta:1/60,nowMilliseconds:1317,snapshot:state)
    try check(packets.animator.jumpTransitionKind=="launchR" && relaunched.blends.contains{$0.clip=="ped/jump_launch_r" && $0.weight>0},"Lost contact packet turned the next launch into another landing")
}

func checkMovingRoofPoses(_ library: NativeSkeletalAnimationLibrary) throws {
    let rider = DrawOwner(engine(library))
    var state = NativeRemoteFootAnimation.Snapshot(velocity: SIMD3(0, -16, 0), movement: 1, weapon: 22, aim: 0)
    let turn = simd_float4x4(simd_quatf(angle: .pi / 2, axis: SIMD3<Float>(0, 0, 1)))
    func report(_ owner: String, _ distance: Double, _ sequence: Double, _ time: Double,
                _ transform: simd_float4x4) {
        state.support = .init(vehicle: owner, offset: SIMD3(distance, 0, 1),
                              transform: transform, receivedAt: time, serial: sequence)
    }
    func has(_ frame: NativeFootAnimation.Frame?, _ clip: String) -> Bool {
        frame?.blends.contains { $0.clip == clip && $0.weight > 0.05 } == true
    }
    report("car", 0, 1, 50, matrix_identity_float4x4)
    _ = rider.sample(50, true, state)
    report("car", 0, 2, 50.1, turn)
    let standing = rider.sample(50.1, true, state)
    try check(!has(standing, "ped/gunmove_bwd"), "Car displacement supplied a standing rider's aim strafe")
    for tick in 2...6 {
        let time = 50 + Double(tick) * 0.1
        report("car", Double(tick - 1) * 0.12, Double(tick + 1), time, turn)
        let frame = rider.sample(time, true, state)
        if tick == 6 {
            try check(has(frame, "ped/gunmove_fwd") && !has(frame, "ped/gunmove_bwd"),
                      "Rider aim strafe didn't turn with the roof-local direction")
        }
    }
    // Same packet identity, new envelope. It cannot keep the last stride alive.
    for tick in 7...24 {
        let time = 50 + Double(tick) * 0.1
        report("car", 0.6, 7, time, turn)
        let frame = rider.sample(time, true, state)
        if tick == 24 { try check(!has(frame, "ped/gunmove_fwd"), "Duplicate snapshots kept a stale roof stride") }
    }
    report("other-car", 2, 8, 52.5, turn)
    let switched = rider.sample(52.5, true, state)
    try check(!has(switched, "ped/gunmove_fwd"), "Switching supports manufactured travel")
    state.support = nil
    let detached = rider.sample(52.7, true, state)
    try check(has(detached, "ped/gunmove_bwd"), "Detaching did not restore world-space movement")
}

func checkStockAirPoses(_ library: NativeSkeletalAnimationLibrary) throws {
    // At the apex, velocity alone cannot identify the original air association.
    for (wire, clip) in [("ped/jump_glide/l/1", "ped/jump_glide"), ("ped/fall_glide/l/1", "ped/fall_glide"), ("ped/fall_fall/h/0", "ped/fall_fall")] {
        let actor = engine(library)
        var sample = NativeRemoteFootAnimation.Snapshot()
        sample.airborne = true
        sample.legacyAirClip = wire
        let pose = actor.update(delta: 1.0/60, nowMilliseconds: 10_000, snapshot: sample)
        try check(pose.blends.contains { $0.clip == clip && $0.weight > 0 }, "Missing first airborne pose " + clip)
        try check(actor.animator.tagged == nil, "Air pose became a scripted task")
        sample.airborne = false
        sample.legacyAirClip = nil
        var settled = pose
        for tick in 1...60 {
            settled = actor.update(delta: 1.0/60, nowMilliseconds: 10_000 + Double(tick)*1000/60, snapshot: sample)
        }
        try check(!settled.blends.contains { $0.clip == clip && $0.weight > 0 }, "Air pose survived landing")
    }
}
func checkStreamPresentation(_ library: NativeSkeletalAnimationLibrary,
                             profiles: [Int: NativeFootWeaponAnimation]) throws {
    var weapons = profiles
    for (id, effect) in [(37, "flamethrower"), (41, "spraycan"), (42, "extinguisher")] {
        var profile = weapons[501]!
        profile.id = id
        profile.use = "stream"
        profile.continuous = id == 41
        weapons[id] = profile
        let owner = DrawOwner(engine(library, NativeFootAnimationStyle(), weapons))
        let heading = Double.pi / 2 + 0.4
        let legacyOwner = DrawOwner(engine(library, NativeFootAnimationStyle(), weapons))
        var legacy = NativeRemoteFootAnimation.Snapshot(weapon: id, aim: 0)
        legacy.legacyStream = (10, true)
        _ = legacyOwner.sample(10, true, legacy)
        let held = legacyOwner.sample(10.03, true, legacy)!
        try check(legacyOwner.engine.streamPresentation?.effect == effect && held.shots.isEmpty,
                  "A legacy stream without BulletSync must render without manufacturing a shot")
        _ = legacyOwner.sample(10.351, true, legacy)
        try check(legacyOwner.engine.streamPresentation == nil, "A stale on-foot receipt kept emitting")
        legacy.legacyStream = (10.36, true)
        _ = legacyOwner.sample(10.37, true, legacy)
        try check(legacyOwner.engine.streamPresentation != nil, "Fresh on-foot receipt did not resume firing")
        legacy.legacyStream = (10.38, false)
        legacy.shots += 1
        _ = legacyOwner.sample(10.39, true, legacy)
        try check(legacyOwner.engine.streamPresentation == nil, "A bullet counter overrode released legacy fire")
        var state = NativeRemoteFootAnimation.Snapshot(heading: heading, weapon: id,
            aim: .pi / 6, aimYaw: 0.4, shots: 50)
        _ = owner.sample(10, true, state)
        try check(owner.engine.streamPresentation == nil, "New actor replayed a historical stream")
        state.shots += 1
        let first = owner.sample(10.02, true, state)!
        let stream = owner.engine.streamPresentation!
        try check(stream.effect == effect && first.shot == (id != 41), "Stream admission waited for a muzzle marker")
        try near(stream.delta, 0.02, "Stream did not receive display elapsed time")
        try near(stream.clock, 0.02, "Stream clock did not start at the current interval")
        try near(stream.direction.x, cos(.pi / 6), "Stream heading and separate remote aim yaw")
        try near(stream.direction.y, 0, "Stream horizontal axis")
        try near(stream.direction.z, 0.5, "Stream pitch axis")
        _ = owner.sample(10.02, true, state)
        try check(owner.engine.streamPresentation == nil, "Duplicate draw emitted a stream twice")
        _ = owner.sample(10.369, true, state)
        try near(owner.engine.streamPresentation!.delta, 0.1, "A slow display delivered a particle burst above the frame cap")
        try near(owner.engine.streamPresentation!.clock, 0.12, "Stream retired before 350 ms from its observation")
        _ = owner.sample(10.370, true, state)
        try check((owner.engine.streamPresentation != nil) == (id == 41), "Stream window did not expire at 350 ms or missed a pending spray refresh")
        if id == 41 {
            for index in 1...11 { _ = owner.sample(10.37 + Double(index) * 0.08, true, state) }
            try near(owner.engine.streamPresentation!.clock, 1, "Continuous stream exceeded its emission clock cap")
            state.aim = nil
            _ = owner.sample(11.27, true, state)
            try check(owner.engine.streamPresentation == nil, "Unaimed stream kept rendering")
            state.aim = 0
            _ = owner.sample(11.29, true, state)
            try near(owner.engine.streamPresentation!.clock, 0.02, "Aim restoration inherited an old emission clock")
            state.weapon = 37
            _ = owner.sample(11.31, true, state)
            try check(owner.engine.streamPresentation == nil, "Weapon change reused a pending stream count")
            state.shots += 1
            _ = owner.sample(11.33, true, state)
            try check(owner.engine.streamPresentation?.effect == "flamethrower", "New weapon missed its own counter advance")
            try near(owner.engine.streamPresentation!.clock, 0.02, "New weapon inherited another stream's emission clock")
            let replacement = DrawOwner(engine(library, NativeFootAnimationStyle(), weapons))
            _ = replacement.sample(11.33, true, state)
            _ = replacement.sample(11.34, true, state)
            try check(replacement.engine.streamPresentation == nil, "Replacement actor inherited an active stream")
            _ = owner.sample(11.35, false, state)
            _ = owner.sample(12, true, state)
            _ = owner.sample(12.02, true, state)
            try check(owner.engine.streamPresentation == nil, "Resumed actor replayed a suspended stream")
            state.shots += 1
            _ = owner.sample(12.04, true, state)
            try check(owner.engine.streamPresentation != nil, "Restored actor rejected a fresh shot")
            state.weapon = 41
            state.shots += 1
            _ = owner.sample(12.06, true, state)
            try check(owner.engine.streamPresentation?.effect == "spraycan", "Immediate switch missed a fresh stream observation")
            try near(owner.engine.streamPresentation!.clock, 0.04, "Continuous holder lost its effect clock across a stream-type switch")
            state.latestShots = 0
            _ = owner.sample(12.08, true, state)
            try check(owner.engine.streamPresentation == nil, "Newest counter rewind left a stale stream active")
        }
    }
}
#endif
do {
    let library=try fixture()
    #if LEGACY_AIR_ANIMATION
    let startingPeer=engine(library,NativeFootAnimationStyle().usingOriginalPlayerTiming(true))
    var startingState=NativeRemoteFootAnimation.Snapshot(originalMovementRequested:false)
    _ = startingPeer.update(delta:1.0/60,nowMilliseconds:0,snapshot:startingState)
    startingState.originalMovementRequested=true;startingState.movement=1
    let startingPose=startingPeer.update(delta:1.0/60,nowMilliseconds:17,snapshot:startingState)
    try check(startingPose.blends.contains{$0.clip=="ped/walk_start" && $0.weight==1},
              "Observed remote idle-to-movement omitted the original start")
    startingState.airborne=true
    let airbornePose=startingPeer.update(delta:1.0/60,nowMilliseconds:34,snapshot:startingState)
    try check(!airbornePose.blends.contains{$0.clip=="ped/walk_start" && $0.weight>0},
              "Remote WALK_START survived airborne ownership")
    // Stock neutral axes can arrive while original stopping root motion still
    // reports sprint velocity. Render the release, not another sprint cycle.
    for replacement in 0..<5 {
        let peer=engine(library,NativeFootAnimationStyle().usingOriginalPlayerTiming(true))
        var state=NativeRemoteFootAnimation.Snapshot(velocity:SIMD3(0,7,0),movement:3,originalMovementRequested:true)
        for i in 0..<90 {_ = peer.update(delta:1.0/60,nowMilliseconds:Double(i)*1000/60,snapshot:state)}
        state.originalMovementRequested=false
        let release=peer.update(delta:1.0/60,nowMilliseconds:1500,snapshot:state)
        try check(release.blends.contains{$0.clip.hasPrefix("ped/run_stop") && $0.weight==1},
                  "Remote neutral axes were replaced by nonzero velocity")
        switch replacement {
        case 0:state.originalMovementRequested=nil
        case 1:state.airborne=true
        case 2:state.riding=true
        case 3:state.paused=true
        default:state.life=0
        }
        let retired=peer.update(delta:1.0/60,nowMilliseconds:1517,snapshot:state)
        try check(!retired.blends.contains{$0.clip.hasPrefix("ped/run_stop") && $0.weight>0},
                  "Remote skid survived task replacement")
    }
    try checkStockGroundTransitions(library)
    try checkStockAirPoses(library)
    for (offset, name) in ["tread","breast","crawl","dive_under","under","glide","jumpout"].enumerated() {
        let owner = engine(library)
        var swimmer = NativeRemoteFootAnimation.Snapshot(movement:1, action:10+offset, pitch:-0.22, usesOriginalSwimPitch:true)
        let pose = owner.update(delta:1.0/60, nowMilliseconds:10_000, snapshot:swimmer)
        try check(pose.blends.contains { $0.clip == "swim/swim_" + name && $0.weight > 0 },
                  "First remote swim frame lost " + name)
        if offset < 3 { try near(Double(pose.figurePitch), swimmer.pitch, "Stock surface angle", 1e-6) }
        swimmer.action = 0
        let settled = try advance(DrawOwner(owner), swimmer, [1.0/60], 0.6).2
        try check(!settled.blends.contains { $0.clip.hasPrefix("swim/") && $0.weight > 0 },
                  "Remote stroke survived returning to land")
    }
    #endif
    let historical=CommandLine.arguments[1]=="historical"
    #if LEGACY_AIR_ANIMATION
    try checkMovingRoofPoses(library)
    #endif
    var steady=NativeRemoteFootAnimation.Snapshot();steady.movement=1;steady.velocity=SIMD3(0,1,0)
    // Independent canonical one-sixtieth updates, without the display adapter.
    let baseline=engine(library);_ = baseline.update(delta:0,nowMilliseconds:10000,snapshot:steady)
    var reference=SIMD2<Double>.zero
    for i in 1...120{reference+=baseline.update(delta:1/60,nowMilliseconds:10000+Double(i)*1000/60,snapshot:steady).travel}
    let low=try advance(DrawOwner(engine(library)),steady,[0.2])
    try near(low.0.y,reference.y,"elapsed root travel lost")
    try check(!historical,"historical cap unexpectedly passed")
    let schedules=[[1.0/15],[1.0/30],[1.0/60],[1.0/120],[0.2],[0.45,0.05],[0.017,0.031,0.009,0.043]]
    for i in 0..<14 {
        let style=NativeFootAnimationStyle(walk:"invented/walk\(i)",run:"invented/run\(i)",sprint:"invented/sprint\(i)")
        for movement in [1.0,2,3] {
            var state=steady;state.movement=movement
            // Warm the sprint blend so this assertion measures elapsed gait
            // phase/travel, separately from variable-step blend integration.
            func warmed()->DrawOwner {let e=engine(library,style);for _ in 0..<60{_ = e.update(delta:1/60,nowMilliseconds:9000,snapshot:state)};return DrawOwner(e)}
            let expected=try advance(warmed(),state,[1.0/60])
            for schedule in schedules {
                let result=try advance(warmed(),state,schedule)
                try near(result.0.y,expected.0.y,"steady gait travel",2e-6)
                try near(result.0.x,expected.0.x,"steady side travel")
                try check(result.1==expected.1,"step events lost or duplicated")
                try check(result.2.blends.count==expected.2.blends.count,"final pose roles")
                for (a,b) in zip(result.2.blends,expected.2.blends) {
                    try check(a.clip==b.clip,"final gait clip");try near(a.time,b.time,"final gait phase",2e-6)
                }
            }
        }
    }
    let owner=DrawOwner(engine(library));let first=owner.sample(100,true,steady)!
    try near(first.travel.y,0,"new owner inherited interval")
    _ = owner.sample(100.2,true,steady)
    for (time,active) in [(Double.nan,true),(101,false),(108,true),(107,true),(109,true),(109,true),(Double.greatestFiniteMagnitude,true)] {
        let frame=owner.sample(time,active,steady)!
        try near(frame.travel.y,0,"rejected/suspended elapsed replayed")
        try check(frame.steps.isEmpty && frame.shots.isEmpty && !frame.shot,"held transient repeated")
    }
    owner.reset();try near(owner.sample(109.2,true,steady)!.travel.y,0,"visibility reentry inherited time")
    try check(owner.sample(109.4,true,steady)!.travel.y>0,"reentry failed to resume")
    let replacement=DrawOwner(engine(library));try near(replacement.sample(109.4,true,steady)!.travel.y,0,"model owner inherited time")
    // The final observed endpoint is sampled in bounded segments: jetpack
    // velocity must not become one large impulse followed by eleven zeros.
    var flying=steady;flying.action=62;flying.movement=0;flying.velocity=SIMD3(0,2,0)
    let flyer=DrawOwner(engine(library));_ = flyer.sample(10,true,flying)
    flying.position=SIMD3(0,0.4,0)
    let flight=flyer.sample(10.2,true,flying)!.flight!
    try near(flight.velocity.y,2,"flight endpoint subdivision velocity")
    try check(flight.bend.x.isFinite && flight.bend.y.isFinite,"flight finite")
    // A redraw at the same instant may contain a corrected network position.
    // It has no elapsed time from which to compute a new velocity.
    let uninterruptedFlyer = DrawOwner(engine(library))
    var ordinary = flying
    ordinary.position = .zero
    _ = uninterruptedFlyer.sample(10, true, ordinary)
    ordinary.position = flying.position
    _ = uninterruptedFlyer.sample(10.2, true, ordinary)
    for index in 1...12 {
        let t = 10.2 + Double(index) / 60
        ordinary.position.y += 2.0 / 60
        let expected = uninterruptedFlyer.sample(t, true, ordinary)!.flight!
        flying.position.y += 2.0 / 60
        _ = flyer.sample(t, true, flying)
        flying.position.x += 0.125
        let duplicate = flyer.sample(t, true, flying)!.flight!
        try near(duplicate.velocity.y, expected.velocity.y, "Duplicate display sample erased remote velocity")
        try near(duplicate.velocity.x, 0, "Correction at identical time produced lateral velocity")
        try near(duplicate.bend.x, expected.bend.x, "Duplicate display sample disturbed forward leg swing")
        try near(duplicate.bend.y, expected.bend.y, "Correction at identical time disturbed lateral leg swing")
    }
    for (time, reset) in [(15.0, false), (14.0, false), (14.1, true)] {
        if reset { flyer.reset() }
        flying.position.x += 100
        let rebased = flyer.sample(time, true, flying)!.flight!
        try near(simd_length(rebased.velocity), 0, "Clock discontinuity retained pre-gap velocity")
        let stationary = flyer.sample(time + 0.01, true, flying)!.flight!
        try near(simd_length(stationary.velocity), 0, "Clock discontinuity invented travel")
        flying.position.y += 0.02
        let moved = flyer.sample(time + 0.02, true, flying)!.flight!
        try near(moved.velocity.y, 2, "Movement failed to resume after clock discontinuity")
    }
    var canopy=steady;canopy.action=54;canopy.movement=0
    let parachute=DrawOwner(engine(library));_ = parachute.sample(10,true,canopy)
    let opening=parachute.sample(10.2,true,canopy)!
    try check(opening.canopySamples.count==12,"canopy target sequence lost")
    var dispatch=CanopyDispatch(skeletalLibrary:library)
    dispatch.sample(opening.flight!,opening.canopySamples)
    let samples=opening.canopySamples.compactMap{$0}
    try check(dispatch.flightCanopyActor!.calls==samples.map(\.time),"canopy targets reordered or duplicated")
    var expectedCanopy=3.75,remaining=1.0
    for c in samples {expectedCanopy+=(c.time*c.time+c.pitch-expectedCanopy)*c.easing;remaining*=1-c.easing}
    try near(dispatch.flightCanopyPoses["remote"]!,expectedCanopy,"moving canopy target dispatch")
    let last=samples.last!
    var distinguishedMovingTarget=false
    for time in [10.4,10.6] {
        let later=parachute.sample(time,true,canopy)!,before=expectedCanopy
        dispatch.sample(later.flight!,later.canopySamples)
        var remaining=1.0
        for c in later.canopySamples.compactMap({$0}) {expectedCanopy+=(c.time*c.time+c.pitch-expectedCanopy)*c.easing;remaining*=1-c.easing}
        try near(dispatch.flightCanopyPoses["remote"]!,expectedCanopy,"later canopy target dispatch")
        let target=later.flight!.canopy!,collapsed=before+(target.time*target.time+target.pitch-before)*(1-remaining)
        if abs(collapsed-expectedCanopy)>1e-5 {distinguishedMovingTarget=true}
    }
    try check(distinguishedMovingTarget,"moving canopy fixture failed to reject collapsed final target")
    var landed=last;landed.landed=true
    dispatch.flightCanopyLanded["remote"]=4
    dispatch.sample(.init(canopy:landed),[nil,landed])
    try near(dispatch.flightCanopyLanded["remote"]!,7,"nil target failed to retire landed anchor")
    let heldCanopy=parachute.sample(11,false,canopy)!
    try check(heldCanopy.canopySamples.isEmpty && heldCanopy.flight!.canopy!.easing==0,"held canopy sequence replayed")
    // A current task edge is latched once; repeated substeps cannot restart it.
    let actor=DrawOwner(engine(library));_ = actor.sample(10,true,steady)
    var script=steady;script.script="ped/handsup/l/1";script.movement=0
    let action=actor.sample(10.2,true,script)!
    try check(actor.engine.animator.tagged==script.script,"script edge lost")
    try check(action.blends.contains{$0.clip=="ped/handsup" && $0.time>0.19},"script restarted each step")
    let weaponData=Data("""
        {"weapons":[{"id":501,"twin":false,"arm":true,"reloads":false,"through":false,
        "loop":{"start":0,"end":0.07,"fire":0.01,"every":0.1},
        "clips":{"fire":"invented/fire","aim":"invented/fire"}}]}
        """.utf8)
    var weapons=try NativeFootWeaponAnimation.load(data:weaponData)
    var twin=weapons[501]!;twin.id=502;twin.twin=true;twin.reloads=true;twin.clips?["reload"]="invented/reload";weapons[502]=twin
    var stream=weapons[501]!;stream.id=503;stream.continuous=true;weapons[503]=stream
    var armed=steady;armed.weapon=501;armed.aim=0;armed.shots=100;armed.movement=0
    let leftOwner = engine(library,NativeFootAnimationStyle(),weapons)
    let rightOwner = engine(library,NativeFootAnimationStyle(),weapons)
    var standard = weapons[501]!
    standard.skill = 1
    var advanced = standard
    advanced.skill = 2
    advanced.loop!.end = 0.19
    advanced.twin = true
    var remote = armed
    remote.weaponAnimation = standard
    _ = leftOwner.update(delta:0.02,nowMilliseconds:0,snapshot:remote)
    _ = rightOwner.update(delta:0.02,nowMilliseconds:0,snapshot:remote)
    remote.weaponAnimation = advanced
    _ = leftOwner.update(delta:0.02,nowMilliseconds:20,snapshot:remote)
    try check(leftOwner.animator.gunLoop?.end == advanced.loop?.end && rightOwner.animator.gunLoop?.end == standard.loop?.end,
              "A skill change on the same gun updates only the receiving player")
    remote.weaponAnimation = nil
    _ = leftOwner.update(delta:0.02,nowMilliseconds:40,snapshot:remote)
    try check(leftOwner.animator.gunLoop?.end == weapons[501]?.loop?.end, "An unskilled snapshot restores its default animation")
    let shooter=DrawOwner(engine(library,NativeFootAnimationStyle(),weapons))
    let initial=shooter.sample(10,true,armed)!
    try check(!initial.shot && initial.shots.isEmpty,"new owner replayed old shot counter")
    armed.shots=103
    let shotFrame=shooter.sample(10.5,true,armed)!
    try check(shotFrame.shot && !shotFrame.shots.isEmpty,"substep shots were discarded")
    try check(shotFrame.shots.count<=3,"snapshot counter invented shots")
    let held=shooter.sample(11,false,armed)!
    try check(!held.shot && held.shots.isEmpty,"suspension repeated shots")
    let resumed=shooter.sample(15,true,armed)!
    try check(!resumed.shot && resumed.shots.isEmpty,"resume replayed shots")
    for fps in [15,30,60,120] {
        let owner=DrawOwner(engine(library,NativeFootAnimationStyle(),weapons))
        var state=armed;state.weapon=501;state.shots=0
        _=owner.sample(20,true,state);state.shots=3
        var emitted=0
        for step in 1...(fps*2){emitted+=owner.sample(20+Double(step)/Double(fps),true,state)!.shots.count}
        try check(emitted==3,"Finishing gun cycle emitted beyond the three observed shots")
        for step in 1...fps {
            let quiet=owner.sample(22+Double(step)/Double(fps),true,state)!
            try check(quiet.shots.isEmpty && !quiet.shot,"Consumed shot counter kept firing")
        }
    }
    for id in [501,502,503] {
        let direct=engine(library,NativeFootAnimationStyle(),weapons)
        let display=DrawOwner(engine(library,NativeFootAnimationStyle(),weapons))
        var state=armed;state.weapon=id;state.shots=0
        _ = direct.update(delta:0,nowMilliseconds:10000,snapshot:state);_ = display.sample(10,true,state)
        for segment in 1...4 {
            if segment==1 {state.shots=3}
            if segment==2 && id==502 {
                try check(direct.animator.reload()>0 && display.engine.animator.reload()>0,"authored twin reload unavailable")
            }
            if segment==3 {state.weapon=0}
            if segment==4 {state.weapon=id;state.shots=4}
            var expectedShots:[Bool]=[],expectedSteps:[String]=[],expectedTravel=SIMD2<Double>.zero
            var shot=false,left=false
            for step in 1...12 {
                let frame=direct.update(delta:1/60,nowMilliseconds:(10+Double(segment-1)*0.2+Double(step)/60)*1000,snapshot:state)
                expectedShots+=frame.shots;expectedSteps+=frame.steps;expectedTravel+=frame.travel
                if frame.shot {shot=true;left=frame.shotLeft}
            }
            let result=display.sample(10+Double(segment)*0.2,true,state)!
            try check(result.shots==expectedShots && result.shot==shot,"single/twin/stream shot sequence")
            if shot {try check(result.shotLeft==left,"last emitted hand lost")}
            try check(result.steps==expectedSteps,"weapon transition steps")
            try near(result.travel.y,expectedTravel.y,"weapon transition travel")
            try check(display.engine.animator.reloading==direct.animator.reloading,"reload/switch state")
        }
    }
    #if LEGACY_AIR_ANIMATION
    try checkStreamPresentation(library, profiles: weapons)
    #endif
    // Each remote owns the existing fixed barrel task. A draw reads this
    // value; repeated timestamps, suspension and rebasing admit no time.
    var minigun=weapons[503]!;minigun.id=38;weapons[38]=minigun
    var aimOnly=steady;aimOnly.weapon=38;aimOnly.aim=0;aimOnly.movement=0
    func barrelAt(_ fps:Int)throws->NativeMinigunBarrel {
        let owner=DrawOwner(engine(library,NativeFootAnimationStyle(),weapons))
        _=owner.sample(30,true,aimOnly)
        for i in 1...fps {_=owner.sample(30+Double(i)/Double(fps),true,aimOnly)}
        let saved=owner.engine.minigunBarrel
        try check(saved.speed>0.44 && saved.angle>0,"Remote aim association never spun original barrel")
        _=owner.sample(31,true,aimOnly);_=owner.sample(35,false,aimOnly);_=owner.sample(40,true,aimOnly)
        try near(owner.engine.minigunBarrel.angle,saved.angle,"Repeated/suspended/rebased remote barrel advanced")
        owner.reset();_=owner.sample(100,true,aimOnly)
        try near(owner.engine.minigunBarrel.angle,saved.angle,"Visibility reset caught up remote barrel")
        let other=engine(library,NativeFootAnimationStyle(),weapons)
        try near(other.minigunBarrel.speed,0,"New remote inherited another barrel")
        try near(other.minigunBarrel.angle,0,"New remote inherited another phase")
        var quiet=aimOnly;quiet.aim=nil
        for i in 1...(fps*8){_=owner.sample(100+Double(i)/Double(fps),true,quiet)}
        try near(owner.engine.minigunBarrel.speed,0,"Released remote association never coasted to rest")
        let rested=owner.engine.minigunBarrel.angle
        for i in 1...fps{_=owner.sample(108+Double(i)/Double(fps),true,quiet)}
        try near(owner.engine.minigunBarrel.angle,rested,"Rested remote barrel kept moving")
        return saved
    }
    let referenceBarrel=try barrelAt(60)
    for fps in [15,30,120] {
        let current=try barrelAt(fps)
        try near(current.speed,referenceBarrel.speed,"Remote barrel speed depends on display rate")
        try near(current.angle,referenceBarrel.angle,"Remote barrel phase depends on display rate",2e-6)
    }
    let remoteBarrelOwner=engine(library,NativeFootAnimationStyle(),weapons)
    _=remoteBarrelOwner.update(delta:0.2,nowMilliseconds:1000,snapshot:aimOnly)
    let read=BarrelRead(minigunBarrel:referenceBarrel,remoteFootAnimations:["r":("same-model",remoteBarrelOwner)])
    for _ in 0..<4 {
        try near(read.sample(.init(ownFoot:true,identity:"r"))!.angle,referenceBarrel.angle,"Local draw selected another owner")
        try near(read.sample(.init(ownFoot:false,identity:"r"))!.angle,remoteBarrelOwner.minigunBarrel.angle,"Remote draw selected local barrel")
    }
    try check(abs(referenceBarrel.angle-remoteBarrelOwner.minigunBarrel.angle)>0.01,"Dispatch control phases were identical")
    try check(read.sample(nil)==nil && read.sample(.init(ownFoot:false,identity:nil))==nil && read.sample(.init(ownFoot:false,identity:"missing"))==nil,"Unowned draw borrowed another actor barrel")
    try near(remoteBarrelOwner.minigunBarrel.angle,read.sample(.init(ownFoot:false,identity:"r"))!.angle,"Reading draw state advanced barrel")
    if CommandLine.arguments.count>2 {
        let data=try Data(contentsOf:URL(fileURLWithPath:CommandLine.arguments[2]))
        guard let owned=NativeSkeletalAnimationLibrary(data:data)else{throw ClockFailure.failed("owned CLP decode")}
        #if LEGACY_AIR_ANIMATION
        try checkStockAirPoses(owned)
        #endif
        let result=try advance(DrawOwner(engine(owned)),steady,[0.2])
        let control=try advance(DrawOwner(engine(owned)),steady,[1.0/60])
        try near(result.0.y,control.0.y,"owned gait elapsed",1e-5)
        try check(result.1==control.1,"owned step events")
        if CommandLine.arguments.count>3 {
            let data=try Data(contentsOf:URL(fileURLWithPath:CommandLine.arguments[3]))
            let definitions=try NativeFootAnimationDefinitions(data:data)
            let json=try JSONSerialization.jsonObject(with:data) as! [String:Any]
            var groups=Set<String>()
            for row in json["peds"] as! [[Any]] where row.count>=5 {
                guard let group=row[2] as? String,let model=row[0] as? String,groups.insert(group).inserted else{continue}
                let style=definitions.style(model:model,library:owned)
                for movement in [1.0,2,3] {
                    var state=steady;state.movement=movement
                    func warmed()->DrawOwner {let e=engine(owned,style);for _ in 0..<60{_ = e.update(delta:1/60,nowMilliseconds:9000,snapshot:state)};return DrawOwner(e)}
                    let expected=try advance(warmed(),state,[1.0/60])
                    for schedule in [[0.2],[1.0/15],[1.0/120],[0.45,0.05]] {
                        let result=try advance(warmed(),state,schedule)
                        try near(result.0.y,expected.0.y,"owned multi-style gait elapsed",2e-5)
                        try check(result.1==expected.1,"owned multi-style step events")
                    }
                }
            }
            try check(!groups.isEmpty,"owned style coverage absent")
        }
    }
    print("PASS \(checks) actual remote-foot clock checks; no GPU/live-world/retail claim")
} catch {print("FAIL \(checks) \(error)");exit(2)}
