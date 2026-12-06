// SPDX-License-Identifier: AGPL-3.0-only
private typealias Model = NativeISOModelInstallation
private typealias Cache = Model.PackManifestCache
private struct Row: Decodable { let offset: UInt64, extent: Int64, model: String, texture: String, digest: String }
private var watchedFD: Int32 = -1
private var sourceReads = 0
private let args = CommandLine.arguments
private let source = URL(fileURLWithPath: args[1]), packDigest = args[2]
private let rows = try JSONDecoder().decode([Row].self, from: Data(contentsOf: URL(fileURLWithPath: args[3])))
private let work = URL(fileURLWithPath: args[4]), fm = FileManager.default
private let cacheDir = work.appendingPathComponent("cache")
private let sidecar = cacheDir.appendingPathComponent("ZGTA-WorldPairHeaders-v1").appendingPathComponent("pack-0")
private let file = try FileHandle(forReadingFrom: source)
private let row = rows[0]
private func openCache(_ input: FileHandle, _ directory: URL = cacheDir) -> Cache {
    Cache(source: input, packDigest: packDigest, slot: 0, directory: directory)!
}
private func decode(_ row: Row, using file: FileHandle, cache: Cache?, model: String? = nil, texture: String? = nil,
                    extent: Int64? = nil, digest: String? = nil, key: UInt64? = nil) throws -> Model.Manifest {
    try file.seek(toOffset: row.offset)
    watchedFD = file.fileDescriptor
    return try Model.readManifest(from: file, fileSize: extent ?? row.extent, modelPath: model ?? row.model,
                                  texturePath: texture ?? row.texture, expectedDigest: digest ?? row.digest,
                                  cache: cache, offset: key ?? row.offset)
}
private func rejected(_ body: () throws -> Void) -> Bool {
    do { try body(); return false } catch { return true }
}
private func compare(_ cache: Cache?, file: FileHandle, expected: [Model.Manifest]) throws -> Int {
    sourceReads = 0
    for (i, row) in rows.enumerated() {
        let got = try decode(row, using: file, cache: cache)
        precondition(got == expected[i])
        let end = try file.offset()
        precondition(end > row.offset + 44 && end < row.offset + UInt64(row.extent))
    }
    return sourceReads
}
private let expected = try rows.map { try decode($0, using: file, cache: nil) }
#if os(macOS)
// Exercise the real implicit destination rather than only passing explicit
// fixture directories. No write may escape the child process's private store.
private let previousDevelopmentCache = ProcessInfo.processInfo.environment["ZGTA_DEVELOPMENT_CACHE_DIRECTORY"]
private let hostCache = work.appendingPathComponent("host-default-cache")
precondition(setenv("ZGTA_DEVELOPMENT_CACHE_DIRECTORY", hostCache.path, 1) == 0)
private let hostDefault = Cache(source: file, packDigest: packDigest, slot: 1)!
_ = try decode(row, using: file, cache: hostDefault)
hostDefault.persist()
precondition(fm.fileExists(atPath: hostCache.appendingPathComponent("ZGTA-WorldPairHeaders-v1/pack-1").path))
private let hostReopened = Cache(source: file, packDigest: packDigest, slot: 1)!
sourceReads = 0
_ = try decode(row, using: file, cache: hostReopened)
precondition(sourceReads == 0)
for invalid in ["", "relative/cache"] {
    precondition(setenv("ZGTA_DEVELOPMENT_CACHE_DIRECTORY", invalid, 1) == 0)
    precondition(Cache(source: file, packDigest: packDigest, slot: 1) == nil)
}
if let previousDevelopmentCache {
    precondition(setenv("ZGTA_DEVELOPMENT_CACHE_DIRECTORY", previousDevelopmentCache, 1) == 0)
} else {
    precondition(unsetenv("ZGTA_DEVELOPMENT_CACHE_DIRECTORY") == 0)
}
#endif
private let cold = openCache(file)
private let coldReads = try compare(cold, file: file, expected: expected)
precondition(coldReads == 2 * rows.count)
cold.persist()
private let reopened = try FileHandle(forReadingFrom: source), warm = openCache(reopened)
private let warmReads = try compare(warm, file: reopened, expected: expected)
precondition(warmReads == 0)
precondition(rejected { _ = try decode(row, using: reopened, cache: warm, model: "other.dff") })
precondition(rejected { _ = try decode(row, using: reopened, cache: warm, texture: "other.txd") })
precondition(rejected { _ = try decode(row, using: reopened, cache: warm, extent: row.extent - 1) })
precondition(rejected { _ = try decode(row, using: reopened, cache: warm, digest: String(repeating: "0", count: 64)) })
sourceReads = 0
_ = try decode(row, using: reopened, cache: warm, key: row.offset + 1)
precondition(sourceReads == 2)
sourceReads = 0
_ = try decode(row, using: file, cache: warm)
precondition(sourceReads == 2)

