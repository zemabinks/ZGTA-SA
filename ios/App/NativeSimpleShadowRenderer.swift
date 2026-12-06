// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import Metal
import simd

/// A separate depth-tested pass using owner-installed particle.txd artwork.
/// It neither changes the world depth nor lets shadows cover nearer objects.
final class NativeSimpleShadowRenderer {
    private let device: MTLDevice
    private let pipeline: MTLRenderPipelineState
    private let inversePipeline: MTLRenderPipelineState
    private let depth: MTLDepthStencilState
    private let sampler: MTLSamplerState
    private var textures: [String: MTLTexture] = [:]
    private(set) var triangles = 0
    var textureNames: Set<String> { Set(textures.keys) }
    init?(device: MTLDevice, library: MTLLibrary, sources: [String: NativeRenderWareTXD.Texture]) {
        guard let vertex = library.makeFunction(name: "nativeSimpleShadowVertex"),
              let fragment = library.makeFunction(name: "nativeSimpleShadowFragment") else { return nil }
        let p = MTLRenderPipelineDescriptor()
        p.vertexFunction = vertex; p.fragmentFunction = fragment
        p.colorAttachments[0].pixelFormat = .bgra8Unorm; p.depthAttachmentPixelFormat = .depth32Float
        let color = p.colorAttachments[0]!
        color.isBlendingEnabled = true
        color.sourceRGBBlendFactor = .sourceAlpha; color.destinationRGBBlendFactor = .oneMinusSourceAlpha
        color.sourceAlphaBlendFactor = .one; color.destinationAlphaBlendFactor = .oneMinusSourceAlpha
        let d = MTLDepthStencilDescriptor(); d.depthCompareFunction = .lessEqual; d.isDepthWriteEnabled = false
        let s = MTLSamplerDescriptor(); s.sAddressMode = .clampToEdge; s.tAddressMode = .clampToEdge
        s.minFilter = .linear; s.magFilter = .linear; s.mipFilter = .notMipmapped
        guard let pipeline = try? device.makeRenderPipelineState(descriptor: p) else { return nil }
        p.fragmentFunction = library.makeFunction(name: "nativeAnimatedGroundShadowFragment")
        color.sourceRGBBlendFactor = .zero; color.destinationRGBBlendFactor = .oneMinusSourceColor
        color.sourceAlphaBlendFactor = .zero; color.destinationAlphaBlendFactor = .one
        guard let inversePipeline = try? device.makeRenderPipelineState(descriptor: p),
              let depth = device.makeDepthStencilState(descriptor: d), let sampler = device.makeSamplerState(descriptor: s) else { return nil }
        self.device = device; self.pipeline = pipeline; self.inversePipeline = inversePipeline; self.depth = depth; self.sampler = sampler
        for (name, source) in sources {
            guard ["shad_ped","shad_car","shad_bike","shad_heli","shad_rcbaron"].contains(name),
                  let mip = source.mipLevels.first, (1...512).contains(mip.width), (1...512).contains(mip.height),
                  let bytes = mip.rgba8, bytes.count == mip.width*mip.height*4 else { continue }
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm,
                width: mip.width, height: mip.height, mipmapped: false)
            descriptor.storageMode = .shared; descriptor.usage = .shaderRead
            guard let texture = device.makeTexture(descriptor: descriptor) else { continue }
            bytes.withUnsafeBytes { p in
                texture.replace(region: MTLRegionMake2D(0,0,mip.width,mip.height),mipmapLevel: 0,
                    withBytes: p.baseAddress!,bytesPerRow: mip.width*4)
            }
            textures[name] = texture
        }
    }
    func installAnimated(_ texture: MTLTexture) -> Bool {
        guard texture.width == 64, texture.height == 64, texture.textureType == .type2D,
              texture.pixelFormat == .r8Unorm, texture.device.registryID == device.registryID,
              texture.usage.contains(.shaderRead) else { return false }
        textures["native_rt_ped_own"] = texture
        return true
    }
    func encode(_ batches: [String:[NativeSimpleShadows.Vertex]], matrix: simd_float4x4, encoder: MTLRenderCommandEncoder) {
        triangles = 0
        encoder.setRenderPipelineState(pipeline); encoder.setDepthStencilState(depth)
        encoder.setCullMode(.none); encoder.setDepthBias(0,slopeScale: 0,clamp: 0)
        var transform = matrix
        encoder.setVertexBytes(&transform,length: MemoryLayout<simd_float4x4>.stride,index: 1)
        encoder.setFragmentSamplerState(sampler,index: 0)
        var remaining = 49_152
        for name in batches.keys.sorted() {
            guard let texture = textures[name], let vertices = batches[name], !vertices.isEmpty,
                  vertices.count%3 == 0, vertices.count <= remaining,
                  let buffer = device.makeBuffer(bytes: vertices,length: vertices.count*MemoryLayout<NativeSimpleShadows.Vertex>.stride,options: .storageModeShared) else { continue }
            encoder.setVertexBuffer(buffer,offset: 0,index: 0); encoder.setFragmentTexture(texture,index: 0)
            encoder.setRenderPipelineState(name == "native_rt_ped_own" ? inversePipeline : pipeline)
            encoder.drawPrimitives(type: .triangle,vertexStart: 0,vertexCount: vertices.count)
            triangles += vertices.count/3; remaining -= vertices.count
        }
    }
}
