// SPDX-License-Identifier: AGPL-3.0-only
import CryptoKit
import Foundation
import Darwin

/// Reads the PC sound bank table and its uncompressed, signed 16-bit mono samples.
/// Bank/slot IDs below are the supported cars' independently observed audio routing.
enum NativeOriginalVehicleSFX {
    /// Data-only compatibility with a locally supplied PC executable. Nothing
    /// is executed or decrypted. Unknown executable layouts stay unsupported.
    struct PCRouting {
        struct Record: Equatable {
            let kind: Int, playerBank: Int, dummyBank: Int
            let bass: Int, bassFactor: Float, enginePitch: Float
            let horn: Int, hornPitch: Float, door: Int, upgrade: Int
            let radio: Int, radioType: Int, nameType: Int, volumeDB: Float
        }
        struct Layout {
            let executableSHA256: String, tableSHA256: String
            let tableAddress: UInt32
        }
        // Identity of the inspected, user-supplied disc installation. Its
        // wrapping is untouched; this does not assert pristine US runtime parity.
        static let supported = [Layout(
            executableSHA256: "8c609f108ad737deffbd0d17c702f5974d290c4379de742277b809f80350da1c",
            tableSHA256: "5865e9d3a0048ea30c9a83bc3e188702d30bff5353effd6960a1e1733f0e155e",
            tableAddress: 0x860AF0)]
        let sourceSHA256: String
        let records: [Int: Record]
        let originalTable: Data
        static let recordBytes = 36, modelCount = 212

        static func isOriginalExecutablePath(_ path: String) -> Bool {
            ["gta_sa.exe", "gta sa executable/gta_sa.exe"].contains(path.lowercased())
        }

        static func read(executable data: Data) throws -> Self {
            guard data.count <= 32 << 20 else { throw Failure("PC audio routing executable is too large") }
            let hash = digest(data)
            guard let layout = supported.first(where: { $0.executableSHA256 == hash }) else {
                throw Failure("this PC executable audio layout has not been verified")
            }
            return try read(executable: data, layout: layout)
        }

        /// Explicit layouts are supplied by compatibility code, never by an
        /// imported executable or its resources. Also permits authored fixtures.
        static func read(executable data: Data, layout: Layout) throws -> Self {
            guard (64...(32 << 20)).contains(data.count), digest(data) == layout.executableSHA256,
                  try get(data, 0, UInt16.self) == 0x5A4D else { throw Failure("invalid PC audio executable identity") }
            let pe = Int(try get(data, 0x3C, UInt32.self))
            guard pe >= 64, pe <= data.count - 24,
                  try get(data, pe, UInt32.self) == 0x4550,
                  try get(data, pe + 4, UInt16.self) == 0x14C else { throw Failure("PC audio routing requires a PE32 x86 image") }
            let count = Int(try get(data, pe + 6, UInt16.self))
            let optional = Int(try get(data, pe + 20, UInt16.self)), at = pe + 24
            guard (1...96).contains(count), optional >= 96, optional <= data.count - at,
                  try get(data, at, UInt16.self) == 0x10B else { throw Failure("invalid PC executable headers") }
            let imageBase = try get(data, at + 28, UInt32.self)
            guard layout.tableAddress >= imageBase else { throw Failure("PC audio table precedes image") }
            let rva = UInt64(layout.tableAddress - imageBase), bytes = recordBytes * modelCount
            let sections = at + optional
            guard count <= (data.count - sections) / 40 else { throw Failure("truncated PC section directory") }
            var matches: [Int] = []
            for index in 0..<count {
                let section = sections + index * 40
                let start = UInt64(try get(data, section + 12, UInt32.self))
                let rawBytes = UInt64(try get(data, section + 16, UInt32.self))
                let file = UInt64(try get(data, section + 20, UInt32.self))
                guard file <= UInt64(data.count), rawBytes <= UInt64(data.count) - file else {
                    throw Failure("PC section exceeds executable")
                }
                if rva >= start, rva - start < rawBytes {
                    guard UInt64(bytes) <= rawBytes - (rva - start) else { throw Failure("PC audio table crosses a section") }
                    let name = data.subdata(in: section..<section+8).prefix { $0 != 0 }
                    guard name.elementsEqual(Data(".rdata".utf8)) else { throw Failure("PC audio table is outside verified read-only data") }
                    matches.append(Int(file + rva - start))
                }
            }
            guard matches.count == 1, let offset = matches.first else { throw Failure("missing or ambiguous PC audio table mapping") }
            let table = data.subdata(in: offset..<offset+bytes)
            guard digest(table) == layout.tableSHA256 else { throw Failure("PC audio table identity changed") }
            return try decode(table: table, sourceSHA256: layout.executableSHA256)
        }

