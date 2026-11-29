// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

private final class Carrier {
    enum InstalledWorld { case offline, multiplayer }
    var installedWorld: InstalledWorld? = .offline
    var installedWorldReady = true, waitingForInstalledPlay = true, installedServerPlaced = false
    var applicationActive = true, presentedViewController: Int?
    struct View { var window: Int? = 1 }
    struct Loading { var isHidden = false }
    struct Network { var isReady = false }
    var view = View(), worldLoading = Loading(), network = Network()
    var frameClock = NativeGameFrameClock()
    let offlineActionTime = NativeGameplayElapsedClock()
    final class Renderer {
        var simulated = 0.0, clock = 0.0
        var renderClock = NativeGameFrameClock()
        var installedOffline = true, offlinePresentationActive = false
        var atmosphereMilliseconds = 0.0
        var calls = 0
        func setOfflinePresentationActive(_ active: Bool) { offlinePresentationActive = active }
        func draw(at now: Double) {
            // ACTUAL_RENDER_TIMING
            atmosphereMilliseconds += timing.delta * 1000
        }
        func advanceOfflineClock(by seconds: Double) { clock += seconds }
        func move(forward: Float, sideways: Float, turn: Float, delta: Float,
                  running: Bool, lookVertical: Float, lift: Float) {
            calls += 1; simulated += Double(delta)
        }
    }
    var renderer: Renderer? = Renderer()
    // ACTUAL_SESSION
    func frame(at time: Double) {
        struct Link { let timestamp: Double }
        let link = Link(timestamp: time)
        // ACTUAL_TIMING
        let forward: Float = 0, sideways: Float = 0, steering: Float = 0
        let running = false, lookVertical: Float = 0, lift: Float = 0
        func reconcileAimOwnership() {}
        // ACTUAL_MOVEMENT
    }
    func play() { waitingForInstalledPlay = false; worldLoading.isHidden = true }
}

@main private enum Check {
    static func main() {
        for hz in [15, 30, 60, 120] {
            let game = Carrier()
            for tick in 0...(hz * 3) {
                game.frame(at: Double(tick) / Double(hz)); game.renderer!.draw(at: Double(tick) / Double(hz))
            }
            precondition(game.renderer!.calls == 0 && game.renderer!.clock == 0,
                         "Offline physics advanced behind READY TO PLAY")
            precondition(game.renderer!.atmosphereMilliseconds == 0, "Offline render clock advanced behind READY TO PLAY")
            game.play(); game.frame(at: 300)
            game.renderer!.draw(at: 300)
            precondition(abs(game.renderer!.atmosphereMilliseconds - 1000.0 / 60) < 1e-6)
            precondition(game.renderer!.calls == 1 && abs(game.renderer!.simulated - 1.0 / 60) < 1e-6,
                         "Play consumed confirmation-screen wall time")
            game.frame(at: 300 + 1.0 / Double(hz))
            let held = game.renderer!.simulated
            let rendered = game.renderer!.atmosphereMilliseconds
            game.presentedViewController = 1
            for tick in 0...hz {
                game.frame(at: 301 + Double(tick) / Double(hz)); game.renderer!.draw(at: 301 + Double(tick) / Double(hz))
            }
            precondition(game.renderer!.simulated == held, "Offline panel advanced physics")
            precondition(game.renderer!.atmosphereMilliseconds == rendered, "Offline panel advanced water/effect clock")
            game.presentedViewController = nil; game.frame(at: 400)
            game.renderer!.draw(at: 400)
            precondition(abs(game.renderer!.atmosphereMilliseconds - rendered - 1000.0 / 60) < 1e-6)
            precondition(abs(game.renderer!.simulated - held - 1.0 / 60) < 1e-6)
            game.applicationActive = false; game.frame(at: 401)
            game.renderer!.draw(at: 401)
            let background = game.renderer!.simulated
            let backgroundRender = game.renderer!.atmosphereMilliseconds
            game.applicationActive = true; game.frame(at: 500)
            game.renderer!.draw(at: 500)
            precondition(abs(game.renderer!.atmosphereMilliseconds - backgroundRender - 1000.0 / 60) < 1e-6)
            precondition(abs(game.renderer!.simulated - background - 1.0 / 60) < 1e-6)
        }
        let loading = Carrier(); loading.waitingForInstalledPlay = false
        loading.frame(at: 0); precondition(loading.renderer!.calls == 0)
        loading.worldLoading.isHidden = true; loading.frame(at: 30)
        precondition(loading.renderer!.calls == 1)
        let multiplayer = Carrier(); multiplayer.installedWorld = .multiplayer
        multiplayer.renderer!.installedOffline = false
        multiplayer.frame(at: 0); multiplayer.frame(at: 1.0 / 60)
        multiplayer.renderer!.draw(at: 0); multiplayer.renderer!.draw(at: 1.0 / 60)
        precondition(multiplayer.renderer!.atmosphereMilliseconds > 0)
        precondition(multiplayer.renderer!.calls == 2 && multiplayer.renderer!.clock == 0,
                     "Offline gate changed multiplayer pre-spawn stepping")
        let regular = Carrier(); regular.installedWorld = nil
        regular.frame(at: 0); precondition(regular.renderer!.calls == 1)
        let preparing = Carrier(); preparing.installedWorldReady = false; preparing.frame(at: 0)
        precondition(preparing.renderer!.calls == 0)
        print("PASS actual offline loading/PLAY/panel/focus physics and render timing at 15/30/60/120 Hz, bounded resume, multiplayer and legacy controls")
    }
}
