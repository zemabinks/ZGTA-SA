// SPDX-License-Identifier: AGPL-3.0-only
// The driver includes the authored CLP helpers from the landing gate, then
// compiles this against the actual animation implementation.

func seeded(_ library:NativeSkeletalAnimationLibrary,_ phase:Double,_ style:NativeFootAnimationStyle=NativeFootAnimationStyle())->NativeFootAnimation{
    NativeFootAnimation(library:library,style:style,random:{phase})
}
func selected(_ e:NativeFootAnimation,_ input:NativeFootAnimation.Input)throws->String{
    try near(e.launch(),0.2,"launch delay changed",1e-6)
    let f=e.update(delta:0.01,input:input)
    let names=Set(["ped/jump_launch","ped/jump_launch_r"])
    guard let blend=f.blends.first(where:{names.contains($0.clip) && $0.weight>0})else{throw LandingFailure.failed("missing launch pose")}
    return blend.clip
}

func originalLaunchRate() throws {
    let style = NativeFootAnimationStyle().usingOriginalPlayerTiming(true)
    let names = Set(["ped/jump_launch", "ped/jump_launch_r"])
    for duration in [Float(0.2),Float(0.8)] {
        let library = try fixture(launchTravel:0.4,launchDuration:duration)
        for rate in [0.800000011920929,1,1.0052632093429565] {
            for schedule in [[1.0/15],[1.0/60],[1.0/144],[0.011,0.029,0.017,0.023]] {
                let player = seeded(library,0,style)
                let delay = player.launch(originalBodyModifier:rate)
                try near(delay,Double(duration)/rate,"original launch body rate and queued delay differ")
                var elapsed=0.0,index=0
                while elapsed < delay-1e-10 {
                    let dt=min(schedule[index % schedule.count],delay-elapsed)
                    let frame=player.update(delta:dt,input:.init())
                    elapsed+=dt;index+=1
                    guard let pose=frame.blends.first(where:{names.contains($0.clip) && $0.weight>0}) else {
                        throw LandingFailure.failed("original launch retired before its rate-adjusted finish")
                    }
                    try near(pose.time,min(Double(duration),elapsed*rate),"original launch body rate clock")
                    try near(pose.weight,min(1,8*elapsed),"launch blend used clip rate instead of elapsed time")
                    let paused=player.update(delta:0,input:.init())
                    try near(paused.travel.y,0,"paused body-rate launch replayed root")
                }
                cases+=1
            }
        }
        let browser=seeded(library,0)
        try near(browser.launch(originalBodyModifier:0.8),min(0.5,Double(duration)),"browser inherited original launch clock")
    }
    for invalid in [Double.nan,Double.infinity,-Double.infinity,0,-1,1e100,1e-300] {
        let player=seeded(try fixture(),0,style)
        try near(player.launch(originalBodyModifier:invalid),Double(Float(0.2)),"invalid launch modifier changed delay")
        let pose=player.update(delta:0.05,input:.init()).blends.first{names.contains($0.clip)}
        try near(pose?.time ?? -1,0.05,"invalid launch modifier changed playback")
    }
}