        static func decode(table: Data, sourceSHA256: String) throws -> Self {
            guard table.count == recordBytes * modelCount,
                  sourceSHA256.utf8.count == 64, sourceSHA256.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }) else {
                throw Failure("invalid PC audio table size or identity")
            }
            func real(_ at: Int) throws -> Float { Float(bitPattern: try get(table, at, UInt32.self)) }
            var records: [Int: Record] = [:]
            for model in 400...611 {
                let at = (model - 400) * recordBytes
                let row = try Record(kind: Int(table[at]), playerBank: Int(get(table, at+2, Int16.self)), dummyBank: Int(get(table, at+4, Int16.self)),
                    bass: Int(table[at+6]), bassFactor: real(at+8), enginePitch: real(at+12),
                    horn: Int(get(table, at+16, Int8.self)), hornPitch: real(at+20), door: Int(table[at+24]), upgrade: Int(table[at+25]),
                    radio: Int(get(table, at+26, Int8.self)), radioType: Int(table[at+27]), nameType: Int(table[at+28]), volumeDB: real(at+32))
                guard (0...10).contains(row.kind), (-1...4095).contains(row.playerBank), (-1...4095).contains(row.dummyBank),
                      (0...2).contains(row.bass), row.bassFactor.isFinite, (0...4).contains(row.bassFactor),
                      row.enginePitch.isFinite, row.enginePitch > 0, row.enginePitch <= 4,
                      (-1...9).contains(row.horn), row.hornPitch.isFinite, row.hornPitch > 0, row.hornPitch <= 4,
                      row.volumeDB.isFinite, (-32...32).contains(row.volumeDB), (0...2).contains(row.upgrade),
                      (-1...13).contains(row.radio) else { throw Failure("invalid PC vehicle audio record") }
                records[model] = row
            }
            return Self(sourceSHA256: sourceSHA256, records: records, originalTable: table)
        }
        private static func digest(_ data: Data) -> String {
            SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        }
        var roadVoices: [Int: Voice] {
            voices(kinds: [0, 1])
        }
        var trainVoices: [Int: TrainVoice] {
            records.reduce(into: [:]) { result, item in
                let (model, row) = item
                if row.kind == 8, row.playerBank >= 0, row.dummyBank >= 0 {
                    result[model] = TrainVoice(brakes: row.playerBank, engine: row.dummyBank)
                }
            }
        }
        // VSFB used the earlier selection. Keep its exact sample directory
        // readable while new conversions include the PC motorcycle type (1).
        var legacyRoadVoices: [Int: Voice] {
            voices(kinds: [0, 9])
        }
        private func voices(kinds: Set<Int>) -> [Int: Voice] {
            var result: [Int: Voice] = [:]
            for (model, row) in records where kinds.contains(row.kind) && specialVoices[model] == nil {
                guard row.playerBank >= 0, row.dummyBank >= 0 else { continue }
                result[model] = Voice(runUp: row.playerBank, idle: row.dummyBank, horn: row.horn, hornPitch: Double(row.hornPitch),
                                      enginePitch: Double(row.enginePitch), gainDB: Double(row.volumeDB))
            }
            return result
        }
    }
    struct Voice {
        let runUp: Int, idle: Int, horn: Int, hornPitch: Double
        var enginePitch: Double = 1
        var gainDB: Double = 0
    }
    struct TrainVoice {
        let brakes: Int, engine: Int
        var samples: [String] { ["\(brakes)_0", "\(brakes)_1", "\(engine)_0", "\(engine)_2"] }
    }
    struct Sample: Equatable {
        let wav: Data, frames: Int, rate: Int, loop: Int
    }
    struct Library {
        let samples: [String:Sample]
        var receiptDigest = Data()
        var sourceTables = Data()
        var format = ""
        var routing: PCRouting?
        var roadVoices: [Int: Voice] { routing?.roadVoices ?? voices }
        var trainVoices: [Int: TrainVoice] { routing?.trainVoices ?? [:] }
    }
    static let currentFormat = "VSFD"

    static func verifiedUpgrade(_ data: Data, for base: Library) throws -> Library {
        let library = try decode(data)
        guard (library.format == currentFormat || ["VSFA", "VSFB", "VSFC"].contains(library.format) && base.format != currentFormat), base.receiptDigest.count == 32,
              library.sourceTables == base.sourceTables,
              base.samples.allSatisfy({ library.samples[$0.key] == $0.value }) else {
            throw Failure("the selected disc does not match the installed original sounds")
        }
        return library
    }

    private static let familySedan = Voice(runUp: 95, idle: 94, horn: 7, hornPitch: 1.122)
    private static let previousVoices = [404: familySedan, 492: familySedan,
        411: Voice(runUp: 38, idle: 37, horn: 8, hornPitch: 1.122),
        420: Voice(runUp: 87, idle: 86, horn: 5, hornPitch: 1.122),
        438: Voice(runUp: 26, idle: 25, horn: 4, hornPitch: 1.059)]
    private static let vsf4Voices = previousVoices.merging([
        445: Voice(runUp: 87, idle: 86, horn: 3, hornPitch: 1),
        467: Voice(runUp: 17, idle: 16, horn: 2, hornPitch: 1),
        560: Voice(runUp: 87, idle: 86, horn: 7, hornPitch: 1.189),
        596: Voice(runUp: 87, idle: 86, horn: 2, hornPitch: 1.059),
    ]) { first, _ in first }
    static let voices = vsf4Voices.merging([
        468: Voice(runUp: 48, idle: 47, horn: 6, hornPitch: 0.891),
    ]) { first, _ in first }
    static let propellerBanks = [460: 120, 476: 53, 511: 134, 512: 120, 513: 53, 553: 134, 593: 120]
    static let helicopterBanks = [417: 12, 425: 12, 447: 104, 469: 104, 487: 85, 488: 85, 497: 85, 548: 12, 563: 12]
    static let jets = [519, 520, 577, 592]
    static let jetSamples = [10, 11, 14, 26]
    static let boatBanks = Dictionary(uniqueKeysWithValues: [430, 446, 452, 453, 454, 472, 473, 484, 493, 595].map { ($0, 21) })
    struct SpecialVoice {
        let kind: String
        let bank: Int
        var horn: Int = -1
        var hornPitch: Double = 1
    }
    static let specialVoices = [
        441: SpecialVoice(kind: "rcCar", bank: 118), 564: SpecialVoice(kind: "rcCar", bank: 112),
        464: SpecialVoice(kind: "rcPlane", bank: 106), 465: SpecialVoice(kind: "rcHeli", bank: 108),
        501: SpecialVoice(kind: "rcHeli", bank: 108), 539: SpecialVoice(kind: "hover", bank: 77),
        457: SpecialVoice(kind: "golf", bank: 63, horn: 1, hornPitch: 1.26)
    ]
    static let sirens = ["wail": "74_10", "yelp": "74_11"]
    // PC UsesSiren/IsLawEnforcementVehicle. Mr Whoopee has its own tune;
    // Rhino is explicitly excluded by UsesSiren.
    static let sirenModels: Set<Int> = [407, 416, 427, 430, 433, 490, 523, 528, 596, 597, 598, 599, 601]
    private static let header = 4 + 400 * 12
    static let maximumBytes = 32 * 1024 * 1024
    private static let legacyVoices = previousVoices.filter { [411, 420, 438].contains($0.key) }
    private static func selections(for vehicles: [Int: Voice]) -> [Int: [Int]] {
        var slots: [Int:Set<Int>] = [:]
        for v in vehicles.values {
            slots[v.runUp,default:[]].formUnion(0...2)
            slots[v.idle,default:[]].formUnion(0...1)
            if v.horn >= 0 { slots[74,default:[]].insert(v.horn) }
        }
        return slots.mapValues { $0.sorted() }
    }
    private static func gameplaySelections(for fleet: [Int: Voice]) -> [Int: Set<Int>] {
        var slots = selections(for: fleet).mapValues(Set.init)
        for shot in NativeOriginalEffectRoutes.weapons.values {
            slots[143, default: []].formUnion(shot.prefix(5).map(Int.init).filter { $0 >= 0 })
        }
        for reload in NativeOriginalEffectRoutes.reloads.values {
            slots[143, default: []].formUnion(reload)
        }
        for sound in NativeOriginalEffectRoutes.streams.values {
            slots[sound.bank, default: []].insert(sound.slot)
        }
        return slots
    }
    private static func extendedSelections(for fleet: [Int: Voice]) -> [Int: [Int]] {
        var slots = gameplaySelections(for: fleet)
        slots[74, default: []].formUnion([10, 11])
        slots[39, default: []].formUnion(20...24)
        slots[28, default: []].formUnion(0...2)
        return slots.mapValues { $0.sorted() }
    }
    private static func selectionsWithBoatsAndAircraft() -> [Int: [Int]] {
        var slots = extendedSelections(for: voices).mapValues(Set.init)
        // VSF6 contains only the original Dodo and Dinghy banks.
        slots[120, default: []].formUnion([0, 1])
        slots[21, default: []].insert(0)
        slots[138, default: []].formUnion([16, 17])
        slots[39, default: []].formUnion([3, 66])
        return slots.mapValues { $0.sorted() }
    }
    private static func fleetSelections() -> [Int: [Int]] {
        var slots = selectionsWithBoatsAndAircraft().mapValues(Set.init)
        for bank in propellerBanks.values { slots[bank, default: []].formUnion([0, 1]) }
        for bank in helicopterBanks.values { slots[bank, default: []].formUnion([0, 1, 3]) }
        slots[138, default: []].insert(3)
        slots[138, default: []].formUnion(jetSamples)
        for voice in specialVoices.values {
            slots[voice.bank, default: []].insert(0)
            if voice.horn >= 0 { slots[74, default: []].insert(voice.horn) }
        }
        return slots.mapValues { $0.sorted() }
    }
    private static func meleeSelections() -> [Int: [Int]] {
        var slots = fleetSelections().mapValues(Set.init)
        slots[143, default: []].insert(NativeOriginalEffectRoutes.defaultMeleeSwing)
        slots[143, default: []].formUnion(NativeOriginalEffectRoutes.meleeSwings.values)
        for impacts in NativeOriginalEffectRoutes.meleeHits.values {
            slots[143, default: []].formUnion(impacts)
        }
        return slots.mapValues { $0.sorted() }
    }
    private static func pickupSelections() -> [Int: [Int]] {
        var slots = meleeSelections().mapValues(Set.init)
        for pair in NativeOriginalEffectRoutes.pickups.values {
            slots[NativeOriginalEffectRoutes.pickupBank, default: []].formUnion(pair)
        }
        return slots.mapValues { $0.sorted() }
    }
    struct Failure: LocalizedError {
        let reason:String
        init(_ reason:String){self.reason=reason}
        var errorDescription:String? { "Original vehicle audio: " + reason }
    }
    private static func minigunSelections() -> [Int: [Int]] {
        var slots = pickupSelections().mapValues(Set.init)
        slots[143, default: []].formUnion(NativeOriginalEffectRoutes.minigunSlots)
        return slots.mapValues { $0.sorted() }
    }

    private static func fleetSelections(using routing: PCRouting, legacy: Bool = false, trains: Bool = true) -> [Int: [Int]] {
        var selected = minigunSelections().mapValues(Set.init)
        for (bank, slots) in selections(for: legacy ? routing.legacyRoadVoices : routing.roadVoices) {
            selected[bank, default: []].formUnion(slots)
        }
        if trains {
            for voice in routing.trainVoices.values {
                selected[voice.brakes, default: []].formUnion([0, 1])
                selected[voice.engine, default: []].formUnion([0, 2])
            }
        }
        return selected.mapValues { $0.sorted() }
    }

    /// Full original road routing is derived locally, never embedded in source.
    /// A separate payload retains all existing effect and special-fleet samples.
    static func prepareFleet(packNames: Data, bankLookup: Data, general: URL, executable: Data) throws -> Data {
        let routing = try PCRouting.read(executable: executable)
        let sounds = try preparePack(packNames: packNames, bankLookup: bankLookup, url: general,
            pack: "GENRL", signature: "VSP1", selected: fleetSelections(using: routing))
        var result = Data(currentFormat.utf8)
        put(UInt32(routing.originalTable.count), in: &result)
        result.append(contentsOf: SHA256.hash(data: executable))
        result.append(routing.originalTable)
        guard result.count + sounds.count <= maximumBytes else { throw Failure("full fleet sound installation exceeds limit") }
        result.append(sounds)
        return result
    }

    private static func get<T: FixedWidthInteger>(_ data:Data,_ offset:Int,_ type:T.Type) throws -> T {
        guard offset>=0,offset<=data.count-MemoryLayout<T>.size else { throw Failure("truncated bank field") }
        return data.withUnsafeBytes { T(littleEndian:$0.loadUnaligned(fromByteOffset:offset,as:T.self)) }
    }
    private static func put<T: FixedWidthInteger>(_ number:T, in data:inout Data) {
        var value=number.littleEndian
        withUnsafeBytes(of:&value) { data.append(contentsOf:$0) }
    }
    static func prepare(packNames: Data, bankLookup: Data, general: URL) throws -> Data {
        do {
            return try preparePack(packNames:packNames,bankLookup:bankLookup,url:general,pack:"GENRL",signature:"VSFA",selected:minigunSelections())
        } catch is Failure {}
        do {
            return try preparePack(packNames:packNames,bankLookup:bankLookup,url:general,pack:"GENRL",signature:"VSF9",selected:pickupSelections())
        } catch is Failure {}
        do {
            return try preparePack(packNames:packNames,bankLookup:bankLookup,url:general,pack:"GENRL",signature:"VSF8",selected:meleeSelections())
        } catch is Failure {}
        do {
            return try preparePack(packNames:packNames,bankLookup:bankLookup,url:general,pack:"GENRL",signature:"VSF7",selected:fleetSelections())
        } catch is Failure {}
        do {
            return try preparePack(packNames:packNames,bankLookup:bankLookup,url:general,pack:"GENRL",signature:"VSF6",selected:selectionsWithBoatsAndAircraft())
        } catch is Failure {}
        do {
            return try preparePack(packNames:packNames,bankLookup:bankLookup,url:general,pack:"GENRL",signature:"VSF5",selected:extendedSelections(for: voices))
        } catch is Failure {}
        do {
            return try preparePack(packNames:packNames,bankLookup:bankLookup,url:general,pack:"GENRL",signature:"VSF4",selected:extendedSelections(for: vsf4Voices))
        } catch is Failure {}
        do {
            return try preparePack(packNames:packNames,bankLookup:bankLookup,url:general,pack:"GENRL",signature:"VSF3",
                                   selected:gameplaySelections(for: previousVoices).mapValues { $0.sorted() })
        } catch is Failure {}
        // Compatible older sources may provide the initial road voices only.
        return try preparePack(packNames:packNames,bankLookup:bankLookup,url:general,pack:"GENRL",signature:"VSF2",selected:selections(for: previousVoices))
    }
    static func preparePack(packNames: Data, bankLookup: Data, url: URL, pack: String,
                            signature: String, selected: [Int:[Int]]) throws -> Data {
        guard !packNames.isEmpty,packNames.count<=52*256,packNames.count%52==0,
              !bankLookup.isEmpty,bankLookup.count<=12*4096,bankLookup.count%12==0 else { throw Failure("invalid pack or bank table size") }
        var generalIndices:[Int]=[]
        for i in 0..<packNames.count/52 {
            let field=packNames[(i*52)..<((i+1)*52)]
            guard let end=field.firstIndex(of:0),let name=String(data:field[..<end],encoding:.ascii) else { throw Failure("unterminated pack name") }
            if name.uppercased()==pack { generalIndices.append(i) }
        }
        guard generalIndices.count==1,let generalIndex=generalIndices.first else { throw Failure(pack+" pack identity is ambiguous or missing") }
        let fd=Darwin.open(url.path,O_RDONLY|O_NOFOLLOW|O_CLOEXEC)
        guard fd>=0 else { throw Failure("cannot open "+pack) }
        defer { Darwin.close(fd) }
        var info=stat()
        guard fstat(fd,&info)==0,info.st_mode&S_IFMT==S_IFREG,info.st_size>0,info.st_size<=64*1024*1024 else { throw Failure("unsupported "+pack+" size or type") }
        let size=Int(info.st_size)
        func read(_ offset:Int,_ count:Int)throws->Data {
            guard offset>=0,count>=0,count<=maximumBytes,offset<=size-count else { throw Failure("bank extends beyond "+pack) }
            var data=Data(count:count)
            try data.withUnsafeMutableBytes { (bytes:UnsafeMutableRawBufferPointer) in
                var done=0
                while done<count {
                    let n=pread(fd,bytes.baseAddress!.advanced(by:done),count-done,off_t(offset+done))
                    if n<0,errno==EINTR {continue}
                    guard n>0 else {throw Failure("short bank read")}
                    done+=n
                }
            }
            return data
        }
        var output=Data(signature.utf8)
        put(UInt32(selected.values.reduce(0){$0+$1.count}),in:&output)
        // A caller's outer receipt hashes this entire derivative and associates
        // it with the selected ISO. These two hashes retain its table identities.
        output.append(contentsOf:SHA256.hash(data:packNames));output.append(contentsOf:SHA256.hash(data:bankLookup))
        for bank in selected.keys.sorted() {
            let row=bank*12
            guard row+12<=bankLookup.count,Int(bankLookup[row])==generalIndex else { throw Failure("required bank is absent from "+pack) }
            let position=Int(try get(bankLookup,row+4,UInt32.self)),bytes=Int(try get(bankLookup,row+8,UInt32.self))
            guard bytes>0,position<=size-header,bytes<=size-position-header else {throw Failure("invalid bank extent")}
            let meta=try read(position,header),count=Int(try get(meta,0,UInt32.self))
            guard (1...400).contains(count) else {throw Failure("invalid bank sample directory")}
            var offsets:[Int]=[]
            for slot in 0..<count {
                let start=Int(try get(meta,4+slot*12,UInt32.self))
                guard start%2==0,start<bytes,offsets.last.map({start>$0}) ?? (start==0) else {throw Failure("overlapping bank samples")}
                offsets.append(start)
            }
            offsets.append(bytes)
            for slot in selected[bank]! {
                guard slot<count else {throw Failure("missing vehicle sample")}
                let entry=4+slot*12,length=offsets[slot+1]-offsets[slot],frames=length/2
                let rate=try get(meta,entry+8,UInt16.self),loop=try get(meta,entry+4,Int32.self)
                guard length%2==0,frames>0,rate>=4000,loop >= -1,Int(loop)<frames,
                      output.count+16+length<=maximumBytes else {throw Failure("invalid sample rate, loop or size")}
                put(UInt16(bank),in:&output);put(UInt16(slot),in:&output)
                put(UInt32(rate),in:&output);put(loop,in:&output);put(UInt32(frames),in:&output)
                output.append(try read(position+header+offsets[slot],length))
            }
        }
        var after=stat()
        guard fstat(fd,&after)==0,after.st_size==info.st_size,after.st_mtimespec.tv_sec==info.st_mtimespec.tv_sec,
              after.st_mtimespec.tv_nsec==info.st_mtimespec.tv_nsec,after.st_ctimespec.tv_sec==info.st_ctimespec.tv_sec,
              after.st_ctimespec.tv_nsec==info.st_ctimespec.tv_nsec else {throw Failure(pack+" changed during conversion")}
        return output
    }
    static func decode(_ data: Data) throws -> Library {
        if ["VSFB", "VSFC", "VSFD"].contains(where: { data.starts(with: Data($0.utf8)) }) {
            let signature = String(decoding: data.prefix(4), as: UTF8.self)
            guard data.count <= maximumBytes, data.count >= 40,
                  try get(data, 4, UInt32.self) == UInt32(PCRouting.recordBytes * PCRouting.modelCount) else { throw Failure("invalid full fleet audio header") }
            let hash = data[8..<40].map { String(format: "%02x", $0) }.joined()
            let split = 40 + PCRouting.recordBytes * PCRouting.modelCount
            guard data.count >= split, let layout = PCRouting.supported.first(where: { $0.executableSHA256 == hash }) else {
                throw Failure("unsupported saved PC audio routing identity")
            }
            let table = data.subdata(in: 40..<split)
            guard SHA256.hash(data: table).map({ String(format: "%02x", $0) }).joined() == layout.tableSHA256 else {
                throw Failure("saved PC audio routing changed")
            }
            let routing = try PCRouting.decode(table: table, sourceSHA256: hash)
            var result = try decodePack(data.subdata(in: split..<data.count), signature: "VSP1", selected: fleetSelections(using: routing, legacy: signature == "VSFB", trains: signature == "VSFD"))
            result.routing = routing
            result.format = signature
            result.receiptDigest = Data(SHA256.hash(data: data))
            return result
        }
        if data.starts(with: Data("VSFA".utf8)) {
            return try decodePack(data, signature: "VSFA", selected: minigunSelections())
        }
        if data.starts(with: Data("VSF9".utf8)) {
            return try decodePack(data, signature: "VSF9", selected: pickupSelections())
        }
        if data.starts(with: Data("VSF8".utf8)) {
            return try decodePack(data, signature: "VSF8", selected: meleeSelections())
        }
        if data.starts(with: Data("VSF7".utf8)) {
            return try decodePack(data, signature: "VSF7", selected: fleetSelections())
        }
        if data.starts(with: Data("VSF6".utf8)) {
            return try decodePack(data, signature: "VSF6", selected: selectionsWithBoatsAndAircraft())
        }
        if data.starts(with: Data("VSF1".utf8)) {
            return try decodePack(data, signature: "VSF1", selected: selections(for: legacyVoices))
        }
        if data.starts(with: Data("VSF3".utf8)) {
            return try decodePack(data, signature: "VSF3", selected: gameplaySelections(for: previousVoices).mapValues { $0.sorted() })
        }
        if data.starts(with: Data("VSF4".utf8)) {
            return try decodePack(data, signature: "VSF4", selected: extendedSelections(for: vsf4Voices))
        }
        if data.starts(with: Data("VSF5".utf8)) {
            return try decodePack(data, signature: "VSF5", selected: extendedSelections(for: voices))
        }
        return try decodePack(data, signature: "VSF2", selected: selections(for: previousVoices))
    }
    static func decodePack(_ data: Data, signature:String, selected:[Int:[Int]]) throws -> Library {
        guard data.count>=72,data.count<=maximumBytes,data.starts(with:Data(signature.utf8)),
              try get(data,4,UInt32.self)==UInt32(selected.values.reduce(0){$0+$1.count}) else {throw Failure("invalid vehicle audio header")}
        var at=72,samples:[String:Sample]=[:]
        for bank in selected.keys.sorted() {
            for slot in selected[bank]! {
                guard try get(data,at,UInt16.self)==bank,try get(data,at+2,UInt16.self)==slot else {throw Failure("unexpected vehicle sample identity")}
                let rate=Int(try get(data,at+4,UInt32.self)),loop=Int(try get(data,at+8,Int32.self)),frames=Int(try get(data,at+12,UInt32.self))
                at+=16
                guard (4000...65535).contains(rate),frames>0,frames<=(data.count-at)/2,
                      loop >= -1, loop<frames else {throw Failure("invalid saved sample bounds")}
                let length=frames*2
                var wav=Data("RIFF".utf8);put(UInt32(36+length),in:&wav)
                wav.append(Data("WAVEfmt ".utf8));put(UInt32(16),in:&wav)
                put(UInt16(1),in:&wav);put(UInt16(1),in:&wav);put(UInt32(rate),in:&wav)
                put(UInt32(rate*2),in:&wav);put(UInt16(2),in:&wav);put(UInt16(16),in:&wav)
                wav.append(Data("data".utf8));put(UInt32(length),in:&wav);wav.append(data[at..<at+length])
                samples["\(bank)_\(slot)"]=Sample(wav:wav,frames:frames,rate:rate,loop:loop)
                at+=length
            }
        }
        guard at==data.count else {throw Failure("unexpected bytes after last sample")}
        return Library(samples:samples, receiptDigest: Data(SHA256.hash(data:data)), sourceTables:data.subdata(in:8..<72), format:signature)
    }
}

