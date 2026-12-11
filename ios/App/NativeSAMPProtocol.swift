import Foundation
import CryptoKit

/// Legacy SA-MP wire codecs, separate from the browser world's JSON protocol.
/// Protocol research: SA-MP-Pilot aa8c7971d2f3c8762a9f20c9ef35b42d5927a768
/// (Apache-2.0; attribution and license retained in native-samp).
enum NativeSAMPProtocol {
    enum Version: String, CaseIterable { case v037 = "0.3.7-R4", dl = "0.3.DL-R1"
        var number: UInt32 { self == .dl ? 4062:4057 }
    }
    enum Error: Swift.Error { case truncated, invalid, unsupported }
    struct Reader {
        let data: [UInt8]; let count: Int; var offset = 0
        init(_ data: Data, bits: Int? = nil) throws {
            guard data.count <= 1_048_576, bits == nil || (bits! >= 0 && bits! <= data.count*8) else { throw Error.invalid }
            self.data = Array(data); count = bits ?? data.count*8
        }
        var remaining: Int { count-offset }
        mutating func bit() throws -> Bool {
            guard offset < count else { throw Error.truncated }
            let value = data[offset/8] & (0x80 >> (offset%8)) != 0; offset += 1; return value
        }
        mutating func bytes(_ bits: Int, right: Bool = false) throws -> Data {
            guard bits >= 0, bits <= remaining else { throw Error.truncated }
            var output = [UInt8](repeating:0,count:(bits+7)/8)
            let shift = right && bits%8 != 0 ? 8-bits%8:0
            for i in 0..<bits { if try bit() { let j=i+shift; output[j/8] |= 0x80 >> (j%8) } }
            return Data(output)
        }
        mutating func integer(_ size: Int) throws -> UInt32 {
            guard (1...4).contains(size) else { throw Error.invalid }
            let bytes = try self.bytes(size*8); return bytes.enumerated().reduce(0) { $0 | UInt32($1.element) << ($1.offset*8) }
        }
        mutating func float() throws -> Float { let value=Float(bitPattern:try integer(4)); guard value.isFinite else{throw Error.invalid};return value }
        mutating func vector() throws -> SIMD3<Float> { try SIMD3(float(),float(),float()) }
        mutating func text8() throws -> String { let n=Int(try integer(1));return Self.text(try bytes(n*8)) }
        static func text(_ bytes: Data) -> String { String(data:bytes,encoding:.windowsCP1252) ?? String(decoding:bytes,as:UTF8.self) }
        mutating func compressed(_ size: Int) throws -> UInt32 {
            guard size==2 || size==4 else{throw Error.invalid}
            var current=size-1
            while current>0 {if try bit(){current-=1}else{return try integer(current+1)}}
            let half=try bit(), raw=try bytes(half ? 4:8,right:true);return UInt32(raw.first ?? 0)
        }
        mutating func quaternion() throws -> SIMD4<Float> {
            let negativeW=try bit(),negativeX=try bit(),negativeY=try bit(),negativeZ=try bit()
            var x=Float(try integer(2))/65535,y=Float(try integer(2))/65535,z=Float(try integer(2))/65535
            if negativeX{x = -x};if negativeY{y = -y};if negativeZ{z = -z}
            var w=sqrt(max(0,1-x*x-y*y-z*z));if negativeW{w = -w}
            return SIMD4(w,x,y,z)
        }
        mutating func compressedVector() throws -> SIMD3<Float> {
            let length=try float();guard length>=0 else{throw Error.invalid};if length<=0.00001{return .zero}
            return try SIMD3((Float(integer(2))/32767.5-1)*length,(Float(integer(2))/32767.5-1)*length,(Float(integer(2))/32767.5-1)*length)
        }
    }
    struct Writer {
        private(set) var data = Data(); private(set) var bits = 0
        mutating func bit(_ value: Bool) { if bits/8==data.count{data.append(0)};if value{data[bits/8] |= 0x80 >> (bits%8)};bits+=1 }
        mutating func bytes(_ value: Data, bits count: Int? = nil, right: Bool = false) {
            let count=count ?? value.count*8;precondition(count>=0 && count<=value.count*8)
            let shift=right && count%8 != 0 ? 8-count%8:0
            for i in 0..<count {let j=i+shift;bit(value[j/8] & (0x80 >> (j%8)) != 0)}
        }
        mutating func integer(_ value: UInt32, size: Int) {precondition((1...4).contains(size));for i in 0..<size{bytes(Data([UInt8(truncatingIfNeeded:value >> (i*8))]))}}
        mutating func float(_ value: Float) {precondition(value.isFinite);integer(value.bitPattern,size:4)}
        mutating func vector(_ value: SIMD3<Float>){float(value.x);float(value.y);float(value.z)}
        mutating func text8(_ value: Data){precondition(value.count<=255);integer(UInt32(value.count),size:1);bytes(value)}
        mutating func compressed(_ value: UInt32,size: Int=4){
            precondition(size==2 || size==4);var current=size-1
            while current>0 {if value >> (current*8)==0{bit(true);current-=1}else{bit(false);integer(value,size:current+1);return}}
            if value&0xf0==0{bit(true);bytes(Data([UInt8(truncatingIfNeeded:value)]),bits:4,right:true)}else{bit(false);integer(value,size:1)}
        }
    }
    // The server initializes every player with eleven maxed weapon skill stats.
    // open.mp player_impl.hpp (2b4a69dd), SDK values.hpp (08cc69a3).
    static let defaultWeaponSkills = [UInt16](repeating: 999, count: 11)

