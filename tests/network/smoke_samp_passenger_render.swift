// SPDX-License-Identifier: AGPL-3.0-only
import CoreGraphics
import Foundation
import ImageIO
import Metal
import simd

private struct TestFailure: Error, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}

private func require(_ result: @autoclosure () -> Bool, _ message: String) throws {
    if !result() { throw TestFailure(message) }
}

private final class Peer {
    let wire: NativeSAMPClient
    let network: NativeMultiplayerClient
    var feet = SIMD3<Float>.zero
    var sync: (() -> Void)?
    var lastStatus = ""
    private var lastSync = -Double.infinity

    init(address: String, version: NativeSAMPProtocol.Version, nickname: String) throws {
        let identity = try NativeSAMPProtocol.installationID(source: Data("0123456789ABCDEFGHIJ".utf8))
        let wire = NativeSAMPClient(address: address, nickname: nickname, version: version, installationID: identity)
        let adapter = NativeSAMPWorldConnection(client: wire)
        self.wire = wire
        network = NativeMultiplayerClient(server: ServerAddress("http://127.0.0.1")!,
                                          automaticRecoveryTimer: false, legacy: adapter)
        network.onLegacyEvent = { [weak self, weak adapter] event in
            if event["t"] as? String == "class" { _ = adapter?.send(["t": "spawn"]) }
            if let point = event["point"] as? SIMD3<Float>, event["t"] as? String == "position" {
                self?.feet = point
            }
        }
        network.onStatus = { [weak self] in self?.lastStatus = $0 }
    }

    func tick(_ now: Double) {
        wire.poll()
        network.tickConnection(now: now)
        guard network.isReady, now - lastSync >= 0.055 else { return }
        lastSync = now
        if let sync { sync() }
        else { network.sendPosition(feet, heading: 0, moving: false, running: false) }
    }
}

/// The diagnostic observer draws only its own authored geometry and live adapter rows.
/// It runs offscreen so there is no dependency on an open window or on installed assets.
private final class Overview {
    private struct Vertex { let position: SIMD2<Float>; let color: SIMD4<Float> }
    private enum Color {
        static let chassis = SIMD4<Float>(0, 0, 1, 1)
        static let driver = SIMD4<Float>(1, 0, 0, 1)
        static let passenger = SIMD4<Float>(1, 1, 0, 1)
        static let walking = SIMD4<Float>(0, 1, 0, 1)
    }

    private let width = 256
    private let height = 128
    private let pixelsPerMeter: Float = 18
    private let queue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState
    private let canvas: MTLTexture
    private let readback: MTLBuffer

