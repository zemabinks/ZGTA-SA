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
  let report:[String:Any] = ["failures":failures,"visible":visible,"selectionBefore":selectionBefore,
   "afterFistsAction":afterFistsAction,"pickupSelection":pickupSelection,"allowedKnuckles":allowedKnuckles,"allowedFists":allowedFists]
  print(String(data:try JSONSerialization.data(withJSONObject:report,options:[.sortedKeys]),encoding:.utf8)!)
  if !failures.isEmpty{exit(42)}
 }
}
