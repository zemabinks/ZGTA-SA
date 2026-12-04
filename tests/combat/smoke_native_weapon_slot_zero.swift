// SPDX-License-Identifier: AGPL-3.0-only
// Authored inventory inputs through actual native owners; no game resources.
import Foundation
@main enum SlotZeroProbe {
 static func main() throws {
  let definitions:[NativeOriginalWorldArsenal.Definition] = [
   .init(id:1,slot:0,capacity:0,kind:"MELEE",wait:0,reload:0),
   .init(id:4,slot:1,capacity:0,kind:"MELEE",wait:0,reload:0)]
  let catalog:[NativeWeaponState.Weapon] = [
   .init(id:1,name:"Grip",model:"sample_grip",range:1,capacity:0,interval:0,animation:"unarmed",fireKind:"MELEE"),
   .init(id:4,name:"Blade",model:"sample_blade",range:1,capacity:0,interval:0,animation:"blade",fireKind:"MELEE")]
  let state=NativeWeaponState(catalog:catalog,policy:.installedOffline,originalDefinitions:definitions,clock:{0})
  precondition(state.weapons.map(\.id)==[0])
  precondition(!state.ownsOfflineWeapon(1))
  precondition(state.collectOfflineWeapon(1,amount:1) && state.ownsOfflineWeapon(1))
  let visible=state.weapons.map(\.id)
  let selectionBefore=state.selected
  _=state.selectOriginalWeapon(0)
  let afterFistsAction=state.selected
  var failures:[String]=[]
  if visible.contains(0){failures.append("fists menu offers a different weapon occupying slot0")}
  precondition(state.collectOfflineWeapon(4,amount:1))
  let pickupSelection=state.selected
  if pickupSelection != 4{failures.append("pickup should select new weapon while unarmed slot0 is active")}
  precondition(state.selectOriginalWeapon(4))
  precondition(state.ownsOfflineWeapon(1) && state.ownsOfflineWeapon(4))
  precondition(state.cycleOriginalWeapon(1)==1)
  let raw=NativeOriginalWorldArsenal(definitions:definitions)
  precondition(raw.give(1) && raw.give(4))
  raw.next(1,allowed:[1]);let allowedKnuckles=raw.selectedID
  if allowedKnuckles != 1 {failures.append("allowed real slot0 weapon skipped")}
  precondition(raw.take(4))
  raw.next(1,allowed:[0]);let allowedFists=raw.selectedID
  if allowedFists==1 {failures.append("unavailable fists permission selects disallowed slot0 weapon")}
  state.configureOfflineArsenal(definitions)
  precondition(state.weapons.map(\.id)==[0])
  state.restoreOfflineRounds([(id:1,clip:0,reserve:1),(id:4,clip:0,reserve:1)],selected:1)
  precondition(state.selected==1 && Set(state.weapons.map(\.id))==[1,4])
  for (first, second, slot) in [(22, 23, 2), (25, 27, 3), (28, 29, 4), (30, 31, 5)] {
   let definitions: [NativeOriginalWorldArsenal.Definition] = [
    .init(id:first,slot:slot,capacity:3,kind:"INSTANT_HIT",wait:0,reload:0.4),
    .init(id:second,slot:slot,capacity:7,kind:"INSTANT_HIT",wait:0,reload:0.4)
   ]
   let offline=NativeWeaponState(policy:.installedOffline,originalDefinitions:definitions,clock:{10})
   offline.restoreOfflineRounds([(id:first,clip:1,reserve:16)],selected:first)
   precondition(!offline.collectOfflineWeapon(second,amount:6) && offline.selected==first)
   precondition(offline.collectOfflineWeapon(second,amount:6,swap:true))
   let expected = slot == 2 ? 6 : 23
   let item = offline.offlineRounds.first
   if item?.id != second || offline.selected != second || offline.ownsOfflineWeapon(first) {
    failures.append("Slot \(slot) swap did not replace the chosen weapon")
   }
   if item?.clip != min(expected,7) || item.map({$0.clip+$0.reserve}) != expected {
    failures.append("Slot \(slot) swap did not preserve the expected ammunition")
   }
   let saved=offline.offlineRounds
   offline.restoreOfflineRounds(saved,selected:second)
   precondition(offline.offlineRounds.first.map{$0.clip+$0.reserve}==item.map{$0.clip+$0.reserve})
  }
  let report:[String:Any] = ["failures":failures,"visible":visible,"selectionBefore":selectionBefore,
   "afterFistsAction":afterFistsAction,"pickupSelection":pickupSelection,"allowedKnuckles":allowedKnuckles,"allowedFists":allowedFists]
  print(String(data:try JSONSerialization.data(withJSONObject:report,options:[.sortedKeys]),encoding:.utf8)!)
  if !failures.isEmpty{exit(42)}
 }
}
