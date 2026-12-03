// SPDX-License-Identifier: AGPL-3.0-only
import CryptoKit
import Darwin
import Foundation

/// Fixed Normal player body from an owner-supplied original PC installation.
/// The parent avatar receipt owns persistence. This subreceipt needs neither
/// source IMG after reopening and shares the ordinary native player assembly.
enum NativeISOCJInstallation {
    struct Body {
        let plan: NativeRenderWarePedModel.Plan
        let sourceIdentity: String
    }

    struct Prepared {
        let receipt: Data
        let body: Body
    }

    static let cabinetLimits: [String: Int64] = [
        "models/player.img": 128 * 1024 * 1024,
        "data/clothes.dat": 256 * 1024
    ]
    private static let magic = Data("ZGTA-CJ1".utf8)
    // Schema 1 pins the role order so source media cannot choose resource identities.
    private static let roles = [
        "template", "part:torso", "part:head", "part:hands", "part:legs", "part:feet",
        "dictionary:player_torso", "dictionary:vest", "dictionary:player_face",
        "dictionary:jeansdenim", "dictionary:sneakerbincblk", "rules"
    ]
    private static let payloadLimit = 32 * 1024 * 1024
    static let maximumReceiptBytes = 32 * 1024 * 1024 + 12 * 4 + 8 + 32

    private static func fail(_ reason: String) -> NativeISOArchiveModel.Failure { .invalid(reason) }

    private static func limit(for role: String) -> Int {
        switch role {
        case "template": return 64 * 1024
        case "rules": return 256 * 1024
        default: return 4 * 1024 * 1024
        }
    }

    private static func rules(from url: URL) throws -> Data {
        let fd = Darwin.open(url.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        let before = try NativeRawResourceFileStamp.read(fd)
        guard (12...Int64(limit(for: "rules"))).contains(before.size),
              let bytes = try file.read(upToCount: Int(before.size)), bytes.count == Int(before.size),
              try NativeRawResourceFileStamp.read(fd) == before else {
            throw fail("The original clothing rules changed or exceed their size limit.")
        }
        return bytes
    }

    static func prepare(from files: [String: URL], using archive: NativeISOArchiveModel,
                        cancellation: NativeISOExtraction.Cancellation) throws -> Prepared {
        func check() throws {
            if cancellation.isCancelled { throw NativeISOExtraction.Failure.cancelled }
        }
        try check()
        guard let playerURL = files["models/player.img"], let rulesURL = files["data/clothes.dat"],
              playerURL.isFileURL, rulesURL.isFileURL else {
            throw fail("Missing original player.img or clothes.dat for the player body.")
        }
        let wardrobe = try NativeISOArchiveModel(archive: playerURL, maximumBytes: cabinetLimits["models/player.img"]!)
        var selected: [String: Data] = [:], payload = Data(), encodedBytes = 0
        for role in roles {
            try check()
            let bytes: Data
            if role == "rules" {
                bytes = try rules(from: rulesURL)
            } else {
                let image = role == "template" ? archive : wardrobe
                bytes = try image.appearanceMember(named: NativeCJProfile.filenames[role]!,
                                                   maximumBytes: limit(for: role), cancellation: cancellation)
            }
            guard bytes.count <= payloadLimit - encodedBytes else { throw fail("The original player body exceeds its size limit.") }
            encodedBytes += bytes.count
            selected[role] = bytes
            var count = UInt32(bytes.count).littleEndian
            withUnsafeBytes(of: &count) { payload.append(contentsOf: $0) }
            payload.append(bytes)
        }
        try check()
        let body = try assemble(selected)
        var receipt = magic
        receipt.append(contentsOf: SHA256.hash(data: payload))
        receipt.append(payload)
        try check()
        return Prepared(receipt: receipt, body: body)
    }

    static func restore(_ bytes: Data) throws -> Body {
        let header = magic.count + SHA256.Digest.byteCount
        guard bytes.count > header, bytes.count <= maximumReceiptBytes, bytes.prefix(magic.count) == magic else {
            throw fail("Invalid installed player body header or size.")
        }
        // Data slices from enclosing receipts may have a nonzero startIndex.
        let data = Data(bytes)
        guard data[magic.count..<header].elementsEqual(SHA256.hash(data: data[header...])) else {
            throw fail("The installed player body checksum does not match.")
        }
        var selected: [String: Data] = [:], offset = header, remaining = payloadLimit
        for role in roles {
            guard data.count - offset >= 4 else { throw fail("Truncated installed player resource length.") }
            let count = data.withUnsafeBytes { Int(UInt32(littleEndian: $0.loadUnaligned(fromByteOffset: offset, as: UInt32.self))) }
            offset += 4
            guard (12...limit(for: role)).contains(count), count <= remaining, count <= data.count - offset else {
                throw fail("Invalid installed player resource length for " + role + ".")
            }
            selected[role] = data.subdata(in: offset..<(offset + count))
            remaining -= count
            offset += count
        }
        guard offset == data.count else { throw fail("Unexpected data after the installed player body.") }
        return try assemble(selected)
    }

    private static func assemble(_ selected: [String: Data]) throws -> Body {
        let prepared = try NativeCJProfile.assemble(selected)
        return Body(plan: try NativeRenderWarePedModel.prepareCJ(prepared), sourceIdentity: prepared.contentIdentity)
    }
}
