// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
let owned=URL(fileURLWithPath:CommandLine.arguments[1])
let library=NativeSkeletalAnimationLibrary(data:try Data(contentsOf:owned.appendingPathComponent("full-activity-reference.clp")))!
precondition(ActivityRequirements.requiredActivityClips.allSatisfy(library.contains),"Original activity upgrade would remain incomplete")
let rawMelee=try Data(contentsOf:owned.appendingPathComponent("melee.dat"))
let weapons=try NativeMeleeDefinitions.OriginalWeapons(weaponData:Data(contentsOf:owned.appendingPathComponent("weapon.dat")),meleeData:rawMelee,installed:[1])
let styles=try NativeMeleeDefinitions.OriginalFightingStyles(meleeData:rawMelee)
let profiles=weapons.weapons.compactMapValues{$0.animation(duration:library.duration(of:))}
struct Flight {var on=false,worn=false,chuting=false}
struct SwimBoundary {var on=false}
struct CharacterBoundary {
    struct State {var feet=SIMD3<Float>.zero}
    var state=State()
    func hasJumpClearance(feet:SIMD3<Float>)->Bool {false}
}
final class Owner {
    // ACTUAL_CONNECTION_ID
    var footWeaponDefinitions=profiles,meleeDefinitions:NativeMeleeDefinitions?=NativeMeleeDefinitions(original:weapons.weapons)
    var skeletalLibrary:NativeSkeletalAnimationLibrary?=library
    var footAnimationFrame:NativeFootAnimation.Frame?
    var footAnimator:NativeFootAnimation?=NativeFootAnimation(library:library,random:{0.25})
    let meleeStyles=NativeMeleeStyleController(),meleeInput=NativeMeleeInput(),footLocomotion=NativeFootLocomotion()
    var equippedWeapon=0,health=100,driving=false,swimming=false,climb:Int?,personalFlight=Flight()
    var weaponReady=true,weaponReloading=false,weaponTriggerHeld=false,meleeGuardHeld=false,meleeBlockHeld=false
    var meleeClock=0.0,manualAnimation=false,footLaunchRemaining:Double?,actorHeading:Float=0
    var usesClassicPlayerMovement=true,crouching=false,characterActive=false,pendingClimbPull=false,pendingSwimJump=false
    var verticalSpeed=0.0,pendingNativeJump=0.0
    var character:CharacterBoundary?
    var swimController=SwimBoundary(),pendingDive=false
    var onMeleeGroundTarget:((NativeMeleeProbe)->Bool)?,onMeleeSwing:((Int)->Void)?
    init(){meleeStyles.install(styles,duration:library.duration(of:))}
    func prepareFootAnimation(){}
    // ACTUAL_RENDERER_METHODS
    func step(_ delta:Double,running:Bool=false)->NativeFootAnimation.Frame {
        let animator=footAnimator!
        // ACTUAL_ROUTINE_ARM
        let flags=meleeControls(delta:delta,grounded:true)
        advanceMelee(flags,feet:.zero,ratio:0,delta:delta)
        var input=NativeFootAnimation.Input();input.guarding=flags.guarding;input.block=flags.blocking
        let frame=footAnimator!.update(delta:delta,input:input);footAnimationFrame=frame;return frame
    }
    var activeStyle:Int? {activeFootWeaponProfile?.meleeStyle}
    var activeDamage:Double {activeMeleeDefinition!.combo.attacks[0].damage}
}
let browser:[[String:Any]]? = try CommandLine.arguments.count>2 ?
    (JSONSerialization.jsonObject(with:Data(contentsOf:URL(fileURLWithPath:CommandLine.arguments[2]))) as? [String:Any])?["styles"] as? [[String:Any]]:nil
