// SPDX-License-Identifier: AGPL-3.0-only
import Darwin
import Foundation
import zlib

/// Bounded ZIP reader for local resource packages. ZIP entry names never become
/// filesystem paths. Reads are confined to the archive's declared size.
final class NativeModZIP {
    struct Entry {
        let path: String
        let size: Int
        let isDirectory: Bool
        fileprivate let name: Data
        fileprivate let flags, method: Int
        fileprivate let crc: UInt32
        fileprivate let compressedSize, offset: Int
    }

    private let file: FileHandle
    private let size: Int
    private var dataEnds: [Int: Int] = [:]
    private(set) var entries: [Entry] = []
    private static let mib = 1024 * 1024
    static let maximumMemberSize = 32 * mib

    enum Failure: LocalizedError {
        case malformed, unsupported, sizeLimit, unsafePath, checksum

        var errorDescription: String? {
            switch self {
            case .malformed: return "The ZIP is incomplete or its file records disagree."
            case .unsupported: return "Choose a standard single-part ZIP with stored or deflate compression and no encryption."
            case .sizeLimit: return "The ZIP exceeds the mod library’s archive or file size limit."
            case .unsafePath: return "The ZIP contains invalid, linked, or ambiguous file names."
            case .checksum: return "A ZIP file failed its integrity check."
            }
        }
    }

