// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

private final class OfflineGame {
    enum InstalledWorld { case offline, multiplayer }
    var installedWorld: InstalledWorld? = .offline
    var installedWorldReady = true, waitingForInstalledPlay = false, installedServerPlaced = false
    var applicationActive = true, presentedViewController: Int?
    struct View { var window: Int? = 1 }
    struct Loading { var isHidden = true }
    struct Network { var isReady = false }
    var view = View(), worldLoading = Loading(), network = Network()
    var frameClock = NativeGameFrameClock()
    final class Renderer {
        func setOfflinePresentationActive(_ active: Bool) {}
        func advanceOfflineClock(by seconds: Double) {}
    }
    var renderer: Renderer? = Renderer()
    let offlineActionTime: NativeGameplayElapsedClock
    let weapons: NativeWeaponState
    init() {
        let actionTime = NativeGameplayElapsedClock()
        self.offlineActionTime = actionTime
        // ACTUAL_CONSTRUCTOR
        weapons.useInstalledPresentation([.init(id: 22, name: "Authored pistol", model: "", range: 35,
            capacity: 17, interval: 0.1, animation: "fixture", fireKind: "INSTANT_HIT")])
        weapons.configureOfflineArsenal([.init(id: 22, slot: 2, capacity: 17, kind: "INSTANT_HIT", wait: 0.1, reload: 0.2)])
        weapons.restoreOfflineRounds([(id: 22, clip: 1, reserve: 17)], selected: 22)
        weapons.setClientWeaponReady(true)
    }
    // ACTUAL_SESSION
    func frame(at time: Double) {
        struct Link { let timestamp: Double }
        let link = Link(timestamp: time)
        // ACTUAL_TIMING
        weapons.tick()
    }
}

@main private enum Check {
    static func main() {
        for hz in [15, 30, 60, 120] {
            let game = OfflineGame()
            game.frame(at: 0)
            precondition(game.weapons.reloadOriginal() && game.weapons.reloading)
            game.presentedViewController = 1
            let held = game.offlineActionTime.seconds
            // This real wall delay completed the preceding default-clock reload.
            Thread.sleep(forTimeInterval: 0.35)
            for tick in 1...hz { game.frame(at: 100 + Double(tick) / Double(hz)) }
            precondition(game.weapons.reloading && game.offlineActionTime.seconds == held,
                         "Paused wall time completed an offline reload")
            game.presentedViewController = nil
            game.applicationActive = false; game.frame(at: 200)
            precondition(game.offlineActionTime.seconds == held && game.weapons.reloading)
            game.applicationActive = true; game.frame(at: 300)
            precondition(game.weapons.reloading, "Resume consumed suspended wall time")
            for tick in 1...hz { game.frame(at: 300 + Double(tick) / Double(hz)) }
            precondition(!game.weapons.reloading && game.weapons.canFire && game.weapons.rounds == 17 && game.weapons.reserve == 1)
        }
        let loading = OfflineGame(); loading.waitingForInstalledPlay = true; loading.worldLoading.isHidden = false
        precondition(loading.weapons.reloadOriginal())
        for tick in 0...120 { loading.frame(at: Double(tick)) }
        precondition(loading.offlineActionTime.seconds == 0 && loading.weapons.reloading)
        let invalid = NativeGameplayElapsedClock()
        for delta in [Double.nan, .infinity, -.infinity, -1, 0.5001] { invalid.advance(by: delta) }
        precondition(invalid.seconds == 0); invalid.advance(by: 0.5); precondition(invalid.seconds == 0.5)
        print("PASS actual offline inventory reloads hold across real wall pauses, modal/focus/PLAY gates, resume at 15/30/60/120 Hz and invalid elapsed values")
    }
}
