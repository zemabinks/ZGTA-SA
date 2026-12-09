// SPDX-License-Identifier: AGPL-3.0-only
// Host stand-ins are limited to events, camera, and a level water column. The
// test runner inserts the live dispatch statements from GameViewController
// and WorldRenderer, including the installed-world selection and sprint edge.
private final class SurfaceSwimDispatch {
    struct Stick { var value: SIMD2<Float> }
    struct Keys { var moving: Bool; var forward: Float; var sideways: Float }
    var footMovementFromStick = false
    let swimController = NativeSwimController()
    func frame(touch: SIMD2<Float> = .zero, keyboard: Keys = .init(moving:false,forward:0,sideways:0),
               left: SIMD2<Float> = .zero, acceptsInput: Bool = true, mouseOwnsCameraLook: Bool = false,
               mode: NativeInstalledPlayerMode? = .offline, delta: Double = 0.02) {
        let currentVehicle: Int? = nil, stick = Stick(value: touch)
        var forward = touch.y, sideways = touch.x
        let lx = left.x, ly = left.y
        // SURFACE_TOUCH
        // SURFACE_KEY
        // SURFACE_PAD
        // SURFACE_OWNER
        let usesClassicPlayerMovement = mode?.usesClassicMovement == true
        // SURFACE_POLICY
        swimController.steer(push: acceptsInput ? Double(hypot(forward,sideways)) : 0)
        _ = swimController.step(delta:delta,depth:2)
    }
}
for delta in [1.0/30, 1.0/50, 1.0/60, 1.0/120] {
    let key = SurfaceSwimDispatch.Keys(moving:true,forward:1,sideways:0)
    let modes: [NativeInstalledPlayerMode?] = [.offline, .classicMultiplayer, .hostedMultiplayer, nil]
    for mode in modes {
        for source in ["touch","pad","key","mouse"] {
            let owner = SurfaceSwimDispatch()
            let motor = owner.swimController
            motor.enter(velocity:.zero,rising:0,depth:2)
            let controller = source == "pad", keyboard = source == "key"
            for _ in 0..<Int((1/delta).rounded()) {
                owner.frame(touch:controller || keyboard ? .zero : [0,1],
                            keyboard:keyboard ? key : .init(moving:false,forward:0,sideways:0),
                            left:controller ? [0,1] : .zero,mouseOwnsCameraLook:source=="mouse",
                            mode:mode,delta:delta)
            }
            precondition(motor.ratio == 1)
            let analog = mode?.usesClassicMovement == true && (source == "touch" || source == "pad")
            for tick in 1...Int((0.5/delta).rounded()) {
                owner.frame(mouseOwnsCameraLook:source=="mouse",mode:mode,delta:delta)
                let expected = analog ? max(0,1-2.5*Double(tick)*delta) : 0
                precondition(abs(motor.ratio-expected)<1e-8, "Surface neutral ratio for "+source)
                if abs(expected-0.5)>1e-8 { precondition(motor.state == (expected>0.5 ? .breast : .tread)) }
            }
        }
    }
    // A held key takes over touch; an engaged physical stick takes over the key.
    let mixed = SurfaceSwimDispatch()
    mixed.swimController.enter(velocity:.zero,rising:0,depth:2)
    mixed.frame(touch:[0,1],keyboard:key,delta:delta); mixed.frame(delta:delta)
    precondition(mixed.swimController.ratio==0)
    for _ in 0..<Int((1/delta).rounded()) { mixed.frame(touch:[0,1],keyboard:key,left:[0,1],delta:delta) }
    mixed.frame(delta:delta)
    precondition(abs(mixed.swimController.ratio-(1-2.5*delta))<1e-8)
    mixed.frame(touch:[0,0.25],delta:delta)
    precondition(mixed.swimController.ratio==0.25,"Non-neutral stick reduction must reach the new target immediately")
    mixed.frame(acceptsInput:false,delta:delta)
    precondition(mixed.swimController.ratio==0 && !mixed.footMovementFromStick)
}
print("PASS installed surface release: touch, gamepad, keyboard, mouse camera, mixed ownership and blocked controls at four cadences")
// MODE
private final class SwimDispatch {
    // Physics itself is tested with actual Rapier bodies in the separate
    // original-gravity gate. This boundary observes mode routing here.
    final class GravityBoundary {
        var original=false
        func setOriginalGravityProfile(_ value:Bool)->Bool{original=value;return true}
    }
    final class VehicleBoundary {let world=GravityBoundary()}
    let groundVehicle:VehicleBoundary?=VehicleBoundary()
    struct Button { var isPressed: Bool }
    struct Pad { var buttonA: Button }
    struct ViewState { var originalCoughing=false; var wearingJetpack=false }
    let renderer: ViewState? = ViewState()
    let context = NativeGameBindings.Context(mode: .swim)
    let keyboard = NativeGameBindings.Frame()
    let jetpackTouchControls=false, gasPressed=false, health=100, cameraPitch=0.0
    var acceptsHeldInput=true, run=false, sprintWasHeld=false, pendingSprintTap=false, pendingDive=false
    var controllerGate=NativeControllerInputGate(), stamina=NativeStamina()
    let sprintController=NativeSprintController(), swimController=NativeSwimController()
    let swimAnimation = NativeSwimAnimation(duration: { _ in 1.5 })
    var footAnimator: SwimDispatch? { self }
    var originalSwimStrokeRate: Double { swimAnimation.strokeSpeed }
    var originalSwimRootVelocity: SIMD2<Double>? { swimAnimation.rootVelocity }
    var footAnimationFrame: NativeSwimAnimation.Frame?
    var coveredStrokeBlend = false
    var coveredReleaseBlend = false
    // POLICY

