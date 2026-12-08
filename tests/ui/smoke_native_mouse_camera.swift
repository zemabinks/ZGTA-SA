// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
#if CHECK_IPHONE_SDK
import UIKit
import GameController
typealias FakeController = UIViewController
#else
extension Notification.Name {
    static let GCMouseDidConnect = Self("TestMouseConnected")
    static let GCMouseDidDisconnect = Self("TestMouseDisconnected")
    static let GCMouseDidBecomeCurrent = Self("TestMouseCurrent")
    static let GCMouseDidStopBeingCurrent = Self("TestMouseInactive")
}
class FakeController: NSObject {
    var prefersPointerLocked: Bool { false }
    let viewIfLoaded: View? = View()
    func setNeedsUpdateOfPrefersPointerLocked() {}
}
final class Lock { var isLocked = true }
final class Scene { let pointerLockState: Lock? = Lock() }
final class Window { let windowScene: Scene? = Scene() }
final class View { let window: Window? = Window() }
final class Button { var isPressed = false }
final class GCMouseInput {
    let scroll=GCDeviceCursor()
    var mouseMovedHandler: ((GCMouseInput, Float, Float) -> Void)?
    let rightButton: Button? = Button()
    func move(_ x: Float, _ y: Float) { mouseMovedHandler?(self,x,y) }
}
final class GCDeviceCursor {
    var valueChangedHandler:((GCDeviceCursor,Float,Float)->Void)?
    func wheel(_ y:Float) {valueChangedHandler?(self,0,y)}
}
final class GCMouse {
    static var preferred: GCMouse?
    static var reads = 0, enumerations = 0
    static var current: GCMouse? { reads += 1; return preferred }
    static var attached: [GCMouse] = []
    static func mice() -> [GCMouse] { enumerations += 1; return attached }
    let mouseInput: GCMouseInput? = GCMouseInput()
}
#endif

