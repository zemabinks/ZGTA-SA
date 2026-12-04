// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

/// The standard handling rows and supported class extensions from the original PC handling.cfg.
struct NativeOriginalVehicleHandling {
    enum Failure: Error { case invalidTable, missingIdentifier, invalidRow, duplicateIdentifier }

    let row: String
    private(set) var values: [String: Any]
    let animationGroup: Int?
    private(set) var doorTiming: DoorTiming?

    static let personalFileLimit = 256 * 1024

    /// Mod Loader configurations can contain only the rows they replace.
    /// Class-specific and animation records stay owned by the installation.
    static func personalBaseRows(_ table: Data) throws -> [String: Self] {
        guard (1...personalFileLimit).contains(table.count),
              let text = String(data: table, encoding: .ascii) else { throw Failure.invalidTable }
        var result: [String: Self] = [:]
        for line in text.split(whereSeparator: \.isNewline) {
            let content = line.prefix { $0 != ";" }
            guard let name = content.split(maxSplits: 1, whereSeparator: \.isWhitespace).first,
                  let first = name.first, !"!%$^".contains(first) else { continue }
            let identifier = name.lowercased()
            guard isPersonalIdentifier(identifier), result.count < 512 else { throw Failure.invalidRow }
            guard result[identifier] == nil else { throw Failure.duplicateIdentifier }
            let handling = try Self(row: String(content), identifier: identifier)
            guard handling.hasStablePersonalValues else { throw Failure.invalidRow }
            result[identifier] = handling
        }
        guard !result.isEmpty else { throw Failure.invalidTable }
        return result
    }

    static func isPersonalIdentifier(_ name: String) -> Bool {
        (1...32).contains(name.utf8.count) && name.utf8.allSatisfy {
            (97...122).contains($0) || (48...57).contains($0) || $0 == 95
        }
    }

    private var hasStablePersonalValues: Bool {
        let limits: [(String, ClosedRange<Double>)] = [
            ("mass", 1...250_000), ("turnMass", 1...10_000_000), ("drag", 0...1_000),
            ("comX", -10...10), ("comY", -10...10), ("comZ", -10...10), ("submerged", 1...200),
            ("traction", -10...20), ("loss", 0...200), ("bias", 0...1), ("acceleration", 0...1_000),
            ("inertia", 1...1_000), ("brakes", 0...100), ("brakeBias", 0...1), ("lock", 0...90),
            ("springs", 0.05...50), ("damping", 0...50), ("highSpeedDamping", 0...100),
            ("upper", -5...20), ("lower", -10...20), ("suspBias", 0...5), ("antiDive", 0...10),
            ("collisionDamage", 0...10),
        ]
        return limits.allSatisfy { name, range in
            guard let value = values[name] as? Double else { return false }
            return range.contains(value)
        }
    }

    /// Retain the installed model flags and animation bindings. Numerical
    /// values are checked again against the actual vehicle in the world loader.
    func applyingPersonalDrivingValues(from replacement: Self) -> Self {
        var handling = self
        for (key, value) in replacement.values where key != "modelFlags" && key != "seatOffset" {
            handling.values[key] = value
        }
        return handling
    }

    struct DoorTiming {
        let getIn: Double, getOut: Double
        let openOut: [Double], closeIn: [Double], openIn: [Double], closeOut: [Double]
        let flags: Int

        init(_ fields: [Substring]) throws {
            guard fields.count == 36, let entry = Double(fields[22]), entry.isFinite,
                  let exit = Double(fields[24]), exit.isFinite, let bits = UInt32(fields[35]) else {
                throw Failure.invalidRow
            }
            func interval(_ start: Int) throws -> [Double] {
                guard let a = Double(fields[start]), let b = Double(fields[start + 1]),
                      a >= 0, a <= b, b <= 1 else { throw Failure.invalidRow }
                return [a, b]
            }
            getIn = entry
            getOut = exit
            flags = Int(bits)
            openOut = try interval(27)
            closeIn = try interval(29)
            openIn = try interval(31)
            closeOut = try interval(33)
        }
    }