    func install(mode: NativeInstalledPlayerMode) {
        installedPlayerMode = mode
        swimAnimation.usesOriginalPlayerTiming = mode.usesClassicMovement
        precondition(groundVehicle?.world.original == mode.usesClassicMovement,"Mode did not route its gravity profile")
        swimController.enter(velocity:.zero,rising:0,depth:8)
    }
    func tapRun() {
        // TOUCH
    }
    func frame(hz:Int,forward:Float,buttonA:Bool)->(NativeSwimController.State, Double) {
        // Door walking cannot run while swimming; keep that separate task
        // inactive in this literal swimming/sprint control carrier.
        let approachingDoor=false
        let delta=1.0/Double(hz), push=Double(abs(forward)), acceptsInput=acceptsHeldInput
        let pad=Pad(buttonA:Button(isPressed:buttonA))
        var gamepadRunning=false
        if controllerGate.accepts(active:acceptsInput,left:SIMD2(0,forward),right:.zero,triggers:.zero,pressed:buttonA) {
            // PAD
        }
        // TOUCH_RUN
        // RUNNING
        // EDGE
        let previousBreathUnits = swimController.remainingBreath
        let previousStoredRate = swimAnimation.strokeSpeed
        let weight = footAnimationFrame?.blends.first(where: { $0.clip == "swim/swim_under" })?.weight ?? 0
        // EFFORT
        let sample=swimController.step(delta:delta,depth:8,strokeEffort:previousStrokeEffort,originalMoveVelocity:previousSwimRootVelocity)!
        let state = swimController.state
        let expectedRate = usesClassicPlayerMovement ? 1 + previousStoredRate * weight : (state == .under ? 2 : 1)
        let expectedUnits = max(0,previousBreathUnits - 50 * delta * expectedRate)
        // The original owner stores Float32 units at its destination's
        // stat-derived capacity. The browser retains Float64/1150 units.
        let storedUnits = usesClassicPlayerMovement ? Double(Float(expectedUnits)) : expectedUnits
        precondition(abs(swimController.remainingBreath - storedUnits) < 1e-9, "Breath must follow the playing stroke for the active movement profile")
        if weight > 0 && weight < 1 {
            if state == .under { coveredStrokeBlend = true }
            if state == .glide { coveredReleaseBlend = true }
        }
        footAnimationFrame = swimAnimation.update(delta:delta,input:.init(state:state.rawValue,pace:swimController.pace))
        return (swimController.state, hypot(sample.move.x,sample.move.z))
    }
}