struct Settings { var cameraSensitivity = 1.0; var invertY = false }
struct Sample { var active = false }
final class Renderer {
    var sightZoomEvents:[Float]=[]
    func zoomCameraSight(_ delta:Float) {sightZoomEvents.append(delta)}
    struct Rider {var cabinEntered:Bool}
    var ownRiderPlayback:Rider?
    var driving = false, isPassenger = false, legacySpectating = false
    var seatPlacedByServer=false,controllingRCVehicle=false,boardingInProgress=false
    var legacyCameraSample: Sample?, appPreferences = Settings()
    let gameCamera = NativeGameCamera(persistViews: false)
    var installedWalkSafeFeet:SIMD3<Float>? = .zero
    var cameraLookDirection:String?
    var heading:Float = 0, cameraPitch:Float = 0
    init() { gameCamera.setInstalledWorldProfile(true); gameCamera.resetFoot(heading:0,pitch:0) }
    // RENDERER
}
final class Controller: FakeController {
    weak var mouseSightScroll:GCDeviceCursor?
    var canUseSightZoom=false
    weak var availableMouseInput: GCMouseInput?
    var mouseObservers: [NSObjectProtocol] = []
    var mouseLookInput: GCMouseInput?, mouseLookGeneration:UInt=0
    var installedWorld:Int? = 1,currentVehicle:Int?
    var gameStopped = false,acceptsHeldInput = true
    let renderer:Renderer?=Renderer()
    // OWNER
}
#if !CHECK_IPHONE_SDK
func check(_ value:Bool,_ message:String) { if !value {fatalError(message)} }
func close(_ a:Float,_ b:Float)->Bool {abs(a-b)<0.00001}
let c=Controller(),r=c.renderer!,m=GCMouse(),input=m.mouseInput!
// Headerless old app and new app each get the system's identical relative input.
c.startMouseDiscovery()
let baseline = (GCMouse.reads, GCMouse.enumerations)
for _ in 0..<120 { c.updateMouseLook(enabled: true) }
check((GCMouse.reads, GCMouse.enumerations) == baseline, "120 ordinary frames enumerated mice while none was attached")
GCMouse.attached=[m];NotificationCenter.default.post(name:.GCMouseDidConnect,object:m);c.updateMouseLook(enabled:true);input.move(10,20)
check(close(r.cameraPitch, 0.044) && close(r.heading,0.022),"Connected mouse moved but the normal on-foot camera did not look up/right")
let stale=input.mouseMovedHandler; c.updateMouseLook(enabled:false);input.move(0,10);check(close(r.cameraPitch,0.044),"menu saw mouse motion")
check(input.scroll.valueChangedHandler==nil,"menu retained owned wheel callback")
c.updateMouseLook(enabled:true);stale?(input,0,50);check(close(r.cameraPitch,0.044),"stale same-mouse callback survived reacquisition")
input.scroll.wheel(1);check(r.sightZoomEvents.isEmpty,"ordinary camera consumed scoped zoom")
c.canUseSightZoom=true;input.scroll.wheel(1);input.scroll.wheel(-1);input.scroll.wheel(0);input.scroll.wheel(.nan)
check(r.sightZoomEvents == [-2,2],"scope wheel direction or invalid input")
let staleWheel=input.scroll.valueChangedHandler
c.updateMouseLook(enabled:false);c.updateMouseLook(enabled:true);staleWheel?(input.scroll,0,1)
check(r.sightZoomEvents.count==2,"stale wheel callback survived reacquisition")
c.canUseSightZoom=false
r.appPreferences.invertY=true;r.appPreferences.cameraSensitivity=2;input.move(0,10);check(close(r.cameraPitch,0),"invert and sensitivity")
r.appPreferences.invertY=false;r.appPreferences.cameraSensitivity=1
c.viewIfLoaded!.window!.windowScene!.pointerLockState!.isLocked=false;input.move(0,50);check(close(r.cameraPitch,0),"unlocked HUD hover controls gameplay")
input.rightButton!.isPressed=true;input.move(0,10);check(close(r.cameraPitch,0.022),"intentional locked-out drag ignored")
input.rightButton!.isPressed=false;c.viewIfLoaded!.window!.windowScene!.pointerLockState!.isLocked=true
for test in 0..<7 {
    c.acceptsHeldInput = test != 0;c.gameStopped=test==1;c.currentVehicle=test==2 ? 1:nil;r.driving=test==3;r.isPassenger=test==4;r.legacySpectating=test==5;r.legacyCameraSample=Sample(active:test==6)
    input.move(0,100);check(close(r.cameraPitch,0.022),"blocked owner accepted motion at index \(test)")
}
c.acceptsHeldInput=true;c.gameStopped=false;c.currentVehicle=nil;r.driving=false;r.isPassenger=false;r.legacySpectating=false;r.legacyCameraSample=nil
let second=GCMouse();GCMouse.preferred=second;NotificationCenter.default.post(name:.GCMouseDidBecomeCurrent,object:second);c.updateMouseLook(enabled:true);input.move(0,100);second.mouseInput!.move(0,-10);check(close(r.cameraPitch,0),"stale device ownership or wrong downward sign")
GCMouse.preferred=nil;GCMouse.attached=[];NotificationCenter.default.post(name:.GCMouseDidDisconnect,object:second);c.updateMouseLook(enabled:true);check(!c.prefersPointerLocked && second.mouseInput!.mouseMovedHandler==nil,"disconnect retained lock")
var other=0;input.mouseMovedHandler={_,_,_ in other+=1};GCMouse.attached=[m];NotificationCenter.default.post(name:.GCMouseDidConnect,object:m);c.updateMouseLook(enabled:true);input.move(0,100);check(other==1 && !c.prefersPointerLocked,"replaced another view’s handler")
input.mouseMovedHandler=nil;c.updateMouseLook(enabled:true)
let foot=NativeGameCamera.Foot(position:.zero,actorHeading:0,weapon:0,aiming:false,crouching:false,holdingLedge:false,parachuting:false,sight:nil,planarSpeed:0)
let connectedReads = (GCMouse.reads,GCMouse.enumerations)
for _ in 0..<120 { c.updateMouseLook(enabled:true) }
check((GCMouse.reads,GCMouse.enumerations) == connectedReads, "Connected gameplay polled mouse discovery")
for hz in [30,60,120] {
    r.gameCamera.resetFoot(heading:0,pitch:0);var pose:NativeGameCamera.Frame?
    for _ in 0..<hz {input.move(72/Float(hz),144/Float(hz));pose=r.gameCamera.followFoot(foot,delta:1/Float(hz))}
    check(close(pose!.pitch, 0.3168) && close(pose!.heading,0.1584),"split mouse displacement differs at \(hz) Hz")
    for _ in 0..<hz {_=r.gameCamera.followFoot(foot,delta:1/Float(hz))};check(close(r.gameCamera.pitch,0.3168),"stationary mouse repeats a delta")
}
// The actual relative mouse owner must route seated input to the vehicle
// camera without rotating the on-foot actor or replaying one delta twice.
var car=NativeGameCamera.Vehicle(position:SIMD3(0,0,1.3),forward:SIMD3(0,1,0),right:SIMD3(1,0,0),
    bounds:.init(maxX:1,minY:-2.2,maxZ:1.2))
