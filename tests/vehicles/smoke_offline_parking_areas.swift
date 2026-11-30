import Foundation
import simd

// Rendering, resource availability, and parked physics bodies are test doubles.
struct RemoteVehicle: Equatable {
    let id: String
    var position: SIMD3<Float>
    var health = 1000
}
final class Ground {
    struct Snapshot { var vehicle: RemoteVehicle; var dynamic: Bool }
    var bodies = [String: Snapshot]()
    var clears = 0
    func otherVehicle(_ id: String) -> Snapshot? { bodies[id] }
    func clearOtherVehicles() { bodies.removeAll(); clears += 1 }
}
final class NativeWorldRenderer {
    var installedGameplayArea = 3, installedOffline = true, driving = false, installedVehicleGeneration = 1
    var position = SIMD3<Float>(0, 0, 10), vehicleWirePosition = SIMD3<Float>.zero, direction: Float = 0
    var remoteVehicles = [RemoteVehicle](), starterAreas = [Int](), generatorAreas = [Int]()
    struct Section { let hasCompleteExteriorWater = true }
    var installedSection: Section? = Section(), groundVehicle: Ground? = Ground()
    var destination: Int?
    func advanceInstalledInteriorDoor() throws -> Bool {
        guard let destination else { return false }
        installedGameplayArea = destination
        self.destination = nil
        return true
    }
    func applying(_ snapshot: Ground.Snapshot, to vehicle: RemoteVehicle) -> RemoteVehicle { snapshot.vehicle }
    func makeInstalledParkedCar(near feet: SIMD3<Float>, heading: Float, preferredModel: String? = nil,
                                avoiding: SIMD3<Float>? = nil) -> RemoteVehicle? {
        guard preferredModel == nil else { return nil }
        starterAreas.append(installedGameplayArea)
        return RemoteVehicle(id: "starter", position: feet)
    }
    func makeInstalledDinghy() -> RemoteVehicle? { nil }
    func makeInstalledDodo() -> RemoteVehicle? { nil }
    func installedParkedVehicles(near focus: SIMD3<Float>) -> [RemoteVehicle] {
        generatorAreas.append(installedGameplayArea)
        return [RemoteVehicle(id: "zgta-original-parked/stream/2", position: focus)]
    }
    // MAKE
    // HIDE
}
enum World { case offline, multiplayer }
final class Network { var orderedVehicles = [RemoteVehicle(id: "server-7", position: .zero)] }
final class Loading { func show(title:String,detail:String) {} }
final class Game {
    let network = Network(), worldLoading = Loading()
    var renderer: NativeWorldRenderer?, installedWorld: World? = .offline
    var seededOfflineParking = false, offlineVehicles = [RemoteVehicle]()
    var offlineParkingFocus: SIMD3<Float>?, offlineParkingVehicleGeneration: Int?
    var relocatedOfflineVehicles = [String: RemoteVehicle](), currentVehicle: RemoteVehicle?
    func resetControls() {}
    func saveOfflinePosition() {}
    // REGISTERED
    // REFRESH
    func load(_ renderer: NativeWorldRenderer) {
        self.renderer = renderer
        let feet = renderer.position
        // START
        _ = feet
    }
    func door(_ area: Int) throws {
        let renderer = self.renderer!
        renderer.destination = area
        // DOOR
    }
}
func check(_ condition: Bool, _ label: String) {
    if !condition { FileHandle.standardError.write(Data((label + "\n").utf8)); exit(1) }
}
let game = Game(), renderer = NativeWorldRenderer(), ground = renderer.groundVehicle!
game.load(renderer)
check(renderer.starterAreas.isEmpty && renderer.generatorAreas.isEmpty && game.registeredCars.isEmpty && renderer.remoteVehicles.isEmpty,
      "Cold room restore queried exterior parking or exposed a car")
try game.door(0)
check(renderer.starterAreas == [0] && renderer.generatorAreas == [0] && game.registeredCars.count == 2,
      "First exterior ground did not place the starter and generator")
let firstStarter = game.registeredCars[0], original = game.registeredCars[1]
var parked = original
parked.position.x += 8
parked.health = 670
game.relocatedOfflineVehicles[original.id] = parked
renderer.installedVehicleGeneration += 1
game.refreshInstalledParking(renderer)
check(game.registeredCars == [firstStarter, parked] && renderer.starterAreas == [0], "Generation refresh respawned an exterior car")
var rolling = parked
rolling.position.y += 4
ground.bodies[parked.id] = .init(vehicle: rolling, dynamic: true)
ground.bodies["offscreen-rolling"] = .init(vehicle: parked, dynamic: true)
try game.door(3)
check(game.registeredCars.isEmpty && renderer.remoteVehicles.isEmpty && ground.bodies.isEmpty && ground.clears == 1,
      "Indoor transition retained exterior entry, drawing, or a rolling collision body")
check(game.relocatedOfflineVehicles[rolling.id] == rolling, "A moved parked car reverted when its exterior rig was released")
let generatorCount = renderer.generatorAreas.count
game.refreshInstalledParking(renderer)
try game.door(5)
check(ground.clears == 1 && renderer.generatorAreas.count == generatorCount, "An interior poll rematerialized exterior parking")
try game.door(0)
check(game.registeredCars == [firstStarter, rolling] && renderer.remoteVehicles == game.registeredCars && renderer.starterAreas == [0],
      "Return to the same exterior focus lost a relocation or duplicated the starter")
game.installedWorld = .multiplayer
renderer.installedOffline = false
renderer.installedGameplayArea = 3
renderer.remoteVehicles = game.network.orderedVehicles
ground.bodies["server-7"] = .init(vehicle: game.network.orderedVehicles[0], dynamic: true)
game.refreshInstalledParking(renderer)
check(game.registeredCars == game.network.orderedVehicles && renderer.remoteVehicles == game.registeredCars && ground.bodies["server-7"] != nil,
      "Offline parking modified a server-owned interior vehicle")
let street = Game(), outdoorRenderer = NativeWorldRenderer()
outdoorRenderer.installedGameplayArea = 0
street.load(outdoorRenderer)
street.refreshInstalledParking(outdoorRenderer)
check(outdoorRenderer.starterAreas == [0] && street.registeredCars.count == 2, "An ordinary exterior start lost or duplicated its cars")
print("PASS cold interior/exterior, first exterior seed, page refresh, rolling state, cross-room suspension, same-focus return, and server authority")
