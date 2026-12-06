// SPDX-License-Identifier: AGPL-3.0-only
import Darwin
import Foundation

/// Stock objects that have an original disc definition but no placed-world receipt.
extension NativeSAMPInstalledAddOn {
    struct RetailStock {
        private struct Receipt: Codable {
            let id: Int
            let model, dictionary: String
            let pairBytes, collisionBytes: Int
            let collisionHash: String
        }

        private static let lock = NSLock()
        private static let magic = Data("ZGTA-RS1".utf8)
        private static let maximumPair = 64 << 20
        private static let maximumCollision = 2 << 20
        private static let maximumPending = 64
        private static let maximumStore = 256 << 20
        private let folder: URL
        private var pendingFile: URL { folder.appendingPathComponent("pending.json") }

        init(folder: URL = NativeSAMPInstalledAddOn.root.appendingPathComponent("RetailStock-v1", isDirectory: true)) {
            self.folder = folder
        }

        private func invalid(_ reason: String) -> NativeISOExtraction.Failure { .invalid(reason) }

        private func assetFile(_ id: Int) -> URL { folder.appendingPathComponent("object-\(id).resource") }

        private func pending() throws -> Set<Int> {
            guard FileManager.default.fileExists(atPath: pendingFile.path) else { return [] }
            let data = try Data(contentsOf: pendingFile)
            guard data.count <= 1024 else { throw invalid("Invalid pending retail stock objects.") }
            let ids = try JSONDecoder().decode(Set<Int>.self, from: data)
            guard ids.count <= Self.maximumPending, ids.allSatisfy({ (1...19999).contains($0) }) else {
                throw invalid("Invalid pending retail stock object IDs.")
            }
            return ids
        }

        private func changePending(_ change: (inout Set<Int>) -> Void) throws {
            Self.lock.lock(); defer { Self.lock.unlock() }
            let previous = try pending()
            var ids = previous
            change(&ids)
            guard ids != previous else { return }
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try JSONEncoder().encode(ids.sorted()).write(to: pendingFile, options: .atomic)
        }

        func request(_ id: Int) throws {
            guard (1...19999).contains(id) else { return }
            try changePending { if $0.count < Self.maximumPending { $0.insert(id) } }
        }

        func requestedIDs() throws -> Set<Int> {
            Self.lock.lock(); defer { Self.lock.unlock() }
            return try pending()
        }

        func load(_ id: Int) throws -> Asset? {
            let url = assetFile(id)
            let fd = Darwin.open(url.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
            if fd < 0 && errno == ENOENT { return nil }
            guard fd >= 0 else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
            let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
            defer { try? file.close() }
            let size = try NativeRawResourceFileStamp.read(fd).size
            guard (13...Int64(Self.maximumPair + Self.maximumCollision + 1036)).contains(size),
                  try NativeISORegionInstallation.exact(Self.magic.count, from: file) == Self.magic else {
                throw invalid("Invalid saved retail stock object.")
            }
            let length = try NativeISORegionInstallation.exact(4, from: file).withUnsafeBytes {
                Int(UInt32(littleEndian: $0.loadUnaligned(as: UInt32.self)))
            }
            guard (1...1024).contains(length) else { throw invalid("Invalid retail stock object receipt.") }
            let row = try JSONDecoder().decode(Receipt.self, from: NativeISORegionInstallation.exact(length, from: file))
            guard row.id == id, (1...Self.maximumPair).contains(row.pairBytes), (32...Self.maximumCollision).contains(row.collisionBytes),
                  size == Int64(12 + length + row.pairBytes + row.collisionBytes) else {
                throw invalid("Invalid retail stock object resource ranges.")
            }
            let pair = try NativeISOModelInstallation.readReceipt(from: file, fileSize: Int64(row.pairBytes),
                modelPath: row.model + ".dff", texturePath: row.dictionary + ".txd", cancellation: nil)
            let bytes = try NativeISORegionInstallation.exact(row.collisionBytes, from: file)
            guard NativeISORegionInstallation.digest(bytes) == row.collisionHash else {
                throw invalid("Saved retail stock object collision checksum mismatch.")
            }
            let collisions = try NativeRenderWareCollision.decode(bytes)
            guard collisions.count == 1, collisions[0].name?.lowercased() == row.model else {
                throw invalid("Saved retail stock object collision has a different name.")
            }
            return Asset(plan: pair.plan, collisions: collisions)
        }

        func install(_ definition: NativeWorldPlacement.Definition, pair: (dff: Data, txd: Data),
                            collision: Data, scratch: URL, cancellation: NativeISOExtraction.Cancellation) throws {
            let id = definition.modelID, name = definition.modelName.lowercased(), dictionary = definition.textureName.lowercased()
            guard (1...19999).contains(id), (32...Self.maximumCollision).contains(collision.count) else {
                throw invalid("Retail stock object exceeds its resource budget.")
            }
            let authored = try NativeRenderWareCollision.decode(collision)
            guard authored.count == 1, authored[0].name?.lowercased() == name else {
                throw invalid("Original collision does not match the retail stock object.")
            }
            let staged = scratch.appendingPathComponent("retail-\(id).pair")
            defer { try? FileManager.default.removeItem(at: staged) }
            try NativeISOModelInstallation.writeReceipt(dff: pair.dff, txd: pair.txd, to: staged,
                modelPath: name + ".dff", texturePath: dictionary + ".txd", cancellation: cancellation, standalone: false)
            // Read back through the regular receipt loader before publishing a model.
            let validated = try NativeISOModelInstallation.readReceipt(staged, modelPath: name + ".dff",
                                                                        texturePath: dictionary + ".txd", cancellation: cancellation)
            guard validated?.plan.isComplete == true else { throw invalid("Retail stock object has unresolved materials.") }
            let data = try Data(contentsOf: staged)
            guard (1...Self.maximumPair).contains(data.count) else { throw invalid("Retail stock object exceeds its resource budget.") }
            let row = Receipt(id: id, model: name, dictionary: dictionary, pairBytes: data.count,
                              collisionBytes: collision.count, collisionHash: NativeISORegionInstallation.digest(collision))
            let header = try JSONEncoder().encode(row)
            guard header.count <= 1024 else { throw invalid("Retail stock object receipt exceeds its budget.") }
            var payload = Self.magic
            var length = UInt32(header.count).littleEndian
            withUnsafeBytes(of: &length) { payload.append(contentsOf: $0) }
            payload.append(header); payload.append(data); payload.append(collision)
            try cancellation.check()
            let target = assetFile(id)
            Self.lock.lock(); defer { Self.lock.unlock() }
            let files = FileManager.default
            try files.createDirectory(at: folder, withIntermediateDirectories: true)
            let children = try files.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.fileSizeKey],
                                                         options: [.skipsHiddenFiles])
            var remaining = Self.maximumStore
            for child in children where child.pathExtension == "resource" && child != target {
                guard let size = try child.resourceValues(forKeys: [.fileSizeKey]).fileSize,
                      size >= 0, size <= remaining else { throw invalid("Saved retail stock objects exceed their storage budget.") }
                remaining -= size
            }
            guard payload.count <= remaining else { throw invalid("The retail stock object storage budget is full.") }
            try payload.write(to: target, options: .atomic)
            var ids = try pending()
            ids.remove(id)
            try JSONEncoder().encode(ids.sorted()).write(to: pendingFile, options: .atomic)
        }
    }
}
