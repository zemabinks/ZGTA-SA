// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

enum NativeOriginalFootSFX {
    struct Library {
        let materials:[Int]
        let samples:[String:NativeOriginalVehicleSFX.Sample]
    }
    typealias Failure = NativeOriginalVehicleSFX.Failure
    static let maximumBytes = 4 * 1024 * 1024
    private static let steps = [0:Array(0...8),1:Array(0...4),2:Array(0...4),3:Array(0...4),
                                4:Array(0...3),5:Array(0...4),6:Array(0...4)]
    private static let splashes = [128:Array(0...4)]
    // surfaud column order: concrete, grass, sand, gravel, wood, water,
    // metal, long grass, tile. Both lengths of grass share the grass bank.
    private static let categories = [0,1,2,3,4,7,6,1,5]

    private static func rows(_ data:Data) throws -> [[Substring]] {
        guard data.count<=128*1024,let text=String(data:data,encoding:.ascii) else {throw Failure("invalid surface table")}
        let records=text.split(whereSeparator: \.isNewline).compactMap { line -> [Substring]? in
            let fields=line.prefix(while:{$0 != "#"}).split(whereSeparator:\.isWhitespace)
            return fields.isEmpty ? nil : fields
        }
        guard !records.isEmpty,records.count<=256 else {throw Failure("invalid material count")}
        return records
    }
    static func prepare(packNames:Data,bankLookup:Data,feet:URL,general:URL,surfaceAudio:Data,surfaceInfo:Data)throws->Data {
        var soundByName:[String:UInt8]=[:]
        for row in try rows(surfaceAudio) {
            guard row.count==10,row[0].utf8.count<=80,row.dropFirst().allSatisfy({$0=="0" || $0=="1"}) else {throw Failure("invalid audio flags")}
            let active=row.dropFirst().enumerated().filter{$0.element=="1"}.map(\.offset)
            guard active.count<=1,soundByName.updateValue(UInt8(active.first.map{categories[$0]} ?? 0),forKey:row[0].uppercased())==nil else {throw Failure("ambiguous surface audio identity")}
        }
        var materials:[UInt8]=[],names=Set<String>()
        for row in try rows(surfaceInfo) {
            let name=row[0].uppercased()
            guard row.count>=2,names.insert(name).inserted,let category=soundByName[name] else {throw Failure("surface audio missing or duplicated for "+name)}
            materials.append(category)
        }
        guard names.count==soundByName.count else {throw Failure("unmatched surface names")}
        let foot=try NativeOriginalVehicleSFX.preparePack(packNames:packNames,bankLookup:bankLookup,url:feet,pack:"FEET",signature:"FET1",selected:steps)
        let water=try NativeOriginalVehicleSFX.preparePack(packNames:packNames,bankLookup:bankLookup,url:general,pack:"GENRL",signature:"SPL1",selected:splashes)
        var payload=Data("FST1".utf8)
        for n in [materials.count,foot.count,water.count] {
            var value=UInt32(n).littleEndian;withUnsafeBytes(of:&value){payload.append(contentsOf:$0)}
        }
        payload.append(contentsOf:materials);payload.append(foot);payload.append(water)
        guard payload.count<=maximumBytes else {throw Failure("footstep installation exceeds its size bound")}
        return payload
    }
    static func decode(_ payload:Data)throws->Library {
        guard (16...maximumBytes).contains(payload.count),payload.starts(with:Data("FST1".utf8)) else {throw Failure("invalid footstep receipt")}
        func number(_ at:Int)->Int {payload.withUnsafeBytes{Int(UInt32(littleEndian:$0.loadUnaligned(fromByteOffset:at,as:UInt32.self)))}}
        let count=number(4),footSize=number(8),waterSize=number(12)
        guard (1...256).contains(count),footSize>0,waterSize>0,16+count+footSize+waterSize==payload.count else {throw Failure("invalid footstep subpack sizes")}
        let materials=payload[16..<16+count].map(Int.init)
        guard materials.allSatisfy({(0...7).contains($0)}) else {throw Failure("invalid footstep material")}
        let split=16+count+footSize
        let foot=try NativeOriginalVehicleSFX.decodePack(Data(payload[16+count..<split]),signature:"FET1",selected:steps)
        let water=try NativeOriginalVehicleSFX.decodePack(Data(payload[split...]),signature:"SPL1",selected:splashes)
        return Library(materials:materials,samples:foot.samples.merging(water.samples){a,_ in a})
    }
}
