// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import simd

enum UnderwaterFailure:Error {case failed(String)}
var checks=0
func check(_ value:Bool,_ message:String)throws{checks+=1;if !value{throw UnderwaterFailure.failed(message)}}
func near(_ a:Float,_ b:Float,_ message:String)throws{try check(a.isFinite && b.isFinite && abs(a-b)<0.00002,message)}
func values(_ c:NativeWorldEnvironment.Conditions)->[Float]{
    [c.skyTop.x,c.skyTop.y,c.skyTop.z,c.skyBottom.x,c.skyBottom.y,c.skyBottom.z,
     c.waterColor.x,c.waterColor.y,c.waterColor.z,c.waterColor.w,c.farClip,c.fogStart,c.shadowStrength]
}
final class WaveSpy {
    var ready=false;var calls=0
    func set(timeMilliseconds:Double,roughness:Float){ready=true;calls+=1}
    func weatherRoughness(from:Int,to:Int,blend:Float)->Float{0.5}
    func look(x:Float,y:Float){}
}
struct Section {var interiorSky:UInt8?}
final class Renderer {
    var usesClassicPlayerMovement=true
    let waterWaves=WaveSpy()
    var environment:NativeWorldEnvironment?
    var installedSection:Section?
    var conditions:NativeWorldEnvironment.Conditions?
    var atmosphereMilliseconds=12000.0
    var water:Float?=0
    var queries:[SIMD3<Float>]=[]
    func waterSurface(at point:SIMD3<Float>)->(height:Float,normal:SIMD3<Float>)? {
        precondition(waterWaves.ready,"Camera sampled a stale wave clock")
        queries.append(point)
        return water.map{($0,SIMD3(0,0,1))}
    }
    func sample(eye:SIMD3<Float>,forward:SIMD3<Float> = SIMD3(0,1,0),hour:Float=12) {
        let sampledWeatherFrom=8,sampledWeatherTo=16,blend:Float=0.37
        // ACTUAL_RENDERER_WATER_ENVIRONMENT
    }
}
func run()throws {
    let environment=try NativeWorldEnvironment(original:Data(contentsOf:URL(fileURLWithPath:CommandLine.arguments[1])))
    for hour:Float in [0,5,5.5,6,6.5,7,12,19,19.5,20,22,23] {
        for interior:UInt8? in [nil,1,9,16] {
            let above=environment.sample(weatherFrom:8,to:16,blend:0.37,hour:hour,altitude:0,interiorSky:interior)
            let water=environment.sample(weatherFrom:20,to:20,blend:0,hour:hour,altitude:0)
            for share:Float in [0,0.1,0.25,0.5,0.75,0.9,1] {
                let result=environment.sample(weatherFrom:8,to:16,blend:0.37,hour:hour,altitude:0,interiorSky:interior,underwater:share)
                for (got,(a,b)) in zip(values(result),zip(values(above),values(water))) {
                    // Sky/water components are normalized; far clip needs a
                    // relative allowance for ordinary Float interpolation.
                    try check(got.isFinite && abs(got-(a*(1-share)+b*share))<max(0.00002,abs(got)*0.000001),
                              "Underwater hourly weather20 did not mix after the active environment")
                }
                if let a=above.entityLighting,let b=water.entityLighting {
                    guard let c=result.entityLighting else{throw UnderwaterFailure.failed("Underwater lost original entity lighting")}
                    for i in 0..<3 {
                        try near(c.ambient[i],a.ambient[i]*(1-share)+b.ambient[i]*share,"Underwater ambient lighting ignored weather20")
                        try near(c.objectAmbient[i],a.objectAmbient[i]*(1-share)+b.objectAmbient[i]*share,"Underwater object lighting ignored weather20")
                    }
                    try near(c.directional,a.directional*(1-share)+b.directional*share,"Underwater directional light ignored weather20")
                }
            }
        }
    }
    let base=environment.sample(weatherFrom:0,to:0,blend:0,hour:12,altitude:0)
    for invalid:Float in [.nan,.infinity,-.infinity,-1] {
        let result=environment.sample(weatherFrom:0,to:0,blend:0,hour:12,altitude:0,underwater:invalid)
        try check(values(base)==values(result),"Invalid underwater blend changed the active environment")
    }
    for forward in [SIMD3<Float>(0,1,0),SIMD3(1,0,0),SIMD3(0,0,1),SIMD3(0,0,-1),SIMD3(0,0.8,-0.6)] {
        for water:Float in [-20,0,250] {
            for distance:Float in [-2,-0.6,-0.3,0,0.3,0.6,2] {
                let eye=SIMD3<Float>(12,34,water+distance)
                var queried:SIMD3<Float>?
                let got=NativeWorldEnvironment.originalUnderwaterShare(camera:eye,forward:forward,water:{queried=$0;return water})
                let probe=eye+forward*0.4
                try check(queried==probe,"Camera water query did not use the original forward offset")
                let depth=Double(water)-Double(probe.z)
                let expected=Float(max(0,min(1,0.5+depth/1.2)))
                try near(got,expected,"Camera waterline coverage differs from the qualified original band")
            }
        }
    }
    var queried=false
    try near(NativeWorldEnvironment.originalUnderwaterShare(camera:.zero,forward:SIMD3(0,1,0),water:{_ in nil}),0,"Missing water retained underwater colours")
    try near(NativeWorldEnvironment.originalUnderwaterShare(camera:.zero,forward:SIMD3(0,1,0),water:{_ in .nan}),0,"Invalid water poisoned the environment")
    try near(NativeWorldEnvironment.originalUnderwaterShare(camera:SIMD3(.nan,0,0),forward:SIMD3(0,1,0),water:{_ in queried=true;return 0}),0,"Invalid camera retained underwater colours")
    try check(!queried,"Invalid camera reached the world water query")
    let renderer=Renderer();renderer.environment=environment
    renderer.sample(eye:SIMD3(0,0,-4))
    let water=environment.sample(weatherFrom:20,to:20,blend:0,hour:12,altitude:-4)
    try check(values(renderer.conditions!)==values(water),"Rendered camera did not select underwater profile")
    try check(renderer.waterWaves.calls==1 && renderer.queries.count==1,"Renderer did not sample current waved water once")
    renderer.usesClassicPlayerMovement=false;renderer.sample(eye:SIMD3(0,0,-4))
    let hosted=environment.sample(weatherFrom:8,to:16,blend:0.37,hour:12,altitude:-4)
    try check(values(renderer.conditions!)==values(hosted) && renderer.queries.count==1,"Original underwater camera policy escaped into hosted mode")
    renderer.usesClassicPlayerMovement=true;renderer.water=nil;renderer.sample(eye:SIMD3(0,0,-4))
    try check(values(renderer.conditions!)==values(hosted),"Leaving mapped water retained underwater profile")
    renderer.water=0;renderer.sample(eye:SIMD3(0,0,4))
    try check(values(renderer.conditions!)==values(hosted),"Above-water camera used the player swimming state")
}
do {try run();print("PASS \(checks) actual environment/camera-boundary checks; no GPU or matched retail visual claim")}
catch {print("FAIL:",error);exit(2)}
