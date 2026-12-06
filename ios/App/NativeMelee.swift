import Foundation
import simd

/// Original data describes attack volumes and markers; it does not authorize
/// damage. Native/server health and inventory remain separate owners.
struct NativeMeleeDefinitions {
    struct Blow:Decodable {
        let hit:Double,chain:Double,radius:Float
        let level:String
        let damage:Double
        var valid:Bool {hit.isFinite && chain.isFinite && radius.isFinite && damage.isFinite &&
            hit>=0 && chain>0 && hit<=chain && radius>0 && radius<10 && damage>=0 &&
            ["H","L","G","B","N","HL","LL","GL"].contains(level)}
    }
    struct Combo:Decodable {let group:String;let attacks:[Blow];let flags:String}
    struct Definition:Decodable {
        let id:Int,range:Float,blocks:Bool,combo:Combo,moving:Blow?,ground:Blow?
        /// Raw original-table intensity for this exact animation marker. Unused
        /// combo slots and mismatched running/ground markers are not attacks.
        func intensity(attack:Int,aside:String?) -> Float? {
            let hit:Blow?
            switch aside {
            case nil:
                guard let flags=UInt32(combo.flags.replacingOccurrences(of:"0x",with:""),radix:16),
                      attack>=1,attack<=1+(flags&1 != 0 ? 1:0)+(flags&2 != 0 ? 1:0) else{return nil}
                hit=blow(swing:attack-1,aside:nil)
            case "run":guard attack==0 else{return nil};hit=moving
            case "ground":guard attack == -1 else{return nil};hit=ground
            default:return nil
            }
            guard let damage=hit?.damage,damage.isFinite,damage>0,
                  damage<=Double(Float.greatestFiniteMagnitude) else{return nil}
            return Float(damage)
        }
        func blow(swing:Int,aside:String?)->Blow? {
            if aside=="run" {return moving};if aside=="ground" {return ground}
            return combo.attacks.indices.contains(swing) ? combo.attacks[swing]:nil
        }
        func compatible(_ profile:NativeFootWeaponAnimation,duration:(String)->Double?)->Bool {
            guard profile.id==id,profile.use=="melee",let swings=profile.swings,
                  let flags=UInt32(combo.flags.replacingOccurrences(of:"0x",with:""),radix:16) else{return false}
            // Original combo tables retain unused slots. OP includes only the
            // available attack flags (flowers have one playable strike).
            let count=1+(flags&1 != 0 ? 1:0)+(flags&2 != 0 ? 1:0)
            guard swings.count==count,combo.attacks.count>=count else{return false}
            for (animation,blow) in zip(swings,combo.attacks.prefix(count)) {
                guard let length=duration(animation.clip),length.isFinite,length>0 else{return false}
                guard abs(animation.loop.fire-blow.hit/30)<0.000001,
                      abs(animation.loop.interval-min(blow.chain/30,length))<0.000001 else{return false}
            }
            return true
        }
    }
    struct OriginalUnarmed {
        let definition: Definition
        let guardStart, guardEnd, groundRepeat: Double

