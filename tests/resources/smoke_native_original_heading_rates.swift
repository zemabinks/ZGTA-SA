// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

/// The expected model/degree table comes from the caller's separate reference installation.
@main enum OriginalHeadingRatesSmoke {
    static func main() throws {
        let paths = CommandLine.arguments.dropFirst().map { URL(fileURLWithPath: $0) }
        precondition(paths.count == 3)
        let iso = paths[0], root = paths[1]
        let marker = try String(contentsOf: root.appendingPathComponent(".isolated-heading-test"), encoding: .utf8)
        precondition(marker == "isolated heading update\n")
        let expected = try JSONDecoder().decode([String: Double].self, from: Data(contentsOf: paths[2]))
        let store = NativeResourceStore(root: root)
        let target = root.appendingPathComponent(NativeISORegionInstallation.receiptName)
        func inode() throws -> UInt64 {
            let attrs = try FileManager.default.attributesOfItem(atPath: target.path)
            return (attrs[.systemFileNumber] as! NSNumber).uint64Value
        }
        let original = try inode()
        precondition(NativeISOGeographicSection.hasOlderInstalledCharacterCatalog(in: root))
        let missing = root.appendingPathComponent("absent-disc.iso")
        do {
            try NativeISOGeographicSection.updateInstalledPedestrians(from: missing, store: store, cancellation: .init(), progress: { _ in })
            preconditionFailure("Missing media published a new index")
        } catch {}
        let cancel = NativeISOExtraction.Cancellation()
        do {
            try NativeISOGeographicSection.updateInstalledPedestrians(from: iso, store: store, cancellation: cancel) { phase in
                if phase.hasPrefix("Installing characters") { cancel.cancel() }
            }
            preconditionFailure("Cancellation after extraction published an incomplete index")
        } catch NativeISOExtraction.Failure.cancelled {}
        let preserved = try inode()
        precondition(preserved == original)
        try NativeISOGeographicSection.updateInstalledPedestrians(from: iso, store: store, cancellation: .init()) {
            print($0); fflush(stdout)
        }
        let upgraded = try inode()
        precondition(upgraded != original && !NativeISOGeographicSection.hasOlderInstalledCharacterCatalog(in: root))
        try NativeISOGeographicSection.updateInstalledPedestrians(from: missing, store: store, cancellation: .init(), progress: { _ in })
        let retried = try inode()
        precondition(retried == upgraded)
        guard let world = try NativeISORegionInstallation.loadWalkingCoverage(from: NativeResourceStore(root: root), pagingGeometry: true),
              world.hasCompleteExteriorReceipts, world.pedestrianPages.count == 298,
              let link = world.roadPaths?.pedestrianLinks(from: .init(area: 13, node: 1488)).first else {
            throw CocoaError(.fileReadCorruptFile)
        }
        precondition(world.pedestrianHeadingRates == expected && Set(expected.values) == [6, 7.5, 9, 15])
        precondition(world.pedestrianTypes["wfypro"] == "prostitute" && world.pedestrianTypes["lapd1"] == "cop")
        precondition(world.pedestrianTypes["wmost"] == "civmale" && world.pedestrianTypes["truth"] == nil)
        for degrees in Set(expected.values).sorted() {
            let value = NativeFootAnimationStyle.radiansPerSecond(headingChange: degrees)
            // Turn from zero toward a quarter turn. First compare a fixed interval before alignment.
            let expectedAngle = degrees * 50 * (0.1 * Double.pi / 180)
            for fps in [30, 60, 120] {
                let dt = 1 / Double(fps)
                let motor = NativeFootLocomotion()
                var input = NativeFootLocomotion.Input()
                input.stick = SIMD2(1, 0)
                input.turningRate = value
                var walker = NativeInstalledCivilianPopulation.Walker(id: 1, model: 7, feet: link.start,
                    heading: link.heading - .pi / 2, link: link, travelled: 0)
                let start = walker.heading
                for step in 1...fps {
                    _ = motor.update(delta: dt, input: input)
                    _ = walker.advance(at: Double(step) * dt, elapsed: dt, pace: 1, lookDuration: 2, turningRate: value, ground: { $0 })
                    if step == fps / 10 {
                        precondition(abs(motor.heading - expectedAngle) < 1e-8)
                        precondition(abs(walker.heading - start - expectedAngle) < 1e-8)
                    }
                }
                precondition(abs(motor.heading - .pi / 2) < 1e-8 && abs(walker.heading - link.heading) < 1e-8)
            }
            print("PASS original heading", degrees, "degrees per tick; player and civilian at 30/60/120 Hz")
        }
        print("PASS", expected.count, "original model rates, atomic upgrade, cancellation, no-disc retry and offline reopen")
    }
}