    struct WeaponSkillUpdate {
        let player: UInt16
        let index: Int
        let level: UInt16

        init(reading reader: inout Reader) throws {
            guard reader.remaining == 64 else { throw Error.invalid }
            let id = UInt16(try reader.integer(2))
            let index = Int(try reader.integer(4))
            let level = UInt16(try reader.integer(2))
            guard id != .max, defaultWeaponSkills.indices.contains(index) else { throw Error.invalid }
            self.player = id
            self.index = index
            self.level = min(999, level)
        }
    }

    // open.mp Shared/NetCode/core.hpp: RPC89 = uint16 player + uint8 style.
    static func validFightingStyle(_ style:UInt8)->Bool {[4,5,6,7,15,16].contains(style)}
    struct FightingStyleUpdate {
        let player:UInt16,style:UInt8
        init(reading reader:inout Reader)throws {
            guard reader.remaining==24 else{throw Error.invalid}
            let player=UInt16(try reader.integer(2)),style=UInt8(try reader.integer(1))
            guard player != .max,validFightingStyle(style)else{throw Error.invalid}
            self.player=player;self.style=style
        }
    }
    struct StreamCombat {
        let style:UInt8,skills:[UInt16]
        init(reading reader:inout Reader)throws {
            if reader.remaining==0 {style=4;skills=defaultWeaponSkills;return}
            guard reader.remaining==8+16*defaultWeaponSkills.count else{throw Error.invalid}
            let style=UInt8(try reader.integer(1))
            guard validFightingStyle(style)else{throw Error.invalid}
            let skills=try defaultWeaponSkills.indices.map{_ in min(999,UInt16(try reader.integer(2)))}
            self.style=style;self.skills=skills
        }
    }
    static func streamWeaponSkills(_ reader:inout Reader)throws->[UInt16] {
        try StreamCombat(reading:&reader).skills
    }

    struct RPC {let id: UInt8;let data:Data;let bits:Int}
    static func rpc(_ id: UInt8, _ payload: Writer = Writer()) -> Data {
        var w=Writer();w.integer(20,size:1);w.integer(UInt32(id),size:1);w.compressed(UInt32(payload.bits));w.bytes(payload.data,bits:payload.bits);return w.data
    }
    static func rpc(_ data: Data) throws -> RPC {
        var input=data
        if input.first==40 {guard input.count>=6 else{throw Error.truncated};input=input.dropFirst(5)}
        var r=try Reader(input);guard try r.integer(1)==20 else{throw Error.unsupported}
        let id=UInt8(try r.integer(1)),count=Int(try r.compressed(4));guard count<=r.remaining else{throw Error.truncated}
        return try RPC(id:id,data:r.bytes(count),bits:count)
    }
    static func auth(_ challenge: Data) -> Data {
        let challenge=challenge.prefix(while:{$0 != 0});let digest=Array(Insecure.SHA1.hash(data:challenge))
        // XOR of the protocol transform table is 0x8c. The 20-byte operand is
        // part of the legacy authentication transform, not an access token.
        let code:[UInt8]=[0xff,0x25,0x34,0x39,0x4d,0,0x90,0x90,0x90,0x90,0x56,0x57,0x50,0x8b,0x44,0x24,0x14,0x8d,0x0c,0x80]
        var transformed:[UInt8]=[]
        for i in 0..<20 {let index=(i/4)*4+3-i%4;let first:UInt8=digest[index] ^ UInt8(0x8c);transformed.append(first ^ code[i])}
        let text=transformed.map{String(format:"%02X",$0)}.joined();return Data([12,UInt8(text.utf8.count)])+Data(text.utf8)
    }
    static func installationID(source: Data) throws -> String {
        guard source.count==20,source.allSatisfy({(48...57).contains($0)||(65...90).contains($0)})else{throw Error.invalid}
        var result=[UInt8](source),carry=0
        for i in result.indices.reversed(){let n=Int(result[i])*1001+carry;result[i]=UInt8(n&255);carry=n>>8}
        while carry>0{result.insert(UInt8(carry&255),at:0);carry >>= 8}
        return result.map{String(format:"%02X",$0)}.joined().drop(while:{$0=="0"}).description
    }
    static func join(version: Version,nickname:String,installationID:String,challenge:UInt32)throws->Data {
        let name=Data(nickname.utf8),identity=Data(installationID.utf8)
        guard (3...24).contains(name.count),name.allSatisfy({(33...126).contains($0)}),
              (1...64).contains(identity.count),identity.allSatisfy({(48...57).contains($0)||(65...70).contains($0)})else{throw Error.invalid}
        var w=Writer();w.integer(version.number,size:4);w.integer(1,size:1);w.text8(name);w.integer(challenge^version.number,size:4);w.text8(identity);w.text8(Data(version.rawValue.utf8));return rpc(25,w)
    }
    struct WeaponSlot: Equatable {
        let id: Int
        let ammo: Int
    }

    /// Packet 204 has two target IDs followed by slot records until EOF.
    /// open.mp Shared/NetCode/core.hpp, PlayerWeaponsUpdate.
    static func weaponUpdate(_ slots: [Int: WeaponSlot], targetPlayer: UInt16?, targetActor: UInt16?) throws -> Data {
        guard slots.count <= 13 else { throw Error.invalid }
        var writer = Writer()
        writer.integer(204, size: 1)
        writer.integer(UInt32(targetPlayer ?? .max), size: 2)
        writer.integer(UInt32(targetActor ?? .max), size: 2)
        for (index, item) in slots.sorted(by: { $0.key < $1.key }) {
            guard (0..<13).contains(index), (0...46).contains(item.id),
                  let ammo = UInt16(exactly: item.ammo), item.id != 0 || ammo == 0 else { throw Error.invalid }
            writer.integer(UInt32(index), size: 1)
            writer.integer(UInt32(item.id), size: 1)
            writer.integer(UInt32(ammo), size: 2)
        }
        return writer.data
    }