    init(url: URL) throws {
        guard url.isFileURL else { throw Failure.malformed }
        let descriptor = Darwin.open(url.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
        guard descriptor >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        file = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        var info = stat()
        guard fstat(descriptor, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { throw Failure.malformed }
        guard (22...Int64(768 * Self.mib)).contains(info.st_size) else { throw Failure.sizeLimit }
        size = Int(info.st_size)
        try index()
    }

    private func read(_ offset: Int, _ count: Int) throws -> Data {
        guard offset >= 0, count >= 0, offset <= size, count <= size - offset else { throw Failure.malformed }
        try file.seek(toOffset: UInt64(offset))
        guard count > 0 else { return Data() }
        guard let data = try file.read(upToCount: count), data.count == count else { throw Failure.malformed }
        return data
    }

    private func index() throws {
        let tailOffset = max(0, size - 65_557)
        let tail = try read(tailOffset, size - tailOffset)
        guard let end = stride(from: tail.count - 22, through: 0, by: -1).first(where: {
            tail.zipWord(at: $0) == 0x0605_4b50 && $0 + 22 + tail.zipHalf(at: $0 + 20) == tail.count
        }) else { throw Failure.malformed }

        let count = tail.zipHalf(at: end + 10)
        guard tail.zipHalf(at: end + 4) == 0, tail.zipHalf(at: end + 6) == 0,
              tail.zipHalf(at: end + 8) == count else { throw Failure.unsupported }
        let directorySize = Int(tail.zipWord(at: end + 12))
        let directoryOffset = Int(tail.zipWord(at: end + 16))
        guard count <= 4096, directorySize <= 4 * Self.mib else { throw Failure.sizeLimit }
        guard directoryOffset + directorySize == tailOffset + end else { throw Failure.malformed }

        let directory = try read(directoryOffset, directorySize)
        var cursor = 0
        var paths = Set<String>()
        for _ in 0..<count {
            guard cursor + 46 <= directory.count, directory.zipWord(at: cursor) == 0x0201_4b50 else { throw Failure.malformed }
            let nameLength = directory.zipHalf(at: cursor + 28)
            let next = cursor + 46 + nameLength + directory.zipHalf(at: cursor + 30) + directory.zipHalf(at: cursor + 32)
            guard nameLength > 0, nameLength <= 1024, next <= directory.count,
                  directory.zipHalf(at: cursor + 34) == 0 else { throw Failure.malformed }

            let name = directory.subdata(in: cursor + 46 ..< cursor + 46 + nameLength)
            let attributes = directory.zipWord(at: cursor + 38)
            let unixType = (attributes >> 16) & 0xf000
            let host = directory.zipHalf(at: cursor + 4) >> 8
            guard let raw = String(data: name, encoding: .utf8) else { throw Failure.unsupported }
            let isDirectory = raw.hasSuffix("/") || attributes & 0x10 != 0 || (host == 3 && unixType == 0x4000)
            guard host != 3 || unixType == 0 || unixType == (isDirectory ? 0x4000 : 0x8000) else { throw Failure.unsafePath }
            let path = try Self.canonicalPath(raw, directory: isDirectory)
            guard paths.insert(path).inserted else { throw Failure.unsafePath }

            let local = Int(directory.zipWord(at: cursor + 42))
            guard local + 30 <= directoryOffset else { throw Failure.malformed }
            entries.append(.init(path: path, size: Int(directory.zipWord(at: cursor + 24)), isDirectory: isDirectory, name: name,
                                 flags: directory.zipHalf(at: cursor + 8), method: directory.zipHalf(at: cursor + 10),
                                 crc: directory.zipWord(at: cursor + 16), compressedSize: Int(directory.zipWord(at: cursor + 20)),
                                 offset: local))
            cursor = next
        }
        guard cursor == directory.count else { throw Failure.malformed }
        let ordered = entries.sorted { $0.offset < $1.offset }
        for (index, entry) in ordered.enumerated() {
            let end = index + 1 < ordered.count ? ordered[index + 1].offset : directoryOffset
            guard entry.offset + 30 <= end, dataEnds.updateValue(end, forKey: entry.offset) == nil else { throw Failure.malformed }
        }
    }

    private static func canonicalPath(_ name: String, directory: Bool) throws -> String {
        guard !name.contains("\\"), !name.contains(":"), !name.unicodeScalars.contains(where: {
            CharacterSet.controlCharacters.contains($0)
        }) else { throw Failure.unsafePath }
        let trimmed = directory && name.hasSuffix("/") ? String(name.dropLast()) : name
        let parts = trimmed.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count <= 32, parts.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." }) else { throw Failure.unsafePath }
        return trimmed.precomposedStringWithCanonicalMapping.lowercased()
    }

    func contents(of entry: Entry) throws -> Data {
        guard !entry.isDirectory, let end = dataEnds[entry.offset] else { throw Failure.malformed }
        guard (1...Self.maximumMemberSize).contains(entry.size), entry.compressedSize <= Self.maximumMemberSize else { throw Failure.sizeLimit }
        // Bits 1/2 specify deflate tuning, bit 3 indicates a descriptor, bit 11 designates UTF-8.
        guard (entry.method == 0 || entry.method == 8), entry.flags & ~0x080e == 0 else { throw Failure.unsupported }
        let local = try read(entry.offset, 30)
        guard local.zipWord(at: 0) == 0x0403_4b50, local.zipHalf(at: 6) == entry.flags,
              local.zipHalf(at: 8) == entry.method, local.zipHalf(at: 26) == entry.name.count else { throw Failure.malformed }
        let start = entry.offset + 30 + entry.name.count + local.zipHalf(at: 28)
        guard start <= end, entry.compressedSize <= end - start,
              try read(entry.offset + 30, entry.name.count) == entry.name else { throw Failure.malformed }
        let expected = [entry.crc, UInt32(entry.compressedSize), UInt32(entry.size)]
        let localValues = [local.zipWord(at: 14), local.zipWord(at: 18), local.zipWord(at: 22)]
        if entry.flags & 8 == 0 {
            guard localValues == expected else { throw Failure.malformed }
        } else {
            guard zip(localValues, expected).allSatisfy({ $0.0 == 0 || $0.0 == $0.1 }) else { throw Failure.malformed }
            let descriptorAt = start + entry.compressedSize
            guard end - descriptorAt >= 12 else { throw Failure.malformed }
            let descriptor = try read(descriptorAt, min(16, end - descriptorAt))
            let plainMatches = [0, 4, 8].map { descriptor.zipWord(at: $0) } == expected
            let taggedMatches = descriptor.count == 16 && descriptor.zipWord(at: 0) == 0x0807_4b50
                && [4, 8, 12].map { descriptor.zipWord(at: $0) } == expected
            guard plainMatches || taggedMatches else { throw Failure.malformed }
        }

        let input = try read(start, entry.compressedSize)
        let decoded: Data
        if entry.method == 0 {
            guard input.count == entry.size else { throw Failure.malformed }
            decoded = input
        } else {
            decoded = try Self.inflateRaw(input, size: entry.size)
        }
        let crc = decoded.withUnsafeBytes { bytes in
            crc32(0, bytes.bindMemory(to: UInt8.self).baseAddress, uInt(bytes.count))
        }
        guard crc == uLong(entry.crc) else { throw Failure.checksum }
        return decoded
    }

    private static func inflateRaw(_ input: Data, size: Int) throws -> Data {
        var stream = z_stream()
        guard inflateInit2_(&stream, -MAX_WBITS, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else {
            throw Failure.malformed
        }
        defer { inflateEnd(&stream) }
        // The extra byte lets inflate consume the end marker at the declared limit.
        var output = Data(count: size + 1)
        let result = input.withUnsafeBytes { source in
            output.withUnsafeMutableBytes { destination in
                stream.next_in = UnsafeMutablePointer(mutating: source.bindMemory(to: UInt8.self).baseAddress)
                stream.avail_in = uInt(source.count)
                stream.next_out = destination.bindMemory(to: UInt8.self).baseAddress
                stream.avail_out = uInt(destination.count)
                return inflate(&stream, Z_FINISH)
            }
        }
        guard result == Z_STREAM_END, stream.total_out == size, stream.total_in == input.count else {
            throw Failure.malformed
        }
        output.removeLast()
        return output
    }
}

private extension Data {
    func zipHalf(at index: Int) -> Int { Int(self[index]) | Int(self[index + 1]) << 8 }
    func zipWord(at index: Int) -> UInt32 {
        UInt32(zipHalf(at: index)) | UInt32(zipHalf(at: index + 2)) << 16
    }
}