precondition(NativeInstalledPlayerMode(offline:true,legacySAMP:false) == .offline)
precondition(NativeInstalledPlayerMode(offline:false,legacySAMP:true) == .classicMultiplayer)
precondition(NativeInstalledPlayerMode(offline:false,legacySAMP:false) == .hostedMultiplayer)
for hz in [15,30,60,120] {
    for mode in [NativeInstalledPlayerMode.offline, .classicMultiplayer, .hostedMultiplayer] {
        let classic = mode != .hostedMultiplayer
        for touch in [true,false] {
            let control=SwimDispatch()
            control.install(mode:mode)
            _=control.frame(hz:hz,forward:0,buttonA:false) // Admit the physical pad in neutral.
            var travel=0.0
            for _ in 0..<hz {
                let (state,metres)=control.frame(hz:hz,forward:1,buttonA:false)
                precondition(state==(classic ? .glide : .under),"Directional input selected the wrong underwater animation")
                travel+=metres
            }
            precondition(classic ? travel==0 : travel>0)
            if touch {control.tapRun()}
            for _ in 0..<hz {
                let (state,metres)=control.frame(hz:hz,forward:0,buttonA:!touch)
                precondition(state == .under && metres>0,"One touch-toggle or one controller A hold must start and sustain strokes")
            }
            if touch {control.tapRun()}
            // The real sprint counter decays on release. Allow it to settle.
            for _ in 0..<hz { _=control.frame(hz:hz,forward:0,buttonA:false) }
            precondition(control.swimController.state == .glide)
            precondition(control.coveredStrokeBlend && control.coveredReleaseBlend)
        }
    }
}
for duration in [0.5, 32.0/30, 1.4] {
    for mode in [NativeInstalledPlayerMode.offline, .classicMultiplayer, .hostedMultiplayer] {
        let classic = mode != .hostedMultiplayer
        let motor = NativeSwimController()
        motor.usesOriginalStrokeControl = mode.usesClassicMovement
        motor.setSpeeds(breast:nil,crawl:nil,under:nil,diveDuration:duration)
        motor.enter(velocity:.zero,rising:0,depth:1.8)
        motor.steer(dive:true)
        let deadline = classic ? duration : 1.07
        let dt = 1.0 / 120
        let entry = motor.step(delta:dt,depth:2.5)!
        let feet = SIMD3<Double>(12, -8, 2)
        let surface = SIMD3<Double>(12.4, -8, 4.5)
        let splash = entry.diveSplash(feet:feet, heading:.pi/2, waterLevel:4.5, camera:surface)
        precondition(splash == surface)
        precondition(entry.diveSplash(feet:feet, heading:.pi/2, waterLevel:4.5, camera:surface + SIMD3(0,0,25)) != nil)
        precondition(entry.diveSplash(feet:feet, heading:.pi/2, waterLevel:4.5, camera:surface + SIMD3(0,0,25.01)) == nil)
        precondition(motor.state == .dive)
        var elapsed = 0.0
        repeat {
            precondition(!motor.step(delta:dt,depth:2.5)!.beganDive, "Repeated a splash within one dive")
            elapsed += dt
            precondition((elapsed < deadline) == (motor.state == .dive), "Dive ended out of step with its clip at \(elapsed) / \(deadline)")
        } while elapsed < deadline
        precondition(motor.state == .glide)
    }
}
print("PASS installed swim controls: touch RUN toggle, held controller A, neutral and release at four frame rates; classic multiplayer glide and hosted multiplayer directional strokes")

// PC surface resistance samples the breaststroke and crawl associations
// together, even when their fading weights overlap.
for (breast, crawl, target) in [(0.0,0.0,0.55), (1,0,0.4), (0,1,0.2),
                                (0.25,0.5,0.3375), (1,0.5,0.5)] {
    let blends = [NativeSkeletalBlend(clip:"swim/swim_breast",weight:breast),
                  NativeSkeletalBlend(clip:"swim/swim_crawl",weight:crawl),
                  NativeSkeletalBlend(clip:"swim/swim_tread",weight:1)]
    let depth = NativeSwimAnimation.surfaceSubmergence(blends)
    precondition(abs(depth-target) < 1e-10)
    let motor = NativeSwimController()
    motor.usesOriginalStrokeControl = true
    motor.enter(velocity:.zero,rising:0,depth:2)
    let still = motor.step(delta:1.0/60, depth:1+target, surfaceSubmergence:depth)!
    precondition(abs(still.rise) < 1e-10, "A stationary swimmer was displaced from the posed waterline")
}
for hz in [30, 50, 60, 120] {
    for sign in [-1.0, 1.0] {
        let motor = NativeSwimController()
        motor.usesOriginalStrokeControl = true
        motor.enter(velocity:.zero,rising:0,depth:2)
        var rise = 0.0
        for _ in 0..<hz {
            rise = motor.step(delta:1.0/Double(hz),depth:sign > 0 ? 2.95 : 0.2)!.rise
        }
        precondition(abs(rise - sign*250/Double(hz)) < 1e-8, "Unexpected PC vertical speed limit")
    }
}
print("PASS classic waterline from stroke blends and vertical resistance at four simulation cadences")

