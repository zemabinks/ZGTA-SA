// SPDX-License-Identifier: AGPL-3.0-only
final class Audio {
    // ACTUAL_AUDIO_TYPES
    var installedOnly=true, loadedSampleCount=0
    var data:[String:Data]=[:], samples:[String:Sample]=[:]
    var road:[String:[NSNumber]]=[:], aircraft:[String:[Any]]=[:], boats:[String:NSNumber]=[:]
    var special:[String:[Any]]=[:], weapons:[String:[NSNumber]]=[:], reloads:[String:[NSNumber]]=[:]
    var streamSounds:[String:StreamSound]=[:], sirens:[String:String]=[:], sirenModels=Set<Int>()
    var swings:[String:NSNumber]=["99":99], meleeHits:[String:[NSNumber]]=["99":[99]]
    var footstepAudio:NativeFootstepAudio?, footstepSettings:Footsteps?
    var played:[String]=[]
    func once(_ sample:String,rate:Float=1,gain:Float=1) {
        // Inert playback boundary: unavailable installed samples stay silent.
        if data[sample] != nil {played.append(sample)}
    }
    // ACTUAL_AUDIO_METHODS
}
struct NativeMeleeEvent {var weapon:Int}
struct Target {var id:String="victim"}
enum NativeMeleeTargeting {
    static var target:Target?=Target()
    static func select(event:NativeMeleeEvent,candidates:[Int],visible:(Int)->Bool)->Target?{target}
}
final class Renderer {
    var onMeleeSwing:((Int)->Void)?
    var swimming=false,isChuting=false,hasNativeFootMeleeTiming=true,canEmitFootCombatMarker=true,hit=true
    func strikeInstalledCivilian(_ event:NativeMeleeEvent)->Bool{hit}
    func hasClearShot(_ n:Int)->Bool{true}
}
final class Network {
    struct Player {var name:String}
    var health=100,passive=false,admit=true,hit=true,players:[String:Player]=[:]
    func recordMeleeStrike(weapon:Int)->Bool{admit}
    func sendMeleeHit(to:String,weapon:Int)->Bool{hit}
}
final class Weapons {
    struct Current {var isMelee=true}
    var selected=0,current=Current(),canFire=true
}
final class Controller {
    struct Cycle {var busy=false}
    final class Label {var text=""}
    var renderer:Renderer?=Renderer(), applicationActive=true, presentedViewController:Int?,currentVehicle:Int?
    var weaponCycle=Cycle(),network=Network(),weapons=Weapons(),status=Label(),audio=Audio()
    var canUseOfflineMelee=true,recordIsolatedGameplay=true,isolatedUnarmedStrikes=0,meleeCandidates:[Int]=[]
    func connect() {
        // ACTUAL_SWING_BRIDGE
    }
    // ACTUAL_HIT_METHOD
}
var checks=0
func check(_ value:Bool,_ message:String){checks+=1;precondition(value,message)}
func put<T:FixedWidthInteger>(_ n:T,_ data:inout Data){var n=n.littleEndian;withUnsafeBytes(of:&n){data.append(contentsOf:$0)}}
let work=URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
var packs=Data(repeating:0,count:104),lookup=Data(),general=Data()
packs.replaceSubrange(52..<57,with:Data("GENRL".utf8))
for bank in 0..<144 {
    lookup.append(contentsOf:[1,0,0,0]);put(UInt32(general.count),&lookup);put(UInt32(96*8),&lookup)
    var header=Data();put(UInt32(96),&header)
    for slot in 0..<400 {put(UInt32(slot*8),&header);put(Int32(-1),&header);put(UInt16(12000),&header);put(UInt16(0),&header)}
    general.append(header)
    for slot in 0..<96 {for frame in 0..<4 {put(Int16(bank*100+slot+frame),&general)}}
}
let genrl=work.appendingPathComponent("authored-GENRL");try general.write(to:genrl)
let payload=try NativeOriginalVehicleSFX.prepare(packNames:packs,bankLookup:lookup,general:genrl)
let library=try NativeOriginalVehicleSFX.decode(payload)
check(library.format=="VSF8","New conversion did not include melee resources")
let oldSlots=Set(NativeOriginalEffectRoutes.weapons.values.flatMap{$0.prefix(5).filter{$0>=0}.map(Int.init)})
    .union(NativeOriginalEffectRoutes.reloads.values.flatMap{$0})
    .union(NativeOriginalEffectRoutes.streams.values.filter{$0.bank==143}.map(\.slot))
