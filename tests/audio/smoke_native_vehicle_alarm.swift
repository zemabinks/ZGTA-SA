// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import simd

@main enum VehicleAlarmTests {
 static func check(_ value:Bool,_ message:String){precondition(value,message)}
 static func car(_ id:String,_ x:Float=3,alarm:Bool?=true)->RemoteVehicle {
  var value=RemoteVehicle(row:[id,"Vehicle","411.1.1.0.",x,4,5,0,0,0,1000])!
  value.legacyAlarm=alarm
  return value
 }
 static func main() {
  let controller=NativeVehicleAlarmController()
  for (time,horn) in [(0.0,false),(374,false),(375,false),(376,true),(750,true),(751,false),(1126,false),(1127,true)] {
   check(controller.update(active:["car"],milliseconds:time)["car"]==horn,"Original alarm horn-counter boundary at \(time) ms")
  }
  check(controller.update(active:["car","other"],milliseconds:1128)["other"]==false,"New alarm borrowed another car's phase")
  _=controller.update(active:[],milliseconds:1200)
  check(controller.update(active:["car"],milliseconds:1201)["car"]==false,"Reused vehicle ID retained its alarm")
  check(controller.update(active:["car"],milliseconds:4)["car"]==false,"Reversed clock kept a future alarm deadline")
  check(controller.update(active:["car"],milliseconds:.nan).isEmpty,"Invalid alarm clock was accepted")
  for (time,lit) in [(0.0,false),(255,false),(256,true),(511,true),(512,false),(768,true)] {
   check(NativeVehicleAlarmController.lights(alarm:true,health:1000,milliseconds:time)==lit,"Original alarm lamp bit at \(time) ms")
  }
  check(NativeVehicleAlarmController.lights(alarm:nil,health:1000,milliseconds:300)==nil,"Ordinary lamp behavior acquired an override")
  check(NativeVehicleAlarmController.lights(alarm:true,health:0,milliseconds:300)==nil,"Wrecked car kept an alarm light override")
  for rate in [15,30,60,120] {
   let clock=NativeVehicleAlarmController()
   _=clock.update(active:["frame"],milliseconds:0)
   let before=Double(Int(375.0*Double(rate)/1000))*1000/Double(rate)
   check(clock.update(active:["frame"],milliseconds:before)["frame"]==false,"Alarm started early at \(rate) Hz")
   check(clock.update(active:["frame"],milliseconds:before+1000/Double(rate))["frame"]==true,"Alarm missed next display sample at \(rate) Hz")
  }
  let audio=Audio();var vehicle=car("owned")
  Clock.processInfo.systemUptime=0
  audio.updateVehicleAlarms([vehicle],ear:.zero)
  check(audio.plans["alarm:owned"]!.layers.isEmpty,"Alarm horn started without the quiet half-interval")
  Clock.processInfo.systemUptime=0.4
  audio.updateVehicleAlarms([vehicle],ear:.zero)
  let layer=audio.plans["alarm:owned"]!.layers.first!
  check(layer.name=="horn" && layer.sound=="74_3" && layer.rate==1.25 && !layer.requiresEngine,"Alarm lost the model's original horn route")
  check(audio.positions["alarm:owned"]==SIMD3(3,5,-4),"Alarm location bypassed GTA-to-audio coordinates")
  vehicle.legacyAlarm=false
  audio.updateVehicleAlarms([vehicle],ear:.zero)
  check(audio.vehicleLoops.cleared.contains("alarm:owned") && audio.soundingVehicleAlarms.isEmpty,"Alarm-off left its voice playing")
  vehicle.legacyAlarm=true;vehicle.health=0
  audio.updateVehicleAlarms([vehicle],ear:.zero)
  check(audio.soundingVehicleAlarms.isEmpty,"Wrecked vehicle sounded an alarm")
  vehicle.health=1000;vehicle.legacySiren=(true,1);vehicle.legacySirenInstalled=true
  audio.updateVehicleAlarms([vehicle],ear:.zero)
  check(audio.soundingVehicleAlarms.isEmpty,"Emergency siren mixed an alarm horn")
  let candidates=(1...6).reversed().map{car(String($0),Float($0))}
  var missing=car("unsupported",0);missing=RemoteVehicle(row:[missing.id,"Missing horn","400.1.1.0.",0,0,0,0])!;missing.legacyAlarm=true
  audio.updateVehicleAlarms([missing]+candidates,ear:.zero)
  check(audio.soundingVehicleAlarms==Set((1...4).map{"alarm:\($0)"}),"Nearest available model voices did not respect their budget")
  audio.updateVehicleAlarms([],ear:.zero)
  check(audio.soundingVehicleAlarms.isEmpty && (1...4).allSatisfy{audio.vehicleLoops.cleared.contains("alarm:\($0)")},"Stream removal retained alarm voices")
  print("PASS vehicle alarm cadence, lamp timing, voice routing, distance selection, stop, wreck and stream removal")
 }
}