    /// On-foot animation indices from open.mp's animation list. These three
    /// associations identify airborne ped movement even at the apex of a jump.
    enum AirAnimation: UInt16 {
        case fall = 1130, glide = 1132, jump = 1195

        // Automatic-association values observed on the original client;
        // the low byte is the blend delta, not the clip playback speed.
        var automaticFlags: UInt16 { self == .jump ? 0x8008 : 0x8004 }

        var clip: String {
            switch self {
            case .fall: return "ped/fall_fall/h/0"
            case .glide: return "ped/fall_glide/l/1"
            case .jump: return "ped/jump_glide/l/1"
            }
        }

        init?(clip: String?) {
            switch clip {
            case Self.fall.clip: self = .fall
            case Self.glide.clip: self = .glide
            case Self.jump.clip: self = .jump
            default: return nil
            }
        }
    }

    /// Ground associations are separate from airborne detection. In
    /// particular, JUMP_LAUNCH still belongs to the grounded takeoff task.
    enum GroundAnimation: UInt16, CaseIterable {
        case rolloutLeft = 1052, rolloutRight = 1053
        case collapse = 1129, fallLand = 1133, getUpFront = 1156, idle = 1189
        case land = 1196, launch = 1197, launchR = 1198
        case run = 1231, sprint = 1246, walk = 1266

        var transition: String? {
            switch self {
            case .launch: return "launch"
            case .launchR: return "launchR"
            case .land: return "land"
            case .fallLand: return "fallLand"
            case .collapse: return "collapse"
            case .getUpFront: return "getUpFront"
            case .rolloutLeft: return "rolloutLeft"
            case .rolloutRight: return "rolloutRight"
            default: return nil
            }
        }
        var clip: String {
            let name: String
            switch self {
            case .collapse: name = "fall_collapse"
            case .rolloutLeft: name = "car_rollout_lhs"
            case .rolloutRight: name = "car_rollout_rhs"
            case .getUpFront: name = "getup_front"
            case .fallLand: name = "fall_land"
            case .idle: name = "idle_stance"
            case .land: name = "jump_land"
            case .launch: name = "jump_launch"
            case .launchR: name = "jump_launch_r"
            case .run: name = "run_player"
            case .sprint: name = "sprint_civi"
            case .walk: name = "walk_player"
            }
            return "ped/" + name + (transition == nil ? "/l/1" : "/h/0")
        }
        var automaticFlags: UInt16 {
            switch self {
            case .launch, .launchR: return 0x8008
            case .land, .fallLand, .collapse: return 0x8064
            case .idle, .getUpFront, .rolloutLeft, .rolloutRight: return 0x80e8 // Original 1000/s idle blend in the byte-sized field.
            case .walk, .run, .sprint: return 0x8002
            }
        }
        init?(clip: String?) {
            guard let clip, let match = Self.allCases.first(where: { $0.clip == clip }) else { return nil }
            self = match
        }
    }

    /// The native swim actions and open.mp animation indices have different orders.
    enum SwimAnimation: Int, CaseIterable {
        case tread = 10, breast, crawl, dive, under, glide, jumpOut

        var association: (index: UInt16, clip: String) {
            switch self {
            case .tread:   return (1543, "swim/swim_tread/l/1")
            case .breast:  return (1538, "swim/swim_breast/l/1")
            case .crawl:   return (1539, "swim/swim_crawl/l/1")
            case .dive:    return (1540, "swim/swim_dive_under/n/1")
            case .under:   return (1544, "swim/swim_under/l/1")
            case .glide:   return (1541, "swim/swim_glide/l/1")
            case .jumpOut: return (1542, "swim/swim_jumpout/n/1")
            }
        }

        private static let indexed = Dictionary(uniqueKeysWithValues: allCases.map { ($0.association.index, $0) })

        init?(index: UInt16) {
            if index == 1250 { self = .tread; return } // PED's fallback Swim_Tread
            guard let stroke = Self.indexed[index] else { return nil }
            self = stroke
        }
    }

    /// Foot sync stores vehicle and object attachments in one ID range.
    /// See open.mp Shared/NetCode/core.hpp and the SDK pool sizes.
    struct FootSupport: Equatable {
        let id: UInt16
        let offset: SIMD3<Float>
        private static let objectBase: UInt16 = 2000
        private static let objectCount: UInt16 = 2000
        var vehicleID: UInt16? { (1..<Self.objectBase).contains(id) ? id : nil }
        var objectID: UInt16? {
            (Self.objectBase..<(Self.objectBase + Self.objectCount)).contains(id) ? id - Self.objectBase : nil
        }

        static func wireObjectID(_ id: UInt16) -> UInt16? {
            id < objectCount ? objectBase + id : nil
        }

        func root(supportRoot: SIMD3<Float>) -> SIMD3<Float>? {
            let result = supportRoot + offset
            return result.x.isFinite && result.y.isFinite && result.z.isFinite ? result : nil
        }

        func root(vehicleRoot: SIMD3<Float>) -> SIMD3<Float>? { root(supportRoot: vehicleRoot) }
    }

