// SPDX-License-Identifier: AGPL-3.0-only
import AVFoundation
import Foundation
import CryptoKit

@main struct OriginalVehicleSFXCheck {
    struct Failure:Error { let detail:String; init(_ text:String){detail=text} }
    static func require(_ ok:Bool,_ detail:String)throws { if !ok {throw Failure(detail)} }
    // Browser fixtures can also contain ancillary RIFF metadata. Compare the
    // original PCM format and sample bytes, and authenticate the complete fixture separately.
    static func chunk(_ tag: String, in wav: Data) throws -> Data {
        func word(_ at: Int) -> UInt32 {
            wav.withUnsafeBytes { UInt32(littleEndian: $0.loadUnaligned(fromByteOffset: at, as: UInt32.self)) }
        }
        guard wav.count >= 12, wav.prefix(4) == Data("RIFF".utf8), wav[8..<12] == Data("WAVE".utf8),
              Int(word(4)) == wav.count - 8 else { throw Failure("invalid RIFF header") }
        var offset = 12
        while offset + 8 <= wav.count {
            let size = Int(word(offset + 4)), start = offset + 8
            guard size <= wav.count - start else { throw Failure("truncated RIFF chunk") }
            if wav[offset..<offset+4] == Data(tag.utf8) { return wav.subdata(in: start..<start+size) }
            offset = start + size + (size % 2)
        }
        throw Failure("missing WAV chunk " + tag)
    }
    static func main() throws {
        let args=CommandLine.arguments
        guard args.count==4 else {throw Failure("audio source directory, independent WAV directory and browser audio manifest are required")}
        let audio=URL(fileURLWithPath:args[1]),waves=URL(fileURLWithPath:args[2])
        let manifest=try JSONSerialization.jsonObject(with:Data(contentsOf:URL(fileURLWithPath:args[3]))) as! [String:Any]
        let reference=manifest["samples"] as! [String:[String:Any]],road=manifest["road"] as! [String:[NSNumber]]
        let bytes=try NativeOriginalVehicleSFX.prepare(packNames:Data(contentsOf:audio.appendingPathComponent("CONFIG/PakFiles.dat")),
            bankLookup:Data(contentsOf:audio.appendingPathComponent("CONFIG/BankLkup.dat")),general:audio.appendingPathComponent("SFX/GENRL"))
        let library=try NativeOriginalVehicleSFX.decode(bytes)
        try require(bytes.starts(with: Data("VSF8".utf8)) && library.samples.count == 146 && NativeOriginalVehicleSFX.voices.count == 10,
                    "original road, boat and aircraft profiles and installed firearm/melee effects")
        let aircraft = manifest["aircraft"] as! [String: [Any]], boats = manifest["boats"] as! [String: NSNumber]
        for (id, bank) in NativeOriginalVehicleSFX.propellerBanks {
            let row = aircraft[String(id)]
            try require(row?.first as? String == "prop" && (row?.last as? NSNumber)?.intValue == bank, "propeller routing \(id)")
        }
        for (id, bank) in NativeOriginalVehicleSFX.boatBanks {
            try require(boats[String(id)]?.intValue == bank, "boat routing \(id)")
        }
        let actualAircraft = Set(NativeOriginalVehicleSFX.propellerBanks.keys)
            .union(NativeOriginalVehicleSFX.helicopterBanks.keys).union(NativeOriginalVehicleSFX.jets)
        try require(actualAircraft == Set(aircraft.keys.compactMap(Int.init)) &&
                    Set(NativeOriginalVehicleSFX.boatBanks.keys) == Set(boats.keys.compactMap(Int.init)), "full aircraft and boat routing")
        for (model, bank) in NativeOriginalVehicleSFX.helicopterBanks {
            let row = aircraft[String(model)]
            try require(row?.first as? String == "heli" && row?.last as? Int == bank, "helicopter routing")
        }
        for model in NativeOriginalVehicleSFX.jets { try require(aircraft[String(model)] as? [String] == ["jet"], "jet routing") }
        let specials = manifest["special"] as! [String: [Any]]
        try require(Set(NativeOriginalVehicleSFX.specialVoices.keys) == Set(specials.keys.compactMap(Int.init)), "special fleet coverage")
        for (model, voice) in NativeOriginalVehicleSFX.specialVoices {
            let row = specials[String(model)]!
            try require(row[0] as? String == voice.kind && row[1] as? Int == voice.bank &&
                        row[2] as? Int == voice.horn && row[3] as? Double == voice.hornPitch, "special engine routing")
        }
        let shotRoutes = manifest["weapons"] as! [String: [NSNumber]]
        let reloadRoutes = manifest["reloads"] as! [String: [NSNumber]]
        try require(shotRoutes.count == NativeOriginalEffectRoutes.weapons.count &&
                    reloadRoutes.count == NativeOriginalEffectRoutes.reloads.count,
                    "original shot and reload routing counts")
        for (id, route) in NativeOriginalEffectRoutes.weapons {
            try require(route == shotRoutes[String(id)]?.map(\.doubleValue),
                        "shot routing " + String(id))
        }
        for (id, route) in NativeOriginalEffectRoutes.reloads {
            try require(route == reloadRoutes[String(id)]?.map(\.intValue), "reload routing " + String(id))
        }
        let previous = try NativeOriginalVehicleSFX.preparePack(packNames: Data(contentsOf: audio.appendingPathComponent("CONFIG/PakFiles.dat")),
            bankLookup: Data(contentsOf: audio.appendingPathComponent("CONFIG/BankLkup.dat")), url: audio.appendingPathComponent("SFX/GENRL"),
            pack: "GENRL", signature: "VSF1", selected: [25:[0,1],26:[0,1,2],37:[0,1],38:[0,1,2],74:[4,5,8],86:[0,1],87:[0,1,2]])
        let legacy = try NativeOriginalVehicleSFX.decode(previous)
        try require(legacy.samples.count == 18 && legacy.samples.allSatisfy { library.samples[$0.key]?.wav == $0.value.wav },
                    "previous three-car sound receipt changed or needs reinstallation")

        let upgraded = try NativeOriginalVehicleSFX.verifiedUpgrade(bytes, for: legacy)
        try require(upgraded.receiptDigest == library.receiptDigest, "older sounds upgrade to the verified current pack")
        var wrongDisc = legacy
        wrongDisc.sourceTables = Data(repeating: 0, count: legacy.sourceTables.count)
        do { _ = try NativeOriginalVehicleSFX.verifiedUpgrade(bytes, for: wrongDisc); throw Failure("unrelated disc accepted") }
        catch is NativeOriginalVehicleSFX.Failure {}
        var changedSamples = legacy.samples
        guard let sampleKey = changedSamples.keys.sorted().first else { throw Failure("missing legacy samples") }
        changedSamples[sampleKey] = .init(wav: Data(), frames: 0, rate: 1, loop: 0)
        let changed = NativeOriginalVehicleSFX.Library(samples: changedSamples, receiptDigest: legacy.receiptDigest,
                                                       sourceTables: legacy.sourceTables, format: legacy.format)
        do { _ = try NativeOriginalVehicleSFX.verifiedUpgrade(bytes, for: changed); throw Failure("changed sample accepted") }
        catch is NativeOriginalVehicleSFX.Failure {}

        do { _ = try NativeOriginalVehicleSFX.decode(Data(bytes.dropLast())); throw Failure("truncated payload passed") }
        catch is NativeOriginalVehicleSFX.Failure {}
        let format=AVAudioFormat(standardFormatWithSampleRate:48000,channels:2)!
        func mixer() throws -> NativeVehicleLoopAudio {
            let engine=AVAudioEngine()
            try engine.enableManualRenderingMode(.offline,format:format,maximumFrameCount:4096)
            return NativeVehicleLoopAudio(engine:engine)
        }
        let installed=try mixer(),golden=try mixer()
        for (name,sample) in library.samples {
            let original=try Data(contentsOf:waves.appendingPathComponent("b"+name+".wav"))
            guard let row=reference[name] else {throw Failure(name)}
            let hash = SHA256.hash(data: original).map { String(format:"%02x",$0) }.joined()
            let formatMatches = try chunk("fmt ", in: sample.wav) == chunk("fmt ", in: original)
            let pcmMatches = try chunk("data", in: sample.wav) == chunk("data", in: original)
            try require(hash == row["sha256"] as? String && formatMatches && pcmMatches && sample.frames==row["frames"] as? Int && sample.rate==row["rate"] as? Int && sample.loop==row["loop"] as? Int,"original PCM/header/loop mismatch "+name)
            try require(installed.register(sample.wav,name:name,loopStart:sample.loop) &&
                        golden.register(original,name:name,loopStart:row["loop"] as! Int),"ordinary sound mixer admission")
        }
        var l=[Float](repeating:0,count:960),r=l,gl=l,gr=l
        var flight = NativeVehicleAudioDynamics.AircraftInput()
        flight.rotor = 1
        flight.throttle = 1
        for (model, voice) in NativeOriginalVehicleSFX.specialVoices {
            var drive = NativeVehicleAudioDynamics.SpecialInput()
            drive.share = 0.6; drive.accel = 1; drive.rotor = 0.25
            let layers = NativeVehicleAudioDynamics.Special().update(delta:0.02,kind:voice.kind,bank:voice.bank,input:drive)
            try require(!layers.isEmpty, "missing loop for special model "+String(model))
            for layer in layers {
                try require(installed.play(layer,id:"special",forceLoop:true), "installed special loop")
                l = [Float](repeating:0,count:960);r = l
                installed.render(frames:960,left:&l,right:&r)
                try require(l.allSatisfy(\.isFinite) && l.contains {abs($0)>0.001}, "silent special loop")
                installed.stopAll(immediate:true)
            }
        }
        let propeller = NativeVehicleAudioDynamics.aircraft(kind: "prop", bank: 120, input: flight, previousPitch: -1,
                                                            delta: 0.02, remote: true).layers
        for model in actualAircraft.sorted() {
            let route=aircraft[String(model)]!, kind=route[0] as! String
            let bank=route.count>1 ? route[1] as! Int : 0
            let layers=NativeVehicleAudioDynamics.aircraft(kind:kind,bank:bank,input:flight,previousPitch:-1,delta:0.02,remote:true).layers
            try require(!layers.isEmpty && layers.allSatisfy { library.samples[$0.sound] != nil }, "missing aircraft layer "+String(model))
            for layer in layers { try require(installed.play(layer,id:layer.name,forceLoop:true), "aircraft loop admission") }
            installed.render(frames:960,left:&l,right:&r)
            try require(l.allSatisfy(\.isFinite) && l.contains {abs($0)>0.001}, "silent aircraft mix "+String(model))
            installed.stopAll(immediate:true)
        }
        let boat = NativeVehicleAudioDynamics.Boat()
        let water = boat.update(delta: 0.02, throttle: 1, afloat: true, up: 1, distance: 0, speed: 22, bank: 21)
        let slam = boat.slam(magnitude: 800, time: 1, distance: 0)
        try require(propeller.map(\.sound) == ["120_0", "120_1", "138_17", "138_16"] &&
                    water.map(\.sound) == ["21_0", "39_3"] && slam?.sound == "39_66", "boat and aircraft layers")
        for layer in propeller.filter({ $0.gain > 0 }) + water + [slam].compactMap({ $0 }) {
            try require(installed.play(layer, id: layer.name, forceLoop: layer.name != "slam"), "local mixer layer " + layer.sound)
            installed.render(frames: 960, left: &l, right: &r)
            try require(l.contains { abs($0) > 0.001 } && l.allSatisfy(\.isFinite), "silent layer " + layer.sound)
            installed.stopAll(immediate: true)
        }
        try require(NativeOriginalVehicleSFX.sirens == manifest["sirens"] as? [String: String],
                    "original police siren routing")
        for (name, sample) in NativeOriginalVehicleSFX.sirens {
            try require(installed.play(.init(name:name,sound:sample,rate:1,gain:0.9),id:name,forceLoop:true),
                        "installed police siren " + name)
            installed.render(frames:960,left:&l,right:&r)
            try require(l.contains { abs($0) > 0.001 }, "silent police siren " + name)
            installed.stopAll(immediate:true)
        }
        let streamRoutes=manifest["streams"] as! [String: [String: Any]]
        try require(streamRoutes.count == NativeOriginalEffectRoutes.streams.count, "original loop routing count")
        for (name, route) in NativeOriginalEffectRoutes.streams {
            let archived = streamRoutes[name]
            try require(route.sample == archived?["sample"] as? String &&
                        route.rate == (archived?["rate"] as? NSNumber)?.floatValue &&
                        route.gain == (archived?["gain"] as? NSNumber)?.floatValue, "loop routing " + name)
            try require(installed.play(.init(name:name,sound:route.sample,rate:Double(route.rate),gain:Double(route.gain)),
                                       id:name,forceLoop:true),"installed loop admission " + name)
            installed.render(frames:960,left:&l,right:&r)
            try require(l.contains { abs($0) > 0.001 } && l.allSatisfy(\.isFinite), "silent loop " + name)
            installed.stopAll(immediate:true)
        }
        for (id,route) in NativeOriginalVehicleSFX.voices.sorted(by:{$0.key<$1.key}) {
            let binding=road[String(id)]!
            let actualBanks: [Int] = [route.runUp,route.idle,route.horn]
            try require(actualBanks==[binding[0].intValue,binding[1].intValue,binding[4].intValue] &&
                        route.hornPitch==binding[5].doubleValue,"source vehicle binding "+String(id))
            let planner=NativeVehicleAudioDynamics.RoadEngine(),runUp=library.samples["\(route.runUp)_0"]!
            var energy:Float=0,worst:Float=0,states=Set<Int>(),heardHorn=false
            for tick in 0..<220 {
                var input=NativeVehicleAudioDynamics.RoadInput();input.id=id
                input.accel=tick<25 || tick>190 ? 0:1
                input.speed=tick<25 ? 0:Double(min(tick-25,120))*0.28
                input.gear=min(5,1+Int(input.speed/8))
                let state=planner.update(delta:0.02,input:input,runUpDuration:Double(runUp.frames)/Double(runUp.rate),loopStart:Double(max(0,runUp.loop))/Double(runUp.rate))
                states.insert(state.state)
                let plan=NativeVehicleAudioDynamics.roadPlan(state,runUpBank:route.runUp,idleBank:route.idle)
                for mix in [installed,golden] {
                    mix.apply(plan)
                    if (65..<85).contains(tick) {
                        try require(mix.play(.init(name:"horn",sound:"74_\(route.horn)",rate:route.hornPitch,gain:0.8),id:"held:horn",forceLoop:true),"horn admission")
                        heardHorn=true
                    } else {mix.stop("held:horn")}
                }
                installed.render(frames:960,left:&l,right:&r);golden.render(frames:960,left:&gl,right:&gr)
                for i in l.indices {
                    try require(l[i].isFinite && r[i].isFinite,"non-finite engine sample")
                    worst=max(worst,abs(l[i]-gl[i]),abs(r[i]-gr[i]))
                }
                // Distinct UUID-keyed voices may be summed in a different
                // order; the source samples and their clocks are identical.
                try require(worst<0.000002,"mixed output divergence at tick \(tick): \(worst)")
                energy=max(energy,l.map(abs).max() ?? 0)
            }
            try require(energy>0.01 && states.count>=2 && heardHorn,"silent engine or missing transition")
            installed.stopAll(immediate:true);golden.stopAll(immediate:true)
            print("Vehicle \(id): 220 physical audio frames, \(states.count) engine states, original held horn; largest mixed sample error \(worst).")
        }
        print("PASS \(library.samples.count) verified original WAVs, \(bytes.count) installed bytes; all mixer samples matched.")
    }
}
