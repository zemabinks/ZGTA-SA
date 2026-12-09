import Foundation
import simd

/// Interpolates the eight daily samples for each authored weather. The table
/// can come from the installed PC disc or an existing prepared resource.
final class NativeWorldEnvironment {
    /// Original table values remain in byte units until the render boundary.
    /// Interpolation precedes the original CRGBA truncation and RGB scaling.
    struct SceneColours {
        var first: SIMD4<Float>
        var second: SIMD4<Float>

        func mixed(with other: Self, share: Float) -> Self {
            .init(first:first*(1-share)+other.first*share,
                  second:second*(1-share)+other.second*share)
        }
    }

    struct SceneColourState {
        private(set) var retainedLighting: Float = 0.35

        mutating func reset() {retainedLighting=0.35}

        mutating func prepare(_ colours: SceneColours, lighting: EntityLighting?,
                              contactBrightness: Float?, delta: Float) -> SceneColours {
            var multiplier: Float = 1
            if let lighting,let contactBrightness,contactBrightness.isFinite,
               (0...1).contains(contactBrightness) {
                let ambient=(lighting.ambient.x+lighting.ambient.y+lighting.ambient.z)/3
                let a=colours.first,b=colours.second
                let target=(ambient+contactBrightness)*((a.x+a.y+a.z)/765*0.5+0.5)+(b.x+b.y+b.z)/765*0.5
                if target.isFinite {
                    // The original timer caps a frame at three 50Hz units.
                    let step=(delta.isFinite ? max(0,min(0.06,delta)):0)*50*0.0005
                    let distance=target-retainedLighting
                    if abs(distance)>=step {retainedLighting += distance<=0 ? -step:step}
                    else {retainedLighting=target}
                    retainedLighting=min(0.35,retainedLighting)
                    multiplier += 1-retainedLighting/0.35
                }
            }
            func bytes(_ raw: SIMD4<Float>) -> SIMD4<Float> {
                var result=SIMD4<Float>.zero
                for i in 0..<4 {
                    guard raw[i].isFinite else {continue}
                    let byte=Int(max(0,min(255,raw[i])))
                    result[i]=Float((i==3 ? byte:Int(Float(byte)*multiplier)) & 255)/255
                }
                return result
            }
            return .init(first:bytes(colours.first),second:bytes(colours.second))
        }
    }

    struct EntityLighting {
        var ambient: SIMD3<Float>
        var objectAmbient: SIMD3<Float>
        var directional: Float

        func mixed(with other: Self, share: Float) -> Self {
            .init(ambient: ambient * (1-share) + other.ambient * share,
                  objectAmbient: objectAmbient * (1-share) + other.objectAmbient * share,
                  directional: directional * (1-share) + other.directional * share)
        }

        func modelLighting(contacts: [UInt8?], hour: Float, sun: SIMD3<Float>?, flash: Bool) -> ModelLighting? {
            guard hour.isFinite, let contact = NativeWorldEnvironment.contactLighting(contacts,
                night: NativeWorldEnvironment.nightShare(hour: hour)) else { return nil }
            return modelLighting(contactBrightness:contact,hour:hour,sun:sun,flash:flash)
        }

        func modelLighting(contactBrightness: Float, hour: Float, sun: SIMD3<Float>?, flash: Bool) -> ModelLighting? {
            guard hour.isFinite, contactBrightness.isFinite, (0...1).contains(contactBrightness) else { return nil }
            var result = NativeWorldEnvironment.modelLighting(hour: hour, sun: sun, outdoors: true, flash: false)
            let factor = ((ambient.x + ambient.y + ambient.z)/3 + contactBrightness) * 0.95 + 0.05
            result.ambient = factor
            result.ambientColor = flash ? SIMD3(repeating: 1) : objectAmbient
            result.diffuse = factor * directional
            return result
        }
    }
    struct ModelLighting {
        var ambient: Float = 1
        var diffuse: Float = 0
        var direction = SIMD3<Float>(0, 0, 1)
        var ambientColor = SIMD3<Float>(repeating: 1)
        var extraLights: [(direction: SIMD3<Float>, color: SIMD3<Float>)] = []
    }

