// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import simd

/// Arguments: user's PC 1.0 US executable, water.dat, optional browser wave capture.
@main
enum OriginalWeatherRegression {
    struct Reference: Decodable {
        struct Sample: Decodable {
            let pos: SIMD2<Float>
            let time: Double
            let from, to: Int
            let blend, rough, height: Float
            let normal: SIMD3<Float>
            let heights: SIMD2<Float>?
            let override: SIMD2<Float>?
        }
        let cases: [Sample]
    }

    static func main() throws {
        precondition((3...4).contains(CommandLine.arguments.count))
        func load(_ index: Int) throws -> Data {
            try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[index]), options: .mappedIfSafe)
        }
        guard let tables = NativeOriginalWeatherTables.read(retailExecutable: try load(1)) else {
            preconditionFailure("Expected the supported original retail executable")
        }
        let receipt = try JSONEncoder().encode(tables)
        let reopened = try JSONDecoder().decode(NativeOriginalWeatherTables.self, from: receipt)
        precondition(reopened == tables && reopened.isValid)
        let water = try NativeWorldWater(original: load(2))
        let waves = NativeWaterWaves()
        waves.useOriginalSurface(true, weather: (reopened.wind, reopened.xFactors, reopened.yFactors))
        var authored = 0
        waves.set(timeMilliseconds: 1234, roughness: waves.weatherRoughness(from: 0, to: 0, blend: 0))
        for index in water.polygons.indices where water.isVisibleOutside(index) {
            let points = water.polygons[index]
            let center = points.reduce(.zero, +) / Float(points.count)
            guard let amplitudes = water.exteriorSurface(at: center, fullWorld: true, within: { _ in false })?.waves else {
                continue
            }
            let sample = waves.rise(x: center.x, y: center.y, source: amplitudes)
            precondition(sample.height.isFinite && abs(simd_length(sample.normal) - 1) < 0.00001)
            authored += 1
        }
        precondition(authored > 0)
        let reference = CommandLine.arguments.count == 4 ? try JSONDecoder().decode(Reference.self, from: load(3)) : nil
        var largest: Float = 0
        var sharedSurfaces = 0
        var distinctSurfaces = 0
        for item in reference?.cases ?? [] {
            let rough = waves.weatherRoughness(from: item.from, to: item.to, blend: item.blend)
            largest = max(largest, abs(rough - item.rough))
            waves.set(timeMilliseconds: item.time, roughness: rough)
            let x = item.pos.x, y = item.pos.y
            let expectedNormal = SIMD3(item.normal.x, -item.normal.z, item.normal.y)
            let fromBrowserAmplitudes = waves.rise(x: x, y: y, source: item.heights)
            largest = max(largest, abs(fromBrowserAmplitudes.height - item.height),
                          simd_distance(fromBrowserAmplitudes.normal, expectedNormal))
            guard item.override == nil, let expected = item.heights else { continue }
            let point = SIMD3(x, y, 0)
            guard let source = water.exteriorSurface(at: point, fullWorld: true, within: { _ in false })?.waves,
                  simd_distance(source, expected) < 0.00001 else {
                distinctSurfaces += 1
                continue
            }
            let fromDisc = waves.rise(x: x, y: y, source: source)
            largest = max(largest, abs(fromDisc.height - item.height), simd_distance(fromDisc.normal, expectedNormal))
            sharedSurfaces += 1
        }
        if reference != nil { precondition(sharedSurfaces > 0 && largest < 0.00002) }
        var blends = 0
        for from in reopened.wind.indices {
            for to in reopened.wind.indices {
                for blend: Float in [0, 0.25, 0.5, 0.75, 1] {
                    let interpolated = reopened.wind[from] + (reopened.wind[to] - reopened.wind[from]) * Double(blend)
                    let expected = Float(min(1, 0.3 + interpolated))
                    precondition(abs(waves.weatherRoughness(from: from, to: to, blend: blend) - expected) < 0.000001)
                    blends += 1
                }
            }
        }
        print("PASS", authored, "original surface samples and", blends, "weather blends")
        if let reference {
            print("PASS", reference.cases.count, "browser wave samples,", sharedSurfaces, "matching original surfaces,",
                  distinctSurfaces, "with different or absent surface amplitudes. Maximum wave/normal/roughness error:", largest)
        }
    }
}
