// SPDX-License-Identifier: AGPL-3.0-only
// Invented rows exercise the real decoder and renderer binding without game files.
final class ClipDurations {
    let values: [String:Double]
    init(_ values: [String:Double]) { self.values = values }
    func duration(of name: String) -> Double? { values[name] }
}
final class Binding {
    var installedWeaponAnimations: [Int: [Int: NativeFootWeaponAnimation]] = [:]
    struct Section { var installedFirearms: [Int: [NativeISOWeaponModels.Firearm]] }
    var installedSection: Section?
    var skeletalLibrary: ClipDurations?
    var footWeaponDefinitions: [Int:NativeFootWeaponAnimation] = [:]
    init(_ clips: [String:Double]) { skeletalLibrary = .init(clips) }
    // ACTUAL_BIND
}
var checks = 0
func require(_ value: @autoclosure () -> Bool, _ label: String) {
    checks += 1; precondition(value(), label)
}
func row(_ flags: String, group: String = "flame", end: Int = 18) -> Data {
    // All tuning and marker values in this authored row are invented.
    Data("$ TEST_HEAVY INSTANT_HIT 30 40 362 -1 7 \(group) 40 20 0.4 0 0.2 1 0 0.8 0.7 9 \(end) 10 9 \(end) 10 24 \(flags)\n".utf8)
}
for flags: UInt32 in [0, 2, 4, 0x10, 0x20, 0x200, 0x238, 0x1038, 0x2000, 0x2238] {
    let rows = try NativeISOWeaponModels.decodeFirearms(row(String(flags,radix:16)), installed:[38])
    let binder = Binding(["flame/flame_fire": 1])
    binder.installOriginalFirearmAnimations(rows)
    if flags & 0x1000 != 0 {
        require(binder.footWeaponDefinitions[38] == nil, "Absent reload clip must not invent an animation")
        continue
    }
    let profile = binder.footWeaponDefinitions[38]!
    require(profile.clip("fire") == "flame/flame_fire", "Original association clip")
    require(profile.clip("crouchFire") == "flame/flame_fire", "Single association has no invented secondary clip")
    require(profile.clip("reload") == nil, "No fabricated reload")
    require(profile.flags?["arm"] == (flags & 2 != 0), "Arm flag")
    require(profile.flags?["heavy"] == (flags & 0x200 != 0), "Heavy flag")
    require(profile.flags?["crouchFire"] == (flags & 0x2000 != 0), "Crouch capability flag")
    require(profile.forbidsOriginalCrouch == (flags & 0x2000 == 0), "Original firearm crouch admission")
    require(profile.flags?["moveAim"] == (flags & 0x10 != 0), "Move-aim gate")
    require(profile.flags?["moveFire"] == (flags & 0x20 != 0), "Move-fire gate")
    require(profile.requiresAim == (flags & 4 != 0), "Sight flag")
    require(abs(profile.loop!.start - 0.3) < 1e-9 && abs(profile.loop!.fire - 1.0/3) < 1e-9, "Actual table markers")
}
for rate in [15,30,60,120] {
    for flags: UInt32 in [0,0x10,0x20,0x30] {
        let binder = Binding(["flame/flame_fire":1])
        binder.installOriginalFirearmAnimations(try NativeISOWeaponModels.decodeFirearms(row(String(flags,radix:16)),installed:[38]))
        let profile = binder.footWeaponDefinitions[38]!
        for aiming in [false,true] {
            let motor = NativeFootLocomotion()
            var input = NativeFootLocomotion.Input()
            input.stick = SIMD2(0,1); input.gunUp = true
            // The renderer keeps effectiveAim active for a raised whole-body gun.
            input.aiming = true; input.gunShooting = !aiming
            input.movingAim = profile.flags?["moveAim"] ?? true
            input.movingFire = profile.flags?["moveFire"] ?? true
            var ratio = 0.0
            for _ in 0..<rate {
                let frame = motor.update(delta:1.0/Double(rate),input:input)
                ratio = frame.strafe.map { simd_length($0) } ?? frame.ratio
            }
            let allowed = flags & 0x10 != 0 && (aiming || flags & 0x20 != 0)
            require(allowed ? ratio > 0 : ratio == 0, "Original aim/fire mobility gate at \(rate) Hz")
        }
    }
}
let rows = try NativeISOWeaponModels.decodeFirearms(row("238"),installed:[38])
for clips in [[:], ["flame/flame_fire":0.1]] as [[String:Double]] {
    let binder = Binding(clips); binder.installOriginalFirearmAnimations(rows)
    require(binder.footWeaponDefinitions[38] == nil, "Missing/truncated original clip rejects binding")
}
let unknown = try NativeISOWeaponModels.decodeFirearms(row("238",group:"unknown"),installed:[38])
let unavailable = Binding(["flame/flame_fire":1]); unavailable.installOriginalFirearmAnimations(unknown)
require(unavailable.footWeaponDefinitions[38] == nil, "Unknown association cannot use a generic pistol fallback")
do {
    _ = try NativeISOWeaponModels.decodeFirearms(row("238",end:9),installed:[38])
    preconditionFailure("Invalid loop accepted")
} catch { checks += 1 }
// Independently authored rows use thresholds different from the retail table.
func skillRow(_ tier: Int, _ threshold: Int, _ magazine: Int, _ flags: String) -> String {
    "$ INVENTED INSTANT_HIT 30 35 346 -1 2 colt45 " + String(magazine) +
        " 25 0 0 0 " + String(tier) + " " + String(threshold) + " 0.75 1 1 8 2 1 8 2 15 " + flags
}
let skillData = [skillRow(0,0,7,"2"),skillRow(1,150,11,"2"),skillRow(2,450,19,"802"),skillRow(3,5000,27,"2")].joined(separator:"\n")
let skillRows = try NativeISOWeaponModels.decodeFirearms(Data(skillData.utf8), installed:[22])
let skillBinding = Binding(["colt45/colt45_fire":1,"colt45/colt45_crouchfire":1])
skillBinding.installedSection = .init(installedFirearms:skillRows)
skillBinding.installOriginalFirearmAnimations(skillRows)
require(skillBinding.installedWeaponAnimations[22]?.count == 3, "Only player profiles are admitted to the renderer")
for (level, tier, capacity) in [(0,0,7),(149,0,7),(150,1,11),(449,1,11),(450,2,19),(999,2,19)] {
    let levels = [UInt16(level)] + Array(repeating:UInt16(0),count:10)
    let previous = skillBinding.footWeaponDefinitions[22]?.skill
    let changes = skillBinding.applyInstalledWeaponSkills(levels)
    require(changes.count == (previous == tier ? 0 : 1), "Do not reset an active weapon within the same tier")
    require(skillBinding.footWeaponDefinitions[22]?.skill == tier && skillBinding.footWeaponDefinitions[22]?.twin == (tier == 2), "Active animation and second hand follow the player")
    require(NativeISOWeaponModels.Firearm.playerProfile(in:skillRows[22]!, levels:levels)?.capacity == capacity, "Use the player's source magazine")
}
require(skillBinding.applyInstalledWeaponSkills([]).first?.skill == 1, "Removing legacy skills restores the standard presentation")
if CommandLine.arguments.count > 1 {
    let table = try Data(contentsOf: URL(fileURLWithPath:CommandLine.arguments[1]))
    let durations = try JSONDecoder().decode([String:Double].self,from:Data(contentsOf:URL(fileURLWithPath:CommandLine.arguments[2])))
    let owned = try NativeISOWeaponModels.decodeFirearms(table,installed:Set(22...34).union([38]))
    let binder = Binding(durations); binder.installOriginalFirearmAnimations(owned)
    require(owned.count == 14 && binder.footWeaponDefinitions.count == 14, "All original installed firearms bind")
    let gun = owned[38]!.first { $0.skill == 1 }!
    require(gun.name == "Minigun" && gun.slot == 7 && gun.capacity == 500 && gun.damage == 140, "Owner original minigun data")
    require(gun.loopFrames == SIMD3(11,12,11) && abs(gun.interval - 1.0/30) < 1e-9, "Original minigun loop")
    require(binder.footWeaponDefinitions[38]!.flags?["heavy"] == true, "Original heavy locomotion gate")
    require(binder.footWeaponDefinitions[38]!.forbidsOriginalCrouch, "Original minigun crouch restriction")
    require(!binder.footWeaponDefinitions[22]!.forbidsOriginalCrouch, "Original pistol crouch capability")
    for (id, variants) in owned {
        for level in [0, 39, 40, 199, 200, 499, 500, 998, 999] {
            let row = NativeISOWeaponModels.Firearm.playerProfile(in:variants,levels:Array(repeating:UInt16(level),count:11))
            let expected = variants.filter { $0.skill < 3 && $0.requiredStat <= level }.map(\.skill).max() ?? 1
            require(row?.skill == expected && binder.installedWeaponAnimations[id]?[expected] != nil, "Source threshold and retained clip agree")
        }
    }
    for variants in owned.values { for gun in variants {
        // Check the retained clip durations for every row, including the separate cop association.
        require(gun.animationClips(duration:{durations[$0]}) != nil, "Original skill clip compatibility id=\(gun.id) skill=\(gun.skill) group=\(gun.animationGroup) loop=\(gun.loopFrames) crouch=\(gun.crouchFrames)")
    }}
    print("PASS original 14 firearms, 37 skill rows and retained clip durations; retail runtime remains separate")
}
print("PASS installed firearm binding: \(checks) checks")

