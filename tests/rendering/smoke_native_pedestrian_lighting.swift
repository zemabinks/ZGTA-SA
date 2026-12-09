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
    var ambient:Float=1,diffuse:Float=0
    var ambientColor=SIMD3<Float>(repeating:1),lightDirection=SIMD3<Float>(0,0,1)
    var extraLights:[(direction:SIMD3<Float>,color:SIMD3<Float>)]=[]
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
        let queuedIdentity=identity
        // ACTUAL_BINDING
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
}
do {try run();print("PASS \(checks) actual pedestrian contact/lighting and literal shader-binding checks; authored contacts, not GPU/retail acceptance")}
catch {print("FAIL:",error);exit(2)}
