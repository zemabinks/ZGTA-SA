// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

@main
enum OriginalWaterRegression {
    static func main() throws {
        func vertex(_ x: Int, _ y: Int, _ z: Int) -> String { "\(x) \(y) \(z) 0 0 0 0" }
        let rectangle = [vertex(4, 4, 8), vertex(0, 4, 4), vertex(4, 0, 4), vertex(0, 0, 0)]
        let triangle = [vertex(10, 10, 20), vertex(16, 10, 20), vertex(10, 16, 20)]
        let water = try NativeWorldWater(original: Data(("processed\n" + rectangle.joined(separator: " ") + " 1\n"
            + triangle.joined(separator: " ") + " 2\n").utf8))
        precondition(water.polygons.count == 2 && water.isVisibleOutside(0) && !water.isVisibleOutside(1))
        let covered: (SIMD3<Float>) -> Bool = { _ in true }
        precondition(water.exteriorHeight(at: SIMD3(2, 2, 0), within: covered) == 4)
        precondition(water.exteriorHeight(at: SIMD3(2, 2, 0), within: { _ in false }) == nil)
        precondition(water.exteriorHeight(at: SIMD3(11, 11, 20), within: covered) == nil)
        precondition(water.height(x: 4000, y: 0, z: 0) == 0)
        precondition(water.exteriorHeight(at: SIMD3(4000, 0, 0), within: covered) == nil)
        let noTerrain: (SIMD3<Float>) -> Bool = { _ in false }
        precondition(water.exteriorHeight(at: SIMD3(2, 2, 0), fullWorld: true, within: noTerrain) == 4)
        precondition(water.exteriorHeight(at: SIMD3(11, 11, 20), fullWorld: true, within: noTerrain) == nil)
        precondition(water.exteriorHeight(at: SIMD3(100, 100, 0), fullWorld: true, within: noTerrain) == nil)
        precondition(water.exteriorHeight(at: SIMD3(3000, 0, 0), fullWorld: true, within: noTerrain) == nil)
        precondition(water.exteriorHeight(at: SIMD3(3001, 0, 0), fullWorld: true, within: noTerrain) == 0)
        precondition(water.exteriorHeight(at: SIMD3(-40000, 3000, 0), fullWorld: true, within: noTerrain) == 0)
        precondition(water.exteriorHeight(at: SIMD3(0, 40001, 0), fullWorld: true, within: noTerrain) == nil)
        precondition(water.height(x: 2, y: 2, z: 0) == 4)
        precondition(water.height(x: 11, y: 11, z: 20) == 20)
        precondition(water.height(x: 11, y: 11, z: -100) == nil)
        precondition(water.height(x: 15, y: 15, z: 20) == nil)
        for bad in ["processed", triangle.joined(separator: " ") + " 9",
                    triangle.joined(separator: " ").replacingOccurrences(of: "20", with: "nan"),
                    Array(repeating: vertex(9, 2, 3), count: 4).joined(separator: " ")] {
            do { _ = try NativeWorldWater(original: Data(bad.utf8)); preconditionFailure("Invalid polygon was accepted") }
            catch { }
        }
        if let file = CommandLine.arguments.dropFirst().first {
            let installed = try NativeWorldWater(original: Data(contentsOf: URL(fileURLWithPath: file)))
            let quads = installed.polygons.filter { $0.count == 4 }.count
            let visible = installed.polygons.indices.filter { installed.isVisibleOutside($0) }.count
            print("Decoded \(installed.polygons.count) original water polygons (\(quads) quads), \(visible) visible outdoors")
            for (index, p) in installed.polygons.enumerated() {
                let center = p.reduce(SIMD3<Float>.zero, +) / Float(p.count)
                guard let surface = installed.height(x: center.x, y: center.y, z: center.z) else {
                    preconditionFailure("Missing surface at an authored polygon center")
                }
                precondition(surface >= center.z - 0.001)
                if installed.isVisibleOutside(index) {
                    let waterOnly = installed.exteriorHeight(at: center, fullWorld: true, within: noTerrain)
                    precondition(waterOnly != nil && waterOnly! >= center.z - 0.001)
                }
            }
        }
        print("Original water surface regression passed")
    }
}
