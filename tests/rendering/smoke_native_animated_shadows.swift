// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import CryptoKit
import Metal
import simd
import CoreGraphics
import ImageIO

@main enum AnimatedShadowCheck {
    enum Failure: Error { case check(String) }
    static var checks = 0
    static func require(_ value: @autoclosure () -> Bool, _ why: String) throws {
        checks += 1
        if !value() { throw Failure.check(why) }
    }
    static func digest(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x",$0) }.joined() }
    static func main() throws {
        let args = CommandLine.arguments, game = URL(fileURLWithPath: args[1]), out = URL(fileURLWithPath: args[2])
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { throw Failure.check("Metal is required") }
        let shader = try String(contentsOfFile: args[3],encoding: .utf8)+String(contentsOfFile: args[4],encoding: .utf8)+"""
        struct ShadowGroundProbe { float4 position [[position]]; };
        vertex ShadowGroundProbe animatedGroundProbe(uint id [[vertex_id]],constant float4* points [[buffer(0)]]) { return {points[id]}; }
        fragment float4 animatedGroundColor(constant float4& color [[buffer(0)]]) { return color; }
        """
        let library = try device.makeLibrary(source: shader,options: nil)
        guard let mask = NativeAnimatedShadowRenderer(device: device,queue: queue,library: library),
              let ground = NativeSimpleShadowRenderer(device: device,library: library,sources: [:]) else { throw Failure.check("actual shadow pipelines") }
        let img = game.appendingPathComponent("models/gta3.img"), handle = try FileHandle(forReadingFrom: img)
        defer { try? handle.close() }
        let size = try handle.seekToEnd()
        let entries = try NativeVER2Archive.scan(byteCount: Int64(size)) { at,count in
            try handle.seek(toOffset: UInt64(at)); return try handle.read(upToCount: count) ?? Data()
        }
        func member(_ name: String) throws -> Data {
            let rows = entries.filter { $0.name.lowercased() == name }
            try require(rows.count == 1,"unambiguous original member "+name)
            let row = rows[0]; try handle.seek(toOffset: UInt64(row.offset))
            let header = try handle.read(upToCount: 12) ?? Data()
            try require(header.count == 12,"original RW header")
            let length = header.withUnsafeBytes { Int(UInt32(littleEndian: $0.loadUnaligned(fromByteOffset: 4,as: UInt32.self))) }
            try require(length > 0 && length < 32*1024*1024 && length+12 <= row.allocatedBytes,"bounded original member")
            return header + (try handle.read(upToCount: length) ?? Data())
        }
        let dffBytes = try member("male01.dff"), txdBytes = try member("male01.txd")
        let dff = try NativeRenderWareDFF.decode(dffBytes), txd = try NativeRenderWareTXD.decode(txdBytes)
        let plan = try NativeRenderWarePedModel.prepare(dff: dff,txd: txd)
        let uploaded = try NativeRenderWarePedModel.Uploaded(plan: plan,device: device), actor = uploaded.actor
        let ifp = try Data(contentsOf: game.appendingPathComponent("anim/ped.ifp"))
        let converted = try NativeIFPAnimation.convert(ifp)
        guard let clips = NativeSkeletalAnimationLibrary(data: converted.clp1) else { throw Failure.check("actual converted ANP3 clips") }
        func pose(_ clip: String, _ time: Double) -> NativeSkeletalActor.Pose {
            actor.originalPose(blends: [.init(clip: clip,time: time)],library: clips)
        }
        let idle = pose("ped/idle_stance",0), walk = pose("ped/walk_civi",0.39)
        var imageHashes = Set<String>(), images: [Data] = []
        func read(_ texture: MTLTexture) throws -> Data {
            let bytes = texture.width*texture.height
            let buffer = device.makeBuffer(length: bytes,options: .storageModeShared)!
            let command = queue.makeCommandBuffer()!, blit = command.makeBlitCommandEncoder()!
            blit.copy(from: texture,sourceSlice: 0,sourceLevel: 0,sourceOrigin: MTLOrigin(x: 0,y: 0,z: 0),
                      sourceSize: MTLSize(width: texture.width,height: texture.height,depth: 1),to: buffer,destinationOffset: 0,
                      destinationBytesPerRow: texture.width,destinationBytesPerImage: bytes)
            blit.endEncoding(); command.commit(); command.waitUntilCompleted()
            try require(command.status == .completed,"actual mask GPU completion: \(String(describing: command.error))")
            return Data(bytes: buffer.contents(),count: bytes)
        }
        func input(_ pose: NativeSkeletalActor.Pose, _ world: simd_float4x4 = matrix_identity_float4x4) throws -> NativeAnimatedShadowRenderer.Input {
            guard let frame = actor.sourceFrame(in: pose), let rootFrame = actor.transform(bone: 0,in: pose) else { throw Failure.check("exact posed outer frame") }
            let root = world*rootFrame.columns.3, place = SIMD3<Float>(root.x,root.y,root.z)
            return .init(identity: ObjectIdentifier(actor),skin: actor.skinVertices,indices: uploaded.resources.geometries[0].indices,
                indexCount: plan.model.geometries[0].indices.count,palette: pose.palette,world: world,sourceFrame: frame,
                sphere: uploaded.shadowSphere,root: place,sun: SIMD3(0,-1,0),camera: place,strength: 180)
        }
        for selected in [idle,walk] {
            mask.reset()
            guard let value = mask.encode(try input(selected),delta: 0.25) else { throw Failure.check("real posed mask encoded") }
            let pixels = try read(value.texture)
            try require(pixels.count == 4096 && pixels.filter { $0>0 }.count > 100,"original silhouette occupies mask")
            try require((pixels.max() ?? 0) <= 128 && (pixels.max() ?? 0) > 30,"original row-gradient range")
            try require(mask.submittedIndices == plan.model.geometries[0].indices.count,"exact original indexed skin geometry")
            try require(ground.installAnimated(value.texture),"actual filtered R8 mask admitted to normal ground pass")
            imageHashes.insert(digest(pixels)); images.append(pixels)
        }
        try require(imageHashes.count == 2,"original walk changes silhouette rather than a fixed blob")
        // Moving the entire actor and its source sphere must not move its image
        // inside the light camera; this catches double axis/floor corrections.
        var translated = matrix_identity_float4x4; translated.columns.3 = SIMD4(3,-2,5,1)
        let moved = mask.encode(try input(walk,translated),delta: 0.01)!
        let movedPixels = try read(moved.texture)
        let meanError = zip(images[1],movedPixels).reduce(0.0) { $0+abs(Double($1.0)-Double($1.1)) }/4096
        try require(meanError < 0.1,"world translation preserves actual silhouette: \(meanError)")
        var lift = matrix_identity_float4x4; lift.columns.3.z = 1
        try require(actor.sourceFrame(in: walk)!.columns.3 == lift.columns.3,"original figure lift retained exactly once")
        var strengths: [String:Float] = [:]
        for rate in [15,30,60,120] {
            mask.reset(); var last: NativeAnimatedShadowRenderer.Output?
            for _ in 0..<rate { last = mask.encode(try input(idle),delta: 1/Double(rate)) }
            _ = try read(last!.texture)
            strengths[String(rate)] = last!.footprint.strength
            try require(abs(last!.footprint.strength-162)<0.001,"one second original 30Hz fade across \(rate) fps")
        }
        mask.reset()
        let again = mask.encode(try input(idle),delta: 1/30)!
        try require(abs(again.footprint.strength-5.4)<0.001,"identity/reset restarts original fade")
        _ = try read(again.texture)
        // Consume this exact original silhouette through the ordinary projected
        // ground encoder: inverse-color multiplication must darken, preserve
        // alpha, respect existing depth, and leave the depth buffer untouched.
        mask.reset(); var cast: NativeAnimatedShadowRenderer.Output!
        for _ in 0..<5 { cast = mask.encode(try input(walk),delta: 0.25) }
        try require(ground.installAnimated(cast.texture),"original silhouette bound to actual ground renderer")
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm,width: 256,height: 256,mipmapped: false)
        desc.usage = [.renderTarget,.shaderRead]; desc.storageMode = .private
        let target = device.makeTexture(descriptor: desc)!
        desc.pixelFormat = .depth32Float
        let depth = device.makeTexture(descriptor: desc)!
        let pixels = device.makeBuffer(length: 256*256*4,options: .storageModeShared)!
        let pipeline = MTLRenderPipelineDescriptor(); pipeline.vertexFunction = library.makeFunction(name: "animatedGroundProbe")
        pipeline.fragmentFunction = library.makeFunction(name: "animatedGroundColor")
        pipeline.colorAttachments[0].pixelFormat = .bgra8Unorm; pipeline.depthAttachmentPixelFormat = .depth32Float
        let probe = try device.makeRenderPipelineState(descriptor: pipeline)
        let depthDesc = MTLDepthStencilDescriptor(); depthDesc.depthCompareFunction = .lessEqual; depthDesc.isDepthWriteEnabled = true
        let depthWrite = device.makeDepthStencilState(descriptor: depthDesc)!
        depthDesc.isDepthWriteEnabled = false
        let noDepthWrite = device.makeDepthStencilState(descriptor: depthDesc)!
        var projection = matrix_identity_float4x4
        projection.columns.0.x = 0.25; projection.columns.1.y = 0.25
        projection.columns.2.z = -0.1; projection.columns.3.z = 0.6
        let a = SIMD3<Float>(-4,-4,0), b = SIMD3<Float>(4,-4,0), c = SIMD3<Float>(4,4,0), d = SIMD3<Float>(-4,4,0)
        let vertices = NativeSimpleShadows.project(cast.footprint,a: a,b: b,c: c,lighting: 255,night: 0)
            + NativeSimpleShadows.project(cast.footprint,a: a,b: c,c: d,lighting: 255,night: 0)
        try require(!vertices.isEmpty,"original root projects onto physical plane")
        func render(_ occluded: Bool, behindProbe: Bool = false) throws -> Data {
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = target; pass.colorAttachments[0].loadAction = .clear; pass.colorAttachments[0].storeAction = .store
            pass.colorAttachments[0].clearColor = MTLClearColorMake(0.8,0.6,0.4,0.7)
            pass.depthAttachment.texture = depth; pass.depthAttachment.loadAction = .clear; pass.depthAttachment.storeAction = .store; pass.depthAttachment.clearDepth = 1
            let command = queue.makeCommandBuffer()!, encoder = command.makeRenderCommandEncoder(descriptor: pass)!
            func quad(_ z: Float, color: SIMD4<Float>, write: Bool) {
                let points = [SIMD4<Float>(-1,-1,z,1),SIMD4(1,-1,z,1),SIMD4(-1,1,z,1),SIMD4(1,1,z,1)]
                encoder.setRenderPipelineState(probe); encoder.setDepthStencilState(write ? depthWrite : noDepthWrite)
                points.withUnsafeBytes { encoder.setVertexBytes($0.baseAddress!,length: $0.count,index: 0) }
                var tint = color; encoder.setFragmentBytes(&tint,length: 16,index: 0)
                encoder.drawPrimitives(type: .triangleStrip,vertexStart: 0,vertexCount: 4)
            }
            if occluded { quad(0.2,color: SIMD4(0.8,0.6,0.4,0.7),write: true) }
            ground.encode([cast.footprint.texture:vertices],matrix: projection,encoder: encoder)
            if behindProbe { quad(0.8,color: SIMD4(0,1,0,1),write: false) }
            encoder.endEncoding()
            let blit = command.makeBlitCommandEncoder()!
            blit.copy(from: target,sourceSlice: 0,sourceLevel: 0,sourceOrigin: MTLOrigin(x: 0,y: 0,z: 0),
                sourceSize: MTLSize(width: 256,height: 256,depth: 1),to: pixels,destinationOffset: 0,destinationBytesPerRow: 1024,destinationBytesPerImage: 256*1024)
            blit.endEncoding(); command.commit(); command.waitUntilCompleted()
            try require(command.status == .completed,"original projected-mask GPU completion")
            return Data(bytes: pixels.contents(),count: pixels.length)
        }
        let normal = [UInt8](try render(false)), hidden = [UInt8](try render(true)), behind = [UInt8](try render(false,behindProbe: true))
        let darkPixels = stride(from: 0,to: normal.count,by: 4).filter { normal[$0+2]<195 }.count
        try require(darkPixels>100,"actual animated silhouette darkens the scene")
        try require(stride(from: 0,to: normal.count,by: 4).allSatisfy { abs(Int(normal[$0+3])-179)<=1 },"inverse shadow preserves destination alpha")
        try require(stride(from: 0,to: hidden.count,by: 4).allSatisfy { abs(Int(hidden[$0+2])-204)<=1 },"existing nearer geometry occludes the shadow")
        try require(stride(from: 0,to: behind.count,by: 4).allSatisfy { behind[$0]==0 && behind[$0+1]==255 && behind[$0+2]==0 },"shadow pass does not write depth")
        // Keep only small local grayscale proof images, never original artwork.
        for (index,data) in images.enumerated() {
            let provider = CGDataProvider(data: data as CFData)!
            let image = CGImage(width: 64,height: 64,bitsPerComponent: 8,bitsPerPixel: 8,bytesPerRow: 64,
                space: CGColorSpaceCreateDeviceGray(),bitmapInfo: CGBitmapInfo(rawValue: 0),provider: provider,
                decode: nil,shouldInterpolate: false,intent: .defaultIntent)!
            let destination = CGImageDestinationCreateWithURL(out.appendingPathComponent("pose-\(index).png") as CFURL,"public.png" as CFString,1,nil)!
            CGImageDestinationAddImage(destination,image,nil); try require(CGImageDestinationFinalize(destination),"write local mask proof")
        }
        let report: [String:Any] = ["status":"PASS","checks":checks,"metalDevice":device.name,"originalModel":"male01",
            "originalIndices":plan.model.geometries[0].indices.count,"originalTextures":txd.textures.count,
            "dffSHA256":digest(dffBytes),"txdSHA256":digest(txdBytes),"ifpSHA256":digest(ifp),
            "poseImageSHA256":imageHashes.sorted(),"translationMeanPixelError":meanError,"oneSecondFadeStrength":strengths]
        try JSONSerialization.data(withJSONObject: report,options: [.prettyPrinted,.sortedKeys]).write(to: out.appendingPathComponent("report.json"))
        print(String(data: try JSONSerialization.data(withJSONObject: report,options: [.sortedKeys]),encoding: .utf8)!)
    }
}