        init(_ data: Data) throws {
            let invalid = CocoaError(.fileReadCorruptFile)
            guard (1...65_536).contains(data.count), let text = String(data: data, encoding: .isoLatin1) else { throw invalid }
            let rows = text.split(whereSeparator: \.isNewline).map {
                $0.prefix(while: { $0 != "#" }).split(whereSeparator: \.isWhitespace)
            }.filter { !$0.isEmpty }
            let starts = rows.indices.filter { rows[$0] == ["START_COMBO", "UNARMED_1"] }
            guard starts.count == 1, let start = starts.first,
                  let end = rows.indices.dropFirst(start + 1).first(where: { rows[$0] == ["END_COMBO"] }) else { throw invalid }
            var table: [String: [Substring]] = [:]
            for row in rows[(start + 1)..<end] {
                guard table.updateValue(Array(row.dropFirst()), forKey: String(row[0])) == nil else { throw invalid }
            }
            guard table["ANIMGROUP"] == ["melee_1"], let rangeRow = table["RANGES"], rangeRow.count == 1,
                  let range = Float(rangeRow[0]), (0.5...4).contains(range),
                  let flagRow = table["FLAGS"], flagRow.count == 1, flagRow[0].hasPrefix("0x"),
                  let flags = UInt32(flagRow[0].dropFirst(2), radix: 16), flags & 3 == 3,
                  let block = table["ABLOCK"], block.count == 2, let a = Double(block[0]), let b = Double(block[1]),
                  (0...100).contains(a), (a...120).contains(b), let floor = table["AGROUND"], floor.count == 8,
                  let repeatAt = Double(floor[7]), (0...120).contains(repeatAt) else { throw invalid }
            func blow(_ row: [Substring]?) throws -> Blow {
                guard let row, (7...8).contains(row.count), let hit = Double(row[0]), let chain = Double(row[1]),
                      let radius = Float(row[2]), let damage = Double(row[4]) else { throw invalid }
                let value = Blow(hit: hit, chain: chain, radius: radius, level: String(row[3]), damage: damage)
                guard value.valid, chain <= 120, damage <= 1_000 else { throw invalid }
                return value
            }
            let strikes = try ["ATTACK1", "ATTACK2", "ATTACK3"].map { try blow(table[$0]) }
            let ground = try blow(floor)
            guard repeatAt < ground.hit else { throw invalid }
            definition = try .init(id: 0, range: range, blocks: true,
                combo: .init(group: "melee_1", attacks: strikes, flags: String(flagRow[0])),
                moving: blow(table["AMOVING"]), ground: ground)
            guardStart = a / 30
            guardEnd = b / 30
            groundRepeat = repeatAt / 30
        }

        func animation(duration: (String) -> Double?) -> NativeFootWeaponAnimation? {
            func swing(_ clip: String, _ blow: Blow, repeatAt: Double? = nil) -> NativeFootWeaponAnimation.Swing? {
                guard let length = duration(clip), length.isFinite, length >= blow.hit / 30 else { return nil }
                let end = min(length, blow.chain / 30)
                return .init(clip: clip, loop: .init(start: 0, end: end, fire: blow.hit / 30, every: end, again: repeatAt))
            }
            let swings = definition.combo.attacks.enumerated().compactMap { swing("ped/fighta_" + String($0.offset + 1), $0.element) }
            guard swings.count == 3, let moving = definition.moving.flatMap({ swing("ped/fighta_m", $0) }),
                  let ground = definition.ground.flatMap({ swing("ped/fighta_g", $0, repeatAt: groundRepeat) }),
                  (duration("ped/fighta_block") ?? 0) >= guardEnd, (duration("ped/fightidle") ?? 0) > 0 else { return nil }
            return .init(id: 0, loop: swings[0].loop, crouched: swings[0].loop, twin: false, arm: false,
                reloads: false, through: true, clips: ["fire": swings[0].clip, "guardIdle": "ped/fightidle", "guardBlock": "ped/fighta_block"],
                swings: swings, moving: moving, ground: ground, guardAt: guardStart, guardTo: guardEnd, use: "melee", aims: false)
        }
    }
    private let entries:[Int:Definition]
    init(unarmed: OriginalUnarmed) { entries = [0: unarmed.definition] }
    init(data:Data)throws {
        struct Document:Decodable {let version:Int;let weapons:[Definition]}
        let doc=try JSONDecoder().decode(Document.self,from:data)
        guard doc.version==1 else{throw CocoaError(.fileReadCorruptFile)}
        var result:[Int:Definition]=[:]
        for entry in doc.weapons {
            guard (0...15).contains(entry.id),result[entry.id]==nil,entry.range.isFinite,entry.range>0,entry.range<10,
                  !entry.combo.group.isEmpty,(1...3).contains(entry.combo.attacks.count),entry.combo.attacks.allSatisfy(\.valid),
                  entry.moving?.valid ?? true,entry.ground?.valid ?? true else{throw CocoaError(.fileReadCorruptFile)}
            result[entry.id]=entry
        }
        guard result[0] != nil else{throw CocoaError(.fileReadCorruptFile)}
        entries=result
    }
    subscript(_ weapon:Int)->Definition? {entries[weapon]}
}