    /// The separate ! record used by bicycles and motorcycles. The native
    /// solver consumes lean and pitch thresholds in its working units.
    static func bicycleParameters(table: Data, identifier: String) throws -> [String: Double] {
        guard (1...2_097_152).contains(table.count), let text = String(data: table, encoding: .ascii),
              (1...32).contains(identifier.utf8.count) else { throw Failure.invalidTable }
        var record: [Substring]?
        for line in text.split(whereSeparator: \.isNewline) {
            let fields = line.prefix { $0 != ";" }.split(whereSeparator: \.isWhitespace)
            guard fields.count >= 2, fields[0] == "!", fields[1].caseInsensitiveCompare(identifier) == .orderedSame else { continue }
            guard record == nil else { throw Failure.duplicateIdentifier }
            record = Array(fields.dropFirst(2))
        }
        guard let record else { throw Failure.missingIdentifier }
        let columns = ["leanFwdCom", "leanFwdForce", "leanBakCom", "leanBakForce", "maxLean",
                       "fullAnimLean", "desLean", "speedSteer", "slipSteer", "noPlayerComZ",
                       "wheelieAng", "stoppieAng", "wheelieSteer", "wheelieStab", "stoppieStab"]
        guard record.count == columns.count else { throw Failure.invalidRow }
        var parameters: [String: Double] = [:]
        for (name, field) in zip(columns, record) {
            guard let number = Double(field), number.isFinite, abs(number) <= 10_000 else { throw Failure.invalidRow }
            switch name {
            case "maxLean", "wheelieAng", "stoppieAng", "fullAnimLean":
                guard (-90...90).contains(number) else { throw Failure.invalidRow }
                let angle = number * .pi / 180
                parameters[name] = name == "fullAnimLean" ? angle : sin(angle)
            default:
                parameters[name] = number
            }
        }
        return parameters
    }

    static func boatParameters(table: Data, identifier: String) throws -> [String: Any] {
        guard (1...2_097_152).contains(table.count), let text = String(data: table, encoding: .ascii),
              (1...32).contains(identifier.utf8.count) else { throw Failure.invalidTable }
        var record: [Double]?
        for line in text.split(whereSeparator: \.isNewline) {
            let fields = line.prefix { $0 != ";" }.split(whereSeparator: \.isWhitespace)
            guard fields.count >= 2, fields[0] == "%", fields[1].caseInsensitiveCompare(identifier) == .orderedSame else { continue }
            guard record == nil else { throw Failure.duplicateIdentifier }
            let values = fields.dropFirst(2).compactMap { Double($0) }
            guard fields.count == 16, values.count == 14,
                  values.allSatisfy({ $0.isFinite && abs($0) <= 10_000 }),
                  values[7..<13].allSatisfy({ (0...1).contains($0) }) else { throw Failure.invalidRow }
            record = values
        }
        guard let values = record else { throw Failure.missingIdentifier }
        return ["thrustY": values[0], "thrustZ": values[1], "thrustAppZ": values[2],
                "aqPlaneForce": values[3], "aqPlaneLimit": values[4], "aqPlaneOffset": values[5],
                "waveAudio": values[6], "moveRes": Array(values[7..<10]), "turnRes": Array(values[10..<13]),
                "behindCam": values[13]]
    }

    static func flightParameters(table: Data, identifier: String) throws -> [String: Any] {
        guard (1...2_097_152).contains(table.count), let text = String(data: table, encoding: .ascii),
              (1...32).contains(identifier.utf8.count) else { throw Failure.invalidTable }
        var record: [Double]?
        for line in text.split(whereSeparator: \.isNewline) {
            let fields = line.prefix { $0 != ";" }.split(whereSeparator: \.isWhitespace)
            guard fields.count >= 2, fields[0] == "$", fields[1].caseInsensitiveCompare(identifier) == .orderedSame else { continue }
            guard record == nil else { throw Failure.duplicateIdentifier }
            let values = fields.dropFirst(2).enumerated().compactMap { column, text -> Double? in
                // The PC RCRAIDER flight row spells its wind multiplier “0.1s”.
                if column == 13, text == "0.1s", identifier.caseInsensitiveCompare("RCRAIDER") == .orderedSame { return 0.1 }
                return Double(text)
            }
            guard fields.count == 23, values.count == 21,
                  values.allSatisfy({ $0.isFinite && abs($0) <= 10_000 }),
                  values[15..<18].allSatisfy({ (0...1).contains($0) }),
                  values[18..<21].allSatisfy({ $0 >= 0 }) else { throw Failure.invalidRow }
            record = values
        }
        guard let values = record else { throw Failure.missingIdentifier }
        let columns = ["thrust", "thrustFallOff", "yaw", "yawStab", "sideSlip",
                       "roll", "rollStab", "pitch", "pitchStab", "formLift", "attackLift",
                       "gearUpR", "gearDownL", "windMult", "moveRes"]
        var result: [String: Any] = [:]
        for (name, number) in zip(columns, values) { result[name] = number }
        result["turnRes"] = Array(values[15..<18])
        result["speedRes"] = Array(values[18..<21])
        return result
    }