    /// Physical entities start with brightness1 in the original. A real COL
    /// contact replaces it; absent support retains the previous value in air
    /// or water. Rotate a bounded query schedule rather than sharing by skin.
    struct PedestrianLightingContacts {
        private var values: [String:Float] = [:]
        private var active: Set<String> = []
        private var scheduled: Set<String> = []
        private var cursor = 0
        private var source: ObjectIdentifier?

        func retainedBrightness(identity: String) -> Float {values[identity] ?? 1}

        mutating func beginFrame(identities: [String], source: ObjectIdentifier?, maximum: Int = 8) {
            if self.source != source { values.removeAll(keepingCapacity:true);cursor=0;self.source=source }
            let candidates=Set(identities.filter{ !$0.isEmpty && $0.utf8.count<=128 })
            var ordered=candidates.filter{ $0 != "own" }.sorted()
            ordered=Array(ordered.prefix(511))
            active=Set(ordered)
            if candidates.contains("own") {active.insert("own")}
            values=values.filter{active.contains($0.key)}
            scheduled.removeAll(keepingCapacity:true)
            let budget=max(0,min(8,maximum))
            if budget>0,active.contains("own") {scheduled.insert("own")}
            let take=min(ordered.count,budget-scheduled.count)
            if !ordered.isEmpty {
                cursor %= ordered.count
                for index in 0..<take {scheduled.insert(ordered[(cursor+index)%ordered.count])}
                cursor=(cursor+take)%ordered.count
            } else {cursor=0}
        }

        mutating func brightness(identity: String?, night: Float, query: () -> UInt8?) -> Float {
            guard let identity,active.contains(identity) else {return 1}
            if scheduled.remove(identity) != nil, let byte=query(),
               let value=NativeWorldEnvironment.contactLighting(Array(repeating:byte,count:4),night:night) {
                values[identity]=value
            }
            return values[identity] ?? 1
        }
    }

    struct Conditions {
        let skyTop: SIMD4<Float>
        let skyBottom: SIMD4<Float>
        let waterColor: SIMD4<Float>
        let farClip: Float
        let fogStart: Float
        var shadowStrength: Float = 0
        var entityLighting: EntityLighting? = nil
        var sceneColours: SceneColours? = nil
        var spriteBrightness: Float? = nil
    }

    private struct Document: Decodable {
        let hours: [Float]
        let weatherNames: [String]
        let colors: [[[Float]]]
    }
    enum Error: Swift.Error { case invalidTable }
    private var hours: [Float] = []
    private var colors: [[[Float]]] = []
    private var originalLights: [[EntityLighting?]] = []
    private var originalSceneColours: [[SceneColours]] = []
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
        var lights: [[EntityLighting?]] = []
        var sceneColours: [[SceneColours]] = []
        for line in text.split(whereSeparator: \.isNewline) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("////") {
                let name = String(trimmed.drop(while: { $0 == "/" })).trimmingCharacters(in: .whitespaces)
                guard names.count < 23, (colors.last?.count ?? 8) == 8, (1...64).contains(name.utf8.count),
                      !names.contains(name) else { throw Error.invalidTable }
                names.append(name)
                colors.append([])
                lights.append([])
                sceneColours.append([])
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
            let sprite = row[23 + offset]
            let post = Array(row[(40+offset)..<(48+offset)])
            guard rgb.allSatisfy({ (0...255).contains($0) }), water.allSatisfy({ (0...255).contains($0) }),
                  post.allSatisfy({ (0...255).contains($0) }),
                  (0...255).contains(sprite),
                  (0...255).contains(shadow), clip.first! > 0 else { throw Error.invalidTable }
            // Original stores a signed byte after the x87 scaled rounding.
            // Keep the scanned Float input, without an extra Float rounding
            // before truncation at values such as0.35.
            let packedSprite=Int8(bitPattern:UInt8(Int(Double(sprite)*10+0.5)&255))
            colors[weather].append(Array(rgb) + Array(clip) + Array(water) + [shadow,Float(packedSprite)])
            sceneColours[weather].append(.init(first:SIMD4(Float(Int(post[1]) & 255),Float(Int(post[2]) & 255),
                Float(Int(post[3]) & 255),Float(Int(post[0]*2) & 255)),
                second:SIMD4(Float(Int(post[5]) & 255),Float(Int(post[6]) & 255),
                Float(Int(post[7]) & 255),Float(Int(post[4]*2) & 255))))
            if offset == 0, row.prefix(6).allSatisfy({ (0...255).contains($0) }),
               let directional = row.last, (0...255).contains(directional) {
                // PC stores a byte after truncating the float and scaling by
                // 100; ColourSet restores hundredths. The earlier direct RGB
                // triplet is unused by that original lighting setup.
                let packed = (Int(directional) * 100) & 255
                lights[weather].append(.init(ambient: SIMD3(row[0],row[1],row[2])/255,
                    objectAmbient: SIMD3(row[3],row[4],row[5])/255,
                    directional: Float(packed)/100 * (255.0/256)))
            } else {
                // The known malformed 49-column row has no complete ambient
                // RGB. Keep sky parsing, but do not invent entity lighting.
                lights[weather].append(nil)
            }
        }
        try install(Document(hours: [0, 5, 6, 7, 12, 19, 20, 22], weatherNames: names, colors: colors),originalFields:true)
        originalLights = lights
        originalSceneColours = sceneColours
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