func originalTakeoff() throws {
    let library = try fixture(launchTravel:0.4)
    let names = Set(["ped/jump_launch", "ped/jump_launch_r"])
    let style = NativeFootAnimationStyle().usingOriginalPlayerTiming(true)
    for schedule in [[1.0/15],[1.0/30],[1.0/60],[1.0/120],[1.0/144],[0.011,0.029,0.017,0.023]] {
        for airborne in [false,true] {
            let e = seeded(library,0,style)
            var input = NativeFootAnimation.Input()
            let length = e.launch()
            var elapsed = 0.0, index = 0, travel = 0.0
            while elapsed < length {
                let dt = min(schedule[index % schedule.count], length-elapsed)
                let f = e.update(delta:dt,input:input)
                elapsed += dt; index += 1
                guard let b = f.blends.first(where:{ names.contains($0.clip) && $0.weight>0 }) else {
                    throw LandingFailure.failed("original takeoff faded before launch completion")
                }
                try near(b.weight,min(1,8*elapsed),"original takeoff faded before launch completion")
                try near(b.time,elapsed,"original takeoff clock")
                try near(f.travel.y,Double(Float(dt/length*0.4))*b.weight,"original takeoff root lost its association",1e-6)
                travel += f.travel.y
                let frozen = e.update(delta:0,input:input)
                try near(frozen.travel.y,0,"zero-time launch replayed root")
                try check(e.gateHasMovementAction,"zero-time launch retired the task")
            }
            try check(travel>0.27 && travel<0.4,"original takeoff lost most of its root travel")
            if airborne { input.air = "jump" }
            var fade = 1.0, retired = false
            for _ in 0..<30 {
                let f = e.update(delta:0.01,input:input)
                fade = max(0,fade-0.08)
                let b = f.blends.first(where:{names.contains($0.clip)})
                try near(b?.weight ?? 0,fade,"original takeoff handoff did not fade at8/s")
                try near(f.travel.y,0,"completed takeoff replayed its root")
                if !e.gateHasMovementAction { retired = true; break }
            }
            try check(retired,"completed or blocked original launch never retired")
            cases += 1
        }
    }
    for interruption in ["cancel","reset","replace"] {
        let e = seeded(library,0,style)
        _ = e.launch(); _ = e.update(delta:0.08,input:.init())
        if interruption == "cancel" { e.cancelQueuedLaunch() }
        else if interruption == "reset" { e.resetMovementTask() }
        else { try check(e.roll(1),"launch replacement failed") }
        let f = e.update(delta:0.01,input:.init())
        try check(!f.blends.contains{names.contains($0.clip)},"interrupted launch retained its association")
    }
    // The independently selected original task must not change the browser
    // profile's existing early-fade behavior.
    let browser = seeded(library,0)
    _ = browser.launch()
    for _ in 0..<20 { _ = browser.update(delta:0.01,input:.init()) }
    try check(!browser.gateHasMovementAction,"browser launch lifetime changed")
    let missing = try fixture(omitLaunch:true)
    let candidate = seeded(missing,0,style), control = seeded(missing,0,style)
    try check(candidate.roll(1) && control.roll(1),"missing-launch replacement setup")
    try near(candidate.launch(),0,"missing launch manufactured a delay")
    for _ in 0..<70 {
        let a = candidate.update(delta:0.01,input:.init())
        let b = control.update(delta:0.01,input:.init())
        try near(a.travel.y,b.travel.y,"missing launch relabeled the previous action")
        try near(a.blends.first{$0.clip=="ped/crouch_roll_r"}?.weight ?? 0,
                 b.blends.first{$0.clip=="ped/crouch_roll_r"}?.weight ?? 0,
                 "missing launch changed another action's fade")
    }
}
do{
    let l=try fixture()
    // With no active gait association, a randomized initialization phase does
    // not supply a foot choice. Include both a cold owner and evaluated idle.
    for phase in [0.8,0.501,0.999,0.193,0.0]{
        for cold in [true,false]{
            let e=seeded(l,phase);let input=NativeFootAnimation.Input()
            if !cold{_ = e.update(delta:0,input:input)}
            try check(try selected(e,input)=="ped/jump_launch","idle launch used a randomized gait phase")
            cases+=1
        }
    }
    let phases:[(Double,Bool)]=[(0,false),(0.132,false),(0.1329999,false),(0.133,true),
        (0.193,true),(0.49,true),(0.5,true),(0.6329,true),(0.633,true),(0.6331,false),(0.8,false),(0.999,false)]
    for (phase,right) in phases{
        for ratio in [0.7,1.6,2.0]{
            let e=seeded(l,phase);var input=NativeFootAnimation.Input();input.ratio=ratio
            _ = e.update(delta:0,input:input)
            try check(try selected(e,input)==(right ? "ped/jump_launch_r":"ped/jump_launch"),"active gait launch phase/strict wrap")
            cases+=1
        }
    }
    // Float association thresholds have distinct selection and acceptance
    // comparisons. Exactly-threshold priority does not fall through to a
    // lower-priority gait with a larger weight.
    for (ratio,right) in [(0.3,false),(0.30001,true),(1.3,false),(1.29999,true),(1.30001,true)]{
        let e=seeded(l,0.193);var input=NativeFootAnimation.Input();input.ratio=ratio
        _ = e.update(delta:0,input:input)
        try check(try selected(e,input)==(right ? "ped/jump_launch_r":"ped/jump_launch"),"walk/run blend threshold")
        cases+=1
    }
    for (warm,right) in [(0.05998,true),(0.06,false),(0.06002,true)]{
        let e=seeded(l,0.193);var input=NativeFootAnimation.Input();input.ratio=2;input.sprint=true
        let f=e.update(delta:warm,input:input)
        try check(try gait(f,e,l)>0.133 && gait(f,e,l)<0.633,"authored threshold phase control")
        try check(try selected(e,input)==(right ? "ped/jump_launch_r":"ped/jump_launch"),"sprint priority blend threshold")
        cases+=1
    }
    var sharedStyle=NativeFootAnimationStyle();sharedStyle.sprint=sharedStyle.run
    for (warm,right) in [(0.05998,true),(0.06,false),(0.06002,true)]{
        let e=seeded(l,0.193,sharedStyle);var input=NativeFootAnimation.Input();input.ratio=2;input.sprint=true
        _ = e.update(delta:warm,input:input)
        try check(try selected(e,input)==(right ? "ped/jump_launch_r":"ped/jump_launch"),"shared clip collapsed distinct gait association weights")
        cases+=1
    }
    var missing=NativeFootAnimationStyle();missing.walk="invented/missing-walk";missing.run="invented/missing-run";missing.sprint="invented/missing-sprint"
    let absent=seeded(l,0.8,missing);var moving=NativeFootAnimation.Input();moving.ratio=2
    _ = absent.update(delta:0,input:moving)
    try check(try selected(absent,moving)=="ped/jump_launch","missing gait manufactured active association")
    let stale=seeded(l,0.193);var active=NativeFootAnimation.Input();active.ratio=0.7
    _ = stale.update(delta:0,input:active)
    try check(try selected(stale,active)=="ped/jump_launch_r","active association setup")
    stale.cancelQueuedLaunch();active.ratio=0
    _ = stale.update(delta:0,input:active)
    try check(try selected(stale,active)=="ped/jump_launch","idle retained obsolete gait association weight")
    let changed=seeded(l,0.193);active.ratio=0.7
    _ = changed.update(delta:0,input:active)
    changed.setModelStyle(missing)
    _ = changed.update(delta:0,input:active)
    try check(try selected(changed,active)=="ped/jump_launch","skin replacement retained unavailable gait associations")
    cases+=2
    for schedule in [[1.0/15],[1.0/30],[1.0/60],[1.0/120],[0.011,0.029,0.017,0.023]]{
        let e=seeded(l,0.193);var input=NativeFootAnimation.Input();input.ratio=0.7
        var time=0.0,index=0
        while time<0.2-1e-10{let dt=min(schedule[index%schedule.count],0.2-time);_ = e.update(delta:dt,input:input);time+=dt;index+=1}
        try check(try selected(e,input)=="ped/jump_launch_r","matching elapsed gait changed launch foot across frame rates")
        cases+=1
    }
    // Replacing a landing with a jump removes the old landing owner. Finishing
    // that launch must not inherit its gait-restart capability.
    let interrupted=seeded(l,0.193);var input=NativeFootAnimation.Input();input.ratio=0.7;input.land="fallLand"
    _ = interrupted.update(delta:0.013,input:input);input.land=nil
    _ = try selected(interrupted,input)
    var completed=false
    for _ in 0..<100{
        _ = interrupted.update(delta:0.013,input:input)
        if !interrupted.gateHasMovementAction{
            try check(try gait(interrupted.update(delta:0,input:input),interrupted,l)>0.0001,"launch inherited interrupted landing restart")
            completed=true;break
        }
    }
    try check(completed,"interrupted landing launch never completed")
    try originalTakeoff()
    try originalLaunchRate()
    print("PASS jump launch: \(checks) checks, \(cases) authored cases; no rendered/retail claim")
}catch{print("FAIL jump launch after \(checks): \(error)");exit(2)}