var observed:NativeGameCamera.VehicleObservation?
r.gameCamera.onVehicleObservation={observed=$0}
c.viewIfLoaded!.window!.windowScene!.pointerLockState!.isLocked=true
input.rightButton!.isPressed=false
for passenger in [false,true] {
    c.viewIfLoaded!.window!.windowScene!.pointerLockState!.isLocked=true
    input.rightButton!.isPressed=false
    let previous=input.mouseMovedHandler;c.updateMouseLook(enabled:false)
    c.currentVehicle=1;r.driving=true;r.isPassenger=passenger;car.passenger=passenger
    r.gameCamera.beginVehicle();_=r.gameCamera.followVehicle(car,delta:1/60)
    c.updateMouseLook(enabled:true)
    previous?(input,50,50);_=r.gameCamera.followVehicle(car,delta:1/60)
    check(observed?.orbitPixels==[0,0],"On-foot callback survived entering the vehicle")
    let h=r.heading,p=r.cameraPitch
    input.move(10,20);_=r.gameCamera.followVehicle(car,delta:1/60)
    check(observed?.orbitPixels==[10,-20],"Seated mouse was not delivered once with the OS axis convention")
    check(r.heading==h && r.cameraPitch==p,"Vehicle camera input rotated the saved foot actor")
    _=r.gameCamera.followVehicle(car,delta:1/60)
    check(observed?.orbitPixels==[0,0],"Seated mouse displacement repeated without another event")
    r.appPreferences.cameraSensitivity=2;r.appPreferences.invertY=true
    input.move(3,4);_=r.gameCamera.followVehicle(car,delta:1/60)
    check(observed?.orbitPixels==[6,8],"Seated mouse invert/sensitivity applied incorrectly")
    r.appPreferences.cameraSensitivity=1;r.appPreferences.invertY=false
    r.lookInstalledWalk(delta:CGPoint(x:6,y:-4));_=r.gameCamera.followVehicle(car,delta:1/60)
    check(observed?.orbitPixels==[9,-6],"Local Game Files drag bypassed the vehicle camera")
    check(r.heading==h && r.cameraPitch==p,"Local vehicle drag changed the on-foot actor")
    r.installedWalkSafeFeet=nil;r.lookInstalledWalk(delta:CGPoint(x:90,y:90));_=r.gameCamera.followVehicle(car,delta:1/60)
    check(observed?.orbitPixels==[0,0],"Local drag ran without an installed walk")
    r.installedWalkSafeFeet = .zero
    input.move(90,90);r.cameraLookDirection="behind";r.cancelCameraInput()
    _=r.gameCamera.followVehicle(car,delta:1/60)
    check(observed?.orbitPixels==[0,0] && r.cameraLookDirection==nil,"Control reset retained queued vehicle look")
    c.viewIfLoaded!.window!.windowScene!.pointerLockState!.isLocked=false
    input.move(50,50);_=r.gameCamera.followVehicle(car,delta:1/60)
    check(observed?.orbitPixels==[0,0],"Vehicle HUD hover moved an unlocked camera")
    input.rightButton!.isPressed=true;input.move(2,0);_=r.gameCamera.followVehicle(car,delta:1/60)
    check(observed?.orbitPixels==[2,0],"Intentional unlocked vehicle mouse drag was lost")
    r.legacyCameraSample=Sample(active:true);input.move(50,50);_=r.gameCamera.followVehicle(car,delta:1/60)
    check(observed?.orbitPixels==[0,0],"Mouse overrode the server's scripted vehicle camera")
    r.legacyCameraSample=nil;r.legacySpectating=true;input.move(50,50);_=r.gameCamera.followVehicle(car,delta:1/60)
    check(observed?.orbitPixels==[0,0],"Vehicle mouse overrode spectator ownership")
    r.legacySpectating=false
    let staleVehicle=input.mouseMovedHandler;c.updateMouseLook(enabled:false)
    c.currentVehicle=nil;r.driving=false;r.isPassenger=false;c.updateMouseLook(enabled:true)
    let saved=r.cameraPitch;staleVehicle?(input,0,90)
    check(r.cameraPitch==saved,"Vehicle callback survived the actual control-reset boundary")
}
var vehicleHeadings:[Float]=[]
c.viewIfLoaded!.window!.windowScene!.pointerLockState!.isLocked=true
for hz in [30,60,120] {
    c.updateMouseLook(enabled:false);c.currentVehicle=1;r.driving=true;r.isPassenger=false;car.passenger=false
    r.gameCamera.beginVehicle();_=r.gameCamera.followVehicle(car,delta:1/Float(hz));c.updateMouseLook(enabled:true)
    var result:NativeGameCamera.Frame?
    for _ in 0..<hz {input.move(72/Float(hz),0);result=r.gameCamera.followVehicle(car,delta:1/Float(hz))}
    check(result != nil,"Installed vehicle camera did not produce a frame")
    vehicleHeadings.append(result!.heading)
}
check(vehicleHeadings.allSatisfy{abs($0-vehicleHeadings[0])<0.0001},"Mouse displacement changed with vehicle frame rate")
c.updateMouseLook(enabled:false);c.currentVehicle=nil;r.driving=false;r.isPassenger=false;c.updateMouseLook(enabled:true)
r.gameCamera.onVehicleObservation=nil
print("PASS driver/passenger mouse routing, axis/invert/sensitivity, ownership, single consumption and 30/60/120 Hz displacement")

