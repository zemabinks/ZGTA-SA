// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import simd

// Inactive boundaries only. The production weather state, clock, wind sampler
// and original binary decoder are compiled unchanged beside this carrier.
final class NativeResourceTask {func cancel(){};func resume(){}}
struct ServerAddress {func path(_ name:String)->URL{preconditionFailure("Unexpected network path")}}
enum NativeResourceTransport {
    static func dataTask(with url:URL,completion:@escaping(Data?,URLResponse?,Error?)->Void)->NativeResourceTask {
        preconditionFailure("Weather gate must not fetch network resources")
    }
}
enum NativeAtmosphere {
    enum Blend {case additive,alpha}
    enum Shading {case particle}
    struct Quad {
        let texture:String,center:SIMD3<Float>,right:SIMD3<Float>,up:SIMD3<Float>,tint:SIMD4<Float>
        let topLeftTint:SIMD4<Float>?,blend:Blend,depthTest:Bool,paintedOnSky:Bool,flipV:Bool,shading:Shading
    }
}
final class NativeWeatherAudio {
    var active=false
    func thunder(durationTicks:Int,serial:Int){}
    func step(milliseconds:Double,outdoors:Bool,rainSheltered:Bool = false,altitude:Double,rain:Double,wind:Double,sand:Double,random:()->Double){}
}

