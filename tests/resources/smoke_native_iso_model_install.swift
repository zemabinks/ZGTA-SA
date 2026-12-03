// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

/// Invoke with a user-provided compatible PC installation ISO. All extracted and
/// converted data are confined to a fresh temporary store for this invocation.
#if !ZGTA_ISO_SUITE
@main
#endif
enum ISOModelInstallCheck {
    private enum Failure: Error { case check(String) }
    private static func require(_ condition: Bool, _ message: String) throws {
        if !condition { throw Failure.check(message) }
    }

    static func verifyStreamingBounds(_ bounds: NativeRenderWareModel.Bounds) throws {
        func changingHighX(_ x: Float) throws -> NativeRenderWareModel.Bounds {
            let document = ["low": [bounds.low.x, bounds.low.y, bounds.low.z], "high": [x, bounds.high.y, bounds.high.z]]
            return try JSONDecoder().decode(NativeRenderWareModel.Bounds.self, from: JSONEncoder().encode(document))
        }
        let adjacent = try changingHighX(bounds.high.x.nextUp)
        try require(bounds.matchesStreamingBounds(adjacent) && adjacent.matchesStreamingBounds(bounds),
                    "One representable visual-coordinate step failed to reopen")
        try require(!bounds.matchesStreamingBounds(try changingHighX(bounds.high.x + 0.002)),
                    "Accepted a changed visual bound larger than the maximum permitted roundoff")
        try require(!bounds.matchesStreamingBounds(try changingHighX(bounds.low.x - 1)),
                    "Accepted an inverted visual bounding box")
    }

    static func verifyPageGeneration(in root: URL) throws {
        let path = root.appendingPathComponent("model-page-check")
        let old = root.appendingPathComponent("retired-model-page")
        let signature = Data([1, 2]), digest = Data([3, 4])
        let first = signature + Data(repeating: 0, count: 4) + digest + Data([8, 9, 10, 11])
        try first.write(to: path, options: .withoutOverwriting)
        let file = NativeISOModelInstallation.ReceiptFile(linked: [path], length: 12, signature: signature,
            digest: digest, sectorRange: 8..<12)
        try file.withWindow(4, at: 8) { read in
            try require(try read(2) == Data([8, 9]), "Wrong first half of linked model page")
            try FileManager.default.moveItem(at: path, to: old)
            try Data(repeating: 0xaa, count: 12).write(to: path, options: .withoutOverwriting)
            try require(try read(2) == Data([10, 11]), "Combined bytes from two generations")
        }
        func rejects(_ operation: () throws -> Void) throws {
            do { try operation() }
            catch NativeISOExtraction.Failure.invalid { return }
            throw Failure.check("Accepted a changed generation or invalid model window")
        }
        try rejects { _ = try file.read(4, at: 8) }
        let pinnedHandle = try FileHandle(forReadingFrom: old)
        defer { try? pinnedHandle.close() }
        let pinned = try NativeISOModelInstallation.ReceiptFile(file: pinnedHandle, length: 12, sectorRange: 8..<12)
        try rejects { _ = try pinned.read(4, at: 7) }
        try rejects { _ = try pinned.withWindow(2, at: 9) { try $0(3) } }
        try rejects { _ = try pinned.withWindow(2, at: 9) { try $0(1) } }
        try require(try pinned.read(2, at: 9) == Data([9, 10]), "Failed read disturbed another page")
        print("PASS linked generation replacement, bounded sequential reads and independent pinned reads")
    }

    static func main() throws {
        guard CommandLine.arguments.count == 2 else { throw Failure.check("Supply the path of your compatible original PC disc image.") }
        try run(source: URL(fileURLWithPath: CommandLine.arguments[1]))
    }