private let intact = try Data(contentsOf: sidecar)
private var damaged = intact
private let magic = Data("ZGTA-RW1".utf8)
private let pairStart = damaged.range(of: magic)!.lowerBound
damaged[pairStart + 44] ^= 1
try damaged.write(to: sidecar, options: .atomic)
private let damagedCache = openCache(file)
private let repairedReads = try compare(damagedCache, file: file, expected: expected)
precondition(repairedReads == 2)
damagedCache.persist()
private let repaired = try compare(openCache(file), file: file, expected: expected)
precondition(repaired == 0)

private let recordStart = pairStart - 12
private let recordLength = intact.withUnsafeBytes { Int(UInt32(littleEndian: $0.loadUnaligned(fromByteOffset: recordStart + 8, as: UInt32.self))) }
private let duplicate = intact + intact[recordStart..<(pairStart + recordLength)]
private var badExtent = intact
badExtent.replaceSubrange(recordStart..<(recordStart + 8), with: repeatElement(UInt8.max, count: 8))
private var badLength = intact
badLength.replaceSubrange((recordStart + 8)..<pairStart, with: repeatElement(UInt8.max, count: 4))
for bad in [Data(intact.dropLast()), intact + Data([0]), duplicate, badExtent, badLength,
            Data(repeating: 0, count: 4 * 1024 * 1024 + 1)] {
    try bad.write(to: sidecar, options: .atomic)
    let cache = openCache(file)
    let fallback = try compare(cache, file: file, expected: expected)
    precondition(fallback == coldReads)
    cache.persist()
}
private let blocked = work.appendingPathComponent("non-directory")
try Data([0]).write(to: blocked)
private let unwritable = openCache(file, blocked)
private let whenBlocked = try compare(unwritable, file: file, expected: expected)
precondition(whenBlocked == coldReads)
unwritable.persist()
precondition(Cache(source: file, packDigest: "../invalid", slot: 0, directory: cacheDir) == nil)

// Corruption tests use a sparse private file containing a single original header.
// They never write the supplied pack or copy any model, collision or texture payload.
try file.seek(toOffset: row.offset)
private let prefixData = try file.read(upToCount: 44)!
private let headerSize = prefixData.withUnsafeBytes { Int(UInt32(littleEndian: $0.loadUnaligned(fromByteOffset: 8, as: UInt32.self))) }
private let retained = try prefixData + file.read(upToCount: headerSize)!
private let isolated = work.appendingPathComponent("isolated.pack")
private let isolatedDir = work.appendingPathComponent("isolated-cache")
try retained.write(to: isolated)
private let writable = try FileHandle(forUpdating: isolated)
try writable.truncate(atOffset: UInt64(row.extent))
private let first = Row(offset: 0, extent: row.extent, model: row.model, texture: row.texture, digest: row.digest)
private let smallCache = openCache(writable, isolatedDir)
_ = try decode(first, using: writable, cache: smallCache)
smallCache.persist()
private let isolatedWarm = openCache(writable, isolatedDir)
sourceReads = 0
_ = try decode(first, using: writable, cache: isolatedWarm)
precondition(sourceReads == 0)
private var old = stat()
precondition(fstat(writable.fileDescriptor, &old) == 0)
usleep(2500)
try writable.seek(toOffset: 44)
try writable.write(contentsOf: Data([retained[44] ^ 1]))
private let times = [old.st_atimespec, old.st_mtimespec]
precondition(times.withUnsafeBufferPointer { futimens(writable.fileDescriptor, $0.baseAddress) } == 0)
private var changed = stat()
precondition(fstat(writable.fileDescriptor, &changed) == 0 && old.st_ino == changed.st_ino && old.st_size == changed.st_size)
precondition(old.st_mtimespec.tv_sec == changed.st_mtimespec.tv_sec && old.st_mtimespec.tv_nsec == changed.st_mtimespec.tv_nsec)
precondition(old.st_ctimespec.tv_sec != changed.st_ctimespec.tv_sec || old.st_ctimespec.tv_nsec != changed.st_ctimespec.tv_nsec)
precondition(rejected { _ = try decode(first, using: writable, cache: isolatedWarm) })
precondition(rejected { _ = try decode(first, using: writable, cache: openCache(writable, isolatedDir)) })

