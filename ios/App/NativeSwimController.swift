import Foundation
import simd

/// Literal public module 19863.dp movement/oxygen state, using Rapier Y-up
/// axes and browser yaw. Caller supplies water depth above the player's feet.
final class NativeSwimController {
    struct OriginalBreathProfile: Equatable {
        let stamina: Float
        let lungCapacity: Int
        init?(stamina: Double, lungCapacity: Int) {
            guard stamina.isFinite, (0...1000).contains(stamina), (0...1000).contains(lungCapacity) else { return nil }
            self.stamina = Float(stamina); self.lungCapacity = lungCapacity
        }
        var maximum: Double {
            // Original stat case8 adds the integer lung stat and Float32
            // stamina before scaling; the player data stores a Float32.
            Double(Float(1000 + (Double(stamina) + Double(lungCapacity)) * Double(Float(0.0005)) * 3000))
        }
    }
    typealias V = SIMD3<Double>
    enum State: Int { case tread = 1, breast, crawl, dive, under, glide, out }
    struct Output {
        var move: V = .zero
        var rise: Double = 0
        var hurt: Double = 0
        var beganDive = false

        /// GTA world coordinates. Place the dive effect at the water surface,
        /// ahead of the swimmer even when the camera orbits independently.
        func diveSplash(feet: V, heading: Double, waterLevel: Double, camera: V) -> V? {
            guard beganDive else { return nil }
            let point = V(feet.x + 0.4 * sin(heading), feet.y + 0.4 * cos(heading), waterLevel)
            return simd_distance_squared(camera, point) <= 625 ? point : nil
        }
    }
    private struct Haul { var from: V;var to: V;var time: Double }
    private(set) var on = false
    private(set) var state: State = .tread
    private(set) var ratio: Double = 0
    private var angle: Double = 0
    private var floatTurn: Double = 0
    private var elapsed: Double = 0
    private var ashoreTime: Double = 0
    private var surfaceOffset: Double = 0.55
    private var oxygen: Double = 1150
    private var originalBreathProfile: OriginalBreathProfile?
    private var splashed = false
    private var haul: Haul?
    private var push: Double = 0
    private var sprint: Double = 0
    private var diveRequested = false
    /// The original player uses swim sprint for underwater strokes. The network
    /// clients also allow directional input to propel the character.
    var usesOriginalStrokeControl = false
    /// The classic pad branch eases a released surface stick down to tread.
    var usesSurfaceStickRelease = false
    private var requestedPitch: Double = 0
    private var velocity = V.zero
    private var breastSpeed = 3.01/1.3
    private var crawlSpeed = 2.5/0.9
    private var underSpeed = 2.5/1.5
    private var originalDiveDuration: Double?
    var under: Bool { on && (state == .under || state == .glide) }
    var surfacePitch: Double? {
        guard on, usesOriginalStrokeControl, state == .crawl || state == .breast || state == .tread else { return nil }
        return angle
    }
    var pitch: Double { surfacePitch ?? (state == .under || state == .glide ? angle : 0) }