    /// Parse the entire optional tail before committing a new live player pose.
    static func footExtras(from reader: inout Reader) throws -> (animation: (id: UInt16, flags: UInt16), support: FootSupport?) {
        let support: FootSupport?
        if try reader.bit() {
            let attachment = FootSupport(id: UInt16(try reader.integer(2)), offset: try reader.vector())
            support = attachment.vehicleID != nil || attachment.objectID != nil ? attachment : nil
        } else {
            support = nil
        }
        let animation: (UInt16, UInt16)
        if try reader.bit() { animation = (UInt16(try reader.integer(2)), UInt16(try reader.integer(2))) }
        else { animation = (0, 0) }
        return (animation, support)
    }

    enum EquippedAnimation {
        case freshIdle, blendedIdle, groundRun, airRun

        init?(clip: String?, grounded: Bool, previous: Self?) {
            switch clip {
            case "ped/jetpack_idle/l/1":
                self = grounded && (previous == nil || previous == .freshIdle) ? .freshIdle : .blendedIdle
            case GroundAnimation.run.clip:
                self = grounded ? .groundRun : .airRun
            default: return nil
            }
        }

        var index: UInt16 {
            switch self {
            case .freshIdle, .blendedIdle: return 1192
            case .groundRun, .airRun: return GroundAnimation.run.rawValue
            }
        }

        // The stock client changes the blend delta at takeoff and when
        // settling back to idle after a ground run, even with the same clip ID.
        var flags: UInt16 {
            switch self {
            case .freshIdle, .groundRun: return 0x80e8
            case .blendedIdle, .airRun: return 0x8004
            }
        }
    }

    struct Foot {
        var position: SIMD3<Float>;var heading: Float;var velocity=SIMD3<Float>.zero
        var pitch: Float = 0
        var health:UInt8=100,armour:UInt8=0,weapon:UInt8=0,action:UInt8=0
        var specialKeys:UInt8=0
        var keys:UInt16=0,lr:Int16=0,ud:Int16=0,animation:UInt16=0,animationFlags:UInt16=0
        var lastEquippedAnimation: EquippedAnimation?
        mutating func setAutomaticAnimation(_ clip: String?, groundedJetpack: Bool = false,
                                            previousEquipped: EquippedAnimation? = nil) {
            lastEquippedAnimation = nil
            if action == 2 {
                let pose = health > 0 ? EquippedAnimation(clip: clip, grounded: groundedJetpack, previous: previousEquipped) : nil
                lastEquippedAnimation = health > 0 ? pose ?? previousEquipped : nil
                animation = pose?.index ?? 0
                animationFlags = pose?.flags ?? 0
                return
            }
            if let air = AirAnimation(clip: clip) {
                animation = air.rawValue; animationFlags = air.automaticFlags
            } else if let ground = GroundAnimation(clip: clip) {
                animation = ground.rawValue; animationFlags = ground.automaticFlags
            } else { animation = 0; animationFlags = 0 }
        }
        var support:UInt16=0,supportOffset=SIMD3<Float>.zero
    }
    /// Native heading grows clockwise from north. The GTA wire quaternion is
    /// the inverse physical rotation, so its Z component has this same sign.
    static func onFoot(_ frame:Foot)throws->Data {
        guard [frame.position,frame.velocity,frame.supportOffset].allSatisfy({$0.x.isFinite && $0.y.isFinite && $0.z.isFinite}),frame.heading.isFinite,frame.pitch.isFinite,frame.weapon<=46,frame.specialKeys<=3 else{throw Error.invalid}
        var w=Writer();w.integer(207,size:1);w.integer(UInt32(UInt16(bitPattern:frame.lr)),size:2);w.integer(UInt32(UInt16(bitPattern:frame.ud)),size:2);w.integer(UInt32(frame.keys),size:2);w.vector(frame.position)
        let ch = cos(frame.heading/2), sh = sin(frame.heading/2)
        if frame.pitch == 0 {
            w.float(ch);w.float(0);w.float(0);w.float(sh)
        } else {
            let cp = cos(frame.pitch/2), sp = sin(frame.pitch/2)
            w.float(ch*cp);w.float(-ch*sp);w.float(sh*sp);w.float(sh*cp)
        }
        for value in [frame.health,frame.armour,frame.weapon | (frame.specialKeys << 6),frame.action]{w.integer(UInt32(value),size:1)}
        w.vector(frame.velocity);w.vector(frame.supportOffset);w.integer(UInt32(frame.support),size:2);w.integer(UInt32(frame.animation),size:2);w.integer(UInt32(frame.animationFlags),size:2);return w.data
    }
    struct Spawn {let team:UInt8;let skin:Int32;let customSkin:Int32?;let position:SIMD3<Float>;let heading:Float;var weapons:[(Int,Int)]=[]}
    static func spawn(_ r:inout Reader,version:Version)throws->Spawn {
        let team=UInt8(try r.integer(1)),skin=Int32(bitPattern:try r.integer(4));let custom=version == .dl ? Int32(bitPattern:try r.integer(4)):nil
        _=try r.integer(1);let position=try r.vector(),degrees=try r.float()
        var spawn=Spawn(team:team,skin:skin,customSkin:custom,position:position,heading:-degrees * .pi/180)
        if r.remaining>=192 {
            var ids:[Int]=[],ammo:[Int]=[]
            for _ in 0..<3{ids.append(Int(try r.integer(4)))}
            for _ in 0..<3{ammo.append(Int(try r.integer(4)))}
            for i in 0..<3 where (1...46).contains(ids[i]){spawn.weapons.append((ids[i],ammo[i]))}
        }
        return spawn
    }
    struct Introduction {
        let id:UInt16;let classes:Int;let hour:Int;let weather:Int;let gravity:Float
        var footMilliseconds=30,carMilliseconds=30,weaponMilliseconds=30
        var manualVehicleEngineAndLights = false
        var lagCompensation=1,vehicleFriendlyFire=false
        var usePlayerPedAnimations=false
    }
    static func introduction(_ r:inout Reader)throws->Introduction {
        _=try r.bit();let playerAnimations=try r.bit()
        for _ in 0..<2{_=try r.bit()};_=try r.float();_=try r.bit();_=try r.float()
        for _ in 0..<2{_=try r.bit()};let manual=try r.bit()
        let classes=Int(try r.integer(4)),id=UInt16(try r.integer(2))
        guard classes<=10000 else{throw Error.invalid};_=try r.bit();_=try r.integer(4)
        let hour=Int(try r.integer(1)),weather=Int(try r.integer(1)),gravity=try r.float()
        guard hour<24 else{throw Error.invalid}
        var result=Introduction(id:id,classes:classes,hour:hour,weather:weather,gravity:gravity)
        result.manualVehicleEngineAndLights = manual
        result.usePlayerPedAnimations = playerAnimations
        if r.remaining>7 {
            _=try r.bit();_=try r.integer(4);_=try r.bit()
            func interval(_ value:UInt32)->Int{value==0 ? 30:max(10,min(1000,Int(value)))}
            result.footMilliseconds=interval(try r.integer(4));result.carMilliseconds=interval(try r.integer(4));result.weaponMilliseconds=interval(try r.integer(4))
            if r.remaining>7 {
                _=try r.integer(4) // Send multiplier precedes lag compensation.
                let lag=try r.integer(4);guard lag<=2 else{throw Error.invalid}
                result.lagCompensation=Int(lag)
                let length=Int(try r.integer(1))
                for _ in 0..<length{_=try r.integer(1)}
                for _ in 0..<212{_=try r.integer(1)}
                // Preserve the existing short-prefix decoder's defaults when
                // absent. A supplied friendly-fire flag is UINT32, not one bit.
                if r.remaining>7 {
                    let friendly=try r.integer(4);guard friendly<=1 else{throw Error.invalid}
                    result.vehicleFriendlyFire=friendly != 0
                }
            }
        }
        return result
    }
    static func localID(_ r:inout Reader)throws->UInt16 {
        for _ in 0..<4{_=try r.bit()};_=try r.float();_=try r.bit();_=try r.float()
        for _ in 0..<3{_=try r.bit()};_=try r.integer(4);return UInt16(try r.integer(2))
    }
    /// GTA stores the inverse physical quaternion (open.mp-sdk gtaquat.hpp).
    /// Conjugate before the Z-up -> Y-up basis change and YXZ decomposition.
    static func nativeAngles(_ gta:SIMD4<Float>)->(heading:Float,pitch:Float,roll:Float){
        let w=Double(gta.x),x = -Double(gta.y),y = -Double(gta.w),z=Double(gta.z)
        let m23=2*(y*z-w*x),pitch=asin(-min(1,max(-1,m23)))
        if abs(m23)<0.9999999 {
            return(-Float(atan2(2*(x*z+w*y),1-2*(x*x+y*y))),Float(pitch),-Float(atan2(2*(x*y+w*z),1-2*(x*x+z*z))))
        }
        return(-Float(atan2(-2*(x*z-w*y),1-2*(y*y+z*z))),Float(pitch),0)
    }
    /// The final four bytes of driver sync are a vehicle-specific union.
    /// On aircraft with retractable gear the separate landing gear byte is 1 when raised.
    static let retractableAircraft: Set<Int> = [476, 519, 520, 553, 577, 592]