struct NativeMeleeProbe {
    let weapon:Int
    let feet:SIMD3<Float>
    let heading:Float
    let range:Float
    let radius:Float
}
struct NativeMeleeEvent {
    let weapon:Int
    /// Original controller: combo strikes1...3, running0, ground-1.
    let attack:Int
    let aside:String?
    let feet:SIMD3<Float>
    let heading:Float
    let range:Float
    let radius:Float
    let simulationTime:Double
    var probe:NativeMeleeProbe {.init(weapon:weapon,feet:feet,heading:heading,range:range,radius:radius)}
}

/// Browser60662.OY/9737.lt volumes, with explicit self-host LOS safety.
/// Pick the original geometric target first; a wall denies that target rather
/// than silently changing the chosen victim. Equal normal distances pick last.
enum NativeMeleeTargeting {
    typealias V=SIMD3<Float>
    struct Candidate {
        let id:String
        let feet:V
        var heading:Float=0
        var crouching=false
        var down=false
        var dead=false
    }
    struct Selection {let id:String;let point:V}
    static func select(event:NativeMeleeEvent,candidates:[Candidate],visible:(V,V)->Bool)->Selection? {
        if event.aside=="ground" {return groundTarget(probe:event.probe,candidates:candidates,visible:visible)}
        guard valid(event.probe) else{return nil}
        let origin=SIMD3<Double>(event.feet),heading=Double(event.heading),forward=SIMD2(sin(heading),cos(heading))
        var selected:Candidate?,nearest=Double(event.range+event.radius)
        for item in candidates where eligible(item) && !item.dead {
            let offset=SIMD3<Double>(item.feet)-origin,distance=hypot(offset.x,offset.y)
            guard distance<=nearest,abs(offset.z)<=1.5,
                  distance<=0.3 || simd_dot(SIMD2(offset.x,offset.y),forward)/distance>=0.5 else{continue}
            selected=item;nearest=distance
        }
        return selection(selected,probe:event.probe,ground:false,visible:visible)
    }
    static func groundTarget(probe:NativeMeleeProbe,candidates:[Candidate],visible:(V,V)->Bool)->Selection? {
        guard valid(probe) else{return nil}
        let position=SIMD3<Double>(probe.feet),heading=Double(probe.heading),forward=SIMD2(sin(heading),cos(heading))
        let extent=0.75+Double(probe.radius)
        var selected:Candidate?,best=Double.pi/3
        for item in candidates where eligible(item) && (item.down || item.dead) {
            let offset=SIMD3<Double>(item.feet)-position,h=Double(item.heading),s=sin(h),c=cos(h)
            guard abs(offset.z)<=1.5,abs(s*offset.x+c*offset.y)<extent+0.4,
                  abs(c*offset.x-s*offset.y)<extent+0.2 else{continue}
            let length=hypot(offset.x,offset.y),angle=length<0.05 ? 0:acos(min(1,max(-1,simd_dot(SIMD2(offset.x,offset.y),forward)/length)))
            guard angle<Double.pi/3 else{continue}
            if let old=selected,(!old.dead && item.dead || old.dead==item.dead && angle>=best){continue}
            selected=item;best=angle
        }
        return selection(selected,probe:probe,ground:true,visible:visible)
    }
    private static func selection(_ item:Candidate?,probe:NativeMeleeProbe,ground:Bool,visible:(V,V)->Bool)->Selection? {
        guard let item else{return nil}
        let point=item.feet+V(0,0,ground ? 0.25:item.crouching ? 0.8:1.2),origin=probe.feet+V(0,0,1)
        guard finite(point),finite(origin),visible(origin,point) else{return nil}
        return .init(id:item.id,point:point)
    }
    private static func valid(_ p:NativeMeleeProbe)->Bool {finite(p.feet) && p.heading.isFinite && p.range.isFinite && p.radius.isFinite && p.range>0 && p.radius>0}
    private static func eligible(_ c:Candidate)->Bool {!c.id.isEmpty && c.id.utf8.count<=64 && finite(c.feet) && c.heading.isFinite}
    private static func finite(_ v:V)->Bool {v.x.isFinite && v.y.isFinite && v.z.isFinite}
}

