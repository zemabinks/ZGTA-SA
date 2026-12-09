import Foundation
import simd

/// Stock player jump attributes, separate from account/stat progression.
/// The original task scales horizontal target and vertical force together.
struct NativeOriginalJumpProfile {
    let fat:Float
    let muscle:Float
    static let initial=NativeOriginalJumpProfile()
    private init() {fat=0;muscle=0}
    init?(fat:Float,muscle:Float) {
        guard fat.isFinite,muscle.isFinite,(0...1000).contains(fat),(0...1000).contains(muscle)else{return nil}
        self.fat=fat;self.muscle=muscle
    }
    var modifier:Double {
        // The fat fraction crosses a Float32 argument boundary before max;
        // the task stores each scaled speed/force later. Use Double between
        // those Float32 boundaries; exact x87 extended precision remains a
        // separate reference concern beyond the qualified numeric witnesses.
        let fatFraction=Double(Float((Double(fat)-200)/800))
        let muscleTerm=(Double(muscle)-50)*Double(Float(-0.1))/950
        return max(Double(Float(0.8)),1+max(0,fatFraction)*Double(Float(-0.2))+muscleTerm)
    }
    var verticalVelocity:Double {
        let force=Float(8.5*modifier)
        // The original stores force/mass in its Float32 velocity vector;
        // convert its world-units-per-50Hz-tick to native metres/second.
        return Double(force/Float(70))*50
    }
    func horizontalVelocity(unmodified:Double)->Double {
        let legacy=Float(unmodified/50)
        guard legacy.isFinite,legacy>=0 else{return 0}
        return Double(Float(Double(legacy)*modifier))*50
    }
}

