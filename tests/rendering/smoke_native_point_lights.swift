// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import simd

struct Registry {
    struct Hours {var enabled=true;func contains(_ hour:Float)->Bool{enabled}}
    struct NearDetail {var placement:Int;var origin:SIMD3<Float>;var distance:Float;var hours:Hours? = nil}
    enum Detail {case ordinary,near(distance:Float,proxy:Int),proxy(children:[NearDetail],origin:SIMD3<Float>,far:Float)}
    struct Placement {var model:Int;var transform:simd_float4x4;var hours:Hours? = nil;var detail:Detail = .ordinary}
    struct Rig {var transforms:[simd_float4x4];func localOverrides(at:Float)->[simd_float4x4]{transforms}}
    struct Scene {var indices:Set<Int>=[];var pointEmitters:[PointEmitter]=[];var distantAnimations:[Int:Rig]=[:]}
    struct Region {
        var hidden:Set<Int>=[];var rigidAnimations:[Int:Rig]=[:]
        func isVisible(modelID:Int,atHour:Float)->Bool{!hidden.contains(modelID)}
    }
    var placements:[Placement]=[],scene=Scene(),region=Region()
    // ACTUAL_WORLD_LIGHT_REGISTRY
}

@main enum PointLightGate {
    static var checks=0
    static func check(_ condition: @autoclosure ()->Bool,_ message: String) {
        guard condition() else{fatalError(message)}
        checks+=1
    }
    static func close(_ a: Float,_ b: Float,_ message: String) {check(abs(a-b)<0.000002,message)}
    static func configuration(mode: UInt8=0,flags: UInt16=0x40,index: Int=0) -> NativeRenderWareDFF.Light.Configuration {
        .init(effectIndex:index,coronaFarClip:100,pointRange:10,coronaSize:1,shadowSize:1,
              flashMode:mode,reflection:false,flare:0,shadowStrength:0,flags:flags,
              coronaTexture:nil,shadowTexture:nil,shadowZDistance:0,directionOffset:SIMD3(0,0,100))
    }
    static func main() throws {
        typealias Lights=NativeOriginalPointLights
        var context=Lights.Context(milliseconds:0,night:1)
        func active(_ mode: UInt8=0,_ flags: UInt16=0x40,_ origin: SIMD3<Float> = .zero) -> Float? {
            Lights.activation(configuration(mode:mode,flags:flags),origin:origin,context:context)
        }
        close(active()!,1,"Original night flag")
        context.night=0;check(active()==nil,"Night-only light during day")
        close(active(0,0x20)!,1,"Day-only light")
        context.night=0.25;close(active()!,0.25,"Night transition");close(active(0,0x20)!,0.75,"Day transition")
        close(active(0,0x60)!,1,"Both flags keep full strength")
        check(active(0,0)==nil,"No day/night flags")
        context.night=1
        for (mode,off,on): (UInt8,UInt32,UInt32) in [(3,511,512),(4,1023,1024),(5,2047,2048)] {
            context.milliseconds=off;check(active(mode)==nil,"Flash must remain off before original bit boundary")
            context.milliseconds=on;close(active(mode)!,1,"Flash original bit boundary")
            context.milliseconds=on*2;check(active(mode)==nil,"Flash cycle wraps")
        }
        context.milliseconds=0;context.seed=0;check(active(1)==nil,"Original random light first off slot")
        context.milliseconds=32;close(active(1)!,1,"Original random bit selector")
        context.milliseconds=4096;close(active(1)!,1,"Original random slow selector")
        context.wetRoads=0.6;context.night=0;context.milliseconds=32
        close(active(2,0)!,1,"Wet random mode can bypass day/night admission")
        context.wetRoads=0;check(active(2,0)==nil,"Dry random mode must not bypass admission")
        context.night=1;context.rain=0;check(active(10)==nil,"Rain-only light in dry weather")
        context.rain=0.4;close(active(10)!,0.4,"Rain controls brightness")
        context.trainCrossing=true;context.milliseconds=1024;close(active(8)!,1,"Train crossing on phase")
        context.milliseconds=0;check(active(8)==nil,"Train crossing off phase")
        context.bridgeFlashing=true;context.milliseconds=59;close(active(9)!,1,"Bridge flash inside60ms")
        context.milliseconds=60;check(active(9)==nil,"Bridge flash boundary")
        check(active(7)==nil,"Traffic signals retain separate control")
        context.milliseconds=500;close(active(11)!,0.45004502,"Qualified PC fade constant1/1111")
        context.milliseconds=2000;close(active(11)!,1,"PC9*remainder/10000 yields steady bucket")
        context.milliseconds=4000;close(active(11)!,0.39963996,"Qualified PC fading bucket")
        context.milliseconds=6000;check(active(11)==nil,"Original off bucket")
        context.milliseconds=10000;close(active(11)!,0,"Original signed phase wraps")
        context.milliseconds=0;close(active(11,0x40,SIMD3(-25,0,0))!,-0.45004502,"PC signed negative coordinate phase")
        context.milliseconds=2000;check(active(11,0x40,SIMD3(0,-800,0))==nil,"PC signed negative bucket rejects")
        context.night = .nan;check(active()==nil,"Nonfinite context rejected");context.night=1
        context.milliseconds=2000
        let authored=NativeRenderWareDFF.Light(position:SIMD3(0,0,2),color:SIMD4(128,64,32,255),configuration:configuration())
        let source=Lights.source(authored,transform:matrix_identity_float4x4,entityOrigin:.zero,context:context)!
        close(source.color.x,0.5,"Original light RGB uses256, not255")
        context.spriteBrightness=5
        close(Lights.source(authored,transform:matrix_identity_float4x4,entityOrigin:.zero,context:context)!.color.x,0.25,"Original table sprite brightness also scales point lights")
        context.spriteBrightness=10;context.randomNumber=31
        let flicker=NativeRenderWareDFF.Light(position:authored.position,color:authored.color,configuration:configuration(flags:0xc0))
        close(Lights.source(flicker,transform:matrix_identity_float4x4,entityOrigin:.zero,context:context)!.color.x,0.314,"Original bounded random flicker")
        let blink=NativeRenderWareDFF.Light(position:authored.position,color:authored.color,configuration:configuration(flags:0x240))
        context.frameCounter=1
        close(Lights.source(blink,transform:matrix_identity_float4x4,entityOrigin:.zero,context:context)!.color.x,0,"Original frame blink")
        context.frameCounter=0
        let directional=NativeRenderWareDFF.Light(position:authored.position,color:authored.color,configuration:configuration(flags:0x840))
        context.camera=SIMD3(0,0,1)
        check(Lights.source(directional,transform:matrix_identity_float4x4,entityOrigin:.zero,context:context)==nil,"Original direction check excludes the reverse side")
        context.camera=SIMD3(0,0,3)
        check(Lights.source(directional,transform:matrix_identity_float4x4,entityOrigin:.zero,context:context) != nil,"Original direction check admits the front side")
        context.damaged=true;check(Lights.source(authored,transform:matrix_identity_float4x4,entityOrigin:.zero,context:context)==nil,"Damaged entity lights excluded");context.damaged=false
        var frame=Lights.Frame(camera:.zero)
        check(frame.register(source),"Nearby original light registered")
        let near=frame.lighting(at:.zero,interior:false)
        check(near.directions.count==1,"Original generated directional")
        close(near.directions[0].color.x,0.5,"Inside half-radius has full directional strength")
        close(near.directions[0].direction.z,1,"Light direction points toward source")
        let edge=frame.lighting(at:SIMD3(0,0,-6),interior:false)
        close(edge.directions[0].color.x,0.2,"Outer half-radius fades to zero")
        check(frame.lighting(at:SIMD3(0,0,-8),interior:false).directions.isEmpty,"Exact radius excluded")
        var fading=Lights.Frame(camera:SIMD3(0,0,22.5))
        check(fading.register(.init(kind:.point,position:.zero,radius:10,color:SIMD3(repeating:1))),"Camera fade registration")
        close(fading.sources[0].color.x,0.4,"Original camera-distance fade")
        check(!fading.register(.init(kind:.point,position:SIMD3(0,0,-2.5),radius:10,color:SIMD3(repeating:1))),"Exact camera registration boundary")
        var anti=Lights.Frame(camera:.zero)
        _=anti.register(.init(kind:.anti,position:.zero,radius:10,color:.zero))
        close(anti.lighting(at:SIMD3(5,0,0),interior:false).multiplier,0.5,"Original anti-light ratio")
        close(anti.lighting(at:.zero,interior:false).multiplier,0,"Anti-light centre")
        let base=NativeWorldEnvironment.ModelLighting(ambient:0.6,diffuse:0.4)
        let dark=anti.lighting(at:SIMD3(5,0,0),interior:false).applying(to:base)
        close(dark.ambient,0.3,"Anti-light scales ambient once")
        close(dark.diffuse,0.2,"Anti-light scales sun once")
        let generated=near.applying(to:base)
        check(generated.extraLights.count==1 && generated.extraLights[0].color==source.color,"Object light RGB reaches the shared draw state")
        var crowded=Lights.Frame(camera:.zero)
        for strength: Float in [0.4,0.3,0.7,0.6,0.1] {_=crowded.register(.init(kind:.point,position:SIMD3(0,0,1),radius:10,color:SIMD3(repeating:strength)))}
        check(crowded.lighting(at:.zero,interior:false).directions.map(\.strength)==[0.4,0.3,0.7,0.6],"Qualified PC must discard a weaker fifth exterior light")
        _=crowded.register(.init(kind:.point,position:SIMD3(0,0,1),radius:10,color:SIMD3(repeating:0.9)))
        check(crowded.lighting(at:.zero,interior:false).directions.map(\.strength)==[0.4,0.9,0.7,0.6],"Qualified PC replaces the weakest active exterior slot")
        check(crowded.lighting(at:.zero,interior:true).directions.count==6,"Interior keeps six directions")
        for _ in 0..<40 {_=crowded.register(source)}
        check(crowded.sources.count==32,"Original32-source frame bound")
        func table(_ fixed: Float? = nil) throws -> NativeWorldEnvironment {
            var text=""
            for weather in 0..<23 {
                text += "//// Authored-\(weather)\n"
                for hour in 0..<8 {
                    var row=Array(repeating:Float(0),count:51)
                    row[23]=fixed ?? Float(Double(weather)*0.1+Double(hour)*0.05)
                    row[27]=1000;row[28]=700
                    text += row.map{String($0)}.joined(separator:" ")+"\n"
                }
            }
            return try NativeWorldEnvironment(original:Data(text.utf8))
        }
        close(try table(0.35).sample(weatherFrom:0,to:0,blend:0,hour:0,altitude:0).spriteBrightness!,3,"Original scanned Float0.35 must not round to4 before integer conversion")
        close(try table(1).sample(weatherFrom:0,to:0,blend:0,hour:0,altitude:0).spriteBrightness!,10,"Original packed sprite brightness")
        close(try table(13).sample(weatherFrom:0,to:0,blend:0,hour:0,altitude:0).spriteBrightness!,-126,"Original signed sprite byte")
        let environment=try table()
        close(environment.sample(weatherFrom:0,to:1,blend:0.25,hour:2.5,altitude:0).spriteBrightness!,0.75,"Sprite hour/weather interpolation")
        close(environment.sample(weatherFrom:0,to:1,blend:0.25,hour:2.5,altitude:0,underwater:0.5).spriteBrightness!,10.375,"Underwater sprite brightness blends after weather")
        close(environment.sample(weatherFrom:0,to:0,blend:0,hour:2.5,altitude:0,interiorSky:1).spriteBrightness!,21,"Interior sprite brightness")
        var registry=Registry()
        registry.placements=[.init(model:1,transform:matrix_identity_float4x4)]
        registry.scene.indices=[0]
        let emitter=Registry.PointEmitter(placement:0,instance:0,light:authored,transform:matrix_identity_float4x4,frameTransform:matrix_identity_float4x4,seed:1234)
        registry.scene.pointEmitters=[emitter]
        context=Lights.Context(milliseconds:2000,night:1,camera:.zero)
        let registered=registry.pointLights(context:context,hour:0)
        check(registered.sources.count==1 && registered.sources[0].position==authored.position,"Resident original light uses its atomic/world placement")
        registry.region.hidden=[1]
        check(registry.pointLights(context:context,hour:0).sources.isEmpty,"Hidden original model kept emitting")
        registry.region.hidden=[];registry.placements[0].hours = .init(enabled:false)
        check(registry.pointLights(context:context,hour:0).sources.isEmpty,"Timed original model kept emitting")
        registry.placements[0].hours=nil
        var moving=matrix_identity_float4x4;moving.columns.3.x=5
        registry.region.rigidAnimations[1] = .init(transforms:[moving])
        check(registry.pointLights(context:context,hour:0).sources[0].position==authored.position+SIMD3(5,0,0),"Rigid original animation left its light behind")
        registry.region.rigidAnimations=[:]
        registry.placements[0].detail = .near(distance:10,proxy:1)
        registry.placements.append(.init(model:2,transform:matrix_identity_float4x4,detail:.proxy(children:[.init(placement:0,origin:.zero,distance:10)],origin:.zero,far:100)))
        registry.scene.indices=[0,1]
        registry.scene.pointEmitters.append(.init(placement:1,instance:0,light:authored,transform:matrix_identity_float4x4,frameTransform:matrix_identity_float4x4,seed:2345))
        check(registry.pointLights(context:context,hour:0).sources.count==1,"Near/proxy original lights doubled at close range")
        context.camera=SIMD3(15,0,0)
        check(registry.pointLights(context:context,hour:0).sources.count==1,"LOD transition dropped or doubled its lights")
        registry.scene = .init()
        check(registry.pointLights(context:context,hour:0).sources.isEmpty,"Evicted scene retained original light sources")
        print("PASS: \(checks) original light activation, signed flash, camera/range fade, anti-light and qualified directional-budget checks")
    }
}
