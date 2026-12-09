// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

private enum Failure:Error { case failed(String) }
private var checks=0
private func require(_ value:Bool,_ message:String)throws { checks+=1;if !value {throw Failure.failed(message)} }
private func near(_ a:Double,_ b:Double,_ message:String)throws {
    try require(a.isFinite && abs(a-b)<1e-7,message+": \(a) expected \(b)")
}
private final class Owner {
    var installedPlayerMode:NativeInstalledPlayerMode?
    var stamina=NativeStamina()
    let sprintController=NativeSprintController()
    // ACTUAL_ORIGINAL_STAMINA_OWNER
    func select(_ mode:NativeInstalledPlayerMode?) { installedPlayerMode=mode;configureInstalledStamina() }
}

@main enum OriginalStaminaSmoke {
    static func main() {
        do {
            // Independent original modifier witnesses, including the live
            // owned-reference stat999 / energy3147.000244 observation.
            for (stat,cap) in [(0.0,150.0),(100.0,450.0),(999.0,3147.000244140625),(1000.0,3150.000244140625)] {
                var b=NativeStamina();try require(b.selectOriginalProfile(staminaStat:stat),"profile not selected")
                try near(b.maximum,cap,"original cap");try near(b.value,cap,"initial effort transfer")
                try require(b.take(50),"ordinary original drain rejected")
                try near(b.value,cap-50,"original drain retained browser division")
                b.restForLocomotion(ticks:50,ratio:2)
                try near(b.value,cap-42.5,"running recovery")
                b.restForLocomotion(ticks:50,ratio:0)
                try near(b.value,cap-17.5,"idle recovery")
                b.reset();try near(b.value,cap,"original reset used browser cap")
                _=b.take(0.1);b.rest(0.25)
                try near(b.value,cap+0.15,"final recovery update was incorrectly clamped")
                b.rest(50);try near(b.value,cap+0.15,"recovery continued above cap")
            }
            for schedule in [[1.0/15],[1.0/30],[1.0/60],[1.0/120],[1.0/144],[0.011,0.029,0.017,0.023]] {
                var b=NativeStamina();_=b.selectOriginalProfile(staminaStat:999)
                let c=NativeSprintController();var elapsed=0.0,index=0
                while elapsed<20 {
                    let dt=min(schedule[index % schedule.count],20-elapsed)
                    let pace=c.control(.forMode(.foot,originalPlayer:true),ticks:50*dt,tapped:false,held:true,
                        staminaLeft:b.left,take:{b.take($0)})
                    try require(pace==1,"original held sprint acquired a boost or fatigued early")
                    elapsed+=dt;index+=1
                }
                try near(b.value,2147.000244140625,"display schedule changed original effort")
            }
            var tired=NativeStamina();_=tired.selectOriginalProfile(staminaStat:999)
            try require(tired.take(10000),"last effort update rejected before clamping")
            try near(tired.value,-150,"fatigue floor");try require(!tired.take(1),"exhausted effort accepted")
            tired.rest(100);try near(tired.left,-50,"original availability inherited browser padding")
            let fresh=NativeSprintController()
            try near(fresh.control(.forMode(.foot,originalPlayer:true),ticks:1,tapped:true,held:false,
                staminaLeft:tired.left,take:{tired.take($0)}),0,"fresh sprint started before recovery")
            tired.rest(50.01)
            try near(fresh.control(.forMode(.foot,originalPlayer:true),ticks:1,tapped:true,held:false,
                staminaLeft:tired.left,take:{tired.take($0)}),1,"recovered original sprint did not resume")
            var browser=NativeStamina();_=browser.take(30)
            try near(browser.value,140,"browser drain changed");try near(browser.left,230,"browser availability changed")
            browser.rest(50);try near(browser.value,150,"browser recovery cap changed")
            let e=Owner();e.select(.classicMultiplayer);try near(e.stamina.maximum,3147.000244140625,"actual classic default")
            _=e.stamina.take(1000);let spent=e.stamina.value
            e.select(.classicMultiplayer);try near(e.stamina.value,spent,"repeated selection refilled stamina")
            e.select(.hostedMultiplayer);e.select(.classicMultiplayer)
            try near(e.stamina.value,spent,"profile transfer refilled effort")
            e.select(.offline);try near(e.stamina.maximum,450,"original offline default")
            e.stamina.reset();e.select(nil);try near(e.stamina.maximum,150,"development budget not restored")
            let before=e.stamina.value
            try require(!e.stamina.selectOriginalProfile(staminaStat:.nan),"invalid stat accepted")
            try near(e.stamina.value,before,"invalid stat corrupted budget")
            e.select(.classicMultiplayer);e.stamina.tireless=true
            _=e.stamina.take(500);try near(e.stamina.value,e.stamina.maximum,"tireless spent energy")
            e.stamina.tireless=false;e.stamina.laden=true
            try require(!e.stamina.take(1),"load restriction lost")
            print("PASS original stamina: \(checks) checks; no complete stat/progression or hardware claim")
        } catch { print("FAIL original stamina: \(error)");exit(42) }
    }
}
