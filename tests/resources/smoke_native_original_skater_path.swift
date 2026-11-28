// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import simd

@main enum OriginalSkaterPaths {
    static func main() throws {
        let root = URL(fileURLWithPath: CommandLine.arguments[1])
        let reference = try JSONDecoder().decode([String: Double].self, from: Data(contentsOf:
            URL(fileURLWithPath: CommandLine.arguments[2])))
        guard let region = try NativeISORegionInstallation.loadWalkingCoverage(from: NativeResourceStore(root: root), pagingGeometry: true),
              let data = region.walkingAvatarReceipt, let graph = region.roadPaths, let tables = region.population,
              let physics = SwiftRapierWorld(gravity: .zero) else { throw CocoaError(.fileReadCorruptFile) }
        let library = try NativeISOAvatarInstallation.restore(data).library
        var speeds = [String: Double]()
        for page in region.pedestrianPages.values {
            let gait = page.entry.gait
            guard let speed = gait.pathSpeed(in: library) else { fatalError("Valid installed gait rejected: " + gait.walk) }
            let key = gait.qualified(gait.walk)
            guard let original = reference[key], abs(speed - original) < 1e-5 else { fatalError("Original pace differs: " + key) }
            speeds[key] = speed
        }
        let skaters = region.pedestrianPages.values.filter { $0.entry.gait.block == "skate" }.sorted { $0.entry.id < $1.entry.id }
        precondition(skaters.map { $0.entry.id } == [92, 99])
        let names = Set(skaters.map { $0.entry.model })
        precondition(speeds["ped/jog_malea"]! > 4 && speeds["ped/jog_femalea"]! > 3)
        // Choose an actual sidewalk in an original zone whose daytime population includes both skaters.
        var beach: SIMD3<Double>?
        search: for area in graph.loadedAreas {
            for index in stride(from: 0, to: 65535, by: 7) {
                guard let node = try? graph.node(.init(area: area, node: UInt16(index))) else { break }
                guard node.kind == .ped, node.position.x > 0, node.position.x < 1200,
                      node.position.y < -1400, node.position.z > 0, node.position.z < 30 else { continue }
                let position = SIMD3<Float>(node.position)
                let groups = tables.civilianGroups(at: position, hour: 12, weekend: false)
                guard groups.contains(where: { names.isSubset(of: $0.models) }),
                      let cycle = tables.cycle(at: position, hour: 12, weekend: false),
                      Int(cycle[0]) * Int(cycle[5]) >= 100,
                      graph.pedestrianLinks(near: node.position, minimumRange: 22).count >= 6 else { continue }
                beach = node.position
                break search
            }
        }
        guard let focus = beach else { fatalError("No original beach route in the installed world") }
        let collision = try NativeInstalledSectionCollision(world: physics, instances: region.instances,
            sourceSlots: region.sourceSlots, collisions: region.collisions, collisionPages: region.collisionPages,
            walkingAreas: region.cells.map { ($0.center, $0.radius) }, usesAuthoredFootprintCoverage: region.hasCompleteExteriorReceipts,
            streamingNear: SIMD3<Float>(focus))
        try collision.stream(near: SIMD3<Float>(focus), force: true)
        precondition(physics.step())
        func ground(_ p: SIMD3<Double>) -> SIMD3<Double>? {
            collision.support(near: SIMD3<Float>(p), above: 0.5, below: 1.4, excluding: []).map(SIMD3<Double>.init)
        }
        for skater in skaters {
            let name = skater.entry.model, id = skater.entry.id, gait = skater.entry.gait
            guard let pace = gait.pathSpeed(in: library), let angle = region.pedestrianHeadingRates[name],
                  let delay = library.duration(of: gait.crossingClip) else { throw CocoaError(.fileReadCorruptFile) }
            precondition((6.7...6.8).contains(pace) && angle == 6)
            for fps in [30, 60, 120] {
                let population = NativeInstalledCivilianPopulation(graph: graph, tables: tables, models: [name: id])
                let dt = 1 / Double(fps)
                func step(_ time: Double) {
                    population.step(time: time, focus: focus, hour: 12, weekend: false, active: true, ground: ground,
                        walkSpeed: { $0 == id ? pace : nil }, turningRate: { _ in NativeFootAnimationStyle.radiansPerSecond(headingChange: angle) },
                        lookDuration: { _ in delay })
                }
                step(0)
                guard let before = population.walkers.first else { fatalError("Original pedestrian failed to spawn on the supported route") }
                step(dt)
                let after = population.walkers[0]
                let distance = min(before.link.length - before.travelled, pace * dt)
                precondition(distance > 0 && after.model == id && simd_distance(before.feet, after.feet) > 0.01)
                precondition(abs((after.animationTime - before.animationTime) * pace - distance) < 1e-7)
            }
            print("PASS original skater", name, "m/s", pace, "on an original collision-supported beach path at 30/60/120 Hz")
        }
        print("PASS", region.pedestrianPages.count, "installed character definitions;", speeds.count, "original walk clips")
    }
}
