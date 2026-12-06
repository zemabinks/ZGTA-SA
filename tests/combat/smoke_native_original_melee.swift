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
let weapons = sourceRows.map { "£ \($0.0) MELEE 12 2.125 \($0.1) -1 \($0.2) \($0.3) 1 \($0.0 == "CHAINSAW" ? "201" : "1") null" }.joined(separator:"\n")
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
    if id == 9 {
        precondition(candidate?.style?["walk"] == "walk_csaw" && candidate?.style?["run"] == "run_csaw")
        precondition(candidate?.moving?.clip == "chainsaw/csaw_part" && !weapon.definition.blocks)
    }
    let animation = candidate!
    precondition(weapon.flags == (id == 9 ? 0x201 : 1))
    precondition(animation.flags?["canAim"] == true && animation.flags?["heavy"] == (id == 9),"Original weapon flags were lost before gameplay admission")
    precondition(weapon.definition.compatible(animation,duration:{_ in 1.5}))
    precondition(weapon.definition.intensity(attack:1,aside:nil)==13)
    precondition(weapon.definition.intensity(attack:2,aside:nil)==(id==14 ? nil:17))
    precondition(weapon.definition.intensity(attack:3,aside:nil)==(id==14 ? nil:23))
    precondition(weapon.definition.intensity(attack:0,aside:"run")==11)
    precondition(weapon.definition.intensity(attack:-1,aside:"ground")==29)
    for (attack,aside) in [(0,nil),(-1,nil),(4,nil),(1,"run"),(0,"ground"),(1,"block")] {
        precondition(weapon.definition.intensity(attack:attack,aside:aside)==nil,"Invalid marker supplied damage")
    }
    precondition(animation.swings!.count == (id == 14 ? 1 : 3))
    precondition(animation.swings!.last!.loop.end <= 1.5, "Chain marker exceeded the actual source clip")
    precondition(abs(animation.swings![0].loop.fire - 6.75/30) < 1e-9)
    precondition(weapon.animation(duration:{_ in nil}) == nil, "Missing original clips were admitted")
    precondition(weapon.animation(duration:{_ in .nan}) == nil, "Nonfinite clip duration was admitted")
    if weapon.definition.blocks { precondition(animation.guardTo == 1.5) }
    if id == 10 || id == 14 { precondition(animation.moving!.clip == "ped/fighta_m") }
    if id == 14 { precondition(animation.ground!.clip == "ped/fighta_g" && !weapon.definition.blocks) }
}
let fastChain = combo("CHAINSAW","csaw_1","0x44f").replacingOccurrences(of:"AMOVING 7.25 18.75",with:"AMOVING 1.25 1.75")
let fastTables = tables.replacingOccurrences(of:combo("CHAINSAW","csaw_1","0x44f"),with:fastChain)
let fast = try parse(weapons,fastTables).weapons[9]!.animation { _ in 1.5 }!
precondition(abs(fast.moving!.loop.end-1.75/30)<1e-9 && fast.moving!.loop.interval==0.08)
precondition(original.weapons[9]!.animation(duration:{$0 == "chainsaw/csaw_part" ? nil:1.5}) == nil)
for hz in [15,30,60,120] {
    let input=NativeMeleeInput()
    func sample(_ held:Bool,_ canAct:Bool=true,_ weapon:Int=9)->NativeMeleeInput.Frame {
        input.update(delta:1/Double(hz),weapon:weapon,held:held,ready:true,canAct:canAct,
                     guardHeld:false,blockHeld:false,canGuard:false,firing:false)
    }
    precondition(sample(true).attack)
    precondition(!sample(true,false).attack && sample(true).attack,"Ordinary task eligibility must retain active held intent")
    input.cancel()
    for _ in 0..<hz {precondition(!sample(true).attack,"Cancelled chainsaw replayed held input")}
    input.press(weapon:9);precondition(sample(true).attack,"Fresh explicit chainsaw press did not rearm")
    input.cancel();precondition(!sample(false).attack && sample(true).attack,"Release/new press did not rearm")
    input.cancel();precondition(!sample(true,true,0).attack,"Unarmed cancellation changed")
    input.press(weapon:0);precondition(sample(true,true,0).attack)
}
rejected(weapons + "\n" + weapons)
rejected(weapons,tables + combo("UNARMED_1","melee_1","0x60f"))
rejected(weapons,tables.replacingOccurrences(of:"ATTACK1 6.75",with:"ATTACK1 nan"))
rejected(weapons,tables.replacingOccurrences(of:"FLAGS 0x60f",with:"FLAGS 0x10000"))
rejected(weapons,tables.replacingOccurrences(of:"ABLOCK 4.25 103.25",with:"ABLOCK 104 103"))
rejected(weapons,tables.replacingOccurrences(of:"END_COMBO",with:""))
rejected(weapons,tables + String(repeating:"#",count:65536))
rejected(weapons,tables + "\0")
for invalid in ["nohex","-1","100000000","0x"] {
    rejected(weapons.replacingOccurrences(of:"CHAINSAW 1 201 null",with:"CHAINSAW 1 \(invalid) null"))
}
let prefixedFlags=try parse(weapons.replacingOccurrences(of:"CHAINSAW 1 201 null",with:"CHAINSAW 1 0X201 null"))
precondition(prefixedFlags.weapons[9]!.flags==0x201)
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
print("PASS PC-format melee rows, model admission, combos, flags/fallbacks, clip/marker bounds, malformed input and persistent ammo-free inventory and original chainsaw held-combo profile admission")

