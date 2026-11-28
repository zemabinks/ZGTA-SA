// SPDX-License-Identifier: AGPL-3.0-only
import CoreGraphics
import Foundation

enum NativeOriginalGameplayHUD {
    struct Metrics { let widths:[Int], fixed:Int, space:Int }
    struct Assets {
        let font1:CGImage, font2:CGImage, metrics1:Metrics, metrics2:Metrics
        let sprites:[String:CGImage]
    }
    enum Failure:Error { case invalid }
    static let filename="original-hud"
    static let maximumBytes=4*1024*1024

    static func prepare(fontData:Data,fonts:Data,hud:Data)throws->Data {
        guard (1...65536).contains(fontData.count),!fonts.isEmpty,!hud.isEmpty,
              fontData.count+fonts.count+hud.count<=maximumBytes-16 else {throw Failure.invalid}
        var payload=Data("HUD1".utf8)
        for bytes in [fontData,fonts,hud] {
            var n=UInt32(bytes.count).littleEndian
            withUnsafeBytes(of:&n){payload.append(contentsOf:$0)}
        }
        payload.append(fontData);payload.append(fonts);payload.append(hud)
        _ = try decode(payload)
        return payload
    }
    static func decode(_ payload:Data)throws->Assets {
        guard (16...maximumBytes).contains(payload.count),payload.starts(with:Data("HUD1".utf8)) else {throw Failure.invalid}
        func size(_ at:Int)->Int {payload.withUnsafeBytes{Int(UInt32(littleEndian:$0.loadUnaligned(fromByteOffset:at,as:UInt32.self)))}}
        let a=size(4),b=size(8),c=size(12)
        guard (1...65536).contains(a),b>0,c>0,a+b+c+16==payload.count else {throw Failure.invalid}
        let tables=try metrics(Data(payload[16..<16+a]))
        var limits=NativeRenderWareTXD.Limits.default
        limits.maximumDecodedBytes=8<<20;limits.maximumTextureCount=128;limits.maximumDimension=1024
        func images(_ data:Data,white:Bool)throws->[String:CGImage] {
            let dictionary=try NativeRenderWareTXD.decode(data,limits:limits)
            var result:[String:CGImage]=[:]
            for texture in dictionary.textures {
                let name=texture.lookupName
                guard !name.isEmpty,result[name]==nil,let level=texture.mipLevels.first,var rgba=level.rgba8,
                      rgba.count==level.width*level.height*4 else {throw Failure.invalid}
                if white {
                    guard ["font1","font2"].contains(name),level.width==512,level.height==512 else {throw Failure.invalid}
                    rgba.withUnsafeMutableBytes { (buffer:UnsafeMutableRawBufferPointer) in
                        for i in stride(from:0,to:buffer.count,by:4) {buffer[i]=255;buffer[i+1]=255;buffer[i+2]=255}
                    }
                }
                result[name] = try image(rgba, width: level.width, height: level.height)
            }
            return result
        }
        let fonts=try images(Data(payload[16+a..<16+a+b]),white:true)
        var sprites=try images(Data(payload[(16+a+b)...]),white:false)
        guard let one=fonts["font1"],let two=fonts["font2"],let first=tables[1],let second=tables[0],
              let disc=sprites["radardisc"],sprites["fist"] != nil,sprites["radar_centre"] != nil else {throw Failure.invalid}
        sprites["radar_rim"] = try radarRim(from: disc)
        if let property = sprites["radar_propertyg"] {
            sprites["radar_propertyowned"] = try ownedProperty(from: property)
        }
        return .init(font1:one,font2:two,metrics1:first,metrics2:second,sprites:sprites)
    }
    static func image(_ rgba: Data, width: Int, height: Int) throws -> CGImage {
        guard rgba.count == width * height * 4, let provider = CGDataProvider(data: rgba as CFData),
              let color = CGColorSpace(name: CGColorSpace.sRGB),
              let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                                  bytesPerRow: width * 4, space: color,
                                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
                                  provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        else { throw Failure.invalid }
        return image
    }

