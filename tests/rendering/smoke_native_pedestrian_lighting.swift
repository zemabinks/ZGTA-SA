// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import simd
enum Failure:Error {case failed(String)}
var checks=0
func check(_ value:Bool,_ message:String)throws{checks+=1;if !value{throw Failure.failed(message)}}
func near(_ a:Float,_ b:Float,_ message:String)throws{try check(a.isFinite && abs(a-b)<0.000002,message)}
enum NativeRemoteSuspension {
    struct Ray {let origin:SIMD3<Double>;let direction:SIMD3<Double>;let distance:Double}
    enum Contact {case unavailable,clear,hit(distance:Double,normal:SIMD3<Double>,lighting:UInt8?=nil)}
}
struct Overrides {
    var transform=matrix_identity_float4x4
    var tint=SIMD4<Float>(repeating:1)
    var alphaCutoff:Float=1/255
    var ambient:Float=1,diffuse:Float=0
    var ambientColor=SIMD3<Float>(repeating:1),lightDirection=SIMD3<Float>(0,0,1)
    var extraLights:[(direction:SIMD3<Float>,color:SIMD3<Float>)]=[]
}
enum NativeRenderWareModel {
    enum Failure:Error {case malformed(String)}
    typealias DrawOverrides=Overrides
    struct Environment {var tag=0}
    struct Pipelines {}
}
struct MTLRenderCommandEncoder {}
struct NativeMinigunBarrel {
    var angle:Float
    func correction(frame:simd_float4x4)->simd_float4x4 {simd_float4x4(simd_quatf(angle:angle,axis:SIMD3(0,1,0)))}
}
enum NativeWeaponMuzzle {
    static func attachment(left:Bool)->simd_float4x4 {
        var m=matrix_identity_float4x4;m.columns.3.x=left ? 0.04:0;return m
    }
}
final class WeaponDrawSpy {
    struct Instance {var frameName:String?;var frameTransform=matrix_identity_float4x4}
    struct Draw {var instance:Int}
    struct Plan {var instances=[Instance(frameName:"body"),Instance(frameName:"minigun2")];var draws=[Draw(instance:0),Draw(instance:1)]}
    struct Submission {var overrides:Overrides;var environment:NativeRenderWareModel.Environment;var transform:simd_float4x4}
    var plan=Plan(),submissions:[Submission]=[]
    func encode(drawIndex:Int,encoder:MTLRenderCommandEncoder,pipelines:NativeRenderWareModel.Pipelines,
                viewProjection:simd_float4x4,modelTransform:simd_float4x4,overrides:Overrides,
                environment:NativeRenderWareModel.Environment = .init())throws {
        submissions.append(.init(overrides:overrides,environment:environment,transform:modelTransform))
    }
}
final class HeldSection {
    var heldWeapons:[Int:WeaponDrawSpy]=[:]
    var pipelines=NativeRenderWareModel.Pipelines()
    // ACTUAL_HELD_OWNER
}
func renderHeld(_ section:HeldSection,weapon:Int,leftHand:Bool,lighting:NativeWorldEnvironment.ModelLighting?,
                scene:NativeRenderWareModel.Environment,own:Bool=true)throws->Bool {
    struct Queue {var ownFoot:Bool;var identity:String?}
    struct Motion {var minigunBarrel:NativeMinigunBarrel?}
    let queued:Queue? = .init(ownFoot:own,identity:"other")
    let remoteFootAnimations:[String:(Int,Motion)]=["other":(0,.init(minigunBarrel:.init(angle:0.75)))]
    let heldWeapon=weapon,encoder=MTLRenderCommandEncoder(),opacity:Float=0.75
    let matrix=matrix_identity_float4x4,transform=matrix_identity_float4x4,attachment=matrix_identity_float4x4,left=matrix_identity_float4x4
    let heldModelLighting=lighting,environment=scene,minigunBarrel=NativeMinigunBarrel(angle:0.25)
    if leftHand {
        // ACTUAL_LEFT_HAND
    }
        // ACTUAL_RIGHT_HAND
}
enum NativeFlightAnimation {struct Jet {var visible=true}}
enum NativeFlightAssets {
    static func jetPose(_ jet:NativeFlightAnimation.Jet,nodes:[simd_float4x4])->[simd_float4x4]{nodes}
    static func forEachNozzle(nodes:[simd_float4x4],poses:[simd_float4x4],parent:simd_float4x4,_ emit:(simd_float4x4)->Void){emit(parent*poses[0])}
}
struct JetpackDrawOwner {
    var mesh=WeaponDrawSpy()
    var nodes=[simd_float4x4(simd_quatf(angle:0.4,axis:SIMD3(0,1,0))),matrix_identity_float4x4]
    var frameByInstance=[0,1]
    var inverseFrames=[matrix_identity_float4x4,matrix_identity_float4x4]
    // ACTUAL_JET_OWNER
}
struct JetSection {
    var installedJetpack:JetpackDrawOwner? = .init()
    var pipelines=NativeRenderWareModel.Pipelines()
    // ACTUAL_JET_WRAPPER
}
func renderJet(_ section:JetSection,lighting:NativeWorldEnvironment.ModelLighting?,environment:NativeRenderWareModel.Environment,
               exhaust: (simd_float4x4)->Void)throws->Bool {
    let jet=NativeFlightAnimation.Jet(),encoder=MTLRenderCommandEncoder(),opacity:Float=0.6
    let matrix=matrix_identity_float4x4,transform=matrix_identity_float4x4
    var spine=matrix_identity_float4x4;spine.columns.3.z=1.25
    let emitExhaust=exhaust
    // ACTUAL_JET_CALL
}
struct Atmosphere {var sunDirection=SIMD3<Float>(0,1,1)}
struct Weather {var flash=false}
final class Renderer {
    var usesClassicPlayerMovement=true,usesInstalledGameplay=true
    var pedestrianLightingContacts=NativeWorldEnvironment.PedestrianLightingContacts()
    var conditions:NativeWorldEnvironment.Conditions?
    var atmosphereSnapshot:Atmosphere?=Atmosphere(),weatherSnapshot:Weather?=Weather()
    var night:Float=0,gameHour:Float=12
    var pointLightFrame:NativeOriginalPointLights.Frame?
    var lastHeldLighting:NativeWorldEnvironment.ModelLighting?
    var isInterior=false
    var contact:NativeRemoteSuspension.Contact = .hit(distance:0.45,normal:SIMD3(0,0,1),lighting:0)
    var rays:[NativeRemoteSuspension.Ray]=[]
    func remoteSuspensionContact(_ ray:NativeRemoteSuspension.Ray,lighting:Bool=false,pedestrianLighting:Bool=false)->NativeRemoteSuspension.Contact {
        precondition(pedestrianLighting && !lighting,"Pedestrian consumed vehicle lighting budget")
        rays.append(ray);return contact
    }
    // ACTUAL_HELPER
    func draw(identity:String?="own",position:SIMD3<Float> = SIMD3(10,20,30),fallback:NativeWorldEnvironment.ModelLighting)->Overrides {
        var overrides=Overrides()
        var heldModelLighting:NativeWorldEnvironment.ModelLighting? = nil
        let queuedIdentity=identity
        // ACTUAL_BINDING
        lastHeldLighting=heldModelLighting
        return overrides
    }
}
func run()throws {
    var contacts=NativeWorldEnvironment.PedestrianLightingContacts()
    let world=NSObject(),other=NSObject(),source=ObjectIdentifier(world)
    var calls=0
    contacts.beginFrame(identities:["own"],source:source)
    try near(contacts.brightness(identity:"own",night:0,query:{calls+=1;return nil}),1,"New pedestrian lost original constructor brightness")
    contacts.beginFrame(identities:["own"],source:source)
    try near(contacts.brightness(identity:"own",night:0,query:{15}),0.5,"Actual day COL brightness was discarded")
    contacts.beginFrame(identities:["own"],source:source)
    try near(contacts.brightness(identity:"own",night:1,query:{nil}),0.5,"Leaving ground replaced the stored physical brightness")
    try near(contacts.brightness(identity:"own",night:1,query:{0}),0.5,"Repeated draw spent another ground query")
    contacts.beginFrame(identities:["own"],source:source)
    try near(contacts.brightness(identity:"own",night:1,query:{15}),0,"Night contact did not use the night nibble")
    contacts.beginFrame(identities:["own"],source:ObjectIdentifier(other))
    try near(contacts.brightness(identity:"own",night:0,query:{nil}),1,"A different map inherited the previous physical contact")
    contacts.beginFrame(identities:[],source:source)
    try near(contacts.brightness(identity:nil,night:0,query:{calls+=100;return 0}),1,"Unidentified occurrences shared contact state")
    try check(calls==1,"Unavailable identity queried the world")
    let ids=["own"]+(0..<37).map{"same-skin-player-\($0)"}
    var observed:[String:Int]=[:]
    for _ in 0..<8 {
        contacts.beginFrame(identities:ids+ids,source:source)
        var queried=0
        for id in ids {
            _=contacts.brightness(identity:id,night:0,query:{queried+=1;observed[id,default:0]+=1;return 255})
        }
        try check(queried<=8,"Pedestrians exceeded the frame query budget")
    }
    try check(ids.allSatisfy{observed[$0,default:0]>0},"Stable draw order starved a pedestrian contact")
    try check(observed["own"]==8,"Local player lost its contact priority")
    let light=NativeWorldEnvironment.EntityLighting(ambient:SIMD3(0.1,0.2,0.3),objectAmbient:SIMD3(0.3,0.4,0.5),directional:0.8)
    let renderer=Renderer()
    renderer.conditions = .init(skyTop:.zero,skyBottom:.zero,waterColor:.zero,farClip:1000,fogStart:700,entityLighting:light)
    renderer.pedestrianLightingContacts.beginFrame(identities:["own"],source:source)
    let fallback=NativeWorldEnvironment.ModelLighting(ambient:0.66,diffuse:0.42,direction:SIMD3(1,0,0))
    let actual=renderer.draw(fallback:fallback)
    try check(actual.ambientColor==SIMD3(0.3,0.4,0.5),"Pedestrian shader still used generic lighting")
    try near(actual.ambient,0.24,"Pedestrian did not use original ambient/contact multiplier")
    try near(actual.diffuse,0.192,"Pedestrian directional light ignored the original multiplier")
    try check(renderer.rays.count==1 && renderer.rays[0].origin.x==10 && renderer.rays[0].origin.y==20 &&
              abs(renderer.rays[0].origin.z-30.45)<0.000002 && renderer.rays[0].direction==SIMD3(0,0,-1),
              "Pedestrian contact ray used the wrong coordinates")
    renderer.contact = .clear
    renderer.pedestrianLightingContacts.beginFrame(identities:["own"],source:source)
    try near(renderer.draw(fallback:fallback).ambient,0.24,"Airborne pedestrian lost stored brightness")
    renderer.contact = .hit(distance:0.4,normal:SIMD3(1,0,0),lighting:255)
    renderer.pedestrianLightingContacts.beginFrame(identities:["own"],source:source)
    try near(renderer.draw(fallback:fallback).ambient,0.24,"Wall became a standing-light contact")
    renderer.usesClassicPlayerMovement=false
    let queried=renderer.rays.count,hosted=renderer.draw(fallback:fallback)
    try near(hosted.ambient,fallback.ambient,"Original lighting escaped into hosted mode")
    try check(renderer.rays.count==queried && hosted.ambientColor==fallback.ambientColor,"Hosted avatar acquired original contact/tint")
    for value:Float in [.nan,.infinity,-1,1.1] {
        try check(light.modelLighting(contactBrightness:value,hour:12,sun:nil,flash:false)==nil,"Invalid physical brightness reached the shader")
    }
    let car=light.modelLighting(contacts:[255,255,255,255],hour:12,sun:nil,flash:false)!
    let same=light.modelLighting(contactBrightness:0.5,hour:12,sun:nil,flash:false)!
    try near(car.ambient,same.ambient,"Shared lighting refactor changed vehicle brightness")
    renderer.usesClassicPlayerMovement=true;renderer.usesInstalledGameplay=true
    var sources=NativeOriginalPointLights.Frame(camera:SIMD3(10,20,31))
    sources.register(.init(kind:.point,position:SIMD3(10,20,33),radius:10,color:SIMD3(0.5,0.2,0.1)))
    renderer.pointLightFrame=sources
    let body=renderer.draw(fallback:fallback),inherited=renderer.lastHeldLighting!
    try near(inherited.ambient,body.ambient,"Held lighting did not come from this character draw")
    try check(inherited.extraLights.count==1 && inherited.extraLights[0].color==SIMD3(0.5,0.2,0.1),"Held light cache discarded original coloured directions")
    let section=HeldSection(),model=WeaponDrawSpy();section.heldWeapons=[22:model,38:model]
    for (weapon,leftHand,own) in [(22,false,true),(22,true,true),(38,false,true),(38,false,false)] {
        model.submissions=[]
        try check(try renderHeld(section,weapon:weapon,leftHand:leftHand,lighting:inherited,scene:.init(tag:77),own:own),"Original held weapon failed to submit")
        try check(model.submissions.count==2,"Held weapon material parts disappeared")
        for (index,draw) in model.submissions.enumerated() {
            try near(draw.overrides.ambient,inherited.ambient,"Held weapon retained full default ambient")
            try near(draw.overrides.alphaCutoff,20/255,"Held original weapon lost the PC alpha reference")
            try near(draw.overrides.diffuse,inherited.diffuse,"Held weapon lost inherited sun lighting")
            try check(draw.overrides.ambientColor==inherited.ambientColor && draw.overrides.lightDirection==inherited.direction,"Held weapon lost original RGB/direction")
            try check(draw.overrides.extraLights.count==1 && draw.overrides.extraLights[0].color==inherited.extraLights[0].color,"Held weapon discarded nearby lamp light")
            try check(draw.environment.tag==77,"Held weapon discarded the active world environment")
            try near(draw.overrides.tint.w,0.75,"Lighting changed weapon opacity")
            try near(draw.transform.columns.3.x,leftHand ? 0.04:0,"Lighting changed hand placement")
            let expected:Float=weapon==38 && index==1 ? (own ? 0.25:0.75):0
            try near(draw.overrides.transform.columns.0.x,cos(expected),"Lighting changed minigun barrel correction/owner")
        }
    }
    model.submissions=[]
    try check(try section.encodeHeldWeapon(22,encoder:.init(),matrix:matrix_identity_float4x4,transform:matrix_identity_float4x4,opacity:1),"Default weapon draw failed")
    try check(model.submissions.allSatisfy{$0.overrides.ambient==1 && $0.overrides.extraLights.isEmpty && $0.environment.tag==0 && $0.overrides.alphaCutoff==1/255},"Preview/default weapon acquired unrelated actor lighting")
    let jet=JetSection(),jetMesh=jet.installedJetpack!.mesh
    var exhausts:[simd_float4x4]=[]
    try check(try renderJet(jet,lighting:inherited,environment:.init(tag:88),exhaust:{exhausts.append($0)}),"Jetpack draw failed")
    try check(jetMesh.submissions.count==2 && exhausts.count==1,"Jetpack lost geometry or exhaust")
    for (i,draw) in jetMesh.submissions.enumerated() {
        try near(draw.overrides.ambient,inherited.ambient,"Jetpack kept full default ambient")
        try near(draw.overrides.diffuse,inherited.diffuse,"Jetpack discarded inherited sun")
        try check(draw.overrides.ambientColor==inherited.ambientColor && draw.overrides.lightDirection==inherited.direction,"Jetpack discarded character RGB/direction")
        try check(draw.overrides.extraLights.count==1 && draw.overrides.extraLights[0].color==inherited.extraLights[0].color,"Jetpack discarded original lamp directions")
        try check(draw.environment.tag==88,"Jetpack discarded the world environment")
        try near(draw.overrides.tint.w,0.6,"Jetpack lighting changed opacity")
        try near(draw.overrides.transform.columns.0.x,i==0 ? cos(0.4):1,"Jetpack lighting changed nozzle animation")
        try near(draw.transform.columns.3.z,1.25,"Jetpack lighting changed spine placement")
        try near(draw.overrides.alphaCutoff,1/255,"Jetpack incorrectly acquired held-weapon alpha reference")
    }
    try near(exhausts[0].columns.3.z,1.25,"Exhaust detached from the animated parent")
    jetMesh.submissions=[];exhausts=[]
    try check(try renderJet(jet,lighting:nil,environment:.init(),exhaust:{exhausts.append($0)}),"Default jetpack failed")
    try check(jetMesh.submissions.allSatisfy{$0.overrides.ambient==1 && $0.overrides.extraLights.isEmpty && $0.environment.tag==0},"Jetpack retained a previous actor light")
    let hidden=NativeFlightAnimation.Jet(visible:false)
    let count=jetMesh.submissions.count
    try check(!(try jet.encodeJetpack(hidden,encoder:.init(),matrix:matrix_identity_float4x4,transform:matrix_identity_float4x4,opacity:1,exhaust:{_ in fatalError("Hidden jetpack emitted exhaust")})),"Hidden jetpack was submitted")
    try check(jetMesh.submissions.count==count,"Hidden jetpack drew geometry")
    renderer.usesInstalledGameplay=false;_ = renderer.draw(fallback:fallback)
    try check(renderer.lastHeldLighting==nil,"A different render mode retained the last original character's weapon light")
}
do {try run();print("PASS \(checks) actual pedestrian contact/lighting and literal shader-binding checks; authored contacts, not GPU/retail acceptance")}
catch {print("FAIL:",error);exit(2)}
