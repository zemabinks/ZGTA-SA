// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import simd

/// Input paths refer to the tester's extracted original files and are never bundled.
@main enum OriginalVehicleSmoke {
    static func main() throws {
        guard CommandLine.arguments.count == 5 else { throw NSError(domain: "Supply DFF, local TXD, generic vehicle TXD and carcols.dat", code: 1) }
        let input = try CommandLine.arguments.dropFirst().map { try Data(contentsOf: URL(fileURLWithPath: $0)) }
        let model = try NativeRenderWareDFF.decode(input[0]), own = try NativeRenderWareTXD.decode(input[1]), shared = try NativeRenderWareTXD.decode(input[2])
        let plan = try NativeRenderWareVehicle.prepare(model: model, own: own, shared: shared)
        let names = Set(plan.instances.compactMap(\.frameName))
        precondition(names.count == 11 && names.contains("wheel") && names.contains("wheel_lb_dummy") && names.contains("wheel_lf_dummy") && names.contains("wheel_rb_dummy"))
        precondition(!names.contains(where: { $0.hasSuffix("_dam") || $0.hasSuffix("_vlo") }))
        let indices = plan.instances.filter { ($0.frameName ?? "").hasPrefix("wheel") }.map(\.geometry)
        precondition(indices.count == 4 && Set(indices).count == 1)
        let textures = Set(plan.textures.map(\.lookupName))
        precondition(textures.contains("infernus92wheel32") && textures.contains("vehicletyres128") && textures.contains("vehiclelights128"))
        precondition(!plan.diagnostics.contains { if case .missingTexture = $0 { return true }; return false })
        guard let palette = NativeVehiclePaint(original: input[3], modelName: "infernus") else { fatalError("Original road car palette failed validation") }
        precondition(palette.metadata.defaults == [12, 1] && palette.metadata.colorVariants.count == 8)
        precondition(palette.metadata.palette[98] == [77, 93, 96])
        precondition(palette.parkedCode(model: 411, primary: -1, secondary: -1) == "411")
        precondition(palette.parkedCode(model: 411, primary: -1, secondary: 9) == "411.12.9.")
        precondition(palette.parkedCode(model: 411, primary: 0, secondary: 999) == "411.0.1.")
        let custom = palette.colors(code: "411.16777216.16777471", model: 411)
        precondition(palette.encodedColor(slot: 0, colors: custom) == .zero && palette.encodedColor(slot: 1, colors: custom) == SIMD3(0,0,1))
        for instance in plan.instances {
            let mesh = plan.geometries[instance.geometry]
            var low = SIMD3<Float>(repeating: .infinity), high = SIMD3<Float>(repeating: -.infinity)
            for v in mesh.vertices {
                let p = instance.frameTransform * SIMD4(v.position, 1)
                low = simd_min(low, SIMD3(p.x,p.y,p.z)); high = simd_max(high, SIMD3(p.x,p.y,p.z))
            }
            print(instance.frameName ?? "unnamed", low, high)
        }
        print("PASS", plan.instances.count, "instances,", plan.geometries.count, "meshes,", plan.draws.count, "material draws,", plan.textures.count, "bound textures,", palette.metadata.palette.count, "palette entries")
    }
}