// Exercise the extracted real mouse owner with the camera's active aim context.
for scoped in [false,true] {
    var displacement:[SIMD2<Float>]=[]
    for gain:Float in [1,0.5] {
        r.gameCamera.resetFoot(heading:0,pitch:0)
        r.gameCamera.setLookSensitivity(aim:scoped ? 2:gain,scoped:scoped ? gain:2)
        let weapon=scoped ? 34:22
        let aimed=NativeGameCamera.Foot(position:.zero,weapon:weapon,aiming:true,sight:r.gameCamera.sightForWeapon(weapon))
        for _ in 0..<90 {_=r.gameCamera.followFoot(aimed,delta:1/60)}
        r.gameCamera.setDirection(heading:0,pitch:0)
        r.lookMouse(deltaX:8,deltaY:4)
        displacement.append(SIMD2(r.gameCamera.heading,r.gameCamera.pitch))
    }
    check(abs(displacement[1].x-displacement[0].x*0.5)<0.00001 &&
          abs(displacement[1].y-displacement[0].y*0.5)<0.00001,"Actual mouse handler ignored context-specific aim sensitivity")
}
r.gameCamera.setLookSensitivity(aim:1,scoped:1)
r.gameCamera.resetFoot(heading:0,pitch:0)
print("PASS real mouse aim/scope preferences retain independent contextual gains")

