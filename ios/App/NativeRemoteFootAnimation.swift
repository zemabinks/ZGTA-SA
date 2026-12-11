import Foundation
import simd

/// Public nC remote-pedestrian wrapper around the same R6 controller used by
/// the local player. Inputs are the decoded/interpolated public snapshot; all
/// coordinates here are GTA Z-up and native clockwise heading.
final class NativeRemoteFootAnimation {
    struct Strike {
        let weapon:Int,origin:SIMD3<Double>,piece:Int?,atMilliseconds:Double
    }
    struct Support {
        let vehicle: String
        let offset: SIMD3<Double>
        let transform: simd_float4x4
        let receivedAt: Double
        let serial: Double
    }
    struct StreamPresentation {
        let effect: String
        let direction: SIMD3<Double>
        let delta: Double
        let clock: Double

        static func effect(for weapon: Int) -> String? {
            switch weapon {
            case 37: return "flamethrower"
            case 41: return "spraycan"
            case 42: return "extinguisher"
            default: return nil
            }
        }
    }
    struct Snapshot {
        var position = SIMD3<Double>.zero
        var heading: Double = 0
        var velocity = SIMD3<Double>.zero
        var movement: Double = 0
        var originalMovementRequested: Bool?
        var airborne = false
        var crouching = false
        var weapon = 0
        var weaponAnimation: NativeFootWeaponAnimation?
        var aim: Double?
        var aimYaw: Double = 0
        var action = 0
        var shots = 0
        var latestShots: Int?
        var life: Double = 100
        var armour: Double = 0
        var down = 0
        var paused = false
        var riding = false
        var pitch: Double = 0
        var usesOriginalSwimPitch = false
        var roll: Double = 0
        var script: String?
        var legacyAirClip: String?
        var legacyJumpTransition: String?
        var originalBodyModifier: Double = 1
        var legacyStream: (receivedAt: Double, firing: Bool)?
        var nearFlooredTarget = false
        var meleeKeys:UInt16?
        var meleeStyle:UInt8=4
        var struck:Strike?
        var support: Support?
    }
    private struct Flight { var at: Double;var jumped: Bool;var fell = false;var fastest: Double = 0 }
    let animator: NativeFootAnimation
    private(set) var minigunBarrel = NativeMinigunBarrel()
    private let weapons: [Int:NativeFootWeaponAnimation]
    private let meleeDefinitions:NativeMeleeDefinitions?
    private let meleeStyles=NativeMeleeStyleController(),meleeInput=NativeMeleeInput()
    private var meleeKeys:UInt16=0,meleeWeapon:Int?
    private var previousAction = 0
    private var previousDown = 0
    private var life: Double?
    private var hitUntil: Double = -.infinity
    private var deathClip: String?
    private var previousScript: String?
    private var previousJumpTransition: String?
    private var fired: Int?
    private var flight: Flight?
    private var ground: Double?
    private var displayTime: Double?
    private var displaySnapshot: Snapshot?
    private var displayFrame: NativeFootAnimation.Frame?
    private var previousSupport: Support?
    private var localSupportVelocity = SIMD3<Double>.zero
    private var streamWeapon: Int?
    private var streamCounterFloor = 0
    private var streamObservedShots: Int?
    private var streamFiredAt: Double?
    private var streamHeld: Double = 0
    private(set) var streamPresentation: StreamPresentation?
    var hasUnsupportedFlight: Bool = false

    init(library: NativeSkeletalAnimationLibrary,style: NativeFootAnimationStyle,weapons: [Int:NativeFootWeaponAnimation],meleeDefinitions:NativeMeleeDefinitions?=nil,fightingStyles:NativeMeleeDefinitions.OriginalFightingStyles?=nil,random: ()->Double = {Double.random(in:0..<1)}) {
        animator = NativeFootAnimation(library:library,style:style,random:random)
        self.weapons = weapons;self.meleeDefinitions=meleeDefinitions
        meleeStyles.install(fightingStyles,duration:library.duration(of:))
    }

