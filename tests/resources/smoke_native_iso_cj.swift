// SPDX-License-Identifier: AGPL-3.0-only
import CryptoKit
import Foundation
import simd

@main private enum ISOPlayerBodyCheck {
    enum Failure: Error { case check(String) }

    static func reject(_ label: String, _ operation: () throws -> Void) throws {
        do { try operation() } catch { return }
        throw Failure.check(label + " unexpectedly passed")
    }

    static func main() throws {
        let args = CommandLine.arguments.dropFirst().map { URL(fileURLWithPath: $0) }
        guard args.count == 4 else { throw Failure.check("Expected original ISO, matching GTA3.IMG, reference profile, private output directory") }
        let iso = args[0], archiveURL = args[1], referenceRoot = args[2], output = args[3]
        let stage = output.appendingPathComponent("inputs")
        let receiptFile = output.appendingPathComponent("player.zgta")
        let cancellation = NativeISOExtraction.Cancellation()
        let files = try NativeISOExtraction.withCoordinatedRead(of: iso) { url -> [String: URL] in
            let source = try NativeISOExtraction(source: url, cancellation: cancellation)
            var selected: [NativeISOExtraction.Entry] = []
            for (path, limit) in NativeISOCJInstallation.cabinetLimits {
                let matches = source.entries.filter { $0.path.lowercased() == path }
                guard matches.count == 1, matches[0].source == .cabinet, matches[0].bytes <= UInt64(limit) else {
                    throw Failure.check("Missing original " + path)
                }
                selected.append(matches[0])
            }
            try source.extract(indices: selected.map(\.index), to: stage)
            return Dictionary(uniqueKeysWithValues: selected.map { ($0.path.lowercased(), stage.appendingPathComponent($0.path)) })
        }
        let archive = try NativeISOArchiveModel(archive: archiveURL)
        let prepared = try NativeISOCJInstallation.prepare(from: files, using: archive, cancellation: cancellation)
        try prepared.receipt.write(to: receiptFile, options: .withoutOverwriting)
        try FileManager.default.moveItem(at: stage, to: output.appendingPathComponent("disconnected-inputs"))
        let receipt = try Data(contentsOf: receiptFile), reopened = try NativeISOCJInstallation.restore(receipt)
        let reference = try NativeCJProfile.decode(Data(contentsOf: referenceRoot.appendingPathComponent("profile.json")))
        var referenceFiles: [String: Data] = [:]
        for row in reference.files {
            referenceFiles[row.role] = try Data(contentsOf: referenceRoot.appendingPathComponent(NativeCJProfile.filenames[row.role]!))
        }
        let original = try NativeRenderWarePedModel.prepareCJ(reference.prepare(referenceFiles))
        let expected = try original.model.textures.map { tex in try pixels(tex) }
        let actual = try reopened.plan.model.textures.map { tex in try pixels(tex) }
        let rig = reopened.plan.skeleton.encodedSKN1()
        guard prepared.body.sourceIdentity == reference.contentIdentity, reopened.sourceIdentity == reference.contentIdentity,
              original.skeleton.encodedSKN1() == rig, prepared.body.plan.skeleton.encodedSKN1() == rig,
              !rig.isEmpty, reopened.plan.model.isComplete, Set(reopened.plan.model.textures.map(\.lookupName)) == Set(["head","torso","legs","feet"]),
              expected == actual, original.skeleton.indices == reopened.plan.skeleton.indices else {
            throw Failure.check("The original rig, source graph or composed material pixels changed")
        }
        try reject("missing source pair") { _ = try NativeISOCJInstallation.prepare(from: [:], using: archive, cancellation: cancellation) }
        cancellation.cancel()
        try reject("cancellation") { _ = try NativeISOCJInstallation.prepare(from: files, using: archive, cancellation: cancellation) }
        try reject("truncated") { _ = try NativeISOCJInstallation.restore(Data(receipt.dropLast())) }
        var changed = receipt
        changed[changed.count - 1] ^= 1
        try reject("changed source") { _ = try NativeISOCJInstallation.restore(changed) }
        // Recomputed checksum isolates actual structural checks after the checksum gate.
        for (label, transform) in [
            ("resource count", { (p: inout Data) in p.replaceSubrange(0..<4, with: [255,255,255,127]) }),
            ("trailing bytes", { (p: inout Data) in p.append(0) })
        ] {
            var p = Data(receipt.dropFirst(40)); transform(&p)
            var header = Data(receipt.prefix(8)); header.append(contentsOf: SHA256.hash(data: p)); header.append(p)
            try reject(label) { _ = try NativeISOCJInstallation.restore(header) }
        }
        print("PASS exact original CJ template, five Normal garments and all four composed materials, original SKN1, detached source reopen and six invalid-input checks.")
        print("Original CJ: \(original.skeleton.bones.count) bones, \(original.skeleton.vertices.count) weighted vertices, \(original.skeleton.indices.count / 3) triangles, \(receipt.count) receipt bytes.")
    }

    static func pixels(_ texture: NativeRenderWareTXD.Texture) throws -> Data {
        var bytes = Data(texture.lookupName.utf8)
        for mip in texture.mipLevels {
            guard let pixels = mip.rgba8, pixels.count == mip.width * mip.height * 4 else { throw Failure.check("Empty original player texture mip") }
            bytes.append(pixels)
        }
        return Data(SHA256.hash(data: bytes))
    }
}
