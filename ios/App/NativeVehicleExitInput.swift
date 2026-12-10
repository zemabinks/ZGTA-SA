// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

/// Input intent can end the outside door close without moving the chassis.
/// Fire, jump and vehicle pedals are not transferred into foot actions.
enum NativeVehicleExitInput {
    /// The original upright automobile jump-out window uses horizontal speed
    /// squared in units per 50 Hz tick. The native body reports metres/second.
    static func canRollOut(velocity: SIMD3<Float>) -> Bool {
        guard velocity.x.isFinite, velocity.y.isFinite, velocity.z.isFinite else { return false }
        let horizontalSquared = velocity.x * velocity.x + velocity.y * velocity.y
        return (250...1250).contains(horizontalSquared)
    }

    static let movementKeys: Set<Int> = [4,7,22,26,79,80,81,82]
    static func hasMovement(_ value: SIMD2<Float>) -> Bool {
        value.x.isFinite && value.y.isFinite && value != .zero
    }
    static func requested(active: Bool, keyboard: SIMD2<Float>, keyboardTarget: Bool,
                          touch: SIMD2<Float>, pad: SIMD2<Float>, padTarget: Bool,
                          padDpad: Bool, mouseTarget: Bool) -> Bool {
        active && (hasMovement(keyboard) || keyboardTarget || hasMovement(touch) ||
                   hasMovement(pad) || padTarget || padDpad || mouseTarget)
    }
    static func canContinue(active: Bool, voluntary: Bool, alive: Bool) -> Bool {
        active && voluntary && alive
    }
}

/// Continue an admitted left-stick gesture through a voluntary exit. Other
/// axes, triggers and buttons still pass through the normal neutral gate.
struct NativeExitControllerCarry {
    private(set) var pending = false
    mutating func begin(admitted: Bool) { pending = admitted }
    mutating func reset() { pending = false }
    mutating func acceptsMovement(active: Bool, sameOwner: Bool, left: SIMD2<Float>) -> Bool {
        guard active, sameOwner, NativeVehicleExitInput.hasMovement(left) else { reset(); return false }
        return pending
    }
}