    /// A pose owner starts when it is first sampled, rather than inheriting
    /// another actor's last draw. Visibility and application suspension rebase
    /// this clock without resetting the character's animation/task state.
    func resetDisplayClock() {
        displayTime = nil
        displaySnapshot = nil
        previousSupport = nil
        resetStream()
    }

    private func locomotionVelocity(_ state: Snapshot, at time: Double) -> SIMD3<Double> {
        guard let support = state.support, !state.airborne, !state.paused, state.life > 0 else {
            previousSupport = nil
            return state.velocity
        }
        guard (0...0.5).contains(time - support.receivedAt),
              support.offset.x.isFinite, support.offset.y.isFinite, support.offset.z.isFinite else {
            previousSupport = nil
            return .zero
        }
        if let previous = previousSupport, previous.vehicle == support.vehicle {
            if support.serial != previous.serial && support.receivedAt > previous.receivedAt {
                let interval = support.receivedAt - previous.receivedAt
                let travel = support.offset - previous.offset
                // Ignore discontinuities when the peer is corrected or resumes.
                localSupportVelocity = interval <= 0.5 && simd_length(travel) <= 15 * interval + 0.05
                    ? travel / interval : .zero
                previousSupport = support
            }
        } else {
            previousSupport = support
            localSupportVelocity = .zero
        }
        guard let last = previousSupport, time - last.receivedAt <= 0.5 else { return .zero }
        // A direction uses the current vehicle orientation without inheriting
        // its displacement or its movement around the turn.
        let local = SIMD3<Float>(localSupportVelocity)
        let direction = support.transform * SIMD4(local, 0)
        return SIMD3(Double(direction.x), Double(direction.y), Double(direction.z))
    }

    private func resetStream() {
        streamWeapon = nil
        streamObservedShots = nil
        streamFiredAt = nil
        streamHeld = 0
        streamPresentation = nil
    }

    private func observeStream(_ state: Snapshot, latest: Int, pending: Bool, at now: Double) {
        if let legacy = state.legacyStream {
            // Legacy peers report held controls and magazine state separately.
            // The on-foot receipt sets the expiry even if a draw reuses the row.
            streamFiredAt = legacy.firing ? legacy.receivedAt * 1000 : nil
            return
        }
        let shots = min(state.shots, latest)
        if streamWeapon != state.weapon || shots < (streamObservedShots ?? shots) {
            // A gun change must not reuse an outstanding shot from the old weapon.
            streamCounterFloor = min(shots, streamObservedShots ?? shots)
            streamWeapon = state.weapon
            streamFiredAt = nil
        }
        streamObservedShots = shots
        if state.life <= 0 || state.riding || state.paused {
            streamCounterFloor = shots
            streamFiredAt = nil
        }
        if pending, shots > streamCounterFloor { streamFiredAt = now }
    }

    private func sampleStream(_ state: Snapshot, at now: Double, delta: Double) {
        streamPresentation = nil
        guard let effect = StreamPresentation.effect(for: state.weapon),
              let pitch = state.aim, pitch.isFinite, let firedAt = streamFiredAt,
              now - firedAt >= 0, now - firedAt < 350,
              state.life > 0, !state.riding, !state.paused else {
            streamHeld = 0
            return
        }
        let heading = state.heading - state.aimYaw
        guard heading.isFinite else { streamHeld = 0; return }
        streamHeld = min(1, streamHeld + delta)
        let direction = SIMD3(sin(heading) * cos(pitch), cos(heading) * cos(pitch), sin(pitch))
        streamPresentation = .init(effect: effect, direction: direction, delta: delta, clock: streamHeld)
    }

