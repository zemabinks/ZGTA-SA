// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import simd
var checks=0
func check(_ value:Bool,_ label:String){checks+=1;precondition(value,label)}
final class NativeRegionalWeather {
 struct State:Equatable {let from:Int,to:Int;let blend:Float}
 var isLoaded=true,calls=0
 let result=State(from:3,to:9,blend:0.25)
 func pick(automatic:Bool,epochMilliseconds:Double,position:SIMD2<Float>,manualFrom:Int,manualTo:Int,manualBlend:Float,delta:Float)->State {calls+=1;return result}
}
final class OfflineClock {
 var calls=0
 func sample(hour:Float,camera:SIMD3<Float>)->NativeRegionalWeather.State {calls+=1;return .init(from:1,to:2,blend:0.75)}
}
final class Renderer {
 var legacyWeatherOverride:Int?,installedOffline=false,automaticWeather=true,returningToRegionalWeather=false
 var weatherClockShiftMilliseconds=0.0,weatherFrom=10,weatherTo=10,manualWeatherSelection=10
 let regionalWeather=NativeRegionalWeather()
 var originalWeatherClock:OfflineClock?=OfflineClock()
 var dayShift=0.0,dayHold:Double?,manualCalls=0,originalSiteCalls=0
 func setWeather(_ id:Int){manualCalls+=1}
 func setWeatherOverride(_ id:Int?){originalSiteCalls+=1}
 // ACTUAL_SETTER
 func selection(hour:Float=12,eye:SIMD3<Float> = .zero,manualBlend:Float=0.5,delta:Float=1/60)->NativeRegionalWeather.State {
  // ACTUAL_SELECTION
  return weather
 }
}
final class Network {
 var legacy:NSObject?,usesOriginalWorldProtocol=false
 var onEnvironment:((Int?,Double?,Double?)->Void)?
}
final class Controller {
 let network=Network()
 var renderer:Renderer?=Renderer()
 func bind(){
  // ACTUAL_CONTROLLER_BINDING
 }
}
let renderer=Renderer()
check(renderer.selection()==renderer.regionalWeather.result,"Nonlegacy weather owner changed")
let regionalCalls=renderer.regionalWeather.calls
for automatic in [false,true] {for offline in [false,true] {
 renderer.automaticWeather=automatic;renderer.installedOffline=offline
 for id in 0..<23 {
  renderer.setLegacyWeather(id)
  check(renderer.selection() == .init(from:id,to:id,blend:0),"Server weather blended with local or offline weather")
  check(renderer.automaticWeather==automatic && renderer.manualWeatherSelection==10 && renderer.weatherFrom==10 && renderer.weatherTo==10,"Server weather changed a local preference")
 }
}}
check(renderer.regionalWeather.calls==regionalCalls && renderer.originalWeatherClock!.calls==0,"Server override advanced a local weather owner")
for invalid in [-1,23,255] {renderer.setLegacyWeather(invalid);check(renderer.legacyWeatherOverride==22,"Unsupported table identity corrupted the last valid server weather")}
renderer.installedOffline=true;renderer.automaticWeather=false;renderer.setLegacyWeather(nil)
check(renderer.selection() == .init(from:1,to:2,blend:0.75),"Clearing override did not restore the offline clock")
check(renderer.originalWeatherClock!.calls==1,"Offline owner advanced during server weather")
renderer.installedOffline=false
check(renderer.selection()==renderer.regionalWeather.result,"Clearing override did not restore the regional owner")
let legacy=Controller();legacy.network.legacy=NSObject();legacy.bind()
legacy.network.onEnvironment?(8,123,456)
check(legacy.renderer!.legacyWeatherOverride==8 && legacy.renderer!.originalSiteCalls==0 && legacy.renderer!.manualCalls==0,"Legacy UIKit callback used a local/site preference owner")
check(legacy.renderer!.dayShift==123 && legacy.renderer!.dayHold==456,"Weather binding lost the independent server clock")
check(legacy.renderer!.automaticWeather && legacy.renderer!.manualWeatherSelection==10,"Legacy callback altered saved preference state")
let site=Controller();site.network.usesOriginalWorldProtocol=true;site.bind();site.network.onEnvironment?(16,nil,nil)
check(site.renderer!.originalSiteCalls==1 && site.renderer!.legacyWeatherOverride==nil,"Original site borrowed the legacy weather owner")
let independent=Controller();independent.bind();independent.network.onEnvironment?(4,nil,nil)
check(independent.renderer!.manualCalls==1 && independent.renderer!.legacyWeatherOverride==nil,"Independent destination borrowed the legacy weather owner")
print("PASS \(checks) literal server-weather/context/preference-owner checks; authored boundaries, no App or retail claim")
