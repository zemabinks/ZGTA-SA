import Foundation
import simd

/// Interpolates the eight daily samples for each authored weather. The table
/// can come from the installed PC disc or an existing prepared resource.
final class NativeWorldEnvironment {
    struct ModelLighting {
        var ambient: Float = 1
        var diffuse: Float = 0
        var direction = SIMD3<Float>(0, 0, 1)
    }

    struct Conditions {
        let skyTop: SIMD4<Float>
        let skyBottom: SIMD4<Float>
        let waterColor: SIMD4<Float>
        let farClip: Float
        let fogStart: Float
        var shadowStrength: Float = 0
    }

    private struct Document: Decodable {
        let hours: [Float]
        let weatherNames: [String]
        let colors: [[[Float]]]
    }
    enum Error: Swift.Error { case invalidTable }
    private var hours: [Float] = []
    private var colors: [[[Float]]] = []
    private(set) var weatherNames: [String] = []
    private var request: NativeResourceTask?
    var isLoaded: Bool { !colors.isEmpty }

    init() {}

    convenience init(data: Data) throws {
        self.init()
        try install(data)
    }

    convenience init(original: Data) throws {
        self.init()
        guard (1...262_144).contains(original.count), let text = String(data: original, encoding: .ascii) else {
            throw Error.invalidTable
        }
        var names: [String] = [], colors: [[[Float]]] = []
        for line in text.split(whereSeparator: \.isNewline) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("////") {
                let name = String(trimmed.drop(while: { $0 == "/" })).trimmingCharacters(in: .whitespaces)
                guard names.count < 23, (colors.last?.count ?? 8) == 8, (1...64).contains(name.utf8.count),
                      !names.contains(name) else { throw Error.invalidTable }
                names.append(name)
                colors.append([])
                continue
            }
            let values = trimmed.prefix(while: { $0 != "/" }).split(whereSeparator: \.isWhitespace)
            if values.isEmpty { continue }
            guard let weather = colors.indices.last, colors[weather].count < 8 else { throw Error.invalidTable }
            let offset: Int
            switch values.count {
            case 51: offset = 0
            case 49:
                // On the original US disc one ambient RGB group contains
                // only a single value. Its tab-separated fields still identify
                // the sky, clip and water columns unambiguously.
                let groups = trimmed.split(separator: "\t")
                guard groups.count >= 7, groups[0].split(whereSeparator: \.isWhitespace).count == 1,
                      groups[1...6].allSatisfy({ $0.split(whereSeparator: \.isWhitespace).count == 3 }) else { throw Error.invalidTable }
                offset = -2
            default: throw Error.invalidTable
            }
            let row = values.compactMap { Float($0) }
            guard row.count == values.count, row.allSatisfy(\.isFinite) else { throw Error.invalidTable }
            let rgb = row[(9 + offset)..<(15 + offset)]
            let clip = row[(27 + offset)..<(29 + offset)]
            let water = row[(36 + offset)..<(40 + offset)]
            let shadow = row[24 + offset]
            guard rgb.allSatisfy({ (0...255).contains($0) }), water.allSatisfy({ (0...255).contains($0) }),
                  (0...255).contains(shadow), clip.first! > 0 else { throw Error.invalidTable }
            colors[weather].append(Array(rgb) + Array(clip) + Array(water) + [shadow])
        }
        try install(Document(hours: [0, 5, 6, 7, 12, 19, 20, 22], weatherNames: names, colors: colors))
    }

    deinit { request?.cancel() }

    func load(server: ServerAddress, completion: (() -> Void)? = nil) {
        request?.cancel()
        request = NativeResourceTransport.dataTask(with: server.path("game/native/environment.json")) { [weak self] data, response, _ in
            guard let data, (response as? HTTPURLResponse)?.statusCode == 200 else { return }
            DispatchQueue.main.async {
                guard let self, (try? self.install(data)) != nil else { return }
                completion?()
            }
        }
        request?.resume()
    }

    private func install(_ data: Data) throws {
        try install(JSONDecoder().decode(Document.self, from: data))
    }

    private func install(_ document: Document) throws {
        guard document.hours.count == 8, document.hours.first == 0,
              zip(document.hours, document.hours.dropFirst()).allSatisfy({ $0 < $1 }),
              document.hours.allSatisfy({ $0.isFinite && $0 < 24 }),
              document.weatherNames.count == 23, document.colors.count == 23,
              document.colors.allSatisfy({ weather in
                  weather.count == 8 && weather.allSatisfy { row in
                      [12, 13].contains(row.count) && row.allSatisfy { $0.isFinite }
                  }
              }), Set(document.colors.flatMap { $0.map(\.count) }).count == 1,
              document.colors.allSatisfy({ $0.allSatisfy { $0.count == 12 || (0...255).contains($0[12]) } }) else { throw Error.invalidTable }
        hours = document.hours + [24]
        colors = document.colors
        weatherNames = document.weatherNames
    }

    func sample(weatherFrom: Int, to weatherTo: Int, blend: Float,
                hour: Float, altitude: Float, interiorSky: UInt8? = nil) -> Conditions {
        guard isLoaded else {
            return Conditions(skyTop: SIMD4(0.54, 0.70, 0.81, 1),
                              skyBottom: SIMD4(0.7, 0.8, 0.86, 1),
                              waterColor: SIMD4(0.2, 0.4, 0.5, 0.75),
                              farClip: 1000, fogStart: 700)
        }
        let time = hour.isFinite ? max(0, min(23.999, hour)) : 12
        let height = altitude.isFinite ? altitude : 0
        let weatherBlend = blend.isFinite ? max(0, min(1, blend)) : 1
        var bin = 0
        while bin < hours.count - 2 && time >= hours[bin + 1] { bin += 1 }
        let next = (bin + 1) % (hours.count - 1)
        let share = (time - hours[bin]) / (hours[bin + 1] - hours[bin])
        let from = weatherRow(weatherFrom, bin: bin, next: next, share: share, altitude: height)
        let to = weatherRow(weatherTo, bin: bin, next: next, share: share, altitude: height)
        var result = zip(from, to).map { $0 * (1 - weatherBlend) + $1 * weatherBlend }
        if let interiorSky, (1...16).contains(interiorSky) {
            let index = Int(interiorSky) - 1
            let extra = colors[21 + index / 8][index % 8]
            // An all-zero sky top preserves the active weather's sky.
            let startsAt = extra.prefix(3).allSatisfy { $0 == 0 } ? 6 : 0
            result.replaceSubrange(startsAt..<result.count, with: extra[startsAt...])
        }
        var far = result[6]
        if height > 200 && far > 1000 {
            far = height <= 500 ? far + (1000 - far) * ((height - 200) / 300) : 1000
        }
        return Conditions(skyTop: SIMD4(result[0] / 255, result[1] / 255, result[2] / 255, 1),
                          skyBottom: SIMD4(result[3] / 255, result[4] / 255, result[5] / 255, 1),
                          waterColor: SIMD4(result[8] / 255, result[9] / 255,
                                            result[10] / 255, result[11] / 255),
                          farClip: far, fogStart: result[7], shadowStrength: result.count > 12 ? result[12] : 0)
    }

    private func weatherRow(_ weather: Int, bin: Int, next: Int,
                            share: Float, altitude: Float) -> [Float] {
        let id = colors.indices.contains(weather) ? weather : 10
        var result = zip(colors[id][bin], colors[id][next]).map { $0 * (1 - share) + $1 * share }
        // Smog dissipates as the camera rises above the city, matching the
        // public client's altitude blend from weather2/3 to weather0/1.
        if weather == 2 || weather == 3 {
            let clear = weather == 2 ? 0 : 1
            let amount = max(0, min(1, (altitude - 20) / 200))
            let upper = zip(colors[clear][bin], colors[clear][next]).map { $0 * (1 - share) + $1 * share }
            result = zip(result, upper).map { $0 * (1 - amount) + $1 * amount }
        }
        return result
    }

    /// Browser game time advances one game minute per real second. The
    /// server can apply a millisecond shift or hold an explicit epoch value.
    static func gameHour(epochMilliseconds: Double = Date().timeIntervalSince1970 * 1000,
                         shiftMilliseconds: Double = 0, holdMilliseconds: Double? = nil) -> Float {
        let clock = holdMilliseconds ?? (epochMilliseconds + shiftMilliseconds)
        guard clock.isFinite else { return 12 }
        let minute = (clock / 1000).truncatingRemainder(dividingBy: 1440)
        return Float((minute + (minute < 0 ? 1440 : 0)) / 60)
    }

    static func nightShare(hour: Float) -> Float {
        let time = (hour.truncatingRemainder(dividingBy: 24) + 24).truncatingRemainder(dividingBy: 24)
        if time < 6 || time >= 21 { return 1 }
        if time < 7 { return 7 - time }
        return time < 20 ? 0 : time - 20
    }

    static func automaticVehicleLights(hour: Float, roadWetness: Float, outdoors: Bool, engineRunning: Bool) -> Bool {
        guard outdoors, engineRunning else { return false }
        return nightShare(hour: hour.isFinite ? hour : 12) >= 0.5 || roadWetness >= 0.5
    }

    static func modelLighting(hour: Float, sun: SIMD3<Float>?, outdoors: Bool, flash: Bool) -> ModelLighting {
        guard outdoors else { return .init() }
        let daylight = 1 - nightShare(hour: hour.isFinite ? hour : 12)
        let moon = simd_normalize(SIMD3<Float>(-0.25, 0.45, 0.85))
        let provided = sun ?? SIMD3<Float>(0.50, -0.55, 0.80)
        let aboveHorizon = SIMD3(provided.x, provided.y, max(0.10, provided.z))
        let direction = simd_normalize(moon * (1 - daylight) + simd_normalize(aboveHorizon) * daylight)
        if flash { return .init(ambient: 0.85, diffuse: 0.15, direction: direction) }
        return .init(ambient: 0.24 + 0.42 * daylight, diffuse: 0.10 + 0.32 * daylight, direction: direction)
    }
}