extension NativeMeleeDefinitions {
    /// User-supplied PC configuration. Only weapons whose original model is
    /// installed are admitted; inventory and damage authority stay elsewhere.
    struct OriginalWeapons {
        struct Weapon {
            let id: Int, slot: Int
            let name, model: String
            var flags: UInt32 = 0
            let definition: Definition
            fileprivate let combo, movingCombo, groundCombo: OriginalCombo

            func animation(duration: (String) -> Double?) -> NativeFootWeaponAnimation? {
                guard let binding = OriginalBinding(group: combo.group),
                      let movingBinding = OriginalBinding(group: movingCombo.group),
                      let groundBinding = OriginalBinding(group: groundCombo.group) else { return nil }
                func swing(_ clip: String, _ blow: Blow, repeatAt: Double? = nil) -> NativeFootWeaponAnimation.Swing? {
                    guard let length = duration(clip), length.isFinite, length > 0,
                          blow.hit / 30 <= length else { return nil }
                    let end = min(length, blow.chain / 30)
                    guard end > 0, repeatAt.map({ $0 >= 0 && $0 < blow.hit / 30 }) ?? true else { return nil }
                    return .init(clip: clip, loop: .init(start: 0, end: end, fire: blow.hit / 30, every: id == 9 ? max(0.08, end) : end, again: repeatAt))
                }
                let count = 1 + (combo.flags & 1 != 0 ? 1 : 0) + (combo.flags & 2 != 0 ? 1 : 0)
                let swings = zip(binding.attacks.prefix(count), combo.attacks.prefix(count)).compactMap { swing($0, $1) }
                guard swings.count == count, let moving = definition.moving.flatMap({ swing(movingBinding.moving, $0) }),
                      let ground = definition.ground.flatMap({ swing(groundBinding.ground, $0, repeatAt: groundCombo.groundRepeat / 30) }) else { return nil }
                var clips: [String: String?] = ["fire": swings[0].clip]
                var guardTo = combo.guardEnd / 30
                if definition.blocks {
                    guard let idle = binding.idle, let block = binding.block,
                          let idleLength = duration(idle), idleLength.isFinite, idleLength > 0,
                          let blockLength = duration(block), blockLength.isFinite, blockLength > combo.guardStart / 30 else { return nil }
                    clips["guardIdle"] = idle; clips["guardBlock"] = block
                    guardTo = min(guardTo, blockLength)
                }
                return .init(id: id, style: id == 15 ? nil : binding.style, loop: swings[0].loop, crouched: swings[0].loop,
                    twin: false, arm: false, reloads: false, through: true, clips: clips,
                    swings: swings, moving: moving, ground: ground,
                    guardAt: combo.guardStart / 30, guardTo: guardTo,
                    flags: ["canAim": flags & 1 != 0, "heavy": flags & 0x200 != 0], use: "melee", aims: false)
            }
        }
        let weapons: [Int: Weapon]
        static let modelIDs = [331: 1, 333: 2, 334: 3, 335: 4, 336: 5, 337: 6, 338: 7, 339: 8,
                               341: 9, 321: 10, 322: 11, 323: 12, 324: 13, 325: 14, 326: 15]
        static let modelNames = [1: "brassknuckle", 2: "golfclub", 3: "nitestick", 4: "knifecur", 5: "bat",
                                 6: "shovel", 7: "poolcue", 8: "katana", 9: "chnsaw", 10: "gun_dildo1",
                                 11: "gun_dildo2", 12: "gun_vibe1", 13: "gun_vibe2", 14: "flowera", 15: "gun_cane"]

