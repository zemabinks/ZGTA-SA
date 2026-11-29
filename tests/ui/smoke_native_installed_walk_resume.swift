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
        print("PASS grounded pose, partial-world save protection, unreadable saves, off-ground inventory, isolated preview and atomic writes")
    }
}