    static func run(source: URL) throws {

        let root = FileManager.default.temporaryDirectory.appendingPathComponent("zgta-model-test-\(UUID())", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = NativeResourceStore(root: root)
        let oldBinding = store.runtimeBinding
        try require(try NativeISOModelInstallation.load(from: store) == nil, "Fresh store already had a model")
        let installed = try NativeISOModelInstallation.install(from: source, store: store, cancellation: .init())
        try verifyPageGeneration(in: root)
        let reopenedStore = NativeResourceStore(root: root)
        guard let reopened = try NativeISOModelInstallation.load(from: reopenedStore) else { throw Failure.check("Lost receipt on reopen") }
        try require(reopened.manifest.modelPath == "models/grass/plant1.dff" && reopened.manifest.texturePath == "models/grass/plant1.txd", "Expected the selected pair")
        try require(reopened.dff == installed.dff && reopened.txd == installed.txd && !reopened.plan.draws.isEmpty, "Changed source bytes or missing draws on reopen")
        try verifyStreamingBounds(NativeRenderWareModel.Bounds(plan: reopened.plan))
        try require(!reopened.plan.textures.isEmpty && reopened.plan.textureByteCount > 0, "Missing textured draws")
        let reference = try NativeRenderWareTXD.decode(installed.txd)
        try require(reference.textures.count == reopened.textures.textures.count && reference.decodedByteCount == reopened.textures.decodedByteCount, "Converted dictionary mismatch")
        for (source, restored) in zip(reference.textures, reopened.textures.textures) {
            try require(source.name == restored.name && source.maskName == restored.maskName && source.filterAddressing == restored.filterAddressing && source.mipLevels.count == restored.mipLevels.count, "Restored texture metadata differs")
            for (expected, actual) in zip(source.mipLevels, restored.mipLevels) {
                try require(expected.rgba8 == actual.rgba8 && expected.width == actual.width && expected.height == actual.height && expected.containsTransparentPixels == actual.containsTransparentPixels, "Restored RGBA mip differs")
            }
        }
        try require(!reopenedStore.snapshot.hasPlayableInstallation && store.runtimeBinding == oldBinding && reopenedStore.snapshot.mode == oldBinding.mode, "A partial import changed world admission or the selected source")
        let receipt = root.appendingPathComponent("installed-static-model-v1.zgta")
        let saved = try Data(contentsOf: receipt)
        let length = saved.count
        let file = NativeISOModelInstallation.ReceiptFile(linked: [receipt], length: Int64(length),
            signature: Data(saved.prefix(8)), digest: saved.subdata(in: 12..<44), sectorRange: 0..<UInt64(length))
        let page = NativeISOModelInstallation.DictionaryPage(modelID: 0, file: file, offset: 0,
            bytes: length, manifest: reopened.manifest)
        let streamed = try page.plan()
        try require(streamed.draws.count == reopened.plan.draws.count && streamed.textureByteCount == reopened.plan.textureByteCount,
                    "Streaming changed the installed original model")
        let cancellation = NativeISOExtraction.Cancellation()
        do {
            _ = try NativeISOModelInstallation.install(from: source, store: store, cancellation: cancellation) { status in
                if status.hasPrefix("Verifying") { cancellation.cancel() }
            }
            throw Failure.check("Cancelled replacement committed")
        } catch NativeISOExtraction.Failure.cancelled { }
        try require(try Data(contentsOf: receipt) == saved, "Cancelled replacement changed the previous installation")
        let stage = root.appendingPathComponent("staging")
        try require(try FileManager.default.contentsOfDirectory(atPath: stage.path).isEmpty, "Cancelled import leaked staging contents")
        var changed = saved
        changed[changed.count - 1] ^= 1
        for bytes in [changed, Data(saved.dropLast()), Data(saved.prefix(9))] {
            try bytes.write(to: receipt, options: .atomic)
            do {
                _ = try page.plan()
                throw Failure.check("Streamed a corrupt original model")
            } catch NativeISOExtraction.Failure.invalid { }
            do {
                _ = try NativeISOModelInstallation.load(from: store)
            } catch { continue }
            throw Failure.check("Opened corrupted model receipt")
        }
        print("PASS real ISO extraction, verified native mip conversion, static textured draws, store reopen, cancellation rollback and corruption rejection")
    }
}
