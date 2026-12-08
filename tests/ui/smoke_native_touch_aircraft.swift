// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
typealias B=NativeGameBindings
final class ButtonBoundary {var cancellations=0;func cancelTracking(with event:Int?){cancellations+=1}}
final class NetworkBoundary {var health=100}
final class Carrier {
    var acceptsHeldInput=true,bindingContext=B.Context(mode:.vehicle("plane"))
    let network=NetworkBoundary(),rudderLeftButton=ButtonBoundary(),rudderRightButton=ButtonBoundary()
    var rudderLeftPressed=false,rudderRightPressed=false
    // ACTUAL_HANDLERS
    func touchAxis()->Float {B.touchAircraftRudder(left:rudderLeftPressed,right:rudderRightPressed,context:bindingContext)}
}
@main enum Verify {
    static func main() {
        var checks=0
        func check(_ value:Bool,_ message:String){checks+=1;precondition(value,message)}
        let modes:[B.Mode]=[.foot,.climb,.swim,.jetpack,.parachute]+["car","motorcycle","bicycle","boat","train","plane","helicopter"].map{.vehicle($0)}
        for mode in modes {for passenger in [false,true] {for enabled in [false,true] {for health in [-1,0,1,100] {
            let c=Carrier();c.bindingContext = .init(mode:mode,passenger:passenger);c.acceptsHeldInput=enabled;c.network.health=health
            let allowed=c.bindingContext.aircraft && !passenger && enabled && health>0
            c.pressRudderLeft();check(c.touchAxis()==(allowed ? -1:0),"Left rudder escaped context/input/life guard")
            c.releaseRudderLeft();check(c.touchAxis()==0,"Left release stuck")
            c.pressRudderRight();check(c.touchAxis()==(allowed ? 1:0),"Right rudder escaped context/input/life guard")
            c.pressRudderLeft();check(c.touchAxis()==0,"Opposing rudders did not neutralize")
            c.releaseRudderRight();check(c.touchAxis()==(allowed ? -1:0),"Releasing one side erased the other")
            c.cancelTouchRudder();check(!c.rudderLeftPressed && !c.rudderRightPressed && c.touchAxis()==0,"Cancellation retained yaw")
            check(c.rudderLeftButton.cancellations==1 && c.rudderRightButton.cancellations==1,"UIKit boundary cancellation was omitted")
        }}}}
        for kind in ["plane","helicopter"] {let context=B.Context(mode:.vehicle(kind))
            let left=B.touchAircraftRudder(left:true,right:false,context:context)
            let right=B.touchAircraftRudder(left:false,right:true,context:context)
            check(left==B.keyboard([B.Key.a.rawValue],context:context).sideways,"Touch/keyboard left sign differs")
            check(right==B.keyboard([B.Key.d.rawValue],context:context).sideways,"Touch/keyboard right sign differs")
            for preset in [B.ControllerPreset.modern,.classic] {
                let l=B.controller(preset == .modern ? .init(lb:true):.init(lt:true),triggers:.zero,context:context,preset:preset)
                let r=B.controller(preset == .modern ? .init(rb:true):.init(rt:true),triggers:.zero,context:context,preset:preset)
                check(l.rudder==left && r.rudder==right,"Touch/controller signed yaw differs")
            }
        }
        print("PASS touchscreen aircraft rudder: \(checks) actual handler/binding checks; ownership, death, passenger/context gates, opposed holds, release, cancellation and keyboard/Modern/Classic axis equivalence. Inert UIKit boundary; physical device/layout/flight remain pending.")
    }
}
