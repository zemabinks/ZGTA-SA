import Foundation

/// Original42000.ur: tap an emergency horn to toggle its siren; hold250ms
/// for the horn/yelp. Each vehicle identity retains its own input boundary.
final class NativeVehicleHornController {
    struct Frame {let horn:Bool;let siren:Bool}
    private var siren=false
    private var began:Double?
    private var identity:String?
    private var appliedServerRevision: UInt64?
    /// Losing focus is cancellation, not a short horn tap. Keep the current
    /// siren setting but discard an incomplete gesture before releasing input.
    func cancelPress() { began=nil }
    func update(pressed:Bool,milliseconds:Double,identity:String?,emergency:Bool,
                serverSiren:(value:Bool,revision:UInt64)?=nil)->Frame {
        if identity != self.identity {
            self.identity=identity;siren=serverSiren?.value ?? false;began=nil
            appliedServerRevision=serverSiren?.revision ?? 0
        }
        if let command=serverSiren,appliedServerRevision != command.revision {
            siren=command.value;appliedServerRevision=command.revision
        }
        guard emergency else {return Frame(horn:pressed,siren:false)}
        if pressed && began==nil {began=milliseconds}
        if !pressed,let began {
            if milliseconds-began<250 {siren.toggle()}
            self.began=nil
        }
        return Frame(horn:pressed && milliseconds-(began ?? milliseconds)>=250,siren:siren)
    }
}

/// A triggered car alarm owns a separate horn cadence from driver input.
/// The PC sound controller waits half of its 750 ms horn-counter interval.
final class NativeVehicleAlarmController {
    private var deadlines: [String: Double] = [:]

    func reset() { deadlines.removeAll() }

    func update(active: Set<String>, milliseconds: Double) -> [String: Bool] {
        guard milliseconds.isFinite, milliseconds >= 0 else { reset(); return [:] }
        deadlines = deadlines.filter { active.contains($0.key) }
        var result: [String: Bool] = [:]
        for id in active {
            var deadline = deadlines[id] ?? milliseconds + 750
            if milliseconds > deadline || deadline > milliseconds + 750 { deadline = milliseconds + 750 }
            deadlines[id] = deadline
            result[id] = deadline < milliseconds + 375
        }
        return result
    }

    /// Vehicle lamps use a 256 ms timer bit independently of horn timing.
    static func lights(alarm: Bool?, health: Int, milliseconds: Double) -> Bool? {
        guard alarm == true, health > 0, milliseconds.isFinite, milliseconds >= 0 else { return nil }
        return milliseconds.truncatingRemainder(dividingBy: 512) >= 256
    }
}
