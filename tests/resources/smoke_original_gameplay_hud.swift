// SPDX-License-Identifier: AGPL-3.0-only
import CoreGraphics
import Foundation

@main struct OriginalHUDCheck {
    struct Font: Decodable { let widths: [Int]; let fixed: Int; let space: Int }
    struct Layout: Decodable { let font1: Font; let font2: Font }

    static func main() throws {
        let args = CommandLine.arguments
        guard args.count == 3 else { throw NativeOriginalGameplayHUD.Failure.invalid }
        let sources = URL(fileURLWithPath: args[1], isDirectory: true)
        let reference = URL(fileURLWithPath: args[2], isDirectory: true)
        func file(_ path: String) throws -> Data {
            try Data(contentsOf: sources.appendingPathComponent(path))
        }
        let browser = try JSONDecoder().decode(Layout.self, from: Data(contentsOf: reference.appendingPathComponent("font-layout.json")))
        let fonts = try file("models/fonts.txd")
        let hud = try file("models/hud.txd")
        let bytes = try NativeOriginalGameplayHUD.prepare(fontData: file("data/fonts.dat"), fonts: fonts, hud: hud)
        let actual = try NativeOriginalGameplayHUD.decode(bytes)
        // Read complete bracket-delimited source blocks independently. The PC
        // advances differ from the web port even for several ASCII letters.
        let table = try file("data/fonts.dat")
        let plain = table.split(separator: 10).map { bytes in
            String(decoding: bytes.prefix(while: { $0 != 35 }), as: UTF8.self)
        }.joined(separator: "\n")
        let groups = plain.components(separatedBy: "[FONT_ID]").dropFirst()
        var browserDifferences = 0
        for group in groups {
            let fields = group.components(separatedBy: "[")
            let id = Int(fields[0].trimmingCharacters(in: .whitespacesAndNewlines))!
            let a = id == 1 ? actual.metrics1 : actual.metrics2
            let b = id == 1 ? browser.font1 : browser.font2
            for field in fields.dropFirst() {
                let pair = field.components(separatedBy: "]")
                let values = pair[1].split(whereSeparator: \.isWhitespace).map { Int($0)! }
                switch pair[0] {
                case "PROP": precondition(values.count == 208 && values == a.widths)
                case "UNPROP": precondition(values == [a.fixed])
                case "REPLACEMENT_SPACE_CHAR": precondition(values == [a.space])
                default: fatalError("Unexpected source table")
                }
            }
            browserDifferences += zip(a.widths,b.widths).filter { $0.0 != $0.1 }.count
        }
        precondition(groups.count == 2)
        let sourceFonts = try NativeRenderWareTXD.decode(fonts)
        var alphaTexels = 0
        for (name, bitmap) in [("font1", actual.font1), ("font2", actual.font2)] {
            let source = sourceFonts.textures.first { $0.lookupName == name }!.mipLevels[0].rgba8!
            let cg = bitmap.dataProvider!.data! as Data
            precondition(bitmap.width == 512 && bitmap.height == 512 && cg.count == source.count)
            for i in stride(from: 0, to: source.count, by: 4) {
                precondition(cg[i] == 255 && cg[i+1] == 255 && cg[i+2] == 255 && cg[i+3] == source[i+3])
                if cg[i+3] != 0 { alphaTexels += 1 }
            }
        }
        precondition(alphaTexels > 0 && alphaTexels < 2 * 512 * 512)
        let hudSource = try NativeRenderWareTXD.decode(hud)
        for texture in hudSource.textures {
            let image = actual.sprites[texture.lookupName]!
            let pixels = image.dataProvider!.data! as Data
            precondition(pixels == texture.mipLevels[0].rgba8!, "Modified source sprite: " + texture.lookupName)
        }
        for name in ["radar_rim", "radar_centre", "radar_north", "fist", "sitem16"] {
            precondition(actual.sprites[name] != nil)
        }
        let quarter = actual.sprites["radardisc"]!, rim = actual.sprites["radar_rim"]!
        let corner = quarter.dataProvider!.data! as Data, all = rim.dataProvider!.data! as Data
        precondition(rim.width == quarter.width * 2 && rim.height == quarter.height * 2)
        for y in 0..<quarter.height {
            for x in 0..<quarter.width {
                let i = 4 * (y * quarter.width + x)
                for yy in [y, rim.height - 1 - y] {
                    for xx in [x, rim.width - 1 - x] {
                        let j = 4 * (yy * rim.width + xx)
                        precondition(all[j..<j+4].elementsEqual(corner[i..<i+4]))
                    }
                }
            }
        }
        precondition(actual.sprites["radar_propertyowned"] != nil)
        var invalid = bytes
        invalid[4] = 0
        do { _ = try NativeOriginalGameplayHUD.decode(invalid); fatalError("Accepted an invalid member length") } catch {}
        print("PASS original HUD: 416 exact PC glyph advances (\(browserDifferences) differ from the browser reference), two 512x512 original alpha atlases, \(alphaTexels) nontransparent texels, \(hudSource.textures.count) byte-identical decoded sprites plus four-quadrant rim and owned property marker, \(bytes.count) receipt bytes")
    }
}
