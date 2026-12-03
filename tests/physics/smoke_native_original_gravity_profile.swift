// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import simd
import ZGTARapier

// ACTUAL_MODE
private struct SwimBoundary { var usesOriginalStrokeControl = false }
private final class GroundBoundary {
    let world: SwiftRapierWorld
    init?() {
        // ACTUAL_WORLD_CREATION
        self.world = world
    }
}
private final class RendererOwner {
    let groundVehicle = GroundBoundary()
    var swimController = SwimBoundary()
    // ACTUAL_PROFILE_HOOK
}
private enum Failure: Error { case check(String) }
private var checks = 0
private func check(_ condition: Bool, _ label: String) throws {
    checks += 1
    if !condition { throw Failure.check(label) }
}
private func acceleration(_ world: SwiftRapierWorld) throws -> Double {
    let body = world.addBody(position: SIMD3(0,100,0), gravityScale: 1)!
    defer { world.removeBody(body) }
    try check(world.recomputeMassProperties(body), "Body mass unavailable")
    try check(world.step(), "Actual Rapier step failed")
    return -Double(world.bodyState(body)!.linearVelocity.y)*60
}
private func force(_ owner: RendererOwner, _ expected: Double, _ label: String) throws {
    let actual = try acceleration(owner.groundVehicle!.world)
    print("\(label): native acceleration \(actual), expected \(expected)")
    try check(abs(actual-expected)<0.0001, label)
}
private func run() throws {
    let owner = RendererOwner(), w = owner.groundVehicle!.world
    try force(owner,18,"Uninstalled browser default")
    owner.installedPlayerMode = .offline
    try check(owner.swimController.usesOriginalStrokeControl, "Offline original movement profile was lost")
    try force(owner,20,"Offline original default")
    owner.installedPlayerMode = .classicMultiplayer
    try force(owner,20,"Classic multiplayer original default")
    owner.installedPlayerMode = .hostedMultiplayer
    try force(owner,18,"Hosted browser default")
    owner.installedPlayerMode = nil
    try force(owner,18,"Uninstalled profile restored")
    let body = w.addBody(position: SIMD3(2,50,4), gravityScale: 1)!
    defer { w.removeBody(body) }
    try check(w.recomputeMassProperties(body), "Preservation body mass")
    w.setVelocities(body,linear:SIMD3(1,2,3),angular:SIMD3(0.1,0.2,0.3))
    for mode: NativeInstalledPlayerMode? in [.offline,.offline,.classicMultiplayer,.hostedMultiplayer,nil] {
        let before = w.bodyState(body)!
        owner.installedPlayerMode = mode
        let after = w.bodyState(body)!
        try check(before.position==after.position && before.rotation.vector==after.rotation.vector &&
                  before.linearVelocity==after.linearVelocity && before.angularVelocity==after.angularVelocity,
                  "Mode selection changed an existing body's pose or momentum")
    }
    for override: Float in [0,0.004,-0.008,0.016] {
        try check(w.setLegacyGravity(override), "Server override rejected")
        for mode: NativeInstalledPlayerMode? in [.offline,.classicMultiplayer,.hostedMultiplayer,nil] {
            owner.installedPlayerMode = mode
            try check(w.legacyGravity==override,"Mode selection replaced explicit server authority")
            try force(owner,Double(override)*2500,"Server override across installation modes")
        }
        owner.installedPlayerMode = .offline
        try check(w.setLegacyGravity(nil), "Original override reset failed")
        try force(owner,20,"Reset returns original default")
        owner.installedPlayerMode = .hostedMultiplayer
        try force(owner,18,"Hosted selection after reset")
    }
    for bad: Float in [.nan,.infinity,-.infinity,51,-51] {
        try check(!w.setLegacyGravity(bad) && w.legacyGravity==nil,"Invalid server force changed profile")
    }
    try force(owner,18,"Rejected commands preserve hosted force")
    print("PASS \(checks) actual native mode/force/override/preservation checks")
}
@main struct Gate {
    static func main() {
        do { try run() }
        catch { print("FAIL \(error)"); exit(1) }
    }
}
