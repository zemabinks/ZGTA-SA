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
    enum DriveBySide { case left }
    var currentVehicle: Int?
    var driveBySide: DriveBySide? = .left
    var driveByFiring = true
    var driverCombatSteps: [Double] = []
    func advanceDriverCombat(delta: Double, side: DriveBySide?, firing: Bool) {
        precondition(side == .left && firing)
        driverCombatSteps.append(delta)
    }
    final class Renderer {
        struct View { var isPaused = false, enableSetNeedsDisplay = true }
        var view = View()
        struct CameraSample {
            struct Pose { let eye: SIMD3<Float> }
            var active: Bool
            let pose: Pose
        }
        var installedNetworkView: (() -> (playerPlaced: Bool, sceneVisible: Bool))?
        var installedGameplayFrameCompleted = false
        var legacyCameraSample: CameraSample?
        var driving = false, camera = SIMD3<Float>(10, 20, 30), vehicleWirePosition = SIMD3<Float>(40, 50, 60)
        // ACTUAL_SCENERY_FOCUS
        var scenery: SIMD3<Float>? { installedSceneryFocus }
        func beginInstalledDraw() {
            // ACTUAL_BEGIN_DRAW
        }
        var simulated = 0.0
        final class WorldClock {
            var seconds = 0.0
            func advance(by seconds: Double) { self.seconds += seconds }
        }
        var offlineWorldClock: WorldClock? = WorldClock()
        var clock: Double { offlineWorldClock?.seconds ?? 0 }
        var installedPopulationSeconds = 0.0
        struct Blend { let clip: String, time: Double, weight: Double }
        func civilianIdle(at now: Double) -> Blend {
            let riderTime = now, idle = "idle", idleDuration = 2.3
            struct Walker { let walkBlend = 0.4 }
            let walker = Walker()
            // ACTUAL_IDLE_BLEND
        }
        var renderClock = NativeGameFrameClock()
        var installedOffline = true, offlinePresentationActive = false
        var atmosphereMilliseconds = 0.0
        var calls = 0
        func setOfflinePresentationActive(_ active: Bool) { offlinePresentationActive = active }
        func draw(at now: Double) {
            // ACTUAL_RENDER_TIMING
            atmosphereMilliseconds += timing.delta * 1000
        }
        // ACTUAL_OFFLINE_CLOCK
        func move(forward: Float, sideways: Float, turn: Float, delta: Float,
                  running: Bool, lookVertical: Float, lift: Float, roadPedals: SIMD2<UInt8>?, surfaceSwimStick: Bool) {
            calls += 1; simulated += Double(delta)
        }
    }
    var renderer: Renderer? = Renderer()
    func installView() {
        if let renderer {
            // ACTUAL_VIEW_GATE
        }
    }
    var canPlay: Bool { sessionPlayable }
    // ACTUAL_SESSION
    func frame(at time: Double) {
        struct Link { let timestamp: Double }
        let link = Link(timestamp: time)
        // ACTUAL_TIMING
        let forward: Float = 0, sideways: Float = 0, steering: Float = 0
        let running = false, lookVertical: Float = 0, lift: Float = 0
        func reconcileAimOwnership() {}
        let roadPedals: SIMD2<UInt8>? = nil
        let surfaceSwimStick = false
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
            let readyIdle = game.renderer!.civilianIdle(at: 50)
            precondition(readyIdle.time == game.renderer!.civilianIdle(at: 55).time,
                         "Offline civilian idle animation advanced behind PLAY")
            game.play(); game.frame(at: 300)
            game.renderer!.draw(at: 300)
            precondition(abs(game.renderer!.atmosphereMilliseconds - 1000.0 / 60) < 1e-6)
            precondition(game.renderer!.calls == 1 && abs(game.renderer!.simulated - 1.0 / 60) < 1e-6,
                         "Play consumed confirmation-screen wall time")
            game.frame(at: 300 + 1.0 / Double(hz))
            let held = game.renderer!.simulated
            let rendered = game.renderer!.atmosphereMilliseconds
            let idle = game.renderer!.civilianIdle(at: 300)
            precondition(abs(idle.time - game.renderer!.clock.truncatingRemainder(dividingBy: 2.3)) < 1e-9)
            game.presentedViewController = 1
            for tick in 0...hz {
                game.frame(at: 301 + Double(tick) / Double(hz)); game.renderer!.draw(at: 301 + Double(tick) / Double(hz))
            }
            precondition(game.renderer!.simulated == held, "Offline panel advanced physics")
            precondition(game.renderer!.atmosphereMilliseconds == rendered, "Offline panel advanced water/effect clock")
            precondition(game.renderer!.civilianIdle(at: 305).time == idle.time,
                         "Offline civilian idle animation advanced behind a menu")
            game.presentedViewController = nil; game.frame(at: 400)
            game.renderer!.draw(at: 400)
            precondition(abs(game.renderer!.atmosphereMilliseconds - rendered - 1000.0 / 60) < 1e-6)
            precondition(abs(game.renderer!.simulated - held - 1.0 / 60) < 1e-6)
            precondition(game.renderer!.civilianIdle(at: 400).time > idle.time,
                         "Offline civilian idle did not resume with admitted gameplay")
            game.applicationActive = false; game.frame(at: 401)
            game.renderer!.draw(at: 401)
            let background = game.renderer!.simulated
            let backgroundRender = game.renderer!.atmosphereMilliseconds
            game.applicationActive = true; game.frame(at: 500)
            game.renderer!.draw(at: 500)
            precondition(abs(game.renderer!.atmosphereMilliseconds - backgroundRender - 1000.0 / 60) < 1e-6)
            precondition(abs(game.renderer!.simulated - background - 1.0 / 60) < 1e-6)
        }
        for destination: Carrier.InstalledWorld? in [.offline, .multiplayer, nil] {
            let loading = Carrier(); loading.installedWorld = destination; loading.installView()
            precondition(loading.renderer!.view.isPaused == (destination != nil),
                         "Installed loading must suspend automatic Metal drawing; browser/legacy stays live")
            let scene = loading.renderer!, serverEye = SIMD3<Float>(2500, 830, 40)
            if destination == .multiplayer {
                precondition(scene.scenery == nil, "Hidden provisional spawn loaded the wrong neighborhood")
                scene.legacyCameraSample = .init(active: false, pose: .init(eye: serverEye))
                precondition(scene.scenery == nil, "An inactive render camera started a preview upload")
                scene.legacyCameraSample?.active = true
                precondition(scene.scenery == serverEye && !loading.canPlay, "A scripted preview requires its own scenery without admitting gameplay")
                loading.worldLoading.isHidden = true
                precondition(scene.scenery == serverEye, "A visible class picker replaced the server camera")
                scene.legacyCameraSample = nil
                precondition(scene.scenery == scene.camera && !loading.canPlay, "A visible default class backdrop lost its scenery")
                loading.worldLoading.isHidden = false
                loading.installedServerPlaced = true
                loading.network.isReady = true
                precondition(scene.scenery == scene.camera && !loading.canPlay, "Accepted placement did not request player scenery while the first frame loads")
                scene.installedGameplayFrameCompleted = true
                precondition(loading.canPlay, "A rendered server spawn did not admit controls")
                scene.driving = true
                precondition(scene.scenery == scene.vehicleWirePosition, "Vehicle scenery followed the stationary foot position")
                loading.installedServerPlaced = false
                precondition(scene.scenery == nil && !loading.canPlay, "A disconnected hidden preview reused its former player focus")
            } else {
                precondition(scene.scenery == scene.camera && scene.installedNetworkView == nil, "Other destinations inherited multiplayer admission")
            }
            if destination != nil {
                loading.renderer!.beginInstalledDraw()
                precondition(!loading.renderer!.view.isPaused && !loading.renderer!.view.enableSetNeedsDisplay,
                             "Installed gameplay must restore automatic rendering after binding")
            }
        }
        let loading = Carrier(); loading.waitingForInstalledPlay = false
        loading.currentVehicle = 1
        loading.frame(at: 0); precondition(loading.renderer!.calls == 0 && loading.driverCombatSteps.isEmpty)
        loading.worldLoading.isHidden = true; loading.frame(at: 30)
        precondition(loading.renderer!.calls == 1)
        precondition(loading.driverCombatSteps.count == 1 && abs(loading.driverCombatSteps[0] - 1.0 / 60) < 1e-6)
        loading.currentVehicle = nil; loading.frame(at: 30 + 1.0 / 60)
        precondition(loading.renderer!.calls == 2 && loading.driverCombatSteps.count == 1)
        let multiplayer = Carrier(); multiplayer.installedWorld = .multiplayer
        multiplayer.renderer!.installedOffline = false
        multiplayer.frame(at: 0); multiplayer.frame(at: 1.0 / 60)
        multiplayer.renderer!.draw(at: 0); multiplayer.renderer!.draw(at: 1.0 / 60)
        precondition(multiplayer.renderer!.atmosphereMilliseconds > 0)
        precondition(multiplayer.renderer!.calls == 2 && multiplayer.renderer!.clock == 0,
                     "Offline gate changed multiplayer pre-spawn stepping")
        precondition(multiplayer.renderer!.civilianIdle(at: 50).time != multiplayer.renderer!.civilianIdle(at: 55).time,
                     "Offline idle clock changed multiplayer presentation")
        let regular = Carrier(); regular.installedWorld = nil
        regular.frame(at: 0); precondition(regular.renderer!.calls == 1)
        let preparing = Carrier(); preparing.installedWorldReady = false; preparing.frame(at: 0)
        precondition(preparing.renderer!.calls == 0)
        print("PASS actual offline loading/PLAY/panel/focus physics, civilian idle and render timing at 15/30/60/120 Hz, bounded resume, multiplayer and legacy controls")
    }
}
