// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import CryptoKit

@main struct OriginalAudioRoutingCheck {
    static var checks = 0
    static func check(_ condition: @autoclosure () -> Bool, _ message: String) {
        checks += 1
        precondition(condition(), message)
    }
    static func hash(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }
    static func write<T: FixedWidthInteger>(_ value: T, _ at: Int, _ data: inout Data) {
        var value = value.littleEndian
        withUnsafeBytes(of: &value) { data.replaceSubrange(at..<at+$0.count, with: $0) }
    }
    static func reject(_ message: String, _ body: () throws -> Void) {
        do { try body(); preconditionFailure(message) }
        catch is NativeOriginalVehicleSFX.Failure { checks += 1 }
        catch { preconditionFailure("Unexpected failure: \(error)") }
    }
    static func main() throws {
        typealias Routing = NativeOriginalVehicleSFX.PCRouting
        check(Routing.isOriginalExecutablePath("GTA SA EXECUTABLE/gta_sa.exe"), "Actual original cabinet group path is supported")
        for path in ["HOODLUM/GTA_SA.EXE", "data/gta_sa.exe", "GTA SA EXECUTABLE/../gta_sa.exe", "/gta_sa.exe"] {
            check(!Routing.isOriginalExecutablePath(path), "Executable substitution path admitted")
        }
        // Independently authored PE with a repeated neutral data record.
        var image = Data(repeating: 0, count: 0x3000)
        write(UInt16(0x5A4D), 0, &image); write(UInt32(0x80), 0x3C, &image)
        write(UInt32(0x4550), 0x80, &image); write(UInt16(0x14C), 0x84, &image)
        write(UInt16(1), 0x86, &image); write(UInt16(0xE0), 0x94, &image)
        write(UInt16(0x10B), 0x98, &image); write(UInt32(0x400000), 0xB4, &image)
        image.replaceSubrange(0x178..<0x17E, with: Data(".rdata".utf8))
        write(UInt32(0x1000), 0x184, &image); write(UInt32(0x2000), 0x188, &image)
        write(UInt32(0x200), 0x18C, &image)
        for i in 0..<Routing.modelCount {
            let at = 0x200 + i * Routing.recordBytes
            write(Int16(3), at+2, &image); write(Int16(2), at+4, &image)
            write(Float(1).bitPattern, at+12, &image); write(Int8(1), at+16, &image)
            write(Float(1).bitPattern, at+20, &image); write(Int8(1), at+26, &image)
        }
        image[0x200 + (468-400)*Routing.recordBytes] = 1
        image[0x200 + (611-400)*Routing.recordBytes] = 9
        image[0x200 + (537-400)*Routing.recordBytes] = 8
        func layout(_ bytes: Data, table: Data? = nil) -> Routing.Layout {
            Routing.Layout(executableSHA256: hash(bytes), tableSHA256: hash(table ?? bytes.subdata(in: 0x200..<0x200+Routing.recordBytes*Routing.modelCount)), tableAddress: 0x401000)
        }
        let parsed = try Routing.read(executable: image, layout: layout(image))
        check(parsed.records.count == 212 && parsed.records[611]?.playerBank == 3, "Authored complete table mapping")
        check(parsed.records[400]?.dummyBank == 2 && parsed.records[400]?.hornPitch == 1, "Signed bank and float interpretation")
        check(parsed.roadVoices[468] != nil && parsed.roadVoices[611] == nil, "Motorcycle and special audio types were confused")
        check(parsed.trainVoices[537]?.brakes == 3 && parsed.trainVoices[537]?.engine == 2 && parsed.roadVoices[537] == nil,
              "Train table type or player/dummy bank assignment changed")
        reject("Unknown fixture admitted as an original executable") { _ = try Routing.read(executable: image) }
        for (at, value) in [(0x3C, UInt32.max), (0x184, UInt32(0x2000)), (0x188, UInt32(8)), (0x18C, UInt32.max)] {
            var damaged = image; write(value, at, &damaged)
            reject("Out-of-bounds PE field admitted") { _ = try Routing.read(executable: damaged, layout: layout(damaged)) }
        }
        var overlapping = image
        write(UInt16(2), 0x86, &overlapping)
        overlapping.replaceSubrange(0x1A0..<0x1C8, with: image.subdata(in: 0x178..<0x1A0))
        reject("Overlapping table sections admitted") { _ = try Routing.read(executable: overlapping, layout: layout(overlapping)) }
        for (offset, value) in [(8, Float.nan.bitPattern), (12, Float.infinity.bitPattern), (20, Float(-1).bitPattern), (32, Float(200).bitPattern)] {
            var damaged = image; write(value, 0x200+offset, &damaged)
            reject("Invalid numeric audio record admitted") { _ = try Routing.read(executable: damaged, layout: layout(damaged)) }
        }
        var wrongHash = layout(image)
        wrongHash = Routing.Layout(executableSHA256: wrongHash.executableSHA256, tableSHA256: String(repeating: "0", count: 64), tableAddress: wrongHash.tableAddress)
        reject("Changed original table accepted") { _ = try Routing.read(executable: image, layout: wrongHash) }
        for signature in ["VSFB", "VSFC", "VSFD"] { for size in [0, 3, 39, 7671] {
            reject("Truncated full fleet payload accepted") { _ = try NativeOriginalVehicleSFX.decode(Data(signature.utf8) + Data(repeating: 0, count: size)) }
        }
        }
        if CommandLine.arguments.count == 4 || CommandLine.arguments.count == 5 {
            let executable = URL(fileURLWithPath: CommandLine.arguments[1])
            let audio = URL(fileURLWithPath: CommandLine.arguments[2])
            let output = URL(fileURLWithPath: CommandLine.arguments[3])
            let bytes = try Data(contentsOf: executable)
            let routing = try Routing.read(executable: bytes)
            for (model, voice) in NativeOriginalVehicleSFX.voices {
                let record = routing.records[model]!
                check(record.playerBank == voice.runUp && record.dummyBank == voice.idle && record.horn == voice.horn && abs(Double(record.hornPitch) - voice.hornPitch) < 0.001,
                      "Original routing changed for an existing verified vehicle")
            }
            let names = try Data(contentsOf: audio.appendingPathComponent("CONFIG/PakFiles.dat"))
            let lookup = try Data(contentsOf: audio.appendingPathComponent("CONFIG/BankLkup.dat"))
            let general = audio.appendingPathComponent("SFX/GENRL")
            let payload = try NativeOriginalVehicleSFX.prepareFleet(packNames: names, bankLookup: lookup, general: general, executable: bytes)
            let library = try NativeOriginalVehicleSFX.decode(payload)
            let prior = try NativeOriginalVehicleSFX.decode(NativeOriginalVehicleSFX.prepare(packNames: names, bankLookup: lookup, general: general))
            check(library.routing?.records == routing.records && library.roadVoices.count > 140, "Full original road metadata survived native conversion")
            check(prior.samples.allSatisfy { library.samples[$0.key] == $0.value }, "Existing original PCM changed during fleet expansion")
            let installed = InstalledRouteWitness.profiles(library)
            check(installed.count == library.roadVoices.count, "Actual audio loader discarded original fleet voices")
            check(Set(NativeOriginalVehicleSFX.voices.keys).isSubset(of: Set(installed.keys.compactMap(Int.init))),
                  "Fleet expansion removed a previously supported vehicle's sound registration")
            check(routing.records[468]?.kind == 1 && installed["468"] != nil && installed["461"] != nil && installed["523"] != nil,
                  "Original motorcycle type did not reach the native sound loader")
            let trains = InstalledRouteWitness.trainProfiles(library)
            check(trains.count == routing.trainVoices.count && trains.count == 6, "Original train voices did not reach the installed loader")
            for (model, voice) in routing.trainVoices {
                check(trains[String(model)]?.map(\.intValue) == [voice.brakes, voice.engine], "Train brakes and engine/track banks were exchanged")
                check(voice.samples.allSatisfy { library.samples[$0] != nil }, "Installed train voice references missing PCM")
            }
            let incomplete = NativeOriginalVehicleSFX.Library(samples: library.samples.filter { $0.key != "131_2" && $0.key != "133_2" }, routing: routing)
            check(InstalledRouteWitness.trainProfiles(incomplete).isEmpty, "Incomplete train voices were published")
            let plan = NativeVehicleAudioDynamics.Special()
            var trainInput = NativeVehicleAudioDynamics.SpecialInput(); trainInput.speed = 15; trainInput.brake = 1
            for voice in routing.trainVoices.values {
                let powered = plan.train(delta: 1/60, brakeBank: voice.brakes, engineBank: voice.engine, input: trainInput)
                check(powered.allSatisfy { library.samples[$0.sound] != nil }, "Train mixer requested a sample outside its local installation")
                let carriage = plan.train(delta: 1/60, brakeBank: voice.brakes, engineBank: voice.engine, input: trainInput, frontCarriage: false)
                check(carriage.count == 1 && carriage[0].name == "track" && carriage[0].gain > 0, "A carriage emits its own engine or driver brake loop")
            }
            for (model, voice) in library.roadVoices {
                let profile = installed[String(model)]!
                check(profile.map(\.doubleValue) == [Double(voice.runUp),Double(voice.idle),voice.enginePitch,voice.gainDB,Double(voice.horn),voice.hornPitch],
                      "Actual loader replaced original bank, pitch, volume or horn metadata")
            }
            let upgraded = try NativeOriginalVehicleSFX.verifiedUpgrade(payload, for: prior)
            check(upgraded.receiptDigest == library.receiptDigest, "Installed audio cannot upgrade without replacing original PCM")
            if CommandLine.arguments.count == 5 {
                let older = try NativeOriginalVehicleSFX.decode(Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[4])))
                check(["VSFB", "VSFC"].contains(older.format), "Previous full-fleet compatibility fixture was not VSFB/VSFC")
                let oldProfiles = InstalledRouteWitness.profiles(older)
                check(oldProfiles["468"] != nil, "Compatible old fleet no longer registers its preserved Sanchez samples")
                let replaced = try NativeOriginalVehicleSFX.verifiedUpgrade(payload, for: older)
                check(replaced.samples.count > older.samples.count && older.samples.allSatisfy { replaced.samples[$0.key] == $0.value },
                      "Motorcycle upgrade replaced an existing original sample")
            }
            try payload.write(to: output, options: .withoutOverwriting)
            print("Original data verified: \(routing.records.count) records, \(library.roadVoices.count) road voices, \(library.samples.count) samples, \(payload.count) bytes; source \(hash(bytes))")
        }
        print("PASS \(checks) actual PC audio routing and bounds checks")
    }
}
