// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import Metal
import simd

/// Exercise the original model, gait and collision resources from an already installed private world.
@main enum OriginalCrossingStyles {
    static func main() throws {
        let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        guard let region = try NativeISORegionInstallation.loadWalkingCoverage(from: NativeResourceStore(root: root), pagingGeometry: true),
              let data = region.walkingAvatarReceipt, let graph = region.roadPaths,
              let device = MTLCreateSystemDefaultDevice(), let physics = SwiftRapierWorld(gravity: .zero) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let animation = try NativeISOAvatarInstallation.restore(data).library
        let pages = region.pedestrianPages.values.sorted { $0.entry.id < $1.entry.id }
        precondition(pages.count == 298)
        let groups = Dictionary(grouping: pages) { $0.entry.gait.crossingClip }
        let expected: Set<String> = ["ped/roadcross", "ped/roadcross_old", "ped/roadcross_gang",
                                     "ped/roadcross_female", "skate/skate_idle"]
        precondition(Set(groups.keys) == expected)
        let legacy = NativeISOAvatarInstallation.Locomotion(walk:"walk_civi", run:"run_civi", sprint:"sprint_civi",
                                                           idle:"idle_stance", roadCross:nil, walkStart:nil)
        precondition(legacy.crossingClip == "ped/roadcross")
        guard let link = graph.pedestrianLinks(from: .init(area: 13, node: 1488)).first(where: { $0.to == .init(area: 13,node:1489) && $0.crossing == .uncontrolled }) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let collision = try NativeInstalledSectionCollision(world: physics, instances: region.instances, sourceSlots: region.sourceSlots,
            collisions: region.collisions, collisionPages: region.collisionPages, walkingAreas: region.cells.map { ($0.center, $0.radius) },
            usesAuthoredFootprintCoverage: region.hasCompleteExteriorReceipts, streamingNear: SIMD3<Float>(link.start))
        try collision.stream(near: SIMD3<Float>(link.start), force: true)
        precondition(physics.step())
        func ground(_ point: SIMD3<Double>) -> SIMD3<Double>? {
            collision.support(near: SIMD3<Float>(point), above: 0.5, below: 1.4, excluding: []).map(SIMD3<Double>.init)
        }
        guard let start = ground(link.start) else { throw CocoaError(.fileReadCorruptFile) }
        for name in groups.keys.sorted() {
            guard let members = groups[name], let page = members.first, let duration = animation.duration(of:name),
                  duration > 0, duration < 10 else { throw CocoaError(.fileReadCorruptFile) }
            let actor = try NativeRenderWarePedModel.Uploaded(plan: page.load(), device: device).actor
            let gait = page.entry.gait
            let walk = gait.qualified(gait.walk)
            guard let walkTime = animation.duration(of:walk), walkTime > 0 else { throw CocoaError(.fileReadCorruptFile) }
            var style = NativeFootAnimationStyle()
            style.setMovementClips(walk: walk, run: gait.qualified(gait.run), sprint: gait.qualified(gait.sprint),
                                   idle: gait.qualified(gait.idle), block: gait.block)
            func soundEvents(ratio: Double) -> Set<String> {
                let animator = NativeFootAnimation(library: animation, style: style, random: { 0.5 })
                var result = Set<String>()
                animator.onStep = { result.insert($0) }
                var input = NativeFootAnimation.Input()
                input.ratio = ratio
                for _ in 0..<360 { _ = animator.update(delta: 1.0/60, input: input) }
                return result
            }
            if gait.block == "skate" {
                precondition(soundEvents(ratio: 1) == ["skateWalkL", "skateWalkR"])
                precondition(soundEvents(ratio: 2) == ["skateL", "skateR"])
            } else {
                precondition(style.skates == nil)
            }
            let meteredPace = simd_length(animation.cycleTravel(walk)) / walkTime
            // A skater's glide need not fit the offline civilian walking-speed budget.
            // Supply a common pace here to isolate just the original crossing delay.
            let pace = (0.2...2.5).contains(meteredPace) ? meteredPace : 1
            var difference: Float = 0
            for fraction in [0.17, 0.41, 0.72] {
                func head(_ clip: String) -> simd_float4x4 {
                    let pose = actor.originalPose(blends: [.init(clip:clip, time:duration*fraction, weight:1, zeroSide:true)], library:animation)
                    return actor.transform(bone:5,in:pose)!
                }
                let original = head(name), standard = head("ped/roadcross")
                for column in 0..<4 { difference = max(difference, simd_distance(original[column], standard[column])) }
            }
            precondition(name == "ped/roadcross" ? difference == 0 : difference > 0.001)
            for rate in [30, 60, 120] {
                let dt = 1.0 / Double(rate)
                var walker = NativeInstalledCivilianPopulation.Walker(id:1, model:page.entry.id, feet:start, heading:link.heading,
                                                                    link:link, travelled:0)
                var elapsed = 0.0
                while walker.travelled == 0 && elapsed < duration + 3*dt {
                    _ = walker.advance(at: elapsed, elapsed:dt, pace:pace, lookDuration:duration, ground:ground)
                    if walker.travelled == 0 { precondition(walker.crossingLookTime != nil && walker.feet == start) }
                    elapsed += dt
                }
                precondition(walker.travelled > 0 && walker.crossingLookTime == nil && elapsed - dt >= duration-1e-8 && elapsed-dt <= duration+dt+1e-8)
            }
            print("PASS", name, "models", members.count, "skin", page.entry.id, "originalSeconds", duration,
                  "headPoseDelta", difference, "walkMetersPerSecond", meteredPace, "realTerrain30_60_120")
        }
    }
}
