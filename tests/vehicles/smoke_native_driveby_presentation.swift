// SPDX-License-Identifier: AGPL-3.0-only
// Type-only app/section boundaries; selected production helper is unchanged.
enum UIApplication {
    enum State {case active,inactive}
    struct Application {var applicationState=State.active}
    static var shared=Application()
}
struct ViewBoundary {var window:Int?=1}
struct KindBoundary {var kind="car"}
struct PhysicsBoundary {var configuration=KindBoundary()}
struct CarBoundary {var physics:PhysicsBoundary?=PhysicsBoundary()}
struct SectionBoundary {var roadCars=["411":CarBoundary()]}
struct WeaponBoundary {var use="gun"}
final class Owner {
    var skeletalLibrary:TestLibrary?=testLibrary
    var installedSection:SectionBoundary?=SectionBoundary()
    var footWeaponDefinitions=[28:WeaponBoundary()]
    var remoteDriveByAnimations=[String:(ObjectIdentifier,NativeDriveByAnimation)]()
    var remoteDriverDriveByAnimations=[String:(ObjectIdentifier,NativeDriverDriveByAnimation)]()
    var view=ViewBoundary()
    // ACTUAL_RENDERER_HELPER
    func sample(_ player:RemotePlayer,_ definition:NativeRiderDefinitions.Definition,_ at:Double,inside:Bool=true)->NativeDriveByAnimation.Frame {
        remotePassengerCombatFrame(player,definition:definition,model:"411",heading:0,identity:"vehicle:1:seat:1",inside:inside,at:at)
    }
    func driver(_ player:RemotePlayer,_ definition:NativeRiderDefinitions.Definition,_ at:Double,inside:Bool=true)->NativeDriveByAnimation.Frame {
        remoteDriverCombatFrame(player,definition:definition,model:"411",identity:"vehicle:1:driver",inside:inside,at:at)
    }
}
var checks=0
func check(_ value:Bool,_ message:String){checks+=1;precondition(value,message)}
let definitions=try JSONDecoder().decode(NativeRiderDefinitions.self,from:Data("""
{"models":{"411":{"model":"411","astride":false,"clips":{},"seats":[
{"at":[0,0,0],"side":-1,"rear":false,"opens":true},
{"at":[0,0,0],"side":1,"rear":false,"opens":true}],"origin":0}}}
""".utf8))
let definition=definitions.models["411"]!
var player=RemotePlayer(id:"22",name:"DriveBy",position:.zero,code:"s7",heading:0,pitch:0,roll:0,speed:0,steer:0,skin:7,animation:"",animationStarted:0,weapon:28,vehicleID:nil)
player.ridingVehicleID="1";player.ridingSeat=1;player.legacyDriveBy=true
player.legacyCameraMode=55;player.legacyCameraFront=SIMD3(1,0,0);player.legacyVehicleWeaponReady=true;player.legacyPassengerEpoch=1
let owner=Owner()
check(owner.sample(player,definition,0).samples.isEmpty,"A new passenger consumed historical display time")
let aimed=owner.sample(player,definition,0.25)
check(aimed.samples.last?.clip=="drivebys/gang_drivebyrhs" && aimed.samples.last?.weight==1,"Original road-passenger aim pose was not admitted")
player.legacyVehicleKeys=4
check(owner.sample(player,definition,0.4).shots==0,"Remote pose cadence manufactured an authoritative shot")
player.legacyPassengerEpoch=2
check(owner.sample(player,definition,0.41).samples.isEmpty,"A replacement passenger epoch retained an old animation")
_ = owner.sample(player,definition,0.7)
player.legacyCuffed=true
check(owner.sample(player,definition,0.71).samples.isEmpty,"A cuffed passenger retained a firing pose")
player.legacyCuffed=false;player.life=0
check(owner.sample(player,definition,0.72).samples.isEmpty,"A dead passenger retained a firing pose")
player.life=100;player.ridingSeat=0
check(owner.sample(player,definition,0.73).samples.isEmpty && owner.remoteDriveByAnimations.isEmpty,"Driver/invalid seat acquired passenger pose ownership")
player.ridingSeat=1
check(owner.sample(player,definition,0.74,inside:false).samples.isEmpty,"Boarding/exit task acquired a shooting pose")
_ = owner.sample(player,definition,0.75);_ = owner.sample(player,definition,1)
player.legacyCameraMode=53
check(owner.sample(player,definition,1.3).samples.isEmpty,"Foot camera mode retained a drive-by pose")
player.legacyCameraMode=55;owner.skeletalLibrary=nil
check(owner.sample(player,definition,1.31).samples.isEmpty && owner.remoteDriveByAnimations.isEmpty,"Missing/replaced library retained a pose owner")
owner.skeletalLibrary=testLibrary
owner.installedSection?.roadCars["411"]?.physics?.configuration.kind="plane"
check(owner.sample(player,definition,1.32).samples.isEmpty,"An unsupported vehicle family acquired a road drive-by pose")
owner.installedSection?.roadCars["411"]?.physics?.configuration.kind="bike"
var bike=definition;bike.astride=true;bike.astrideKind="bikes";bike.seats[1].side=0
_ = owner.sample(player,bike,2)
let bikeAim=owner.sample(player,bike,2.25)
check(bikeAim.samples.last?.clip=="bike_dbz/pass_driveby_rhs","Actual centerline motorcycle passenger lost its original pose")
owner.installedSection?.roadCars["411"]?.physics?.configuration.kind="car"
var restricted=definition;restricted.originalVehicleAnimationGroup=14
check(owner.sample(player,restricted,2.3).samples.isEmpty,"A handling-restricted vehicle retained driveby pose")
restricted.originalVehicleAnimationGroup=13
_ = owner.sample(player,restricted,2.4)
check(!owner.sample(player,restricted,2.65).samples.isEmpty,"Original van front passenger was rejected")
restricted.seats.append(restricted.seats[1]);player.ridingSeat=2
check(owner.sample(player,restricted,2.7).samples.isEmpty,"Original van rear passenger leaned out")
let originalSeats=[SIMD3<Float>(-0.5,0.2,0),SIMD3(0.5,0.2,0),SIMD3(-0.5,-0.5,0),SIMD3(0.5,-0.5,0)]
let builtVan=NativeInstalledCarRider.definition(seats:originalSeats,doors:originalSeats,origin:0,modelFlags:0,library:testLibrary,modelName:"pony",animationGroup:13)
check(builtVan?.originalVehicleAnimationGroup==13,"Native car builder discarded original handling restriction metadata")
let builtBike=NativeInstalledCarRider.twoWheeler(model:"copbike",animationGroup:"bikes",seats:[SIMD3(0,0,0),SIMD3(0,-0.5,0)],pedalled:false,origin:0,parameters:[:],library:testLibrary,originalVehicleAnimationGroup:0)
check(builtBike?.originalVehicleAnimationGroup==0 && builtBike?.seats[1].side==0,"Native motorcycle builder lost its centerline seat or handling identity")
let builtQuad=NativeInstalledCarRider.twoWheeler(model:"quad",animationGroup:"quad",seats:[SIMD3(0,0,0),SIMD3(0,-0.5,0)],pedalled:false,origin:0,parameters:[:],library:testLibrary,originalVehicleAnimationGroup:0)
check(builtQuad?.seats[1].side==0,"Native quad builder lost its original passenger seat")
player.ridingSeat=1
if let builtQuad {
    _ = owner.sample(player,builtQuad,3)
    check(owner.sample(player,builtQuad,3.25).samples.last?.clip=="quad_dbz/pass_driveby_rhs","Actual quad passenger lost its original centerline drive-by pose")
}else{preconditionFailure("Original quad rider resources missing")}
let driverDefinition=NativeInstalledCarRider.definition(seats:Array(originalSeats.prefix(2)),doors:Array(originalSeats.prefix(2)),origin:0,modelFlags:4,library:testLibrary,modelName:"infernus",animationGroup:1)!
func driverPlayer(weapon:Int=28)->RemotePlayer {
    var row=RemotePlayer(id:"22",name:"Driver",position:.zero,code:"411.1.1.0",heading:0,pitch:0,roll:0,
        speed:0,steer:0,skin:7,animation:"",animationStarted:0,weapon:weapon,vehicleID:"1")
    row.legacyVehicleKeys=256;row.legacyDriverEpoch=1;return row
}
var driver=driverPlayer()
check(owner.driver(driver,driverDefinition,4).samples.isEmpty,"A new remote driver consumed historical time")
var driverFrame=NativeDriveByAnimation.Frame()
for n in 1...4 {driverFrame=owner.driver(driver,driverDefinition,4+Double(n)*0.25)}
check(driverFrame.samples.last?.clip=="ped/drivebyl_l" && driverFrame.samples.last?.weight==1,"Remote low-car driver did not use its original PED left pose")
driver.legacyVehicleKeys=64|4
for n in 1...4 {driverFrame=owner.driver(driver,driverDefinition,5+Double(n)*0.25)}
check(driverFrame.samples.last?.clip=="ped/drivebyl_r" && driverFrame.shots==0,"Remote driver used a passenger clip or manufactured authoritative bullets")
driver.legacyVehicleKeys=0
check(owner.driver(driver,driverDefinition,6.2).samples.isEmpty,"Released in-car look keys retained driver aim")
for keys:UInt16 in [4,512,256|64,512|256] {
    driver.legacyVehicleKeys=keys
    check(owner.driver(driver,driverDefinition,6.4).samples.isEmpty,"Fire-only, rear or ambiguous look acquired a side pose")
}
driver.legacyVehicleKeys=256;driver.legacyDriverEpoch=2
check(owner.driver(driver,driverDefinition,6.5).samples.isEmpty,"Replacement driver epoch inherited old aim")
check(owner.driver(driver,driverDefinition,6.7,inside:false).samples.isEmpty,"Boarding/exit acquired remote driver aim")
driver.life=0
check(owner.driver(driver,driverDefinition,6.8).samples.isEmpty,"Dead remote driver retained a weapon pose")
driver.life=100
check(owner.driver(driverPlayer(weapon:24),driverDefinition,6.9).samples.isEmpty,"Unsupported driver weapon acquired SMG pose")
driver.ridingVehicleID="1"
check(owner.driver(driver,driverDefinition,7).samples.isEmpty && owner.remoteDriverDriveByAnimations.isEmpty,"Passenger identity inherited driver aim ownership")
print("PASS \(checks) literal renderer driver/passenger pose, resource, role, camera and shot-authority controls")