    init() throws {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else {
            throw TestFailure("No Metal device available for the rendered observer")
        }
        self.queue = queue
        let library = try device.makeLibrary(source: """
            #include <metal_stdlib>
            using namespace metal;
            struct Vertex { float2 position; float4 color; };
            struct Raster { float4 position [[position]]; float4 color; };
            vertex Raster viewVertex(uint id [[vertex_id]], constant Vertex *vertices [[buffer(0)]]) {
                return {float4(vertices[id].position, 0.0, 1.0), vertices[id].color};
            }
            fragment float4 viewFragment(Raster value [[stage_in]]) { return value.color; }
            """, options: nil)
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = library.makeFunction(name: "viewVertex")
        descriptor.fragmentFunction = library.makeFunction(name: "viewFragment")
        descriptor.colorAttachments[0].pixelFormat = .rgba8Unorm
        pipeline = try device.makeRenderPipelineState(descriptor: descriptor)
        let texture = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: width,
                                                               height: height, mipmapped: false)
        texture.usage = .renderTarget
        texture.storageMode = .private
        guard let canvas = device.makeTexture(descriptor: texture),
              let buffer = device.makeBuffer(length: width * height * 4, options: .storageModeShared)
        else { throw TestFailure("Cannot allocate the small observer render target") }
        self.canvas = canvas
        readback = buffer
    }

    func capture(origin: SIMD3<Float>, driver: RemotePlayer, passenger: RemotePlayer,
                 url: URL, expectSeated: Bool) throws -> [String: [Int]] {
        guard let vehicleID = driver.vehicleID else { throw TestFailure("Observer lost the driver's vehicle") }
        let seated = passenger.ridingVehicleID == vehicleID && passenger.ridingSeat == 1
        var vertices = [Vertex]()
        let pivot = SIMD2(driver.position.x, driver.position.y)
        let originXY = SIMD2(origin.x, origin.y)
        let c = cos(-driver.heading), s = sin(-driver.heading)
        func transform(_ offset: SIMD2<Float>) -> SIMD2<Float> {
            pivot + SIMD2(c * offset.x - s * offset.y, s * offset.x + c * offset.y)
        }
        func pixel(_ point: SIMD2<Float>) -> SIMD2<Float> {
            let offset = (point - originXY) * pixelsPerMeter
            return SIMD2(92 + offset.x, Float(height) * 0.5 - offset.y)
        }
        func quad(_ points: [SIMD2<Float>], _ color: SIMD4<Float>) {
            for index in [0, 1, 2, 2, 1, 3] {
                let p = pixel(points[index])
                let clip = SIMD2(2 * p.x / Float(width) - 1, 1 - 2 * p.y / Float(height))
                vertices.append(Vertex(position: clip, color: color))
            }
        }
        func box(_ center: SIMD2<Float>, _ half: SIMD2<Float>) -> [SIMD2<Float>] {
            [center - half, center + SIMD2(half.x, -half.y), center + SIMD2(-half.x, half.y), center + half]
        }
        quad(box(.zero, SIMD2(1.18, 1.65)).map(transform), Color.chassis)
        let driverSeat = SIMD2<Float>(-0.60, 0.18)
        let passengerSeat = SIMD2<Float>(0.60, 0.18)
        quad(box(driverSeat, SIMD2(repeating: 0.26)).map(transform), Color.driver)
        let onFoot = SIMD2(passenger.position.x, passenger.position.y)
        if seated { quad(box(passengerSeat, SIMD2(repeating: 0.26)).map(transform), Color.passenger) }
        else { quad(box(onFoot, SIMD2(repeating: 0.26)), Color.walking) }

        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = canvas
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 1)
        guard let command = queue.makeCommandBuffer(), let render = command.makeRenderCommandEncoder(descriptor: pass)
        else { throw TestFailure("Cannot encode observer frame") }
        render.setRenderPipelineState(pipeline)
        vertices.withUnsafeBytes { raw in
            render.setVertexBytes(raw.baseAddress!, length: raw.count, index: 0)
        }
        render.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: vertices.count)
        render.endEncoding()
        guard let blit = command.makeBlitCommandEncoder() else { throw TestFailure("Cannot read observer pixels") }
        blit.copy(from: canvas, sourceSlice: 0, sourceLevel: 0, sourceOrigin: .init(),
                  sourceSize: .init(width: width, height: height, depth: 1), to: readback,
                  destinationOffset: 0, destinationBytesPerRow: width * 4, destinationBytesPerImage: width * height * 4)
        blit.endEncoding()
        command.commit()
        command.waitUntilCompleted()
        try require(command.status == .completed, "Metal observer render failed")
        let pixels = Data(bytes: readback.contents(), count: width * height * 4)
        func check(_ world: SIMD2<Float>, _ color: [UInt8], _ label: String) throws -> [Int] {
            let p = pixel(world), x = Int(p.x), y = Int(p.y)
            try require((0..<width).contains(x) && (0..<height).contains(y), "Offscreen sample: " + label)
            let offset = (y * width + x) * 4
            try require(Array(pixels[offset..<offset+4]) == color, "Incorrect rendered pixel: " + label)
            return [x,y]
        }
        let driverPixel = try check(transform(driverSeat), [255, 0, 0, 255], "driver")
        let passengerPixel = try check(transform(passengerSeat), expectSeated ? [255, 255, 0, 255] : [0, 0, 255, 255],
                                       expectSeated ? "passenger" : "cleared passenger seat")
        var visible = ["driver": driverPixel, "passengerSeat": passengerPixel]
        if !expectSeated { visible["passengerOnFoot"] = try check(onFoot, [0, 255, 0, 255], "former passenger on foot") }
        guard let provider = CGDataProvider(data: pixels as CFData),
              let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                                  bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
                                  provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent),
              let png = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)
        else { throw TestFailure("Cannot create an observer screenshot") }
        CGImageDestinationAddImage(png, image, nil)
        try require(CGImageDestinationFinalize(png), "Cannot save observer screenshot")
        return visible
    }
}