        init(weaponData: Data, meleeData: Data, installed: Set<Int>) throws {
            let invalid = CocoaError(.fileReadCorruptFile)
            let rows = try OriginalCombo.rows(weaponData), combos = try OriginalCombo.tables(meleeData)
            guard let unarmedRows = combos["UNARMED_1"] else { throw invalid }
            let unarmed = try OriginalCombo(unarmedRows)
            var result: [Int: Weapon] = [:]
            for row in rows where row.first == "£" && row.count >= 3 && row[2] == "MELEE" {
                guard row.count == 12, let sourceModel = Int(row[5]) else { throw invalid }
                let id = sourceModel == -1 && row[1] == "UNARMED" ? 0 : Self.modelIDs[sourceModel]
                guard let id, id == 0 || installed.contains(id) else { continue }
                let rawFlags = row[10].lowercased()
                guard let flags = UInt32(rawFlags.hasPrefix("0x") ? String(rawFlags.dropFirst(2)) : rawFlags, radix: 16) else { throw invalid }
                guard result[id] == nil, let slot = Int(row[7]), (0..<13).contains(slot),
                      let source = combos[row[8] == "UNARMED" ? "UNARMED_1" : String(row[8])] else { throw invalid }
                let combo = try OriginalCombo(source)
                let moving = combo.flags & 8 != 0 ? combo : unarmed
                let ground = combo.flags & 4 != 0 ? combo : unarmed
                let definition = Definition(id: id, range: combo.range, blocks: combo.flags & 0x200 != 0,
                    combo: .init(group: combo.group, attacks: combo.attacks, flags: String(combo.flags, radix: 16)),
                    moving: moving.moving, ground: ground.ground)
                result[id] = .init(id: id, slot: slot, name: row[1].split(separator: "_").map { $0.capitalized }.joined(separator: " "),
                    model: Self.modelNames[id] ?? "", flags: flags, definition: definition, combo: combo, movingCombo: moving, groundCombo: ground)
            }
            guard result[0] != nil, installed.intersection(Self.modelNames.keys).isSubset(of: result.keys) else { throw invalid }
            weapons = result
        }
    }

    /// Named original melee.dat combos, kept separate from weapon/inventory
    /// identity. PC style changes select special attacks; primary fists retain
    /// the ordinary unarmed definition. Absent optional styles stay unavailable.
    struct OriginalFightingStyles {
        struct Style {
            let id:Int
            let weapon:OriginalWeapons.Weapon
            var definition:Definition{weapon.definition}
            func animation(duration:(String)->Double?)->NativeFootWeaponAnimation? {
                guard var profile=weapon.animation(duration:duration)else{return nil}
                profile.meleeStyle=id;return profile
            }
        }
        let styles:[Int:Style]
        init(meleeData:Data)throws {
            let tables=try OriginalCombo.tables(meleeData)
            guard let ordinary=tables["UNARMED_1"]else{throw CocoaError(.fileReadCorruptFile)}
            let unarmed=try OriginalCombo(ordinary)
            var result=[Int:Style]()
            for (id,name) in [(4,"UNARMED_1"),(5,"UNARMED_2"),(6,"UNARMED_3"),(7,"UNARMED_4"),(15,"KICK_STD"),(16,"PISTOL_WHIP")] {
                guard let table=tables[name]else{continue}
                let combo=try OriginalCombo(table)
                let moving=combo.flags&8 != 0 ? combo:unarmed,ground=combo.flags&4 != 0 ? combo:unarmed
                let definition=Definition(id:0,range:combo.range,blocks:combo.flags&0x200 != 0,
                    combo:.init(group:combo.group,attacks:combo.attacks,flags:String(combo.flags,radix:16)),moving:moving.moving,ground:ground.ground)
                result[id]=Style(id:id,weapon:.init(id:0,slot:0,name:name,model:"",definition:definition,combo:combo,movingCombo:moving,groundCombo:ground))
            }
            styles=result
        }
    }