/// Playback routing for the existing native effects mixer. Sample contents
/// and loop points come exclusively from the disc's bank and lookup table.
enum NativeOriginalEffectRoutes {
    static let pickupBank = 59
    static let pickups: [String: [Int]] = ["weapon": [27, 28], "goodie": [16, 17]]
    // GENRL weapon-bank identities. These discrete routes are supplementary
    // client observations; exact retail surface/task sound policy is separate.
    static let defaultMeleeSwing = 86
    static let meleeSwings: [Int: Int] = [0: 87, 1: 87, 4: 88, 8: 88, 15: 47]
    static let meleeHits: [Int: [Int]] = [
        0: Array(36...43), 1: [44, 58], 2: [48], 3: [35], 4: [57, 81],
        5: [34, 35], 6: [75], 7: [67], 8: [56], 9: [81],
        10: [50], 11: [50], 12: [50], 13: [50], 14: [54], 15: [46]
    ]
    struct Loop {
        let bank: Int, slot: Int
        let rate: Float, gain: Float
        var sample: String { "\(bank)_\(slot)" }
    }

    static let minigunSlots = [11,12,13,14,15,16,63]
    // Five GENRL bank 143 layers, followed by base pitch, level in dB and
    // pitch for the final layer. A negative layer disables it.
    static let weapons: [Int: [Double]] = [
        22: [52, 53, 6, 7, 8, 1.41421, 0, 1],
        23: [76, 77, 24, 24, -1, 1, -7, 1],
        24: [52, 53, 6, 7, 8, 0.94387, 0, 1],
        25: [73, 74, 21, 22, 23, 1, 0, 1],
        26: [73, 74, 21, 22, 23, 0.7937, 0, 0.93],
        27: [73, 74, 21, 22, 23, 1, 0, 1],
        28: [29, 30, 0, 1, 2, 1, 0, 1],
        29: [29, 30, 17, 18, 2, 1, 0, 1],
        30: [33, 53, 3, 4, 5, 1, 0, 1],
        31: [33, 53, 3, 4, 5, 1, 0, 1],
        32: [29, 30, 0, 1, 2, 1.25992, 0, 1],
        33: [52, 53, 26, 27, 23, 0.89, 0, 1],
        34: [52, 53, 26, 27, 23, 1, 0, 1],
    ]
    static let reloads: [Int: [Int]] = [
        22: [55, 66], 23: [55, 66], 24: [55, 51], 25: [72, 71], 26: [70, 69],
        27: [72, 71], 28: [85, 84], 29: [85, 84], 30: [32, 31], 31: [32, 31],
        32: [85, 84], 33: [32, 32], 34: [55, 32],
    ]
    static let streams: [String: Loop] = [
        "minigun": .init(bank: 143, slot: 11, rate: 1, gain: 0.8),
        "flame": .init(bank: 138, slot: 26, rate: 0.7937, gain: 0.5),
        "spray": .init(bank: 143, slot: 28, rate: 1, gain: 0.35),
        "foam": .init(bank: 143, slot: 9, rate: 0.7937, gain: 0.4),
        "fire": .init(bank: 52, slot: 0, rate: 1, gain: 0.6),
        "jetIdle": .init(bank: 143, slot: 10, rate: 0.56, gain: 0.3),
        "jetThrust": .init(bank: 138, slot: 26, rate: 1, gain: 0.45),
    ]
}
