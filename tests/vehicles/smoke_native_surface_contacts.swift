// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import simd

var checks = 0
func check(_ value: Bool, _ why: String) {
    precondition(value, why)
    checks += 1
}
let tableURL = URL(fileURLWithPath: CommandLine.arguments[1])
let source = URL(fileURLWithPath: CommandLine.arguments[2])
let out = URL(fileURLWithPath: CommandLine.arguments[3])
let text = try String(contentsOf: tableURL, encoding: .ascii)
let rows = text.split(whereSeparator: \.isNewline).compactMap { line -> [Substring]? in
    let fields = line.prefix(while: { $0 != "#" }).split(whereSeparator: \.isWhitespace)
    return fields.isEmpty ? nil : fields
}
let groups = ["RUBBER":0, "HARD":1, "ROAD":2, "LOOSE":3, "SAND":4, "WET":5]
check(rows.count == 179, "compatible original material catalogue")
for (id, fields) in rows.enumerated() {
    check(fields.count >= 4, "source material fields")
    let group = groups[String(fields[1])]!
    let contact = NativeVehicleDynamics.RayHit.fromCollision(distance: 0.4, normal: SIMD3(0,1,0),
        surface: -1, material: id, fallbackSurface: 2, surfaceVelocity: SIMD3(1,2,3))
    check(contact.surface == group && contact.material == id, "original material ID/class \(id)")
    check(contact.distance == 0.4 && contact.normal == SIMD3(0,1,0) && contact.surfaceVelocity == SIMD3(1,2,3), "query geometry and moving-ground velocity retained")
    check(NativeVehicleDynamics.wetCoefficient(material: id, surface: group) == Double(fields[3])!, "original wet multiplier \(id)")
    check(Double(fields[2]) == 1, "unmodified original tyre multiplier")
}
for (material, face, coarse, expected) in [(-1,-1,5,5), (255,3,2,3), (179,-1,-1,2), (Int.max,4,0,4)] {
    let hit = NativeVehicleDynamics.RayHit.fromCollision(distance: 1, normal: SIMD3(0,1,0),
        surface: face, material: material, fallbackSurface: coarse)
    check(hit.surface == expected && hit.material == material, "unknown/custom ID keeps explicit fallback")
}

guard let world = SwiftRapierWorld() else { fatalError("native Rapier unavailable") }
var actualMaterials = Set<Int>(), models = 0
for name in ["lae2_1.col", "lae2_2.col", "lae2_3.col"] {
    let decoded = try NativeRenderWareCollision.decode(Data(contentsOf: source.appendingPathComponent(name)))
    models += decoded.count
    for model in decoded {
        for face in model.mesh.faces where actualMaterials.count < 12 {
            let material = Int(face.surface.material)
            guard !actualMaterials.contains(material), rows.indices.contains(material) else { continue }
            let original = [face.a,face.b,face.c].map { model.mesh.vertices[Int($0)] }
            let vertices = original.map(SwiftRapierWorld.gtaToRapier)
            let cross = simd_cross(vertices[1]-vertices[0], vertices[2]-vertices[0])
            guard simd_length(cross) > 0.0001 else { continue }
            let normal = simd_normalize(cross), centre = (vertices[0]+vertices[1]+vertices[2])/3
            guard let collider = world.addTriangleMesh(.init(vertices: vertices, indices: [0,1,2], surfaces: [-1], materials: [Int32(material)])) else { fatalError("original face rejected") }
            // Deliberately conflicting coarse audio metadata, as in hosted cells.
            world.setColliderQueryMetadata(collider, surface: 2, material: 1)
            guard let hit = world.raycast(origin: centre+normal*0.1, direction: -normal, distance: 0.2) else { fatalError("original COL face ray missed") }
            let contact = NativeVehicleDynamics.RayHit.fromCollision(distance: Double(hit.distance), normal: SIMD3<Double>(hit.normal),
                surface: hit.surface, material: hit.material, fallbackSurface: hit.coarseSurface)
            check(hit.material == material && hit.coarseMaterial == 1, "raw original COL and coarse sound remain distinct")
            check(contact.surface == groups[String(rows[material][1])]! && contact.material == material, "real collision reaches correct original tyre class")
            check(world.removeCollider(collider), "test-owned original face removed")
            actualMaterials.insert(material)
        }
    }
}
check(actualMaterials.count >= 4 && actualMaterials.contains(where: { NativeVehicleDynamics.originalAdhesionGroup(material: $0) == 3 }), "actual original non-road COL coverage")
func slide(material: Int, wetness: Double) -> Double {
    let wheels = [(true,true),(false,true),(true,false),(false,false)].map { front,left in
        NativeVehicleDynamics.WheelSpecification(centre: SIMD3(left ? -0.8:0.8,-0.35,front ? -1.3:1.3),
            radius: 0.35, front: front, left: left)
    }
    let solver = NativeVehicleDynamics(configuration: .init(table: .init(model: 420, values: [:]),
        origin: 0, wheels: wheels), random: { 0.37 })!
    var input = NativeVehicleDynamics.Input(); input.wetness = wetness
    let state = NativeVehicleDynamics.BodyState(position: SIMD3(0,0.8,0), rotation: simd_quatd(angle: 0,axis: SIMD3(0,1,0)),
        linearVelocity: SIMD3(8,0,-12), angularVelocity: .zero)
    let result = solver.step(delta: 1.0/50, input: input, body: state) { _,_,_ in
        .fromCollision(distance: 0.45, normal: SIMD3(0,1,0), surface: -1, material: material, fallbackSurface: 2)
    }
    check(result.linearVelocity.x.isFinite && result.wheels.allSatisfy({ $0.counts > 0 }), "production solver grounded slide")
    return result.linearVelocity.x
}
let dryRoad = slide(material: 0,wetness: 0), dryGrass = slide(material: 13,wetness: 0), wetGrass = slide(material: 13,wetness: 1)
check(dryRoad < dryGrass && dryGrass < wetGrass && wetGrass < 8, "original grass and wetness reduce actual lateral tyre force")
let report: [String:Any] = ["status":"PASS", "checks":checks, "originalRows":rows.count,
    "originalCollisionModels":models, "actualCollisionMaterials":actualMaterials.sorted(),
    "lateralVelocityAfterOneTick":["dryRoad":dryRoad,"dryGrass":dryGrass,"wetGrass":wetGrass],
    "limitations":["Standard PC surface enum only; owner-modified surfinfo overrides are not loaded by this change.",
                   "Original retail runtime driving feel and physical-device acceptance remain separate."]]
try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted,.sortedKeys]).write(to: out.appendingPathComponent("report.json"))
print("PASS \(checks):179 original surface rows and actual COL -> Rapier -> tyre contacts; materials \(actualMaterials.sorted())")
