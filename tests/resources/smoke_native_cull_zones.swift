// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import simd

private struct RendererWeatherProbe {
    struct Section {
        struct Region { var cullZones: [NativeWorldPlacement.CullZone]? }
        var region: Region
        init(cullZones: [NativeWorldPlacement.CullZone]?) { region = .init(cullZones: cullZones) }
        // ACTUAL_INSTALLED_CULL_ACCESSOR
    }
    var driving = false, isPassenger = false
    var nativeVehicleTransform: simd_float4x4?
    var camera = SIMD3<Float>.zero
    var installedSection: Section?
    func sheltered(eye: SIMD3<Float>) -> Bool {
        // ACTUAL_WEATHER_ROOT
        return noRain
    }
    func showsFrame(indoors: Bool, noRain: Bool) -> Bool {
        let weatherFrame: Int? = 1
        var weatherSnapshot: Int?
        // ACTUAL_WEATHER_FRAME
        return weatherSnapshot != nil
    }
}

@main struct CullZonesSmoke {
    static func main() throws {
        var checks = 0
        func check(_ value: Bool, _ reason: String) throws {
            checks += 1
            if !value { throw NativeISOExtraction.Failure.invalid(reason) }
        }
        func parse(_ rows: String) throws -> [NativeWorldPlacement.CullZone] {
            try NativeWorldPlacement.readCullZones(Data("cull\n\(rows)\nend\n".utf8), path: "authored.ipl")
        }
        func rejects(_ row: String) throws {
            do {
                _ = try parse(row)
            } catch { checks += 1; return }
            try check(false, "Malformed CULL record admitted")
        }
        let row = "10,20,5,4,0,-2,0,6,12,8,0"
        let zone = try parse(row)[0]
        try check(zone.corner == SIMD2(6,14) && zone.first == SIMD2(8,0) && zone.second == SIMD2(0,12), "Original horizontal quantization")
        for point: SIMD3<Float> in [SIMD3(10,20,0), SIMD3(6,14,0), SIMD3(14,26,0)] {
            try check(zone.contains(point), "Inclusive horizontal boundary")
        }
        for point: SIMD3<Float> in [SIMD3(10,20,-2), SIMD3(10,20,12), SIMD3(5.99,20,0), SIMD3(10,26.01,0), SIMD3(.nan,20,0), SIMD3(10,20,.infinity)] {
            try check(!zone.contains(point), "Vertical, horizontal or finite boundary rejected")
        }
        let rotated = try parse("10.75,-20.25,99,3,4,-2.9,-4,3,12.8,136,0")[0]
        try check(rotated.corner == SIMD2(11,-27) && rotated.bottom == -2 && rotated.top == 12 && rotated.flags == 8, "Truncation toward zero and separate tunnel attributes")
        try check(rotated.contains(SIMD3(10,-20,0)) && !rotated.contains(SIMD3(30,-20,0)), "Rotated original area")
        try check(try parse(row.replacingOccurrences(of: ",8,0", with: ",8,4294967295")) == [zone], "Unsigned original trailing word")
        try check(try parse(row.replacingOccurrences(of: ",8,0", with: ",8,-1")) == [zone], "Signed original trailing word")
        try rejects(row.replacingOccurrences(of: ",8,0", with: ",8,4294967296"))
        try check(try parse("10,20,5,4,0,-2,0,6,12,8,0,0,1,0").isEmpty, "Mirror namespace is not a rain attribute")
        try check(try parse("0,0,0,0,0,0,0,0,0,0,0\n10,20,5,4,0,-2,0,6,12,2176,0").isEmpty, "Empty and tunnel-only attributes omitted")
        for bad in ["10,20,5,4,0,-2,0,6,12,8", row + ",0", row.replacingOccurrences(of: ",8,0", with: ",-1,0"), row.replacingOccurrences(of: ",8,0", with: ",65536,0"), row.replacingOccurrences(of: "10,20", with: "nan,20"), row.replacingOccurrences(of: ",4,0", with: ",inf,0"), row.replacingOccurrences(of: ",-2,", with: ",12,"), row.replacingOccurrences(of: ",4,0", with: ",0,0"), row.replacingOccurrences(of: "10,20", with: "999999,20"), "10,20,5,4,0,1.1,0,6,1.9,8,0"] {
            try rejects(bad)
        }
        try rejects(Array(repeating: row, count: 1301).joined(separator: "\n"))
        let restored = try JSONDecoder().decode(NativeWorldPlacement.CullZone.self, from: JSONEncoder().encode(rotated))
        try check(restored == rotated && restored.contains(SIMD3(10,-20,0)), "Persistent original zone round trip")
        let invalid = NativeWorldPlacement.CullZone(corner: .zero, first: SIMD2(2,0), second: SIMD2(0,2), bottom: 0, top: 2, flags: 0x880)
        try check(!invalid.isValid && !invalid.contains(SIMD3(1,1,1)), "Decoded non-attribute flags are never active")
        var renderer = RendererWeatherProbe(camera: SIMD3(10,20,-2.5), installedSection: .init(cullZones: [zone]))
        let far = SIMD3<Float>(100,100,100)
        try check(renderer.sheltered(eye: far), "Pedestrian root is distinct from motor feet")
        renderer.camera = far
        try check(renderer.sheltered(eye: SIMD3(10,20,0)), "Camera shelter independently suppresses rain")
        try check(!renderer.sheltered(eye: far), "Leaving both zones restores exposed weather")
        var car = matrix_identity_float4x4
        car.columns.3 = SIMD4(10,20,0,1)
        renderer.nativeVehicleTransform = car
        for passenger in [false,true] {
            renderer.driving = !passenger; renderer.isPassenger = passenger
            try check(renderer.sheltered(eye: far), "Driver/passenger uses occupied model origin")
        }
        renderer.nativeVehicleTransform?.columns.3 = SIMD4(far,1)
        renderer.camera = SIMD3(10,20,0)
        try check(!renderer.sheltered(eye: far), "Occupied root cannot borrow stale foot shelter")
        renderer.installedSection = nil
        try check(!renderer.sheltered(eye: far), "Unavailable original table does not invent zones")
        for indoors in [false,true] { for sheltered in [false,true] {
            try check(renderer.showsFrame(indoors: indoors, noRain: sheltered) == (!indoors && !sheltered), "Literal rendered weather visibility")
        }}
        let audio = NativeWeatherAudio()
        var events: [NativeWeatherAudio.Event] = []
        audio.onEvents = { events += $0 }
        for frame in 0..<160 {
            audio.step(milliseconds: Double(frame)*1000/30, outdoors: true, altitude: 200, rain: 0.9, wind: 0.8, sand: 0, random: { 0.5 })
        }
        try check(events.contains { $0.kind == "hold" && $0.id.hasPrefix("weather:rain") && $0.gain > 0 }, "Exposed rain audio is active")
        try check(events.contains { $0.kind == "hold" && $0.id.hasPrefix("weather:wind") && $0.gain > 0 }, "Exterior wind audio is active")
        events.removeAll()
        for frame in 160..<410 {
            audio.step(milliseconds: Double(frame)*1000/30, outdoors: true, rainSheltered: true, altitude: 200, rain: 0.9, wind: 0.8, sand: 0, random: { 0.5 })
        }
        try check(events.contains { $0.kind == "drop" && $0.id.hasPrefix("weather:rain") }, "Sheltered rain fades out")
        try check(!events.contains { $0.kind == "drop" && $0.id.hasPrefix("weather:wind") }, "Rain shelter does not turn an exterior into a wind-free interior")
        var originalCount = 0, originalNoRain = 0
        let arguments = Array(CommandLine.arguments.dropFirst())
        let originalFiles = arguments.first == "--iso" ? [] : arguments
        for name in originalFiles {
            let zones = try NativeWorldPlacement.readCullZones(Data(contentsOf: URL(fileURLWithPath: name)), path: "owner-supplied.ipl")
            try check(zones.allSatisfy(\.isValid), "Original zone validity")
            originalCount += zones.count
            originalNoRain += zones.filter { $0.flags & 8 != 0 }.count
        }
        if arguments.first == "--iso" {
            try check(arguments.count == 3, "ISO test arguments")
            let zones = try NativeWorldPlacement.importCullZones(from: URL(fileURLWithPath: arguments[1]),
                stagingParent: URL(fileURLWithPath: arguments[2], isDirectory: true), cancellation: .init())
            try check(zones?.allSatisfy(\.isValid) == true, "Actual ISO zone import")
            originalCount = zones?.count ?? 0
            originalNoRain = zones?.filter { $0.flags & 8 != 0 }.count ?? 0
        }
        if !arguments.isEmpty {
            try check(originalCount == 1180 && originalNoRain == 1110, "Owned PC 1.0 attribute catalogue coverage")
        }
        print("PASS CULL parser: \(checks) checks; \(originalCount) original attributes, \(originalNoRain) original no-rain zones. Source/format verification; no retail-runtime or rendered-weather claim.")
    }
}