    func update(at time: Double, active: Bool, snapshot observed: Snapshot) -> NativeFootAnimation.Frame? {
        guard active, time.isFinite, (time*1000).isFinite else {
            resetDisplayClock()
            return heldDisplayFrame()
        }
        let before = displayTime, previous = displaySnapshot
        let elapsed = before.map { time - $0 } ?? 0
        if before == nil || elapsed < 0 || elapsed > 0.5 {
            animator.resetFlightMotionSample()
            previousSupport = nil
        }
        var state = observed
        state.velocity = locomotionVelocity(observed, at: time)
        displayTime = time; displaySnapshot = state
        streamPresentation = nil
        let milliseconds = time * 1000
        // A real discontinuity observes the current state at zero elapsed;
        // it cannot replay background time, shots or old flight velocity.
        guard elapsed.isFinite, elapsed >= 0, elapsed <= 0.5 else {
            resetStream()
            displayFrame = update(delta:0,nowMilliseconds:milliseconds,snapshot:state,streamObservationAt:milliseconds)
            return displayFrame
        }
        if elapsed == 0 {
            displayFrame = update(delta:0,nowMilliseconds:milliseconds,snapshot:state,streamObservationAt:milliseconds)
            return displayFrame
        }
        let count = min(30,max(1,Int(ceil(elapsed*60 - 1e-10))))
        let step = elapsed / Double(count)
        var totalTravel = SIMD2<Double>.zero, steps:[String] = [], shots:[Bool] = []
        var shot = false, shotLeft = false
        var canopySamples:[NativeFlightAnimation.Canopy?] = []
        var final:NativeFootAnimation.Frame?
        for index in 1...count {
            var sample = state
            if let previous {
                // Only interpolate observed endpoints. Holding the final
                // position for every substep would invent a velocity impulse
                // followed by zero velocity in the jetpack's leg pendulum.
                let share = Double(index)/Double(count)
                sample.position = previous.position + (state.position-previous.position)*share
                let turn = atan2(sin(state.heading-previous.heading),cos(state.heading-previous.heading))
                sample.heading = previous.heading + turn*share
            }
            let frame = update(delta:step,nowMilliseconds:(time-elapsed+Double(index)*step)*1000,snapshot:sample,
                               streamObservationAt:index == 1 ? milliseconds : nil)
            totalTravel += frame.travel; steps += frame.steps; shots += frame.shots
            if frame.shot { shot = true; shotLeft = frame.shotLeft }
            canopySamples.append(frame.flight?.canopy)
            final = frame
        }
        guard var frame = final else { return heldDisplayFrame() }
        frame.travel = totalTravel; frame.steps = steps; frame.shots = shots
        frame.shot = shot; if shot { frame.shotLeft = shotLeft }
        frame.canopySamples = canopySamples
        displayFrame = frame
        sampleStream(state, at: milliseconds, delta: min(0.1, elapsed))
        return frame
    }

    private func heldDisplayFrame() -> NativeFootAnimation.Frame? {
        guard var frame = displayFrame else { return nil }
        frame.travel = .zero; frame.steps = []; frame.shots = []; frame.shot = false
        frame.canopySamples = []
        frame.flight?.canopy?.easing = 0
        return frame
    }