// Distinct invented damage/markers catch accidental use of the previous strike.
let styleTables=tables+combo("UNARMED_2","melee_2","0x60f").replacingOccurrences(of:"H 13",with:"H 31") +
    combo("UNARMED_3","melee_3","0x60f")+combo("UNARMED_4","melee_4","0x60f") +
    combo("KICK_STD","kick_std","0x00")+combo("PISTOL_WHIP","pistlwhp","0x00")
let styles=try NativeMeleeDefinitions.OriginalFightingStyles(meleeData:latin(styleTables))
precondition(Set(styles.styles.keys)==[4,5,6,7,15,16])
let selection=NativeMeleeStyleController()
selection.install(styles,duration:{_ in 1.5})
let ordinary=original.weapons[0]!,ordinaryAnimation=ordinary.animation{_ in 1.5}!
for id:UInt8 in [4,5,6,7,15,16] {
    selection.setStyle(id)
    let candidate=selection.candidate(definition:ordinary.definition,profile:ordinaryAnimation,alternate:true)!
    precondition(candidate.animation.id==0 && candidate.animation.meleeStyle==Int(id))
    if id==15 || id==16 {
        precondition(styles.styles[Int(id)]!.animation(duration:{_ in 1.5})!.clip("guardIdle")==nil,"A seven-slot source gained a fictitious guard")
        precondition(candidate.animation.clip("guardIdle")==ordinaryAnimation.clip("guardIdle") && candidate.definition.blocks,"Kick/elbow lost its admitted ordinary guard fallback")
        precondition(candidate.animation.guardAt==ordinaryAnimation.guardAt && candidate.animation.guardTo==ordinaryAnimation.guardTo)
    }
    if (5...7).contains(id) {precondition(candidate.animation.moving!.clip.hasSuffix("_m"))}
    selection.accept(candidate)
    selection.setStyle(4)
    let base=selection.candidate(definition:ordinary.definition,profile:ordinaryAnimation,alternate:false)!
    precondition(base.animation.meleeStyle==nil && selection.profile(ordinaryAnimation)?.meleeStyle==Int(id),"Preview replaced an accepted task")
    precondition(selection.definition(ordinary.definition)?.combo.group==candidate.definition.combo.group)
    selection.accept(base)
    precondition(selection.profile(ordinaryAnimation)?.meleeStyle==nil)
}
selection.setStyle(5)
let boxing=selection.candidate(definition:ordinary.definition,profile:ordinaryAnimation,alternate:true)!
selection.accept(boxing);selection.setStyle(6)
precondition(selection.definition(ordinary.definition)?.combo.attacks[0].damage==31,"Server style mutation changed an accepted strike")
selection.resetSelection();precondition(selection.profile(ordinaryAnimation)?.meleeStyle==nil && selection.requestedStyle==6)
selection.setStyle(15)
var noGuard=ordinaryAnimation;noGuard.clips?["guardIdle"]=nil
let unavailableGuard=selection.candidate(definition:ordinary.definition,profile:noGuard,alternate:true)!
precondition(!unavailableGuard.definition.blocks && unavailableGuard.animation.clip("guardIdle")==nil,"Absent ordinary guard was fabricated")

