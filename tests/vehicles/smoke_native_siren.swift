// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

@main enum SirenTests {
    static var checks=0
    static func check(_ value:Bool,_ message:String){checks+=1;precondition(value,message)}
    static func main() {
        let audio=Audio()
        audio.install(["74_10"])
        check(audio.sirenModels.isEmpty,"A partial original bank enabled a missing siren")
        audio.install(["74_10","74_11"])
        for model in audio.sirenModels {
            let id=String(model)
            _=audio.vehicleHornInput(model:model,identity:id,pressed:true,milliseconds:0)
            let tapped=audio.vehicleHornInput(model:model,identity:id,pressed:false,milliseconds:80)
            check(tapped.siren && !tapped.horn,"Installed standard siren model did not toggle")
            audio.horn(model:model,active:tapped.horn,siren:tapped.siren)
            check(audio.voices["effect:vehicleSiren"]?.sample=="74_10","Standard model did not route its installed wail")
            _=audio.vehicleHornInput(model:model,identity:id,pressed:true,milliseconds:1000)
            let held=audio.vehicleHornInput(model:model,identity:id,pressed:true,milliseconds:1400)
            check(held.horn && held.siren,"Held alternate horn lost siren state")
            audio.horn(model:model,active:held.horn,siren:held.siren)
            check(audio.voices["effect:vehicleSiren"]?.sample=="74_11","Alternate siren did not select installed yelp")
        }
        for model in [411,423,432,544] {
            _=audio.vehicleHornInput(model:model,identity:"ordinary-\(model)",pressed:true,milliseconds:0)
            check(!audio.vehicleHornInput(model:model,identity:"ordinary-\(model)",pressed:false,milliseconds:80).siren,
                  "A civilian, Rhino, separate ice-cream tune or unsupported fire variant acquired the shared police siren")
        }
        let car=Car(id:"civilian",code:"411.1.1",legacySirenInstalled:true)
        var network=Network(vehicles:[car.id:car])
        func frame(_ pressed:Bool,_ time:Double)->NativeVehicleHornController.Frame {
            productionInput(audio,currentVehicle:car,network:network,pressed:pressed,at:time)
        }
        _=frame(true,2)
        let added=frame(false,2.08)
        check(added.siren,"The actual GVC call dropped a server-installed civilian siren")
        network.vehicles[car.id]?.legacySiren=(false,0)
        check(frame(false,2.1).siren,"A late natural snapshot with no command cancelled an unreported local toggle")
        audio.horn(model:411,active:false,siren:added.siren,sirenInstalled:true)
        check(audio.voices["effect:vehicleSiren"]?.sample=="74_10","Added civilian siren could not route actual installed samples")
        network.vehicles[car.id]?.legacySiren=(false,1)
        check(!frame(false,3).siren,"Fresh server OFF was replaced by the entry snapshot")
        _=frame(true,4)
        check(frame(false,4.08).siren,"A processed OFF command permanently disabled local input")
        check(frame(false,4.10).siren,"The same command was reapplied every display frame")
        network.vehicles[car.id]?.legacySiren=(false,2)
        check(!frame(false,4.2).siren,"A repeated explicit OFF command was suppressed by Boolean equality")
        network.vehicles[car.id]?.legacySiren=(true,3)
        check(frame(false,5).siren,"Server ON did not reach local native input")
        audio.hornController.cancelPress()
        check(frame(false,5.1).siren,"Focus cancellation discarded a live server siren")
        _=productionInput(audio,currentVehicle:nil,network:network,pressed:false,at:6)
        check(frame(false,7).siren,"Re-entering the current vehicle failed to apply its latest signal snapshot")
        network.vehicles[car.id]?.legacySiren=(false,4)
        let off=frame(false,8)
        audio.horn(model:411,active:off.horn,siren:off.siren,sirenInstalled:true)
        check(audio.voices["effect:vehicleSiren"]==nil,"Server OFF retained the old siren loop")
        audio.suspended=true
        audio.horn(model:596,active:false,siren:true)
        check(audio.voices.isEmpty,"Suspended application restarted a signal loop")
        print("PASS local siren registration, actual input handoff and signal routing: \(checks) checks")
    }
}