    private func install(_ document: Document, originalFields: Bool = false) throws {
        guard document.hours.count == 8, document.hours.first == 0,
              zip(document.hours, document.hours.dropFirst()).allSatisfy({ $0 < $1 }),
              document.hours.allSatisfy({ $0.isFinite && $0 < 24 }),
              document.weatherNames.count == 23, document.colors.count == 23,
              document.colors.allSatisfy({ weather in
                  weather.count == 8 && weather.allSatisfy { row in
                      (originalFields ? row.count==14:[12,13].contains(row.count)) && row.allSatisfy { $0.isFinite }
                  }
              }), Set(document.colors.flatMap { $0.map(\.count) }).count == 1,
              document.colors.allSatisfy({ $0.allSatisfy { $0.count == 12 || (0...255).contains($0[12]) } }) else { throw Error.invalidTable }
        hours = document.hours + [24]
        colors = document.colors
        originalLights = []
        originalSceneColours = []
        weatherNames = document.weatherNames
    }

    func sample(weatherFrom: Int, to weatherTo: Int, blend: Float,
                hour: Float, altitude: Float, interiorSky: UInt8? = nil,
                underwater: Float = 0) -> Conditions {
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
        var entityLight: EntityLighting?
        var sceneColours: SceneColours?
        if !originalSceneColours.isEmpty {
            sceneColours=sceneColourRow(weatherFrom,bin:bin,next:next,share:share,altitude:height)
                .mixed(with:sceneColourRow(weatherTo,bin:bin,next:next,share:share,altitude:height),share:weatherBlend)
        }
        let firstLight = lightRow(weatherFrom, bin: bin, next: next, share: share, altitude: height)
        let lastLight = lightRow(weatherTo, bin: bin, next: next, share: share, altitude: height)
        if weatherBlend == 0 { entityLight = firstLight }
        else if weatherBlend == 1 { entityLight = lastLight }
        else if let a = firstLight, let b = lastLight { entityLight = a.mixed(with: b, share: weatherBlend) }
        if let interiorSky, (1...16).contains(interiorSky) {
            let index = Int(interiorSky) - 1
            let extra = colors[21 + index / 8][index % 8]
            // An all-zero sky top preserves the active weather's sky.
            let startsAt = extra.prefix(3).allSatisfy { $0 == 0 } ? 6 : 0
            result.replaceSubrange(startsAt..<result.count, with: extra[startsAt...])
            if !originalLights.isEmpty { entityLight = originalLights[21 + index / 8][index % 8] }
            if !originalSceneColours.isEmpty {sceneColours=originalSceneColours[21+index/8][index%8]}
        }
        let waterShare = underwater.isFinite ? max(0,min(1,underwater)) : 0
        if waterShare > 0 {
            // The original camera blends the hourly underwater weather row,
            // after extra/interior colours, rather than applying a fixed tint.
            let water = weatherRow(20,bin:bin,next:next,share:share,altitude:height)
            result = zip(result,water).map { $0*(1-waterShare)+$1*waterShare }
            let waterLight = lightRow(20,bin:bin,next:next,share:share,altitude:height)
            if waterShare == 1 { entityLight = waterLight }
            else if let a = entityLight, let b = waterLight { entityLight = a.mixed(with:b,share:waterShare) }
            else { entityLight = nil }
            if let current=sceneColours {
                sceneColours=current.mixed(with:sceneColourRow(20,bin:bin,next:next,share:share,altitude:height),share:waterShare)
            }
        }
        var far = result[6]
        if height > 200 && far > 1000 {
            far = height <= 500 ? far + (1000 - far) * ((height - 200) / 300) : 1000
        }
        return Conditions(skyTop: SIMD4(result[0] / 255, result[1] / 255, result[2] / 255, 1),
                          skyBottom: SIMD4(result[3] / 255, result[4] / 255, result[5] / 255, 1),
                          waterColor: SIMD4(result[8] / 255, result[9] / 255,
                                            result[10] / 255, result[11] / 255),
                          farClip: far, fogStart: result[7], shadowStrength: result.count > 12 ? result[12] : 0,
                          entityLighting: entityLight,sceneColours:sceneColours,
                          spriteBrightness:result.count>13 ? result[13]:nil)
    }