    init(table: Data, identifier: String) throws {
        guard (1...2_097_152).contains(table.count), let text = String(data: table, encoding: .ascii),
              (1...32).contains(identifier.utf8.count) else { throw Failure.invalidTable }
        var match: Substring?
        var animationRows: [Substring] = []
        for line in text.split(whereSeparator: \.isNewline) {
            let content = line.prefix(while: { $0 != ";" })
            if content.drop(while: \.isWhitespace).first == "^" {
                animationRows.append(content)
                continue
            }
            guard let first = content.split(maxSplits: 1, whereSeparator: \.isWhitespace).first,
                  first.caseInsensitiveCompare(identifier) == .orderedSame else { continue }
            guard match == nil else { throw Failure.duplicateIdentifier }
            match = content
        }
        guard let match else { throw Failure.missingIdentifier }
        try self.init(row: String(match), identifier: identifier)
        if let animationGroup {
            for animation in animationRows {
                let fields = animation.split(whereSeparator: \.isWhitespace)
                guard fields.count >= 2, Int(fields[1]) == animationGroup else { continue }
                guard doorTiming == nil else { throw Failure.duplicateIdentifier }
                doorTiming = try DoorTiming(fields)
            }
        }
    }

    init(row: String, identifier: String) throws {
        guard row.utf8.count <= 4096 else { throw Failure.invalidRow }
        let field = row.split(whereSeparator: \.isWhitespace)
        guard field.count == 36, field[0].caseInsensitiveCompare(identifier) == .orderedSame else { throw Failure.invalidRow }
        var values: [String: Any] = [:]
        let columns = [(1, "mass"), (2, "turnMass"), (3, "drag"), (4, "comX"), (5, "comY"), (6, "comZ"),
                       (7, "submerged"), (8, "traction"), (9, "loss"), (10, "bias"), (11, "gears"), (12, "maxVelocity"),
                       (13, "acceleration"), (14, "inertia"), (17, "brakes"), (18, "brakeBias"), (20, "lock"),
                       (21, "springs"), (22, "damping"), (23, "highSpeedDamping"), (24, "upper"), (25, "lower"),
                       (26, "suspBias"), (27, "antiDive"), (28, "seatOffset"), (29, "collisionDamage")]
        for (index, name) in columns {
            guard let value = Double(field[index]), value.isFinite, abs(value) <= 10_000_000 else { throw Failure.invalidRow }
            values[name] = value
        }
        guard let mass = Double(field[1]), mass > 0, let turnMass = Double(field[2]), turnMass > 0,
              let gears = Int(field[11]), (1...16).contains(gears),
              let velocity = Double(field[12]), (0...2000).contains(velocity),
              let acceleration = Double(field[13]), (0...10_000).contains(acceleration),
              ["4", "F", "R"].contains(String(field[15])), ["P", "D", "E"].contains(String(field[16])),
              ["0", "1"].contains(String(field[19])),
              let modelFlags = UInt64(field[31], radix: 16), let flags = UInt32(field[32], radix: 16),
              (30...35).filter({ $0 != 31 && $0 != 32 }).allSatisfy({ Int(field[$0]) != nil }) else { throw Failure.invalidRow }
        values["drive"] = String(field[15])
        values["electric"] = field[16] == "E"
        values["abs"] = field[19] == "1"
        // The original PC TORNADO row contains a ninth hex digit. The model
        // flags are a 32-bit word, so the high digit cannot select a flag.
        values["modelFlags"] = Int(UInt32(truncatingIfNeeded: modelFlags))
        values["flags"] = Int(flags)
        self.row = field.joined(separator: " ")
        animationGroup = Int(field[35]).flatMap { (0...255).contains($0) ? $0 : nil }
        self.values = values
    }
}

/// Resolves vehicle IDE game-name keys in the original PC English GXT MAIN table.
enum NativeOriginalVehicleLabels {
    enum Failure: Error, Equatable {
        case invalidHeader, invalidDirectory, missingMain, invalidMain, invalidStringOffset, duplicateKey
    }