    func update(delta: Double,nowMilliseconds now: Double,snapshot state: Snapshot,
                streamObservationAt: Double? = nil) -> NativeFootAnimation.Frame {
        let action = state.action & 63
        let feature = !state.riding && ((20...35).contains(action) || action == 36) ? action : 0
        if feature != previousAction { changeAction(from:previousAction,to:feature);previousAction = feature }
        let ordinary = state.weaponAnimation ?? weapons[state.weapon]
        if meleeWeapon != state.weapon {meleeWeapon=state.weapon;meleeStyles.resetSelection();meleeInput.cancel();meleeKeys=0}
        let weapon = meleeStyles.profile(ordinary)
        animator.arm(weapon)
        let sum = state.life+state.armour
        let downKinds = ["koSkidBack","koSpinR","koSkidFront","koSpinL","floorHit","floorHitF"]
        let down = (1...6).contains(state.down) ? downKinds[state.down-1] : nil
        let recent=state.struck.flatMap{now-$0.atMilliseconds<1000 ? $0:nil}
        let side=recent.map{NativePedestrianReaction.incomingSide(from:$0.origin,position:state.position,heading:state.heading)} ?? 0
        if let down,state.life > 0 && previousDown != state.down { _ = animator.knock(down) }
        previousDown = state.down
        if state.life <= 0 {
            if !animator.dead {
                animator.die(down ?? deathClip ?? NativePedestrianReaction.deathKind(weapon:recent?.weapon ?? 0,side:side))
                if let recent,NativePedestrianReaction.losesHead(weapon:recent.weapon,piece:recent.piece){animator.loseHead()}
            }
        } else {
            if animator.dead { animator.revive() }
            if feature != 30 { deathClip = nil }
            if let life,sum < life {
                let hit = NativePedestrianReaction.reaction(.init(weapon:recent?.weapon ?? 22,side:side,piece:recent?.piece ?? 3,
                    still:state.movement < 0.05 && !state.airborne,crouched:state.crouching,damage:life-sum,now:now,until:hitUntil))
                hitUntil = hit.until
                // Remote motion remains snapshot-owned. The original
                // wrapper selects this clip without the local input stun.
                if let kind = hit.kind { animator.flinch(kind) }
            }
        }
        life = sum
        let obstacleJump = state.script == NativeFootAnimation.obstacleJumpWireAnimation
        let falling = (state.script == NativeFootAnimation.fallingWireAnimation || state.legacyAirClip == NativeFootAnimation.fallingWireAnimation) &&
            state.airborne && action == 0 && state.life > 0 && !state.riding
        // The browser can present this through its existing generic script
        // field. Native keeps it in the air lane, with no rooted/script owner.
        let ordinaryAir = state.airborne && action == 0 && state.life > 0 && !state.riding
        let jumping = ordinaryAir && state.legacyAirClip == "ped/jump_glide/l/1"
        let gliding = ordinaryAir && state.legacyAirClip == "ped/fall_glide/l/1"
        let script = state.life > 0 && !state.riding && !obstacleJump && !falling ? Self.manual(state.script) : nil
        if script?.wire != previousScript {
            let old = previousScript;previousScript = script?.wire
            if let old,animator.tagged == old { animator.rest() }
            if let script { _ = animator.act(script.clip,loop:script.how == "l",once:script.how == "o",tag:script.wire) }
        }
        let aiming = state.aim != nil && state.weapon != 0
        let velocity = state.paused ? .zero : state.velocity
        var input = NativeFootAnimation.Input()
        input.originalMovementRequested = !state.airborne && !state.riding && state.life > 0 && !state.paused && action == 0
            ? state.originalMovementRequested : nil
        input.ratio = min(2,state.movement)
        input.sprint = state.meleeKeys.map { $0 & 8 != 0 && state.movement > 1.5 } ?? (state.movement >= 3)
        let transitionChanged = state.legacyJumpTransition != previousJumpTransition
        // Observe an edge even while paused or owned by another task. A
        // later display/resume must not replay a missed launch or landing.
        previousJumpTransition = state.legacyJumpTransition
        let legacyGround = state.meleeKeys != nil && !state.airborne && !state.riding &&
            !state.paused && state.life > 0 && !state.crouching && action == 0 && script == nil
        if legacyGround, transitionChanged, let transition = state.legacyJumpTransition,
           !animator.floored, !animator.acting {
            if transition == "getUpFront" {
                animator.beginRemoteProneRecovery()
            } else if transition == "rolloutLeft" || transition == "rolloutRight" {
                _ = animator.rollOut(transition == "rolloutRight" ? 1 : -1)
            } else if transition == "launch" || transition == "launchR" {
                // A new takeoff supersedes the last flight even if its
                // intervening contact packet was lost or not drawn.
                flight = nil
                _ = animator.launch(originalBodyModifier: state.originalBodyModifier, rightFoot: transition == "launchR")
            } else if ["land", "fallLand", "collapse"].contains(transition),
                      flight != nil || animator.jumpTransitionKind != transition {
                // A velocity-inferred contact may already own this same
                // landing. Its later explicit packet must not rewind it.
                input.land = transition
            }
        }
        if legacyGround {
            input.originalLandingSprintHeld = state.meleeKeys.map { $0 & 8 != 0 }
            input.originalLandingBodyModifier = state.originalBodyModifier
        }
        if input.sprint && animator.sprintSpeed > 0 {
            input.pace = min(1.3,max(1,hypot(velocity.x,velocity.y)/animator.sprintSpeed))
        }
        input.crouch = state.crouching
        if feature == 28 || feature == 36 || (aiming && !((weapon?.arm ?? false) && !state.crouching)) {
            let side = velocity.x*cos(state.heading)-velocity.y*sin(state.heading)
            let forward = velocity.x*sin(state.heading)+velocity.y*cos(state.heading)
            let speed = hypot(side,forward)
            let share = state.movement > 0.05 && speed > 0.001 ? min(1,state.movement)/speed : 0
            input.strafe = SIMD2(side*share,forward*share)
        }
        // Legacy sync carries keys, not browser melee-hit counters. Reconstruct
        // only visual tasks; these inputs never authorize damage or scoring.
        if let keys=state.meleeKeys,let ordinary,ordinary.use=="melee",let definition=meleeDefinitions?[state.weapon] {
            let canAct=state.life>0 && !state.paused && !state.riding && !state.airborne && !animator.busy && !animator.stunned && !animator.rolling && action==0
            let primary=keys&4 != 0,secondary=keys&144==144
            meleeStyles.setStyle(state.meleeStyle)
            if !canAct {meleeInput.cancel()}
            else if !(primary && meleeKeys&4==0),secondary,meleeKeys&144 != 144 {meleeInput.press(weapon:state.weapon,alternate:true)}
            let flags=meleeInput.update(delta:delta,weapon:state.weapon,held:primary,ready:true,canAct:canAct,
                guardHeld:keys&128 != 0,blockHeld:keys&32 != 0,canGuard:meleeStyles.definition(definition)?.blocks==true && weapon?.clip("guardIdle") != nil,firing:animator.firing)
            if flags.attack,!animator.firing,let choice=meleeStyles.candidate(definition:definition,profile:ordinary,alternate:flags.alternate) {
                animator.arm(choice.animation)
                if animator.fire(held:true,aside:state.movement>1 ? "run":state.nearFlooredTarget ? "ground":nil) {
                    meleeStyles.accept(choice);meleeInput.accepted()
                }
            }
            input.guarding=flags.guarding;input.block=flags.blocking
            meleeKeys=keys
        }else {meleeInput.cancel();meleeKeys=0}
        let latest = state.latestShots ?? state.shots
        if fired == nil || latest < fired! { fired = min(state.shots,latest) }
        if state.shots > fired!+3 { fired = state.shots-3 }
        let pending = state.shots > fired!
        if let streamObservationAt { observeStream(state, latest: latest, pending: pending, at: streamObservationAt) }
        if let stream = state.legacyStream, StreamPresentation.effect(for: state.weapon) != nil {
            let age = now - stream.receivedAt * 1000
            let held = stream.firing && age >= 0 && age < 350 && aiming && !state.paused && state.life > 0 && !state.riding
            animator.control(.init(fire: held, aim: aiming, held: held))
        } else if pending {
            _ = animator.fire(held: false, aside:state.movement > 1 ? "run" : state.nearFlooredTarget ? "ground" : nil)
        }
        if state.airborne {
            var current = flight ?? Flight(at:now,jumped:velocity.z > 0)
            current.fastest = max(current.fastest,-velocity.z)
            if velocity.z < -5 && state.position.z-(ground ?? -.infinity) > 4 { current.fell = true }
            if jumping { current.jumped = true; current.fell = false }
            if gliding { current.jumped = false; current.fell = false }
            if falling {current.fell=true}
            input.air = obstacleJump && action == 0 && state.life > 0 && !state.riding ? "climbJump" :
                current.fell ? "fall" : current.jumped ? "jump" : gliding || now-current.at > 350 ? "glide" : nil
            flight = current
        } else {
            ground = state.position.z
            if let previous = flight {
                if input.land == nil && (previous.jumped || now-previous.at > 350) {
                    input.land = previous.fell ? (previous.fastest > 20 ? "koSkidBack":"collapse") : state.movement > 1.5 && state.movement > 0.05 ? "land":"fallLand"
                }
                flight = nil
            }
        }
        input.gun = aiming ? .init(pitch:state.aim ?? 0,yaw:state.aimYaw) : nil
        input.guarding = input.guarding || feature == 28 || feature == 36;input.block = input.block || feature == 28
        if (10...16).contains(action),!state.riding {
            input.swim = .init(state:action-9,rate:state.movement,pitch:state.pitch,
                               originalSurfacePitch:state.usesOriginalSwimPitch ? state.pitch : nil)
            input.swimming = true
        }
        input.position=state.position;input.heading=state.heading
        if (50...62).contains(action),!state.riding {input.fly = .init(state:action-49,pitch:state.pitch,roll:state.roll)}
        hasUnsupportedFlight = false
        var frame = animator.update(delta:delta,input:input)
        minigunBarrel.step(delta:delta,equipped:state.weapon == 38,
            associationTime:animator.gunAssociationTime,loopEnd:animator.gunLoop?.end)
        if frame.shot && pending { fired! += 1 }
        // The original remote wrapper gates a controller marker by the
        // outstanding observed shot counter. A finishing gun cycle alone
        // cannot emit another remote shot after that counter was consumed.
        if !pending {frame.shots=[];frame.shot=false}
        return frame
    }