    static func flightKit(model: Int, gearRaised: Bool, thrust: UInt32, previous: [Float]?) -> [Float]? {
        guard retractableAircraft.contains(model) else { return nil }
        var kit = [Float](repeating: 0, count: 7)
        if model == 520 {
            // Preserve the last displayable angle when a third-party peer sends
            // a packed value outside the supported open.mp reactor range.
            kit[5] = thrust <= 5000 ? Float(thrust) / 5000 : previous.flatMap { $0.indices.contains(5) ? $0[5] : nil } ?? 1
        }
        kit[6] = gearRaised ? 1 : 0
        return kit
    }

    struct SteeringSample {
        let start: Float
        let target: Float
        let changedAt: Double

        func value(at time: Double) -> Float {
            // The local solver closes one fifth of the remaining gap per 20 ms tick.
            let remaining = Float(pow(0.8, max(0, time - changedAt) * 50))
            return target + (start - target) * remaining
        }

        func updating(to input: Float, at time: Double) -> Self {
            if target == input { return self }
            return Self(start: value(at: time), target: input, changedAt: time)
        }
    }

    /// Legacy vehicle damage masks from open.mp Shared/NetCode/vehicle.hpp.
    /// RPC24 uses signed byte states: -1 leaves a parameter unspecified.
    /// The field order is documented by open.mp Shared/NetCode/vehicle.hpp.
    struct VehicleParameters: Equatable {
        var engine: Bool?, lights: Bool?, alarm: Bool?, locked: Bool?
        var bonnet: Bool?, boot: Bool?, objective: Bool?, siren: Bool?
        private(set) var doors: [Bool?] = Array(repeating: nil, count: 4)
        private(set) var windows: [Bool?] = Array(repeating: nil, count: 4)
        var nativeDoors: [Bool?] { [bonnet, boot] + doors }