    static func labels(table: Data, keys: Set<String>) throws -> [String: String] {
        var requested: [UInt32: [String]] = [:]
        for key in keys {
            if let hash = hash(key) {
                requested[hash, default: []].append(key)
            }
        }

        return try table.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) -> [String: String] in
            func word(at offset: Int) -> UInt32 {
                UInt32(littleEndian: bytes.loadUnaligned(fromByteOffset: offset, as: UInt32.self))
            }

            func matches(_ text: String, at offset: Int) -> Bool {
                bytes[offset..<(offset + text.utf8.count)].elementsEqual(text.utf8)
            }

            // The first two little-endian fields are version 4 and an encoding width of 8 bits.
            guard bytes.count >= 12, word(at: 0) == 0x0008_0004, matches("TABL", at: 4) else {
                throw Failure.invalidHeader
            }
            let directoryLength = Int(word(at: 8))
            guard directoryLength.isMultiple(of: 12), directoryLength <= bytes.count - 12 else {
                throw Failure.invalidDirectory
            }
            let directoryEnd = 12 + directoryLength
            var sectionOffsets: Set<Int> = []
            var mainOffset: Int?
            for entry in stride(from: 12, to: directoryEnd, by: 12) {
                let offset = Int(word(at: entry + 8))
                guard (directoryEnd..<bytes.count).contains(offset), sectionOffsets.insert(offset).inserted else {
                    throw Failure.invalidDirectory
                }
                if matches("MAIN\0\0\0\0", at: entry) {
                    guard mainOffset == nil else { throw Failure.invalidDirectory }
                    mainOffset = offset
                }
            }
            guard let mainOffset else { throw Failure.missingMain }
            let mainEnd = sectionOffsets.lazy.filter { $0 > mainOffset }.min() ?? bytes.count
            guard mainEnd - mainOffset >= 16, matches("TKEY", at: mainOffset) else {
                throw Failure.invalidMain
            }
            let keyLength = Int(word(at: mainOffset + 4))
            guard keyLength.isMultiple(of: 8), keyLength <= mainEnd - mainOffset - 16 else {
                throw Failure.invalidMain
            }
            let dataHeader = mainOffset + 8 + keyLength
            guard matches("TDAT", at: dataHeader) else { throw Failure.invalidMain }
            let textStart = dataHeader + 8
            let textLength = Int(word(at: dataHeader + 4))
            guard textLength <= mainEnd - textStart else { throw Failure.invalidMain }
            let textEnd = textStart + textLength
            guard textLength == 0 || bytes[textEnd - 1] == 0 else { throw Failure.invalidMain }

            var found: [String: String] = [:]
            var seen: Set<UInt32> = []
            for entry in stride(from: mainOffset + 8, to: dataHeader, by: 8) {
                let relativeOffset = Int(word(at: entry))
                guard relativeOffset < textLength else { throw Failure.invalidStringOffset }
                let start = textStart + relativeOffset
                guard start == textStart || bytes[start - 1] == 0 else { throw Failure.invalidStringOffset }
                let id = word(at: entry + 4)
                guard let matchingKeys = requested[id] else { continue }
                guard seen.insert(id).inserted else { throw Failure.duplicateKey }
                guard let end = bytes[start..<textEnd].firstIndex(of: 0) else { throw Failure.invalidMain }
                let label = bytes[start..<end]
                guard label.allSatisfy({ (0x20...0x7e).contains($0) }),
                      label.contains(where: { $0 != 0x20 }) else { continue }
                let display = String(decoding: label, as: UTF8.self)
                for key in matchingKeys { found[key] = display }
            }
            return found
        }
    }

    private static func hash(_ key: String) -> UInt32? {
        guard (1...8).contains(key.utf8.count) else { return nil }
        // GXT stores the reflected CRC-32 register over the uppercase key, before the final XOR.
        var crc: UInt32 = .max
        for byte in key.utf8 {
            switch byte {
            case 0x61...0x7a:
                crc ^= UInt32(byte - 0x20)
            case 0x21...0x7e:
                crc ^= UInt32(byte)
            default:
                return nil
            }
            for _ in 0..<8 {
                crc = (crc >> 1) ^ (crc & 1 == 0 ? 0 : 0xedb8_8320)
            }
        }
        return crc
    }
}
