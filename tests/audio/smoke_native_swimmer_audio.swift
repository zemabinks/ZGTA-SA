// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

@main enum SwimmerAudioCheck {
    typealias Swimmer = NativeContactAudio.Swimmer
    static let origin = SIMD3<Double>(12, -3, 5)

    static func swimmer(_ id: String, _ state: Int) -> Swimmer {
        Swimmer(id: id, state: state, origin: origin)
    }

    static func main() throws {
        for hz in [10, 25, 30, 50, 60, 120] {
            var mixer = NativeContactAudio.SwimMixer()
            let dt = 1.0 / Double(hz)
            var gain = 0.0
            for i in 0..<hz {
                let events = mixer.update([swimmer("A", i < hz / 2 ? 2 : 3), swimmer("B", 1)], delta: dt)
                precondition(events.count == 1)
                let voice = events[0]
                precondition(voice.id == "swimmer:A" && voice.sample == "39_3" && voice.kind == "hold")
                precondition(voice.position == origin && voice.rate == 0.75 && voice.gain >= gain)
                gain = voice.gain
            }
            precondition(abs(gain - 0.9 * pow(10.0, -17.0/20)) < 1e-8)
            var droppedAt: Double?
            for frame in 1...hz {
                let events = mixer.update([swimmer("A", 1)], delta: dt)
                if events.contains(where: { $0.kind == "drop" }) {
                    precondition(droppedAt == nil)
                    droppedAt = Double(frame) * dt
                }
            }
            precondition(abs((droppedAt ?? 0) - (0.1 + 20.0/30)) <= dt + 1e-8)
        }
        var mixer = NativeContactAudio.SwimMixer()
        func sample(_ inputs: [Swimmer]) -> [NativeContactAudio.Event] {
            mixer.update(inputs, delta: 1.0 / 30, random: { 0.5 })
        }
        let a = swimmer("A", 2), b = swimmer("B", 3)
        _ = sample([a, b])
        let first = sample([swimmer("A", 4), b])
        let dive = first.first { $0.kind == "once" }!
        precondition(dive.sample == "128_1" && dive.start == 0 && dive.rate == 1 && dive.position == origin)
        precondition(sample([swimmer("A", 4), b]).allSatisfy { $0.kind != "once" })
        for slot in [2, 3, 4, 0, 1] {
            _ = sample([a, b])
            precondition(sample([swimmer("A", 4), b]).first { $0.kind == "once" }?.sample == "128_\(slot)")
        }
        let otherDive = sample([a, swimmer("B", 4)])
        precondition(otherDive.first { $0.kind == "once" }?.sample == "128_1")
        precondition(sample([]).filter { $0.kind == "drop" }.count == 2)
        precondition(sample([swimmer("B", 4)]).isEmpty)
        print("PASS swimmer audio envelopes, per-player dive sequence, duplicate updates and stream retirement")

        guard CommandLine.arguments.count == 3 else { return }
        let game = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let fleet = try NativeOriginalVehicleSFX.decode(Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[2])))
        func data(_ path: String) throws -> Data { try Data(contentsOf: game.appendingPathComponent(path)) }
        let packed = try NativeOriginalFootSFX.prepare(packNames: data("audio/CONFIG/PakFiles.dat"),
            bankLookup: data("audio/CONFIG/BankLkup.dat"), feet: game.appendingPathComponent("audio/SFX/FEET"),
            general: game.appendingPathComponent("audio/SFX/GENRL"), surfaceAudio: data("data/surfaud.dat"),
            surfaceInfo: data("data/surfinfo.dat"))
        let foot = try NativeOriginalFootSFX.decode(packed)
        for id in ["39_3"] + (0...4).map({ "128_\($0)" }) {
            guard let sound = fleet.samples[id] ?? foot.samples[id] else { preconditionFailure("Missing installed sample " + id) }
            let audio = NativeVehicleLoopAudio()
            precondition(audio.register(sound.wav, name: id, loopStart: sound.loop))
            let layer = NativeVehicleAudioDynamics.Layer(name: "sound", sound: id, rate: id == "39_3" ? 0.75 : 1, gain: 0.5)
            precondition(audio.play(layer, id: "swimmer", immediateGain: true))
            var left = [Float](repeating: 0, count: 4096), right = left
            audio.render(frames: left.count, left: &left, right: &right)
            precondition(left.allSatisfy(\.isFinite) && left.contains { abs($0) > 0.00001 })
            precondition(right.allSatisfy(\.isFinite) && right.contains { abs($0) > 0.00001 })
            print("PASS original", id, sound.frames, "frames at", sound.rate, "Hz, peak", left.map(abs).max()!)
        }
    }
}