    /// The PC crawl samples water one metre ahead of and behind the ped origin.
    /// Keep the last slope if either end of the swimmer is outside mapped water.
    func sampleCrawlSurface(feet: SIMD3<Float>, heading: Float, height: (SIMD3<Float>) -> Float?) {
        guard on, usesOriginalStrokeControl, state == .crawl else { return }
        let center = feet + SIMD3(0, 0, 1)
        let forward = SIMD3(sin(heading), cos(heading), 0)
        guard let front = height(center + forward), let rear = height(center - forward),
              front.isFinite, rear.isFinite else { return }
        angle = atan2(Double(front) - Double(rear), 2)
    }
    var pace: Double { max(1,sprint) }
    var maximumBreath: Double { originalBreathProfile?.maximum ?? 1150 }
    var remainingBreath: Double { oxygen }
    var breath: Double { min(1, max(0, oxygen/maximumBreath)) }
    /// A destination/profile transfer preserves available breath rather
    /// than granting a refill. Ordinary ticks and skill gains are separate.
    @discardableResult
    func selectOriginalBreathProfile(staminaStat: Double?, lungCapacity: Int = 0) -> Bool {
        let next: OriginalBreathProfile?
        if let staminaStat {
            guard let profile = OriginalBreathProfile(stamina: staminaStat, lungCapacity: lungCapacity) else { return false }
            next = profile
        } else { next = nil }
        guard next != originalBreathProfile else { return false }
        let share = breath
        originalBreathProfile = next
        storeBreath(share * maximumBreath)
        return true
    }
    private func storeBreath(_ value: Double) {
        oxygen = originalBreathProfile == nil ? value : Double(Float(value))
    }
    private func recoverBreath(ticks: Double) {
        if originalBreathProfile != nil {
            // Original recovery tests the cap before adding. Retain its
            // bounded overshoot; a later recovery tick must not lower it.
            if oxygen < maximumBreath { storeBreath(oxygen + 2 * ticks) }
        } else { oxygen = min(1150, oxygen + 2 * ticks) }
    }
    /// Match the pedestrian status owner: keep the bar while oxygen recovers
    /// after surfacing or leaving water, and show it whenever underwater.
    var displayBreath: Int? { under || breath < 1 ? Int(ceil(100 * breath)) : nil }
    var turns: Bool { state != .dive && state != .out && ((state == .under || state == .glide) || push > 0) }
    let turnRate: Double = 4
    func consumeSplash() -> Bool { defer { splashed = false };return splashed }
    var hauled: V? {
        guard let haul else { return nil }
        let up = min(1,haul.time/0.45),across = clamp((haul.time-0.45)/0.35,0,1)
        return V(haul.from.x+(haul.to.x-haul.from.x)*across,
                 haul.from.y+(haul.to.y+0.02-haul.from.y)*(1-(1-up)*(1-up)),
                 haul.from.z+(haul.to.z-haul.from.z)*across)
    }
    /// Strokes and buoyancy act on the same velocity that the motor collides.
    /// A held haul keeps its own root rather than taking collision impulses.
    func resolveCollision(normals:[V]) {
        for normal in normals {resolveCollision(normal:normal)}
    }
    func resolveCollision(normal:V,surfaceVelocity:V = .zero) {
        guard on,haul==nil else{return}
        let size=simd_length_squared(normal)
        guard size.isFinite,size>1e-12 else{return}
        let inward=simd_dot(velocity-surfaceVelocity,normal)
        if inward<0 {velocity -= normal*(inward/size)}
    }
    private func clamp(_ value: Double,_ lo: Double,_ hi: Double) -> Double { min(hi,max(lo,value)) }
    private func offset(_ state: State) -> Double { state == .crawl ? 0.2 : state == .breast ? 0.4 : 0.55 }
    func setSpeeds(breast: Double?,crawl: Double?,under: Double?,diveDuration: Double? = nil) {
        originalDiveDuration = diveDuration.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
        if let breast,breast > 0 { breastSpeed = breast }
        if let crawl,crawl > 0 { crawlSpeed = crawl }
        if let under,under > 0 { underSpeed = under }
    }
    func ashore(_ delta: Double) {
        guard delta.isFinite, delta > 0 else { return }
        recoverBreath(ticks: 50 * delta)
    }
    func revive() { oxygen = maximumBreath }
    func enters(_ depth: Double?) -> Bool { depth.map { $0 > 1.6 } ?? false }
    func enter(velocity: V,rising: Double,depth: Double) {
        on = true;haul = nil;self.velocity = V(velocity.x,rising,velocity.z)
        ratio = 0;floatTurn = 0;elapsed = 0;ashoreTime = 0;surfaceOffset = 0.55;splashed = rising < -1
        state = depth > 3 ? .glide : .tread;angle = depth > 3 ? 80*Double.pi/180 : 0
    }
    func stop() { on = false;haul = nil;ratio = 0;angle = 0;floatTurn = 0 }
    /// This boundary is already a certain completion in step(). Retire it
    /// before the caller spends swim input or writes swim facing. A held haul
    /// owns its clock/root even if the current water query is unavailable.
    func completeIfWaterMissing(delta: Double,depth: Double?) -> Bool {
        guard on,delta > 0,delta.isFinite,depth == nil,haul == nil else { return false }
        stop();diveRequested = false
        return true
    }
    func steer(push: Double = 0,sprint: Double = 0,dive: Bool = false,pitch: Double = 0) {
        self.push = push;self.sprint = sprint
        if !diveRequested { diveRequested = dive }
        requestedPitch = pitch
    }
    func step(delta: Double,depth: Double?,grounded: Bool = false,heading: Double = 0,
              feet: V? = nil,jump: Bool = false,ledge: (() -> V?)? = nil,dead: Bool = false,
              strokeEffort: Double = 0, surfaceSubmergence: Double = 0.55,
              originalMoveVelocity: SIMD2<Double>? = nil) -> Output? {
        guard on,delta > 0,delta.isFinite else { return nil }
        var result = Output();let dive = diveRequested;diveRequested = false
        if var hauling = haul {
            hauling.time += delta;haul = hauling
            if hauling.time >= 0.8 { stop();return nil };return result
        }
        guard let depth else { stop();return nil }
        ashoreTime = grounded && depth <= 1.6 && !under ? ashoreTime+delta : 0
        if (depth < 0 && state != .out) || ashoreTime > 0.3 { stop();return nil }
        let ticks = 50*delta,drag = pow(0.9,ticks),surface = depth-1
        var desiredOffset: Double = -1
        elapsed += delta
        if dead {
            state = .tread;ratio = 0;velocity *= drag;desiredOffset = 0.2
        } else {
            if state == .tread || state == .breast {
                if jump {
                    state = .out;elapsed = 0
                    if let feet,let top = ledge?() {
                        haul = Haul(from: feet,to: top,time: 0);velocity = .zero;return result
                    }
                    velocity.y = 8.0/70*50
                } else if dive {
                    state = .dive; elapsed = 0; ratio = 0; splashed = true
                    result.beganDive = true
                }
            }
            var forward = V(-sin(heading),0,-cos(heading))
            if state == .tread || state == .breast || state == .crawl {
                let amount = 0.07*50*delta
                if usesSurfaceStickRelease && push == 0 {
                    ratio = max(0, ratio - 0.05*ticks)
                } else {
                    ratio = push-ratio > amount ? ratio+amount : push
                }
                state = sprint != 0 ? .crawl : ratio > 0.5 ? .breast : .tread
                if !usesOriginalStrokeControl || state != .crawl {
                    angle = usesOriginalStrokeControl && abs(angle) <= 0.01 ? 0 : angle * pow(0.95,ticks)
                }
                if usesOriginalStrokeControl {
                    desiredOffset = surfaceSubmergence
                } else {
                    surfaceOffset += clamp(offset(state)-surfaceOffset,-delta,delta)
                    desiredOffset = surfaceOffset
                }
                let speed = state == .crawl ? crawlSpeed*max(1,sprint) : state == .breast ? breastSpeed*min(1,ratio) : 0
                velocity = velocity*drag+forward*(speed*(1-drag))
            } else if state == .dive {
                let duration = usesOriginalStrokeControl ? originalDiveDuration ?? 1.07 : 1.07
                velocity *= drag;velocity.y -= 5*min(1,elapsed/duration)*(1-drag)
                if elapsed >= duration { state = .glide;angle = -35*Double.pi/180;floatTurn = 0 }
            } else if state == .under || state == .glide {
                let turn = clamp((requestedPitch-angle)*10,-1,1)
                if floatTurn == 0 || turn > 0 { angle += delta*turn }
                angle = clamp(angle+0.05*delta,-80*Double.pi/180,80*Double.pi/180)
                let stroke = usesOriginalStrokeControl ? sprint >= 1 : (sprint != 0 || push > 0.5)
                state = stroke ? .under : .glide
                // Original resistance consumes the preceding animation's local
                // root shift, including a stroke fading into glide. The browser
                // and missing-resource fallback retain their average-speed path.
                let root = usesOriginalStrokeControl ? originalMoveVelocity.flatMap {
                    $0.x.isFinite && $0.y.isFinite ? $0 : nil
                } : nil
                let speed = root?.y ?? (state == .under ? underSpeed*max(1,sprint) : 0)
                forward *= cos(angle)*speed;forward.y = sin(angle)*speed+0.5
                if let root { forward += V(cos(heading),0,-sin(heading))*root.x }
                velocity = velocity*drag+forward*(1-drag)
                if surface < 0.65 && angle > Double.pi/4 {
                    state = .tread;floatTurn = 0;surfaceOffset = 0.55
                } else if angle >= 0 {
                    if surface >= 0.65 { floatTurn = floatTurn <= 0.001 ? 0 : floatTurn*pow(0.95,ticks) }
                    else {
                        if floatTurn > 0.025 { floatTurn *= pow(0.95,ticks) }
                        if floatTurn < 0.025 { floatTurn = min(0.025,floatTurn+delta/10) }
                        angle += ticks*floatTurn;desiredOffset = (0.55-0.2)*(4*angle/Double.pi)*0.75+0.2
                    }
                } else if surface+sin(angle) >= 0.65 {
                    floatTurn = floatTurn > 0.001 ? floatTurn*pow(0.95,ticks) : 0
                } else { floatTurn = min(0.05,floatTurn+delta/10);angle += ticks*floatTurn }
            } else if state == .out {
                velocity.x *= drag;velocity.z *= drag;velocity.y -= 14*delta
                if elapsed >= 0.65 || (velocity.y < 0 && surface >= 0.55) { state = .tread;surfaceOffset = 0.55 }
            }
            if state == .under || state == .glide {
                // The PC breath owner samples the existing swim stroke association
                // before advancing the next animation frame, including its fade.
                let multiplier = usesOriginalStrokeControl ? 1 + max(0, strokeEffort) : (state == .under ? 2 : 1)
                if usesOriginalStrokeControl {
                    if oxygen > 0 {
                        storeBreath(max(0, oxygen - ticks * multiplier))
                    } else {
                        // The PC player breath task issues a whole-number damage
                        // factor only when this simulation tick starts out of air.
                        // The native foot motor owns the fixed simulation cadence.
                        let factor = (3 * ticks * multiplier).rounded(.down)
                        result.hurt = factor * 0.33
                    }
                } else {
                    oxygen = max(0, oxygen - ticks * multiplier)
                    if oxygen <= 0 { result.hurt = 49.5 * delta }
                }
            } else { recoverBreath(ticks: ticks) }
        }
        if desiredOffset > 0 {
            // In PC units the target vertical speed is capped at 0.1 per
            // 50 Hz time step. Our velocity is in metres per second.
            let limit: Double = dead ? 1.2 : usesOriginalStrokeControl ? 5 * ticks : 5
            let desired = clamp((surface-desiredOffset)/delta,-limit,limit)
            velocity.y += clamp(desired-velocity.y,-50*delta,50*delta)
        }
        if grounded && velocity.y < 0 && !dead { velocity.y = max(velocity.y,-0.5) }
        result.move = V(velocity.x*delta,0,velocity.z*delta);result.rise = velocity.y
        return result
    }
}