private let replacement = work.appendingPathComponent("replacement.pack")
try retained.write(to: replacement)
private let replace = try FileHandle(forUpdating: replacement)
try replace.truncate(atOffset: UInt64(row.extent))
try replace.seek(toOffset: 0)
try replace.write(contentsOf: Data([0]))
precondition(times.withUnsafeBufferPointer { futimens(replace.fileDescriptor, $0.baseAddress) } == 0)
precondition(rejected { _ = try decode(first, using: replace, cache: openCache(replace, isolatedDir)) })
private struct Sector: Decodable { let offset: UInt64, extent: Int64, digest: String }
private let sectors = try JSONDecoder().decode([Sector].self, from: Data(contentsOf: work.appendingPathComponent("sectors.json")))
private let indexes = Cache(source: file, packDigest: packDigest, slot: 0, kind: .sectors, directory: cacheDir)!
private func readSector(_ sector: Sector, from input: FileHandle, using cache: Cache?, digest: String? = nil,
                        length: Int64? = nil) throws -> Data {
    try input.seek(toOffset: sector.offset)
    watchedFD = input.fileDescriptor
    if cache == nil {
        let signature = try Section.exact(8, from: input)
        precondition(signature == Geo.magic)
    }
    return try Geo.sectorHeader(from: input, offset: sector.offset, length: length ?? sector.extent,
                                expectedID: digest ?? sector.digest, cache: cache).1
}
private let sectorOriginal = try sectors.map { try readSector($0, from: file, using: nil) }
sourceReads = 0
for (index, sector) in sectors.enumerated() {
    precondition(!indexes.containsHeader(at: sector.offset))
    let got = try readSector(sector, from: file, using: indexes)
    precondition(got == sectorOriginal[index])
}
private let sectorColdReads = sourceReads
precondition(sectorColdReads == 3 * sectors.count)
indexes.persist()
private let sectorWarm = Cache(source: reopened, packDigest: packDigest, slot: 0, kind: .sectors, directory: cacheDir)!
sourceReads = 0
for (index, sector) in sectors.enumerated() {
    precondition(sectorWarm.containsHeader(at: sector.offset))
    let got = try readSector(sector, from: reopened, using: sectorWarm)
    let end = try reopened.offset()
    precondition(got == sectorOriginal[index] && end == sector.offset + 44 + UInt64(got.count))
}
private let sectorWarmReads = sourceReads
precondition(sectorWarmReads == 0)
private let firstSector = sectors[0]
precondition(rejected { _ = try readSector(firstSector, from: reopened, using: sectorWarm, digest: String(repeating: "0", count: 64)) })
precondition(rejected { _ = try readSector(firstSector, from: reopened, using: sectorWarm, length: 45) })
private let indexFile = cacheDir.appendingPathComponent("ZGTA-WorldSectorHeaders-v1").appendingPathComponent("pack-0")
private var badSector = try Data(contentsOf: indexFile)
private let sectorOffset = badSector.range(of: Geo.magic)!.lowerBound
badSector[sectorOffset] ^= 1
try badSector.write(to: indexFile, options: .atomic)
private let invalidIndex = Cache(source: reopened, packDigest: packDigest, slot: 0, kind: .sectors, directory: cacheDir)!
sourceReads = 0
private let recovered = try readSector(firstSector, from: reopened, using: invalidIndex)
precondition(recovered == sectorOriginal[0] && sourceReads == 3)
private let otherWorld = String(repeating: "e", count: 64)
private let replacementCache = Cache(source: reopened, packDigest: otherWorld, slot: 0, kind: .sectors, directory: cacheDir)!
precondition(!replacementCache.containsHeader(at: firstSector.offset))
_ = try readSector(firstSector, from: reopened, using: replacementCache)
replacementCache.persist()
private let oldWorldAgain = Cache(source: reopened, packDigest: packDigest, slot: 0, kind: .sectors, directory: cacheDir)!
precondition(!oldWorldAgain.containsHeader(at: firstSector.offset))
private let slotFiles = try fm.contentsOfDirectory(atPath: indexFile.deletingLastPathComponent().path)
precondition(slotFiles == ["pack-0"])
precondition(Cache(source: reopened, packDigest: packDigest, slot: -1, directory: cacheDir) == nil)
precondition(Cache(source: reopened, packDigest: packDigest, slot: 96, directory: cacheDir) == nil)
private let summary: [String:Int] = ["sectors": sectors.count, "sectorHeaderBytes": sectorOriginal.reduce(0) { $0 + $1.count },
                                     "sectorColdReads": sectorColdReads, "sectorWarmReads": sectorWarmReads,
                                     "rows": rows.count, "coldNestedReads": coldReads, "warmNestedReads": warmReads,
                                     "corruptRowFallbackReads": repairedReads, "isolatedHeaderBytesCopied": retained.count]
print(String(decoding: try JSONEncoder().encode(summary), as: UTF8.self))
