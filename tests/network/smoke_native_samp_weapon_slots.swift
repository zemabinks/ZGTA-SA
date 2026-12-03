// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

// The transport boundary records queue acceptance, including failures and a
// reconnect inside the send callback. The owner, encoder and send decisions are real.
private final class Reporter {
    enum State { case spawned, wasted }
    var state: State = .spawned
    var spectating = false
    var weaponMilliseconds = 40
    var gameplayGeneration: UInt64 = 1
    private var reportedWeaponSlots: [Int: NativeSAMPProtocol.WeaponSlot] = [:]
    private var nextWeaponReport = -Double.infinity
    var accepted = true
    var duringSend: (() -> Void)?
    var packets: [Data] = []

    func send(_ packet: Data, reliability: UInt32, channel: UInt32) -> Bool {
        precondition(reliability == 9 && channel == 1)
        packets.append(packet)
        duringSend?()
        return accepted
    }

    func newSpawn() {
        resetWeaponReports()
        gameplayGeneration += 1
    }

    // REPORTING_METHODS
}

@main private enum Test {
    static func main() throws {
        let defs: [NativeOriginalWorldArsenal.Definition] = [
            .init(id: 22, slot: 2, capacity: 17, kind: "INSTANT_HIT", wait: 0, reload: 1),
            .init(id: 4, slot: 1, capacity: 0, kind: "MELEE", wait: 0, reload: 0),
            .init(id: 23, slot: 2, capacity: 17, kind: "INSTANT_HIT", wait: 0, reload: 1)
        ]
        let pistol = NativeWeaponState.Weapon(id: 22, name: "Fixture", model: "fixture", range: 30,
            capacity: 17, interval: 0.1, animation: "fixture", fireKind: "INSTANT_HIT")
        let owner = NativeWeaponState(catalog: [pistol], policy: .legacySAMP, originalDefinitions: defs, clock: { 10 })
        let report = Reporter()
        func send(_ t: Double) { report.syncWeaponSlots(now: t, snapshot: owner.legacyWeaponSlotSnapshot) }
        func expected(_ rows: [UInt8]) -> Data { Data([204,255,255,255,255] + rows) }
        send(0)
        precondition(report.packets.isEmpty && owner.legacyWeaponSlotSnapshot() == nil)
        owner.setClientWeaponReady(true)
        precondition(owner.giveClientWeapon(22, amount: 51))
        send(1)
        precondition(report.packets == [expected([2,22,51,0])])
        precondition(owner.consumeAnimationShot(weapon: 22))
        send(1.001)
        precondition(report.packets.count == 1)
        report.accepted = false
        send(1.05)
        report.accepted = true
        send(1.10)
        precondition(report.packets.suffix(2) == [expected([2,22,50,0]), expected([2,22,50,0])])
        send(1.2)
        precondition(report.packets.count == 3)
        precondition(owner.giveClientWeapon(4, amount: 1))
        send(2)
        precondition(report.packets.last == expected([1,4,1,0]))
        precondition(owner.setClientAmmo(22, amount: 1) && owner.selectOriginalWeapon(22))
        precondition(owner.consumeAnimationShot(weapon: 22) && owner.selected == 0)
        send(3)
        precondition(report.packets.last == expected([2,22,0,0]))
        precondition(owner.setClientAmmo(22, amount: 258))
        send(4)
        precondition(report.packets.last == expected([2,22,2,1]))
        // Unknown ID24 displaces the pistol but cannot claim an empty slot on
        // the server. Removing or resetting other supported slots stays safe.
        precondition(!owner.giveClientWeapon(24, amount: 20))
        let count = report.packets.count
        send(5)
        precondition(report.packets.count == count && owner.legacyWeaponSlotSnapshot()?[2] == nil)
        precondition(owner.resetClientWeapons())
        send(6)
        precondition(report.packets.last == expected([1,0,0,0]))
        precondition(owner.giveClientWeapon(22, amount: 258))
        send(7)
        precondition(report.packets.last == expected([2,22,2,1]))
        precondition(owner.setClientAmmo(22, amount: 0))
        precondition(owner.giveClientWeapon(23, amount: 5))
        precondition(!owner.setClientAmmo(22, amount: 12))
        send(8)
        precondition(report.packets.last == expected([2,23,5,0]))
        precondition(owner.removeClientWeapon(23))
        send(9)
        precondition(report.packets.last == expected([2,0,0,0]))


        let wide = Reporter()
        wide.syncWeaponSlots(now: 0) { [2:(id:22, ammo:-1)] }
        precondition(wide.packets.isEmpty)
        wide.syncWeaponSlots(now: 1) { [2:(id:22, ammo:65_536), 1:(id:4, ammo:1)] }
        precondition(wide.packets == [expected([1,4,1,0,2,22,0,0])])
        wide.syncWeaponSlots(now: 2) { [2:(id:22, ammo:99_999), 1:(id:4, ammo:1)] }
        precondition(wide.packets.last == expected([2,22,159,134]))
        wide.syncWeaponSlots(now: 3) { [2:(id:22, ammo:99_998), 1:(id:4, ammo:1)] }
        precondition(wide.packets.last == expected([2,22,158,134]))

        let wideOwner = NativeWeaponState(catalog: [pistol], policy: .legacySAMP, originalDefinitions: defs, clock: { 10 })
        wideOwner.setClientWeaponReady(true)
        precondition(wideOwner.giveClientWeapon(22, amount: 20_000))
        precondition(wideOwner.rounds == 17 && wideOwner.reserve == 19_983)
        precondition(wideOwner.consumeAnimationShot(weapon: 22))
        precondition(wideOwner.giveClientWeapon(22, amount: 45_536))
        precondition(wideOwner.rounds == 17 && wideOwner.reserve == 65_518)
        let dual = NativeWeaponState.Weapon(id: 22, name: pistol.name, model: pistol.model, range: pistol.range,
                     capacity: 34, interval: pistol.interval, animation: pistol.animation, fireKind: pistol.fireKind)
        wideOwner.updateLegacyFirearm(dual, slot: 2, reload: 1)
        precondition(wideOwner.rounds == 17 && wideOwner.reserve == 65_518)
        precondition(!wideOwner.giveClientWeapon(22, amount: -1))
        precondition(!wideOwner.giveClientWeapon(22, amount: Int(UInt32.max)))
        precondition(!wideOwner.giveClientWeapon(24, amount: Int(Int32.max) + 1))
        precondition(wideOwner.legacyWeaponSlotSnapshot()?[2]?.ammo == 65_535)
        precondition(wideOwner.giveClientWeapon(22, amount: Int(Int32.max)))
        precondition(wideOwner.rounds == 34 && wideOwner.reserve == 99_965)
        wideOwner.updateLegacyFirearm(pistol, slot: 2, reload: 1)
        precondition(wideOwner.rounds == 34 && wideOwner.reserve == 99_965)
        precondition(wideOwner.setClientAmmo(22, amount: 0))
        precondition(wideOwner.setClientAmmo(22, amount: 60_000))
        precondition(wideOwner.selected == 0 && wideOwner.selectOriginalWeapon(22))
        precondition(wideOwner.rounds == 17 && wideOwner.reserve == 59_983)
        precondition(wideOwner.giveClientWeapon(23, amount: 12))
        precondition(wideOwner.legacyWeaponSlotSnapshot()?[2]?.ammo == 12)

        for (slot, first, second) in [(3,25,26), (4,28,29), (5,30,31), (6,33,34)] {
            let variants = [first, second].map { id in
                NativeOriginalWorldArsenal.Definition(id: id, slot: slot, capacity: 2, kind: "INSTANT_HIT", wait: 0, reload: 1)
            }
            let swap = NativeOriginalWorldArsenal(definitions: variants)
            precondition(swap.giveLegacy(first, amount: 40_000) && swap.giveLegacy(second, amount: 12))
            let expected = slot == 6 ? 12 : 40_012
            precondition(swap.ammo?.clip == 2 && swap.ammo?.reserve == expected - 2)
        }
        // Lifecycle and reliable queue behavior, including re-entrant teardown.
        report.spectating = true
        precondition(owner.giveClientWeapon(22, amount: 51))
        let before = report.packets.count
        send(10)
        report.spectating = false
        report.state = .wasted
        send(11)
        precondition(report.packets.count == before)
        report.state = .spawned
        report.duringSend = { report.newSpawn() }
        send(12)
        report.duringSend = nil
        send(13)
        precondition(report.packets.last == expected([1,0,0,0,2,22,51,0]))
        owner.beginOriginalSession()
        precondition(owner.legacyWeaponSlotSnapshot() == nil)
        owner.setClientWeaponReady(true)
        precondition(owner.legacyWeaponSlotSnapshot()?.isEmpty == true)
        for policy in [NativeWeaponState.Policy.installedOffline, .originalWorld, .acknowledgedSelfHost] {
            precondition(NativeWeaponState(policy: policy, originalDefinitions: defs).legacyWeaponSlotSnapshot() == nil)
        }
        let slots = [12: NativeSAMPProtocol.WeaponSlot(id: 40, ammo: 65535),
                     0: NativeSAMPProtocol.WeaponSlot(id: 1, ammo: 1)]
        let targetPacket = try NativeSAMPProtocol.weaponUpdate(slots, targetPlayer: 0x1234, targetActor: 0x5678)
        precondition(Array(targetPacket) == [204,0x34,0x12,0x78,0x56,0,1,1,0,12,40,255,255])
        for (index, id, ammo) in [(-1,22,1),(13,22,1),(2,47,1),(2,-1,1),(2,22,65536),(2,22,-1),(2,0,1)] {
            precondition((try? NativeSAMPProtocol.weaponUpdate([index:.init(id:id,ammo:ammo)], targetPlayer:nil, targetActor:nil)) == nil)
        }
        print("PASS legacy slots: grants, total rounds, final shot, replacement, clear, cadence, retry, reconnect and packet layout")
    }
}