@main enum OriginalWindGate {
    static var checks=0
    static func check(_ condition:Bool,_ message:String) {checks += 1;precondition(condition,message)}
    static func near(_ a:Double,_ b:Double,_ message:String) {check(a.isFinite && abs(a-b)<1e-10,message+": \(a) vs \(b)")}
    static func main() throws {
        let doc=try JSONSerialization.jsonObject(with:Data(contentsOf:URL(fileURLWithPath:CommandLine.arguments[1]))) as! [String:Any]
        let tables=doc["tables"] as! [String:Any],gusts=tables["gusts"] as! [Double],directions=tables["directions"] as! [Double]
        let cases=doc["cases"] as! [[String:Any]]
        for row in cases {
            let actual=NativeWeatherParticles.sampleOriginalWind(milliseconds:row["time"] as! Double,strength:row["strength"] as! Double,gusts:gusts,directions:directions)
            let expected=row["expected"] as! [Double]
            for axis in 0..<3 {near(actual[axis],expected[axis],"PC wind sample \(row["time"]!) axis\(axis)")}
        }
        var authored=tables
        var wind=[Double](repeating:0,count:23);wind[1]=0.8;authored["wind"]=wind
        let weather=try NativeWeatherParticles(data:JSONSerialization.data(withJSONObject:authored))
        func frame(_ delta:Float,_ kind:Int)->NativeWeatherParticles.Snapshot {
            weather.update(delta:delta,camera:SIMD3(0,0,10),forward:SIMD3(0,1,0),cameraRight:SIMD3(1,0,0),cameraUp:SIMD3(0,0,1),
                weatherFrom:kind,weatherTo:kind,blend:1,skyTop:.zero,outdoors:false,textured:false,random:{0.5})!
        }
        let first=frame(0.01,1)
        check(simd_length(weather.originalWindDirection)>0,"Wind waited for a 30Hz particle tick")
        let calm=frame(0.02,0)
        check(weather.originalWindDirection == .zero && calm.windVector == .zero && calm.wind==0,"Previous wind survived transition to calm")
        for _ in 0..<120 {_ = frame(1/60,0)}
        let restored=frame(0.01,1)
        check(restored.clock>first.clock+2,"Calm weather froze the shared wind clock")
        let sampled=NativeWeatherParticles.sampleOriginalWind(milliseconds:Double(restored.clock)*1000,strength:0.8,gusts:gusts,directions:directions)
        check(simd_distance(sampled,weather.originalWindDirection)<1e-6,"Resumed wind used a stale clock phase")
        for axis in 0..<3 {check(abs(Double(restored.windVector[axis])-weather.originalWindDirection[axis])<1e-6,"Visual/GTA wind conversion differs")}
        check(!weather.useOriginalWind(wind:wind,gusts:nil,directions:nil),"Missing original gust data was synthesized")
        check(!weather.isLoaded && weather.originalWindDirection == .zero,"Missing table retained another world's wind")
        check(weather.useOriginalWind(wind:wind,gusts:gusts,directions:directions),"Complete compatible original table rejected")
        check(NativeWeatherParticles.sampleOriginalWind(milliseconds:.nan,strength:1,gusts:gusts,directions:directions) == .zero,"Invalid clock reached wind indices")
        var stormTables=authored,stormWind=wind;stormWind[8]=0.8;stormTables["wind"]=stormWind
        let openStorm=try NativeWeatherParticles(data:JSONSerialization.data(withJSONObject:stormTables))
        let shelteredStorm=try NativeWeatherParticles(data:JSONSerialization.data(withJSONObject:stormTables))
        func stormFrame(_ owner:NativeWeatherParticles,sheltered:Bool)->NativeWeatherParticles.Snapshot {
            owner.update(delta:1/30,camera:SIMD3(0,0,10),forward:SIMD3(0,1,0),cameraRight:SIMD3(1,0,0),cameraUp:SIMD3(0,0,1),
                weatherFrom:8,weatherTo:8,blend:0,skyTop:.zero,outdoors:true,rainSheltered:sheltered,textured:false,random:{0.99})!
        }
        var openFrame=stormFrame(openStorm,sheltered:false),shelteredFrame=stormFrame(shelteredStorm,sheltered:true)
        for _ in 1..<120 {openFrame=stormFrame(openStorm,sheltered:false);shelteredFrame=stormFrame(shelteredStorm,sheltered:true)}
        check(shelteredFrame.lines.isEmpty,"Rain streaks were spawned inside an original shelter")
        check(shelteredFrame.streaks==openFrame.streaks && shelteredFrame.streaks>0,"Shelter reset global rain strength")
        check(shelteredFrame.rain==openFrame.rain && shelteredFrame.windVector==openFrame.windVector,"Shelter changed global rain/wind or its clock")
        let leaving=stormFrame(shelteredStorm,sheltered:false)
        check(leaving.lines.count==32 && leaving.streaks>=shelteredFrame.streaks,"Leaving shelter did not resume the retained rain strength")
        if CommandLine.arguments.count>2 {
            let bytes=try Data(contentsOf:URL(fileURLWithPath:CommandLine.arguments[2]))
            let original=NativeOriginalWeatherTables.read(retailExecutable:bytes)!
            check(original.isValid && original.hasWindDirection,"Owner executable did not decode complete original wind")
            check(original.wind==tables["wind"] as! [Double] && original.gusts==gusts && original.directions==directions,"Decoded owner tables differ from bounded original .data fixture")
            let encoded=try JSONEncoder().encode(original)
            check(try JSONDecoder().decode(NativeOriginalWeatherTables.self,from:encoded)==original,"Original wind did not survive reopen")
            var old=try JSONSerialization.jsonObject(with:encoded) as! [String:Any]
            old.removeValue(forKey:"gusts");old.removeValue(forKey:"directions")
            let legacy=try JSONDecoder().decode(NativeOriginalWeatherTables.self,from:JSONSerialization.data(withJSONObject:old))
            check(legacy.isValid && !legacy.hasWindDirection && legacy.sharesBase(with:original),"Existing original installations became invalid")
            old["gusts"]=gusts
            let partial=try JSONDecoder().decode(NativeOriginalWeatherTables.self,from:JSONSerialization.data(withJSONObject:old))
            check(!partial.isValid,"Partial original wind profile accepted")
            var corrupt=original;var changed=gusts;changed[0]=Double(Float(changed[0]).nextUp);corrupt.gusts=changed
            check(!corrupt.isValid,"Changed original wind profile accepted")
        }
        print("PASS original wind: \(cases.count) independent samples, \(checks) numeric/clock/transition checks; owner executable=\(CommandLine.arguments.count>2); no retail/renderer/audio claim")
    }
}
