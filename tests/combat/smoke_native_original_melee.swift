// SPDX-License-Identifier: AGPL-3.0-only
// Invented PC-format marker values exercise parsing, not retail timing claims.
func combo(_ name: String, _ group: String, _ flags: String) -> String {
    """
    START_COMBO \(name)
    ANIMGROUP \(group)
    RANGES 2.125
    ATTACK1 6.75 17.25 0.33 H 13 2 3
    ATTACK2 9.25 24.75 0.34 L 17 3 4
    ATTACK3 12.25 97 0.35 HL 23 4 5
    AGROUND 15.25 33.5 0.36 G 29 5 6 8.75
    AMOVING 7.25 18.75 0.37 LL 11 6 7
    ABLOCK 4.25 103.25
    FLAGS \(flags)
    END_COMBO
    """ + "\n"
}
let tables = combo("UNARMED_1", "melee_1", "0x60f") + combo("BBALLBAT", "bbbat_1", "0x64f") +
    combo("KNIFE", "knife_1", "0x64f") + combo("SWORD", "sword_1", "0x64f") +
    combo("DILDO", "dildo_1", "0x607") + combo("FLOWERS", "flowers_1", "0x00") + combo("CHAINSAW", "csaw_1", "0x44f")
let sourceRows = [("UNARMED", -1, 0, "UNARMED"), ("BRASSKNUCKLE",331,0,"UNARMED"),
                  ("BASEBALLBAT",336,1,"BBALLBAT"), ("KNIFE",335,1,"KNIFE"), ("KATANA",339,1,"SWORD"),
                  ("DILDO1",321,10,"DILDO"), ("FLOWERS",325,10,"FLOWERS"), ("CHAINSAW",341,1,"CHAINSAW")]
let weapons = sourceRows.map { "£ \($0.0) MELEE 12 2.125 \($0.1) -1 \($0.2) \($0.3) 1 1 null" }.joined(separator:"\n")
func latin(_ text: String) -> Data { text.data(using:.isoLatin1)! }
func parse(_ weapon: String = weapons, _ melee: String = tables, _ installed: Set<Int> = [1,4,5,8,9,10,14]) throws -> NativeMeleeDefinitions.OriginalWeapons {
    try .init(weaponData:latin(weapon),meleeData:latin(melee),installed:installed)
}
func rejected(_ weapon: String = weapons, _ melee: String = tables) {
    do { _ = try parse(weapon,melee); preconditionFailure("Malformed melee tables were admitted") }
    catch {}
}
let original = try parse()
precondition(original.weapons.count == 8)
let minimal = try parse(weapons,tables,[])
precondition(Set(minimal.weapons.keys) == [0], "Missing models created usable weapons")
let definitions = NativeMeleeDefinitions(original:original.weapons)
for (id, weapon) in original.weapons {
    precondition(definitions[id]?.combo.group == weapon.definition.combo.group)
    let candidate = weapon.animation { _ in 1.5 }
    if id == 9 { precondition(candidate == nil, "Chainsaw silently used discrete blade behavior"); continue }
    let animation = candidate!
    precondition(weapon.definition.compatible(animation,duration:{_ in 1.5}))
    precondition(animation.swings!.count == (id == 14 ? 1 : 3))
    precondition(animation.swings!.last!.loop.end <= 1.5, "Chain marker exceeded the actual source clip")
    precondition(abs(animation.swings![0].loop.fire - 6.75/30) < 1e-9)
    precondition(weapon.animation(duration:{_ in nil}) == nil, "Missing original clips were admitted")
    precondition(weapon.animation(duration:{_ in .nan}) == nil, "Nonfinite clip duration was admitted")
    if weapon.definition.blocks { precondition(animation.guardTo == 1.5) }
    if id == 10 || id == 14 { precondition(animation.moving!.clip == "ped/fighta_m") }
    if id == 14 { precondition(animation.ground!.clip == "ped/fighta_g" && !weapon.definition.blocks) }
}
rejected(weapons + "\n" + weapons)
rejected(weapons,tables + combo("UNARMED_1","melee_1","0x60f"))
rejected(weapons,tables.replacingOccurrences(of:"ATTACK1 6.75",with:"ATTACK1 nan"))
rejected(weapons,tables.replacingOccurrences(of:"FLAGS 0x60f",with:"FLAGS 0x10000"))
rejected(weapons,tables.replacingOccurrences(of:"ABLOCK 4.25 103.25",with:"ABLOCK 104 103"))
rejected(weapons,tables.replacingOccurrences(of:"END_COMBO",with:""))
rejected(weapons,tables + String(repeating:"#",count:65536))
rejected(weapons,tables + "\0")
let inventory = NativeOriginalWorldArsenal(definitions:original.weapons.values.filter{$0.id != 0}.map {
    .init(id:$0.id,slot:$0.slot,capacity:0,kind:"MELEE",wait:0,reload:0)
})
for id in [1,5,14] { precondition(inventory.give(id)); precondition(inventory.ammo == nil && inventory.ready) }
let saved = inventory.items.map { (id:$0.id,clip:$0.clip,reserve:$0.reserve) }
inventory.clear(); inventory.restoreOfflineRounds(saved,selected:5)
precondition(Set(inventory.items.map(\.id)) == [1,5,14] && inventory.selectedID == 5,
             "Cold restoration lost ammo-free weapons or the occupied unarmed slot")
inventory.restoreOfflineRounds([(id:5,clip:0,reserve:999)],selected:5)
precondition(inventory.items.isEmpty,"Invalid melee ownership amount was restored")
print("PASS PC-format melee rows, model admission, combos, flags/fallbacks, clip/marker bounds, malformed input and persistent ammo-free inventory; chainsaw task remains separate")
