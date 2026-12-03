// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import AVFoundation
import CryptoKit

/// Owner opt-in. Use a fresh private folder and run reopen in a second process.
@main
struct OriginalRadioCheck {
    enum Failure: Error { case invalid(String) }
    static func check(_ ok: Bool, _ name: String) throws {
        if !ok { throw Failure.invalid(name) }
    }
    static func wait<T>(_ start: (@escaping (Result<T,Error>) -> Void) -> Void) throws -> T {
        var value: Result<T,Error>?
        start { value = $0 }
        let end = Date().addingTimeInterval(1200)
        while value == nil, Date() < end { RunLoop.current.run(until: Date().addingTimeInterval(0.02)) }
        guard let value else { throw Failure.invalid("worker timed out") }
        return try value.get()
    }
    static func run() throws {
        let args = CommandLine.arguments
        guard args.count == 4 else { throw Failure.invalid("install|reopen ISO private-test-root") }
        let root = URL(fileURLWithPath: args[3], isDirectory:true)
        let iso = URL(fileURLWithPath:args[2])
        let store = NativeRawResourceStore(root:root.appendingPathComponent("resources"), extractor:.originalRadio)
        if args[1] == "install" {
            try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
            try check(store.snapshot.sourceID == nil,"fresh radio-only store")
            let snapshot: NativeRawResourceStore.Snapshot = try wait { done in
                _ = store.extractISO(iso,progress:{ _ in },completion:done)
            }
            try check(snapshot.verified && snapshot.files == 13,"two original config files and eleven public stations")
            let descriptor: NativeRawResourceStore.ReceiptDescriptor = try wait { _ = store.readReceiptDescriptor(completion:$0) }
            try check(descriptor.selectionIdentity == NativeRawResourceStore.Extractor.originalRadio.identity,"selection identity")
            try check(descriptor.resourcesByCasefoldedPath.keys.allSatisfy { $0.hasPrefix("audio/") },"audio-only extraction")
            try Data(descriptor.generationID.utf8).write(to:root.appendingPathComponent("expected-generation"),options:.atomic)
            print("Installed \(snapshot.files) verified files, \(snapshot.bytes) bytes.")
            // Cancel the next operation while hashing the source. The already active generation must survive.
            do {
                let _: NativeRawResourceStore.Snapshot = try wait { done in
                    let operation = store.extractISO(iso,progress:{ _ in },completion:done)
                    operation.cancel()
                }
                throw Failure.invalid("cancelled install completed")
            } catch NativeRawResourceStore.Failure.cancelled {}
            return
        }
        try check(args[1] == "reopen","unknown mode")
        let expected = try String(contentsOf: root.appendingPathComponent("expected-generation"),encoding:.utf8)
        let descriptor: NativeRawResourceStore.ReceiptDescriptor = try wait { _ = store.readReceiptDescriptor(completion:$0) }
        try check(descriptor.generationID == expected,"fresh process reopened exact pre-cancellation generation")
        let provider = NativeLocalRadioProvider(storeFactory:{store})
        defer { provider.cancel() }
        let available: NativeLocalRadioProvider.Availability = try wait { provider.loadCatalogue(completion:$0) }
        guard case .available(let stations) = available else { throw Failure.invalid("missing catalogue") }
        try check(stations == Set(1...11),"station map")
        var totalRecordings = 0, totalFrames = 0, checkedSamples = 0
        for station in stations.sorted() {
            let timeline: NativeOriginalRadioTimeline = try wait { provider.originalTimeline(station:station,completion:$0) }
            totalRecordings += timeline.pieces.count
            totalFrames += timeline.samples
            try check(timeline.at(station:station,milliseconds:0)?.piece == timeline.pieces.first,"clock start")
            let last = timeline.at(station:station,milliseconds:Double(timeline.samples-1)/32)!
            try check(last.piece == timeline.pieces.last && timeline.after(last)?.piece == timeline.pieces.first,"sample-accurate station wrap")
            guard let longest = timeline.pieces.max(by:{$0.plays<$1.plays}) else { throw Failure.invalid("empty timeline") }
            let window: NativeRadioPCMWindow = try wait { provider.read(id:longest.id,offset:longest.plays/2,frames:2048,completion:$0) }
            try check(window.decodedFrames == 2048 && window.rate == 32_000 && window.samples.count == 4096 &&
                      window.samples.allSatisfy(\.isFinite) && window.samples.contains(where:{abs($0)>0.0001}),"station did not decode audible PCM")
            let pcm = try NativeRadioPlayback.buffer(window:window,format:AVAudioFormat(standardFormatWithSampleRate:32_000,channels:2)!)
            try check(pcm.frameLength == 2048 && pcm.format.channelCount == 2,"production native audio buffer")
            let tail: NativeRadioPCMWindow = try wait { provider.read(id:longest.id,offset:longest.plays-1,frames:3,completion:$0) }
            try check(tail.decodedFrames == 1 && tail.samples.count == 2,"indexed granule equals full codec EOF")
            checkedSamples += window.samples.count
            print("Station \(station): \(timeline.pieces.count) recordings; exact EOF and playable stereo checked.")
            fflush(stdout)
        }
        print("PASS Original ISO reopen without source or origin: \(stations.count) stations, \(totalRecordings) recordings, \(totalFrames) frames, \(checkedSamples) finite audio samples.")
    }
    static func main() {
        do { try run() } catch { fputs("FAIL \(error)\n",stderr); exit(1) }
    }
}
