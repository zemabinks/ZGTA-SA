// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import CoreGraphics
import ImageIO
import MetalKit

@main private enum TextureCheck {
    static func main() throws {
        let input = URL(fileURLWithPath: CommandLine.arguments[1])
        let directory = URL(fileURLWithPath: CommandLine.arguments[2])
        let root = directory.appendingPathComponent("resources")
        let store = NativeResourceStore(root: root)
        let mode = store.runtimeBinding
        let isoBytes = try Data(contentsOf: input)
        var phases: [String] = []
        let png = try NativeISOTextureImport.install(from: input, store: store, cancellation: .init()) { phases.append($0) }
        precondition(phases.count == 4)
        precondition((try? Data(contentsOf: input)) == isoBytes)
        precondition(store.runtimeBinding == mode && !store.snapshot.hasPlayableInstallation)
        precondition((try? NativeResourceStore(root: root).readTexturePreview()) == png)
        let source = CGImageSourceCreateWithData(png as CFData, nil)!
        let image = CGImageSourceCreateImageAtIndex(source, 0, nil)!
        precondition(image.width == 2 && image.height == 2)
        let context = CGContext(data: nil, width: 2, height: 2, bitsPerComponent: 8, bytesPerRow: 8,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.draw(image, in: CGRect(x: 0, y: 0, width: 2, height: 2))
        let pointer = context.data!.assumingMemoryBound(to: UInt8.self)
        let colors = Set((0..<4).map { index -> UInt32 in
            let i = index * 4
            return UInt32(pointer[i]) << 16 | UInt32(pointer[i + 1]) << 8 | UInt32(pointer[i + 2])
        })
        precondition(colors == [0xff0000, 0x00ff00, 0x0000ff, 0xffffff], "Saved PNG pixels differ")
        let scene = directory.appendingPathComponent("scene.iso")
        let sceneBytes = try Data(contentsOf: scene)
        let mesh = try NativeISOMeshImport.prepare(from: scene, stagingRoot: root.appendingPathComponent("staging"),
                                                   cancellation: .init())
        precondition(mesh.vertices.count == 4 && mesh.indices == [0, 1, 2, 0, 2, 3])
        precondition((try? Data(contentsOf: scene)) == sceneBytes)
        try mesh.validate()
        for invalidSource in ["mtllib external.mtl", "v nan 0 0", "f 1/1 2/2 3/3"] {
            precondition((try? NativeOBJMesh.decode(Data(invalidSource.utf8))) == nil)
        }
        let sceneTexture = try NativeISOTextureImport.install(from: scene, store: store, cancellation: .init())
        precondition(sceneTexture == png && store.runtimeBinding == mode)
        if CommandLine.arguments.contains("--metal") {
            try checkMetal(mesh: mesh, store: NativeResourceStore(root: root), expected: colors)
        }
        for name in ["malformed.iso", "missing.iso"] {
            let rejected = try? NativeISOTextureImport.install(from: directory.appendingPathComponent(name), store: store, cancellation: .init())
            precondition(rejected == nil && (try? store.readTexturePreview()) == png)
        }
        for cancelledPhase in ["Converting", "Saving"] {
            let cancelled = NativeISOExtraction.Cancellation()
            let replacement = directory.appendingPathComponent("replacement.iso")
            let rejected = try? NativeISOTextureImport.install(from: replacement, store: store, cancellation: cancelled) { phase in
                if phase.hasPrefix(cancelledPhase) { cancelled.cancel() }
            }
            precondition(rejected == nil && cancelled.isCancelled && (try? store.readTexturePreview()) == png)
        }
        let stages = try FileManager.default.contentsOfDirectory(atPath: root.appendingPathComponent("staging").path)
        precondition(stages.isEmpty)
        let receipt = root.appendingPathComponent("texture-preview-v1")
        var corrupt = try Data(contentsOf: receipt)
        corrupt[corrupt.count - 1] ^= 1
        try corrupt.write(to: receipt, options: .atomic)
        do {
            _ = try store.readTexturePreview()
            preconditionFailure("Corrupted preview accepted")
        } catch NativeResourceStore.Failure.checksum {
            print("PASS ISO extraction, native pixel conversion, verified reopen, cancellation and preservation")
        }
    }

    private static func checkMetal(mesh: NativeOBJMesh, store: NativeResourceStore, expected: Set<UInt32>) throws {
        let device = MTLCreateSystemDefaultDevice()!
        let source = try MTKTextureLoader(device: device).newTexture(
            data: store.readTexturePreview()!, options: [.SRGB: false])
        let library = try device.makeLibrary(source: """
            #include <metal_stdlib>
            using namespace metal;
            struct Vertex { float4 position [[position]]; float2 uv; };
            vertex Vertex position(const device float *vertices [[buffer(0)]], uint id [[vertex_id]]) {
                const device float *p = vertices + id * 5;
                return {float4(p[0], p[1], p[2], 1), float2(p[3], 1 - p[4])};
            }
            fragment float4 color(Vertex input [[stage_in]], texture2d<float> image [[texture(0)]]) {
                constexpr sampler nearestSampler(coord::normalized, filter::nearest);
                return image.sample(nearestSampler, input.uv);
            }
            """, options: nil)
        let pipeline = MTLRenderPipelineDescriptor()
        pipeline.vertexFunction = library.makeFunction(name: "position")
        pipeline.fragmentFunction = library.makeFunction(name: "color")
        pipeline.colorAttachments[0].pixelFormat = .rgba8Unorm
        let state = try device.makeRenderPipelineState(descriptor: pipeline)
        let output = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: 2, height: 2, mipmapped: false)
        output.usage = .renderTarget
        output.storageMode = .private
        let frame = device.makeTexture(descriptor: output)!
        let rowBytes = 256
        let readback = device.makeBuffer(length: 2 * rowBytes, options: .storageModeShared)!
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = frame
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        let commands = device.makeCommandQueue()!.makeCommandBuffer()!
        let draw = commands.makeRenderCommandEncoder(descriptor: pass)!
        draw.setRenderPipelineState(state)
        let vertices = mesh.indices.flatMap { index -> [Float] in
            let point = mesh.vertices[Int(index)]
            return [point.x, point.y, point.z, point.u, point.v]
        }
        vertices.withUnsafeBytes { bytes in
            draw.setVertexBytes(bytes.baseAddress!, length: bytes.count, index: 0)
        }
        draw.setFragmentTexture(source, index: 0)
        draw.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: mesh.indices.count)
        draw.endEncoding()
        let copy = commands.makeBlitCommandEncoder()!
        copy.copy(from: frame, sourceSlice: 0, sourceLevel: 0, sourceOrigin: .init(),
                  sourceSize: .init(width: 2, height: 2, depth: 1), to: readback,
                  destinationOffset: 0, destinationBytesPerRow: rowBytes, destinationBytesPerImage: 2 * rowBytes)
        copy.endEncoding()
        commands.commit()
        commands.waitUntilCompleted()
        precondition(commands.status == .completed, "Metal failed to render the stored texture")
        let bytes = readback.contents().assumingMemoryBound(to: UInt8.self)
        let colors = Set((0..<4).map { index -> UInt32 in
            let offset = (index / 2) * rowBytes + (index % 2) * 4
            return UInt32(bytes[offset]) << 16 | UInt32(bytes[offset + 1]) << 8 | UInt32(bytes[offset + 2])
        })
        precondition(colors == expected, "Rendered Metal pixels differ from the verified local texture")
        print("PASS Metal frame rendered from ISO geometry and the reopened texture receipt")
    }
}
