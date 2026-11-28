// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

@main private enum InstalledWalkResumeCheck {
    static func main() throws {
        let scratch = CommandLine.arguments.dropFirst().first.map { URL(fileURLWithPath: $0, isDirectory: true) } ??
            FileManager.default.temporaryDirectory
        let root = scratch.appendingPathComponent("zgta-walk-resume-\(UUID())", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        precondition(NativeInstalledWalkResume.load(from: root) == nil)
        let start = NativeInstalledWalkResume(feet: SIMD3(10, 12, 2), facing: 0.25, cameraHeading: 1.125, cameraPitch: -0.45)
        try start.save(in: root)
        precondition(NativeInstalledWalkResume.load(from: root) == start)
        let moved = NativeInstalledWalkResume(feet: SIMD3(8, 9, 2), facing: -1.5, cameraHeading: 0.5, cameraPitch: 0,
                                             interior: 6, exteriorDoor: 1)
        try moved.save(in: root)
        precondition(NativeInstalledWalkResume.load(from: root) == moved)
        let invalid = NativeInstalledWalkResume(feet: SIMD3(.nan, 0, 0), facing: 0, cameraHeading: 0, cameraPitch: 0)
        do { try invalid.save(in: root); preconditionFailure("Accepted non-finite position") }
        catch { }
        precondition(NativeInstalledWalkResume.load(from: root) == moved)
        let files = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
        precondition(files.count == 1)
        let save = files[0]
        for invalid in [Data("{}".utf8), Data(repeating: 32, count: 5000)] {
            try invalid.write(to: save, options: .atomic)
            precondition(NativeInstalledWalkResume.load(from: root) == nil)
        }
        let other = root.appendingPathComponent("other.json")
        try FileManager.default.moveItem(at: save, to: other)
        try JSONEncoder().encode(start).write(to: other)
        try FileManager.default.createSymbolicLink(at: save, withDestinationURL: other)
        precondition(NativeInstalledWalkResume.load(from: root) == nil)
        print("PASS walk position, camera and interior return door; atomic replacement and invalid save handling")
    }
}
