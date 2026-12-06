// SPDX-License-Identifier: AGPL-3.0-only
import CryptoKit
import Foundation

/// Numeric weather and water settings supplied by the owner's original PC disc.
struct NativeOriginalWeatherTables: Codable, Equatable {
    let sequences: [String: [Int]]
    let wind: [Double]
    let xFactors: [Double]
    let yFactors: [Double]
    var gusts: [Double]? = nil
    var directions: [Double]? = nil

    static let executablePath = "GTA SA EXECUTABLE/gta_sa.exe"
    static let executableBytes = 14_405_632
    private static let executableDigest = "8c609f108ad737deffbd0d17c702f5974d290c4379de742277b809f80350da1c"
    private static let tableDigest = "7d00160e1a52b61e9de08b10aa51577452abd8c9e6d8df5c7765249916d144cc"
    private static let windDirectionDigest = "02b432d521b33f592825a537bd0f4ccc1c4ce3773d5b4c617643d11aa2562ab9"
    private static let regions = ["country", "la", "sf", "lv", "desert"]

    private static func digest(_ bytes: Data) -> String {
        SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
    }

    /// This profile identifies the original US 1.0 cabinet executable. All
    /// addressed bytes are initialized non-executable data in its PE .data.
    static func read(retailExecutable data: Data) -> Self? {
        guard data.count == executableBytes, digest(data) == executableDigest else { return nil }
        return data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            var sequences = [String: [Int]]()
            for (index, region) in regions.enumerated() {
                let start = 0x4d5eb0 + index * 64
                sequences[region] = raw[start..<(start + 64)].map(Int.init)
            }
            func floats(at offset: Int, count: Int) -> [Double] {
                (0..<count).map { index in
                    let bits = raw.loadUnaligned(fromByteOffset: offset + index * 4, as: UInt32.self)
                    return Double(Float(bitPattern: UInt32(littleEndian: bits)))
                }
            }
            let tables = Self(sequences: sequences, wind: floats(at: 0x4d5e50, count: 23),
                              xFactors: floats(at: 0x4d38c8, count: 8), yFactors: floats(at: 0x4d38e8, count: 8),
                              gusts: floats(at: 0x4d6038, count: 16), directions: floats(at: 0x4d5ff8, count: 16))
            return tables.isValid ? tables : nil
        }
    }

    /// Reopening uses the same identity check on the small independently
    /// serialised values, without retaining the executable in the installation.
    var isValid: Bool {
        guard sequences.count == Self.regions.count, wind.count == 23,
              xFactors.count == 8, yFactors.count == 8 else { return false }
        var canonical = Data()
        for region in Self.regions {
            guard let sequence = sequences[region], sequence.count == 64,
                  sequence.allSatisfy({ (0..<23).contains($0) }) else { return false }
            canonical.append(contentsOf: sequence.map(UInt8.init))
        }
        for value in wind + xFactors + yFactors {
            let original = Float(value)
            guard original.isFinite, Double(original) == value else { return false }
            withUnsafeBytes(of: original.bitPattern.littleEndian) { canonical.append(contentsOf: $0) }
        }
        return Self.digest(canonical) == Self.tableDigest &&
            ((gusts == nil && directions == nil) || hasWindDirection)
    }

    var hasWindDirection: Bool {
        guard let gusts, let directions, gusts.count == 16, directions.count == 16 else { return false }
        var canonical=Data()
        for value in directions+gusts {
            let original=Float(value)
            guard original.isFinite,Double(original)==value else{return false}
            withUnsafeBytes(of:original.bitPattern.littleEndian){canonical.append(contentsOf:$0)}
        }
        return Self.digest(canonical)==Self.windDirectionDigest
    }

    func sharesBase(with other:Self)->Bool {
        sequences==other.sequences && wind==other.wind && xFactors==other.xFactors && yFactors==other.yFactors
    }
}