        func applying(_ update: Self) -> Self {
            // Unspecified bytes do not issue an actuator change. A new
            // vehicle stream creates a fresh parameter owner instead.
            var value = self
            value.engine = update.engine ?? engine; value.lights = update.lights ?? lights
            value.alarm = update.alarm ?? alarm; value.locked = update.locked ?? locked
            value.bonnet = update.bonnet ?? bonnet; value.boot = update.boot ?? boot
            value.objective = update.objective ?? objective; value.siren = update.siren ?? siren
            for index in 0..<4 {
                value.doors[index] = update.doors[index] ?? doors[index]
                value.windows[index] = update.windows[index] ?? windows[index]
            }
            return value
        }

        static func read(from reader: inout Reader) throws -> Self {
            var flags: [Bool?] = []
            for _ in 0..<16 {
                switch try reader.integer(1) {
                case 0: flags.append(false)
                case 1: flags.append(true)
                case 255: flags.append(nil)
                default: throw Error.invalid
                }
            }
            var value = Self()
            value.engine = flags[0]; value.lights = flags[1]
            value.alarm = flags[2]; value.locked = flags[3]
            value.bonnet = flags[4]; value.boot = flags[5]
            value.objective = flags[6]; value.siren = flags[7]
            value.doors = Array(flags[8..<12]); value.windows = Array(flags[12..<16])
            return value
        }
    }

    struct VehicleDamage: Equatable {
        var panels: UInt32 = 0
        var doors: UInt32 = 0
        var lights: UInt8 = 0
        var tyres: UInt8 = 0

        static func read(from reader: inout Reader) throws -> Self {
            let panels = try reader.integer(4), doors = try reader.integer(4)
            let lights = UInt8(try reader.integer(1)), tyres = UInt8(try reader.integer(1))
            return Self(panels: panels, doors: doors, lights: lights, tyres: tyres)
        }

        init(panels: UInt32 = 0, doors: UInt32 = 0, lights: UInt8 = 0, tyres: UInt8 = 0) {
            self.panels = panels
            self.doors = doors
            self.lights = lights
            self.tyres = tyres
        }

        init?(nativeAppearance: String, previous: Self) {
            let bytes = Array(nativeAppearance.utf8)
            guard bytes.count == 19, bytes.allSatisfy({ (48...52).contains($0) }) else { return nil }
            self = previous
            let values = bytes.map { UInt32($0 - 48) }
            let oldValues = previous.nativeAppearance.utf8.map { UInt32($0 - 48) }
            // Unchanged native slots retain precise stock states and unsupported mask bits.
            for index in 0..<4 where values[index] != oldValues[index] {
                let value = values[index], look = value >= 3 ? value - 3 : value
                let damaged: UInt32 = look == 1 ? 2 : 0
                let state: UInt32 = look == 2 ? 4 : damaged | (value >= 3 ? 1 : 0)
                let shift = index * 8
                doors = (doors & ~(UInt32(7) << shift)) | (state << shift)
            }
            for (panel, part) in [(0,6),(1,7),(4,8),(5,9),(6,10)] where values[part] != oldValues[part] {
                let look = values[part]
                let damaged: UInt32 = look == 1 || look == 4 ? 1 : 0
                let state: UInt32 = look == 2 ? 3 : damaged
                let shift = panel * 4
                panels = (panels & ~(UInt32(15) << shift)) | (state << shift)
            }
            lights &= ~UInt8(69)
            if values[11] == 1 { lights |= 1 }
            if values[12] == 1 { lights |= 4 }
            if values[13] == 1 || values[14] == 1 { lights |= 64 }
            tyres &= ~UInt8(15)
            for (index, bit) in [3,2,1,0].enumerated() where values[15 + index] > 0 { tyres |= 1 << bit }
        }

        var nativeAppearance: String {
            var parts = [Int](repeating: 0, count: 11)
            for door in 0..<4 {
                let state = Int((doors >> (door * 8)) & 7)
                let look = state & 4 != 0 ? 2 : state & 2 != 0 ? 1 : 0
                parts[door] = look == 2 ? 2 : look + (state & 1 != 0 ? 3 : 0)
            }
            // Native draw slots cover front wings, windscreen and both bumpers.
            for (panel, part) in [(0,6),(1,7),(4,8),(5,9),(6,10)] {
                let state = (panels >> (panel * 4)) & 15
                parts[part] = state == 3 ? 2 : state > 0 ? 1 : 0
            }
            let lamps = [lights & 1, (lights >> 2) & 1, (lights >> 6) & 1, (lights >> 6) & 1].map(Int.init)
            let wheels = [3,2,1,0].map { Int((tyres >> $0) & 1) }
            return (parts + lamps + wheels).map(String.init).joined()
        }
    }

    struct Car {
        var id:UInt16;var position:SIMD3<Float>;var quaternion:SIMD4<Float>
        var velocity=SIMD3<Float>.zero;var health:Float=1000
        var playerHealth:UInt8=100,armour:UInt8=0,weapon:UInt8=0,siren:UInt8=0,gear:UInt8=0
        var specialKeys:UInt8=0
        var lr:Int16=0,ud:Int16=0,keys:UInt16=0,trailer:UInt16=0;var trainSpeed:Float=0
        var hydraThrust: UInt32?

