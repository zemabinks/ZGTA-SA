import Foundation

/// Actor fire/cough timers from the archived browser controller. These own
/// effects only; each emitted fractional hit still passes through vitals.
final class NativeOriginalWorldEffects {
    static let installedFireDuration = 5.0
    /// Use the submitted actor occurrence's displayed feet, rather than its
    /// latest packet or another co-located actor's pose. GTA uses Z-up here.
    /// Human death and authoritative NPC down posture lower this origin;
    /// dead NPCs are excluded by their separate caller before emission.
    static func actorFireOrigin(atFeet feet:SIMD3<Float>,lowered:Bool)->SIMD3<Double>? {
        guard (0..<3).allSatisfy({feet[$0].isFinite}) else{return nil}
        return SIMD3<Double>(feet)+SIMD3(0,0,lowered ? 0.1:1)
    }
    /// A rendered vehicle heat point touches the actor's body centre, in GTA
    /// Z-up coordinates. The current draw replaces its heat points; the short
    /// age guard also rejects a stalled renderer or reversed clock.
    /// This is a contact query only. The original-world controller remains the
    /// sole owner of actor ignition and fractional fire damage.
    static func vehicleFireTouches(atFeet feet:SIMD3<Float>,point:SIMD3<Double>,
                                   sampledAt:Double,now:Double)->Bool {
        guard sampledAt.isFinite,now.isFinite,now>=sampledAt,now-sampledAt<0.2,
              (0..<3).allSatisfy({feet[$0].isFinite && point[$0].isFinite}) else{return false}
        let centre=SIMD3<Double>(feet)+SIMD3(0,0,1),offset=point-centre
        return hypot(hypot(offset.x,offset.y),offset.z)<2
    }
    struct Damage { let amount: Double; let weapon: Int; let source: String? }
    private var fireRemaining=0.0,fireStrength=0.0,fireElapsed=0.0
    private var gasRemaining=0.0,gasElapsed=0.0,gasVolumePending=false
    private(set) var fireSource:String?,gasSource:String?
    var burning:Bool {fireRemaining>0}
    var coughing:Bool {gasRemaining>0}
    @discardableResult func light(by source: String? = nil, duration: Double = 2.333) -> Bool {
        guard !burning, duration.isFinite, duration > 0 else { return false }
        fireRemaining = duration; fireStrength = 1; fireSource = source
        return true
    }

    func stepInstalledExposure(delta: Double, touchesFlame: Bool, inhalesGas: Bool, swimming: Bool,
                               fireDamagePerSecond: Double = 8.25, flameSource: String? = nil) -> [Damage] {
        guard delta.isFinite, delta > 0 else { return [] }
        if swimming { extinguish() }
        else if touchesFlame { light(by: flameSource, duration: Self.installedFireDuration) }
        if inhalesGas { whiff(volume: true) }
        return step(delta: delta, fireDamagePerSecond: fireDamagePerSecond)
    }
    func extinguish(){fireRemaining=0;fireElapsed=0}
    func douse(_ amount:Double){guard amount.isFinite,amount>=0,burning else{return};fireStrength-=2*amount;if fireStrength<=0{extinguish()}}
    func whiff(by source:String?=nil,volume:Bool=false,random:()->Double={Double.random(in:0..<1)}) {
        if !volume || gasRemaining<1 {
            let value=random();guard value.isFinite,(0...1).contains(value)else{return};gasRemaining=1+value
        }
        gasSource=source;if !gasVolumePending{gasVolumePending=volume}
    }
    func clearGas(){gasRemaining=0;gasElapsed=0;gasVolumePending=false}
    func reset(){extinguish();clearGas();fireSource=nil;gasSource=nil}
    func step(delta:Double, fireDamagePerSecond: Double = 8.25)->[Damage] {
        guard delta.isFinite,delta>0 else{return []};var hits:[Damage]=[]
        if fireRemaining>0 {
            let elapsed=min(delta,fireRemaining);fireRemaining-=elapsed;fireElapsed+=elapsed
            if fireRemaining<=0 || fireElapsed>=0.25 {
                hits.append(Damage(amount:fireDamagePerSecond*fireElapsed,weapon:37,source:fireSource));fireElapsed=0
            }
        }
        if gasRemaining>0 {
            gasRemaining-=delta
            if gasVolumePending {
                gasVolumePending=false;gasElapsed+=delta
                if gasElapsed>=0.3 {gasElapsed-=0.3;hits.append(Damage(amount:0.33,weapon:17,source:gasSource))}
            }
        }
        return hits
    }
}