var stick = NativeVirtualStickState()
#if RELATIVE_FOOT_LOOK
for height: CGFloat in [320, 390, 430] {
    for subdivisions in [1, 6, 30, 120] {
        let origin = CGPoint(x: 70, y: 70)
        let travel = 0.084 * height
        let travelX = 0.06 * (844.0 / 390.0) * height
        let expectedHeading = 1.2 + Float(travelX / height) * 5.5
        let bounds = CGRect(x: 0, y: 0, width: 150, height: 155)
        stick.begin(at: origin, bounds: bounds)
        r.gameCamera.resetFoot(heading: 1.2, pitch: .pi / 4)
        for i in 1...subdivisions {
            let share = CGFloat(i) / CGFloat(subdivisions)
            let point = CGPoint(x: origin.x + travelX * share, y: origin.y + travel * share)
            r.dragFootLook(stick.move(to: point), viewportHeight: height)
        }
        let expected = Float.pi / 4 - 0.084 * 2 * Float.pi
        check(close(r.gameCamera.pitch, expected), "Vertical drag changed with touch event count or viewport height")
        for _ in 0..<120 {
            r.dragFootLook(stick.move(to: CGPoint(x: origin.x + travelX, y: origin.y + travel)), viewportHeight: height)
            _ = r.gameCamera.followFoot(foot, delta: 1/60)
        }
        check(close(r.gameCamera.pitch, expected) && close(r.gameCamera.heading, expectedHeading), "Stationary finger continued turning")
        r.appPreferences.invertY = true
        r.dragFootLook(stick.move(to: origin), viewportHeight: height)
        check(close(r.cameraPitch, expected - 0.084 * 2 * .pi) && close(r.heading, 1.2), "Vertical inversion changed horizontal drag")
        r.appPreferences.invertY = false
        stick.reset()
        check(stick.move(to: origin) == .zero, "Cancelled touch leaked travel")
    }
}
print("PASS relative foot touch yaw, pitch and held-finger stability")
#endif
stick.begin(at: CGPoint(x: 70, y: 70), bounds: CGRect(x: 0, y: 0, width: 140, height: 140))
stick.move(to: CGPoint(x: 70, y: 70 - NativeVirtualStickState.travel / 2))
let touchUp = Float(-stick.value.y)
let padUp = NativeInputMath.stick(x: 0, y: 0.5).y
check(touchUp == padUp && padUp == 0.5, "Opposite touch/pad vertical sign")
for hz in [30,60,120] {
    for inverted in [false,true] {
        for up in [touchUp, padUp] {
            r.gameCamera.resetFoot(heading: 0, pitch: 0)
            var clock = NativeGameFrameClock()
            _ = clock.advance(timestamp: 0, active: true)
            var pose: NativeGameCamera.Frame?
            for tick in 1...hz {
                let timing = clock.advance(timestamp: Double(tick)/Double(hz), active: true)
                for step in timing.steps {
                    r.gameCamera.lookAnalog(x: 0, y: -up, delta: Float(step), inverted: inverted)
                    pose = r.gameCamera.followFoot(foot, delta: Float(step))
                }
            }
            check(close(pose!.pitch, inverted ? -0.624 : 0.624), "Half-stick look differs across display cadence")
        }
    }
}
// Body-mounted views retain the foot camera until the rider reaches its cabin.
// Look must remain immediate without changing the physical car heading or
// queuing a delayed vehicle-camera orbit for the moment the rider sits down.
r.driving=true;r.boardingInProgress=true;r.seatPlacedByServer=false;r.controllingRCVehicle=false
r.gameCamera.setVehicleView(4);r.appPreferences.cameraSensitivity=1;r.appPreferences.invertY=false
r.isPassenger=false;r.legacySpectating=false;r.legacyCameraSample=nil
c.currentVehicle=1;c.viewIfLoaded!.window!.windowScene!.pointerLockState!.isLocked=true
c.updateMouseLook(enabled:true)
r.gameCamera.resetFoot(heading:0,pitch:0)
observed=nil;r.gameCamera.onVehicleObservation={observed=$0}
let physicalHeading=r.heading
input.move(10,20)
check(r.gameCamera.heading>0 && r.gameCamera.pitch>0,"Boarding mouse did not orbit the active foot camera")
check(r.heading==physicalHeading,"Boarding mouse changed the physical car heading")
let beforeBoardingTouch=r.gameCamera.heading
r.lookInstalledWalk(delta:CGPoint(x:6,y:-4))
check(r.gameCamera.heading>beforeBoardingTouch,"Boarding touch look was deferred until seated")
r.gameCamera.setVehicleView(2)
_=r.gameCamera.followVehicle(car,delta:0)
check(observed?.orbitPixels==[0,0],"Boarding look queued a second orbit for the vehicle camera")
// Exterior entry uses its live seeded vehicle view immediately. Input must
// reach that owner once without changing the saved foot direction or car.
r.gameCamera.beginVehicle();_=r.gameCamera.followVehicle(car,delta:0)
let savedFootHeading=r.gameCamera.heading,savedFootPitch=r.gameCamera.pitch
input.move(10,20);_=r.gameCamera.followVehicle(car,delta:0)
check(observed?.orbitPixels==[10,-20],"Exterior boarding mouse missed the active vehicle camera")
check(r.gameCamera.heading==savedFootHeading && r.gameCamera.pitch==savedFootPitch && r.heading==physicalHeading,
      "Exterior boarding mouse changed saved foot view or physical car heading")
_=r.gameCamera.followVehicle(car,delta:0)
check(observed?.orbitPixels==[0,0],"Exterior boarding mouse was consumed twice")
r.lookInstalledWalk(delta:CGPoint(x:6,y:-4));_=r.gameCamera.followVehicle(car,delta:0)
check(observed?.orbitPixels != [0,0],"Exterior boarding touch missed its active camera")
_=r.gameCamera.followVehicle(car,delta:0)
check(observed?.orbitPixels==[0,0],"Exterior boarding touch was consumed twice")
r.boardingInProgress=false;r.driving=false;c.currentVehicle=nil
print("PASS mouse ownership, boarding camera routing and analog camera at 30/60/120 Hz")
#endif
