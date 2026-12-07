// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import simd

// Authored positions and capability boundaries around literal controller
// source. These spies do not stand in for real UIKit or server consent.
enum NativeAmbientTrafficScene {
    struct Frame {let id:Int;let body:Body;struct Body {let position:SIMD3<Double>}}
}
struct RemoteVehicle {
    var id = "registered"; let position: SIMD3<Float>; var eligible = true; var code = "400.0.0."
    var freeSeat: Int? = 1, legacyLocked: Bool?, driverID: String?
}
enum NativeOriginalCarPhysics {
    // ACTUAL_REMOTE_CONTROL_CLASSIFIER
}
final class Network {
    struct Player { var vehicleID: String? }
    var canRequestTrafficVehicle=false;var orderedVehicles:[RemoteVehicle]=[]
    var health=100, pendingVehicleEntry:Int?, orderedPlayers:[Player]=[], requests:[Int]=[]
    func requestEnter(_ vehicle: RemoteVehicle, seat: Int = 0) -> Bool { requests.append(seat); return true }
}
final class NativeWorldRenderer {
    var wearingJetpack=false
    var position=SIMD3<Float>.zero
    var presentedAmbientTraffic:[NativeAmbientTrafficScene.Frame]=[]
    var stoppedAmbientTrafficForEntry: NativeAmbientTrafficScene.Frame?
    var offlineDriverDoorClear = true
    func prepareOfflineDriverEntry(_ vehicle: RemoteVehicle) -> Bool { offlineDriverDoorClear }
    func predictedVehicle(_ vehicle: RemoteVehicle) -> RemoteVehicle { vehicle }
    func registeredVehicleReadyForEntry(_ vehicle: RemoteVehicle) -> Bool { vehicle.eligible }
    func availablePassengerSeat(vehicle: RemoteVehicle) -> Int? { vehicle.freeSeat }
    // This visibility gate is already at the door; the walking motor and
    // original-resource target are covered by the focused approach gates.
    var cameraHeading:Float=0,doorSide = -1,doorTargets:[Int:SIMD3<Float>]=[:],requestedSides:[Int?]=[]
    func vehicleEntryDoor(_ vehicle:RemoteVehicle,seat:Int,side:Int? = nil)->NativeVehicleDoorApproach.Door? {
        requestedSides.append(side)
        return .init(feet:doorTargets[seat] ?? position,side:side ?? doorSide)
    }
    func cancelWeaponInput(){}
}
final class Button {var isHidden=false}
final class Harness {
    let network=Network();var renderer:NativeWorldRenderer?=NativeWorldRenderer();let vehicleButton=Button()
    var offlineCar: RemoteVehicle?
    enum Destination { case offline, multiplayer }
    var installedWorld: Destination?
    var registeredCars: [RemoteVehicle] { offlineCar.map { [$0] } ?? network.orderedVehicles }
    struct Bindings { var passengerEntry = true }
    struct Approach { var pending: Int? }
    struct Status { var text = "" }
    var acceptsHeldInput=true, currentVehicle:RemoteVehicle?, bindingContext=Bindings(), trafficVehicleEntry=Approach(), status=Status()
    var vehicleDoorApproach=NativeVehicleDoorApproach()
    func vehicleModelType(_ car:RemoteVehicle)->String {"car"}
    func setAiming(_ value:Bool){}
    func enterAsDriver(_ vehicle:RemoteVehicle) { currentVehicle=vehicle }
    // ACTUAL_PASSENGER_REQUEST
    // ACTUAL_TRAFFIC_CANDIDATE
    // ACTUAL_REGISTERED_CANDIDATE
    func update(climbing:Bool=false,dropping:Bool=false,special:Bool=false){
        let renderer=renderer!
        // ACTUAL_VISIBILITY
    }
}
@main enum VisibilityTests {
    static var checks=0
    static func check(_ value:Bool,_ text:String){checks+=1;if !value{fputs("FAIL "+text+"\n",stderr);exit(1)}}
    static func frame(_ id:Int,_ position:SIMD3<Double>)->NativeAmbientTrafficScene.Frame{.init(id:id,body:.init(position:position))}
    static func main(){
        let h=Harness();h.update();check(h.vehicleButton.isHidden,"Empty foot context exposes a vehicle")
        if VERIFY_MELEE_CONTEXT {
            h.update(special:true);check(!h.vehicleButton.isHidden,"Available targeted melee action lost the shared touch control")
            h.update();check(h.vehicleButton.isHidden,"Released melee target left an unavailable vehicle action")
        }
        h.network.orderedVehicles=[.init(position:SIMD3(2,0,0))];h.update();check(!h.vehicleButton.isHidden,"Existing registered entry disappeared")
        #if EXPLICIT_PASSENGER_ENTRY
        h.network.orderedVehicles.append(.init(id:"full",position:SIMD3(1,0,0),freeSeat:nil))
        check(h.nearestRegisteredVehicleForEntry(using:h.renderer!)?.id=="full","Driver entry skipped the closest valid car")
        check(h.nearestRegisteredVehicleForEntry(using:h.renderer!,passengerOnly:true)?.id=="registered","Passenger choice selected a full car")
        h.enterAsPassenger()
        h.requestRegisteredVehicle(h.network.orderedVehicles.first)
        check(h.network.requests == [1,0],"A passenger request on an empty vehicle took the driver's seat or changed ordinary entry")
        h.network.orderedVehicles[0].legacyLocked=true
        h.enterAsPassenger(); check(h.network.requests == [1,0] && h.status.text == "VEHICLE LOCKED","Locked vehicle accepted passenger entry")
        h.network.orderedVehicles[0].legacyLocked=false; h.network.pendingVehicleEntry=1
        h.enterAsPassenger(); check(h.network.requests == [1,0],"Duplicate entry while waiting")
        h.network.pendingVehicleEntry=nil
        #if ORIGINAL_DOOR_APPROACH
        let race=Harness();race.installedWorld = .multiplayer
        race.network.orderedVehicles=[.init(position:.zero)]
        race.renderer!.doorTargets=[0:SIMD3(2,0,0),1:SIMD3(0,2,0)]
        race.requestRegisteredVehicle(race.network.orderedVehicles[0])
        check(race.network.requests.isEmpty && race.vehicleDoorApproach.pending?.seat==0,"Approach acquired the driver seat before walking")
        race.renderer!.doorSide=1
        let moving=race.advanceVehicleDoorApproach(delta:0.1,allowed:true,interrupted:false)
        check(moving != nil && race.renderer!.requestedSides.last! == -1,"Approach changed sides while crossing the vehicle centre line")
        race.renderer!.position=SIMD3(2,0,0)
        race.network.orderedVehicles[0].driverID="other-player"
        _=race.advanceVehicleDoorApproach(delta:0.1,allowed:true,interrupted:false)
        check(race.network.requests.isEmpty && race.vehicleDoorApproach.pending?.seat==1,"Changed driver ownership skipped walking to the passenger door")
        race.renderer!.position=SIMD3(0,2,0)
        _=race.advanceVehicleDoorApproach(delta:0.1,allowed:true,interrupted:false)
        check(race.network.requests==[1] && race.vehicleDoorApproach.pending==nil,"Revalidated passenger door did not use the normal server request")
        let cancelled=Harness();cancelled.installedWorld = .multiplayer
        cancelled.network.orderedVehicles=[.init(position:.zero)];cancelled.renderer!.doorTargets=[0:SIMD3(2,0,0)]
        cancelled.requestRegisteredVehicle(cancelled.network.orderedVehicles[0])
        _=cancelled.advanceVehicleDoorApproach(delta:0.1,allowed:true,interrupted:true)
        check(cancelled.network.requests.isEmpty && cancelled.vehicleDoorApproach.pending==nil,"Player interruption still requested the seat")
        #endif
        #endif
        h.network.orderedVehicles=[];h.network.canRequestTrafficVehicle=true
        h.renderer!.presentedAmbientTraffic=[frame(17,SIMD3(2,0,0))];h.update()
        check(!h.vehicleButton.isHidden,"Traffic-only foot target has no touch entry control")
        check(h.nearbyTrafficVehicleForEntry?.id==17,"Displayed traffic target cannot reach the action selector")
        h.network.canRequestTrafficVehicle=false;h.update();check(h.vehicleButton.isHidden,"Unsupported/revoked traffic capability exposes an action")
        check(h.nearbyTrafficVehicleForEntry==nil,"Unsupported traffic reaches the tap selector")
        h.network.canRequestTrafficVehicle=true
        for (gap,visible) in [(0.0,true),(7.999,true),(8.0,true),(8.001,false),(20.0,false)]{
            h.renderer!.presentedAmbientTraffic=[frame(17,SIMD3(gap,0,0))];h.update();check(h.vehicleButton.isHidden != visible,"Traffic reach boundary disagrees with touch action")
        }
        h.renderer!.position=SIMD3(100,200,5);h.renderer!.presentedAmbientTraffic=[frame(80,SIMD3(102,200,5)),frame(2,SIMD3(101,200,5))];h.update()
        check(!h.vehicleButton.isHidden&&h.nearbyTrafficVehicleForEntry?.id==2,"Candidate is not the nearest actual world-space car")
        h.renderer!.presentedAmbientTraffic=[frame(10,SIMD3(.nan,0,0)),frame(11,SIMD3(100,200,6))];h.update()
        check(h.nearbyTrafficVehicleForEntry?.id==11,"Invalid candidate hid a valid nearby traffic car")
        h.renderer!.presentedAmbientTraffic=[frame(10,SIMD3(.infinity,0,0))];h.update();check(h.vehicleButton.isHidden,"Nonfinite traffic exposes an action")
        for enabled in [false,true]{
            h.network.canRequestTrafficVehicle=enabled;h.renderer!.presentedAmbientTraffic=[]
            h.update(climbing:true);check(!h.vehicleButton.isHidden,"Climb release lost its existing control")
            h.update(dropping:true);check(!h.vehicleButton.isHidden,"Jetpack removal lost its existing control")
        }
        h.network.canRequestTrafficVehicle=false;h.network.orderedVehicles=[.init(position:SIMD3(100,200,7))];h.update();check(!h.vehicleButton.isHidden,"Traffic capability broke ordinary registered entry")
        if VERIFY_REMOTE_CONTROL_FILTER {
            h.network.orderedVehicles=[.init(position:SIMD3(100,200,7),code:"441.0.0.")]
            h.update()
            check(h.vehicleButton.isHidden,"Remote-controlled model exposed a normal vehicle entry")
        }
        if VERIFY_INSTALLED_FILTER {
            h.installedWorld = .offline
            h.renderer!.stoppedAmbientTrafficForEntry = frame(17, SIMD3(101,200,5))
            h.update()
            check(h.nearbyTrafficVehicleForEntry?.id == 17 && !h.vehicleButton.isHidden,
                  "A stopped offline traffic target was hidden without network permission")
            h.renderer!.stoppedAmbientTrafficForEntry = nil
            #if EXPLICIT_PASSENGER_ENTRY
            let offlineExample = RemoteVehicle(position: h.renderer!.position)
            h.renderer!.offlineDriverDoorClear = false
            h.requestRegisteredVehicle(offlineExample)
            check(h.currentVehicle == nil, "A blocked offline driver door transferred the vehicle")
            h.renderer!.offlineDriverDoorClear = true
            h.requestRegisteredVehicle(offlineExample)
            check(h.currentVehicle?.id == offlineExample.id, "A clear offline driver door lost the entry path")
            h.currentVehicle = nil
            #endif
            h.renderer!.wearingJetpack = true
            h.network.orderedVehicles = [.init(position:h.renderer!.position)]
            h.update();check(h.vehicleButton.isHidden,"Nearby vehicle exposed an unavailable enter action while wearing the pack")
            h.update(dropping:true);check(!h.vehicleButton.isHidden,"Grounded offline drop control is hidden")
            h.renderer!.wearingJetpack = false
            h.installedWorld = .multiplayer
            h.network.orderedVehicles = [.init(position: SIMD3(100,200,7), eligible: false)]
            h.update()
            check(h.vehicleButton.isHidden, "An unsupported installed car exposed entry")
            h.network.orderedVehicles.append(.init(position: SIMD3(100,200,9)))
            h.update()
            check(!h.vehicleButton.isHidden, "The nearer unsupported car hid a usable one")
        }
        h.network.orderedVehicles=[]
        h.offlineCar = .init(position:SIMD3(100,200,7))
        h.update()
        check(!h.vehicleButton.isHidden,"An installed offline car did not expose its entry control")
        h.offlineCar = .init(position:SIMD3(120,200,7))
        h.update()
        check(h.vehicleButton.isHidden,"Distant offline car exposed the entry control")
        h.renderer=nil;check(h.nearbyTrafficVehicleForEntry==nil,"Missing scene retained a traffic action")
        print("PASS native traffic touch visibility \(checks) checks; literal controller source and authored boundaries, not UIKit, server entry or retail acceptance")
    }
}
