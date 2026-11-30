// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import simd

final class Section { var hasJetpack = true; var activeRoom: String? }
final class Collision {
    var blocked = false
    func support(near point: SIMD3<Float>, above: Float, below: Float, excluding: Set<UInt64>) -> SIMD3<Float>? {
        blocked ? nil : SIMD3(point.x, point.y, 0)
    }
}
final class Character {
    var state = (grounded: true, rising: 0.0)
    let queries = (walker: UInt64(1), probe: UInt64(2))
}
final class Locomotion { var requestedMovementRatio = 0.0 }
final class Renderer {
    var installedOffline = true, installedWalkGrounded = true
    var driving = false, swimming = false, climb: Int?, health = 100, verticalSpeed = 0.0
    var hasParachute = true, pendingClimbDrop = false
    var installedSection: Section? = Section(), installedSectionCollision: Collision? = Collision(), character: Character? = Character()
    let personalFlight = NativePersonalFlightController(), footLocomotion = Locomotion()
    var wearingJetpack: Bool { personalFlight.worn }
    var installedWeaponPickupTime = 0.0, installedGameplayArea = 0
    var position = SIMD3<Float>.zero
    var installedPickupPosition: SIMD3<Float> { position + SIMD3(0, 0, 1) }
    var droppedJetpacks: [DroppedJetpack] = []
    func hasClearShot(from: SIMD3<Float>, to: SIMD3<Float>) -> Bool { installedSectionCollision?.blocked == false }
    // PRODUCTION GEAR
}
enum Destination { case offline, multiplayer }
enum Presentation { case overFullScreen }
final class NativeOptionsViewController {
    init(settings: Int) {}
    var onCheatCode: ((String) -> String)?, modalPresentationStyle: Presentation?
}
final class Network { var chat: [String] = []; func sendChat(_ line: String) { chat.append(line) } }
final class Game {
    var installedWorld: Destination? = .offline, renderer: Renderer? = Renderer()
    var appSettings = 0, sessionPlayable = true, presentedViewController: NativeOptionsViewController?
    let network = Network()
    func present(_ options: NativeOptionsViewController, animated: Bool) { presentedViewController = options }
    // PRODUCTION OPTIONS
    func useVehicleControl() {
        guard let renderer else { return }
        // PRODUCTION ROUTE
    }
}
var checks = 0
func expect(_ value: @autoclosure () -> Bool, _ label: String) { checks += 1; precondition(value(), label) }
let game = Game(), renderer = game.renderer!
game.openOptions()
let enter = game.presentedViewController!.onCheatCode!
expect(!renderer.wearingJetpack, "Opening the pause menu awarded the item")
expect(enter("ROCKETMANS") == "Unknown cheat code." && !renderer.wearingJetpack, "Partial or unrecognized code accepted")
game.sessionPlayable = false
expect(enter("ROCKETMAN") == "The game is unavailable." && !renderer.wearingJetpack, "Inactive world accepted a code")
game.sessionPlayable = true
renderer.installedSection?.hasJetpack = false
expect(!renderer.equipInstalledJetpack(), "Missing original rig accepted")
renderer.installedSection?.hasJetpack = true
for state in 0..<4 {
    renderer.driving = state == 0; renderer.swimming = state == 1
    renderer.climb = state == 2 ? 1 : nil; renderer.health = state == 3 ? 0 : 100
    expect(!renderer.equipInstalledJetpack(), "Unavailable character equipped")
}
renderer.health = 100
expect(enter("  rocketman\n") == "Cheat activated." && renderer.wearingJetpack && renderer.hasParachute, "Offline normal options did not equip the original rig")
renderer.personalFlight.takeOff(heading: 1.37, velocity: SIMD3(0, 3, 1))
let equippedHeading = renderer.personalFlight.heading
let speed = renderer.personalFlight.linearVelocity
expect(enter("ROCKETMAN") == "Cheat activated." && speed == renderer.personalFlight.linearVelocity, "Repeat entry reset flight momentum")
game.useVehicleControl()
expect(renderer.wearingJetpack && renderer.droppedJetpacks.isEmpty, "Airborne drop")
renderer.personalFlight.steer(x: 0, y: 0, open: false, up: false, down: true, stop: false)
for _ in 0..<120 where renderer.personalFlight.flying {
    _ = renderer.personalFlight.step(delta: 1.0/60, grounded: true, heading: -1.37, height: 0)
}
expect(!renderer.personalFlight.flying && renderer.wearingJetpack, "Landing lost equipment")
renderer.footLocomotion.requestedMovementRatio = 1
game.useVehicleControl()
expect(renderer.wearingJetpack, "Walking player dropped the pack")
renderer.footLocomotion.requestedMovementRatio = 0
game.useVehicleControl()
expect(!renderer.wearingJetpack && renderer.hasParachute && renderer.droppedJetpacks.count == 1 && game.network.chat.isEmpty, "Grounded local drop failed")
expect(abs(renderer.personalFlight.heading - equippedHeading) < 1e-9, "Neutral touchdown and local drop changed equipment yaw")
let first = renderer.droppedJetpacks[0]
expect(abs(hypot(first.point.x, first.point.y) - 1.5) < 0.0001 && first.point.z == 0.5 && first.expires == 120, "Dropped pickup position or lifetime")
renderer.updateInstalledDroppedJetpacks()
expect(!renderer.wearingJetpack, "Instant re-equip from normal drop")
renderer.position = first.point - SIMD3(0, 0, 0.5); renderer.installedGameplayArea = 1
renderer.updateInstalledDroppedJetpacks()
expect(!renderer.wearingJetpack, "Picked up a different area's object")
renderer.installedGameplayArea = 0; renderer.installedSection!.activeRoom = "different"
renderer.updateInstalledDroppedJetpacks()
expect(!renderer.wearingJetpack, "Picked up a different room's object")
renderer.installedSection!.activeRoom = nil; renderer.installedWeaponPickupTime = 120
renderer.updateInstalledDroppedJetpacks()
expect(renderer.wearingJetpack && renderer.droppedJetpacks.isEmpty, "Failed to recover the pack at the exact deadline")
expect(abs(renderer.personalFlight.heading - equippedHeading) < 1e-9, "Grounded recovery changed equipment yaw")
renderer.installedSectionCollision!.blocked = true
game.useVehicleControl(); renderer.updateInstalledDroppedJetpacks()
expect(!renderer.wearingJetpack && renderer.droppedJetpacks.first?.awaitingSeparation == true, "Obstructed drop was immediately consumed")
let old = renderer.position
renderer.position += SIMD3(4,0,0); renderer.updateInstalledDroppedJetpacks()
renderer.position = old; renderer.updateInstalledDroppedJetpacks()
expect(renderer.wearingJetpack && renderer.droppedJetpacks.isEmpty, "Obstructed drop absent on return")
game.useVehicleControl()
renderer.installedWeaponPickupTime += 120.001; renderer.updateInstalledDroppedJetpacks()
expect(!renderer.wearingJetpack && renderer.droppedJetpacks.isEmpty, "Expired pickup refilled equipment")
for destination in [Destination.multiplayer, nil] {
    let other = Game()
    other.installedWorld = destination
    other.renderer!.installedOffline = false
    other.openOptions()
    expect(other.presentedViewController!.onCheatCode == nil, "Network destination offered offline cheat entry")
    other.renderer?.setFlightGear(parachute: false, jetpack: true)
    other.useVehicleControl()
    expect(other.network.chat == ["/dropjetpack"] && other.renderer!.wearingJetpack, "Multiplayer lost server authority")
}
game.renderer?.installedSection?.hasJetpack = false
game.presentedViewController = nil; game.openOptions()
expect(game.presentedViewController!.onCheatCode == nil, "Older pack exposed unavailable gear")
print("PASS \(checks) installed-jetpack entry, physics, recovery, timeout and destination checks")
