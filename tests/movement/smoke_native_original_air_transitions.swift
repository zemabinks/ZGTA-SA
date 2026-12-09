// SPDX-License-Identifier: AGPL-3.0-only
private struct AssistState {var rising:Double=1}
private struct AssistHeading {var heading:Double=0}
private final class AssistOwner {
    var footJumped=true,climbJump=false,usesClassicPlayerMovement=true
    var state=AssistState(),locomotion=AssistHeading()
    var footJumpMinimum:Double=0
    var footAirVelocity=SIMD2<Double>(0,8)
    func step(delta:Double) {
        // ACTUAL_MINIMUM_FORWARD_OWNER
    }
}
private func assistance()throws {
    let original=AssistOwner()
    for _ in 0..<120 {original.step(delta:1/60)}
    try near(original.footJumpMinimum,0,"original assistance spent budget without a correction")
    original.footAirVelocity = .zero;original.step(delta:1/60)
    try near(original.footAirVelocity.y,2.5,"late original forward assistance was suppressed")
    try near(original.footJumpMinimum,0.016,"original assistance milliseconds were not truncated")
    original.footAirVelocity=SIMD2(0,8)
    for _ in 0..<120 {original.step(delta:1/60)}
    try near(original.footJumpMinimum,0.016,"unassisted interval consumed the remaining budget")
    original.footAirVelocity=SIMD2(7,0);original.step(delta:1/60)
    try near(original.footAirVelocity.x,7,"forward assistance erased lateral velocity")
    try near(original.footAirVelocity.y,2.5,"second original correction missing")
    try near(original.footJumpMinimum,0.032,"second correction did not accumulate")
    let bounded=AssistOwner()
    for _ in 0..<63 {bounded.footAirVelocity = .zero;bounded.step(delta:1/60)}
    try near(bounded.footJumpMinimum,1.008,"original assistance boundary")
    bounded.footAirVelocity = .zero;bounded.step(delta:1/60)
    try near(bounded.footAirVelocity.y,0,"expired original assistance continued")
    for heading in [0.0,Double.pi/2,Double.pi] {
        let owner=AssistOwner();owner.locomotion.heading=heading;owner.footAirVelocity = .zero
        owner.step(delta:1/60)
        let expected=heading==0 ? SIMD2<Double>(0,2.5):heading==Double.pi ? SIMD2<Double>(0,-2.5):SIMD2<Double>(2.5,0)
        try near(owner.footAirVelocity.x,expected.x,"assistance heading first axis")
        try near(owner.footAirVelocity.y,expected.y,"assistance heading second axis")
    }
    for kind in 0..<4 {
        let owner=AssistOwner();owner.footAirVelocity = .zero
        if kind==0 {owner.footJumped=false}
        else if kind==1 {owner.climbJump=true}
        else {owner.state.rising=kind==2 ? 0:-1}
        owner.step(delta:1/60)
        try near(owner.footAirVelocity.y,0,"unrelated air owner acquired minimum force")
        try near(owner.footJumpMinimum,0,"unrelated air owner consumed budget")
    }
    let browser=AssistOwner();browser.usesClassicPlayerMovement=false
    for _ in 0..<120 {browser.step(delta:1/60)}
    try near(browser.footJumpMinimum,1,"browser assistance clock changed")
    browser.footAirVelocity = .zero;browser.step(delta:1/60)
    try near(browser.footAirVelocity.y,0,"browser inherited original assistance lifetime")
}
private func landingRate(_ library:NativeSkeletalAnimationLibrary,kind:String,clip:String,
                         original:Bool,held:Bool,modifier:Double,expected:Double,dt:Double)throws {
    let e=engine(library);var input=NativeFootAnimation.Input()
    input.ratio=2;input.sprint=true
    for _ in 0..<35 {_=e.update(delta:1/60,input:input)}
    input.land=kind;input.originalLandingSprintHeld=original ? held:nil
    input.originalLandingBodyModifier=modifier
    let first=e.update(delta:0.01,input:input)
    guard let before=first.blends.first(where:{$0.clip==clip})else{throw LandingFailure.failed("landing rate owner did not start")}
    input.land=nil;input.originalLandingBodyModifier=0.8
    let next=e.update(delta:dt,input:input)
    guard let after=next.blends.first(where:{$0.clip==clip})else{throw LandingFailure.failed("landing rate owner disappeared")}
    try near(after.time-before.time,dt*expected,"original landing body rate",1e-9)
    let paused=e.update(delta:0,input:input)
    guard let same=paused.blends.first(where:{$0.clip==clip})else{throw LandingFailure.failed("paused landing lost owner")}
    try near(same.time,after.time,"paused landing advanced body rate")
    cases+=1
}
private func retainedSprintLanding(_ library:NativeSkeletalAnimationLibrary,wasSprinting:Bool,
                                  held:Bool,movingAtContact:Bool,dt:Double,reset:Bool=false)throws {
    let style=NativeFootAnimationStyle().usingOriginalPlayerTiming(true)
    let e=engine(library,style);var input=NativeFootAnimation.Input()
    input.ratio=2;input.sprint=wasSprinting;input.originalMovementRequested=true
    for _ in 0..<35 {_=e.update(delta:1/60,input:input)}
    _=e.launch()
    // Release during the launch and then in flight. The queued jump and air
    // task must retain the ground state, even as the ordinary input changes.
    input.ratio=0;input.sprint=false;input.originalMovementRequested=false
    _=e.update(delta:0.05,input:input)
    input.air="jump";input.originalMovementRequested=nil
    for _ in 0..<12 {_=e.update(delta:1/60,input:input)}
    if reset {e.resetMovementTask();_=e.update(delta:1/60,input:input)}
    input.air=nil;input.land="fallLand";input.originalMovementRequested=movingAtContact
    input.ratio=movingAtContact ? 2:0;input.sprint=movingAtContact
    input.originalLandingSprintHeld=held;input.originalLandingBodyModifier=1.005263157973164
    let first=e.update(delta:dt,input:input)
    guard let pose=first.blends.first(where:{$0.clip=="ped/fall_land"})else{throw LandingFailure.failed("retained sprint landing did not start")}
    let expected=wasSprinting && held && !reset ? 2.010526418685913:1.0052632093429565
    try near(pose.time,dt*expected,"retained original sprint landing state",1e-9)
    // A changed button/stick after contact must not resample the rate.
    input.land=nil;input.sprint=false;input.ratio=0;input.originalLandingSprintHeld=false
    let next=e.update(delta:dt,input:input)
    guard let after=next.blends.first(where:{$0.clip=="ped/fall_land"})else{throw LandingFailure.failed("retained sprint landing disappeared")}
    try near(after.time-pose.time,dt*expected,"landing resampled retained sprint state",1e-9)
    cases+=1
}
@main enum OriginalAirTransitions {
    static func main() {
        do {
            try assistance()
            let library=try fixture()
            for(kind,clip)in [("land","ped/jump_land"),("fallLand","ped/fall_land"),("collapse","ped/fall_collapse")] {
                for held in [false,true] {
                    for dt in [1.0/15,1.0/30,1.0/60,1.0/120] {
                        try landingRate(library,kind:kind,clip:clip,original:true,held:held,
                            modifier:1.005263157973164,expected:held ? 2.010526418685913:1.0052632093429565,dt:dt)
                    }
                }
                try landingRate(library,kind:kind,clip:clip,original:false,held:true,
                    modifier:1.005263157973164,expected:2,dt:1/60)
                for invalid in [Double.nan,.infinity,-1,0,Double.greatestFiniteMagnitude] {
                    try landingRate(library,kind:kind,clip:clip,original:true,held:false,
                        modifier:invalid,expected:1,dt:1/60)
                }
            }
            try landingRate(library,kind:"koSkidBack",clip:"ped/ko_skid_back",original:true,held:true,
                modifier:1.005263157973164,expected:1,dt:1/60)
            for wasSprinting in [true,false] {for held in [true,false] {for moving in [false,true] {
                for dt in [1.0/15,1.0/60,1.0/144] {
                    try retainedSprintLanding(library,wasSprinting:wasSprinting,held:held,movingAtContact:moving,dt:dt)
                }
            }}}
            try retainedSprintLanding(library,wasSprinting:true,held:true,movingAtContact:false,dt:1/60,reset:true)
            print("PASS original air transitions: \(checks) checks, \(cases) landing-rate cases; no full landing-state or hardware claim")
        }catch{print("FAIL original air transitions: \(error)");exit(42)}
    }
}
