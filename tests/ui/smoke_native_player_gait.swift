// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import simd
// ACTUAL_STYLE
final class NativeSkeletalAnimationLibrary {} // Opaque style-provider dependency.
final class Owner {
 var legacyPlayerPedAnimations:Bool?
 var usesClassicPlayerMovement=true
 var footAnimator:Int?=1,footAnimationFrame:Int?=2,footAnimationModel="old"
 var remoteFootAnimations=["near":3,"far":4],riderCache=["driver":5]
 var base:NativeFootAnimationStyle
 init(_ value:NativeFootAnimationStyle){base=value}
 func footStyle(for model:String,library:NativeSkeletalAnimationLibrary)->NativeFootAnimationStyle?{model=="known" ? base:nil}
 // ACTUAL_PLAYER_STYLE
 // ACTUAL_POLICY
}
var checks=0
func check(_ value:Bool,_ message:String){precondition(value,message);checks+=1}
let library=NativeSkeletalAnimationLibrary()
for skater in [false,true] {
 var original=NativeFootAnimationStyle()
 original.setMovementClips(walk:"fixture/walk",run:"fixture/run",sprint:"fixture/sprint",idle:"fixture/idle",block:skater ? "skate":nil)
 original.turn=2.75
 let o=Owner(original)
 for enabled:Bool? in [nil,false,true,false,nil] {
  let previous=o.legacyPlayerPedAnimations
  o.footAnimator=1;o.footAnimationFrame=2;o.footAnimationModel="old";o.remoteFootAnimations=["near":3,"far":4]
  o.setLegacyPlayerPedAnimations(enabled)
  let changed=previous != enabled
  check((o.footAnimator==nil)==changed && (o.footAnimationFrame==nil)==changed,"Policy change failed to retire derived local animation")
  check(o.footAnimationModel==(changed ? "":"old") && o.remoteFootAnimations.isEmpty==changed,"Policy change failed to retire remote gait caches")
  check(o.riderCache["driver"]==5,"Player gait policy discarded unrelated seat presentation")
  let player=o.playerFootStyle(for:"known",library:library)!,ambient=o.footStyle(for:"known",library:library)!
  check(player.originalPlayerTiming && !ambient.originalPlayerTiming,"Original player timing leaked to ambient styles or was not selected")
  check(player.turn==2.75 && ambient.turn==2.75,"Animation choice overwrote original turning statistics")
  check(ambient.walk=="fixture/walk" && ambient.skates==original.skates,"Player gait policy changed ambient style")
  if enabled==true {
   check(player.walk=="ped/walk_player" && player.run=="ped/run_player","Server standard walking/running clips were not selected")
   check(player.sprint=="ped/sprint_civi" && player.idle=="ped/idle_stance" && player.skates==nil,"CJ gait retained a skin-specific skating modifier")
  }else{check(player.walk==original.walk && player.run==original.run && player.sprint==original.sprint && player.skates==original.skates,"Disabled/reset policy failed to restore skin gait")}
  check(o.playerFootStyle(for:"missing",library:library)==nil,"Policy invented an unavailable character style")
 }
 o.usesClassicPlayerMovement=false
 check(o.playerFootStyle(for:"known",library:library)?.originalPlayerTiming==false,"Hosted player retained original timing")
}
print("PASS \(checks) literal player gait and cache policy checks; authored styles, no rendered or retail claim")
