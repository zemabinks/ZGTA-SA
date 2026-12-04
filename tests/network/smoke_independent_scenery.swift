// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import Metal

func authenticate(_ session: URLSession, origin: ServerAddress) async throws {
    let (data, reply) = try await session.data(from: origin.path("api/auth/me"))
    guard let reply = reply as? HTTPURLResponse, reply.statusCode == 200,
          (try JSONSerialization.jsonObject(with: data) as? [String: Any])?["id"] != nil else {
        throw NativeServerScenery.Failure.unavailable
    }
}

@MainActor func verify() async throws {
    let environment = ProcessInfo.processInfo.environment
    let origin = ServerAddress(CommandLine.arguments[1])!
    let expected = CommandLine.arguments[2]
    let configuration = URLSessionConfiguration.ephemeral
    configuration.httpAdditionalHeaders = ["X-Forwarded-For": "127.0.0.1", "Cookie": environment["ZGTA_QA_SCENERY_COOKIE"]!]
    let session = URLSession(configuration: configuration)
    defer { session.invalidateAndCancel() }
    try await authenticate(session, origin: origin)
    var components = URLComponents(url: origin.path("api/world/live"), resolvingAgainstBaseURL: false)!
    components.scheme = "ws"
    let socket = session.webSocketTask(with: components.url!)
    socket.resume()
    defer { socket.cancel(with: .normalClosure, reason: nil) }
    try await socket.send(.string(#"{"t":"hi","sceneryVersion":1,"nativeInventory":true,"inventoryAck":1,"healthAck":1}"#))
    var revision: String?
    for _ in 0..<12 {
        guard case .string(let raw) = try await socket.receive(),
              let value = try JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any],
              value["t"] as? String == "hello" else { continue }
        revision = value["sceneryID"] as? String
        break
    }
    guard revision == expected else { throw NativeServerScenery.Failure.catalogue }
    let loader = NativeServerScenery.Loader(server: origin, configuration: configuration,
                                            cacheRoot: URL(fileURLWithPath: CommandLine.arguments[3]))
    let pack = try await withCheckedThrowingContinuation { (reply: CheckedContinuation<NativeServerScenery.Prepared, Error>) in
        loader.load(expected) { reply.resume(with: $0) }
    }
    guard pack.models.count == 2, pack.placements.map(\.model) == ["marker", "gate"],
          pack.placements[1].coordinates == SIMD3<Float>(1486, -1738, 13),
          pack.placements[1].heading == 90, let device = MTLCreateSystemDefaultDevice() else {
        throw NativeServerScenery.Failure.model
    }
    for plan in pack.models.values {
        let uploaded = try NativeRenderWareModel.Uploaded(plan: plan, device: device)
        guard uploaded.textures.count == 1, uploaded.plan.draws.count == 1 else { throw NativeServerScenery.Failure.model }
        var rgba = [UInt8](repeating: 0, count: 16)
        uploaded.textures[0].getBytes(&rgba, bytesPerRow: 8, from: MTLRegionMake2D(0, 0, 2, 2), mipmapLevel: 0)
        guard Array(rgba.prefix(4)) == [255, 0, 0, 255] else { throw NativeServerScenery.Failure.model }
    }
    print("PASS authenticated self-host hello, versioned downloads, native Metal mesh and texture uploads.")
}

Task { @MainActor in
    do { try await verify(); exit(0) }
    catch { print(error); exit(1) }
}
DispatchQueue.main.asyncAfter(deadline: .now() + 30) { print("Scenery acceptance timed out"); exit(1) }
dispatchMain()
