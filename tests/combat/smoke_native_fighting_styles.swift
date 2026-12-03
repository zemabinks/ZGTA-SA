// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
let owned=URL(fileURLWithPath:CommandLine.arguments[1])
let library=NativeSkeletalAnimationLibrary(data:try Data(contentsOf:owned.appendingPathComponent("full-activity-reference.clp")))!
precondition(ActivityRequirements.requiredActivityClips.allSatisfy(library.contains),"Original activity upgrade would remain incomplete")
let rawMelee=try Data(contentsOf:owned.appendingPathComponent("melee.dat"))
let weapons=try NativeMeleeDefinitions.OriginalWeapons(weaponData:Data(contentsOf:owned.appendingPathComponent("weapon.dat")),meleeData:rawMelee,installed:[1])
let styles=try NativeMeleeDefinitions.OriginalFightingStyles(meleeData:rawMelee)
let profiles=weapons.weapons.compactMapValues{$0.animation(duration:library.duration(of:))}
struct Flight {var on=false}
final class Owner {
    var footWeaponDefinitions=profiles,meleeDefinitions:NativeMeleeDefinitions?=NativeMeleeDefinitions(original:weapons.weapons)
    var skeletalLibrary:NativeSkeletalAnimationLibrary?=library
    var footAnimator:NativeFootAnimation?=NativeFootAnimation(library:library,random:{0.25})
    let meleeStyles=NativeMeleeStyleController(),meleeInput=NativeMeleeInput(),footLocomotion=NativeFootLocomotion()
    var equippedWeapon=0,health=100,driving=false,swimming=false,climb:Int?,personalFlight=Flight()
    var weaponReady=true,weaponReloading=false,weaponTriggerHeld=false,meleeGuardHeld=false,meleeBlockHeld=false
    var meleeClock=0.0,manualAnimation=false,footLaunchRemaining:Double?,actorHeading:Float=0
    var onMeleeGroundTarget:((NativeMeleeProbe)->Bool)?,onMeleeSwing:((Int)->Void)?
    init(){meleeStyles.install(styles,duration:library.duration(of:))}
    func prepareFootAnimation(){}
    // ACTUAL_RENDERER_METHODS
    func step(_ delta:Double)->NativeFootAnimation.Frame {
        let animator=footAnimator!
        // ACTUAL_ROUTINE_ARM
        let flags=meleeControls(delta:delta,grounded:true)
        advanceMelee(flags,feet:.zero,ratio:0,delta:delta)
        var input=NativeFootAnimation.Input();input.guarding=flags.guarding;input.block=flags.blocking
        return footAnimator!.update(delta:delta,input:input)
    }
    var activeStyle:Int? {activeFootWeaponProfile?.meleeStyle}
    var activeDamage:Double {activeMeleeDefinition!.combo.attacks[0].damage}
}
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
print("PASS \(checks) real-original-resource local/remote style, marker, identity and input checks at15/30/60/120Hz")