selection.setStyle(255)
precondition(selection.candidate(definition:ordinary.definition,profile:ordinaryAnimation,alternate:true)==nil)
let saw=original.weapons[9]!,sawProfile=saw.animation{_ in 1.5}!
let sawAlternate=selection.candidate(definition:saw.definition,profile:sawProfile,alternate:true)!
precondition(sawAlternate.animation.id==9 && sawAlternate.animation.meleeStyle==nil && sawAlternate.definition.combo.group==saw.definition.combo.group,"Heavy secondary did not retain the ordinary strike")
let bat=original.weapons[5]!
precondition(selection.candidate(definition:bat.definition,profile:bat.animation{_ in 1.5}!,alternate:true)==nil)
selection.reset();precondition(selection.requestedStyle==4)
selection.install(styles,duration:{$0.hasPrefix("fight_b/") ? nil:1.5});selection.setStyle(5)
precondition(selection.candidate(definition:ordinary.definition,profile:ordinaryAnimation,alternate:true)==nil,"Missing style clips became playable")
for hz in [15,30,60,120] {
    let input=NativeMeleeInput()
    func frame(weapon:Int=0,held:Bool=false,ready:Bool=false)->NativeMeleeInput.Frame {
        input.update(delta:1/Double(hz),weapon:weapon,held:held,ready:ready,canAct:true,guardHeld:false,blockHeld:false,canGuard:false,firing:true)
    }
    input.press(weapon:0,alternate:true)
    precondition(frame().alternate)
    for _ in 0..<max(1,hz/5) {precondition(frame().alternate)}
    let ready=frame(ready:true);precondition(ready.attack && ready.alternate)
    input.accepted();precondition(!frame(ready:true).attack)
    input.press(weapon:0,alternate:true);_ = frame()
    for _ in 0..<hz { _ = frame() }
    precondition(!frame(ready:true).attack && !frame().alternate,"Expired input retained a special attack")
    input.press(weapon:0,alternate:true);_ = frame();input.cancel()
    precondition(!frame(held:true,ready:true).attack)
    input.press(weapon:0,alternate:true);_ = frame();precondition(!frame(weapon:1,ready:true).attack)
    input.press(weapon:0,alternate:true);_ = frame();input.press(weapon:0)
    precondition(!frame(ready:true).alternate,"New ordinary edge inherited a buffered special attack")
}
for reverse in [false,true] {
    let input=NativeMeleeInput()
    input.press(weapon:0,alternate:!reverse);input.press(weapon:0,alternate:reverse)
    let frame=input.update(delta:1/60,weapon:0,held:false,ready:true,canAct:true,guardHeld:false,blockHeld:false,canGuard:false,firing:false)
    precondition(frame.attack && !frame.alternate,"Primary/secondary callback ordering changed priority")
}
print("PASS six resource-backed styles, accepted-task ownership, unsupported/missing clips, primary/secondary separation and input expiry/cancellation at15/30/60/120Hz")
