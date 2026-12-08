// SPDX-License-Identifier: AGPL-3.0-only
// Explicit transport boundary: this inventory/clock gate must never fetch data.
struct ServerAddress {func path(_ name:String)->URL{URL(string:"http://127.0.0.1/"+name)!}}
enum NativeResourceTransport {
    static func dataTask(with url:URL,completionHandler:@escaping(Data?,URLResponse?,Error?)->Void)->URLSessionDataTask {
        preconditionFailure("Driver inventory gate attempted an HTTP resource request")
    }
}
var checks=0
func check(_ value:Bool,_ message:String){checks+=1;precondition(value,message)}
for low in [false,true] {
    let seats=[SIMD3<Float>(-0.5,0.2,0),SIMD3(0.5,0.2,0)]
    let definition=NativeInstalledCarRider.definition(seats:seats,doors:seats,origin:0,
        modelFlags:low ? 4:0,library:library,animationGroup:low ? 1:0)!
    for side in [NativeDriveByResources.Side.left,.right] {
        let expected="ped/"+(low ? "drivebyl":"driveby")+(side == .left ? "_l":"_r")
        check(NativeDriveByResources.driverClip(low:low,side:side)==expected,"Wrong original driver association")
        check(definition.clips[side == .left ? "driverDriveByLeft":"driverDriveByRight"]==expected,"Rider builder discarded original driver family")
        let length=library.duration(of:expected)!
        check(length>0 && length<0.25,"Expected original short driver clip is unavailable")
        for hz in [15,30,50,60,120,144] {
            let owner=NativeDriverDriveByAnimation(duration:library.duration(of:))
            var emitted=0,first:Double?,lastFrame=NativeDriveByAnimation.Frame()
            func step(_ at:Double,firing:Bool=true)->NativeDriveByAnimation.Frame {
                owner.update(at:at,presentationActive:true,identity:"driver:1:28",clip:expected,
                    allowed:true,aiming:true,firing:firing,ready:true) { clip,time in
                    check(clip==expected && time==length,"A driver emission used a passenger marker or wrong pose")
                    emitted+=1;if first==nil {first=at};return true
                }
            }
            _=step(0)
            for n in 1...hz*2 {lastFrame=step(Double(n)/Double(hz))}
            let count=Int(floor((2-length+1e-8)/0.07))+1
            check(emitted==count,"Driver elapsed firing cadence changed with frame rate")
            check(first!>=length && first!<=length+1/Double(hz)+1e-8,"Driver fired before aiming finished or waited for passenger blend")
            check(lastFrame.samples.last?.time==length && lastFrame.samples.last?.weight==1,"Driver did not hold the completed PED association")
            let before=emitted
            _=step(2+1/Double(hz),firing:false)
            check(emitted==before,"Released driver fire consumed ammunition")
        }
    }
}
let owner=NativeDriverDriveByAnimation(duration:{_ in 0.2})
var accepted=0
func step(_ t:Double,id:String="driver",clip:String?="ped/driveby_l",active:Bool=true,
          allowed:Bool=true,aiming:Bool=true,firing:Bool=true,ready:Bool=true)->NativeDriveByAnimation.Frame {
    owner.update(at:t,presentationActive:active,identity:id,clip:clip,allowed:allowed,
        aiming:aiming,firing:firing,ready:ready){_,_ in accepted+=1;return true}
}
_=step(0);check(step(0.19).shots==0,"Driver fired before its short aiming animation finished")
check(step(0.2).shots==1,"Completed driver aim did not authorize first shot")
let before=accepted
check(step(0.2).shots==0 && accepted==before,"A duplicate renderer pass repeated driver fire")
check(step(0.21,clip:"ped/driveby_r").shots==0,"Direction change fired through the old arm pose")
check(step(0.39,clip:"ped/driveby_r").shots==0,"Replacement aim fired before completion")
check(step(0.41,clip:"ped/driveby_r").shots==1,"Replacement driver aim never became ready")
_=step(0.43,active:false);let paused=accepted
_=step(40,active:false);check(step(40.01).shots==0 && accepted==paused,"Suspension replayed missed driver shots")
check(step(42).shots==0,"An unbounded time jump replayed driver fire")
check(step(41).shots==0,"A backwards clock replayed driver fire")
check(step(42.01,allowed:false).samples.isEmpty,"A forbidden/dead driver retained its firing pose")
check(step(43,id:"replacement").shots==0,"A replaced seat inherited completed aim")
_=step(43.2,id:"replacement",firing:false)
let release=step(43.33,id:"replacement",aiming:false)
check(release.samples.isEmpty,"Aim release did not blend the driver pose out")
let quota=NativeDriverDriveByAnimation(duration:{_ in 0.2})
var rounds=1
func limited(_ t:Double)->NativeDriveByAnimation.Frame {
    quota.update(at:t,presentationActive:true,identity:"quota",clip:"ped/driveby_l",allowed:true,
        aiming:true,firing:true,ready:true){_,_ in guard rounds>0 else{return false};rounds-=1;return true}
}
_=limited(0);check(limited(0.5).shots==1 && rounds==0,"A slow frame spent more than the accepted ammo")
check(limited(0.6).shots==0,"A rejected emission manufactured a later shot")
let missing=NativeDriverDriveByAnimation(duration:{_ in nil})
check(missing.update(at:0,presentationActive:true,identity:"missing",clip:"ped/driveby_l",allowed:true,
    aiming:true,firing:true,ready:true,emitShot:{_,_ in preconditionFailure("Missing clips emitted driver fire")}).samples.isEmpty,"Unavailable original driver clips acquired pose ownership")