        mutating func applyFlightKit(_ kit: [NSNumber]?, model: Int) {
            gear = 0
            hydraThrust = nil
            guard NativeSAMPProtocol.retractableAircraft.contains(model) else { return }
            gear = kit.flatMap { $0.indices.contains(6) ? $0[6].doubleValue : nil } == 1 ? 1 : 0
            guard model == 520 else { return }
            let tilt = kit.flatMap { $0.indices.contains(5) ? $0[5].doubleValue : nil } ?? 1
            hydraThrust = tilt.isFinite ? UInt32((min(1, max(0, tilt)) * 5000).rounded()) : 5000
        }
    }
    static func car(_ frame:Car)throws->Data {
        guard frame.id>0,frame.health.isFinite,frame.trainSpeed.isFinite,frame.weapon<=46,frame.specialKeys<=3,
              [frame.position,frame.velocity].allSatisfy({$0.x.isFinite && $0.y.isFinite && $0.z.isFinite}),
              [frame.quaternion.x,frame.quaternion.y,frame.quaternion.z,frame.quaternion.w].allSatisfy(\.isFinite)else{throw Error.invalid}
        var w=Writer();w.integer(200,size:1);w.integer(UInt32(frame.id),size:2)
        for v in [UInt16(bitPattern:frame.lr),UInt16(bitPattern:frame.ud),frame.keys]{w.integer(UInt32(v),size:2)}
        for v in [frame.quaternion.x,frame.quaternion.y,frame.quaternion.z,frame.quaternion.w]{w.float(v)}
        w.vector(frame.position);w.vector(frame.velocity);w.float(frame.health)
        for v in [frame.playerHealth,frame.armour,frame.weapon | (frame.specialKeys << 6),frame.siren,frame.gear]{w.integer(UInt32(v),size:1)}
        w.integer(UInt32(frame.trailer),size:2)
        w.integer(frame.hydraThrust ?? frame.trainSpeed.bitPattern,size:4)
        return w.data
    }
    /// Packet209 transports an unoccupied model origin and its physical GTA
    /// right/forward basis. The server alone adds the sending player's ID.
    struct Unoccupied {
        let id:UInt16
        var seat:UInt8=0
        var right=SIMD3<Float>(1,0,0),forward=SIMD3<Float>(0,1,0)
        var position:SIMD3<Float>
        var velocity=SIMD3<Float>.zero,angularVelocity=SIMD3<Float>.zero
        var health:Float=1000

        var valid:Bool {
            func length(_ p:SIMD3<Float>)->Double {
                sqrt(Double(p.x)*Double(p.x)+Double(p.y)*Double(p.y)+Double(p.z)*Double(p.z))
            }
            let dot=Double(right.x)*Double(forward.x)+Double(right.y)*Double(forward.y)+Double(right.z)*Double(forward.z)
            return id>0 && id != .max && health.isFinite &&
                [right,forward,position,velocity,angularVelocity].allSatisfy{$0.x.isFinite && $0.y.isFinite && $0.z.isFinite} &&
                abs(length(right)-1)<0.000001 && abs(length(forward)-1)<0.000001 && abs(dot)<0.000001 &&
                max(abs(angularVelocity.x),max(abs(angularVelocity.y),abs(angularVelocity.z)))<=1
        }

        /// Same Z-up physical basis and YXZ convention as nativeAngles. A
        /// vehicle's local+Y is forward; do not treat Roll as Euler roll.
        var angles:(heading:Float,pitch:Float,roll:Float) {
            // Valid f32 axes still have unit-length rounding. Normalize before
            // the pole test; otherwise a vertical body can acquire arbitrary yaw.
            let f=SIMD3<Double>(forward),r=SIMD3<Double>(right)
            let fn=sqrt(f.x*f.x+f.y*f.y+f.z*f.z),rn=sqrt(r.x*r.x+r.y*r.y+r.z*r.z)
            let normalized=f/fn,right=r/rn
            let vertical=min(1,max(-1,normalized.z))
            let pitch=Float(asin(vertical))
            if abs(vertical)>=0.9999999 {return(Float(atan2(-right.y,right.x)),pitch,0)}
            let upZ=right.x*normalized.y-right.y*normalized.x
            return(Float(atan2(normalized.x,normalized.y)),pitch,Float(atan2(-right.z,upZ)))
        }
    }

    static func unoccupied(_ frame:Unoccupied)throws->Data {
        guard frame.valid else{throw Error.invalid}
        var w=Writer();w.integer(209,size:1);w.integer(UInt32(frame.id),size:2);w.integer(UInt32(frame.seat),size:1)
        for value in [frame.right,frame.forward,frame.position,frame.velocity,frame.angularVelocity]{w.vector(value)}
        w.float(frame.health);return w.data
    }

    static func remoteUnoccupied(_ data:Data)throws->(UInt16,Unoccupied) {
        guard data.count==70 else{throw Error.truncated}
        var r=try Reader(data);guard try r.integer(1)==209 else{throw Error.invalid}
        let player=UInt16(try r.integer(2)),id=UInt16(try r.integer(2)),seat=UInt8(try r.integer(1))
        let right=try r.vector(),forward=try r.vector(),position=try r.vector(),velocity=try r.vector(),angular=try r.vector(),health=try r.float()
        let frame=Unoccupied(id:id,seat:seat,right:right,forward:forward,position:position,velocity:velocity,angularVelocity:angular,health:health)
        guard player != .max,frame.valid else{throw Error.invalid};return(player,frame)
    }

    /// Packet 210 carries an uncompressed GTA quaternion in w,x,y,z order.
    /// Only a server broadcast includes the sending player's ID.
    struct Trailer {
        let id: UInt16
        var position: SIMD3<Float>
        let rotation: SIMD4<Float>
        let velocity: SIMD3<Float>
        let angularVelocity: SIMD3<Float>

