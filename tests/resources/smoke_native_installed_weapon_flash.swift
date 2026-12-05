// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import Metal
import simd

private final class FlashCarrier {
    struct Section { var heldWeaponFlashes: [Int: Int] = [:] }
    struct Profile { let skill: Int }
    struct Definition { let twin: Bool }
    struct Catalogue {
        func definition(weapon: Int, skill: Int?) -> Definition? {
            weapon == 22 ? Definition(twin: skill == 2) : nil
        }
    }
    struct Input { let weapon = 22; let firingVehicle: String? }
    var installedOffline = true, installedPopulationSeconds = 10.0, wall = 1000.0
    var installedSection: Section? = Section(heldWeaponFlashes: [22: 1])
    var weaponFlashSource = "fixture", weaponModels = ["22": "pistol"]
    var footWeaponDefinitions = [22: Profile(skill: 2)]
    var actorMeshes: [String: Int] = [:], weaponFlashMeshes: [String: Int] = [:]
    var weaponFlashPipeline: Int?
    var localSkin = 7, pedModels = ["7": "actor"]
    var weaponMuzzleCatalog: Catalogue? = Catalogue()
    let weaponFlashes = NativeWeaponFlash()
    func riderMonotonicNow() -> Double { wall }
    func fixedCJSourceIdentity() -> String { "fixture" }
    // ACTUAL_CLOCK
    // ACTUAL_READY
    func fire(left: Bool = false, firingVehicle: String? = nil) {
        let input = Input(firingVehicle: firingVehicle)
        // ACTUAL_FIRE
    }
    func visible(left: Bool = false) -> Bool {
        weaponFlashes.visible(identity: "own", weapon: 22, left: left, at: weaponFlashTime)
    }
}

