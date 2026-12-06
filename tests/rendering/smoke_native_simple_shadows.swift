// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import Metal
import simd
import CoreGraphics
import ImageIO

typealias S = NativeSimpleShadows
#if ZGTA_SHADOW_COLLISION_QA
typealias COL = NativeRenderWareCollision
#endif
let args = CommandLine.arguments, output = URL(fileURLWithPath: CommandLine.arguments[1])
var checks = 0
func require(_ value: @autoclosure () -> Bool, _ why: String) {
    checks += 1
    if !value() {
        FileHandle.standardError.write(Data(("FAIL shadow acceptance: "+why+"\n").utf8))
        exit(1)
    }
}
func near(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Bool { simd_distance(a,b) < 0.0001 }
func area(_ vertices: [S.Vertex]) -> Float {
    stride(from: 0,to: vertices.count,by: 3).reduce(0) { total,i in
        total+abs(simd_cross(vertices[i+1].position-vertices[i].position,vertices[i+2].position-vertices[i].position).z)*0.5
    }
}
let box = S.Footprint(center: SIMD3(0,0,1),front: SIMD2(0,1),side: SIMD2(1,0),depth: 4,texture: "shad_ped",strength: 180)
let clipped = S.project(box,a: SIMD3(-10,-10,0),b: SIMD3(10,-10,0),c: SIMD3(0,20,0),lighting: 0xff,night: 0)
require(abs(area(clipped)-4) < 0.0001,"Full footprint clipped to one original receiver")
require(clipped.allSatisfy { (0...1).contains($0.uv.x) && (0...1).contains($0.uv.y) && abs($0.position.z-0.015) < 0.0001 },"UV and receiver bias remain bounded")
let slope = S.project(box,a: SIMD3(-10,-10,-3),b: SIMD3(10,-10,1),c: SIMD3(0,20,2),lighting: 0xab,night: 0.7)
require(!slope.isEmpty && slope.allSatisfy { abs(($0.position.z-0.015)-($0.position.x*0.2+$0.position.y*0.1)) < 0.0001 },"Projection follows actual sloped triangle")
require(S.project(box,a: SIMD3(-1,0,0),b: SIMD3(1,0,0),c: SIMD3(1,0,2),lighting: 255,night: 0).isEmpty,"Vertical wall rejected")
require(S.project(box,a: SIMD3(-1,-1,2),b: SIMD3(1,-1,2),c: SIMD3(0,1,2),lighting: 255,night: 0).isEmpty,"Ceiling above root does not receive shadow")
require(S.project(box,a: SIMD3(-1,-1,-4),b: SIMD3(1,-1,-4),c: SIMD3(0,1,-4),lighting: 255,night: 0).isEmpty,"Surface below projection depth rejected")
let reverse = S.project(box,a: SIMD3(-10,-10,0),b: SIMD3(0,20,0),c: SIMD3(10,-10,0),lighting: 255,night: 0)
require(abs(area(reverse)-area(clipped)) < 0.0001,"Receiver winding does not delete ground")
var invalid = box; invalid.front = invalid.side
require(S.project(invalid,a: .zero,b: SIMD3(1,0,0),c: SIMD3(0,1,0),lighting: 0,night: 0).isEmpty,"Singular footprint rejected")
require(S.project(box,a: SIMD3(.nan,0,0),b: SIMD3(1,0,0),c: SIMD3(0,1,0),lighting: 0,night: 0).isEmpty,"Nonfinite receiver rejected")
let ped = S.pedestrian(at: SIMD3(0,0,1),sun: SIMD3(0,-1,0),camera: .zero,strength: 180)!
require(ped.front == SIMD2(0,1) && ped.side == SIMD2(0.5,0) && ped.center == SIMD3(0,0.5,1),"Original sun-relative foot axes")
require(S.pedestrian(at: .zero,sun: SIMD3(0,0,1),camera: .zero,strength: 180)!.front.x.isFinite,"Zenith remains finite")
require(S.pedestrian(at: .zero,sun: SIMD3(0,-1,0),camera: SIMD3(15,0,0),strength: 180) == nil,"Original pedestrian cutoff")
require(abs(S.pedestrian(at: .zero,sun: SIMD3(0,-1,0),camera: SIMD3(11.25,0,0),strength: 180)!.strength-90) < 0.0001,"Pedestrian distance fade")
let car = S.vehicle(model: 411,minimum: SIMD3(-1,-2,-0.5),maximum: SIMD3(1,2,1),transform: matrix_identity_float4x4,camera: .zero,strength: 180)!
require(car.front == SIMD2(0,2) && car.side == SIMD2(1,0) && car.texture == "shad_car","Vehicle uses its original bounds and basis")
require(S.vehicle(model: 411,minimum: .zero,maximum: SIMD3(1,2,1),transform: matrix_identity_float4x4,camera: SIMD3(18,0,0),strength: 180) == nil,"Original road vehicle cutoff")
require(S.vehicle(model: 487,minimum: SIMD3(-1,-2,-0.5),maximum: SIMD3(1,2,1),transform: matrix_identity_float4x4,camera: .zero,strength: 180,own: true)!.depth == 50,"Player aircraft projection depth")

// Actual native owner poses, index invalidation and planar-box topology.
var collisionOwner = false
#if ZGTA_SHADOW_COLLISION_QA
let world = SwiftRapierWorld()!, owner = try NativeRenderWareCollisionWorld(world: world)
let surface = COL.Surface(material: 1,flags: nil,brightness: nil,lighting: 0xab)
func model(_ vertices: [SIMD3<Float>], boxes: [COL.Box] = []) -> COL.Model {
    .init(version: .col3,name: "authored",modelID: 0,bounds: .init(minimum: SIMD3(repeating: -10),maximum: SIMD3(repeating: 10),center: .zero,radius: 20),
        flags: 2,spheres: [],boxes: boxes,mesh: .init(vertices: vertices,faces: vertices.isEmpty ? [] : [.init(a: 0,b: 1,c: 2,surface: surface)]),faceGroups: [],shadowMesh: nil)
}
let originalVertices: [SIMD3<Float>] = [.zero,SIMD3(2,0,0),SIMD3(0,2,0)]
let turn = simd_quatf(angle: 0.4,axis: simd_normalize(SIMD3<Float>(1,2,3))), place = SIMD3<Float>(10,20,3)
let handle = try owner.insert(.init(id: 1,model: model(originalVertices),transform: .init(position: place,rotation: turn)))
require(world.step(),"Owner step")
let receivers = owner.shadowTriangles(minimum: SIMD3(8,18,0),maximum: SIMD3(15,25,8))
require(receivers.count == 1 && near(receivers[0].a,place) && near(receivers[0].b,place+turn.act(originalVertices[1])) && receivers[0].lighting == 0xab,"Actual post-step full quaternion receiver and packed lighting")
try owner.move(handle,to: .init(position: SIMD3(30,40,5),rotation: turn))
require(world.step(),"Moved owner step")
require(owner.shadowTriangles(minimum: SIMD3(8,18,0),maximum: SIMD3(15,25,8)).isEmpty,"Staged old receiver disappears only after actual movement")
require(owner.remove(handle),"Receiver removal")
let flat = COL.Box(minimum: SIMD3(-1,-1,0),maximum: SIMD3(1,1,0),surface: surface)
let next = try owner.insert(.init(id: 1,model: model([],boxes: [flat])))
require(world.step(),"Reused identity step")
require(owner.shadowTriangles(minimum: SIMD3(-2,-2,-1),maximum: SIMD3(2,2,1)).count == 2,"Planar boxes emit one surface, not overlapping duplicate shadows")
require(owner.shadowTriangles(minimum: SIMD3(repeating: -1000),maximum: SIMD3(repeating: 1000)).isEmpty,"Oversized receiver query rejected before grid walk")
require(owner.remove(next) && owner.shadowTriangles(minimum: SIMD3(-2,-2,-1),maximum: SIMD3(2,2,1)).isEmpty,"Removed receiver index retired")
collisionOwner = true
#endif

func table(_ columns: Int = 13) throws -> Data {
    var colors = [[[Float]]]()
    for weather in 0..<23 { colors.append((0..<8).map { hour in
        var row: [Float] = [100,120,140,130,140,150,1000,700,30,60,90,128]
        if columns == 13 { row.append(Float(weather+hour*20)) }
        return row
    }) }
    return try JSONSerialization.data(withJSONObject: ["hours":[0,5,6,7,12,19,20,22],"weatherNames":(0..<23).map(String.init),"colors":colors])
}
let environment = try NativeWorldEnvironment(data: table())
require(environment.sample(weatherFrom: 0,to: 10,blend: 0.5,hour: 9.5,altitude: 0).shadowStrength == 75,"Time and weather interpolate original shadow field")
let oldPrepared = try NativeWorldEnvironment(data: table(12))
require(oldPrepared.sample(weatherFrom: 0,to: 0,blend: 0,hour: 12,altitude: 0).shadowStrength == 0,"Old prepared tables remain readable without inventing shadow strength")
var originalWeatherEntries = 0
if args[4] != "-" {
    let bytes = try Data(contentsOf: URL(fileURLWithPath: args[4])), actual = try NativeWorldEnvironment(original: bytes)
    let hours: [Float] = [0,5,6,7,12,19,20,22]
    var weather = -1, hour = 0
    for line in String(data: bytes,encoding: .ascii)!.split(whereSeparator: \.isNewline) {
        let text = line.trimmingCharacters(in: .whitespaces)
        if text.hasPrefix("////") { weather += 1; hour = 0; continue }
        let values = text.prefix(while: { $0 != "/" }).split(whereSeparator: \.isWhitespace).compactMap { Float($0) }
        guard values.count == 49 || values.count == 51 else { continue }
        let expected = values[values.count == 49 ? 22 : 24]
        require(actual.sample(weatherFrom: weather,to: weather,blend: 0,hour: hours[hour],altitude: 0).shadowStrength == expected,"Original timecycle shadow column survives native installation")
        hour += 1; originalWeatherEntries += 1
    }
    require(originalWeatherEntries == 184,"Complete original weather corpus")
}

// Artwork remains owner-local. The default fixture is test input only.
var authoredPixels = Data()
for index in 0..<1024 {
    let x = Float(index%32)-15.5, y = Float(index/32)-15.5
    let opacity: Float = (1-(x*x+y*y)/240)*255
    authoredPixels.append(contentsOf: [0,0,0,UInt8(max(0,min(255,opacity)))])
}
var textures = ["shad_ped": NativeRenderWareTXD.Texture(name: "shad_ped",maskName: "",filterAddressing: 0,
    rasterFormat: 0,d3dFormat: 21,depth: 32,nativeFlags: 1,mipLevels: [.init(width: 32,height: 32,encodedByteCount: authoredPixels.count,rgba8: authoredPixels,containsTransparentPixels: true)])]
if args[3] != "-" {
    let directory = URL(fileURLWithPath: args[3])
    let packed = try NativeOriginalParticleResources.prepare(fxp: Data(contentsOf: directory.appendingPathComponent("effects.fxp")),
        particle: Data(contentsOf: directory.appendingPathComponent("particle.txd")),effects: Data(contentsOf: directory.appendingPathComponent("effectsPC.txd")))
    let cold = output.appendingPathComponent("owned-original-effects")
    try packed.write(to: cold,options: .atomic)
    textures = try NativeOriginalParticleResources.decode(Data(contentsOf: cold)).shadowTextures
    require(Set(textures.keys) == ["shad_ped","shad_car","shad_bike","shad_heli","shad_rcbaron"],"Existing original FXR1 retains every simple shadow texture without new conversion")
}

func png(_ bytes: Data, width: Int, height: Int, to url: URL) throws {
    let provider = CGDataProvider(data: bytes as CFData)!
    let image = CGImage(width: width,height: height,bitsPerComponent: 8,bitsPerPixel: 32,bytesPerRow: width*4,
        space: CGColorSpaceCreateDeviceRGB(),bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
        provider: provider,decode: nil,shouldInterpolate: false,intent: .defaultIntent)!
    let destination = CGImageDestinationCreateWithURL(url as CFURL,"public.png" as CFString,1,nil)!
    CGImageDestinationAddImage(destination,image,nil); require(CGImageDestinationFinalize(destination),"PNG export")
}
var gpu = false, darkPixels = 0
if let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() {
    let shader = try String(contentsOfFile: args[2],encoding: .utf8)+"""
    struct Probe {float4 p [[position]];};
    vertex Probe shadowProbeVertex(uint id [[vertex_id]], constant float4* points [[buffer(0)]]) { return {points[id]}; }
    fragment float4 shadowProbeFragment(constant float4& color [[buffer(0)]]) { return color; }
    """
    let library = try device.makeLibrary(source: shader,options: nil)
    let renderer = NativeSimpleShadowRenderer(device: device,library: library,sources: textures)!
    require(renderer.textureNames == Set(textures.keys),"Every original texture reaches Metal")
    let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm,width: 256,height: 256,mipmapped: false)
    descriptor.usage = [.renderTarget,.shaderRead]; descriptor.storageMode = .private
    let target = device.makeTexture(descriptor: descriptor)!
    let readback = device.makeBuffer(length: 256*256*4,options: .storageModeShared)!
    func readPixels(after command: MTLCommandBuffer) -> Data {
        let blit = command.makeBlitCommandEncoder()!
        blit.copy(from: target,sourceSlice: 0,sourceLevel: 0,sourceOrigin: .init(),sourceSize: .init(width: 256,height: 256,depth: 1),
            to: readback,destinationOffset: 0,destinationBytesPerRow: 256*4,destinationBytesPerImage: 256*256*4)
        blit.endEncoding(); command.commit(); command.waitUntilCompleted()
        require(command.status == .completed && command.error == nil,"GPU shadow readback")
        return Data(bytes: readback.contents(),count: 256*256*4)
    }
    let depthDescriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .depth32Float,width: 256,height: 256,mipmapped: false)
    depthDescriptor.usage = .renderTarget; depthDescriptor.storageMode = .private
    let depthTexture = device.makeTexture(descriptor: depthDescriptor)!
    let p = MTLRenderPipelineDescriptor(); p.vertexFunction = library.makeFunction(name: "shadowProbeVertex"); p.fragmentFunction = library.makeFunction(name: "shadowProbeFragment")
    p.colorAttachments[0].pixelFormat = .bgra8Unorm; p.depthAttachmentPixelFormat = .depth32Float
    let pipeline = try device.makeRenderPipelineState(descriptor: p)
    let d = MTLDepthStencilDescriptor(); d.isDepthWriteEnabled = true; d.depthCompareFunction = .lessEqual
    let depth = device.makeDepthStencilState(descriptor: d)!
    func solid(_ encoder: MTLRenderCommandEncoder, left: Float, right: Float, z: Float, color: SIMD4<Float>) {
        let vertices: [SIMD4<Float>] = [SIMD4(left,-1,z,1),SIMD4(right,-1,z,1),SIMD4(left,1,z,1),SIMD4(right,-1,z,1),SIMD4(right,1,z,1),SIMD4(left,1,z,1)]
        var tint = color
        encoder.setRenderPipelineState(pipeline); encoder.setDepthStencilState(depth)
        encoder.setVertexBytes(vertices,length: MemoryLayout<SIMD4<Float>>.stride*vertices.count,index: 0)
        encoder.setFragmentBytes(&tint,length: MemoryLayout<SIMD4<Float>>.stride,index: 0)
        encoder.drawPrimitives(type: .triangle,vertexStart: 0,vertexCount: vertices.count)
    }
    let pass = MTLRenderPassDescriptor()
    pass.colorAttachments[0].texture = target; pass.colorAttachments[0].loadAction = .clear; pass.colorAttachments[0].storeAction = .store
    pass.depthAttachment.texture = depthTexture; pass.depthAttachment.loadAction = .clear; pass.depthAttachment.storeAction = .store; pass.depthAttachment.clearDepth = 1
    let command = queue.makeCommandBuffer()!, encoder = command.makeRenderCommandEncoder(descriptor: pass)!
    solid(encoder,left: -1,right: 1,z: 0.8,color: SIMD4(0.8,0.8,0.8,1))
    solid(encoder,left: -1,right: -0.15,z: 0.2,color: SIMD4(0.8,0.8,0.8,1))
    var projection = matrix_identity_float4x4
    projection.columns.0.x = 0.6; projection.columns.1.y = 0.6; projection.columns.2.z = -0.01; projection.columns.3.z = 0.5
    renderer.encode(["shad_ped": clipped],matrix: projection,encoder: encoder)
    require(renderer.triangles == clipped.count/3,"Actual clipped triangles submitted")
    encoder.endEncoding()
    var pixels = readPixels(after: command)
    require(command.error == nil,"Original shadow GPU command")
    var unchangedOutside = true, failures: [[Int]] = []
    for y in 0..<256 { for x in 0..<256 {
        let offset = (y*256+x)*4
        if x < 107 || x < 50 || x > 205 || y < 50 || y > 205 {
            unchangedOutside = unchangedOutside && abs(Int(pixels[offset])-204) <= 1
            if abs(Int(pixels[offset])-204) > 1 && failures.count < 12 { failures.append([x,y,Int(pixels[offset])]) }
        }
        if x >= 110 && pixels[offset] < 190 { darkPixels += 1 }
    } }
    // Export BGRA as RGBA without changing the original artwork or its colors.
    var rgba = pixels
    for i in stride(from: 0,to: pixels.count,by: 4) { rgba[i] = pixels[i+2]; rgba[i+2] = pixels[i] }
    try png(rgba,width: 256,height: 256,to: output.appendingPathComponent("metal-shadow.png"))
    if !unchangedOutside { FileHandle.standardError.write(Data(("Unexpected outside pixels: "+String(describing: failures)+"\n").utf8)) }
    require(unchangedOutside,"Clipped and depth-occluded pixels stay unchanged")
    require(darkPixels > 200,"Original texture darkens the real Metal target")
    pass.colorAttachments[0].loadAction = .load; pass.depthAttachment.loadAction = .load
    let after = queue.makeCommandBuffer()!, second = after.makeRenderCommandEncoder(descriptor: pass)!
    solid(second,left: -1,right: 1,z: 0.6,color: SIMD4(1,0,0,1))
    second.endEncoding(); pixels = readPixels(after: after)
    require(pixels[(128*256+128)*4+2] == 255 && pixels[(128*256+128)*4] == 0,"Shadow pass never writes occluding depth")
    gpu = true
}
require(gpu || args[5] != "1","Metal required")
let report: [String:Any] = ["passed": true,"checks": checks,"gpu": gpu,"darkPixels": darkPixels,
    "collisionOwner": collisionOwner,"ownedResourcesUsed": args[3] != "-","originalWeatherEntries": originalWeatherEntries,"shadowTextures": textures.keys.sorted()]
try JSONSerialization.data(withJSONObject: report,options: [.prettyPrinted,.sortedKeys]).write(to: output.appendingPathComponent("report.json"))
print("PASS native simple shadows: \(checks) checks; Metal=\(gpu), original weather=\(originalWeatherEntries), dark pixels=\(darkPixels)")
