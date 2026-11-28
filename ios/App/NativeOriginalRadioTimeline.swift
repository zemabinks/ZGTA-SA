// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

/// The track lookup identifies recordings within a station, without the game's
/// choice of DJ, advert or intro/outro cues. Use the authored archive order and
/// verified Ogg end granules for a shared, seekable local recording timeline.
struct NativeOriginalRadioTimeline: NativeRadioTimeline {
    typealias Cursor = NativeRadioProgram.Cursor
    typealias Piece = NativeRadioProgram.Piece
    let rate = 32_000
    let station: Int
    let pieces: [Piece]
    let samples: Int

    init(station: Int, recordings: [(id: Int, frames: Int)]) throws {
        guard (0...11).contains(station), (1...20_000).contains(recordings.count) else { throw NativeRadioArchive.Failure.table }
        var total = 0, parts: [Piece] = [], ids = Set<Int>()
        for item in recordings {
            guard item.id >= 0, ids.insert(item.id).inserted, (0...32000*86400).contains(item.frames),
                  item.frames <= Int.max-total else { throw NativeRadioArchive.Failure.range }
            if item.frames == 0 { continue }
            parts.append(.init(id:item.id,kind:"recording",song:-1,at:total,plays:item.frames))
            total += item.frames
        }
        guard !parts.isEmpty else { throw NativeRadioArchive.Failure.table }
        self.station=station;pieces=parts;samples=total
    }

    func at(station: Int, milliseconds: Double) -> Cursor? {
        guard station==self.station, milliseconds.isFinite, (0..<8.64e15).contains(milliseconds) else { return nil }
        let period = Double(samples) / 32
        let clock = milliseconds.truncatingRemainder(dividingBy: period)
        let sample = min(samples-1, Int(floor(clock*32)))
        var low=0, high=pieces.count-1
        while low<high {
            let mid=(low+high+1)/2
            if pieces[mid].at<=sample {low=mid} else {high=mid-1}
        }
        return .init(station:station,day:0,index:low,piece:pieces[low],into:sample-pieces[low].at)
    }

    func after(_ cursor: Cursor) -> Cursor? {
        guard cursor.station == station, pieces.indices.contains(cursor.index) else { return nil }
        let index = (cursor.index+1)%pieces.count
        return .init(station:station,day:0,index:index,piece:pieces[index],into:0)
    }

    /// Inspect at most the identification page header and one maximal Ogg
    /// page at the end. Playback independently validates all pages during decode.
    static func frameCount(in record: NativeRadioArchive.Record, descriptor:Int32) throws -> Int {
        let stream = try NativeRadioArchive.Substream(fileDescriptor:descriptor,record:record)
        defer { stream.close() }
        let head = [UInt8](try stream.read(at:0,maximumBytes:512))
        func u32(_ p: [UInt8], _ i: Int) -> UInt32 {
            UInt32(p[i]) | UInt32(p[i+1]) << 8 | UInt32(p[i+2]) << 16 | UInt32(p[i+3]) << 24
        }
        func signature(_ bytes: [UInt8], _ i: Int) -> Bool {
            bytes[i]==79 && bytes[i+1]==103 && bytes[i+2]==103 && bytes[i+3]==83
        }
        guard head.count >= 28, signature(head,0), head[4]==0, head[5] & 2 != 0 else { throw NativeRadioArchive.Failure.table }
        let ident = 27+Int(head[26])
        guard ident+16<=head.count, head[ident]==1, Array(head[ident+1..<ident+7]) == Array("vorbis".utf8),
              u32(head,ident+7)==0, (1...2).contains(head[ident+11]), u32(head,ident+12)==32_000 else { throw NativeRadioArchive.Failure.table }
        func finalGranule(_ tail: [UInt8]) throws -> Int? {
            guard tail.count>=27 else { throw NativeRadioArchive.Failure.range }
            for i in stride(from:tail.count-27,through:0,by:-1) where signature(tail,i) {
                let parts=Int(tail[i+26]), start=i+27+parts
                guard tail[i+4]==0,tail[i+5]&4 != 0,u32(tail,i+14)==u32(head,14),start<=tail.count else { continue }
                guard tail[i+27..<start].reduce(0,{$0+Int($1)})==tail.count-start else { continue }
                var crc:UInt32=0
                for at in i..<tail.count {
                    let value:UInt8 = (i+22..<i+26).contains(at) ? 0 : tail[at]
                    crc = (crc << 8) ^ crcTable[Int((crc >> 24) ^ UInt32(value))]
                }
                guard crc==u32(tail,i+22) else { throw NativeRadioArchive.Failure.table }
                let low = UInt64(u32(tail,i+6)), high=UInt64(u32(tail,i+10))
                let frames=low | high << 32
                guard frames<=32_000*86_400 else { throw NativeRadioArchive.Failure.range }
                return Int(frames)
            }
            return nil
        }
        // Most retail terminal pages fit within 4 KiB. A full 65,307-byte Ogg
        // page is still accepted without reading 65 KiB for every short cue.
        let limit=Int(min(record.payloadBytes,65_307))
        for count in Set([min(4608,limit),limit]).sorted() {
            let bytes=try stream.read(at:record.payloadBytes-UInt64(count),maximumBytes:count)
            if let frames=try finalGranule(Array(bytes)) {return frames}
        }
        throw NativeRadioArchive.Failure.table
    }
    private static let crcTable: [UInt32] = (0..<256).map { index in
        var value = UInt32(index) << 24
        for _ in 0..<8 { value = value & 0x8000_0000 == 0 ? value << 1 : (value << 1) ^ 0x04c1_1db7 }
        return value
    }
}