// Compare the two water probes, fixed-step damping and rendered body angle
// on a sloping water plane. Rotating the swimmer reverses the sampled slope.
for hz in [30, 50, 60, 120] {
    let dt = 1.0 / Double(hz)
    let feet = SIMD3<Float>(5, 6, 8)
    for facing: Float in [0, .pi / 2, .pi, -.pi / 2] {
        let motor = NativeSwimController()
        motor.usesOriginalStrokeControl = true
        motor.enter(velocity: .zero, rising: 0, depth: 2)
        motor.steer(push: 1, sprint: 1)
        _ = motor.step(delta: dt, depth: 2)
        var points: [SIMD3<Float>] = []
        motor.sampleCrawlSurface(feet: feet, heading: facing) {
            points.append($0)
            return 10 + 0.125 * $0.x - 0.25 * $0.y
        }
        let expected = atan(Double(0.125 * sin(facing) - 0.25 * cos(facing)))
        _ = motor.step(delta: dt, depth: 2)
        precondition(points.count == 2 && points.allSatisfy { $0.z == 9 })
        precondition(abs(motor.pitch - expected) < 1e-6)
        var missing = 0
        motor.sampleCrawlSurface(feet: feet, heading: facing) { _ in
            missing += 1
            return missing == 1 ? 12 : nil
        }
        precondition(abs(motor.pitch - expected) < 1e-6, "Missing shoreline probe reset the last slope")
        let animator = NativeSwimAnimation { _ in 1.0 }
        let frame = animator.update(delta: dt, input: .init(state: 3, pitch: motor.pitch, originalSurfacePitch: motor.surfacePitch))
        precondition(abs(frame.figurePitch - expected) < 1e-6)
        motor.steer()
        _ = motor.step(delta: dt, depth: 2)
        precondition(abs(motor.pitch - expected * pow(0.95, 50 * dt)) < 1e-6)
        motor.stop()
        precondition(motor.surfacePitch == nil && motor.pitch == 0)
    }
}
print("PASS original crawl body pitch, shore probes and stroke release at four cadences")

// Step the swim controller at the foot motor's fixed rate and aggregate its hits at different display rates.
// The final positive breath tick is a separate event from the first injury.
for classic in [true, false] {
    let motor = NativeSwimController()
    motor.usesOriginalStrokeControl = classic
    motor.enter(velocity: .zero, rising: 0, depth: 8)
    while motor.breath > 0 {
        let sample = motor.step(delta: 0.02, depth: 8)!
        let finalBrowserTick = !classic && motor.breath == 0
        precondition(abs(sample.hurt - (finalBrowserTick ? 0.99 : 0)) < 1e-8)
    }
    let fixed = 1.0 / 60
    for hz in [15, 30, 50, 60, 120] {
        for (effort, expected) in [(0.0, 0.66), (0.5, 0.99), (1.0, 1.65)] {
            var carry = 0.0, total = 0.0, steps = 0
            for _ in 0..<hz {
                carry += 1.0 / Double(hz)
                while carry + 1e-10 >= fixed {
                    carry -= fixed
                    total += motor.step(delta: fixed, depth: 8, strokeEffort: effort)!.hurt
                    steps += 1
                }
            }
            precondition(steps == 60)
            precondition(abs(total - (classic ? expected * 60 : 49.5)) < 1e-8)
        }
    }
    motor.ashore(0.1)
    precondition(motor.breath > 0 && motor.step(delta: fixed, depth: 8)!.hurt == 0)
    motor.revive()
    precondition(motor.breath == 1)
}
print("PASS breath depletion, stroke-weighted injuries, recovery and browser behavior at five display rates")
