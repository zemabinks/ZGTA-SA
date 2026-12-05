// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

struct PickupCase: Decodable {
    let name: String
    let data: Data
    let models: [Int]?
    let ammo: [Int]?
    let goodies: [String]
    let hospitals: Int
    let policeStations: Int
}
let folder = URL(fileURLWithPath: CommandLine.arguments[1])
let cases = try JSONDecoder().decode([PickupCase].self, from: Data(contentsOf: folder.appendingPathComponent("cases.json")))
for item in cases {
    do {
        let decoded = try NativeOriginalZoneInitialization.read(in: item.data)
        let rows = decoded.weaponPickups
        guard let models = item.models else { fatalError("Accepted invalid " + item.name) }
        precondition(rows.map(\.model) == models, item.name)
        precondition(rows.map(\.ammunition) == item.ammo!, item.name)
        precondition(decoded.goodiePickups.map { $0.kind.rawValue } == item.goodies, item.name)
        precondition(decoded.hospitals.count == item.hospitals, item.name)
        precondition(decoded.policeStations.count == item.policeStations, item.name)
        precondition(Set(rows.map(\.id)).count == rows.count)
    } catch {
        precondition(item.models == nil, "Rejected valid " + item.name + ": " + error.localizedDescription)
    }
}
let paths = NativeOriginalPopulationTables.textPaths + [NativeOriginalPopulationTables.initializationPath]
let sources = try Dictionary(uniqueKeysWithValues: paths.map { ($0, try Data(contentsOf: folder.appendingPathComponent($0))) })
let current = try NativeOriginalPopulationTables(sources: sources)
precondition(current.weaponPickupRevision == NativeOriginalPopulationTables.currentWeaponPickupRevision)
precondition(!current.needsFreeRoamDeclarations && current.hospitalRestarts?.count == 3)
precondition(current.policeRestarts?.count == 2)
precondition(current.policeStation(near: SIMD3(45,0,0), unlockedCityProgress: 0)?.headingDegrees == 100)
precondition(current.policeStation(near: SIMD3(45,0,0), unlockedCityProgress: 2)?.headingDegrees == 110)
precondition(current.hospital(near: .zero, unlockedCityProgress: -1) == nil)
precondition(current.hospital(near: SIMD3(9,0,0), unlockedCityProgress: 2)?.headingDegrees == 45)
precondition(current.hospital(near: SIMD3(11,0,0), unlockedCityProgress: 2)?.headingDegrees == 90)
precondition(current.hospital(near: SIMD3(11,0,0), unlockedCityProgress: 0)?.headingDegrees == 45)
precondition(current.hospital(near: SIMD3(.nan,0,0), unlockedCityProgress: 2) == nil)
let encoded = try JSONEncoder().encode(current)
var legacy = try JSONSerialization.jsonObject(with: encoded) as! [String: Any]
legacy.removeValue(forKey: "weaponPickupRevision")
legacy.removeValue(forKey: "goodiePickups")
legacy.removeValue(forKey: "hospitalRestarts")
legacy.removeValue(forKey: "policeRestarts")
legacy["weaponPickups"] = []
let old = try JSONDecoder().decode(NativeOriginalPopulationTables.self, from: JSONSerialization.data(withJSONObject: legacy))
try old.validate()
precondition(old.weaponPickupRevision == nil)
precondition(old.needsFreeRoamDeclarations && old.hospital(near: .zero, unlockedCityProgress: 2) == nil)
let upgraded = try old.updatingFreeRoamDeclarations(from: current)
precondition(upgraded.weaponPickups == current.weaponPickups && upgraded.zones == old.zones)
precondition(upgraded.goodiePickups == current.goodiePickups && upgraded.goodiePickups?.count == 2)
precondition(upgraded.hospitalRestarts == current.hospitalRestarts && !upgraded.needsFreeRoamDeclarations)
precondition(old.policeStation(near: .zero, unlockedCityProgress: 2) == nil)
precondition(upgraded.policeRestarts == current.policeRestarts)
var previous = legacy; previous["weaponPickupRevision"] = 1
let versionOne = try JSONDecoder().decode(NativeOriginalPopulationTables.self, from: JSONSerialization.data(withJSONObject: previous))
try versionOne.validate()
let upgradedOne = try versionOne.updatingFreeRoamDeclarations(from: current)
precondition(upgradedOne.goodiePickups == current.goodiePickups)
precondition(upgraded.pedestrianGroups == old.pedestrianGroups && upgraded.cycleRows == old.cycleRows)
var different = legacy
var zones = different["zones"] as! [[String: Any]]
zones[0]["populationType"] = (current.zones[0].populationType + 1) % 20
different["zones"] = zones
let incompatible = try JSONDecoder().decode(NativeOriginalPopulationTables.self, from: JSONSerialization.data(withJSONObject: different))
do {
    _ = try old.updatingFreeRoamDeclarations(from: incompatible)
    fatalError("Accepted unrelated original population")
} catch is NativeOriginalZoneInitialization.Failure {}
legacy["weaponPickupRevision"] = 99
let future = try JSONDecoder().decode(NativeOriginalPopulationTables.self, from: JSONSerialization.data(withJSONObject: legacy))
do { try future.validate(); fatalError("Accepted unsupported pickup revision") }
catch is NativeOriginalZoneInitialization.Failure {}
print("PASS \(cases.count) Swift parser cases, literal and symbolic pickups, hospital and police restarts, bounded declarations and old receipt upgrades")
