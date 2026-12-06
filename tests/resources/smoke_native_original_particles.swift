// SPDX-License-Identifier: AGPL-3.0-only
import Metal
import simd

// SHARED_AUTHORED_FXP
let fixture = text.replacingOccurrences(of: "authored_sprite", with: "session_texture")
    .replacingOccurrences(of: "NUM_INFOS: 2", with: "NUM_INFOS: 3")
    .replacingOccurrences(of: "LODSTART: 10", with: """
FX_INFO_EMLIFE_DATA:
LIFE:
FX_INTERP_DATA:
LOOPED: 0
NUM_KEYS: 1
FX_KEYFLOAT_DATA:
TIME: 0
VAL: 1
BIAS:
FX_INTERP_DATA:
LOOPED: 0
NUM_KEYS: 1
FX_KEYFLOAT_DATA:
TIME: 0
VAL: 0
LODSTART: 10
""")
let fixtureTXD = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
let packed = try NativeOriginalParticleResources.prepare(fxp: Data(fixture.utf8), particle: fixtureTXD, effects: fixtureTXD)
let packURL = URL(fileURLWithPath: CommandLine.arguments[2]).appendingPathComponent("authored-local-effects")
try packed.write(to: packURL, options: .withoutOverwriting)
let reopened = try NativeOriginalParticleResources.decode(Data(contentsOf: packURL))
require(reopened.document.systems.count == 1, "Cold decode retains original definitions")
require(reopened.document.systems["authored_effect"]!.emitters[0].infos.count == 3, "Ordered repeated setters survive storage")
require(reopened.textures.metadata.sprites["session_texture"] != nil, "Cold decode uses original image names")
let runtime = try NativeParticleEffects(data: reopened.runtimeDefinitions, textures: ["session_texture"], random: { 0.37 })
runtime.spawn("authored_effect", at: SIMD3(0,0,2), velocity: .zero)
runtime.update(delta: 0.01)
require(runtime.shown.count == 1 && runtime.shown[0].life == 1, "Local original definition reaches native FX runtime")
// A finite source rate multiplied by a large elapsed time must stay within
// the existing particle pool, including when their product overflows.
let highRate: [String: Any] = ["systems": ["test": ["length": 1,
    "emitters": [["texture": "session_texture", "infos": ["emrate": ["rate": [[0, 1_000_000_000]]],
    "emlife": ["life": [[0, 1]]]]]]]]]
let bounded = try NativeParticleEffects(data: JSONSerialization.data(withJSONObject: highRate),
                                        textures: ["session_texture"], random: { 0.5 })