        var valid: Bool {
            let norm = rotation.x*rotation.x + rotation.y*rotation.y + rotation.z*rotation.z + rotation.w*rotation.w
            return id > 0 && id != UInt16.max && norm.isFinite && abs(norm - 1) < 0.01 &&
                [position, velocity, angularVelocity].allSatisfy { $0.x.isFinite && $0.y.isFinite && $0.z.isFinite }
        }
    }

    static func trailer(_ frame: Trailer) throws -> Data {
        guard frame.valid else { throw Error.invalid }
        var w = Writer()
        w.integer(210, size: 1)
        w.integer(UInt32(frame.id), size: 2)
        w.vector(frame.position)
        for component in [frame.rotation.x, frame.rotation.y, frame.rotation.z, frame.rotation.w] { w.float(component) }
        w.vector(frame.velocity)
        w.vector(frame.angularVelocity)
        return w.data
    }

    static func remoteTrailer(_ data: Data) throws -> (player: UInt16, frame: Trailer) {
        var r = try Reader(data)
        guard try r.integer(1) == 210 else { throw Error.invalid }
        let player = UInt16(try r.integer(2)), id = UInt16(try r.integer(2))
        let position = try r.vector(), rotation = try SIMD4(r.float(), r.float(), r.float(), r.float())
        let frame = try Trailer(id: id, position: position, rotation: rotation, velocity: r.vector(), angularVelocity: r.vector())
        guard frame.valid, r.remaining == 0 else { throw Error.invalid }
        return (player, frame)
    }

    struct RemotePassenger {
        let playerID: UInt16
        let vehicleID: UInt16
        let seat: Int
        let health: Int
        let armour: Int
        let weapon: Int
        let position: SIMD3<Float>
        var driveBy = false
        var cuffed = false
        var keys: UInt16 = 0
        var axes = SIMD2<Int16>.zero
        var specialKeys: UInt8 = 0
    }

    static func passenger(vehicleID: UInt16, seat: Int, position: SIMD3<Float>,
                          health: UInt8, armour: UInt8, weapon: Int = 0, driveBy: Bool = false,
                          cuffed: Bool = false, keys: UInt16 = 0, lr: Int16 = 0, ud: Int16 = 0,
                          specialKeys: UInt8 = 0) throws -> Data {
        guard vehicleID > 0, (1...63).contains(seat),
              (0...46).contains(weapon), specialKeys <= 3,
              (-128...128).contains(lr), (-128...128).contains(ud),
              [position.x, position.y, position.z].allSatisfy(\.isFinite) else { throw Error.invalid }
        var writer = Writer()
        writer.integer(211, size: 1)
        writer.integer(UInt32(vehicleID), size: 2)
        let flags = UInt32(seat) | (driveBy ? 0x40 : 0) | (cuffed ? 0x80 : 0) |
            UInt32(weapon) << 8 | UInt32(specialKeys) << 14
        writer.integer(flags, size: 2)
        writer.integer(UInt32(health), size: 1)
        writer.integer(UInt32(armour), size: 1)
        writer.integer(UInt32(UInt16(bitPattern: lr)), size: 2)
        writer.integer(UInt32(UInt16(bitPattern: ud)), size: 2)
        writer.integer(UInt32(keys), size: 2)
        writer.vector(position)
        return writer.data
    }

    /// Server broadcast layout from open.mp v1.6.7.3218 Shared/NetCode/vehicle.hpp.
    static func remotePassenger(_ data: Data) throws -> RemotePassenger {
        var reader = try Reader(data)
        guard try reader.integer(1) == 211 else { throw Error.unsupported }
        let playerID = UInt16(try reader.integer(2))
        let vehicleID = UInt16(try reader.integer(2))
        let flags = try reader.integer(2)
        let seat = Int(flags & 0x3f)
        guard vehicleID > 0, seat > 0 else { throw Error.invalid }
        let health = Int(try reader.integer(1))
        let armour = Int(try reader.integer(1))
        let lr = Int16(bitPattern: UInt16(try reader.integer(2)))
        let ud = Int16(bitPattern: UInt16(try reader.integer(2)))
        let keys = UInt16(try reader.integer(2))
        let position = try reader.vector()
        guard reader.remaining == 0 else { throw Error.invalid }
        return RemotePassenger(playerID: playerID, vehicleID: vehicleID, seat: seat,
                               health: health, armour: armour, weapon: Int((flags >> 8) & 0x3f),
                               position: position, driveBy: flags & 0x40 != 0, cuffed: flags & 0x80 != 0,
                               keys: keys, axes: SIMD2(lr, ud), specialKeys: UInt8(flags >> 14))
    }

    static func bullet(weapon:Int,origin:SIMD3<Float>,hit:SIMD3<Float>,target:UInt16?,offset:SIMD3<Float> = .zero)throws->Data{
        guard (0...46).contains(weapon),[origin,hit,offset].allSatisfy({$0.x.isFinite && $0.y.isFinite && $0.z.isFinite})else{throw Error.invalid}
        var w=Writer();w.integer(206,size:1);w.integer(target == nil ? 0:1,size:1);w.integer(UInt32(target ?? 65535),size:2)
        w.vector(origin);w.vector(hit);w.vector(offset);w.integer(UInt32(weapon),size:1);return w.data
    }
    static func damage(taking:Bool,player:UInt16,amount:Float,weapon:Int,body:Int=3)throws->Data{
        guard amount.isFinite,amount>0,amount<=10000,(0...54).contains(weapon),(3...9).contains(body)else{throw Error.invalid}
        var w=Writer();w.bit(taking);w.integer(UInt32(player),size:2);w.float(amount);w.integer(UInt32(weapon),size:4);w.integer(UInt32(body),size:4);return rpc(115,w)
    }
}
