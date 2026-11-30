// SPDX-License-Identifier: AGPL-3.0-only
// Host stand-ins are limited to events, camera, and a level water column. The
// test runner inserts the live dispatch statements from GameViewController
// and WorldRenderer, including the installed-world selection and sprint edge.
private final class SwimDispatch {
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
    // POLICY

    func install(offline: Bool) {
        installedOffline=offline
        swimController.enter(velocity:.zero,rising:0,depth:8)
    }
    func tapRun() {
        // TOUCH
    }
    func frame(hz:Int,forward:Float,buttonA:Bool)->(NativeSwimController.State, Double) {
        let delta=1.0/Double(hz), push=Double(abs(forward)), acceptsInput=acceptsHeldInput
        let pad=Pad(buttonA:Button(isPressed:buttonA))
        var gamepadRunning=false
        if controllerGate.accepts(active:acceptsInput,left:SIMD2(0,forward),right:.zero,triggers:.zero,pressed:buttonA) {
            // PAD
        }
        // TOUCH_RUN
        // RUNNING
        // EDGE
        // EFFORT
        let sample=swimController.step(delta:delta,depth:8)!
        return (swimController.state, hypot(sample.move.x,sample.move.z))
    }
}

for hz in [15,30,60,120] {
    for offline in [true,false] {
        for touch in [true,false] {
            let control=SwimDispatch()
            control.install(offline:offline)
            _=control.frame(hz:hz,forward:0,buttonA:false) // Admit the physical pad in neutral.
            var travel=0.0
            for _ in 0..<hz {
                let (state,metres)=control.frame(hz:hz,forward:1,buttonA:false)
                precondition(state==(offline ? .glide : .under),"Directional input selected the wrong underwater animation")
                travel+=metres
            }
            precondition(offline ? travel==0 : travel>0)
            if touch {control.tapRun()}
            for _ in 0..<hz {
                let (state,metres)=control.frame(hz:hz,forward:0,buttonA:!touch)
                precondition(state == .under && metres>0,"One touch-toggle or one controller A hold must start and sustain strokes")
            }
            if touch {control.tapRun()}
            // The real sprint counter decays on release. Allow it to settle.
            for _ in 0..<hz { _=control.frame(hz:hz,forward:0,buttonA:false) }
            precondition(control.swimController.state == .glide)
        }
    }
}
print("PASS installed swim controls: touch RUN toggle, held controller A, neutral and release at four frame rates; existing network directional strokes retained")
