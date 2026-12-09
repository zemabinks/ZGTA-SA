// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

private enum Failure: Error { case failed(String) }
private var checks = 0
private func require(_ value: Bool, _ why: String) throws {
    checks += 1
    if !value { throw Failure.failed(why) }
}
private func near(_ a: Double, _ b: Double, _ why: String, _ tolerance: Double = 1e-7) throws {
    try require(a.isFinite && b.isFinite && abs(a-b) <= tolerance, why)
}
private final class Owner {
    var installedPlayerMode: NativeInstalledPlayerMode?
    let swimController = NativeSwimController()
    // ACTUAL_ORIGINAL_BREATH_OWNER
    func select(_ mode: NativeInstalledPlayerMode?) {
        installedPlayerMode = mode
        configureInstalledBreath()
    }
}

@main enum OriginalBreathSmoke {
    static func main() {
        do { try run() }
        catch { print("FAIL \(checks) \(error)"); exit(2) }
    }
    static func run() throws {
        // The first witness is the actual original-PC multiplayer observation.
        // Other fixed values cover original defaults and the range boundaries.
        for (stamina,lung,capacity) in [(999.0,999,3997.000244140625),
                                      (100.0,0,1150.0),(0.0,0,1000.0),
                                      (1000.0,1000,4000.000244140625)] {
            let c = NativeSwimController()
            _ = c.selectOriginalBreathProfile(staminaStat: stamina, lungCapacity: lung)
            try near(c.maximumBreath,capacity,"original breath capacity")
            try near(c.remainingBreath,capacity,"initial profile transfer")
            c.usesOriginalStrokeControl = true
            c.enter(velocity:.zero,rising:0,depth:8)
            _ = c.step(delta:1.0/60,depth:8)
            try require(c.remainingBreath < capacity && c.displayBreath != nil,"underwater breath did not drain")
            c.stop()
            c.ashore(0.02)
            let recovered = c.remainingBreath
            try require(recovered > capacity && recovered < capacity+2,"original recovery lost its final overshoot")
            try require(c.breath == 1 && c.displayBreath == nil,"recovery overshoot escaped the HUD range")
            c.ashore(1)
            try near(c.remainingBreath,recovered,"recovery lowered or added breath above cap")
            for invalid in [Double.nan,.infinity,-.infinity,-1,0] {
                c.ashore(invalid)
                try near(c.remainingBreath,recovered,"invalid ashore delta changed breath")
            }
            c.enter(velocity:.zero,rising:0,depth:8)
            _ = c.step(delta:0.1,depth:8)
            c.enter(velocity:.zero,rising:0,depth:2)
            _ = c.step(delta:0.1,depth:2)
            try require(c.remainingBreath >= capacity,"surface recovery used a different cap")
            c.revive()
            try near(c.remainingBreath,capacity,"revive used browser capacity")
        }

        let owner = Owner()
        for (mode,capacity) in [(NativeInstalledPlayerMode.offline,1150.0),
                                (.classicMultiplayer,3997.000244140625),
                                (.hostedMultiplayer,1150.0)] {
            owner.select(mode)
            try near(owner.swimController.maximumBreath,capacity,"literal destination breath dispatch")
            try require(owner.swimController.breath == 1,"destination transfer changed full breath")
        }

        let partial = NativeSwimController()
        partial.usesOriginalStrokeControl = true
        _ = partial.selectOriginalBreathProfile(staminaStat:999,lungCapacity:999)
        partial.enter(velocity:.zero,rising:0,depth:8)
        for _ in 0..<600 { _ = partial.step(delta:1.0/60,depth:8) }
        let saved = partial.remainingBreath, share = partial.breath
        try require(!partial.selectOriginalBreathProfile(staminaStat:999,lungCapacity:999),"same profile was reapplied")
        try near(partial.remainingBreath,saved,"same profile refilled breath")
        for (stat,lung) in [(Double.nan,0),(.infinity,0),(-1,0),(1001,0),(100,-1),(100,1001)] {
            try require(!partial.selectOriginalBreathProfile(staminaStat:stat,lungCapacity:lung),"invalid profile accepted")
            try near(partial.remainingBreath,saved,"invalid profile changed breath")
        }
        _ = partial.selectOriginalBreathProfile(staminaStat:nil)
        try near(partial.breath,share,"profile transfer refilled partial breath",1e-6)
        partial.stop();partial.ashore(100)
        try near(partial.remainingBreath,1150,"browser recovery lost its strict cap")

        // The production motor owns a fixed60Hz swim tick. Vary display
        // schedules around it; never feed display-sized steps into that owner.
        var reference: Double?
        for schedule in [[1.0/15],[1.0/30],[1.0/50],[1.0/60],[1.0/120],[1.0/144],[0.011,0.029,0.017,0.023]] {
            let c = NativeSwimController()
            c.usesOriginalStrokeControl = true
            _ = c.selectOriginalBreathProfile(staminaStat:999,lungCapacity:999)
            c.enter(velocity:.zero,rising:0,depth:8)
            var elapsed = 0.0, carry = 0.0, index = 0, ticks = 0, damage = 0.0
            while elapsed < 30-1e-10 {
                let dt = min(schedule[index % schedule.count],30-elapsed)
                elapsed += dt; carry += dt; index += 1
                while carry+1e-10 >= 1.0/60 {
                    carry -= 1.0/60; ticks += 1
                    damage += c.step(delta:1.0/60,depth:8)!.hurt
                }
            }
            try require(ticks == 1800 && damage == 0,"multiplayer breath ended at the browser timeout")
            try require(c.remainingBreath > 2000 && c.remainingBreath < 3000,"30second original breath witness")
            if let reference { try near(c.remainingBreath,reference,"display schedule changed fixed-tick breath") }
            else { reference = c.remainingBreath }
        }
        print("PASS \(checks) actual breath/controller and literal destination checks; no device/swimming/retail timing claim")
    }
}
