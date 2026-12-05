// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
struct FixtureMelee {
    let id=4,name="Authored knife",model="fixture",slot=1
    struct Combo {let group="invented"}
    struct Definition {let range:Float=1.6;let combo=Combo()}
    let definition=Definition()
}
struct FixtureSection {
    var installedFirearms: [Int: [NativeISOWeaponModels.Firearm]]
    var heldWeapons: [Int: Bool] = [:]
    let installedMeleeWeapons = [4: FixtureMelee()]
}
final class FixtureRenderer {
    var admitted:Set<Int>;var melee=false
    init(_ ids:Set<Int>){admitted=ids}
    func hasInstalledFirearmAnimation(_ id:Int)->Bool{admitted.contains(id)}
    func installedReloadDuration(_ id:Int)->Double?{1.2}
    func enableInstalledUnarmedMelee(){melee=true}
    func hasInstalledMeleeAnimation(_ id:Int)->Bool{melee && [0,4].contains(id)}
}
final class FixtureNetwork {let legacy:Int?;var skin:Int?;init(_ legacy:Bool){self.legacy=legacy ? 1:nil};func setLocalSkin(_ id:Int){skin=id}}
struct FixtureAvatar {struct Source {let modelID=7};let source=Source()}
final class FixtureGame {
    enum World {case offline,multiplayer}
    let installedWorld:World = .multiplayer
    let weapons:NativeWeaponState,network:FixtureNetwork
    init(_ policy:NativeWeaponState.Policy){weapons=NativeWeaponState(policy:policy);network=FixtureNetwork(policy == .legacySAMP)}
    // ACTUAL_FIREARM_PRESENTATION
    func bind(_ section:FixtureSection,_ renderer:FixtureRenderer){let avatar=FixtureAvatar()
        // ACTUAL_INSTALLED_LEGACY_BINDING
    }
}
final class FixtureTask:NativeResourceTask {func resume(){};func cancel(){}}
@main enum Main {
 static func main()throws{
    var checks=0
    func check(_ value:Bool,_ reason:String){checks+=1;if !value{print("FAIL",reason);exit(2)}}
    let authored="$ INVENTED INSTANT_HIT 30 35 346 -1 2 colt45 17 25 0.1 0.2 0.3 1 123 0.75 1 1 10 2 1 10 2 15 1003\n" +
        "$ INVENTED_STREAM AREA_EFFECT 20 25 365 -1 9 spraycan 23 2 0.1 0.2 0.3 1 0 0.8 1 3 12 4 3 12 4 15 431\n"
    let ids:Set<Int>=[22,23,24,25,26,27,28,29,30,31,32,33,34,37,38,41,42]
    let owned=CommandLine.arguments.count>1
    let source=owned ? try Data(contentsOf:URL(fileURLWithPath:CommandLine.arguments[1])):Data(authored.utf8)
    let rows=try NativeISOWeaponModels.decodeFirearms(source,installed:owned ? ids:[22,41])
    if owned {
        let projectileIDs: Set<Int> = [16, 17, 18, 35, 36, 39]
        let projectileRows = try NativeISOWeaponModels.decodeFirearms(source, installed: projectileIDs.union([19, 40]))
        check(Set(projectileRows.keys) == projectileIDs.union([40]), "Held projectile rows and detonator have distinct IDs")
        check(projectileIDs.allSatisfy { projectileRows[$0]?.first?.fireKind == "PROJECTILE" },
              "Original held projectile rows retain their native fire type")
        check(projectileRows[40]?.first?.fireKind == "USE", "Detonator retains its utility role")
        for id in projectileIDs {
            let row = projectileRows[id]!.first { $0.skill == 1 }!
            let sourceClip = (35...36).contains(id) ? "rocket/rocketfire" : "grenade/weapon_throw"
            let clips = row.animationClips { $0 == sourceClip ? 0.8 : nil }
            check(clips?["fire"] == sourceClip, "Original projectile marker binds to its installed clip")
        }
    }
    let satchelInventory = NativeWeaponState(catalog: [
        .init(id: 39, name: "Fixture charge", model: "fixture-charge", range: 40, capacity: 1,
              interval: 1, animation: "fixture-throw", fireKind: "PROJECTILE"),
        .init(id: 40, name: "Fixture detonator", model: "fixture-trigger", range: 0, capacity: 1,
              interval: 0, animation: "fixture-use", fireKind: "USE")
    ], policy: .installedOffline, originalDefinitions: [
        .init(id: 39, slot: 8, capacity: 1, kind: "PROJECTILE", wait: 0, reload: 1),
        .init(id: 40, slot: 12, capacity: 1, kind: "USE", wait: 0, reload: 0)
    ])
    satchelInventory.setClientWeaponReady(true)
    check(satchelInventory.collectOfflineWeapon(39, amount: 2), "Normal pickup admits its charge")
    check(satchelInventory.ownsOfflineWeapon(40) && satchelInventory.selected == 39, "Charge grants its detonator without changing selection")
    check(satchelInventory.consumeAnimationShot(weapon: 39, ticket: nil) && satchelInventory.rounds + satchelInventory.reserve == 1,
          "Offline throw marker consumes one charge without a server ticket")
    satchelInventory.restoreOfflineRounds([(39, 1, 0)], selected: 40)
    check(satchelInventory.ownsOfflineWeapon(40) && satchelInventory.selected == 40, "Offline reload restores the paired detonator")
    // The animation marker empties a one-round stack. The next throwable is
    // ready from the carried reserve after the existing recovery period.
    for id in [16, 17, 18, 39, 35] {
        var now = 60.0
        let weapon = NativeWeaponState.Weapon(id: id, name: "Fixture projectile", model: "fixture-projectile",
            range: 40, capacity: 1, interval: 0.8, animation: "fixture-throw", fireKind: "PROJECTILE")
        let inventory = NativeWeaponState(catalog: [weapon], policy: .installedOffline, originalDefinitions: [
            .init(id: id, slot: id == 35 ? 7 : 8, capacity: 1, kind: "PROJECTILE", wait: 0, reload: 0.8)
        ], clock: { now })
        inventory.setClientWeaponReady(true)
        check(inventory.collectOfflineWeapon(id, amount: 2), "Stack is available from a normal offline pickup")
        check(inventory.consumeAnimationShot(weapon: id) && inventory.rounds == 0 && inventory.reserve == 1,
              "Only the first round is consumed at its animation marker")
        now += 0.79
        check(!inventory.consumeAnimationShot(weapon: id), "Thrown reserve is unavailable until recovery finishes")
        now += 0.03
        inventory.tick()
        if id == 35 {
            check(inventory.rounds == 0 && inventory.reserve == 1, "Launcher retains its existing reload")
        } else {
            check(inventory.rounds == 1 && inventory.reserve == 0, "One reserved item comes into hand without a manual reload")
            check(inventory.consumeAnimationShot(weapon: id) && !inventory.ownsOfflineWeapon(id),
                  "A second accepted marker spends the final item and clears the exhausted stack")
        }
        inventory.restoreOfflineRounds([(id, 0, 3)], selected: id)
        check(inventory.rounds == (id == 35 ? 0 : 1) && inventory.rounds + inventory.reserve == 3,
              "Older empty-stack saves preserve ammo while restoring usable hand-thrown items")
    }
    let section=FixtureSection(installedFirearms:rows),renderer=FixtureRenderer(Set(rows.keys))
    let game=FixtureGame(.legacySAMP);game.weapons.setClientWeaponReady(true)
    check(game.weapons.giveClientWeapon(22,amount:17),"Server grant not queued before metadata")
    check(game.weapons.selected==0 && !game.weapons.canFire,"Missing metadata enabled gun")
    game.bind(section,renderer)
    check(renderer.melee,"Original melee binding skipped")
    check(game.weapons.selected==22 && game.weapons.rounds==17 && game.weapons.canFire,"Actual ISO binding did not drain pending legacy grant")
    check(game.weapons.current.model==rows[22]!.first{$0.skill==1}!.model,"Original model metadata not selected")
    check(game.weapons.consumeAnimationShot(weapon:22,ticket:nil) && game.weapons.rounds==16,"Normal legacy marker failed after source bootstrap")
    check(game.weapons.pendingShotCount==0,"Legacy marker invented self-host prediction")
    check(game.weapons.giveClientWeapon(4,amount:1) && game.weapons.current.isMelee,"Installed melee metadata missing")
    check(!game.weapons.giveClientWeapon(35,amount:10),"Uninstalled weapon silently acquired a source definition")
    for id in rows.keys.sorted(){
        check(game.weapons.definition(for:id)?.capacity==rows[id]!.first{$0.skill==1}!.capacity,"Original capacity not installed")
    }
    check(game.weapons.giveClientWeapon(41,amount:7),"Actual installed source stream grant rejected")
    check(game.weapons.current.fireKind == "AREA_EFFECT" && game.weapons.current.isGun && game.weapons.rounds == 7,
          "Controller binding relabelled source stream or lost its ammo")
    check(game.weapons.consumeAnimationShot(weapon:41,ticket:nil) && game.weapons.rounds == 6,
          "Legacy stream must pay one round per accepted animation marker")
    for policy:NativeWeaponState.Policy in [.legacySAMP,.installedOffline] {
        var now = 10.0
        let weapon = game.weapons.definition(for:41)!
        let fuel = NativeWeaponState(catalog:[weapon],policy:policy,originalDefinitions:[
            .init(id:41,slot:9,capacity:weapon.capacity,kind:"AREA_EFFECT",wait:0,reload:0.4)
        ],clock:{now})
        fuel.setClientWeaponReady(true)
        let amount = weapon.capacity + 2
        let granted = policy == .legacySAMP ? fuel.giveClientWeapon(41,amount:amount)
            : fuel.collectOfflineWeapon(41,amount:amount)
        check(granted && fuel.rounds==weapon.capacity && fuel.reserve==2,"Original fuel setup")
        check(!fuel.permitsManualReload,"Original stream cannot expose a fabricated manual reload")
        check(fuel.consumeAnimationShot(weapon:41,ticket:nil),"First original fuel marker")
        check(!fuel.reloadOriginal() && fuel.rounds==weapon.capacity-1 && fuel.reserve==2,"Manual reload cannot transfer original stream reserve")
        for _ in 1..<weapon.capacity {check(fuel.consumeAnimationShot(weapon:41,ticket:nil),"Loaded source fuel must be usable")}
        check(fuel.rounds==0 && fuel.reserve==2 && !fuel.canFire,"Exhaustion must preserve unspent reserve")
        now=10.399;fuel.tick()
        check(fuel.rounds==0 && fuel.reserve==2 && !fuel.canFire,"Reserve cannot refill ahead of original delay")
        now=10.400001;fuel.tick()
        check(fuel.rounds==2 && fuel.reserve==0 && fuel.canFire,"Original stream reserve must refill without manual reload")
    }
    let fifo=FixtureGame(.legacySAMP);fifo.weapons.setClientWeaponReady(true)
    _=fifo.weapons.giveClientWeapon(22,amount:17);_=fifo.weapons.giveClientWeapon(4,amount:1)
    _=fifo.weapons.resetClientWeapons();_=fifo.weapons.giveClientWeapon(22,amount:2);_=fifo.weapons.setClientAmmo(22,amount:1)
    fifo.bind(section,FixtureRenderer(Set(rows.keys)))
    check(fifo.weapons.selected==22 && fifo.weapons.rounds==1 && !fifo.weapons.weapons.contains{$0.id==4},"Typed metadata changed queued command order")
    let definition=NativeOriginalWorldArsenal.Definition(id:22,slot:2,capacity:17,kind:"INSTANT_HIT",wait:0,reload:1)
    for policy:NativeWeaponState.Policy in [.acknowledgedSelfHost,.originalWorld,.installedOffline] {
        let other=NativeWeaponState(policy:policy)
        check(!other.installLegacyWeaponDefinitions([definition]),"Legacy metadata crossed destination policy")
    }
    for bad in [[],[definition,definition],[.init(id:47,slot:2,capacity:17,kind:"INSTANT_HIT",wait:0,reload:1)],[.init(id:22,slot:13,capacity:17,kind:"INSTANT_HIT",wait:0,reload:1)],[.init(id:22,slot:2,capacity:17,kind:"INSTANT_HIT",wait:0,reload:.nan)]] {
        let rejected=NativeWeaponState(policy:.legacySAMP);rejected.setClientWeaponReady(true)
        check(!rejected.installLegacyWeaponDefinitions(bad) && !rejected.canFire,"Malformed typed definitions partly installed")
        check(rejected.installLegacyWeaponDefinitions([definition]),"Invalid source poisoned later valid metadata")
    }
    let skillOwner = FixtureGame(.legacySAMP)
    skillOwner.bind(section,FixtureRenderer(Set(rows.keys)))
    skillOwner.weapons.setClientWeaponReady(true)
    let sourceProfile = skillOwner.weapons.definition(for:22)!
    func profile(capacity: Int) -> NativeWeaponState.Weapon {
        .init(id:22, name:sourceProfile.name, model:sourceProfile.model, range:sourceProfile.range,
              capacity:capacity, interval:sourceProfile.interval, animation:sourceProfile.animation,
              fireKind:sourceProfile.fireKind, damage:sourceProfile.damage)
    }
    skillOwner.weapons.updateLegacyFirearm(profile(capacity:34),slot:2,reload:0.6)
    _ = skillOwner.weapons.giveClientWeapon(22,amount:60)
    check(skillOwner.weapons.rounds == 34 && skillOwner.weapons.reserve == 26,"Server grant uses the active skill profile")
    skillOwner.weapons.updateLegacyFirearm(profile(capacity:17),slot:2,reload:0.8)
    check(skillOwner.weapons.rounds == 34 && skillOwner.weapons.reserve == 26,"Skill downgrade changed existing ammunition")
    _ = skillOwner.weapons.cycleOriginalWeapon(1)
    _ = skillOwner.weapons.selectOriginalWeapon(22)
    check(skillOwner.weapons.rounds == 34 && skillOwner.weapons.reserve == 26,"Cycling moved rounds backwards out of a full magazine")
    check(skillOwner.weapons.consumeAnimationShot(weapon:22,ticket:nil) && skillOwner.weapons.rounds == 33,"Existing rounds remain usable after a skill change")
    _ = skillOwner.weapons.resetClientWeapons()
    _ = skillOwner.weapons.giveClientWeapon(22,amount:60)
    check(skillOwner.weapons.rounds == 17 && skillOwner.weapons.reserve == 43,"Next grant uses the current capacity")
    let document:[String:Any]=["schema":1,"protocol":38,"definitions":[["id":22,"slot":2,"capacity":17,"kind":"INSTANT_HIT","wait":0,"reload":1],["id":4,"slot":1,"capacity":0,"kind":"MELEE","wait":0,"reload":0]]]
    let original=NativeWeaponState(policy:.originalWorld)
    check(original.applyOriginalStaffWeapons(["give":[22,17]]),"Original-service staff grant did not queue")
    check(original.installClientWeaponCatalog(document) && original.selected==22 && original.rounds==17,"Existing original JSON/FIFO path regressed")
    let interrupted=NativeWeaponState(policy:.legacySAMP);interrupted.setClientWeaponReady(true)
    _=interrupted.giveClientWeapon(22,amount:17);_=interrupted.giveClientWeapon(4,amount:1)
    var restart=true
    interrupted.onChange={if restart{restart=false;interrupted.setConnection(nil)}}
    check(interrupted.installLegacyWeaponDefinitions([definition,.init(id:4,slot:1,capacity:0,kind:"MELEE",wait:0,reload:0)]),"Typed definitions rejected")
    check(interrupted.selected==0 && !interrupted.weapons.contains{$0.id==4},"Retired-session FIFO continued replaying after reentrant reset")
    // A delayed prepared-sidecar reply cannot replace source metadata after
    // the genuine installed presentation/definitions already became active.
    var completions:[String:NativeResourceTransport.Completion]=[:]
    NativeResourceTransport.install { request,completion in
        completions[request.url!.lastPathComponent]=completion;return FixtureTask()
    }
    let late=NativeWeaponState(server:.installedResources,policy:.legacySAMP)
    check(completions.count==2,"Actual convenience constructor did not request its two metadata sidecars")
    late.useInstalledPresentation([.init(id:22,name:"Installed source",model:"fixture",range:35,capacity:17,interval:0.1,animation:"invented",fireKind:"INSTANT_HIT")])
    check(late.installLegacyWeaponDefinitions([definition]),"Typed source metadata not installed")
    late.setClientWeaponReady(true);_=late.giveClientWeapon(22,amount:17)
    let oldPresentation:[String:Any]=["definitions":[["id":22,"name":"Delayed prepared","modelName":"older"]],"stats":["22":["clip":1,"range":9,"fire":"INSTANT_HIT","anim":"older","loop":[0,3,0]]]]
    let oldDefinitions:[String:Any]=["schema":1,"protocol":38,"definitions":[["id":22,"slot":2,"capacity":1,"kind":"INSTANT_HIT","wait":0,"reload":1]]]
    for (path,document) in [("weapons.json",oldPresentation),("original-weapons.json",oldDefinitions)] {
        let response=HTTPURLResponse(url:ServerAddress.installedResources.path("game/native/"+path),statusCode:200,httpVersion:nil,headerFields:nil)!
        completions[path]!(try JSONSerialization.data(withJSONObject:document),response,nil)
    }
    RunLoop.current.run(until:Date().addingTimeInterval(0.1))
    check(late.current.capacity==17 && late.current.name=="Installed source" && late.rounds==17,"Late sidecar replaced installed metadata or ammo")
    print("PASS",checks,"actual ISO metadata/legacy arsenal/FIFO/policy checks; owned table:",owned,"; explicit asset/renderer boundaries, no App/server/retail claim")
 }
}