// Compose the actual elapsed clock with actual inventory. A second on-foot
// cooldown used to reject otherwise valid driver emissions at slow frame rates.
let smg=NativeWeaponState.Weapon(id:28,name:"Authored SMG",model:"",range:40,capacity:50,
    interval:0.2,animation:"fixture",fireKind:"INSTANT_HIT")
let inventoryDefinition=NativeOriginalWorldArsenal.Definition(id:28,slot:4,capacity:50,kind:"INSTANT_HIT",wait:0.2,reload:0.6)
for hz in [15,30,50,60,120,144] {
    var realTime=100.0,delivered=0
    let inventory=NativeWeaponState(catalog:[smg],policy:.installedOffline,originalDefinitions:[inventoryDefinition],clock:{realTime})
    inventory.restoreOfflineRounds([(28,50,100)],selected:28)
    let driver=NativeDriverDriveByAnimation(duration:{_ in 0.2})
    for n in 0...hz*2 {
        realTime=100+Double(n)/Double(hz);inventory.tick()
        _=driver.update(at:Double(n)/Double(hz),presentationActive:true,identity:"inventory",clip:"ped/driveby_l",
            allowed:true,aiming:true,firing:true,ready:inventory.canFire){_,_ in
            guard inventory.consumeDriverAnimationShot(weapon:28) else{return false}
            delivered+=1;return true
        }
    }
    check(delivered==26 && inventory.rounds==24 && inventory.reserve==100,"On-foot inventory wait throttled the driver's independent clock")
    check(!inventory.consumeDriverAnimationShot(weapon:29) && inventory.rounds==24,"A switched driver weapon spent the current slot")
}
var time=200.0
let ordinary=NativeWeaponState(catalog:[smg],policy:.installedOffline,originalDefinitions:[inventoryDefinition],clock:{time})
ordinary.restoreOfflineRounds([(28,3,100)],selected:28)
check(ordinary.consumeAnimationShot(weapon:28) && !ordinary.canFire,"Ordinary foot firing lost its existing inventory wait")
time+=0.19;ordinary.tick();check(!ordinary.canFire,"Foot shot delay was shortened by driver support")
time+=0.02;ordinary.tick();check(ordinary.canFire,"Foot shot delay never expired")
let empty=NativeWeaponState(catalog:[smg],policy:.installedOffline,originalDefinitions:[inventoryDefinition],clock:{time})
empty.restoreOfflineRounds([(28,1,100)],selected:28)
check(empty.consumeDriverAnimationShot(weapon:28) && empty.rounds==0,"Driver last round was not consumed once")
check(!empty.consumeDriverAnimationShot(weapon:28) && empty.rounds==0,"Empty driver clip emitted another round")
check(empty.reloadOriginal() && empty.reloading,"Driver reload did not retain the deferred inventory owner")
time+=0.3;empty.tick();check(empty.rounds==0 && !empty.consumeDriverAnimationShot(weapon:28),"Reloading driver spent unavailable ammo")
time+=0.31;empty.tick();check(empty.rounds==50 && empty.reserve==50 && empty.consumeDriverAnimationShot(weapon:28),"Completed driver reload did not restore real rounds")
for policy in [NativeWeaponState.Policy.acknowledgedSelfHost,.originalWorld] {
    let other=NativeWeaponState(catalog:[smg],policy:policy,originalDefinitions:[inventoryDefinition],clock:{time})
    check(!other.consumeDriverAnimationShot(weapon:28),"Driver inventory bypassed a different destination's ownership")
}
print("PASS \(checks) original driver family, completed aim, elapsed weapon cadence, ownership, pause and ammo controls")
