// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

struct PickupCase: Decodable {
    let name: String
    let data: Data
    let models: [Int]?
    let ammo: [Int]?
    let goodies: [String]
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
        precondition(Set(rows.map(\.id)).count == rows.count)
    } catch {
        precondition(item.models == nil, "Rejected valid " + item.name + ": " + error.localizedDescription)
    }
}
let paths = NativeOriginalPopulationTables.textPaths + [NativeOriginalPopulationTables.initializationPath]
let sources = try Dictionary(uniqueKeysWithValues: paths.map { ($0, try Data(contentsOf: folder.appendingPathComponent($0))) })
let current = try NativeOriginalPopulationTables(sources: sources)
precondition(current.weaponPickupRevision == NativeOriginalPopulationTables.currentWeaponPickupRevision)
let encoded = try JSONEncoder().encode(current)
var legacy = try JSONSerialization.jsonObject(with: encoded) as! [String: Any]
legacy.removeValue(forKey: "weaponPickupRevision")
legacy.removeValue(forKey: "goodiePickups")
legacy["weaponPickups"] = []
let old = try JSONDecoder().decode(NativeOriginalPopulationTables.self, from: JSONSerialization.data(withJSONObject: legacy))
try old.validate()
precondition(old.weaponPickupRevision == nil)
let upgraded = try old.updatingWeaponPickups(from: current)
precondition(upgraded.weaponPickups == current.weaponPickups && upgraded.zones == old.zones)
precondition(upgraded.goodiePickups == current.goodiePickups && upgraded.goodiePickups?.count == 2)
var previous = legacy; previous["weaponPickupRevision"] = 1
let versionOne = try JSONDecoder().decode(NativeOriginalPopulationTables.self, from: JSONSerialization.data(withJSONObject: previous))
try versionOne.validate()
let upgradedOne = try versionOne.updatingWeaponPickups(from: current)
precondition(upgradedOne.goodiePickups == current.goodiePickups)
precondition(upgraded.pedestrianGroups == old.pedestrianGroups && upgraded.cycleRows == old.cycleRows)
var different = legacy
var zones = different["zones"] as! [[String: Any]]
zones[0]["populationType"] = (current.zones[0].populationType + 1) % 20
different["zones"] = zones
let incompatible = try JSONDecoder().decode(NativeOriginalPopulationTables.self, from: JSONSerialization.data(withJSONObject: different))
do {
    _ = try old.updatingWeaponPickups(from: incompatible)
    fatalError("Accepted unrelated original population")
} catch is NativeOriginalZoneInitialization.Failure {}
legacy["weaponPickupRevision"] = 99
let future = try JSONDecoder().decode(NativeOriginalPopulationTables.self, from: JSONSerialization.data(withJSONObject: legacy))
do { try future.validate(); fatalError("Accepted unsupported pickup revision") }
catch is NativeOriginalZoneInitialization.Failure {}
print("PASS \(cases.count) actual Swift parser cases, ammo-free ownership, literal/symbolic goodies, CFG/bounds/count rejection, old receipt compatibility and population ownership")