bounded.burst("test", at: .zero, delta: Double.greatestFiniteMagnitude)
require(bounded.shown.isEmpty, "Nonfinite emission budget rejected before integer conversion")
bounded.burst("test", at: .zero, delta: 1)
require(bounded.shown.count == 1024, "Excess source rate bounded by the ordinary ring")
var malformedPacks = [Data(), Data(packed.dropLast()), packed + Data([0])]
var magic = packed; magic[0] = 0; malformedPacks.append(magic)
for offset in [4,8,12] {
    var bad = packed
    for i in offset..<offset+4 { bad[i] = 255 }
    malformedPacks.append(bad)
}
for bad in malformedPacks {
    do { _ = try NativeOriginalParticleResources.decode(bad); preconditionFailure("Unsafe original effect envelope admitted") }
    catch { checks += 1 }
}
var real = reopened
if CommandLine.arguments[3] != "-" {
    let source = URL(fileURLWithPath: CommandLine.arguments[3])
    let originals = try ["effects.fxp","particle.txd","effectsPC.txd"].map { try Data(contentsOf: source.appendingPathComponent($0)) }
    let payload = try NativeOriginalParticleResources.prepare(fxp: originals[0], particle: originals[1], effects: originals[2])
    let receipt = packURL.deletingLastPathComponent().appendingPathComponent("owned-original-effects")
    try payload.write(to: receipt, options: .withoutOverwriting)
    real = try NativeOriginalParticleResources.decode(Data(contentsOf: receipt))
    require(real.document.systems.count == 82 && real.textures.metadata.sprites.count == 36, "Actual complete original effect corpus survives disk reopen")
    let e = try NativeParticleEffects(data: real.runtimeDefinitions, textures: Set(real.textures.metadata.sprites.keys), random: { 0.37 })
    for name in ["flamethrower", "spraycan", "extinguisher"] {
        require(e.has(name), "Actual original stream definition installed")
        e.burst(name, at: SIMD3(0,0,2), delta: 0.2, options: .init(time: 0.5))
    }
    e.update(delta: 0.02)
    require(!e.shown.isEmpty && e.shown.allSatisfy { $0.position.x.isFinite && $0.life > 0 }, "Actual original streams emit finite native particles")
    e.clear()
    e.play("water_splash_big", at: SIMD3(12,-8,4.5))
    for _ in 0..<6 { e.update(delta: 1.0 / 60) }
    require(e.shown.contains { $0.shows > 0 && $0.life > $0.age }, "Installed original dive effect never emitted a visible particle")
    e.clear()
    let water = SIMD3<Double>(12, -8, 4.5)
    e.swimSurface(at: water, heading: 0, treading: true, delta: 0.4)
    e.update(delta: 0.1)
    guard let first = e.shown.first, let anchor = first.anchor else { fatalError("Original tread ring missing") }
    let relocated = water + SIMD3<Double>(0.2, 0.3, 0)
    e.swimSurface(at: relocated, heading: 0, treading: true, delta: 0.01)
    e.update(delta: 0.01)
    require(e.shown.first?.anchor === anchor, "Tread ring shares its swimmer's anchor across ticks")
    require(simd_distance(e.shown.first!.position, first.position + relocated - water) < 1e-8, "Tread ring follows the surface")
    e.swimSurface(at: relocated, heading: .pi / 2, treading: false, delta: 1.0 / 60)
    guard let wake = e.shown.first else { fatalError("Original stroke wake missing") }
    require(e.shown.count == 1 && wake.anchor == nil && wake.emitter?.texture == "boatwake1", "Leaving tread retires attached rings and sheds one wake")
    require(abs(wake.turned - .pi / 2) < 1e-8 && wake.big == 0.4 && wake.faint == 0.2, "Wake heading, scale and opacity")
    e.swimSurface(at: water, heading: 0, treading: true, delta: 0.4)
    e.endTreading()
    require(e.shown.count == 1 && e.shown[0].position == wake.position, "Leaving water preserves only independently shed wakes")
    for hz in [25, 30, 50, 60, 120] {
        e.clear()
        e.swimSurface(at: water, heading: 0, treading: true, delta: 0.001)
        for frame in 1...hz {
            let point = water + SIMD3<Double>(0, Double(frame) / Double(hz), 0)
            e.swimSurface(at: point, heading: 0, treading: false, delta: 1 / Double(hz))
        }
        let trail = e.shown.sorted { $0.position.y < $1.position.y }
        require(trail.count == 30, "One second of strokes sheds 30 wakes at \(hz) Hz")
        for (index, wake) in trail.enumerated() {
            require(abs(wake.position.y - water.y - Double(index) / 30) < 1e-8, "Wake spacing at \(hz) Hz")
        }
    }
    e.clear()
    e.swimSurface(at: water, heading: 0, treading: true, delta: 0.4)
    let localAnchor = e.shown.first!.anchor!
    func swimmer(_ id: String, _ distance: Double, tread: Bool) -> NativeParticleEffects.SurfaceSwimmer {
        .init(id: id, point: water + SIMD3(distance, 0, 0), heading: 0, treading: tread)
    }
    e.remoteSwimSurfaces([swimmer("a", 19, tread: true), swimmer("b", 21, tread: true),
                          swimmer("c", 49, tread: false), swimmer("d", 51, tread: false)], eye: water, delta: 0.4)
    let anchors = Set(e.shown.compactMap { $0.anchor.map(ObjectIdentifier.init) })
    require(anchors.count == 2 && e.shown.filter { $0.anchor == nil }.count == 12, "Original FX draw distances and separate swimmer anchors")
    e.remoteSwimSurfaces([swimmer("c", 3, tread: false)], eye: water, delta: 0.1)
    require(e.shown.allSatisfy { $0.anchor == nil || $0.anchor === localAnchor }, "Stream-out retires only that swimmer's rings")
    let strokes = e.shown.filter { $0.anchor == nil }
    require(strokes.count == 15 && strokes.allSatisfy { abs($0.position.x-water.x-3) < 1e-8 || abs($0.position.x-water.x-49) < 1e-8 }, "A teleported swimmer leaves no trail across the gap")
    e.remoteSwimSurfaces([], eye: water, delta: 0)
    e.endTreading()
    require(e.shown.count == 15, "Detached wakes survive release of all swimmers")
    print("PASS actual original local pack", payload.count, "bytes; 82 systems, 161 emitters, 36 unchanged images; reopened without any server")
}
if let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() {
    let shader = try String(contentsOfFile: CommandLine.arguments[4], encoding: .utf8)
    let library = try device.makeLibrary(source: shader, options: nil)
    let renderer = NativeParticleRenderer(device: device, queue: queue, library: library, metadata: try real.textures.encodedMetadata())!
    for (index, pixels) in real.textures.pixels.enumerated() {
        require(renderer.install(sheet: index, data: pixels), "Local original image array uploaded")
    }
    require(renderer.ready, "All local original texture arrays resident")
    let effects = try NativeParticleEffects(data: real.runtimeDefinitions, textures: Set(renderer.document.sprites.keys), random: { 0.37 })
    effects.spawn(real.document.systems["prt_gunshell"] == nil ? "authored_effect" : "prt_gunshell",
                  at: SIMD3(0,0,2), velocity: .zero, options: .init(mult: .init(size:20)))
    effects.update(delta: 0.01)
    require(!effects.shown.isEmpty, "Original runtime emits draw input")
    let width = 192, height = 128
    let c = MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.bgra8Unorm, width:width, height:height, mipmapped:false)
    c.usage = [.renderTarget]; c.storageMode = .private
    let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.depth32Float, width:width, height:height, mipmapped:false)
    d.usage = .renderTarget; d.storageMode = .private
    let pass = MTLRenderPassDescriptor()
    pass.colorAttachments[0].texture = device.makeTexture(descriptor:c)!
    pass.colorAttachments[0].loadAction = .clear; pass.colorAttachments[0].storeAction = .store
    pass.colorAttachments[0].clearColor = MTLClearColorMake(0,0,0,0)
    pass.depthAttachment.texture = device.makeTexture(descriptor:d)!
    pass.depthAttachment.loadAction = .clear; pass.depthAttachment.clearDepth = 1
    @discardableResult
    func verifyDraw(_ label: String, using drawRenderer: NativeParticleRenderer = renderer,
                    particles: [NativeParticleEffects.Particle]? = nil, overhead: Bool = false) -> [UInt8] {
        let command = queue.makeCommandBuffer()!, encoder = command.makeRenderCommandEncoder(descriptor:pass)!
        let view = simd_float4x4(columns:(SIMD4(1,0,0,0), SIMD4(0,0,-1,0), SIMD4(0,1,0,0), SIMD4(0,0,0,1)))
        let scale: Float = 1/tan(Float.pi/6), near: Float = 0.1, far: Float = 100
        let projection = simd_float4x4(columns:(SIMD4(scale/1.5,0,0,0), SIMD4(0,scale,0,0), SIMD4(0,0,far/(near-far),-1), SIMD4(0,0,far*near/(near-far),0)))
        encoder.setCullMode(.none)
        drawRenderer.draw(particles ?? effects.particles, eye: overhead ? SIMD3(0,0,3.8) : SIMD3(0,-8,2),
                      view:overhead ? matrix_identity_float4x4 : view, projection:projection,
                      fogColor:.zero, fogNear:20, fogFar:80, fogAmount:0, encoder:encoder)
        encoder.endEncoding()
        let bytes = device.makeBuffer(length:width*height*4, options:.storageModeShared)!, blit = command.makeBlitCommandEncoder()!
        blit.copy(from:pass.colorAttachments[0].texture!, sourceSlice:0, sourceLevel:0, sourceOrigin:.init(), sourceSize:.init(width:width,height:height,depth:1),
                  to:bytes, destinationOffset:0, destinationBytesPerRow:width*4, destinationBytesPerImage:width*height*4)
        blit.endEncoding(); command.commit(); command.waitUntilCompleted()
        require(command.status == .completed && command.error == nil, "Native original particle GPU commands complete")
        let pixels = UnsafeBufferPointer(start:bytes.contents().assumingMemoryBound(to:UInt8.self), count:width*height*4)
        let lit = stride(from:0,to:pixels.count,by:4).filter { pixels[$0] > 0 || pixels[$0+1] > 0 || pixels[$0+2] > 0 }.count
        require(lit > 0, "Actual local texture layers reach visible Metal pixels")
        print("PASS normal native particle Metal pipeline", label, drawRenderer.document.sheets.count, "arrays", lit, "lit pixels")
        return Array(pixels)
    }
    verifyDraw("initial particle")
    if real.document.systems["water_splash_big"] != nil {
        effects.clear()
        effects.play("water_splash_big", at: SIMD3(0,0,2))
        for _ in 0..<6 { effects.update(delta: 1.0 / 60) }
        verifyDraw("dive splash")
        effects.clear()
        effects.swimSurface(at: SIMD3(0,0,2), heading: 0, treading: true, delta: 0.4)
        effects.update(delta: 0.4)
        verifyDraw("treading water", overhead: true)
        effects.swimSurface(at: SIMD3(0,0,2), heading: .pi/4, treading: false, delta: 1.0/60)
        effects.update(delta: 0.1)
        verifyDraw("swimming wake", overhead: true)
        func wakeExposure(legacyRate: Bool) -> Int {
            effects.clear()
            for frame in 1...90 {
                let point = SIMD3<Double>(0, Double(frame) / 120 - 0.375, 2)
                if legacyRate {
                    effects.spawn("prt_wake", at: point, velocity: .zero,
                                  options: .init(mult: .init(size: 0.4, life: 0.5, alpha: 0.2), angle: .pi, water: 2))
                } else {
                    effects.swimSurface(at: point, heading: 0, treading: false, delta: 1.0 / 60)
                }
                effects.update(delta: 1.0 / 60)
            }
            let pixels = verifyDraw(legacyRate ? "60 wakes/sec baseline" : "30 wakes/sec", overhead: true)
            return stride(from: 0, to: pixels.count, by: 4).reduce(0) { $0 + Int(pixels[$1]) }
        }
        let baseline = wakeExposure(legacyRate: true), revised = wakeExposure(legacyRate: false)
        require(revised > 0 && revised < baseline, "Original rate lowers the brightness of stacked strokes in Metal")
        print("PASS original wake rate Metal brightness", baseline, "->", revised)
    }

    // Deliberately put an opaque magenta sprite immediately before a masked
    // green sprite. Any leaked sample is visible even on a black backdrop.
    let maskSheet = NativeOriginalFXTextures.Sheet(width: 8, height: 8, colorSpace: "",
        layers: 3, file: "authored.rgba", magFilter: 1003, minFilter: 1003,
        generateMipmaps: false, anisotropy: 1)
    let metadata = NativeOriginalFXTextures.Metadata(sheets: [maskSheet],
        sprites: ["mask": .init(sheet: 0, layer: 2)])
    let masked = NativeParticleRenderer(device: device, queue: queue, library: library,
                                        metadata: try JSONEncoder().encode(metadata))!
    var layers = Data()
    for layer in 0..<3 {
        for y in 0..<8 {
            for x in 0..<8 {
                let center = (2..<6).contains(x) && (2..<6).contains(y)
                layers.append(contentsOf: layer == 2 ? [0, 255, 0, center ? 255 : 0] : [255, 0, 255, 255])
            }
        }
    }
    require(masked.install(sheet: 0, data: layers), "Masked array layer uploaded")
    var sprite = runtime.shown[0]
    sprite.emitter?.texture = "mask"
    sprite.color = SIMD3(repeating:1)
    sprite.shows = 1
    sprite.flat = false
    sprite.across = 0.5
    sprite.up = 0.5
    sprite.turned = 0.19
    for distance in [1.01, 3.141, 5.955, 8.17, 11.331, 29.03, 73.41] {
        sprite.position = SIMD3(0, distance - 8, 2)
        sprite.wide = distance * 0.65
        sprite.tall = distance * 0.65
        let pixels = verifyDraw("masked layer at depth " + String(distance), using: masked, particles: [sprite])
        let offsets = stride(from: 0, to: pixels.count, by: 4)
        require(offsets.allSatisfy { pixels[$0] == 0 && pixels[$0 + 2] == 0 }, "A neighboring opaque layer leaked into the mask")
        let greens = offsets.filter { pixels[$0 + 1] > 240 }.count
        require((1100...1550).contains(greens), "The original center and transparent border must both survive projection")
    }
} else {
    require(CommandLine.arguments[5] != "1", "Required Metal device unavailable")
    print("SKIP Metal: no GPU device; CPU pack checks alone do not accept rendering")
}
print("PASS original particle storage/runtime checks", checks, "; normal device installation remains a separate gate")
