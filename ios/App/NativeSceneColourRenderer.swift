// SPDX-License-Identifier: AGPL-3.0-only
import Metal

/// Keeps the unfiltered scene intact for both additive passes. All work stays
/// on the render queue; the UIKit/SwiftUI HUD is composed after this stage.
final class NativeSceneColourRenderer {
    private let device: MTLDevice
    private let copy: MTLRenderPipelineState
    private let additive: MTLRenderPipelineState
    private var scene: MTLTexture?

    init?(device: MTLDevice, library: MTLLibrary, format: MTLPixelFormat) {
        self.device=device
        let descriptor=MTLRenderPipelineDescriptor()
        descriptor.vertexFunction=library.makeFunction(name:"nativeSceneColourVertex")
        descriptor.fragmentFunction=library.makeFunction(name:"nativeSceneColourFragment")
        descriptor.colorAttachments[0].pixelFormat=format
        guard descriptor.vertexFunction != nil,descriptor.fragmentFunction != nil,
              let copy=try? device.makeRenderPipelineState(descriptor:descriptor) else{return nil}
        self.copy=copy
        descriptor.colorAttachments[0].isBlendingEnabled=true
        descriptor.colorAttachments[0].sourceRGBBlendFactor = .sourceAlpha
        descriptor.colorAttachments[0].destinationRGBBlendFactor = .one
        descriptor.colorAttachments[0].sourceAlphaBlendFactor = .zero
        descriptor.colorAttachments[0].destinationAlphaBlendFactor = .one
        guard let additive=try? device.makeRenderPipelineState(descriptor:descriptor) else{return nil}
        self.additive=additive
    }

    func target(for output: MTLTexture) -> MTLTexture? {
        guard output.width>0,output.height>0,output.sampleCount==1 else{return nil}
        if let scene,scene.width==output.width,scene.height==output.height,
           scene.pixelFormat==output.pixelFormat {return scene}
        let descriptor=MTLTextureDescriptor.texture2DDescriptor(pixelFormat:output.pixelFormat,
            width:output.width,height:output.height,mipmapped:false)
        descriptor.storageMode = .private
        descriptor.usage=[.renderTarget,.shaderRead]
        scene=device.makeTexture(descriptor:descriptor)
        scene?.label="Original scene colour source"
        return scene
    }

    @discardableResult
    func encode(command: MTLCommandBuffer, source: MTLTexture, output: MTLTexture,
                first: SIMD4<Float>, second: SIMD4<Float>) -> Bool {
        guard source !== output else{return false}
        let pass=MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture=output
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        guard let encoder=command.makeRenderCommandEncoder(descriptor:pass) else{return false}
        encoder.label="Original scene colour passes"
        encoder.setViewport(MTLViewport(originX:0,originY:0,width:Double(output.width),height:Double(output.height),znear:0,zfar:1))
        encoder.setCullMode(.none)
        encoder.setFragmentTexture(source,index:0)
        encoder.setRenderPipelineState(copy)
        var tint=SIMD4<Float>(repeating:1)
        encoder.setFragmentBytes(&tint,length:MemoryLayout<SIMD4<Float>>.stride,index:0)
        encoder.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:3)
        encoder.setRenderPipelineState(additive)
        for colour in [first,second] {
            tint=colour
            encoder.setFragmentBytes(&tint,length:MemoryLayout<SIMD4<Float>>.stride,index:0)
            encoder.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:3)
        }
        encoder.endEncoding()
        return true
    }
}