var checks=0
func check(_ value:Bool,_ message:String){checks+=1;precondition(value,message)}
for hz in [15,30,60,120] {
    let dt=1/Double(hz)
    for id:UInt8 in [4,5,6,7,15,16] {
        let owner=Owner();owner.setNativeFightingStyle(id)
        check(owner.requestFootMeleeAttack(alternate:true),"Original resource-backed secondary input rejected")
        var frame=owner.step(dt),hits=frame.shots.count
        let expected=styles.styles[Int(id)]!.animation(duration:library.duration(of:))!
        check(owner.activeStyle==Int(id),"Same inventory ID failed to select style")
        if id==15 || id==16 {check(owner.canNativeFootMeleeGuard,"Accepted kick/elbow profile lost ordinary guard capability")}
        if let reference=browser?.first(where:{($0["style"]as?Int)==Int(id)}) {
            let choice=owner.meleeStyles.candidate(definition:weapons.weapons[0]!.definition,profile:profiles[0]!,alternate:true)!
            let clips=reference["clips"]as! [String:Any]
            for key in ["guardIdle","guardBlock"] {
                let expected=(clips[key]as! [String:Any])["name"]as! String
                check(choice.animation.clip(key)?.split(separator:"/").last?.lowercased()==expected.lowercased(),"Guard fallback disagrees with actual archived engine")
            }
            check(abs(choice.animation.guardAt!-(reference["guardAt"]as! Double))<1e-6 && abs(choice.animation.guardTo!-(reference["guardTo"]as! Double))<1e-6,"Guard timing differs from the archived profile")
        }

        let chosen=expected.swings![0].clip
        owner.setNativeFightingStyle(id==5 ? 6:5)
        check(owner.activeStyle==Int(id),"Mid-strike server style mutation replaced accepted pose")
        for _ in 0..<hz*3 {
            frame=owner.step(dt);hits+=frame.shots.count
            if !owner.footAnimator!.firing {break}
        }
        check(hits==1,"Accepted original strike must deliver exactly one hit marker")
        check(owner.footAnimator!.armedWith==0 && owner.activeStyle==Int(id),"Routine arm erased style identity")
        check(frame.blends.contains{$0.clip==chosen} || !owner.footAnimator!.firing,"Original association not selected")

        if id==15 || id==16 {
            owner.meleeGuardHeld=true;owner.meleeBlockHeld=true
            for _ in 0..<hz {_ = owner.step(dt)}
            check(owner.nativeFootPoseClip?.hasPrefix("ped/fighta_block/")==true,"Cached rendered guard pose did not use the original fallback")
            let cached=owner.nativeFootPoseClip
            check(owner.nativeFootPoseClip==cached,"A display-only sample lost the cached rendered clip")
            owner.meleeGuardHeld=false;owner.meleeBlockHeld=false
        }
        check(owner.requestFootMeleeAttack(),"Primary punch rejected after a special attack")
        _ = owner.step(dt);check(owner.activeStyle==nil,"Primary punch retained alternate style")
    }
    for id:UInt8 in [5,6,7,15,16] {
        let remote=NativeRemoteFootAnimation(library:library,style:.init(),weapons:profiles,
            meleeDefinitions:NativeMeleeDefinitions(original:weapons.weapons),fightingStyles:styles,random:{0.25})
        var snapshot=NativeRemoteFootAnimation.Snapshot();snapshot.weapon=0;snapshot.meleeStyle=id;snapshot.meleeKeys=128
        _ = remote.update(delta:dt,nowMilliseconds:0,snapshot:snapshot)
        snapshot.meleeKeys=144
        var frame=remote.update(delta:dt,nowMilliseconds:dt*1000,snapshot:snapshot),hits=frame.shots.count
        snapshot.meleeKeys=128
        let chosen=styles.styles[Int(id)]!.animation(duration:library.duration(of:))!.swings![0].clip
        var seen=frame.blends.contains{$0.clip==chosen}
        var previousMarker=remote.animator.fired,markers=remote.animator.fired ? 1:0
        for tick in 2..<hz*3 {
            frame=remote.update(delta:dt,nowMilliseconds:Double(tick)*dt*1000,snapshot:snapshot)
            seen = seen || frame.blends.contains{$0.clip==chosen};hits+=frame.shots.count
            if remote.animator.fired && !previousMarker {markers+=1};previousMarker=remote.animator.fired
        }
        check(seen && hits==0 && markers==1,"Remote style \(id) at \(hz)Hz: seen=\(seen), hits=\(hits), markers=\(markers), firing=\(remote.animator.firing), clip=\(chosen)")
    }
}
for hz in [15,30,60,120] {
    let owner=Owner();owner.legacyLocalPlayerID=17;owner.setNativeFightingStyle(5)
    check(owner.requestFootMeleeAttack(alternate:true),"Connected style request rejected")
    _ = owner.step(1/Double(hz));check(owner.activeStyle==5,"Connected style did not take ownership")
    owner.legacyLocalPlayerID=17
    check(owner.activeStyle==5 && owner.footAnimator!.firing,"Duplicate identity replaced an accepted task")
    owner.legacyLocalPlayerID=nil
    check(owner.activeStyle==nil && owner.meleeStyles.requestedStyle==4 && !owner.footAnimator!.firing,"Disconnected identity retained an accepted style/task")
    for _ in 0..<hz {check(owner.step(1/Double(hz)).shots.isEmpty,"A disconnected task emitted an old hit marker")}
    owner.legacyLocalPlayerID=18;owner.setNativeFightingStyle(6)
    check(owner.requestFootMeleeAttack(alternate:true),"Replacement connection could not use its new style")
    _ = owner.step(1/Double(hz));check(owner.activeStyle==6,"Replacement connection retained the previous style")
}
// Reuse the installed original guard clips through the real locomotion and
// animation owners. Compare the PC eased input with the unchanged browser
// direction path; no synthetic root displacement substitutes for these clips.
for hz in [15,30,60,120] {
    func travel(original:Bool)->Double {
        let motor=NativeFootLocomotion(),animator=NativeFootAnimation(library:library,random:{0.25})
        animator.arm(profiles[0]);var firstTravel=0.0,guardSeen=false
        for tick in 0..<hz*3 {
            var control=NativeFootLocomotion.Input()
            control.originalFightingMovement=original;control.guardStance=true;control.isGun=false
            control.stick=tick<hz ? SIMD2(1,0):tick<2*hz ? SIMD2(-1,0):.zero
            let motion=motor.update(delta:1/Double(hz),input:control)
            var pose=NativeFootAnimation.Input();pose.guarding=true;pose.ratio=motion.ratio;pose.strafe=motion.strafe
            let frame=animator.update(delta:1/Double(hz),input:pose)
            check(frame.travel.x.isFinite && frame.travel.y.isFinite,"Original guard clips produced non-finite root travel")
            check(frame.shots.isEmpty,"Guard locomotion manufactured a combat marker")
            guardSeen = guardSeen || frame.blends.contains{$0.clip.hasPrefix("ped/fightsh_") && $0.weight>0.5}
            if tick < hz/5 {firstTravel+=simd_length(frame.travel)}
        }
        check(guardSeen,"Original guard step clips did not reach the native pose")
        return firstTravel
    }
    let original=travel(original:true),browser=travel(original:false)
    check(original>0 && original<browser,"PC fighter easing did not affect original-clip root movement")
}
let allMelee=try NativeMeleeDefinitions.OriginalWeapons(weaponData:Data(contentsOf:owned.appendingPathComponent("weapon.dat")),meleeData:rawMelee,installed:Set(1...15))
check(allMelee.weapons.count==16,"Original melee model/weapon admission changed")
let chainsaw=allMelee.weapons[9]!.animation(duration:library.duration(of:))!
check(chainsaw.flags?["heavy"]==true && profiles[0]!.flags?["heavy"]==false,"Original chainsaw heavy bit was not retained")
for original in [true,false] {
    let owner=Owner();owner.usesClassicPlayerMovement=original
    owner.equippedWeapon=9;owner.footWeaponDefinitions[9]=chainsaw;owner.footAnimator!.arm(chainsaw)
    owner.jump()
    check((owner.footLaunchRemaining==nil)==original,"Heavy ground-jump policy changed the wrong runtime")
}
let heavy=Owner();heavy.equippedWeapon=9;heavy.footWeaponDefinitions[9]=chainsaw;heavy.footAnimator!.arm(chainsaw)
heavy.crouching=true;heavy.jump()
check(!heavy.crouching && heavy.footLaunchRemaining==nil,"Heavy jump input did not stand up from crouch")
heavy.climb=1;heavy.jump();check(heavy.pendingClimbPull,"Heavy flag stole an existing climb control")
heavy.climb=nil;heavy.swimming=true;heavy.jump();check(heavy.pendingSwimJump,"Heavy flag stole a swimming control")
heavy.swimming=false;heavy.personalFlight.worn=true;heavy.jump();check(heavy.footLaunchRemaining==nil,"Flight input entered the ground-jump task")
let light=Owner();light.footAnimator!.arm(profiles[0]);light.jump()
check(light.footLaunchRemaining != nil,"Ordinary original unarmed jump was rejected")
let reflagged=Owner();var lightSaw=chainsaw;lightSaw.flags?["heavy"]=false
reflagged.equippedWeapon=9;reflagged.footWeaponDefinitions[9]=lightSaw;reflagged.footAnimator!.arm(lightSaw);reflagged.jump()
check(reflagged.footLaunchRemaining != nil,"Jump restriction followed a weapon ID instead of the admitted flag")
for original in [true,false] {
    let owner=Owner();owner.usesClassicPlayerMovement=original
    var noDuck=chainsaw;noDuck.id=38;noDuck.use="gun";noDuck.flags=["heavy":true,"crouchFire":false]
    owner.equippedWeapon=38;owner.footWeaponDefinitions[38]=noDuck;owner.footAnimator!.arm(noDuck)
    owner.toggleCrouch()
    check(owner.crouching == !original,"Known firearm crouch flag changed the wrong runtime")
    owner.crouching=true;_ = owner.step(1/60)
    check(owner.crouching == !original,"Weapon replacement retained an ineligible original crouch")
    owner.swimController.on=true;owner.toggleCrouch();check(owner.pendingDive,"Crouch weapon gate stole the swimming dive control")
}
let duck=Owner();duck.toggleCrouch();check(duck.crouching,"Ordinary melee crouch was rejected")
for hz in [15,30,50,60,120] {
    for original in [true,false] {
        for heavyWeapon in [false,true] {
            let owner=Owner();owner.usesClassicPlayerMovement=original
            if heavyWeapon {owner.equippedWeapon=9;owner.footWeaponDefinitions[9]=chainsaw}
            owner.toggleCrouch();_ = owner.step(1/Double(hz))
            check(owner.crouching,"Released Sprint retired an ordinary crouch")
            _ = owner.step(1/Double(hz),running:true)
            check(owner.crouching == !original,"Sprint request did not retire only the original duck task")
            if original {owner.toggleCrouch()}
            _ = owner.step(1/Double(hz),running:true)
            check(owner.crouching == !original,"Held Sprint allowed the duck task to restart")
            if original {owner.toggleCrouch()}
            _ = owner.step(1/Double(hz))
            check(owner.crouching,"Released Sprint did not permit a fresh crouch")
        }
    }
}
var spray=chainsaw;spray.id=41;spray.use="gun";spray.flags=["crouchFire":false]
check(!spray.forbidsOriginalCrouch,"The original spray-can crouch exception was lost")
for hz in [15,30,60,120] {
    let saw=Owner();saw.equippedWeapon=9;saw.footWeaponDefinitions[9]=chainsaw
    saw.meleeDefinitions=NativeMeleeDefinitions(original:allMelee.weapons);saw.setNativeFightingStyle(7)
    check(saw.requestFootMeleeAttack(alternate:true),"Original heavy secondary input was rejected")
    var markers=0,seen=false
    for _ in 0..<hz*3 {
        let frame=saw.step(1/Double(hz));markers+=frame.shots.count
        seen = seen || frame.blends.contains{$0.clip==chainsaw.swings![0].clip}
    }
    check(saw.activeStyle==nil && saw.footAnimator!.armedWith==9 && seen && markers>0,"Heavy secondary selected a fighting style or lost its original strike marker")
}
print("PASS \(checks) real-original-resource local/remote style, guard movement, heavy jump, marker, identity and input checks at15/30/60/120Hz")
