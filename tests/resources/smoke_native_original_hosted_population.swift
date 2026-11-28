// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import Metal
import simd

/// Read a capture emitted by our independent server's pedestrian encoder.
@main enum OriginalHostedPopulation {
    static func main() throws {
        let paths = CommandLine.arguments.dropFirst().map { URL(fileURLWithPath: $0) }
        guard let region = try NativeISORegionInstallation.loadWalkingCoverage(from: .init(root: paths[0]), pagingGeometry: true),
              let roads = region.roadPaths, let data = region.walkingAvatarReceipt,
              let device = MTLCreateSystemDefaultDevice() else { throw CocoaError(.fileReadCorruptFile) }
        let graphBytes = try roads.encodeHostedPedestrianPaths()
        let independent = try Data(contentsOf: paths[1])
        precondition(graphBytes == independent, "On-device topology differs from independent PC conversion")
        let crc = try String(contentsOf: paths[3], encoding: .ascii)
        let graph = try NativeAmbientPedestrianPaths(data: graphBytes, expectedCRC: crc)
        let partial = try roads.restricting(to: [13])
        do { _ = try partial.encodeHostedPedestrianPaths(); preconditionFailure("Incomplete map produced a server topology") }
        catch NativeOriginalPathFailure.malformed { }
        let other = try Data(contentsOf: paths[4])
        let otherCRC = NativeAmbientPedestrianPaths.crc32(other)
        precondition(crc != otherCRC)
        do { _ = try NativeAmbientPedestrianPaths(data: graphBytes, expectedCRC: otherCRC); preconditionFailure("Accepted a different server's CRC") }
        catch NativeAmbientPedestrianPaths.Failure.identity { }
        let clock = 10_000.0
        let events = try NativeAmbientPedestrianProtocol.decodeMessage(Data(contentsOf: paths[2]), nowServerMilliseconds: clock)
        let scene = NativeAmbientPedestrians()
        precondition(scene.configure(level: 1, paths: crc))
        events.forEach { scene.receive($0, serverNow: clock, received: 1) }
        precondition(scene.install(graph))
        let library = try NativeISOAvatarInstallation.restore(data).library
        let focus = SIMD3<Double>(2050,-1612,13.4)
        let initial = scene.frames(at: 1, near: focus)
        precondition(initial.map(\.skin) == [92, 90, 7], "Hosted pedestrians must be admitted closest first")
        var controllers: [UInt16: NativeAmbientPedestrianAnimation] = [:]
        var actors: [UInt16: NativeSkeletalActor] = [:]
        var movement: [UInt16: String] = [:]
        var animated = Set<UInt16>()
        for frame in initial {
            guard let page = region.pedestrianPages[Int(frame.skin)],
                  let angle = region.pedestrianHeadingRates[page.entry.model] else { throw CocoaError(.fileReadCorruptFile) }
            let pose = page.entry.gait.animationStyle(turningRate: NativeFootAnimationStyle.radiansPerSecond(headingChange: angle))
            let uploaded = try NativeRenderWarePedModel.Uploaded(plan: page.load(), device: device)
            controllers[frame.id] = .init(library: library, style: pose, weapons: [:], random: { 0.5 })
            actors[frame.id] = uploaded.actor
            movement[frame.id] = pose.walk
        }
        for tick in 0...120 {
            let time = 1 + Double(tick) / 60
            let frames = scene.frames(at: time, near: focus)
            for frame in frames {
                var snapshot = NativeAmbientPedestrianAnimation.Snapshot()
                snapshot.id = frame.id
                snapshot.position = frame.position
                snapshot.heading = frame.heading
                snapshot.speed = hypot(frame.velocity.x, frame.velocity.y)
                snapshot.flags = frame.flags
                snapshot.state = frame.state
                snapshot.seed = frame.seed
                guard let rendered = controllers[frame.id]?.update(at: time, active: true, snapshot: snapshot),
                      let actor = actors[frame.id], let walk = movement[frame.id] else { continue }
                if rendered.blends.contains(where: { $0.clip == walk && $0.weight > 0.05 }) {
                    let pose = actor.originalPose(blends: rendered.blends, library: library)
                    if let head = actor.transform(bone: 5, in: pose), head.columns.3.z.isFinite { animated.insert(frame.skin) }
                }
            }
        }
        precondition(animated == [92, 90, 7], "Hosted movement must reach the original skater, jogger and civilian rigs")
        struct Live: Decodable { let serverTime: Double; let sharedPacket: String; let gamePeers: Int; let assetRequests: [String] }
        let live = try JSONDecoder().decode(Live.self, from: Data(contentsOf: paths[5]))
        precondition(live.gamePeers == 2 && live.assetRequests.isEmpty)
        let wire = try Data(contentsOf: URL(fileURLWithPath: live.sharedPacket))
        let observed = try NativeAmbientPedestrianProtocol.decodeMessage(wire, nowServerMilliseconds: live.serverTime)
        let replay = NativeAmbientPedestrians()
        precondition(replay.configure(level: 1, paths: crc) && replay.install(graph))
        observed.forEach { replay.receive($0, serverNow: live.serverTime, received: 1) }
        let participants = replay.frames(at: 1, near: focus)
        precondition(!participants.isEmpty)
        for npc in participants {
            guard let page = region.pedestrianPages[Int(npc.skin)], let angle = region.pedestrianHeadingRates[page.entry.model] else {
                throw CocoaError(.fileReadCorruptFile)
            }
            let actor = try NativeRenderWarePedModel.Uploaded(plan: page.load(), device: device).actor
            let controller = NativeAmbientPedestrianAnimation(library: library,
                style: page.entry.gait.animationStyle(turningRate: NativeFootAnimationStyle.radiansPerSecond(headingChange: angle)), weapons: [:])
            var snapshot = NativeAmbientPedestrianAnimation.Snapshot()
            snapshot.id = npc.id; snapshot.position = npc.position; snapshot.speed = hypot(npc.velocity.x, npc.velocity.y)
            snapshot.heading = npc.heading; snapshot.flags = npc.flags; snapshot.seed = npc.seed
            _ = controller.update(at: 1, active: true, snapshot: snapshot)
            guard let rendered = controller.update(at: 1.1, active: true, snapshot: snapshot), !rendered.blends.isEmpty,
                  let head = actor.transform(bone: 5, in: actor.originalPose(blends: rendered.blends, library: library)),
                  head.columns.3.z.isFinite else { throw CocoaError(.fileReadCorruptFile) }
        }
        print("PASS",participants.count,"original NPC rigs for the same live packet received by both server peers")
        print("PASS", graph.nodeCount, "nodes", graph.linkCount, "links; byte-for-byte on-device topology", crc,
              "and different server CRC rejected; three original ISO characters follow independent server packets")
    }
}
