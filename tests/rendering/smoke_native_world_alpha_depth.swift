// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import Metal
import simd

/// Authored surfaces exercise occlusion, not original resource redistribution.
@main enum WorldAlphaDepth {
    typealias DFF = NativeRenderWareDFF
    typealias Model = NativeRenderWareModel
    static func main() throws {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else {
            precondition(!CommandLine.arguments.contains("--require-gpu"), "Metal is required")
            print("SKIP Metal unavailable"); return
        }
        let shader = try String(contentsOfFile: CommandLine.arguments[1], encoding: .utf8)
        let library = try device.makeLibrary(source: shader, options: nil)
        let pipelines = try Model.Pipelines(device: device, library: library, color: .rgba8Unorm)
        let white = SIMD4<UInt8>(repeating: 255)
        let green = SIMD4<UInt8>(0, 255, 0, 255), red = SIMD4<UInt8>(255, 0, 0, 255)
        let blue = SIMD4<UInt8>(0, 0, 255, 64)
        struct Surface { let depth: Float; let color: SIMD4<UInt8>; var x: Float = 0 }
        func upload(_ surfaces: [Surface]) throws -> Model.Uploaded {
            var vertices: [SIMD3<Float>] = [], colors: [SIMD4<UInt8>] = [], triangles: [DFF.Triangle] = []
            for s in surfaces {
                let start = UInt16(vertices.count)
                vertices += [SIMD3(s.x-0.9,-0.9,s.depth), SIMD3(s.x+0.9,-0.9,s.depth), SIMD3(s.x-0.9,0.9,s.depth), SIMD3(s.x+0.9,0.9,s.depth)]
                colors += Array(repeating:s.color,count:4)
                triangles += [.init(a:start,b:start+1,c:start+2,material:0), .init(a:start+2,b:start+1,c:start+3,material:0)]
            }
            let material = DFF.Material(flags:0,color:white,textureName:nil,maskName:nil,textureFilterAndAddressing:nil,surface:nil)
            let geometry = DFF.Geometry(flags:8,vertexCount:vertices.count,textureCoordinates:[],prelitColors:colors,
                triangles:triangles,materials:[material],morphTargets:[.init(boundingSphere:SIMD4(0,0,0,8),positions:vertices,normals:[])],skin:nil)
            let frame = DFF.Frame(name:"authored",parent:-1,flags:0,localTransform:matrix_identity_float4x4,worldTransform:matrix_identity_float4x4,hierarchy:nil)
            let model = DFF(version:0,frames:[frame],geometries:[geometry],atomics:[.init(frame:0,geometry:0,flags:4,unused:0)])
            return try Model.Uploaded(plan:Model.prepare(dff:model,txd:nil),device:device)
        }
        struct Draw {
            let model: Model.Uploaded
            var coverage = true
            var clipDepth: Float = 1
            var fogColor = SIMD4<Float>(1,0,0,0.13)
            var fogSettings = SIMD4<Float>(100,200,0,0)
        }
        func render(_ draws: [Draw]) throws -> SIMD4<Int> {
            let size = 64
            let cd = MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.rgba8Unorm,width:size,height:size,mipmapped:false)
            cd.usage = .renderTarget; cd.storageMode = .private
            let dd = MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.depth32Float,width:size,height:size,mipmapped:false)
            dd.usage = .renderTarget; dd.storageMode = .private
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = device.makeTexture(descriptor:cd)!
            pass.colorAttachments[0].loadAction = .clear; pass.colorAttachments[0].storeAction = .store
            pass.colorAttachments[0].clearColor = MTLClearColorMake(0,0,0,0)
            pass.depthAttachment.texture = device.makeTexture(descriptor:dd)!
            pass.depthAttachment.loadAction = .clear; pass.depthAttachment.clearDepth = 1
            let command = queue.makeCommandBuffer()!, encoder = command.makeRenderCommandEncoder(descriptor:pass)!
            for draw in draws {
                var overrides = Model.DrawOverrides()
                #if !HISTORICAL_WORLD_DEPTH
                overrides.writesOpaqueDepth = draw.coverage
                #endif
                for index in draw.model.plan.draws.indices {
                    let identity = matrix_identity_float4x4
                    let projection = simd_float4x4(columns:(identity.columns.0*draw.clipDepth,identity.columns.1*draw.clipDepth,
                        identity.columns.2*draw.clipDepth,identity.columns.3*draw.clipDepth))
                    #if HISTORICAL_WORLD_FOG
                    struct Scene { var color: SIMD4<Float>; var settings: SIMD4<Float> }
                    var scene = Scene(color:draw.fogColor,settings:draw.fogSettings)
                    encoder.setFragmentBytes(&scene,length:MemoryLayout<Scene>.stride,index:4)
                    try draw.model.encode(drawIndex:index,encoder:encoder,pipelines:pipelines,viewProjection:projection,
                                          modelTransform:matrix_identity_float4x4,overrides:overrides)
                    #else
                    try draw.model.encode(drawIndex:index,encoder:encoder,pipelines:pipelines,viewProjection:projection,
                                          modelTransform:matrix_identity_float4x4,overrides:overrides,
                                          environment:.init(fogColor:draw.fogColor,fogSettings:draw.fogSettings))
                    #endif
                }
            }
            encoder.endEncoding()
            let pixels = device.makeBuffer(length:size*size*4,options:.storageModeShared)!, blit = command.makeBlitCommandEncoder()!
            blit.copy(from:pass.colorAttachments[0].texture!,sourceSlice:0,sourceLevel:0,sourceOrigin:.init(x:0,y:0,z:0),
                sourceSize:.init(width:size,height:size,depth:1),to:pixels,destinationOffset:0,destinationBytesPerRow:size*4,destinationBytesPerImage:size*size*4)
            blit.endEncoding(); command.commit(); command.waitUntilCompleted()
            precondition(command.status == .completed, "GPU draw failed")
            let p = pixels.contents().assumingMemoryBound(to:UInt8.self).advanced(by:(size*size/2+size/2)*4)
            return SIMD4(Int(p[0]),Int(p[1]),Int(p[2]),Int(p[3]))
        }
        var failures: [String] = []
        func check(_ name: String, _ actual: SIMD4<Int>, _ expected: SIMD4<Int>) {
            let passed = (0..<4).allSatisfy { abs(actual[$0]-expected[$0]) <= 1 }
            print(passed ? "PASS" : "FAIL", name, actual, "expected", expected)
            if !passed { failures.append(name) }
        }
        let fractionalOffscreen = Surface(depth:0.1,color:blue,x:4)
        let foreground = Surface(depth:0.25,color:green), background = Surface(depth:0.75,color:red)
        let nearFirst = try upload([foreground,background,fractionalOffscreen])
        let farFirst = try upload([background,foreground,fractionalOffscreen])
        precondition(nearFirst.plan.geometries[0].materials[0].usesBlending, "Mixed-alpha fixture must enter blending")
        check("mixed-part-near-first",try render([Draw(model:nearFirst)]),SIMD4(0,255,0,255))
        check("mixed-part-far-first",try render([Draw(model:farFirst)]),SIMD4(0,255,0,255))
        check("default-caller-retained",try render([Draw(model:nearFirst,coverage:false)]),SIMD4(255,0,0,255))
        let transparent = try upload([.init(depth:0.1,color:blue)])
        let solid = try upload([foreground])
        check("translucency-not-depth-writing",try render([Draw(model:transparent),Draw(model:solid)]),SIMD4(0,255,0,255))
        check("translucency-still-blends",try render([Draw(model:solid),Draw(model:transparent)]),SIMD4(0,191,64,255))
        let hole = try upload([.init(depth:0.1,color:SIMD4(255,0,0,0))])
        check("cutout-not-depth-writing",try render([Draw(model:hole),Draw(model:solid)]),SIMD4(0,255,0,255))
        for (depth, expected) in [(Float(50),SIMD4(0,255,0,255)),(100,SIMD4(0,255,0,255)),
                                  (150,SIMD4(128,128,0,255)),(200,SIMD4(255,0,0,255)),(250,SIMD4(255,0,0,255))] {
            check("world-fog-depth-\(depth)",try render([Draw(model:solid,clipDepth:depth,fogSettings:SIMD4(100,200,1,0))]),expected)
        }
        check("world-fog-partial",try render([Draw(model:solid,clipDepth:150,fogSettings:SIMD4(100,200,0.5,0))]),SIMD4(64,191,0,255))
        check("world-fog-disabled-after-enabled",try render([
            Draw(model:solid,clipDepth:250,fogSettings:SIMD4(100,200,1,0)), Draw(model:solid)]),SIMD4(0,255,0,255))
        check("world-fog-preserves-material-alpha",try render([Draw(model:solid),
            Draw(model:transparent,clipDepth:250,fogSettings:SIMD4(100,200,1,0))]),SIMD4(64,191,0,255))
        if !failures.isEmpty { exit(EXIT_FAILURE) }
        print("PASS static world occlusion, transparency, cutouts, weather fog and disabled-scene isolation")
    }
}
