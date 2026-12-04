// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

@main private enum OriginalVehicleLabelSmoke {
    typealias Reader = NativeOriginalVehicleLabels

    static func main() throws {
        // The fixture uses precomputed CRC-32 register values for invented keys.
        let rows: [(UInt32, [UInt8])] = [
            (0x3e51_50d5, Array("E-Clip 2".utf8)),
            (0x3b30_b92c, Array("Blue Comet".utf8)),
            (0x5b11_975e, [0x43, 0xff]),
            (0x3480_f92a, [0x20, 0x20]),
            (0x606c_008b, []),
            (0x2d61_2dae, [0x41, 0x09, 0x42])
        ]
        let keys: Set<String> = ["e-clip_2", "AUTO_01", "auto_01", "MALFORM", "BLANK",
                                 "EMPTY", "CONTROL", "OTHER", "MISSING", "", "clé", " \t"]
        let source = fixture(rows, secondary: true)
        let expected = ["e-clip_2": "E-Clip 2", "AUTO_01": "Blue Comet", "auto_01": "Blue Comet"]
        let labels = try Reader.labels(table: source.data, keys: keys)
        precondition(labels == expected)

        var prefixed = Data(repeating: 0xa5, count: 7)
        prefixed.append(source.data)
        let slicedLabels = try Reader.labels(table: prefixed.dropFirst(7), keys: keys)
        precondition(slicedLabels == expected)
        let empty = try Reader.labels(table: fixture([]).data, keys: keys)
        precondition(empty.isEmpty)

        var broken = source.data
        broken[2] = 16
        rejects(broken, keys, .invalidHeader)
        broken = source.data
        broken[4] = 0
        rejects(broken, keys, .invalidHeader)
        broken = source.data
        overwrite(23, at: 8, in: &broken)
        rejects(broken, keys, .invalidDirectory)
        overwrite(.max, at: 8, in: &broken)
        rejects(broken, keys, .invalidDirectory)
        broken = source.data
        broken[24] = 0
        rejects(broken, keys, .missingMain)
        broken = source.data
        broken.replaceSubrange(12..<20, with: source.data[24..<32])
        rejects(broken, keys, .invalidDirectory)
        broken = source.data
        overwrite(12, at: 32, in: &broken)
        rejects(broken, keys, .invalidDirectory)

        broken = source.data
        broken[source.main] = 0
        rejects(broken, keys, .invalidMain)
        broken = source.data
        overwrite(7, at: source.main + 4, in: &broken)
        rejects(broken, keys, .invalidMain)
        overwrite(.max, at: source.main + 4, in: &broken)
        rejects(broken, keys, .invalidMain)
        let dataHeader = source.main + 8 + rows.count * 8
        broken = source.data
        broken[dataHeader] = 0
        rejects(broken, keys, .invalidMain)
        broken = source.data
        let payloadLength = rows.reduce(0) { $0 + $1.1.count + 1 }
        overwrite(UInt32(payloadLength + 1), at: dataHeader + 4, in: &broken)
        rejects(broken, keys, .invalidMain)
        broken = source.data
        broken[dataHeader + 8 + payloadLength - 1] = 0x41
        rejects(broken, keys, .invalidMain)
        broken = source.data
        overwrite(UInt32(payloadLength), at: source.main + 8, in: &broken)
        rejects(broken, keys, .invalidStringOffset)
        overwrite(1, at: source.main + 8, in: &broken)
        rejects(broken, keys, .invalidStringOffset)
        rejects(fixture(rows + [rows[0]]).data, keys, .duplicateKey)

        let single = fixture(rows).data
        for length in 0..<single.count {
            do {
                _ = try Reader.labels(table: single.prefix(length), keys: keys)
                preconditionFailure("Accepted a file truncated to \(length) bytes")
            } catch is Reader.Failure {}
        }
        print("PASS vehicle label lookup, ASCII filtering, table boundaries, and truncation")

        if CommandLine.arguments.count == 3 {
            try inspect(gxt: CommandLine.arguments[1], ide: CommandLine.arguments[2])
        }
    }

    private static func fixture(_ rows: [(UInt32, [UInt8])], secondary: Bool = false) -> (data: Data, main: Int) {
        let main = section(rows)
        let mainOffset = secondary ? 36 : 24
        var data = Data([4, 0, 8, 0])
        data.append(contentsOf: "TABL".utf8)
        append(secondary ? 24 : 12, to: &data)
        if secondary {
            data.append(contentsOf: "EXTRA\0\0\0".utf8)
            append(UInt32(mainOffset + main.count), to: &data)
        }
        data.append(contentsOf: "MAIN\0\0\0\0".utf8)
        append(UInt32(mainOffset), to: &data)
        data.append(main)
        if secondary {
            data.append(contentsOf: "EXTRA\0\0\0".utf8)
            data.append(section([(0xd1f3_086f, Array("Outside MAIN".utf8))]))
        }
        return (data, mainOffset)
    }

    private static func section(_ rows: [(UInt32, [UInt8])]) -> Data {
        var section = Data("TKEY".utf8)
        var text = Data()
        append(UInt32(rows.count * 8), to: &section)
        for (hash, label) in rows {
            append(UInt32(text.count), to: &section)
            append(hash, to: &section)
            text.append(contentsOf: label)
            text.append(0)
        }
        section.append(contentsOf: "TDAT".utf8)
        append(UInt32(text.count), to: &section)
        section.append(text)
        return section
    }

    private static func append(_ value: UInt32, to target: inout Data) {
        var littleEndian = value.littleEndian
        withUnsafeBytes(of: &littleEndian) { target.append(contentsOf: $0) }
    }

    private static func overwrite(_ value: UInt32, at offset: Int, in target: inout Data) {
        var littleEndian = value.littleEndian
        withUnsafeBytes(of: &littleEndian) { target.replaceSubrange(offset..<(offset + 4), with: $0) }
    }

    private static func rejects(_ table: Data, _ keys: Set<String>, _ failure: Reader.Failure) {
        do {
            _ = try Reader.labels(table: table, keys: keys)
            preconditionFailure("Accepted a malformed fixture")
        } catch {
            precondition(error as? Reader.Failure == failure, "Unexpected failure \(error)")
        }
    }

    private static func inspect(gxt: String, ide: String) throws {
        let table = try Data(contentsOf: URL(fileURLWithPath: gxt), options: .mappedIfSafe)
        let text = String(decoding: try Data(contentsOf: URL(fileURLWithPath: ide)), as: UTF8.self)
        let rows: [String] = text.split(whereSeparator: \.isNewline).compactMap { line in
            let columns = line.prefix { $0 != "#" }.split { $0 == "," || $0.isWhitespace }
            guard columns.count >= 6, let id = Int(columns[0]), (400...611).contains(id) else { return nil }
            return String(columns[5])
        }
        let keys = Set(rows)
        let labels = try Reader.labels(table: table, keys: keys)
        precondition(!labels.isEmpty)
        print("OWNED GXT MAIN matched \(labels.count)/\(keys.count) unique keys, \(rows.filter { labels[$0] != nil }.count)/\(rows.count) rows")
    }
}