/// The public 9737 on-foot controller's input acceleration and facing rules.
/// Headings at this boundary use the native protocol: zero +Y, positive +X.
/// Browser headings have the opposite sign; root travel is GTA side/forward.
final class NativeFootLocomotion {
    struct Input {
        var stick = SIMD2<Double>.zero
        var walking = false
        var cameraHeading: Double = 0
        var aiming = false
        var crouching = false
        var guardStance = false
        var originalFightingMovement = false
        var originalPlayerMovement = false
        var gunUp = false
        var armAim = false
        var movingAim = true
        var movingFire = true
        var gunShooting = false
        var attackHeld = false
        var isGun = true
        var hipFire = false
        var poise = false
        var busy = false
        var stunned = false
        var rolling = false
        var swinging = false
        var air = false
        var turningRate: Double = 6.5
        var throwing = false
        var heavy = false
    }
    struct Frame { var ratio: Double; var strafe: SIMD2<Double>?; var heading: Double; var pushing: Bool }
    private var requestedRatio: Double = 0
    private var remainder: Double = 0
    private var smoothedRatio: Double = 0
    private var easedStrafe = SIMD2<Double>.zero
    private var fightStrafe = SIMD2<Double>.zero
    private var wholeBodyAim = false
    private var wantedHeading: Double = 0
    private var knockMomentum:SIMD2<Double>?
    private var knockPhase:Double=0
    var heading: Double = 0
    var requestedMovementRatio: Double { requestedRatio }
    var reportedRatio: Double { wholeBodyAim ? min(1,simd_length(easedStrafe)) : smoothedRatio }
    func reset(heading: Double) {
        self.heading = heading; requestedRatio = 0; remainder = 0; smoothedRatio = 0
        wantedHeading = heading
        easedStrafe = .zero; fightStrafe = .zero; wholeBodyAim = false;knockMomentum=nil;knockPhase=0
    }
    func turn(by angle:Double) {
        guard angle.isFinite else{return}
        heading=wrap(heading+angle);wantedHeading=wrap(wantedHeading+angle)
    }
    func cancelFightingMovement() { fightStrafe = .zero }
    func setKnockMomentum(_ velocity:SIMD3<Double>) {
        guard velocity.x.isFinite,velocity.y.isFinite,velocity.z.isFinite else{return}
        knockMomentum=SIMD2(velocity.x,-velocity.z);knockPhase=0
    }
    /// Archived external knock momentum advances only on grounded foot
    /// motion. Air movement keeps its separately owned launch velocity.
    func groundMomentum(delta:Double)->SIMD3<Float> {
        guard delta.isFinite,delta>0,delta<=0.5,var velocity=knockMomentum else{return .zero}
        var remaining=delta,travel=SIMD2<Double>.zero
        // Preserve the established 50 Hz travel/decay/cutoff. Split the same
        // grounded time across render frames without restarting the decay tick.
        while remaining>0 {
            let step=min(remaining,0.02-knockPhase)
            travel+=velocity*step;remaining-=step;knockPhase+=step
            if knockPhase>=0.02-1e-12 {
                knockPhase=0;velocity*=0.96
                if simd_length_squared(velocity)<0.09 {knockMomentum=nil;break}
            }
            knockMomentum=velocity
        }
        return SIMD3(Float(travel.x),Float(travel.y),0)
    }
    static func supportKnockSide(velocity:SIMD3<Double>,heading:Double)->Int {
        let raw=atan2(velocity.x,velocity.z)+heading,tau=2*Double.pi
        let remainder=(raw+Double.pi).truncatingRemainder(dividingBy:tau)
        let angle=(remainder+tau).truncatingRemainder(dividingBy:tau)-Double.pi
        return abs(angle)<Double.pi/4 ? 0:abs(angle)>3*Double.pi/4 ? 2:angle>0 ? 1:3
    }
    func update(delta dt: Double,input: Input) -> Frame {
        let wasWholeBodyAim = wholeBodyAim
        wholeBodyAim = input.gunUp && !input.armAim && !input.crouching
        let originalOrdinary = input.originalPlayerMovement && !wholeBodyAim && !input.air &&
            !input.crouching && !input.guardStance && !input.poise && !input.throwing && !input.aiming &&
            !input.busy && !input.stunned && !input.rolling && !input.swinging
        let hasInput = simd_length(input.stick) > 0
        if wasWholeBodyAim && !wholeBodyAim { requestedRatio = hasInput ? 1 : 0; smoothedRatio = requestedRatio }
        let crouchedAim = input.crouching && input.aiming
        let push = min(1,crouchedAim ? abs(input.stick.y) : simd_length(input.stick))
        let forbidden = input.busy || input.stunned || input.rolling || input.swinging ||
            (input.gunUp && input.isGun && !input.movingFire && input.gunShooting) ||
            (crouchedAim && input.isGun && input.attackHeld) || (input.aiming && input.isGun && !input.movingAim)
        var target: Double = forbidden ? 0 : push * (128.0 / 60)
        let freeArm = input.aiming && input.armAim && !input.crouching
        if input.walking || (input.aiming && !freeArm) || input.crouching || input.guardStance { target = min(1,target) }
        var wanted = wantedHeading
        if !wholeBodyAim {
            if input.stunned { requestedRatio = max(0,requestedRatio - 7 * dt) }
            else if target <= 0 {
                remainder = originalOrdinary ? 0 : max(0,max(remainder,requestedRatio) - 1.75 * dt)
                requestedRatio = 0
            }
            else {
                wanted = wrap(input.cameraHeading + atan2(input.stick.x,input.stick.y))
                if requestedRatio <= 0 && !originalOrdinary { requestedRatio = min(target,max(0.4,remainder)) }
                remainder = 0; requestedRatio += min(3.5 * dt,max(-3.5 * dt,target-requestedRatio))
            }
        }
        if input.swinging && push > 0 { wanted = wrap(input.cameraHeading + atan2(input.stick.x,input.stick.y)) }
        let hipArm = input.hipFire && input.armAim
        if input.guardStance || input.poise || input.throwing || (input.aiming && !hipArm && (!freeArm || target <= 0)) { wanted = input.cameraHeading }
        wantedHeading = wanted
        let denominator = target > 0 ? max(1,simd_length(input.stick)) : .infinity
        let normal = input.stick / denominator
        // PC fighter control approaches each actor-space movement axis by
        // .07 per 50 Hz tick. Keep this owner separate from whole-body gun
        // aiming and the archived browser's immediate guard direction.
        let originalGuard = input.originalFightingMovement && input.guardStance && !input.air
        if originalGuard {
            let step = 3.5 * dt
            for i in 0..<2 { fightStrafe[i] += min(step,max(-step,normal[i]-fightStrafe[i])) }
        } else { fightStrafe = .zero }
        if wholeBodyAim {
            let step = 3.5 * dt
            if input.stunned {
                for i in 0..<2 { easedStrafe[i] -= min(step,max(-step,easedStrafe[i])) }
            } else if target <= 0 { easedStrafe = .zero }
            else { for i in 0..<2 { easedStrafe[i] += min(step,max(-step,normal[i]-easedStrafe[i])) } }
        } else { easedStrafe = .zero }
        if !input.air {
            if input.guardStance || input.poise || input.throwing || (input.aiming && !input.hipFire && (!freeArm || requestedRatio == 0)) { heading = wanted }
            else if (requestedRatio > 0 && !wholeBodyAim) || (input.swinging && push > 0) || (input.aiming && input.hipFire && !hipArm) {
                heading = wrap(heading + min(input.turningRate * dt,max(-input.turningRate * dt,wrap(wanted-heading))))
            }
        }
        if originalOrdinary { smoothedRatio = requestedRatio }
        else { smoothedRatio += min(6 * dt,max(-6 * dt,requestedRatio-smoothedRatio)) }
        let strafe = originalGuard ? fightStrafe : wholeBodyAim ? easedStrafe : normal
        return Frame(ratio:smoothedRatio,strafe:input.aiming && !freeArm || input.guardStance ? strafe : nil,heading:heading,pushing:push > 0)
    }
    static func worldTravel(_ travel: SIMD2<Double>,heading: Double) -> SIMD3<Float> {
        SIMD3(Float(cos(heading)*travel.x+sin(heading)*travel.y),Float(-sin(heading)*travel.x+cos(heading)*travel.y),0)
    }
    private func wrap(_ angle: Double) -> Double { let value=(angle+Double.pi).truncatingRemainder(dividingBy:2*Double.pi);return (value < 0 ? value+2*Double.pi : value)-Double.pi }
}