@main private enum Check {
    static func pixelCheck(_ plan: NativeRenderWareModel.Plan, device: MTLDevice, library: MTLLibrary) throws -> Int {
        let upload = try NativeRenderWareModel.Uploaded(plan: plan, device: device)
        var lo = SIMD3<Float>(repeating: .infinity), hi = SIMD3<Float>(repeating: -.infinity)
        for instance in plan.instances {
            for vertex in plan.geometries[instance.geometry].vertices {
                let point = instance.frameTransform * SIMD4(vertex.position, 1)
                let p = SIMD3(point.x, point.y, point.z)
                lo = simd_min(lo, p); hi = simd_max(hi, p)
            }
        }
        let span = hi - lo, center = (lo + hi) / 2
        let axes = [0, 1, 2].sorted { span[$0] > span[$1] }
        let scale = 1.5 / max(span[axes[0]], span[axes[1]])
        precondition(scale.isFinite && scale > 0)
        var projection = simd_float4x4(columns: (.zero, .zero, .zero, .zero))
        projection[axes[0]][0] = scale; projection[axes[1]][1] = scale
        projection[3] = SIMD4(-scale * center[axes[0]], -scale * center[axes[1]], 0.5, 1)
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: 32, height: 32, mipmapped: false)
        descriptor.storageMode = .shared; descriptor.usage = [.renderTarget, .shaderRead]
        let z = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .depth32Float, width: 32, height: 32, mipmapped: false)
        z.storageMode = .private; z.usage = .renderTarget
        guard let color = device.makeTexture(descriptor: descriptor), let depth = device.makeTexture(descriptor: z),
              let queue = device.makeCommandQueue() else { fatalError("Metal targets unavailable") }
        func draw(_ additive: Bool, clear: [UInt8]) throws -> [UInt8] {
            let pipelines = try NativeRenderWareModel.Pipelines(device: device, library: library, color: .rgba8Unorm, additive: additive)
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = color; pass.colorAttachments[0].loadAction = .clear; pass.colorAttachments[0].storeAction = .store
            pass.colorAttachments[0].clearColor = MTLClearColorMake(Double(clear[0])/255, Double(clear[1])/255, Double(clear[2])/255, 1)
            pass.depthAttachment.texture = depth; pass.depthAttachment.loadAction = .clear; pass.depthAttachment.storeAction = .dontCare; pass.depthAttachment.clearDepth = 1
            guard let command = queue.makeCommandBuffer(), let encoder = command.makeRenderCommandEncoder(descriptor: pass),
                  let readback = device.makeBuffer(length: 256 * 32, options: .storageModeShared) else { fatalError("Metal command unavailable") }
            encoder.setViewport(MTLViewport(originX: 0, originY: 0, width: 32, height: 32, znear: 0, zfar: 1))
            for index in plan.draws.indices {
                try upload.encode(drawIndex: index, encoder: encoder, pipelines: pipelines,
                    viewProjection: projection, modelTransform: matrix_identity_float4x4,
                    overrides: .init(blendOverride: true))
            }
            encoder.endEncoding()
            guard let blit = command.makeBlitCommandEncoder() else { fatalError("Metal readback unavailable") }
            blit.copy(from: color, sourceSlice: 0, sourceLevel: 0, sourceOrigin: .init(x: 0, y: 0, z: 0),
                sourceSize: .init(width: 32, height: 32, depth: 1), to: readback, destinationOffset: 0,
                destinationBytesPerRow: 256, destinationBytesPerImage: 256 * 32)
            blit.endEncoding(); command.commit(); command.waitUntilCompleted()
            precondition(command.status == .completed, "Metal submission failed")
            let bytes = readback.contents().assumingMemoryBound(to: UInt8.self)
            return (0..<32).flatMap { Array(UnsafeBufferPointer(start: bytes + $0 * 256, count: 128)) }
        }
        let clear: [UInt8] = [31, 47, 59]
        let black = try draw(true, clear: [0, 0, 0]), colored = try draw(true, clear: clear)
        let oldBlack = try draw(false, clear: [0, 0, 0]), oldColored = try draw(false, clear: clear)
        var lit = 0, oldMismatch = 0
        for pixel in 0..<(32 * 32) {
            if black[pixel * 4] > 0 || black[pixel * 4 + 1] > 0 || black[pixel * 4 + 2] > 0 { lit += 1 }
            for channel in 0..<3 {
                let i = pixel * 4 + channel
                precondition(abs(Int(colored[i]) - min(255, Int(black[i]) + Int(clear[channel]))) <= 2,
                             "Additive flash darkened or replaced the background")
                if abs(Int(oldColored[i]) - min(255, Int(oldBlack[i]) + Int(clear[channel]))) > 2 { oldMismatch += 1 }
            }
        }
        precondition(lit > 0 && oldMismatch > 0, "Flash did not draw, or historical alpha control failed to discriminate")
        return lit
    }
    static func main() throws {
        let args = CommandLine.arguments
        let bytes = try Data(contentsOf: URL(fileURLWithPath: args[1]))
        let textures = try NativeRenderWareTXD.decode(Data(contentsOf: URL(fileURLWithPath: args[2])))
        let (model, body) = try NativeISOModelInstallation.prepareStatic(bytes, textures: textures, excludeFlashFrames: true)
        guard let flash = try NativeISOModelInstallation.prepareWeaponFlash(model, textures: textures) else { fatalError("Authored descendant flash missing") }
        precondition(body.isComplete && flash.isComplete && body.instances.count == 1 && flash.instances.count == 1)
        precondition(flash.instances[0].frameName == "child" && abs(flash.instances[0].frameTransform.columns.3.x - 5) < 1e-6)
        let plain = NativeRenderWareDFF(version: model.version, frames: model.frames, geometries: model.geometries,
            atomics: model.atomics.filter { $0.frame == 0 })
        let absent = try NativeISOModelInstallation.prepareWeaponFlash(plain, textures: textures)
        precondition(absent == nil)
        let bad = NativeRenderWareDFF(version: model.version, frames: model.frames, geometries: model.geometries,
            atomics: [.init(frame: model.frames.count, geometry: 0, flags: 5, unused: 0)])
        do { _ = try NativeISOModelInstallation.prepareWeaponFlash(bad, textures: textures); fatalError("Invalid frame accepted") } catch {}
        let empty = NativeRenderWareTXD.TextureDictionary(version: textures.version, deviceID: textures.deviceID, textures: [], decodedByteCount: 0)
        do { _ = try NativeISOModelInstallation.prepareWeaponFlash(model, textures: empty); fatalError("Missing texture accepted") } catch {}
        for hz in [15, 30, 60, 120] {
            let owner = FlashCarrier(); owner.fire()
            precondition(owner.visible() && !owner.visible(left: true), "Installed flash readiness depended on network meshes")
            owner.wall += 1000; precondition(owner.visible(), "Paused offline flash expired on wall time")
            for _ in 0..<hz { owner.installedPopulationSeconds += 1.0 / Double(hz) }
            precondition(!owner.visible(), "Offline flash did not expire after admitted gameplay resumed")
            owner.fire(left: true); precondition(owner.visible(left: true) && !owner.visible())
            owner.weaponFlashes.clear(); owner.installedPopulationSeconds = 0
            precondition(!owner.visible(left: true), "Prior-world flash survived clock reset")
            owner.footWeaponDefinitions[22] = .init(skill: 1)
            owner.fire(left: true)
            precondition(owner.visible() && !owner.visible(left: true), "A single-pistol profile emitted a left-hand flash")
        }
        let driver = FlashCarrier()
        driver.fire(firingVehicle: "car")
        precondition(driver.visible() && !driver.visible(left: true), "A driver emitted a second flash for the unheld pistol")
        let online = FlashCarrier(); online.installedOffline = false; online.installedSection = nil
        precondition(!online.weaponFlashReady(22))
        online.actorMeshes["pistol"] = 1; online.weaponFlashMeshes["pistol"] = 1; online.weaponFlashPipeline = 1
        online.fire(); precondition(online.visible()); online.wall += 0.06; precondition(!online.visible())
        var gpuPixels = 0
        if let device = MTLCreateSystemDefaultDevice() {
            let library = try device.makeLibrary(source: String(contentsOfFile: args[3], encoding: .utf8), options: nil)
            gpuPixels = try pixelCheck(flash, device: device, library: library)
        } else { precondition(args[4] != "1", "Metal required but unavailable") }
        print("PASS authored flash ancestry/texture bounds, actual installed/network readiness and paused clock ownership at 15/30/60/120 Hz; additive Metal lit pixels=\(gpuPixels)")
    }
}
