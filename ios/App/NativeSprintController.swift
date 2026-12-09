import Foundation

/// Public module 34719's shared foot/bike/water sprint counter. Durations are
/// supplied in the original 50-Hz units, independent of display refresh rate.
final class NativeSprintController {
    enum Mode { case foot, bike, water, underwater }
    struct Profile {
        var press: Double = 4
        var held: Double = 0.7
        var loose: Double = 0.2
        var over: Double = 5
        var most: Double = 10
        var costHeld: Double = 1
        var costTapped: Double = 0.5
        var gain: Double = 0.3
        var hook = true
        var tapGraceTicks: Double = 2
        static func forMode(_ mode: Mode, originalPlayer: Bool = false) -> Profile {
            var profile = Profile()
            switch mode {
            // A normal held original-player sprint stays at its base rate.
            // Do not turn a long hold into the browser's repeated-tap boost.
            case .foot:
                if originalPlayer {
                    profile.hook = false
                    profile.tapGraceTicks = 0
                }
            case .bike: profile.costHeld = 0; profile.costTapped = 0.4; profile.gain = 1; profile.hook = false
            case .water:
                profile.costTapped = 0.3
                if originalPlayer { profile.hook = false; profile.tapGraceTicks = 0 }
            case .underwater:
                profile.costHeld = 0; profile.costTapped = 0; profile.gain = 1
                if originalPlayer { profile.hook = false; profile.tapGraceTicks = 0 }
            }
            return profile
        }
    }
    private(set) var counter: Double = 0
    private var remaining: Double = 0
    private var heldFor: Double = -1
    func reset() { counter = 0; remaining = 0; heldFor = -1 }
    func control(_ profile: Profile,ticks: Double,tapped: Bool,held: Bool,
                 staminaLeft: Double,take: (Double) -> Bool) -> Double {
        let available = counter > 0 || staminaLeft > 0
        // The original ground counter decays on the next control update.
        // Its browser counterpart reserves two ticks after a tap. Retire that
        // reserve when a different profile takes ownership of this counter.
        let grace = min(remaining,profile.tapGraceTicks)
        let elapsed = max(0,ticks-grace)
        remaining = max(0,grace-ticks)
        let previousHeld = heldFor
        heldFor = tapped ? 0 : held ? (heldFor >= 0 ? heldFor+ticks : 0) : -1
        let hooked = profile.hook && heldFor > 10
        if tapped && available {
            counter = min(profile.most,counter+profile.press);remaining = max(0,profile.tapGraceTicks-ticks)
        } else if held && available {
            counter = hooked ? min(profile.most,max(1,counter)+ticks) : max(1,counter-elapsed*profile.held)
        } else {
            if profile.hook && !held && previousHeld > 10 { counter = min(counter,1) }
            if counter > 0 { counter = max(0,counter-elapsed*profile.loose) }
        }
        let tappedPace = counter > profile.over
        guard tappedPace || (counter > 0 && available) else { return 0 }
        guard take(ticks*(tappedPace ? profile.costTapped : profile.costHeld)) else { counter = 0;return 0 }
        return 1+(tappedPace ? (counter/profile.over-1)*profile.gain : 0)
    }
    func result(_ profile: Profile) -> Double {
        counter > profile.over ? 1+(counter/profile.over-1)*profile.gain : counter > 0 ? 1 : 0
    }
}

/// Separate browser effort and original sprint-energy policies. Swimming's
/// oxygen timer is separate; this budget governs sprint effort and recovery.
struct NativeStamina {
    private(set) var value: Double = 150
    private(set) var originalStaminaStat: Double?
    var maximum: Double {
        guard let stat = originalStaminaStat else { return 150 }
        // The original modifier uses its Float32 .001 coefficient and stores
        // the resulting time budget as Float32. Keep those data boundaries.
        return Double(Float(150 + stat * Double(Float(0.001)) * 3000))
    }
    var tireless = false
    var laden = false
    var left: Double { originalStaminaStat == nil ? value+90 : value }
    /// Select a world profile without refilling an exhausted player. This
    /// transfers remaining effort proportionally; it is not a stat-level-up API.
    @discardableResult
    mutating func selectOriginalProfile(staminaStat: Double?) -> Bool {
        guard staminaStat?.isFinite != false else { return false }
        let next = staminaStat.map { min(1000,max(0,$0)) }
        guard originalStaminaStat != next else { return false }
        let fraction = min(1,max(0,(value+150)/(maximum+150)))
        originalStaminaStat = next
        value = -150 + fraction*(maximum+150)
        return true
    }
    mutating func take(_ amount: Double) -> Bool {
        if amount <= 0 { return true }
        if laden { return false }
        if tireless { return true }
        guard value > -150 else { return false }
        value = max(-150,value-(originalStaminaStat == nil ? amount/3 : amount));return true
    }
    mutating func rest(_ amount: Double) {
        if originalStaminaStat != nil {
            // The original checks the cap before adding, allowing the last
            // recovery update to cross it. Subsequent updates do not add more.
            if value < maximum { value += amount }
        } else { value = min(150,value+amount) }
    }
    /// Public pedestrian swim steering restores a nonpositive effort budget
    /// before underwater sprint control. Underwater effort itself costs zero;
    /// retaining an exhausted foot budget would suppress its input response.
    mutating func prepareUnderwater() { if value <= 0 { value = 0.1 } }
    /// The pedestrian's common recovery path also runs during ordinary air
    /// motion and parachuting. The caller decides whether sprint effort owns
    /// this tick; a parachute uses the source's cleared locomotion ratio zero.
    mutating func restForLocomotion(ticks: Double, ratio: Double) {
        guard ticks.isFinite, ticks > 0, ratio.isFinite else { return }
        rest(ticks * (ratio > 1 ? 0.15 : 0.5))
    }
    mutating func reset() { value = maximum }
}