    private func changeAction(from old: Int,to next: Int) {
        if next == 29 {
            _ = animator.act("knife/kill_knife_player",once:true,blend:8);return
        }
        if next == 30 {
            _ = animator.act("knife/kill_knife_ped_damage",blend:8);deathClip = "knife/kill_knife_ped_die";return
        }
        switch next {
        case 20:_ = animator.act("ped/climb_jump",rooted:true,blend:8)
        case 21:_ = animator.act("ped/climb_idle",loop:true,rooted:true,blend:4)
        case 22:_ = animator.act("ped/climb_pull",rooted:true,cut:true)
        case 23:_ = animator.act("ped/climb_stand",rooted:true,paused:true,blend:4)
        case 24:_ = animator.act("ped/climb_stand",rooted:true,cut:true)
        case 25:_ = animator.act("ped/climb_jump_b",rooted:true,cut:true)
        default:
            if (20...25).contains(old) {
                if old == 24 { _ = animator.act("ped/climb_stand_finish",cut:true,once:true) }
                else if old == 25 { _ = animator.act("ped/climb_jump2fall",rooted:true,cut:true,once:true) }
                else { animator.rest() }
            }
            if next == 26 || next == 27 { _ = animator.roll(next == 27 ? 1:-1) }
        }
        if next == 31 { _ = animator.act("ped/gas_cwr",loop:true) }
        else if old == 31 { animator.rest() }
        if (32...35).contains(next) {
            let clip = ["vend_use","vend_use_pt2","vend_drink_p","vend_eat_p"][next-32]
            _ = animator.act("vending/"+clip,blend:8)
        } else if (32...35).contains(old) { animator.rest() }
    }
    private struct Manual {var wire:String;var clip:String;var how:String}
    private static func manual(_ wire: String?) -> Manual? {
        guard let wire else { return nil }
        let parts = wire.split(separator:"/",omittingEmptySubsequences:false)
        func valid(_ value: Substring) -> Bool {
            !value.isEmpty && value.count <= 24 && value.utf8.allSatisfy { (97...122).contains($0) || (48...57).contains($0) || $0 == 95 }
        }
        guard parts.count == 4,valid(parts[0]),valid(parts[1]),["l","h","o"].contains(String(parts[2])),
              parts[3].count == 1,parts[3].utf8.allSatisfy({(48...57).contains($0)}),!["sex","blowjobz","snm"].contains(String(parts[0])) else { return nil }
        return Manual(wire:wire,clip:String(parts[0])+"/"+String(parts[1]),how:String(parts[2]))
    }
}