// Actual association and renderer advance methods with inert scene ownership.
final class Association {
    enum GunState { case aim, reload }
    var usesGunCycle = true, gunState = GunState.aim
    let gunCycle = NativeGunAnimation()
    var gunLoop: NativeFootWeaponAnimation.Loop? = .init(start:0.2,end:0.6,fire:0.3)
    // ACTUAL_ASSOCIATION
}
final class SpinOwner {
    var equippedWeapon = 38
    var footAnimator: Association? = Association()
    var minigunBarrel = NativeMinigunBarrel()
    var nativeWeaponStreamActive = false
    var eligibility = NativeCombatEligibility.Context()
    func combatEligibility() -> NativeCombatEligibility.Context { eligibility }
    // ACTUAL_AUDIO_MODE
    // ACTUAL_SPIN_OWNER
}
var angles: [Double] = []
for rate in [15,30,60,120] {
    var barrel = NativeMinigunBarrel()
    for frame in 0..<(rate*6) {
        barrel.step(delta:1.0/Double(rate),equipped:true,
            associationTime:frame<rate*2 ? 0.35:nil,loopEnd:frame<rate*2 ? 0.4:nil)
    }
    require(barrel.speed == 0, "Barrel coasts to rest at \(rate) Hz")
    angles.append(barrel.angle)
}
require(angles.allSatisfy { abs($0-angles[0])<1e-9 }, "Display rate cannot advance barrel phase differently")
let spin = SpinOwner(), association = spin.footAnimator!
let config = NativeGunAnimation.Configuration(loop:association.gunLoop!,length:1)
association.gunCycle.control(aim:true)
_ = association.gunCycle.step(delta:0.02,configuration:config)
require(association.gunAssociationTime != nil, "Actual active association is exposed")
for _ in 0..<18 { spin.advanceMinigunBarrel(delta:0.02) }
require(abs(spin.minigunBarrel.speed-0.45)<1e-9, "Actual renderer owner accelerates to original cap")
association.gunState = .reload
require(association.gunAssociationTime == nil, "Reload is not the firing association")
association.gunState = .aim
association.gunCycle.drop()
for _ in 0..<151 { spin.advanceMinigunBarrel(delta:0.02) }
require(spin.minigunBarrel.speed == 0, "Actual ended association releases spin-up")
let angle = spin.minigunBarrel.angle
for delta in [0.0,Double.nan,Double.infinity,1.0] { spin.advanceMinigunBarrel(delta:delta) }
require(spin.minigunBarrel.angle == angle, "Invalid/unadmitted elapsed time cannot advance phase")
spin.equippedWeapon = 22
spin.advanceMinigunBarrel(delta:0.02)
require(spin.minigunBarrel.angle == angle, "A different held weapon cannot advance this model")
var frame = simd_float4x4(simd_quatf(angle:0.7,axis:SIMD3(0,0,1)))
frame.columns.3 = SIMD4(2,3,4,1)
let expected = frame*simd_float4x4(simd_quatf(angle:Float(angle),axis:SIMD3(1,0,0)))
for _ in 0..<2 {
    let actual = spin.minigunBarrel.correction(frame:frame)*frame
    for column in 0..<4 { require(simd_distance(actual[column],expected[column])<1e-5, "Instance-local rotation retains basis/pivot") }
}
require(spin.minigunBarrel.angle == angle, "Rendering only samples phase")
let safe = spin.minigunBarrel.correction(frame:simd_float4x4(diagonal:SIMD4(0,1,1,1)))
for column in 0..<4 { require(safe[column] == matrix_identity_float4x4[column], "Singular instance cannot create invalid draw transforms") }
print("PASS actual native barrel owner, association, fixed clock and local pivot: \(checks) cumulative checks; retail runtime remains separate")

let soundOwner = SpinOwner()
soundOwner.footAnimator!.gunCycle.control(aim:true)
_ = soundOwner.footAnimator!.gunCycle.step(delta:0.02,configuration:config)
require(soundOwner.nativeMinigunAudioMode == .spinning,"Actual association owns non-firing motor")
soundOwner.eligibility.ready=false
require(soundOwner.nativeMinigunAudioMode == .spinning,"Empty/unready clip does not invent a fire event or hide an aimed motor")
soundOwner.eligibility.blocked=true
require(soundOwner.nativeMinigunAudioMode == .inactive,"Another hand owner suppresses motor")
soundOwner.eligibility.blocked=false;soundOwner.eligibility.flying=true
require(soundOwner.nativeMinigunAudioMode == .inactive,"Flight respects the original heavy weapon hand restriction")
soundOwner.eligibility.flying=false;soundOwner.nativeWeaponStreamActive=true
require(soundOwner.nativeMinigunAudioMode == .firing,"Actual accepted stream state owns firing layers")
soundOwner.equippedWeapon=0
require(soundOwner.nativeMinigunAudioMode == .inactive,"New unarmed snapshot is inactive; accepted audio event retains its separate owner")
print("PASS native minigun audio task eligibility: \(checks) cumulative checks")
