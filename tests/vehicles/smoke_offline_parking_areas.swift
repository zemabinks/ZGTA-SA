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
enum NativeInstalledTrafficPopulation {
    // DISPLACED_PREFIX
}
final class NativeWorldRenderer {
    var installedGameplayArea = 3, installedOffline = true, driving = false, installedVehicleGeneration = 1
    var position = SIMD3<Float>(0, 0, 10), vehicleWirePosition = SIMD3<Float>.zero, direction: Float = 0
    var remoteVehicles = [RemoteVehicle](), starterAreas = [Int](), generatorAreas = [Int]()
    struct Section { let hasCompleteExteriorWater = true }
    var installedSection: Section? = Section(), groundVehicle: Ground? = Ground()
    var destination: Int?, currentVehicleID: String?
    var allowCar = true, allowBike = false, allowPlane = false
    var bicycleProbes = 0, planeProbes = 0
    var generatorOffset = SIMD3<Float>(40, 0, 0)
    var parkedCarAvoiding = [SIMD3<Float>]()
    func predictedVehicle(_ vehicle: RemoteVehicle) -> RemoteVehicle {
        groundVehicle?.otherVehicle(vehicle.id)?.vehicle ?? vehicle
    }
    func advanceInstalledInteriorDoor() throws -> Bool {
        guard let destination else { return false }
        installedGameplayArea = destination
        self.destination = nil
        return true
    }
    func applying(_ snapshot: Ground.Snapshot, to vehicle: RemoteVehicle) -> RemoteVehicle { snapshot.vehicle }
    func makeInstalledParkedCar(near feet: SIMD3<Float>, heading: Float, preferredModel: String? = nil,
                                avoiding: [SIMD3<Float>]) -> RemoteVehicle? {
        if preferredModel != nil {
            bicycleProbes += 1
            return allowBike ? RemoteVehicle(id: "zgta-offline-bmx", position: feet + SIMD3(0, -6, 0)) : nil
        }
        starterAreas.append(installedGameplayArea)
        parkedCarAvoiding = avoiding
        guard allowCar else { return nil }
        for offset in [SIMD3<Float>(4,3,0), SIMD3<Float>(-4,3,0)] {
            let position = feet + offset
            if !avoiding.contains(where: { simd_distance_squared($0, position) < 16 }) {
                return RemoteVehicle(id: "zgta-offline-car", position: position)
            }
        }
        return nil
    }
    func makeInstalledDinghy() -> RemoteVehicle? { nil }
    func makeInstalledDodo() -> RemoteVehicle? {
        planeProbes += 1
        return allowPlane ? .init(id: "zgta-offline-dodo", position: SIMD3(500, 500, 10)) : nil
    }
    func installedParkedVehicles(near focus: SIMD3<Float>) -> [RemoteVehicle] {
        generatorAreas.append(installedGameplayArea)
        return [RemoteVehicle(id: "zgta-original-parked/stream/2", position: focus + generatorOffset)]
    }
    @discardableResult func removeVehicle(id: String) -> Bool {
        groundVehicle?.bodies.removeValue(forKey: id)
        remoteVehicles.removeAll { $0.id == id }
        return currentVehicleID == id
    }
    // MAKE
    // HIDE
    // PARKED_STATE
}
enum World { case offline, multiplayer }
final class Network { var orderedVehicles = [RemoteVehicle(id: "server-7", position: .zero)] }
final class Loading { func show(title:String,detail:String) {} }
final class Game {
    let network = Network(), worldLoading = Loading()
    var renderer: NativeWorldRenderer?, installedWorld: World? = .offline
    var offlineVehicles = [RemoteVehicle]()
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
let original = game.registeredCars[0], firstStarter = game.registeredCars[1]
var occupiedGenerator = original
occupiedGenerator.health = 601
occupiedGenerator.position.x += 3
game.relocatedOfflineVehicles[original.id] = original
game.currentVehicle = occupiedGenerator
renderer.installedVehicleGeneration += 1
game.refreshInstalledParking(renderer)
check(game.registeredCars.filter { $0.id == original.id } == [occupiedGenerator],
      "A refreshed source generator replaced its occupied vehicle")
game.currentVehicle = nil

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
// A narrow porch can reject the Infernus while the independently parked BMX
// and a far-away aircraft are available. Moving to another eligible ground
// footprint must retry only the missing model.
let porch = Game(), scene = NativeWorldRenderer()
scene.allowCar = false
scene.allowBike = true
scene.allowPlane = true
scene.generatorOffset = SIMD3(4,3,0)
porch.load(scene)
try porch.door(0)
let bicycle = porch.registeredCars.first { $0.id == "zgta-offline-bmx" }!
let plane = porch.registeredCars.first { $0.id == "zgta-offline-dodo" }!
check(scene.starterAreas.count == 1 && !porch.registeredCars.contains(where: { $0.id == "zgta-offline-car" }), "Porch rejection was discarded")
for _ in 0..<30 { porch.refreshInstalledParking(scene) }
scene.allowCar = true
scene.position.x += 31.9
porch.refreshInstalledParking(scene)
check(scene.starterAreas.count == 1, "An unchanged neighbourhood retried expensive parking probes")
scene.position.x += 0.2
porch.refreshInstalledParking(scene)
let added = porch.registeredCars.first { $0.id == "zgta-offline-car" }
let authored = porch.registeredCars.first { $0.id.hasPrefix("zgta-original-parked/") }!
check(added?.position == scene.position + SIMD3(-4,3,0) && scene.parkedCarAvoiding.contains(authored.position),
      "Street retry lost the authored generator's first parking spot")
scene.installedVehicleGeneration += 1
porch.refreshInstalledParking(scene)
try porch.door(3)
try porch.door(0)
check(scene.starterAreas.count == 2 && scene.bicycleProbes == 1 && scene.planeProbes == 1, "Successful models were probed again")
check(porch.registeredCars.contains(bicycle) && porch.registeredCars.contains(plane), "Previously placed vehicles moved on retry")
check(Set(porch.registeredCars.map(\.id)).count == porch.registeredCars.count, "Door return duplicated a registered vehicle")

let page = Game(), pagedScene = NativeWorldRenderer()
pagedScene.installedGameplayArea = 0
pagedScene.allowCar = false
pagedScene.allowPlane = true
page.load(pagedScene)
let occupied = RemoteVehicle(id: "zgta-offline-bmx", position: SIMD3(100,100,10))
page.currentVehicle = occupied
pagedScene.currentVehicleID = occupied.id
pagedScene.driving = true
pagedScene.vehicleWirePosition = pagedScene.position + SIMD3(2,3,0)
pagedScene.allowCar = true
pagedScene.installedVehicleGeneration += 1
page.refreshInstalledParking(pagedScene)
check(page.registeredCars.contains(occupied) && pagedScene.parkedCarAvoiding.contains(pagedScene.vehicleWirePosition)
      && pagedScene.starterAreas.count == 2 && pagedScene.planeProbes == 1, "New vehicle pages failed to retry or replaced the occupied vehicle")
let traffic = Game(), junction = NativeWorldRenderer()
junction.installedGameplayArea = 0
traffic.load(junction)
let prefix = NativeInstalledTrafficPopulation.displacedVehiclePrefix
let live = RemoteVehicle(id: prefix + "moving", position: junction.position)
let far = RemoteVehicle(id: prefix + "wreck", position: junction.position, health: 0)
let driven = RemoteVehicle(id: prefix + "driven", position: junction.position + SIMD3(300,0,0))
traffic.currentVehicle = driven
traffic.offlineVehicles += [live, far, driven]
junction.remoteVehicles = traffic.registeredCars
junction.groundVehicle?.bodies[live.id] = .init(vehicle: live, dynamic: true)
var rolled = far
rolled.position.x += 200
junction.groundVehicle?.bodies[far.id] = .init(vehicle: rolled, dynamic: true)
junction.installedVehicleGeneration += 1
traffic.refreshInstalledParking(junction)
check(traffic.registeredCars.contains(live) && traffic.registeredCars.contains(driven),
      "A nearby displaced car or the player's occupied car was culled")
check(!traffic.registeredCars.contains(far) && junction.groundVehicle?.bodies[far.id] == nil,
      "The live physical pose did not retire the distant wreck and its collision body")
print("PASS cold interior/exterior, partial starter retry, occupied and displaced vehicles, generator spacing, room return, and server authority")

let ide = Data("""
cars
400, family, txd, car, HANDLING, NAME, null, poorfamily, 12
401, police, txd, car, HANDLING, NAME, null, executive, 5
402, bike, txd, bike, HANDLING, NAME, anim, motorbike, 8
403, zero, txd, car, HANDLING, NAME, null, normal, 0
404, invalid, txd, car, HANDLING, NAME, null, normal, -2
end
405, unrelated, txd, car, HANDLING, NAME, null, normal, 1
""".utf8)
check(NativeOriginalPopulationTables.parkedFrequencies(in: ide) == ["family":12, "bike":8],
      "Parked generators admitted an ineligible IDE class, frequency or section")
typealias Candidate = NativeOriginalPopulationTables.ParkingCandidate
let pool = [Candidate(model:400,frequency:12), Candidate(model:402,frequency:8)]
for ticket in 0..<20 {
    check(Candidate.choose(from:pool, inUse:[:], draw:{ _ in ticket }) == (ticket < 12 ? 400 : 402),
          "Weighted original model ticket was assigned to the wrong car")
}
var attempts = 0
check(Candidate.choose(from:pool, inUse:[400:3], draw:{ _ in attempts += 1; return 0 }) == nil && attempts == 10,
      "A saturated local model was selected or retried indefinitely")
check(Candidate.choose(from:[], inUse:[:]) == nil, "Generated a substitute for an unavailable original model")

// Exercise live queue ownership and page prerequisites without IOSurface or proprietary assets.
final class QuietParking {
    struct Roster {
        func civilianVehicleGroups(at: SIMD3<Float>, hour: Double, weekend: Bool) -> [(models: [String], weight: UInt8)] {
            [(["family", "another", "police"], 1)]
        }
    }
    struct Descriptor { let model, sourceClass: String }
    struct Page { let descriptor: Descriptor; let originalVehicleIDE: Data }
    struct Region { var population: Roster? = Roster(); var vehiclePages: [Int: Page] = [:] }
    struct Inputs { let ide: Data }
    struct Source { let modelName: String; let modelID: Int; let physicsInputs: Inputs? }
    struct Body {
        struct Configuration { let kind = "car" }
        let configuration = Configuration()
        let buoyancyMinimum = SIMD3<Double>(0,-2,0), buoyancyMaximum = SIMD3<Double>(0,2,0)
    }
    struct Car { let source: Source; let physics: Body? }
    var region = Region(), roadCars: [String: Car] = [:], unavailableVehicles = Set<String>()
    private var parkedFrequencies: [String: Int]?
    // WARMUP
}
let quiet = QuietParking()
let definitions = Data("cars\n400 family txd car H N null normal 10\n401 another txd car H N null richfamily 5\n402 police txd car H N null executive 5\nend".utf8)
for (id, name) in [(400, "family"), (401, "another"), (402, "police")] {
    quiet.region.vehiclePages[id] = .init(descriptor: .init(model: name, sourceClass: "car"), originalVehicleIDE: definitions)
}
func pool(_ scene: QuietParking) -> [Candidate] {
    scene.randomParkingCandidates(near: .zero, hour: 12, weekend: false, riderReady: { _ in true })
}
check(pool(quiet).isEmpty, "A page became a parked car before loading")
let requested = quiet.parkingPageDemand!
for _ in 0..<100 {
    check(pool(quiet).isEmpty && quiet.parkingPageDemand == requested, "Repeated refresh churned the cold stream request")
}
quiet.unavailableVehicles.insert(requested)
let fallback = quiet.parkingPageDemand!
check(fallback != requested && fallback != "402", "Failed or ineligible page was re-requested")
let id = Int(fallback)!, row = quiet.region.vehiclePages[id]!.descriptor
quiet.roadCars[fallback] = .init(source: .init(modelName: row.model, modelID: id, physicsInputs: nil), physics: .init())
check(quiet.parkingPageDemand == fallback && Candidate.choose(from: pool(quiet), inUse: [:]) == id && quiet.parkingPageDemand == nil,
      "Ready original page did not become a parking candidate")
quiet.roadCars.removeAll()
quiet.unavailableVehicles.insert(fallback)
for _ in 0..<100 {
    check(pool(quiet).isEmpty && quiet.parkingPageDemand == nil, "Exhausted original pages restarted a load loop")
}
print("PASS quiet parking page demand, stable refreshes, conversion failure, real readiness gate and exhaustion")