    private static func radarRim(from quarter: CGImage) throws -> CGImage {
        let side = quarter.width
        guard (1...256).contains(side), quarter.height == side,
              let bytes = quarter.dataProvider?.data as Data?, bytes.count == 4 * side * side else { throw Failure.invalid }
        let width = side * 2
        var rgba = Data(count: 4 * width * width)
        bytes.withUnsafeBytes { source in
            rgba.withUnsafeMutableBytes { output in
                for y in 0..<width {
                    let row = min(y, width - 1 - y) * side
                    for x in 0..<width {
                        let from = 4 * (row + min(x, width - 1 - x))
                        let to = 4 * (y * width + x)
                        output.storeBytes(of: source.loadUnaligned(fromByteOffset: from, as: UInt32.self),
                                          toByteOffset: to, as: UInt32.self)
                    }
                }
            }
        }
        return try image(rgba, width: width, height: width)
    }

    private static func ownedProperty(from original: CGImage) throws -> CGImage {
        guard let source = original.dataProvider?.data, let pixels = CFDataGetBytePtr(source) else { throw Failure.invalid }
        // The cached CGDataProvider retains its CFData storage. Make a separate
        // buffer before tinting so the original green marker stays usable too.
        var rgba = Data(bytes: pixels, count: CFDataGetLength(source))
        rgba.withUnsafeMutableBytes { (bytes: UnsafeMutableRawBufferPointer) in
            for i in stride(from: 0, to: bytes.count, by: 4) {
                let value = Float(max(bytes[i], bytes[i + 1], bytes[i + 2]))
                if value > 40, bytes[i + 3] > 0 {
                    for (channel, tint) in [74, 144, 226].enumerated() {
                        bytes[i + channel] = UInt8(min(255, (value * Float(tint) / 174).rounded(.toNearestOrEven)))
                    }
                }
            }
        }
        return try image(rgba, width: original.width, height: original.height)
    }

    private static func metrics(_ bytes:Data)throws->[Int:Metrics] {
        var id:Int?,total:Int?,tag="",values:[Int:[String:[Int]]]=[:]
        // Retail comments include Windows-codepage characters. The tokens
        // preceding the comment are ASCII, independent of the comment encoding.
        for raw in bytes.split(separator:10) {
            let part=raw.prefix(while:{$0 != 35})
            guard let text=String(bytes:part,encoding:.ascii) else {throw Failure.invalid}
            let line=text.trimmingCharacters(in:.whitespacesAndNewlines)
            if line.isEmpty {continue}
            if line.hasPrefix("[") {tag=line;continue}
            let tokens=line.split(whereSeparator:\.isWhitespace)
            let numbers=tokens.compactMap{Int($0)}
            guard numbers.count==tokens.count,numbers.allSatisfy({(0...255).contains($0)}) else {throw Failure.invalid}
            switch tag {
            case "[TOTAL_FONTS]":guard total==nil,numbers==[2] else {throw Failure.invalid};total=2
            case "[FONT_ID]":
                guard numbers.count==1,[0,1].contains(numbers[0]),values[numbers[0]]==nil else {throw Failure.invalid}
                id=numbers[0];values[numbers[0]]=[:]
            case "[PROP]","[UNPROP]","[REPLACEMENT_SPACE_CHAR]":
                guard let id else {throw Failure.invalid}
                values[id,default:[:]][tag,default:[]]+=numbers
            default:throw Failure.invalid
            }
        }
        guard total==2,values.count==2 else {throw Failure.invalid}
        return try values.mapValues { table in
            guard let widths=table["[PROP]"],widths.count==208,let fixed=table["[UNPROP]"],fixed.count==1,
                  let space=table["[REPLACEMENT_SPACE_CHAR]"],space.count==1 else {throw Failure.invalid}
            return Metrics(widths:widths,fixed:fixed[0],space:space[0])
        }
    }
}
