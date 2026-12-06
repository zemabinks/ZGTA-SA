// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

/// Bounded, independent reader for owner-supplied original PC FXP version 109.
/// Source filenames are metadata only; this reader never opens those paths.
enum NativeFXP {
    enum Failure: LocalizedError {
        case invalid(Int, String)
        var errorDescription: String? {
            if case let .invalid(line, reason) = self { return "Original effects line \(line): \(reason)" }
            return nil
        }
    }
    struct Curve: Codable { let looped: Bool; let keys: [[Double]] }
    struct Info: Codable { let timeMode: Int?; let curves: [String: Curve] }
    struct NamedInfo: Codable { let name: String; let value: Info }
    struct Emitter: Codable {
        let name: String, matrix: [Double], textures: [String], alpha: Bool, blend: [Int]
        let infos: [NamedInfo], lodStart: Double, lodEnd: Double
    }
    struct System: Codable {
        let length: Double, loopMinimum: Double, loopMaximum: Double, playMode: Int
        let cullDistance: Double, boundingSphere: [Double], emitters: [Emitter]
        let omitTextures: Bool, dictionary: String
    }
    struct Document: Codable {
        let sourceVersion: Int
        let systems: [String: System]
    }
    private struct Line { let number: Int; let text: String }
    private final class Reader {
        let lines: [Line]
        var index = 0, emitters = 0, curves = 0, keys = 0
        init(_ data: Data) throws {
            guard (1...(4 << 20)).contains(data.count), !data.contains(0),
                  let text = String(data: data, encoding: .isoLatin1) else {
                throw Failure.invalid(0, "Invalid text size or encoding.")
            }
            let raw = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
            guard raw.count <= 200_000 else { throw Failure.invalid(0, "Line budget exceeded.") }
            var result: [Line] = []
            for (offset, line) in raw.enumerated() {
                guard line.utf8.count <= 4096 else { throw Failure.invalid(offset + 1, "Line budget exceeded.") }
                let value = line.trimmingCharacters(in: .whitespaces)
                if !value.isEmpty { result.append(.init(number: offset + 1, text: value)) }
            }
            lines = result
        }
        var peek: String? { index < lines.count ? lines[index].text : nil }
        func fail(_ reason: String) -> Failure {
            .invalid(index < lines.count ? lines[index].number : (lines.last?.number ?? 0) + 1, reason)
        }
        func take() throws -> String {
            guard let value = peek else { throw fail("Unexpected end of effects data.") }
            index += 1; return value
        }
        func marker(_ expected: String) throws {
            guard try take() == expected + ":" else { throw fail("Expected " + expected + ".") }
        }
        func field(_ expected: String) throws -> String {
            let line = try take(), prefix = expected + ":"
            guard line.hasPrefix(prefix) else { throw fail("Expected " + expected + ".") }
            return String(line.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
        }
        func integer(_ name: String, _ limits: ClosedRange<Int>) throws -> Int {
            guard let value = Int(try field(name)), limits.contains(value) else { throw fail("Invalid " + name + ".") }
            return value
        }
        func number(_ name: String, nonnegative: Bool = false) throws -> Double {
            guard let value = Double(try field(name)), value.isFinite, abs(value) <= 1e9,
                  !nonnegative || value >= 0 else { throw fail("Invalid " + name + ".") }
            return value
        }
        func numbers(_ name: String, count: Int) throws -> [Double] {
            let parts = try field(name).split(whereSeparator: \.isWhitespace)
            let values = parts.compactMap(Double.init)
            guard parts.count == count, values.count == count, values.allSatisfy({ $0.isFinite && abs($0) <= 1e9 }) else {
                throw fail("Invalid " + name + ".")
            }
            return values
        }
        func name(_ field: String) throws -> String {
            let value = try self.field(field).lowercased()
            guard NativeFXP.validName(value) else { throw fail("Invalid " + field + ".") }
            return value
        }
        func curve() throws -> Curve {
            curves += 1
            guard curves <= 20_000 else { throw fail("Curve budget exceeded.") }
            try marker("FX_INTERP_DATA")
            let looped = try integer("LOOPED", 0...1) == 1
            let count = try integer("NUM_KEYS", 1...4096)
            guard count <= 200_000 - keys else { throw fail("Key budget exceeded.") }
            keys += count
            var result: [[Double]] = [], previous = -Double.infinity
            for _ in 0..<count {
                try marker("FX_KEYFLOAT_DATA")
                let time = try number("TIME", nonnegative: true), value = try number("VAL")
                guard time >= previous else { throw fail("Curve keys are out of order.") }
                previous = time; result.append([time, value])
            }
            return .init(looped: looped, keys: result)
        }
        func info() throws -> (String, Info) {
            let token = try take(), prefix = "FX_INFO_", suffix = "_DATA:"
            guard token.hasPrefix(prefix), token.hasSuffix(suffix) else { throw fail("Expected an effect info block.") }
            let name = String(token.dropFirst(prefix.count).dropLast(suffix.count)).lowercased()
            guard NativeFXP.validName(name) else { throw fail("Invalid effect info name.") }
            var mode: Int?, values: [String: Curve] = [:]
            if peek?.hasPrefix("TIMEMODEPRT:") == true { mode = try integer("TIMEMODEPRT", 0...1) }
            while let next = peek, !next.hasPrefix("FX_INFO_"), !next.hasPrefix("LODSTART:") {
                guard next.hasSuffix(":"), !next.hasPrefix("FX_") else { throw fail("Invalid curve field.") }
                let key = String(try take().dropLast()).lowercased()
                guard NativeFXP.validName(key), values[key] == nil else { throw fail("Invalid or repeated curve field.") }
                values[key] = try curve()
            }
            return (name, .init(timeMode: mode, curves: values))
        }
        func emitter() throws -> Emitter {
            emitters += 1
            guard emitters <= 2048 else { throw fail("Emitter budget exceeded.") }
            try marker("FX_PRIM_EMITTER_DATA"); try marker("FX_PRIM_BASE_DATA")
            let name = try self.name("NAME"), matrix = try numbers("MATRIX", count: 12)
            let textures = try ["TEXTURE", "TEXTURE2", "TEXTURE3", "TEXTURE4"].map { try self.name($0) }
            let alpha = try integer("ALPHAON", 0...1) == 1
            let blend = try [integer("SRCBLENDID", 0...10), integer("DSTBLENDID", 0...10)]
            let count = try integer("NUM_INFOS", 0...64)
            // Original extinguishing emitters contain repeated EMSPEED
            // blocks. Preserve source order instead of discarding a block.
            var infos: [NamedInfo] = []
            for _ in 0..<count {
                let (name, value) = try info()
                infos.append(.init(name: name, value: value))
            }
            let start = try number("LODSTART", nonnegative: true), end = try number("LODEND", nonnegative: true)
            guard end >= start else { throw fail("Invalid effect LOD range.") }
            return .init(name: name, matrix: matrix, textures: textures, alpha: alpha, blend: blend,
                         infos: infos, lodStart: start, lodEnd: end)
        }
    }
    private static func validName(_ value: String) -> Bool {
        (1...64).contains(value.utf8.count) && value.utf8.allSatisfy {
            (97...122).contains($0) || (48...57).contains($0) || $0 == 95
        }
    }
    static func decode(_ data: Data) throws -> Document {
        let input = try Reader(data)
        try input.marker("FX_PROJECT_DATA")
        var systems: [String: System] = [:]
        while input.peek != "FX_PROJECT_DATA_END:" {
            guard systems.count < 512 else { throw input.fail("System budget exceeded.") }
            try input.marker("FX_SYSTEM_DATA")
            guard try input.take() == "109" else { throw input.fail("Unsupported original FXP version.") }
            _ = try input.field("FILENAME")
            let name = try input.name("NAME"), length = try input.number("LENGTH", nonnegative: true)
            let minimum = try input.number("LOOPINTERVALMIN", nonnegative: true)
            // The original exporter labels loop maximum LENGTH as well.
            let maximum = try input.number("LENGTH", nonnegative: true)
            guard maximum >= minimum else { throw input.fail("Invalid effect loop interval.") }
            let mode = try input.integer("PLAYMODE", 0...2), distance = try input.number("CULLDIST", nonnegative: true)
            let sphere = try input.numbers("BOUNDINGSPHERE", count: 4)
            guard sphere[3] >= 0 else { throw input.fail("Invalid effect bounding sphere.") }
            let count = try input.integer("NUM_PRIMS", 1...128)
            let emitters = try (0..<count).map { _ in try input.emitter() }
            let omit = try input.integer("OMITTEXTURES", 0...1) == 1, dictionary = try input.name("TXDNAME")
            let system = System(length: length, loopMinimum: minimum, loopMaximum: maximum, playMode: mode,
                                cullDistance: distance, boundingSphere: sphere, emitters: emitters,
                                omitTextures: omit, dictionary: dictionary)
            guard systems.updateValue(system, forKey: name) == nil else { throw input.fail("Repeated effect system.") }
        }
        try input.marker("FX_PROJECT_DATA_END")
        guard !systems.isEmpty, input.peek == nil else { throw input.fail("Empty project or trailing effects data.") }
        return .init(sourceVersion: 109, systems: systems)
    }
}
