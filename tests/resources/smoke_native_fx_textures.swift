// SPDX-License-Identifier: AGPL-3.0-only
// Uses the shared authored FXP fixture and its assertion helper.
func image(_ name: String, _ bytes: Data, width: Int = 2, extraMip: Bool = false) -> NativeRenderWareTXD.Texture {
    var levels: [NativeRenderWareTXD.MipLevel] = [
        .init(width:width,height:2,encodedByteCount:bytes.count,rgba8:bytes,containsTransparentPixels:false)
    ]
    if extraMip { levels.append(.init(width:1,height:1,encodedByteCount:4,rgba8:Data([0,0,0,255]),containsTransparentPixels:false)) }
    return .init(name:name,maskName:"",filterAddressing:0x1102,rasterFormat:0x500,d3dFormat:21,
                 depth:32,nativeFlags:1,mipLevels:levels)
}
func dictionary(_ textures: [NativeRenderWareTXD.Texture]) -> NativeRenderWareTXD.TextureDictionary {
    .init(version:0,deviceID:2,textures:textures,decodedByteCount:textures.reduce(0,{$0+$1.mipLevels.reduce(0,{$0+($1.rgba8?.count ?? 0)})}))
}
let pixels = Data([1,2,3,255,5,7,11,255,13,17,19,255,23,29,31,255])
let effects = dictionary([image("authored_sprite",pixels)])
let particle = dictionary([image("authored_sprite",Data(repeating:0,count:16))])
let plan = try NativeOriginalFXTextures.prepare(document:decoded,particle:particle,effects:effects)
require(plan.pixels == [pixels],"Effect-specific source priority and exact original pixel bytes")
require(plan.metadata.sheets.count == 1 && plan.metadata.sheets[0].width == 2 && plan.metadata.sheets[0].height == 2,
        "Original dimensions remain unchanged")
require(plan.metadata.sprites["authored_sprite"]?.sheet == 0 && plan.metadata.sprites["authored_sprite"]?.layer == 0,
        "Every named original image owns its correct array layer")
let metadata = try JSONDecoder().decode(NativeOriginalFXTextures.Metadata.self,from:plan.encodedMetadata())
require(metadata.sheets[0].layers == 1 && metadata.sprites.count == 1,"Native array metadata roundtrip")
for bad in [dictionary([]),dictionary([image("authored_sprite",Data([1,2,3]))]),
            dictionary([image("authored_sprite",pixels,width:4097)]),
            dictionary([image("authored_sprite",pixels,extraMip:true)])] {
    do { _ = try NativeOriginalFXTextures.prepare(document:decoded,particle:nil,effects:bad);preconditionFailure("Invalid or unsupported original texture silently admitted") }
    catch is NativeOriginalFXTextures.Failure { checks += 1 }
}
var invalidSampling = NativeOriginalFXTextures.Sampling(); invalidSampling.anisotropy = 0
do { _ = try NativeOriginalFXTextures.prepare(document:decoded,particle:nil,effects:effects,sampling:invalidSampling);preconditionFailure("Invalid sampling admitted") }
catch is NativeOriginalFXTextures.Failure { checks += 1 }

if CommandLine.arguments.count > 1 {
    let root = URL(fileURLWithPath:CommandLine.arguments[1])
    let owner = try NativeFXP.decode(Data(contentsOf:root.appendingPathComponent("effects.fxp")))
    let a = try NativeRenderWareTXD.decode(Data(contentsOf:root.appendingPathComponent("particle.txd")))
    let b = try NativeRenderWareTXD.decode(Data(contentsOf:root.appendingPathComponent("effectsPC.txd")))
    let prepared = try NativeOriginalFXTextures.prepare(document:owner,particle:a,effects:b)
    var source: [String:NativeRenderWareTXD.Texture] = [:]
    for texture in a.textures+b.textures { source[texture.lookupName] = texture }
    for (name,sprite) in prepared.metadata.sprites {
        let sheet = prepared.metadata.sheets[sprite.sheet], size = sheet.width*sheet.height*4
        let start = sprite.layer*size
        require(prepared.pixels[sprite.sheet].subdata(in:start..<start+size) == source[name]!.mipLevels[0].rgba8,
                "Actual original layer pixels preserved")
    }
    print("PASS actual original FX texture packing",prepared.metadata.sprites.count,"textures",prepared.metadata.sheets.count,"arrays")
}
print("PASS native original effect texture metadata/pixel checks",checks,"checks; GPU and installation gates remain separate")
