// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

@main private enum InstalledWalkResumeCheck {
    static func main() throws {
        let scratch = CommandLine.arguments.dropFirst().first.map { URL(fileURLWithPath: $0, isDirectory: true) } ??
            FileManager.default.temporaryDirectory
        let root = scratch.appendingPathComponent("zgta-walk-resume-\(UUID())", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        precondition(NativeInstalledWalkResume.read(from: root) == .missing)
        let start = NativeInstalledWalkResume(feet: SIMD3(10, 12, 2), facing: 0.25, cameraHeading: 1.125, cameraPitch: -0.45)
        try start.save(in: root)
        precondition(NativeInstalledWalkResume.read(from: root) == .loaded(start))
        let moved = NativeInstalledWalkResume(feet: SIMD3(8, 9, 2), facing: -1.5, cameraHeading: 0.5, cameraPitch: 0,
                                             interior: 6, exteriorDoor: 1, interiorRoom: "test_room")
        precondition(NativeInstalledWalkResume.permitsSaving(hasUnavailableSectors: false, previous: nil, restoredPrevious: false))
        precondition(NativeInstalledWalkResume.permitsSaving(hasUnavailableSectors: false, previous: moved, restoredPrevious: true))
        precondition(!NativeInstalledWalkResume.permitsSaving(hasUnavailableSectors: true, previous: moved, restoredPrevious: true))
        precondition(!NativeInstalledWalkResume.permitsSaving(hasUnavailableSectors: true, previous: nil, restoredPrevious: false))
        precondition(!NativeInstalledWalkResume.permitsSaving(hasUnavailableSectors: false, previous: moved, restoredPrevious: false))
        precondition(!NativeInstalledWalkResume.permitsSaving(hasUnavailableSectors: false, previous: start, restoredPrevious: false))
        try moved.save(in: root)
        precondition(NativeInstalledWalkResume.load(from: root) == moved)
        let ammunition = NativeInstalledWalkResume.Inventory.Rounds(id: 22, clip: 3, reserve: 6)
        let cooldown = NativeInstalledWalkResume.Inventory.PickupCooldown(id: 123, remaining: 24)
        guard let airborne = NativeInstalledWalkResume.checkpoint(grounded: nil, previous: moved, rounds: [ammunition],
                                                                 selected: 22, pickups: [cooldown]) else {
            preconditionFailure("Lost inventory update away from a grounded pose")
        }
        var expected = moved
        expected.inventory = .init(selected: 22, weapons: [ammunition], pickups: [cooldown])
        try airborne.save(in: root)
        precondition(NativeInstalledWalkResume.load(from: root) == expected)
        guard let depleted = NativeInstalledWalkResume.checkpoint(grounded: nil, previous: airborne, rounds: [],
                                                                  selected: 22, pickups: [cooldown]) else {
            preconditionFailure("Lost pickup cooldown when ammunition was depleted")
        }
        expected.inventory = .init(selected: 0, weapons: [], pickups: [cooldown])
        try depleted.save(in: root)
        precondition(NativeInstalledWalkResume.load(from: root) == expected)
        let cleared = NativeInstalledWalkResume.checkpoint(grounded: nil, previous: depleted, rounds: [], selected: 0, pickups: [])
        precondition(cleared == moved)
        let landed = NativeInstalledWalkResume.checkpoint(grounded: start, previous: depleted, rounds: [], selected: 0, pickups: [])
        precondition(landed == start)
        let hurt = NativeInstalledWalkResume.Vitals(health: 63, armour: 24, damageRemainder: 0.25)
        let wounded = NativeInstalledWalkResume.checkpoint(grounded: nil, previous: airborne, rounds: [ammunition],
                                                            selected: 22, pickups: [cooldown], vitals: hurt)
        try wounded?.save(in: root)
        precondition(NativeInstalledWalkResume.load(from: root) == wounded && wounded?.feet == moved.feet)
        precondition(wounded?.inventory?.weapons == [ammunition] && wounded?.vitals == hurt)
        let partiallyAbsorbed = hurt.damaging(0.33, bypassArmour: false)
        precondition(partiallyAbsorbed.health == hurt.health && partiallyAbsorbed.armour == hurt.armour)
        precondition(abs((partiallyAbsorbed.armourDamageRemainder ?? 0) - 0.33) < 1e-8)
        let acrossBoth = partiallyAbsorbed.damaging(24, bypassArmour: false)
        precondition(acrossBoth.armour == 0 && acrossBoth.health == 62)
        let fall = partiallyAbsorbed.damaging(4, bypassArmour: true)
        precondition(fall.health == 59 && fall.armourDamageRemainder == partiallyAbsorbed.armourDamageRemainder)
        precondition(partiallyAbsorbed.restoringHealth()?.armourDamageRemainder == partiallyAbsorbed.armourDamageRemainder)
        precondition(partiallyAbsorbed.restoringArmour()?.armourDamageRemainder == nil)
        let critical = NativeInstalledWalkResume.Vitals(health: 1, armour: 1, damageRemainder: 0.2)
        precondition(critical.damaging(0.25, bypassArmour: false).health == 1)
        var armourSave = moved
        armourSave.vitals = partiallyAbsorbed
        try armourSave.save(in: root)
        precondition(NativeInstalledWalkResume.load(from: root) == armourSave)
        let legacy = Data("{\"health\":100,\"armour\":32,\"damageRemainder\":0}".utf8)
        let oldVitals = try JSONDecoder().decode(NativeInstalledWalkResume.Vitals.self, from: legacy)
        precondition(oldVitals == .init(health: 100, armour: 32, damageRemainder: 0))
        let dead = NativeInstalledWalkResume.Vitals(health: 0, armour: 24, damageRemainder: 0)
        let died = NativeInstalledWalkResume.checkpoint(grounded: nil, previous: wounded, rounds: [ammunition],
                                                         selected: 22, pickups: [cooldown], vitals: dead)
        try died?.save(in: root)
        precondition(NativeInstalledWalkResume.load(from: root)?.vitals == dead)
        var invalidVitals = moved
        invalidVitals.vitals = .init(health: 101, armour: 0, damageRemainder: 0)
        do { try invalidVitals.save(in: root); preconditionFailure("Accepted invalid vitals") }
        catch { }
        precondition(NativeInstalledWalkResume.load(from: root) == died)
        let corruptVitals = try JSONEncoder().encode(invalidVitals)
        try corruptVitals.write(to: root.appendingPathComponent(NativeInstalledWalkResume.Slot.gameplay.rawValue), options: .atomic)
        precondition(NativeInstalledWalkResume.read(from: root) == .loaded(moved))
        try checkWorldClock(at: root, previous: moved, vitals: hurt, rounds: [ammunition])
        checkSimulationTiming()
        try cleared?.save(in: root)
        precondition(NativeInstalledWalkResume.load(from: root) == moved)
        let invalid = NativeInstalledWalkResume(feet: SIMD3(.nan, 0, 0), facing: 0, cameraHeading: 0, cameraPitch: 0)
        do { try invalid.save(in: root); preconditionFailure("Accepted non-finite position") }
        catch { }
        precondition(NativeInstalledWalkResume.load(from: root) == moved)
        let files = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
        precondition(files.count == 1)
        let save = files[0]
        for invalid in [Data("{}".utf8), Data(), Data(repeating: 32, count: (64 << 10) + 1)] {
            try invalid.write(to: save, options: .atomic)
            precondition(NativeInstalledWalkResume.read(from: root) == .unavailable)
        }
        let other = root.appendingPathComponent("other.json")
        try FileManager.default.moveItem(at: save, to: other)
        precondition(NativeInstalledWalkResume.read(from: root) == .missing)
        try FileManager.default.createDirectory(at: save, withIntermediateDirectories: false)
        precondition(NativeInstalledWalkResume.read(from: root) == .unavailable)
        try FileManager.default.removeItem(at: save)
        let absent = root.appendingPathComponent("absent.json")
        try FileManager.default.createSymbolicLink(at: save, withDestinationURL: absent)
        precondition(NativeInstalledWalkResume.read(from: root) == .unavailable)
        try FileManager.default.removeItem(at: save)
        try JSONEncoder().encode(start).write(to: other)
        try FileManager.default.createSymbolicLink(at: save, withDestinationURL: other)
        precondition(NativeInstalledWalkResume.read(from: root) == .unavailable)
        try start.save(in: root, slot: .preview)
        precondition(NativeInstalledWalkResume.load(from: root, slot: .preview) == start)
        precondition(NativeInstalledWalkResume.load(from: root) == nil)
        let beforePreview = try Data(contentsOf: other)
        try moved.save(in: root, slot: .preview)
        precondition(NativeInstalledWalkResume.load(from: root, slot: .preview) == moved)
        let afterPreview = try Data(contentsOf: other)
        precondition(afterPreview == beforePreview)
        print("PASS grounded pose, saved vitals and death, world clock, partial-world save protection, unreadable saves, inventory, isolated preview and atomic writes")
    }

    static func checkWorldClock(at root: URL, previous: NativeInstalledWalkResume, vitals: NativeInstalledWalkResume.Vitals,
                                rounds: [NativeInstalledWalkResume.Inventory.Rounds]) throws {
        typealias WorldClock = NativeInstalledWalkResume.WorldClock
        precondition(NativeInstalledWalkResume.load(from: root)?.worldClockMilliseconds == nil)
        var clock = WorldClock(restored: nil, epochMilliseconds: 2 * WorldClock.millisecondsPerWeek - 100)
        precondition(clock.milliseconds == WorldClock.millisecondsPerWeek - 100)
        clock.advance(by: 0.125)
        precondition(clock.milliseconds == 25)
        for inactiveOrInvalidDelta in [0, -0.08, 0.51, .infinity, .nan] {
            clock.advance(by: inactiveOrInvalidDelta)
        }
        precondition(clock.milliseconds == 25)
        guard let checkpoint = NativeInstalledWalkResume.checkpoint(grounded: nil, previous: previous, rounds: rounds,
                                                                   selected: 22, pickups: [], vitals: vitals,
                                                                   worldClockMilliseconds: clock.milliseconds) else {
            preconditionFailure("Lost the clock while away from a grounded pose")
        }
        try checkpoint.save(in: root)
        let reopened = NativeInstalledWalkResume.load(from: root)
        precondition(reopened == checkpoint && reopened?.feet == previous.feet && reopened?.vitals == vitals)
        clock = WorldClock(restored: reopened?.worldClockMilliseconds, epochMilliseconds: 1_800_000_000_000)
        precondition(clock.milliseconds == 25)

        var invalid = checkpoint
        invalid.worldClockMilliseconds = WorldClock.millisecondsPerWeek
        do { try invalid.save(in: root); preconditionFailure("Accepted an out-of-range clock") }
        catch { }
        precondition(NativeInstalledWalkResume.load(from: root) == checkpoint)
        try JSONEncoder().encode(invalid).write(to: root.appendingPathComponent(NativeInstalledWalkResume.Slot.gameplay.rawValue))
        invalid.worldClockMilliseconds = nil
        precondition(NativeInstalledWalkResume.load(from: root) == invalid)
    }

    static func checkSimulationTiming() {
        let starting = 444_000.0
        for fps in [20, 30, 60, 120] {
            var frame = NativeGameFrameClock()
            var world = NativeInstalledWalkResume.WorldClock(restored: starting, epochMilliseconds: 0)
            _ = frame.advance(timestamp: 100, active: true)
            for index in 1...(fps * 5) {
                let active = frame.advance(timestamp: 100 + Double(index) / Double(fps), active: true)
                world.advance(by: active.delta)
            }
            precondition(abs(world.milliseconds - (starting + 5_000)) < 0.001)
            world.advance(by: frame.advance(timestamp: 109, active: true).delta)
            world.advance(by: frame.advance(timestamp: 125, active: false).delta)
            precondition(abs(world.milliseconds - (starting + 5_000)) < 0.001)
            world.advance(by: frame.advance(timestamp: 140, active: true).delta)
            precondition(abs(world.milliseconds - (starting + 5_000 + 1_000 / 60.0)) < 0.001)
        }
    }
}