    fileprivate struct OriginalCombo {
        let group: String
        let range: Float
        let flags: UInt32
        let attacks: [Blow]
        let moving, ground: Blow
        let guardStart, guardEnd, groundRepeat: Double
        static func rows(_ data: Data) throws -> [[Substring]] {
            guard (1...65_536).contains(data.count), !data.contains(0),
                  let text = String(data: data, encoding: .isoLatin1) else { throw CocoaError(.fileReadCorruptFile) }
            return text.split(whereSeparator: \.isNewline).map {
                $0.prefix(while: { $0 != "#" }).split(whereSeparator: \.isWhitespace)
            }.filter { !$0.isEmpty }
        }
        static func tables(_ data: Data) throws -> [String: [String: [Substring]]] {
            let invalid = CocoaError(.fileReadCorruptFile)
            var result: [String: [String: [Substring]]] = [:], current: String?
            var table: [String: [Substring]] = [:]
            for row in try rows(data) {
                if row[0] == "START_COMBO" {
                    guard row.count == 2, current == nil, result[String(row[1])] == nil, result.count < 64 else { throw invalid }
                    current = String(row[1]); table = [:]
                } else if let name = current {
                    if row == ["END_COMBO"] { result[name] = table; current = nil }
                    else {
                        guard table.updateValue(Array(row.dropFirst()), forKey: String(row[0])) == nil else { throw invalid }
                    }
                }
            }
            guard current == nil else { throw invalid }
            return result
        }
        init(_ table: [String: [Substring]]) throws {
            let invalid = CocoaError(.fileReadCorruptFile)
            guard let groups = table["ANIMGROUP"], groups.count == 1,
                  let ranges = table["RANGES"], ranges.count == 1, let range = Float(ranges[0]), (0.5...4).contains(range),
                  let flag = table["FLAGS"], flag.count == 1, flag[0].hasPrefix("0x"),
                  let flags = UInt32(flag[0].dropFirst(2), radix: 16), flags <= 0xffff,
                  let block = table["ABLOCK"], block.count == 2, let a = Double(block[0]), let b = Double(block[1]),
                  (0...120).contains(a), (a...120).contains(b),
                  let floor = table["AGROUND"], floor.count == 8, let repeatAt = Double(floor[7]), (0...120).contains(repeatAt) else { throw invalid }
            func blow(_ row: [Substring]?) throws -> Blow {
                guard let row, (7...8).contains(row.count), let hit = Double(row[0]), let chain = Double(row[1]),
                      let radius = Float(row[2]), let damage = Double(row[4]) else { throw invalid }
                let value = Blow(hit: hit, chain: chain, radius: radius, level: String(row[3]), damage: damage)
                guard value.valid, chain <= 120, damage <= 1_000 else { throw invalid }
                return value
            }
            self.group = String(groups[0]); self.range = range; self.flags = flags
            attacks = try ["ATTACK1", "ATTACK2", "ATTACK3"].map { try blow(table[$0]) }
            moving = try blow(table["AMOVING"]); ground = try blow(floor)
            guard repeatAt < ground.hit else { throw invalid }
            guardStart = a; guardEnd = b; groundRepeat = repeatAt
        }
    }

    private struct OriginalBinding {
        let attacks: [String]
        let moving, ground: String
        let idle, block: String?
        var style: [String: String]? = nil
        init?(group: String) {
            // These are the original association slots, including intentional
            // repeated aliases and groups with no block/idle association.
            if ["melee_2","melee_3","melee_4"].contains(group) {
                let family=group=="melee_2" ? "b":group=="melee_3" ? "c":"d",prefix="fight_"+family+"/fight"+family
                attacks=(1...3).map{prefix+"_"+String($0)}
                moving=prefix+"_m";ground=prefix+"_g";idle=prefix+"_idle";block=prefix+"_block";return
            }
            if group=="kick_std" || group=="pistlwhp" {
                let first=group=="kick_std" ? "fight_e/fightkick":"ped/gun_butt"
                let second=group=="kick_std" ? "fight_e/fightkick_b":"ped/gun_butt_crouch"
                attacks=[first,second,first];moving=first;ground=first;idle=nil;block=nil;return
            }
            let prefix: String
            switch group {
            case "melee_1": prefix = "ped/fighta"
            case "bbbat_1": prefix = "baseball/bat"
            case "knife_1": prefix = "knife/knife"
            case "sword_1": prefix = "sword/sword"
            case "dildo_1": prefix = "dildo/dildo"
            case "flowers_1": prefix = "flowers/flower"
            case "csaw_1": prefix = "chainsaw/csaw"
            default: return nil
            }
            attacks = group == "flowers_1" ? [prefix + "_attack"] : (1...3).map { prefix + "_" + String($0) }
            moving = prefix + (group == "melee_1" ? "_m" : "_part")
            ground = prefix + (["bbbat_1", "sword_1"].contains(group) ? "_4" : "_g")
            idle = group == "flowers_1" ? nil : group == "melee_1" ? "ped/fightidle" : prefix + "_idle"
            block = group == "flowers_1" ? nil : prefix + "_block"
            if group == "csaw_1" {
                style = ["walk":"walk_csaw", "run":"run_csaw", "sprint":"run_csaw", "idle":"idle_csaw"]
            }
            if ["bbbat_1", "sword_1"].contains(group) {
                style = ["walk": "walk_player", "run": "run_player", "sprint": "run_player", "idle": "idle_stance"]
            }
        }
    }