    /// Camera waterline coverage from the qualified PC camera writer. Query
    /// the actual waved surface 0.4m in front of the eye, not the player root.
    static func originalUnderwaterShare(camera: SIMD3<Float>, forward: SIMD3<Float>,
                                        water: (SIMD3<Float>) -> Float?) -> Float {
        guard (0..<3).allSatisfy({ camera[$0].isFinite && forward[$0].isFinite }) else { return 0 }
        let probe = camera + forward * 0.4
        guard (0..<3).allSatisfy({ probe[$0].isFinite }) else { return 0 }
        guard let height = water(probe), height.isFinite else { return 0 }
        // Preserve the stored Float inputs while avoiding an extra rounding
        // of world height in the middle of the original x87 expression.
        let halfBand = Double(Float(0.6))
        return max(0,min(1,Float(1 - (Double(probe.z)-(Double(height)-halfBand)) * Double(Float(5.0/6)))))
    }

    private func lightRow(_ weather: Int, bin: Int, next: Int, share: Float, altitude: Float) -> EntityLighting? {
        if (weather == 2 || weather == 3), altitude >= 220 {
            return lightRow(weather == 2 ? 0:1, bin: bin, next: next, share: share, altitude: altitude)
        }
        let id = originalLights.indices.contains(weather) ? weather : 10
        guard originalLights.indices.contains(id), let a = originalLights[id][bin] else { return nil }
        // A missing next sample must not discard an exact valid current hour.
        let value: EntityLighting
        if share == 0 { value = a }
        else if let b = originalLights[id][next] { value = a.mixed(with: b, share: share) }
        else { return nil }
        if weather == 2 || weather == 3 {
            let amount = max(0,min(1,(altitude-20)/200))
            if amount == 0 { return value }
            guard let clear = lightRow(weather == 2 ? 0:1, bin: bin, next: next, share: share, altitude: altitude) else { return nil }
            return value.mixed(with: clear, share: amount)
        }
        return value
    }

    private func sceneColourRow(_ weather: Int, bin: Int, next: Int, share: Float, altitude: Float) -> SceneColours {
        let id=originalSceneColours.indices.contains(weather) ? weather:10
        var result=originalSceneColours[id][bin].mixed(with:originalSceneColours[id][next],share:share)
        if weather==2 || weather==3 {
            result=result.mixed(with:sceneColourRow(weather-2,bin:bin,next:next,share:share,altitude:altitude),
                                share:max(0,min(1,(altitude-20)/200)))
        }
        return result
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

    /// PC tColLighting defaults to half-scale nibble brightness. Vehicle
    /// CalculateLightingFromCollision averages its four stored samples.
    static func contactLighting(_ samples: [UInt8?], night: Float) -> Float? {
        guard samples.count == 4, night.isFinite else { return nil }
        let blend = max(0,min(1,night))
        var total: Float = 0
        for sample in samples {
            guard let byte = sample else { return nil }
            total += (Float(byte & 15)*(1-blend) + Float(byte >> 4)*blend)/30
        }
        return total/4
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
