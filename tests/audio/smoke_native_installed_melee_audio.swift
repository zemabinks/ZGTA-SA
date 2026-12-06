// SPDX-License-Identifier: AGPL-3.0-only
final class Audio {
    // ACTUAL_AUDIO_TYPES
    var installedOnly=true, suspended=false, loadedSampleCount=0
    var lastPickupSoundTime:TimeInterval?
    var minigunAudio=NativeMinigunAudioTask()
    var loops=Set<String>()
    var startedLoops:[String:String]=[:], loopPans:[String:Float]=[:]
    var data:[String:Data]=[:], samples:[String:Sample]=[:]
    var road:[String:[NSNumber]]=[:], aircraft:[String:[Any]]=[:], boats:[String:NSNumber]=[:]
    var trains:[String:[NSNumber]]=["stale":[132,131]]
    var special:[String:[Any]]=[:], weapons:[String:[NSNumber]]=[:], reloads:[String:[NSNumber]]=[:]
    var streamSounds:[String:StreamSound]=[:], sirens:[String:String]=[:], sirenModels=Set<Int>()
    var swings:[String:NSNumber]=["99":99], meleeHits:[String:[NSNumber]]=["99":[99]]
    var footstepAudio:NativeFootstepAudio?, footstepSettings:Footsteps?
    var played:[String]=[], pans:[Float]=[]
    func once(_ sample:String,rate:Float=1,gain:Float=1,pan:Float=0) {
        // Inert playback boundary: unavailable installed samples stay silent.
        if data[sample] != nil {played.append(sample);pans.append(pan)}
    }
    func loop(_ id:String,sample:String,rate:Float,gain:Float,pan:Float=0) {
        guard data[sample] != nil else {stopLoop(id);return}
        loops.insert(id);startedLoops[id]=sample;loopPans[id]=pan
    }
    func stopLoop(_ id:String) {loops.remove(id)}
    // ACTUAL_AUDIO_METHODS
}
struct NativeMeleeEvent {var weapon:Int;var attack=1;var aside:String?=nil}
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
    var health=100,armour=0,passive=false,admit=true,hit=true,players:[String:Player]=[:]
    func recordMeleeStrike(weapon:Int)->Bool{admit}
    func sendMeleeHit(to:String,weapon:Int,attack:Int=1,aside:String?=nil)->Bool{hit}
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
final class PickupController {
    enum World {case offline, multiplayer}
    final class Clock {var seconds=100.0}
    final class Weapons {
        var accepted=true,swapped=false
        func collectOfflineWeapon(_ id:Int,amount:Int,swap:Bool)->Bool{swapped=swap;return accepted}
    }
    var installedWorld:World? = .offline,installedWorldReady=true,acceptsHeldInput=true
    var network=Network(),offlineDamageRemainder=0.0,audio=Audio(),weapons=Weapons(),offlineActionTime=Clock()
    var offlineArmourDamageRemainder: Double?
    func applyOfflineVitals(_ value:NativeInstalledWalkResume.Vitals){network.health=value.health;network.armour=value.armour;offlineDamageRemainder=value.damageRemainder}
    // ACTUAL_PICKUP_BRIDGES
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
check(library.format=="VSFA" && library.samples.count==156,"New conversion did not include all minigun resources")
let oldSlots=Set(NativeOriginalEffectRoutes.weapons.values.flatMap{$0.prefix(5).filter{$0>=0}.map(Int.init)})
    .union(NativeOriginalEffectRoutes.reloads.values.flatMap{$0})
    .union(NativeOriginalEffectRoutes.streams.values.filter{$0.bank==143}.map(\.slot))
let legacySamples=library.samples.filter {key,_ in !key.hasPrefix("59_") && (!key.hasPrefix("143_") || oldSlots.contains(Int(key.split(separator:"_")[1])!))}
check(legacySamples.count==121,"Authored legacy coverage changed")
func receipt(_ samples:[String:NativeOriginalVehicleSFX.Sample],_ signature:String)->Data {
var legacy=Data(signature.utf8);put(UInt32(samples.count),&legacy);legacy.append(payload[8..<72])
for key in samples.keys.sorted(by:{a,b in
    let x=a.split(separator:"_").map{Int($0)!},y=b.split(separator:"_").map{Int($0)!}
    return x[0]==y[0] ? x[1]<y[1]:x[0]<y[0]
}) {
    let sample=samples[key]!,id=key.split(separator:"_").map{Int($0)!}
    put(UInt16(id[0]),&legacy);put(UInt16(id[1]),&legacy);put(UInt32(sample.rate),&legacy)
    put(Int32(sample.loop),&legacy);put(UInt32(sample.frames),&legacy);legacy.append(sample.wav.dropFirst(44))
}
return legacy
}
let legacy=receipt(legacySamples,"VSF7")
let previous=try NativeOriginalVehicleSFX.decode(legacy)
check(previous.format=="VSF7" && previous.samples==legacySamples,"Old receipt no longer decodes unchanged")
let upgraded=try NativeOriginalVehicleSFX.verifiedUpgrade(payload,for:previous)
check(upgraded.samples.count>previous.samples.count && previous.samples.allSatisfy{upgraded.samples[$0.key]==$0.value},"Upgrade changed old PCM")
let extraMinigun=Set([12,13,14,15,16,63].map{"143_\($0)"})
let pickupSamples=library.samples.filter{!extraMinigun.contains($0.key)}
let oldPickup=try NativeOriginalVehicleSFX.decode(receipt(pickupSamples,"VSF9"))
check(oldPickup.samples.count==150 && oldPickup.format=="VSF9","Prior pickup receipt no longer decodes")
check(try NativeOriginalVehicleSFX.verifiedUpgrade(payload,for:oldPickup).samples==library.samples,"Prior pickup upgrade changed PCM")
let oldMelee=try NativeOriginalVehicleSFX.decode(receipt(pickupSamples.filter{!$0.key.hasPrefix("59_")},"VSF8"))
check(oldMelee.samples.count==146 && oldMelee.format=="VSF8","Prior melee receipt no longer decodes")
check(try NativeOriginalVehicleSFX.verifiedUpgrade(payload,for:oldMelee).samples==library.samples,"Prior melee upgrade changed PCM")
var wrong=previous;wrong.sourceTables=Data(repeating:0,count:64)
do {_=try NativeOriginalVehicleSFX.verifiedUpgrade(payload,for:wrong);preconditionFailure("Unrelated disc accepted")}
catch is NativeOriginalVehicleSFX.Failure {checks+=1}
let audio=Audio();audio.useInstalledSounds(vehicle:library,foot:nil)
check(audio.trains.isEmpty,"Replacing the installed sound pack retained unavailable train routes")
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
for hz in [15,30,60,120] {
    let a=Audio();a.useInstalledSounds(vehicle:library,foot:nil)
    a.pickup(.weapon,at:0)
    check(a.played==["59_27","59_28"] && a.pans==[-1,1],"Original weapon stereo pair")
    for frame in 1...hz {
        let at=Double(frame)/Double(hz)
        if at+1e-9>=5.0/30 {a.pickup(.goodie,at:at);break}
        a.pickup(.goodie,at:at)
        check(a.played.count==2,"Display rate changed frontend suppression")
    }
    check(a.played==["59_27","59_28","59_16","59_17"] && a.pans==[-1,1,-1,1],"Original goodie stereo pair/cadence")
    a.pickup(.weapon,at:.nan);a.pickup(.weapon,at:-1);check(a.played.count==4,"Invalid pickup time played")
    a.suspended=true;a.pickup(.weapon,at:10);check(a.played.count==4,"Suspended pickup played")
}
let partial=Audio();partial.useInstalledSounds(vehicle:oldMelee,foot:nil);partial.pickup(.weapon,at:1)
check(partial.played.isEmpty && partial.lastPickupSoundTime==nil,"Old pack fabricated pickup audio or consumed cadence")
let c=PickupController();c.audio.useInstalledSounds(vehicle:library,foot:nil)
check(c.collectOfflineWeaponPickup(4,amount:1) && c.audio.played==["59_27","59_28"],"Accepted weapon lost chime")
c.weapons.accepted=false;c.offlineActionTime.seconds+=1
check(!c.collectOfflineWeaponPickup(5,amount:1,swap:true) && c.audio.played.count==2 && c.weapons.swapped,"Rejected swap played chime or lost swap intent")
c.weapons.accepted=true
check(c.collectOfflineWeaponPickup(5,amount:1,swap:true) && c.audio.played.count==4,"Accepted swap lost chime")
c.offlineActionTime.seconds+=1
check(c.collectOfflineGoodie(.armour) && c.network.armour==100 && c.audio.played.suffix(2)==["59_16","59_17"],"Accepted armour refill lost chime")
let total=c.audio.played.count;c.offlineActionTime.seconds+=1
check(!c.collectOfflineGoodie(.armour) && !c.collectOfflineGoodie(.health) && c.audio.played.count==total,"Full vitals played chime")
c.network.health=65
check(c.collectOfflineGoodie(.health) && c.network.health==100 && c.audio.played.count==total+2,"Accepted health refill lost chime")
c.network.health=65;c.installedWorld = .multiplayer;c.offlineActionTime.seconds+=1
check(!c.collectOfflineGoodie(.health) && c.audio.played.count==total+2,"Live world received offline chime")
// Accepted minigun sound events retain ownership even when the new frame is
// unarmed/inactive. The playback sink remains inert; actual native voices are
// a separate acceptance requirement.
for rate in [15,30,60,120] {
    var task=NativeMinigunAudioTask()
    check(task.update(delta:1.0/Double(rate),input:.inactive).layers.isEmpty,"No fabricated minigun activity")
    task.acceptedShot()
    let first=task.update(delta:1.0/Double(rate),input:.inactive,random:{0.25})
    check(first.layers.count==6 && Set(first.layers.map(\.sample))==Set([11,12,13,15,16].map{"143_\($0)"}),"Accepted last round starts all original firing roles")
    check(first.layers.first{$0.id=="left"}!.rate==first.layers.first{$0.id=="right"}!.rate,"Main stereo pitch is shared")
    check(first.layers.first{$0.id=="tailLeft"}!.rate != first.layers.first{$0.id=="tailRight"}!.rate,"Original tail uses opposite pitches")
    var stops=0,stopTime=0.0
    for frame in 1...(rate*2) {
        let value=task.update(delta:1.0/Double(rate),input:.inactive,random:{0.25})
        if value.stop {stops += 1;stopTime=Double(frame)/Double(rate)}
    }
    check(stops==1 && stopTime>0.3 && stopTime<=0.3+1.0/Double(rate)+1e-8,"Strict original inactivity deadline at \(rate) Hz")
    check(task.update(delta:0,input:.inactive).layers.isEmpty,"Stopped tail does not replay")
    let spin=task.update(delta:1.0/Double(rate),input:.spinning)
    check(spin.layers.map(\.sample)==["143_14"],"Non-firing association owns the original motor")
    task.reset()
    check(task.update(delta:0,input:.inactive).layers.isEmpty,"Cancellation discards event and tail")
}
audio.installedOnly=true;audio.useInstalledSounds(vehicle:library,foot:nil)
audio.cancelMinigunAudio();audio.startedLoops=[:];audio.played=[]
audio.updateMinigunAudio(mode:.inactive,delta:1.0/60)
check(audio.loops.isEmpty && audio.played.isEmpty,"Inactive actual audio bridge stays silent")
audio.acceptedMinigunShot();audio.updateMinigunAudio(mode:.inactive,delta:1.0/60)
check(audio.loops.count==6 && Set(audio.startedLoops.values)==Set([11,12,13,15,16].map{"143_\($0)"}),"Actual audio bridge keeps accepted last-shot ownership")
check(audio.loopPans["effect:minigun:left"] == -0.6 && audio.loopPans["effect:minigun:right"] == 0.6,"Actual stereo loop routing")
for _ in 0..<60 {audio.updateMinigunAudio(mode:.inactive,delta:1.0/60)}
check(audio.loops.isEmpty && audio.played==["143_63"],"Actual expiry plays original stop exactly once")
audio.startedLoops=[:];audio.updateMinigunAudio(mode:.spinning,delta:1.0/60)
check(audio.startedLoops==["effect:minigun:spin":"143_14"],"Actual non-firing motor route")
audio.cancelMinigunAudio();audio.startedLoops=[:];audio.played=[];audio.suspended=true
audio.acceptedMinigunShot();audio.updateMinigunAudio(mode:.firing,delta:0.1)
audio.suspended=false;audio.updateMinigunAudio(mode:.inactive,delta:0.1)
check(audio.loops.isEmpty && audio.startedLoops.isEmpty && audio.played.isEmpty,"Suspended input cannot queue a sound replay")
audio.acceptedMinigunShot();audio.updateMinigunAudio(mode:.inactive,delta:0)
audio.useInstalledSounds(vehicle:oldPickup,foot:nil)
check(audio.loops.isEmpty,"Resource replacement stops old minigun voices")
audio.startedLoops=[:];audio.acceptedMinigunShot();audio.updateMinigunAudio(mode:.inactive,delta:1.0/60)
check(audio.startedLoops==["effect:minigun:left":"143_11"],"Older pack keeps only its real available layer; no invented samples")
audio.cancelMinigunAudio()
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
    check(decoded.format=="VSFA" && decoded.samples.count==156,"Owned conversion fell back to an old pack")
    try owned.write(to:work.appendingPathComponent("owned-sounds.bin"))
    print("PASS actual owned GENRL: \(decoded.samples.count) original WAV/metadata comparisons, \(owned.count) bytes; no ISO import or playback device")
}
print("PASS installed combat/pickup audio: \(checks) conversion/upgrade, resource replacement, actual dispatch, stereo/cadence and accepted/rejected collection checks; inert playback sink")