    init(original weapons: [Int: OriginalWeapons.Weapon]) {
        entries = weapons.mapValues(\.definition)
    }
}

/// Resource-backed special-attack selection. Preparing a buffered input never
/// changes the active strike's definition; the animation owner commits only an
/// accepted task. Weapon and connection owners explicitly reset the selection.
final class NativeMeleeStyleController {
    struct Choice {
        let definition:NativeMeleeDefinitions.Definition
        let animation:NativeFootWeaponAnimation
    }
    private var admitted=[Int:Choice]()
    private var active:Choice?
    private(set) var requestedStyle:UInt8=4

    func install(_ source:NativeMeleeDefinitions.OriginalFightingStyles?,duration:(String)->Double?) {
        admitted.removeAll();active=nil
        for (id,style) in source?.styles ?? [:] {
            guard let profile=style.animation(duration:duration),style.definition.compatible(profile,duration:duration)else{continue}
            admitted[id] = .init(definition:style.definition,animation:profile)
        }
    }
    func setStyle(_ id:UInt8){requestedStyle=id}
    func reset(){requestedStyle=4;active=nil}
    func resetSelection(){active=nil}
    func profile(_ ordinary:NativeFootWeaponAnimation?)->NativeFootWeaponAnimation? {
        guard let ordinary else{return nil}
        guard let active,active.animation.id==ordinary.id else{return ordinary}
        return active.animation
    }
    func definition(_ ordinary:NativeMeleeDefinitions.Definition?)->NativeMeleeDefinitions.Definition? {
        guard let ordinary else{return nil}
        guard let active,active.definition.id==ordinary.id else{return ordinary}
        return active.definition
    }
    func candidate(definition ordinary:NativeMeleeDefinitions.Definition,profile:NativeFootWeaponAnimation,alternate:Bool)->Choice? {
        guard ordinary.id==profile.id,profile.use=="melee"else{return nil}
        if !alternate{return .init(definition:ordinary,animation:profile)}
        // PC secondary input falls back to the ordinary strike for a heavy
        // weapon. Keep inventory and accepted animation identity unchanged.
        if profile.flags?["heavy"] == true {return .init(definition:ordinary,animation:profile)}
        guard ordinary.id==0 || ordinary.id==1 else{return nil}
        if requestedStyle==4 {
            var value=profile;value.meleeStyle=4
            return .init(definition:ordinary,animation:value)
        }
        guard let source=admitted[Int(requestedStyle)]else{return nil}
        let d=source.definition
        var animation=source.animation;animation.id=ordinary.id;animation.flags=profile.flags
        var blocks=d.blocks
        // The archived browser profile retains the ordinary unarmed guard
        // for seven-slot kick/elbow groups. Those groups have no guard slots
        // of their own; use only the already admitted ordinary associations.
        if !blocks,ordinary.blocks,let idle=profile.clip("guardIdle"),let block=profile.clip("guardBlock"),
           let start=profile.guardAt,let end=profile.guardTo,start.isFinite,end.isFinite,end>=start {
            var clips=animation.clips ?? [:];clips["guardIdle"]=idle;clips["guardBlock"]=block
            animation.clips=clips;animation.guardAt=start;animation.guardTo=end;blocks=true
        }
        let definition=NativeMeleeDefinitions.Definition(id:ordinary.id,range:d.range,blocks:blocks,combo:d.combo,moving:d.moving,ground:d.ground)
        return .init(definition:definition,animation:animation)
    }
    func accept(_ choice:Choice){active=choice}
}
