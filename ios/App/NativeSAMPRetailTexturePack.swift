// SPDX-License-Identifier: AGPL-3.0-only
import CryptoKit
import Foundation

/// Exact dictionaries whose original models fall outside the installed geometry
/// pages. A refresh prepares a separate generation before changing the receipt.
struct NativeSAMPRetailTexturePack {
    private struct Entry: Codable, Equatable {
        let bytes: Int
        let sha256: String
    }
    private struct Receipt: Codable {
        let schema: Int
        let generation: UUID
        let files: [String: Entry]
    }

    private static let maximumBytes = 64 * 1024 * 1024
    private static let maximumFileBytes = 4 * 1024 * 1024
    private static let pointer = "retail-textures.json"

    private let entries: [String: Entry]
    private let folder: URL

    static func load(in root: URL) throws -> Self? {
        let path = root.appendingPathComponent(pointer)
        guard FileManager.default.fileExists(atPath: path.path) else { return nil }
        let data = try read(path, maximum: 128 * 1024)
        let receipt = try JSONDecoder().decode(Receipt.self, from: data)
        guard receipt.schema == 1, (1...512).contains(receipt.files.count),
              receipt.files.allSatisfy({ isDictionaryName($0.key) && (12...maximumFileBytes).contains($0.value.bytes) &&
                  NativeResourceManifest.validDigest($0.value.sha256) }),
              receipt.files.values.reduce(0, { $0 + $1.bytes }) <= maximumBytes else {
            throw failure("Invalid saved SA-MP retail texture receipt.")
        }
        let folder = root.appendingPathComponent("retail-" + receipt.generation.uuidString, isDirectory: true)
        let info = try folder.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard info.isDirectory == true, info.isSymbolicLink != true else {
            throw failure("Invalid saved SA-MP retail texture directory.")
        }
        return .init(entries: receipt.files, folder: folder)
    }

    func dictionary(named name: String) throws -> Data? {
        guard let entry = entries[name] else { return nil }
        let data = try Self.read(folder.appendingPathComponent(name), maximum: entry.bytes)
        guard data.count == entry.bytes, Self.identity(data) == entry else {
            throw Self.failure("Saved SA-MP retail texture \(name) failed verification.")
        }
        return data
    }

    static func install(from iso: URL, into root: URL, expecting requested: Set<String>,
                        cancellation: NativeISOExtraction.Cancellation,
                        progress: (Int, String) -> Void) throws -> Int {
        guard (1...512).contains(requested.count), requested.allSatisfy(isDictionaryName) else {
            throw failure("The installed add-on does not require a compatible set of retail textures.")
        }
        let files = FileManager.default
        let generation = UUID()
        let stage = root.appendingPathComponent("retail-" + generation.uuidString, isDirectory: true)
        try files.createDirectory(at: stage, withIntermediateDirectories: false)
        var committed = false
        defer { if !committed { try? files.removeItem(at: stage) } }

        var entries: [String: Entry] = [:], ambiguous: Set<String> = []
        var assetsBytes = 0
        for (index, image) in [NativeISOArchiveModel.WorldImage.exterior, .interiors].enumerated() {
            progress(index, "Reading \(image.rawValue)")
            try NativeISOArchiveModel.withExtractedArchive(from: iso, image: image, stagingParent: stage,
                                                            cancellation: cancellation) { archive in
                for name in requested.sorted() where !ambiguous.contains(name) {
                    if cancellation.isCancelled { throw NativeISOExtraction.Failure.cancelled }
                    let basename = String(name.dropLast(4))
                    guard let data = try archive.textureDictionary(named: basename, cancellation: cancellation) else { continue }
                    let entry = identity(data), output = stage.appendingPathComponent(name)
                    if let previous = entries[name] {
                        if previous != entry {
                            try files.removeItem(at: output)
                            entries.removeValue(forKey: name)
                            assetsBytes -= previous.bytes
                            ambiguous.insert(name)
                        }
                        continue
                    }
                    guard entry.bytes <= maximumFileBytes, entry.bytes <= maximumBytes - assetsBytes else {
                        throw failure("SA-MP retail textures exceed their installation budget.")
                    }
                    _ = try NativeRenderWareTXD.decode(data)
                    try data.write(to: output, options: .atomic)
                    entries[name] = entry
                    assetsBytes += entry.bytes
                }
            }
        }
        guard !entries.isEmpty else { throw failure("No required retail texture dictionaries were found on this disc.") }
        progress(2, "Saving verified retail textures")
        if cancellation.isCancelled { throw NativeISOExtraction.Failure.cancelled }
        let receipt = Receipt(schema: 1, generation: generation, files: entries)
        try JSONEncoder().encode(receipt).write(to: root.appendingPathComponent(pointer), options: .atomic)
        committed = true
        return entries.count
    }

    private static func read(_ url: URL, maximum: Int) throws -> Data {
        let info = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard info.isRegularFile == true, info.isSymbolicLink != true,
              let size = info.fileSize, (1...maximum).contains(size) else {
            throw failure("Invalid saved SA-MP texture resource size.")
        }
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        guard let data = try file.read(upToCount: size + 1), data.count == size else {
            throw failure("A saved SA-MP texture resource changed while opening it.")
        }
        return data
    }

    private static func isDictionaryName(_ name: String) -> Bool {
        guard name.hasSuffix(".txd"), (5...24).contains(name.utf8.count) else { return false }
        return name.dropLast(4).utf8.allSatisfy {
            (97...122).contains($0) || (48...57).contains($0) || [35, 40, 41, 43, 45, 95].contains($0)
        }
    }

    private static func identity(_ data: Data) -> Entry {
        Entry(bytes: data.count, sha256: SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined())
    }

    private static func failure(_ description: String) -> NativeISOExtraction.Failure { .invalid(description) }
}