private func observe(_ version: NativeSAMPProtocol.Version, address: String, output: URL,
                     overview: Overview) throws -> [String: Any] {
    let profile = version == .dl ? "dl" : "037"
    let driverName = "Driver_" + profile
    let passengerName = "Passenger_" + profile
    let driver = try Peer(address: address, version: version, nickname: driverName)
    let passenger = try Peer(address: address, version: version, nickname: passengerName)
    let observer = try Peer(address: address, version: version, nickname: "Observer_" + profile)
    let peers = [driver, passenger, observer]
    defer { peers.forEach { $0.network.disconnect() } }
    peers.forEach { $0.network.connect() }

    func wait(_ label: String, _ condition: () -> Bool) throws {
        let deadline = ProcessInfo.processInfo.systemUptime + 6
        while !condition(), ProcessInfo.processInfo.systemUptime < deadline {
            let now = ProcessInfo.processInfo.systemUptime
            for peer in peers { peer.tick(now) }
            RunLoop.current.run(until: Date().addingTimeInterval(0.012))
        }
        try require(condition(), "\(profile) \(label): \(peers.map(\.lastStatus))")
    }
    func phase(_ peer: Peer, _ label: String) throws {
        peer.network.sendChat("/qa " + label)
        try wait(label + " echo") { peer.network.chatMessages.contains { $0.contains("QA:" + label) } }
    }
    try wait("all peers spawned and the server vehicle streamed in") {
        peers.allSatisfy { $0.network.isReady && $0.network.orderedVehicles.contains { $0.code.hasPrefix("411.") } }
    }
    guard let vehicle = driver.network.orderedVehicles.first(where: { $0.code.hasPrefix("411.") }),
          let sameVehicle = passenger.network.orderedVehicles.first(where: { $0.id == vehicle.id }),
          let driverID = driver.wire.localID.map(String.init),
          let passengerID = passenger.wire.localID.map(String.init) else {
        throw TestFailure("Owned server did not supply all participant identities")
    }
    func actor(_ id: String) -> RemotePlayer? {
        observer.network.orderedPlayers.first { $0.id == id }
    }
    func driverAt(_ point: SIMD3<Float>) -> Bool {
        guard let row = actor(driverID) else { return false }
        return row.vehicleID == vehicle.id && simd_distance(row.position, point) < 0.1
    }
    func passengerAt(_ point: SIMD3<Float>) -> Bool {
        guard let row = actor(passengerID) else { return false }
        return row.ridingVehicleID == vehicle.id && row.ridingSeat == 1 && row.vehicleID == nil
            && simd_distance(row.position, point) < 0.1
    }
    func drive(_ point: SIMD3<Float>, moving: Bool = false) {
        driver.sync = { [weak driver] in
            driver?.network.sendPosition(point, heading: 0, moving: moving, running: false,
                                         vehicle: vehicle, speed: 0, vehicleHealth: 900,
                                         legacyRotation: SIMD4(1, 0, 0, 0), legacyKeys: moving ? 8 : 0)
        }
    }
    func ride(_ point: SIMD3<Float>) {
        passenger.sync = { [weak passenger] in
            passenger?.network.sendPassengerPosition(NativeSAMPPedCoordinates.feet(point), heading: 0,
                                                      action: 0, velocity: .zero, paused: false)
        }
    }
    let initial = vehicle.position
    try phase(driver, "render_driver")
    try require(driver.network.requestEnter(vehicle), "Driver entry did not queue")
    drive(initial)
    try wait("the observer received the driver") { driverAt(initial) }

    try phase(passenger, "render_passenger")
    try require(passenger.network.requestEnter(sameVehicle, seat: 1), "Passenger entry did not queue")
    ride(initial)
    try wait("the observer received the passenger on the driver's vehicle") {
        driverAt(initial) && passengerAt(initial)
    }
    func capture(_ name: String, seated: Bool) throws -> [String: [Int]] {
        guard let driverRow = actor(driverID), let passengerRow = actor(passengerID),
              driverRow.name == driverName, passengerRow.name == passengerName,
              driverRow.skin == 0, passengerRow.skin == 0 else {
            throw TestFailure("Observer lost the authored participants' identities")
        }
        return try overview.capture(origin: initial, driver: driverRow, passenger: passengerRow,
                                    url: output.appendingPathComponent(profile + "-" + name + ".png"), expectSeated: seated)
    }
    let before = try capture("seated", seated: true)

    try phase(driver, "render_moved")
    let moved = initial + SIMD3(3, 0, 0)
    drive(moved, moving: true)
    ride(moved)
    try wait("both observer rows followed the moved vehicle") { driverAt(moved) && passengerAt(moved) }
    let after = try capture("moved", seated: true)
    for role in ["driver", "passengerSeat"] {
        try require(after[role]![0] - before[role]![0] == 54 && after[role]![1] == before[role]![1],
                    role + " did not move with the same vehicle")
    }

    try phase(passenger, "render_exit")
    let outside = NativeSAMPPedCoordinates.feet(moved + SIMD3(0, -2.4, 0))
    passenger.network.sendPassengerExit(outside, heading: 0)
    passenger.feet = outside
    passenger.sync = nil
    try wait("the observer received the foot state and retired the seat") {
        guard let row = actor(passengerID) else { return false }
        return driverAt(moved) && row.ridingVehicleID == nil && row.vehicleID == nil
            && simd_distance(row.position, outside) < 0.1
    }
    let exited = try capture("exited", seated: false)
    return ["profile": profile, "driver": driverName, "passenger": passengerName, "vehicle": vehicle.id,
            "seated": before, "moved": after, "exited": exited]
}

let output = URL(fileURLWithPath: CommandLine.arguments[2])
do {
    let overview = try Overview()
    var cases = [[String: Any]]()
    for version in [NativeSAMPProtocol.Version.v037, .dl] {
        cases.append(try observe(version, address: CommandLine.arguments[1], output: output, overview: overview))
    }
    let report: [String: Any] = ["status": "PASS", "cases": cases,
                                "scope": "Live owned open.mp peers and offscreen Metal observer using authored geometry"]
    try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys])
        .write(to: output.appendingPathComponent("native-report.json"))
    print("PASS 0.3.7 and 0.3.DL live render observer. Each has two seated roles, coordinated movement and seat retirement.")
} catch {
    FileHandle.standardError.write(Data("FAIL: \(error)\n".utf8))
    exit(1)
}
