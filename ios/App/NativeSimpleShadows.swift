// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import simd

/// Independent projection/clipping for the original simple-shadow resources.
/// GTA Z-up throughout; no render mesh is substituted for authored receivers.
enum NativeSimpleShadows {
    struct Footprint {
        var center: SIMD3<Float>
        var front: SIMD2<Float>
        var side: SIMD2<Float>
        var depth: Float
        var texture: String
        var strength: Float
        var bounds: (minimum: SIMD3<Float>, maximum: SIMD3<Float>) {
            let extent = abs(front) + abs(side)
            return (center - SIMD3(extent.x, extent.y, depth), center + SIMD3(extent.x, extent.y, 0.01))
        }
    }
    struct Vertex {
        var position: SIMD3<Float>
        var uv: SIMD2<Float>
        var color: SIMD4<Float>
    }
    private struct Point {
        var position: SIMD3<Float>
        var local: SIMD2<Float>
    }
    static func pedestrian(at root: SIMD3<Float>, sun: SIMD3<Float>, camera: SIMD3<Float>, strength: Float) -> Footprint? {
        guard finite(root), finite(sun), finite(camera), strength.isFinite, strength > 0 else { return nil }
        let distance = simd_length(SIMD2(root.x-camera.x, root.y-camera.y))
        guard distance < 15 else { return nil }
        let plane = SIMD2(sun.x,sun.y), length = simd_length(plane)
        // The retail reciprocal is undefined at zenith. Keep a finite,
        // deterministic footprint instead of reversing or propagating NaNs.
        let axis = length > 0.00001 ? plane / length : SIMD2<Float>(0,-1)
        let opacity = min(255,strength) * min(1,(15-distance)/7.5)
        return .init(center: root-SIMD3(plane.x,plane.y,0)*0.5,
                     front: -axis*(length+1)*0.5, side: SIMD2(-axis.y,axis.x)*0.5,
                     depth: 4, texture: "shad_ped", strength: opacity)
    }
    static func animatedPedestrian(at root: SIMD3<Float>, sun: SIMD3<Float>, camera: SIMD3<Float>, strength: Float) -> Footprint? {
        guard let simple = pedestrian(at: root,sun: sun,camera: camera,strength: strength) else { return nil }
        let plane = SIMD2(sun.x,sun.y), length = simd_length(plane)
        let direction = length > 0.00001 ? plane/length : SIMD2<Float>(0,-1)
        // The original real-time camera uses horizontal light orientation.
        // Its projection reverses the simple texture's front/side basis.
        return .init(center: root-SIMD3(direction.x,direction.y,0)*1.25,
                     front: direction*1.5,side: SIMD2(direction.y,-direction.x)*0.75,
                     depth: 4,texture: "native_rt_ped_own",strength: simple.strength)
    }
    /// Bounds and basis come from this exact drawn original vehicle occurrence.
    static func vehicle(model: Int, minimum: SIMD3<Float>, maximum: SIMD3<Float>, transform: simd_float4x4,
                        camera: SIMD3<Float>, strength: Float, own: Bool = false, bikeLean: Float = 0) -> Footprint? {
        let position = SIMD3(transform.columns.3.x,transform.columns.3.y,transform.columns.3.z)
        guard model != 539, finite(minimum), finite(maximum), finite(position), finite(camera),
              (0..<4).allSatisfy({ column in (0..<4).allSatisfy { transform[column][$0].isFinite } }),
              strength.isFinite, strength > 0, (0..<3).allSatisfy({ maximum[$0] >= minimum[$0] }) else { return nil }
        let bikes: Set<Int> = [448,461,462,463,468,481,509,510,521,522,523,581,586]
        let helicopters: Set<Int> = [417,425,447,465,469,487,488,497,501,548,563]
        let planes: Set<Int> = [460,464,476,511,512,513,519,520,553,577,592,593]
        let helicopter = helicopters.contains(model), plane = planes.contains(model)
        let maximumDistance: Float = [577,592].contains(model) ? 288 : helicopter || plane ? 144 : 18
        let distance = simd_length(SIMD2(position.x-camera.x,position.y-camera.y))
        guard distance < maximumDistance else { return nil }
        var size = SIMD2(maximum.x-minimum.x,maximum.y-minimum.y), offset: Float = 1
        if [417,425,447,469,487,497].contains(model) { size *= SIMD2(3,1.4); offset = 0.5 }
        else if [448,461,462,481,509,510,521,522].contains(model) { size.y *= 1.2; offset = 0.05 }
        else if [463,468,523].contains(model) { size.y *= 1.5; offset = 0.03 }
        else if [501,465].contains(model) { size *= SIMD2(2,1.5); offset = 0.2 }
        var front = SIMD2(transform.columns.1.x,transform.columns.1.y)
        var side = SIMD2(front.y,-front.x)
        let up = SIMD2(transform.columns.2.x,transform.columns.2.y)
        let sideLength = simd_length(side)
        if sideLength < 0.5 { side = sideLength > 0.00001 ? side/sideLength*0.5 : SIMD2(0.5,0) }
        if transform.columns.2.z < 0 { side = -side }
        var texture = "shad_car"
        if bikes.contains(model) {
            size.x *= 1 + abs(bikeLean.isFinite ? bikeLean : 0)*5.092958
            if abs(transform.columns.0.z) > 0.6 { side = up }
            texture = "shad_bike"
        } else if helicopter {
            texture = "shad_heli"
            if abs(transform.columns.0.z) > 0.57 { side = up }
            if abs(transform.columns.1.z) > 0.57 { front = up }
        } else if plane { texture = "shad_rcbaron" }
        let shift = (size.y*0.5-maximum.y)*offset
        let center = position-SIMD3(transform.columns.1.x,transform.columns.1.y,0)*shift
        let fade = plane ? 1 : min(1,(maximumDistance-distance)/(maximumDistance*0.25))
        return .init(center: center, front: front*size.y*0.5,
                     side: side*size.x*0.5*(transform.columns.2.z > 0 ? 1 : -1),
                     depth: own && (helicopter || plane) ? 50 : 4.5,
                     texture: texture, strength: min(255,strength)*max(0,fade))
    }
    static func project(_ footprint: Footprint, a: SIMD3<Float>, b: SIMD3<Float>, c: SIMD3<Float>,
                        lighting: UInt8, night: Float) -> [Vertex] {
        guard finite(a), finite(b), finite(c), finite(footprint.center), footprint.depth.isFinite,
              footprint.depth > 0, footprint.strength.isFinite, footprint.strength > 0,
              footprint.front.x.isFinite, footprint.front.y.isFinite, footprint.side.x.isFinite, footprint.side.y.isFinite else { return [] }
        let determinant = footprint.side.x*footprint.front.y-footprint.front.x*footprint.side.y
        let normal = simd_cross(b-a,c-a), normalLength = simd_length(normal)
        guard abs(determinant) > 0.00001, normalLength > 0.00001, abs(normal.z)/normalLength > 0.01 else { return [] }
        var points = [a,b,c].map { position -> Point in
            let delta = SIMD2(position.x-footprint.center.x,position.y-footprint.center.y)
            return .init(position: position, local: SIMD2((delta.x*footprint.front.y-delta.y*footprint.front.x)/determinant,
                (footprint.side.x*delta.y-footprint.side.y*delta.x)/determinant))
        }
        let low = footprint.center.z-footprint.depth, high = footprint.center.z+0.01
        let planes: [(Point)->Float] = [{ $0.local.x+1 },{ 1-$0.local.x },{ $0.local.y+1 },{ 1-$0.local.y },
                                        { $0.position.z-low },{ high-$0.position.z }]
        for signedDistance in planes {
            guard !points.isEmpty else { return [] }
            var clipped: [Point] = []
            var previous = points.last!, before = signedDistance(previous)
            for current in points {
                let after = signedDistance(current)
                if (before >= 0) != (after >= 0) {
                    let share = before/(before-after)
                    clipped.append(.init(position: previous.position+(current.position-previous.position)*share,
                                         local: previous.local+(current.local-previous.local)*share))
                }
                if after >= 0 { clipped.append(current) }
                previous = current; before = after
            }
            points = clipped
        }
        guard points.count >= 3 else { return [] }
        let balance = night.isFinite ? max(0,min(1,night)) : 0
        let illumination = Float(lighting & 15)*(1-balance)/30 + Float(lighting >> 4)*balance/30
        let multiplier = min(0.4+0.6*(1-balance),0.3+0.7*illumination)
        let intensity = floor(max(0,min(255,footprint.strength)))
        let strength = intensity/255
        let color = SIMD4<Float>(repeating: floor(intensity*multiplier)/255)
        var vertices: [Vertex] = []
        for i in 1..<points.count-1 {
            for p in [points[0],points[i],points[i+1]] {
                vertices.append(.init(position: p.position+SIMD3(0,0,0.015),uv: simd_clamp((p.local+1)*0.5,.zero,SIMD2(repeating: 1)),
                                      color: SIMD4(color.x,color.y,color.z,strength)))
            }
        }
        return vertices
    }
    private static func finite(_ p: SIMD3<Float>) -> Bool { p.x.isFinite && p.y.isFinite && p.z.isFinite }
}
