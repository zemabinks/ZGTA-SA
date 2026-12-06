// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import Metal
import simd

/// A bounded original-style real-time character mask, from the exact skin
/// buffers, pose and source model sphere used by the visible actor.
final class NativeAnimatedShadowRenderer {
    struct Input {
        let identity: ObjectIdentifier
        let skin: MTLBuffer
        let indices: MTLBuffer
        let indexCount: Int
        let palette: [simd_float4x4]
        let world: simd_float4x4
        let sourceFrame: simd_float4x4
        let sphere: SIMD4<Float>
        let root: SIMD3<Float>
        let sun: SIMD3<Float>
        let camera: SIMD3<Float>
        let strength: Float
    }
    struct Output {
        let footprint: NativeSimpleShadows.Footprint
        let texture: MTLTexture
    }
    private let queue: MTLCommandQueue
    private let maskPipeline: MTLRenderPipelineState
    private let filterPipeline: MTLRenderPipelineState
    private let sampler: MTLSamplerState
    private let mask: MTLTexture
    private let first: MTLTexture
    private let second: MTLTexture
    private var identity: ObjectIdentifier?
    private var intensity: Float = 0
    private(set) var submittedIndices = 0
    init?(device: MTLDevice, queue: MTLCommandQueue, library: MTLLibrary) {
        func pipeline(_ vertex: String, _ fragment: String) -> MTLRenderPipelineState? {
            let p = MTLRenderPipelineDescriptor()
            p.vertexFunction = library.makeFunction(name: vertex); p.fragmentFunction = library.makeFunction(name: fragment)
            p.colorAttachments[0].pixelFormat = .r8Unorm
            return try? device.makeRenderPipelineState(descriptor: p)
        }
        func texture(_ size: Int) -> MTLTexture? {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r8Unorm,width: size,height: size,mipmapped: false)
            d.usage = [.renderTarget,.shaderRead]; d.storageMode = .private
            return device.makeTexture(descriptor: d)
        }
        let s = MTLSamplerDescriptor(); s.minFilter = .linear; s.magFilter = .linear
        s.sAddressMode = .clampToEdge; s.tAddressMode = .clampToEdge
        guard let maskPipeline = pipeline("nativeCharacterShadowVertex","nativeCharacterShadowMask"),
              let filterPipeline = pipeline("nativeCharacterShadowQuad","nativeCharacterShadowFilter"),
              let sampler = device.makeSamplerState(descriptor: s),
              let mask = texture(128), let first = texture(64), let second = texture(64) else { return nil }
        self.queue = queue; self.maskPipeline = maskPipeline; self.filterPipeline = filterPipeline
        self.sampler = sampler; self.mask = mask; self.first = first; self.second = second
    }
    func reset() { identity = nil; intensity = 0; submittedIndices = 0 }
    func encode(_ input: Input, delta: Double) -> Output? {
        submittedIndices = 0
        guard input.indexCount > 0, input.indexCount%3 == 0, input.indexCount <= input.indices.length/4,
              input.skin.length >= 48, input.skin.length%48 == 0,
              input.skin.device.registryID == queue.device.registryID,
              input.indices.device.registryID == queue.device.registryID,
              (1...64).contains(input.palette.count), input.palette.allSatisfy(Self.finite),
              Self.finite(input.world), Self.finite(input.sourceFrame),
              (0..<4).allSatisfy({ input.sphere[$0].isFinite }), (0.001...100).contains(input.sphere.w),
              var footprint = NativeSimpleShadows.animatedPedestrian(at: input.root,sun: input.sun,camera: input.camera,strength: input.strength) else { return nil }
        let modelFrame = input.world*input.sourceFrame
        let center4 = modelFrame*SIMD4(input.sphere.x,input.sphere.y,input.sphere.z,1)
        let center = SIMD3(center4.x,center4.y,center4.z)
        let scale = (0..<3).map { simd_length(SIMD3(modelFrame[$0].x,modelFrame[$0].y,modelFrame[$0].z)) }.max()!
        let radius = input.sphere.w*scale
        guard radius.isFinite, (0.001...100).contains(radius) else { return nil }
        let side = simd_normalize(footprint.side), direction = simd_normalize(footprint.front)
        let look = -direction
        let projection = simd_float4x4(columns: (
            SIMD4(side.x/radius,0,look.x/(2*radius),0),
            SIMD4(side.y/radius,0,look.y/(2*radius),0),
            SIMD4(0,1/radius,0,0),
            SIMD4(-simd_dot(side,SIMD2(center.x,center.y))/radius,-center.z/radius,
                  0.5-simd_dot(look,SIMD2(center.x,center.y))/(2*radius),1)))
        guard Self.finite(projection), let command = queue.makeCommandBuffer() else { return nil }
        command.label = "Original animated character shadow"
        func encoder(_ texture: MTLTexture, clear: Bool) -> MTLRenderCommandEncoder? {
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = texture; pass.colorAttachments[0].loadAction = clear ? .clear : .dontCare
            pass.colorAttachments[0].storeAction = .store; pass.colorAttachments[0].clearColor = MTLClearColorMake(0,0,0,1)
            return command.makeRenderCommandEncoder(descriptor: pass)
        }
        guard let draw = encoder(mask,clear: true) else { return nil }
        draw.setRenderPipelineState(maskPipeline); draw.setCullMode(.none)
        draw.setVertexBuffer(input.skin,offset: 0,index: 0)
        input.palette.withUnsafeBytes { draw.setVertexBytes($0.baseAddress!,length: $0.count,index: 1) }
        var matrix = projection*input.world
        draw.setVertexBytes(&matrix,length: MemoryLayout<simd_float4x4>.stride,index: 2)
        draw.drawIndexedPrimitives(type: .triangle,indexCount: input.indexCount,indexType: .uint32,indexBuffer: input.indices,indexBufferOffset: 0)
        draw.endEncoding()
        func filter(_ source: MTLTexture, _ destination: MTLTexture, shift: SIMD2<Float> = .zero, gradient: Bool = false) -> Bool {
            guard let draw = encoder(destination,clear: false) else { return false }
            draw.setRenderPipelineState(filterPipeline); draw.setCullMode(.none)
            draw.setFragmentTexture(source,index: 0); draw.setFragmentSamplerState(sampler,index: 0)
            var parameters = SIMD4(shift.x,shift.y,gradient ? Float(1) : 0,Float(destination.height))
            draw.setFragmentBytes(&parameters,length: MemoryLayout<SIMD4<Float>>.stride,index: 0)
            draw.drawPrimitives(type: .triangle,vertexStart: 0,vertexCount: 6); draw.endEncoding()
            return true
        }
        guard filter(mask,first) else { return nil }
        for _ in 0..<4 {
            guard filter(first,second,shift: SIMD2(repeating: 0.5/64)),
                  filter(second,first,shift: SIMD2(repeating: -0.5/64)) else { return nil }
        }
        guard filter(first,second,gradient: true) else { return nil }
        if identity != input.identity { identity = input.identity; intensity = 0 }
        if delta.isFinite && delta > 0 { intensity = min(100,intensity+Float(min(0.25,delta))*90) }
        footprint.strength *= intensity/100
        command.commit()
        submittedIndices = input.indexCount
        return .init(footprint: footprint,texture: second)
    }
    private static func finite(_ matrix: simd_float4x4) -> Bool {
        (0..<4).allSatisfy { c in (0..<4).allSatisfy { matrix[c][$0].isFinite } }
    }
}