let legacySamples=library.samples.filter {key,_ in !key.hasPrefix("143_") || oldSlots.contains(Int(key.split(separator:"_")[1])!)}
check(legacySamples.count==121,"Authored legacy coverage changed")
var legacy=Data("VSF7".utf8);put(UInt32(legacySamples.count),&legacy);legacy.append(payload[8..<72])
for key in legacySamples.keys.sorted(by:{a,b in
    let x=a.split(separator:"_").map{Int($0)!},y=b.split(separator:"_").map{Int($0)!}
    return x[0]==y[0] ? x[1]<y[1]:x[0]<y[0]
}) {
    let sample=legacySamples[key]!,id=key.split(separator:"_").map{Int($0)!}
    put(UInt16(id[0]),&legacy);put(UInt16(id[1]),&legacy);put(UInt32(sample.rate),&legacy)
    put(Int32(sample.loop),&legacy);put(UInt32(sample.frames),&legacy);legacy.append(sample.wav.dropFirst(44))
}
let previous=try NativeOriginalVehicleSFX.decode(legacy)
check(previous.format=="VSF7" && previous.samples==legacySamples,"Old receipt no longer decodes unchanged")
let upgraded=try NativeOriginalVehicleSFX.verifiedUpgrade(payload,for:previous)
check(upgraded.samples.count>previous.samples.count && previous.samples.allSatisfy{upgraded.samples[$0.key]==$0.value},"Upgrade changed old PCM")
var wrong=previous;wrong.sourceTables=Data(repeating:0,count:64)
do {_=try NativeOriginalVehicleSFX.verifiedUpgrade(payload,for:wrong);preconditionFailure("Unrelated disc accepted")}
catch is NativeOriginalVehicleSFX.Failure {checks+=1}
let audio=Audio();audio.useInstalledSounds(vehicle:library,foot:nil)
check(audio.swings["99"]==nil && audio.meleeHits["99"]==nil,"Previous world routes survived installed replacement")
for id in 0...15 {
    audio.played=[];audio.swing(weapon:id)
    let swing=id==9 ? []:["143_\(NativeOriginalEffectRoutes.meleeSwings[id] ?? 86)"]
    check(audio.played==swing,"Wrong swing for weapon \(id)")
    audio.played=[]
    for _ in 0..<32 {audio.meleeHit(weapon:id)}
    check(audio.played.count==32 && audio.played.allSatisfy{NativeOriginalEffectRoutes.meleeHits[id]!.map{"143_\($0)"}.contains($0)},"Missing/wrong installed impact \(id)")
    for offline in [true,false] {
        let c=Controller();c.audio=audio;c.canUseOfflineMelee=offline;c.weapons.selected=id;c.connect()
        audio.played=[];c.renderer!.onMeleeSwing?(id);check(audio.played==swing,"Controller discarded swing weapon \(id)")
        audio.played=[];check(c.consumeFootMeleeHit(.init(weapon:id)),"Valid marker rejected")
        check(audio.played.count==1 && NativeOriginalEffectRoutes.meleeHits[id]!.map{"143_\($0)"}.contains(audio.played[0]),"Controller discarded impact weapon \(id)")
        audio.played=[]
        if offline {c.renderer!.hit=false}else{c.network.hit=false}
        check(c.consumeFootMeleeHit(.init(weapon:id)) && audio.played.isEmpty,"Miss played impact")
        c.applicationActive=false
        check(!c.consumeFootMeleeHit(.init(weapon:id)) && audio.played.isEmpty,"Inactive task played impact")
    }
}
audio.useInstalledSounds(vehicle:previous,foot:nil)
check(audio.meleeHits.isEmpty && audio.swings.isEmpty,"Old pack invented missing melee resources")
audio.played=[];audio.meleeHit(weapon:4);check(audio.played.isEmpty,"Missing sample fabricated an impact")
audio.useInstalledSounds(vehicle:nil,foot:nil)
check(audio.loadedSampleCount==0 && audio.data.isEmpty && audio.meleeHits.isEmpty,"Removed pack retained routes or resources")
audio.installedOnly=false;audio.swings=["4":99];audio.useInstalledSounds(vehicle:nil,foot:nil)
check(audio.swings["4"]==99,"Installed path replaced live streamed routing")
if CommandLine.arguments.count==5 {
    func chunk(_ tag:String,_ wav:Data)->Data {
        func word(_ at:Int)->Int {wav.withUnsafeBytes{Int(UInt32(littleEndian:$0.loadUnaligned(fromByteOffset:at,as:UInt32.self)))}}
        precondition(wav.count>=12 && wav.prefix(4)==Data("RIFF".utf8) && wav[8..<12]==Data("WAVE".utf8) && word(4)==wav.count-8)
        var at=12
        while at+8<=wav.count {
            let size=word(at+4);precondition(size<=wav.count-at-8)
            if wav[at..<at+4]==Data(tag.utf8){return wav.subdata(in:at+8..<at+8+size)}
            at+=8+size+size%2
        }
        preconditionFailure("Missing authenticated WAV chunk "+tag)
    }
    let root=URL(fileURLWithPath:CommandLine.arguments[2]),reference=try JSONSerialization.jsonObject(with:Data(contentsOf:URL(fileURLWithPath:CommandLine.arguments[3]))) as! [String:Any]
    let waves=URL(fileURLWithPath:CommandLine.arguments[4],isDirectory:true)
    let samples=reference["samples"] as! [String:[String:Any]]
    let owned=try NativeOriginalVehicleSFX.prepare(packNames:Data(contentsOf:root.appendingPathComponent("CONFIG/PakFiles.dat")),bankLookup:Data(contentsOf:root.appendingPathComponent("CONFIG/BankLkup.dat")),general:root.appendingPathComponent("SFX/GENRL"))
    let decoded=try NativeOriginalVehicleSFX.decode(owned)
    for (name,sample) in decoded.samples {
        let expected=samples[name]!
        let archived=try Data(contentsOf:waves.appendingPathComponent("b"+name+".wav"))
        check(expected["sha256"] as! String==SHA256.hash(data:archived).map{String(format:"%02x",$0)}.joined(),"Reference WAV authentication failed \(name)")
        check(chunk("fmt ",archived)==chunk("fmt ",sample.wav) && chunk("data",archived)==chunk("data",sample.wav),"Owned format/PCM differs \(name)")
        check(expected["frames"] as! Int==sample.frames && expected["rate"] as! Int==sample.rate && expected["loop"] as! Int==sample.loop,"Owned metadata differs \(name)")
    }
    check(decoded.format=="VSF8","Owned conversion fell back to an old pack")
    try owned.write(to:work.appendingPathComponent("owned-sounds.bin"))
    print("PASS actual owned GENRL: \(decoded.samples.count) original WAV/metadata comparisons, \(owned.count) bytes; no ISO import or playback device")
}
print("PASS installed melee audio: \(checks) conversion/upgrade, resource replacement, actual swing/hit bridge and miss/task checks; inert playback sink")
