// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

/// Offline PC free-roam weather, with one shared list position across regions.
/// Behaviour reference: gta-reversed, CWeather::Init, Update and FindWeatherRegion.
struct NativeOriginalWeatherClock {
    private let sequences: [String: [Int]]
    private var index = 0
    private var current = NativeRegionalWeather.State(from: 0, to: 0, blend: 0)

    init?(tables: NativeOriginalWeatherTables) {
        guard tables.isValid else { return nil }
        sequences = tables.sequences
    }

    mutating func sample(hour: Float, camera: SIMD3<Float>) -> NativeRegionalWeather.State {
        guard hour.isFinite, (0...24).contains(hour), camera.x.isFinite,
              camera.y.isFinite, camera.z.isFinite else { return current }
        let secondOfHour = Int(Double(hour) * 3600) % 3600
        let blend = Float(secondOfHour) / 3600
        var from = current.from, to = current.to
        if blend < current.blend {
            from = to
            if camera.z < 950, let region = sequences[NativeRegionalWeather.region(x: camera.x, y: camera.y)] {
                index = (index + 1) % region.count
                to = region[index]
            }
        }
        current = .init(from: from, to: to, blend: blend)
        return current
    }
}
