import Foundation
import simd
// Authored platform spies around actual extracted GVC polling/dispatch owners.
// No UIKit, real controller, network, engine or audio output is used.
final class FakeView {var window:Int?=1}
class UIViewController {
    let view=FakeView();var viewIfLoaded:FakeView? {view};var presentedViewController:UIViewController?
    var dismissals=0
    func dismiss(animated:Bool){dismissals+=1}
    func present(_ vc:UIViewController,animated:Bool,completion:(()->Void)?=nil){presentedViewController=vc;completion?()}
}
typealias GCControllerButtonInput=ButtonInput
typealias GCControllerButtonValueChangedHandler=(ButtonInput,Float,Bool)->Void
final class ButtonInput {var pressedChangedHandler:GCControllerButtonValueChangedHandler?;var isPressed=false; var travel:Float=0; var value:Float {isPressed ? 1:travel}}
final class Axis {var value:Float=0}
final class StickInput {let xAxis=Axis(),yAxis=Axis()}
final class DPad {let up=ButtonInput(),down=ButtonInput(),left=ButtonInput(),right=ButtonInput()}
final class GCExtendedGamepad {
    let buttonA=ButtonInput(),buttonB=ButtonInput(),buttonX=ButtonInput(),buttonY=ButtonInput()
    let leftShoulder=ButtonInput(),rightShoulder=ButtonInput(),leftTrigger=ButtonInput(),rightTrigger=ButtonInput()
    let buttonMenu=ButtonInput();var buttonOptions:ButtonInput?=ButtonInput()
    var leftThumbstickButton:ButtonInput?=ButtonInput(),rightThumbstickButton:ButtonInput?=ButtonInput()
    let leftThumbstick=StickInput(),rightThumbstick=StickInput(),dpad=DPad()
    func neutral(){for b in [buttonA,buttonB,buttonX,buttonY,leftShoulder,rightShoulder,leftTrigger,rightTrigger,buttonMenu,dpad.up,dpad.down,dpad.left,dpad.right]{b.isPressed=false}
        buttonOptions?.isPressed=false;leftThumbstickButton?.isPressed=false;rightThumbstickButton?.isPressed=false
        leftThumbstick.xAxis.value=0;leftThumbstick.yAxis.value=0;rightThumbstick.xAxis.value=0;rightThumbstick.yAxis.value=0}
}
final class GCController:NSObject {
    static var attached:[GCController]=[];let extendedGamepad:GCExtendedGamepad?
    var productCategory="Xbox",isSnapshot=false,isAttachedToDevice=false
    init(_ pad:GCExtendedGamepad){extendedGamepad=pad;super.init()};static func controllers()->[GCController]{attached}
}
// Authored UIKit boundaries for the unchanged production presentation class.
class UIEvent {}
class UIGestureRecognizer {var isEnabled=true}
class UIView {
    var isHidden=false,isUserInteractionEnabled=true,accessibilityElementsHidden=false
    var subviews:[UIView]=[],gestureRecognizers:[UIGestureRecognizer]?
    var superview:UIView?,bounds=CGRect.zero
    func convert(_ rect:CGRect,to:UIView?)->CGRect {rect}
    var hitTarget:UIView?
    func hitTest(_ point:CGPoint,with event:UIEvent?)->UIView? {guard !isHidden,isUserInteractionEnabled else{return nil};return hitTarget ?? self}
}
class UIControl:UIView {var cancellations=0;func cancelTracking(with event:UIEvent?){cancellations+=1}}
class UIScrollView:UIView {func scrollRectToVisible(_ rect:CGRect,animated:Bool){}}
enum ControlEvent {case touchUpInside}
final class NativeHUDButton:UIControl {var backgroundColor:UIColor?,activations=0;func sendActions(for event:ControlEvent){activations+=1}}
enum UIApplication {enum State {case active,background};static var shared=UIApplicationState()}
struct UIApplicationState {var applicationState=UIApplication.State.active}
final class NativePausePanel:UIViewController {
    var menuHandlers:[(GCControllerButtonInput,GCControllerButtonValueChangedHandler?)]=[]
    var menuButtons=[NativeHUDButton(),NativeHUDButton(),NativeHUDButton()],selectedButton=0
    // ACTUAL_PAUSE_MENU_METHODS
}

// ACTUAL_CONTROLLER_SUPPORT
final class ControllerSettings {var snapshot=NativeAppSettings.Snapshot()}
struct HID:Hashable {let rawValue:Int}
final class TouchStick {var value=CGPoint.zero;func reset(){value = .zero}}
final class UIColor {static var white:UIColor {UIColor()};var cgColor:Int {0};func withAlphaComponent(_ a:Double)->UIColor {self}}
final class Layer {var borderWidth:Double=0,borderColor:Int=0}
final class Button:UIControl {let layer=Layer()}
final class Text {var text=""}
final class Weapons {var selected=22}
struct Vehicle {
    let id:String,code:String
    var legacyEngine:Bool?
    var legacySirenInstalled=false
    var legacySiren:(value:Bool,revision:UInt64)?
}
final class Network {
    var originalFatal:Int?
    var legacy:Bool?
    var vehicles=[String:Vehicle]()
    var usesOriginalWorldProtocol=false
    var isReady=true,originalInputBlocked=false,health=100,passive=false
    func cancelTrafficVehicleRequest(_ id: UInt16) {}
}
enum NativeVehicleDynamics {
    // DYNAMICS_INPUT
    typealias Vector=SIMD3<Double>
    static func clamp(_ value:Double,_ low:Double,_ high:Double)->Double {max(low,min(high,value))}
    static func carResponse(_ input:Input)->(steering:Double,air:SIMD2<Double>) {
        struct Configuration { let kind="car" }
        let configuration=Configuration(),table=(model:400,lock:30.0),stepSize=1.0,velocity=0.0
        let flight:Int?=nil,grounded=0,turnMass=1200.0,turn=Vector.zero,bodyCentre=Vector.zero
        let right=Vector(1,0,0),up=Vector(0,1,0),forward=Vector(0,0,1)
        var steeringInput=0.0,steering=0.0,impulse=Vector.zero
        func pushTurn(_ value:Vector,at point:Vector) {impulse+=value}
        // ACTUAL_CAR_RESPONSE
        return (steering,SIMD2(impulse.x,impulse.y))
    }
}
final class Renderer {
    var supportsCameraSightZoom=false,canZoomCameraSight=false
    var sightZoomRequests:[Float]=[]
    func advanceCameraSightZoom(direction:Float,delta:Float){sightZoomRequests.append(direction)}
    var acceptsMouseLook = true, driving = false
    var sampledPitch: Float = 0
    var sampledTurn: Float = 0
    var flightInputs = [[Bool]]()
    var surfaceStick = false
    func updateJetpackSteering(gamepadActive: Bool, cameraActive: Bool, targeting: Bool) {
        flightInputs.append([gamepadActive, cameraActive, targeting])
    }
    // RENDER_PAD_OWNER
    var installedGameplayFrameCompleted=true,health=100
    var isPassenger=false
    var vehicleInput=NativeVehicleDynamics.Input()
    var airborneAxes:SIMD2<Double> { let input=vehicleInput; // AIRBORNE_AXES
    }
    func move(forward:Float,sideways:Float,turn:Float,delta:Float,running:Bool,lookVertical:Float,lift:Float,roadPedals:SIMD2<UInt8>?=nil,surfaceSwimStick:Bool=false) {
        sampledPitch = lookVertical
        sampledTurn = turn
        surfaceStick = surfaceSwimStick
        let throttle=forward,steeringInput=max(-1,min(1,turn)),controlsEnabled=true,roadWetness:Float=0
        var input=NativeVehicleDynamics.Input()
        // RENDER_VEHICLE_INPUT
        vehicleInput=input
    }
    var offlinePresentationActive=true
    var offlineVehicleCapturePending = false
    var vehicleEngineRunning=true
    func setOfflinePresentationActive(_ active:Bool){offlinePresentationActive=active}
    var originalCoughing=false,vehicleLights=false,isClimbing=false,swimming=false,isChuting=false,wearingJetpack=false
    var hasLandingGear=false,hasJetNozzle=false,hasVehicleWorkingControls=false,vehicleWorkingIsTow=false,canUnhitchVehicle=false
    var hasNativeFootWeaponTiming=true,hasNativeFootMeleeTiming=false,hasVehicleHorn=true,vehicleKind="car"
    var walkHeld=false,vehicleHop=false,weaponTriggerHeld=false,vehicleHandbrake=false,vehicleHorn=false,vehicleSiren=false
    var vehicleJetControl:Float=0,vehicleWorkingControl:Float=0,exitFootIntent=false
    var personalFlightDown=false,personalFlightBrake=false,meleeGuardHeld=false,meleeBlockHeld=false
    var cameraLookDirection:String?,jumps=0
    func jump(){jumps+=1};func releaseVehicleCoupling(){}
    func requestFootMeleeAttack(alternate:Bool=false)->Bool {false}
    func cancelCameraInput(){};func cancelGameplayInput(){};func cancelWeaponInput(){}
    func cancelDriverDriveBy() {}
    func streamWeapon(_ weapon:Int?,delta:Float){}
}
final class Audio {
    var minigunActive=false
    func cancelMinigunAudio(){minigunActive=false}
    let hornController=NativeVehicleHornController();let sirenModels:Set<Int>=[596]
    // ACTUAL_AUDIO_METHODS
    func stream(weapon:Int,active:Bool){}
}
final class Radio {func previous(){}}
struct Link {let timestamp:Double}
struct PollFrame {let allowed:Bool,forward:Float,sideways:Float,running:Bool,firing:Bool,horn:Bool,siren:Bool}
final class Harness:UIViewController {
    var touchZoomIn=false,touchZoomOut=false
    let zoomInButton=Button(),zoomOutButton=Button(),jumpButton=Button()
    let rudderLeftButton=Button(),rudderRightButton=Button()
    var rudderLeftPressed=false,rudderRightPressed=false
    var gameStopped = false
    enum InstalledWorld {case offline, multiplayer}
    struct OfflineDeathRecovery { var arrestPending = false }
    var offlineDeathRecovery = OfflineDeathRecovery()
    enum DriveBySide: String { case left }
    var canUseDriverDriveBy = false
    var touchDriveBySide: DriveBySide?
    var driverDriveBySide: DriveBySide? { touchDriveBySide }
    struct MouseInput { let leftButton = ButtonInput();var rightButton:ButtonInput?=ButtonInput() }
    var availableMouseInput: MouseInput?
    var footMovementFromStick = false, mouseOwnsCameraLook = false
    var sampledKeys=NativeSAMPInput.Frame()
    var installedWorld:InstalledWorld?
    var installedWorldReady=false,installedServerPlaced=false,waitingForInstalledPlay=false
    let worldLoading=Visibility()
    final class Visibility {var isHidden=true}
    var applicationActive=true,legacySelection=false;let network=Network();var renderer:Renderer?=Renderer()
    let stick=TouchStick(),lookStick=TouchStick(),audio=Audio(),radio=Radio(),weapons=Weapons(),status=Text(),runButton=Button()
    var currentVehicle:Vehicle?,context=NativeGameBindings.Context(),usingMelee=false
    var bindingContext:NativeGameBindings.Context {context}
    #if CONTROLLER_PROFILES
    let appSettings=ControllerSettings(),gameplayTouchControls=NativeGameplayTouchLayer()
    var activeGameController:GCController?
    var controllerConfiguration=(preset:0,alwaysShow:false,deadzone:0.05)
    var controllerPreset:NativeGameBindings.ControllerPreset {NativeGameBindings.ControllerPreset(rawValue:appSettings.snapshot.controllerPreset) ?? .modern}
    #endif
    var controllerGate=NativeControllerInputGate(),previousPad=NativeGameBindings.Pad()
    weak var admittedInputController:GCController?,carriedMovementController:GCController?
    var exitControllerCarry=NativeExitControllerCarry()
    weak var menuControllerPad:GCExtendedGamepad?;var controllerMenuEdge=NativeReleaseEdge(pressed:true)
    let weaponCycle=NativeWeaponCycleQueue();var inputWasAvailable=false
    var trafficVehicleEntry=NativeTrafficVehicleEntry()
    var vehicleDoorApproach=NativeVehicleDoorApproach()
    // Door targeting/physics has its own integration gate. This controller
    // poll uses the idle task boundary so it cannot acquire a fixture seat.
    func advanceVehicleDoorApproach(delta:Double,allowed:Bool,interrupted:Bool)->SIMD2<Float>? {nil}
    var heldKeys:Set<HID>=[],legacyKeys=0,legacyAxes=SIMD2<Float>.zero,legacySpecialKeys=0,legacyCrouchUntil:Double=0,legacyMeleeAlternateUntil:Double=0
    var touchMeleeGuard=false,run=false,gasPressed=false,brakePressed=false,handbrakePressed=false,flightBrakePressed=false,jetpackTouchControls=false
    var hornPressed=false,bunnyHopPressed=false,nozzleUpPressed=false,nozzleDownPressed=false,firePressed=false,autoReloadWeapon:Int?
    var lastVehicleButton=false,lastJobsButton=false,lastGearButton=false,lastLightsButton=false,lastJumpButton=false,lastAttackButton=false
    var lastWeaponButton=false,lastReloadButton=false,lastCrouchButton=false,lastGamepadAim=false,lastCameraButton=false
    var vehicleTuck:Double=0,aiming=false;var events:[NativeGameBindings.Action]=[]
    func setAiming(_ value:Bool){aiming=value}
    func openPause(){events.append(.pause);present(UIViewController(),animated:false)}
    func attack(){events.append(.attack)};func toggleCrouch(){events.append(.crouch)};func toggleVehicle(){events.append(.enter)}
    func enterAsPassenger(){events.append(.enterPassenger)}
    func reload(){events.append(.reload)};func performNearbyMissionAction(){events.append(.action)};func openGameplay(){events.append(.jobs)}
    func openChat(){events.append(.chat)};func openMap(){events.append(.map)};func openAnimations(){events.append(.animations)}
    func cycleCameraPreference(){events.append(.camera)};func toggleGear(){events.append(.gear)}
    func cycleWeapon(_ direction:Int){events.append(direction>0 ? .weaponNext:.weaponPrevious)}
    func updateRadioControl(){events.append(.radioPrevious)};func nextRadioStation(){events.append(.radioNext)}
    func updateMouseLook(enabled: Bool) { precondition(!enabled, "Controller reset must release the mouse") }
    // ACTUAL_OWNER_METHODS
    // ACTUAL_POLL_OWNER
}
var checks=0
func check(_ value:Bool,_ label:String) {
    checks+=1
    if !value { FileHandle.standardError.write(Data((label + "\n").utf8)); exit(1) }
}
// EXPECTED_HISTORICAL
func setup()->(Harness,GCExtendedGamepad){let p=GCExtendedGamepad();GCController.attached=[GCController(p)];let h=Harness();h.resetControls();_ = h.poll();return(h,p)}
func close(_ h:Harness){h.presentedViewController=nil}
if expectedHistorical {
    let (h,p)=setup();h.network.isReady=false;_ = h.poll();p.buttonMenu.isPressed=true;_ = h.poll()
    check(h.events.isEmpty,"historical real polling drops offline Menu")
    h.performBinding(.pause);check(h.events==[.pause],"historical direct-dispatch test hides the polling defect")
    print("Historical controller navigation negative PASS \(checks)")
}else{
    #if RELATIVE_FOOT_PITCH
    do {
        let (h, pad) = setup()
        h.installedWorld = .offline
        h.installedWorldReady = true
        h.lookStick.value = CGPoint(x: 0.4, y: 0.6)
        _ = h.poll()
        check(h.renderer?.sampledPitch == 0, "Held touch added analog pitch after an on-foot drag")
        #if RELATIVE_FOOT_LOOK
        check(h.renderer?.sampledTurn == 0, "Held touch added a second camera turn")
        #endif
        pad.rightThumbstick.xAxis.value = 0.25
        pad.rightThumbstick.yAxis.value = 0.8
        _ = h.poll()
        check((h.renderer?.sampledPitch ?? 0) > 0.7, "Foot touch drag swallowed independent controller pitch")
        check((h.renderer?.sampledTurn ?? 0) > 0.2, "Foot touch drag swallowed independent controller turn")
        pad.rightThumbstick.xAxis.value = 0
        pad.rightThumbstick.yAxis.value = 0
        for mode in [NativeGameBindings.Mode.jetpack, .swim, .parachute, .climb] {
            h.context.mode = mode
            _ = h.poll()
            check(h.renderer?.sampledPitch == -0.6, "Lost analog pitch in special movement mode")
            check(h.renderer?.sampledTurn == 0.4, "Lost analog turn in special movement mode")
        }
    }
    #endif
    do {
        let (h, _) = setup()
        h.currentVehicle=Vehicle(id:"signal",code:"411.0",legacySiren:(false,1))
        h.context=NativeGameBindings.Context(mode:.vehicle("car"))
        h.network.vehicles["signal"]=Vehicle(id:"signal",code:"411.0",legacySirenInstalled:true,legacySiren:(true,2))
        check(h.poll().siren,"Controller polling ignored the fresh network signal in favor of its stale boarding snapshot")
        h.network.vehicles["signal"]?.legacySiren=(false,3)
        check(!h.poll().siren,"Explicit server OFF did not reach actual controller polling")
        h.hornPressed=true;_ = h.poll(milliseconds:10)
        h.hornPressed=false
        check(h.poll(milliseconds:70).siren,"Added-siren civilian vehicle did not receive normal horn input")
        h.network.vehicles["signal"]?.legacySiren=(false,4)
        check(!h.poll(milliseconds:80).siren,"Repeated OFF was lost after a local signal toggle")
    }
    do {
        let (h, pad) = setup()
        pad.leftThumbstick.yAxis.value = 0.8
        _ = h.poll()
        check(h.renderer!.surfaceStick, "On-foot gamepad motion did not reach swimming")
        pad.neutral()
        _ = h.poll()
        check(h.renderer!.surfaceStick, "Neutral gamepad release lost its owner")
        h.mouseOwnsCameraLook = true
        _ = h.poll()
        check(!h.renderer!.surfaceStick, "Active mouse inherited the analog swim release")
        h.mouseOwnsCameraLook = false
        h.currentVehicle = Vehicle(id:"1",code:"car")
        _ = h.poll()
        check(!h.renderer!.surfaceStick && !h.footMovementFromStick, "Vehicle entry retained on-foot stick ownership")
    }
    do {
        let (h, p) = setup()
        let r = h.renderer!
        h.network.isReady = true
        _ = h.poll()
        check(r.flightInputs.isEmpty, "Foot controls claimed jetpack steering")
        h.jetpackTouchControls = true
        h.gasPressed = true
        _ = h.poll()
        check(r.flightInputs.last == [false, true, false], "Touch lift yielded to an idle controller")
        h.gasPressed = false
        p.rightThumbstick.xAxis.value = 0.7
        _ = h.poll()
        check(r.flightInputs.last == [true, false, false], "Camera orbit missed the active controller")
        p.neutral()
        _ = h.poll()
        check(r.flightInputs.last == [false, false, false], "Neutral input forced a steering surface change")
        p.leftTrigger.isPressed = true
        _ = h.poll()
        check(r.flightInputs.last == [true, false, true], "Controller targeting lost its heading branch")
        p.neutral()
        h.heldKeys = [HID(rawValue: NativeGameBindings.Key.w.rawValue)]
        _ = h.poll()
        check(r.flightInputs.last == [false, true, false], "Keyboard movement did not reclaim camera steering")
        let count = r.flightInputs.count
        h.presentedViewController = UIViewController()
        _ = h.poll()
        check(r.flightInputs.count == count, "Opening a menu dispatched flight steering")
    }
    do {
        let (h,p)=setup()
        h.currentVehicle=Vehicle(id:"control",code:"520"); h.context.mode = .vehicle("plane")
        h.context.nozzle=true; h.renderer?.vehicleKind="plane"
        let r=h.renderer!
        var failures=[String]()
        func expect(_ matches:Bool,_ message:String) { checks+=1; if !matches {failures.append(message)} }
        func near(_ observed:Double,_ expected:Double)->Bool {abs(observed-expected)<0.00001}
        func key(_ v:NativeGameBindings.Key)->HID {HID(rawValue:v.rawValue)}
        h.network.legacy=true
        for power in [true,false,true] {
            h.network.vehicles["control"]=Vehicle(id:"control",code:"520",legacyEngine:power)
            _=h.poll()
            expect(r.vehicleEngineRunning==power && r.vehicleInput.engineRunning==power,"Literal owner/renderer handoff used the stale entry vehicle for power")
        }
        h.network.vehicles.removeAll();_=h.poll()
        expect(!r.vehicleInput.engineRunning,"Removed authoritative vehicle retained engine power")
        h.network.legacy=nil;_=h.poll()
        expect(r.vehicleInput.engineRunning,"An independent destination inherited legacy engine authority")
        h.stick.value=CGPoint(x:0.6,y:-0.4);h.nozzleUpPressed=true;h.heldKeys=[key(.w)]
        _=h.poll()
        expect(near(r.vehicleInput.steer,0.6) && near(r.vehicleInput.pitch,-0.4),"idle pad stole touch steering or aircraft nose-down input")
        expect(r.vehicleInput.jets==1,"idle D-pad stole touch nozzle")
        expect(r.airborneAxes == .zero,"touch axes were attributed to a connected pad")
        let touchCar=NativeVehicleDynamics.carResponse(r.vehicleInput)
        expect(touchCar.steering<0 && touchCar.air == .zero,"a connected pad changed the physical wheel/air response to touch")
        p.leftThumbstick.xAxis.value = -0.7;_=h.poll()
        expect(near(r.vehicleInput.steer,-0.7) && near(r.vehicleInput.pitch,-0.4),"pad steering stole independent touch aircraft pitch")
        expect(r.vehicleInput.throttle==1,"steering stick stole keyboard throttle")
        expect(near(r.airborneAxes.x,-0.7) && r.airborneAxes.y==0,"touch pitch leaked into pad-only airborne controls")
        let steerCar=NativeVehicleDynamics.carResponse(r.vehicleInput)
        expect(steerCar.steering>0 && steerCar.air.x != 0 && steerCar.air.y == 0,"mixed pad steering applied an airborne pitch impulse")
        p.leftThumbstick.xAxis.value=0;p.leftThumbstick.yAxis.value=0.8;p.dpad.down.isPressed=true;_=h.poll()
        expect(near(r.vehicleInput.steer,0.6) && near(r.vehicleInput.pitch,-0.8),"pad aircraft pitch stole independent touch steering")
        expect(r.airborneAxes.x==0 && near(r.airborneAxes.y,0.8),"touch steering leaked into pad-only airborne controls")
        let pitchCar=NativeVehicleDynamics.carResponse(r.vehicleInput)
        expect(near(pitchCar.steering,touchCar.steering) && pitchCar.air.x == 0 && pitchCar.air.y != 0,"mixed pad pitch changed touch wheel steering or applied airborne roll")
        expect(r.vehicleInput.throttle==1 && r.vehicleInput.jets == -1,"keyboard pedal or active D-pad nozzle lost")
        p.neutral();h.stick.reset();h.nozzleUpPressed=false;h.heldKeys=[key(.keypadTwo),key(.a),key(.s)]
        _=h.poll()
        expect(r.vehicleInput.jets == -1 && r.vehicleInput.yaw == -1 && r.vehicleInput.throttle == -1,"neutral pad stole keyboard aircraft axes")
        p.rightShoulder.isPressed=true;p.rightTrigger.isPressed=true;_=h.poll()
        expect(r.vehicleInput.yaw == 1 && r.vehicleInput.throttle == 1,"active shoulder or trigger priority changed")
        p.neutral();h.heldKeys=[];h.context.mode = .vehicle("car");r.vehicleKind="car";h.context.nozzle=false
        p.leftThumbstick.xAxis.value=0.03;p.leftThumbstick.yAxis.value=0.5;p.leftTrigger.isPressed=true;_=h.poll()
        expect(near(r.vehicleInput.steer,0.03) && near(r.vehicleInput.lean,0.5) && near(r.vehicleInput.pitch,0.5) && r.vehicleInput.throttle == -1,"pure pad car lean/pitch or trigger changed")
        expect(near(r.airborneAxes.x,0.03) && near(r.airborneAxes.y,0.5),"pure pad lost its airborne controls")
        let pure=NativeVehicleDynamics.carResponse(r.vehicleInput)
        expect(pure.air.x != 0 && pure.air.y != 0,"pure pad lost airborne car torque")
        h.network.originalInputBlocked=true;_=h.poll()
        expect(r.vehicleInput.steer==0 && r.vehicleInput.pitch==0 && r.vehicleInput.throttle==0 && r.airborneAxes == .zero,"disabled gameplay passed vehicle input")
        h.network.originalInputBlocked=false;p.neutral();_=h.poll()
        h.context.mode = .vehicle("helicopter");r.vehicleKind="helicopter";h.heldKeys=[key(.w)];p.leftThumbstick.xAxis.value=0.75;_=h.poll()
        expect(r.vehicleInput.throttle==1 && near(r.vehicleInput.roll,0.75),"helicopter keyboard lift was overwritten by cyclic")
        GCController.attached=[];h.updateControllerPresentation();h.resetControls();h.stick.value=CGPoint(x:-0.4,y:0.2);h.gasPressed=true;_=h.poll()
        expect(r.vehicleInput.throttle==1 && near(r.vehicleInput.pitch,0.2) && near(r.vehicleInput.roll,-0.4) && r.airborneAxes == .zero,"touch aircraft controls failed after disconnect")
        h.stick.reset(); h.gasPressed=false
        for kind in ["plane","helicopter"] {
            h.context.mode = .vehicle(kind); r.vehicleKind=kind
            for (arrow, originalPitch) in [(NativeGameBindings.Key.up,-1.0),(.down,1.0)] {
                h.heldKeys=[key(arrow)]; _=h.poll()
                expect(near(r.vehicleInput.pitch,originalPitch),"Keyboard aircraft direction disagrees with original flight-school controls")
                expect(h.sampledKeys.upDown == Int16(originalPitch*128),"Native aircraft correction changed the original legacy analog axis")
            }
        }
        if !failures.isEmpty {
            FileHandle.standardError.write(Data((failures.joined(separator:"\n")+"\n").utf8))
            exit(1)
        }
    }
    do {
        let (h,p)=setup()
        h.installedWorld = .offline; h.installedWorldReady=true; h.network.isReady=false
        h.currentVehicle = Vehicle(id:"parked",code:"411"); h.context.mode = .vehicle("car")
        let r=h.renderer!
        func sample(_ gas:Int,_ brake:Int,_ label:String) {
            _=h.poll()
            let input=r.vehicleInput
            let matches = input.accelerate == Double(gas)/255 && input.brake == Double(brake)/255 &&
                abs(input.throttle - Double(gas-brake)/255) < 0.000001
            check(matches, label)
        }
        let w=HID(rawValue:NativeGameBindings.Key.w.rawValue),s=HID(rawValue:NativeGameBindings.Key.s.rawValue)
        h.gasPressed=true; h.brakePressed=true; sample(255,255,"Both touch pedals must reach the parked car")
        h.gasPressed=false; h.brakePressed=false; h.heldKeys=[w,s]; sample(255,255,"W and S lost simultaneous pressure")
        h.heldKeys=[w]; p.leftTrigger.travel=Float(150)/255; sample(255,150,"Mixed digital and analog threshold input")
        h.heldKeys=[]; p.rightTrigger.travel=Float(151)/255; sample(151,150,"Unequal pad trigger travel lost")
        p.leftTrigger.travel=Float(151)/255; sample(151,151,"Both triggers above original threshold")
        h.brakePressed=true; sample(151,255,"Touch brake must retain independent controller gas")
        h.brakePressed=false; p.rightTrigger.travel=0.01; p.leftTrigger.travel=0.02; sample(0,0,"Resting trigger noise")
        p.rightTrigger.travel=1; GCController.attached=[]; sample(0,0,"Detached controller retained accelerator")
        h.heldKeys=[s]; sample(0,255,"Keyboard reverse after disconnect")
        h.gasPressed=true; h.presentedViewController=UIViewController(); _=h.poll()
        check(r.vehicleInput.accelerate==nil && r.vehicleInput.brake==nil && r.vehicleInput.throttle==0,"Modal leaked held road pedals")
        close(h); h.installedWorld=nil; h.network.isReady=true; _=h.poll()
        check(r.vehicleInput.accelerate==nil && r.vehicleInput.brake==nil,"Non-installed destination acquired original pedals")
        h.installedWorld = .multiplayer; h.installedServerPlaced=true
        h.heldKeys=[]; h.brakePressed=true; h.gasPressed=true
        sample(255,255,"Installed network driver lost simultaneous car pedals")
        check(h.sampledKeys.keys == (8|32),"Legacy drive input lost an independently held pedal key")
        h.gasPressed=false; sample(0,255,"Network driver's release stuck on accelerator")
        check(h.sampledKeys.keys == 32,"Releasing accelerator cleared the wrong legacy key")
        h.gasPressed=true; h.network.originalInputBlocked=true; _=h.poll()
        check(r.vehicleInput.accelerate==nil && r.vehicleInput.brake==nil && h.sampledKeys.keys==0,"Frozen network driver sent pedals")
        h.network.originalInputBlocked=false; h.installedServerPlaced=false; _=h.poll()
        check(r.vehicleInput.accelerate==nil && h.sampledKeys.keys==0,"Unplaced multiplayer driver sent pedals")
        h.installedServerPlaced=true; r.isPassenger=true; h.brakePressed=true; h.gasPressed=true; _=h.poll()
        check(r.vehicleInput.accelerate==nil && r.vehicleInput.brake==nil,"Car passenger acquired the local driver's original pedals")
        r.isPassenger=false; h.network.usesOriginalWorldProtocol=true; _=h.poll()
        check(r.vehicleInput.accelerate==nil && r.vehicleInput.brake==nil && r.vehicleInput.throttle == -1,"Original browser protocol changed pedal semantics")
        h.network.usesOriginalWorldProtocol=false; h.brakePressed=false; h.gasPressed=false
        var mobileStick=NativeVirtualStickState()
        let origin=CGPoint(x:60,y:60)
        mobileStick.begin(at:origin,bounds:CGRect(x:0,y:0,width:120,height:120))
        for axis:CGFloat in [0.049,0.05,0.051,-0.049,-0.05,-0.051] {
            mobileStick.move(to:CGPoint(x:origin.x+axis*NativeVirtualStickState.travel,y:origin.y))
            h.stick.value=mobileStick.value; _=h.poll()
            check(abs(r.vehicleInput.steer-Double(axis))<0.000001 && NativeVehicleDynamics.carResponse(r.vehicleInput).steering != 0,
                  "Held touch steering was lost at the controller deadzone")
            h.gasPressed.toggle(); _=h.poll()
            check(abs(r.vehicleInput.steer-Double(axis))<0.000001 && h.sampledKeys.leftRight == NativeSAMPInput.axis(Float(axis)),
                  "Polling pedals erased a held mobile steering sample before the next touch move")
        }
    }
    do {
        let (h,p)=setup();h.audio.minigunActive=true;h.resetControls()
        check(!h.audio.minigunActive,"Control cancellation left independent minigun voices active")
        h.audio.minigunActive=true;p.buttonMenu.isPressed=true;_=h.poll()
        check(!h.audio.minigunActive,"Opening the normal menu left minigun voices active")
    }
    do {
        let (h,p)=setup()
        h.network.isReady=false;h.installedWorld = .offline;h.installedWorldReady=true
        p.leftThumbstick.yAxis.value=0.8
        let frame=h.poll()
        check(frame.allowed && frame.forward>0,"controller movement works in the installed world without a connection")
    }
    for state in ["ready","connecting","reconnecting","stopped","freeze","selection"] {
        let (h,p)=setup();h.network.isReady = !["connecting","reconnecting","stopped"].contains(state)
        h.network.originalInputBlocked=state=="freeze";h.legacySelection=state=="selection";_ = h.poll()
        p.buttonMenu.isPressed=true;let frame=h.poll()
        check(h.events==[.pause],"fresh Menu navigates independent of gameplay state: \(state)")
        check(h.renderer?.offlinePresentationActive == false,"presenting a normal menu closes offline render-time admission")
        check(!frame.allowed && !frame.firing && !frame.horn,"same-frame normal modal suppresses gameplay")
        _ = h.poll();check(h.events.count==1,"held Menu never repeats")
        close(h);_ = h.poll();check(h.events.count==1,"held closing Menu never reopens")
        p.buttonMenu.isPressed=false;_ = h.poll();p.buttonMenu.isPressed=true;_ = h.poll()
        check(h.events==[.pause,.pause],"release and fresh Menu works")
    }
    for blocked in ["background","no window","modal"] {
        let (h,p)=setup();if blocked=="background"{h.applicationActive=false};if blocked=="no window"{h.view.window=nil};if blocked=="modal"{h.presentedViewController=UIViewController()}
        p.buttonMenu.isPressed=true;_ = h.poll();check(h.events.isEmpty,"covered navigation does not act")
        h.applicationActive=true;h.view.window=1;h.presentedViewController=nil;h.resetControls();_ = h.poll()
        check(h.events.isEmpty,"held boundary Menu is consumed")
        p.buttonMenu.isPressed=false;_ = h.poll();p.buttonMenu.isPressed=true;_ = h.poll();check(h.events==[.pause],"fresh boundary Menu opens")
    }
    do {let (h,p)=setup();h.resetControls();p.buttonMenu.isPressed=true;_ = h.poll();check(h.events==[.pause],"up-at-reset does not lose next fresh press")}
    do {let (h,p)=setup();GCController.attached=[];_ = h.poll();let next=GCExtendedGamepad();next.buttonMenu.isPressed=true;GCController.attached=[GCController(next)]
        _ = h.poll();check(h.events.isEmpty,"new held controller cannot seed fresh Menu")
        next.buttonMenu.isPressed=false;_ = h.poll();next.buttonMenu.isPressed=true;_ = h.poll();check(h.events==[.pause],"new owner release rearms")
        _ = p}
    do {let (h,p)=setup();let next=GCExtendedGamepad();next.buttonMenu.isPressed=true;GCController.attached=[GCController(next)];_ = h.poll()
        check(h.events.isEmpty,"identity switch without missing poll consumes held Menu");next.buttonMenu.isPressed=false;_ = h.poll();next.buttonMenu.isPressed=true;_ = h.poll();check(h.events==[.pause],"switched owner fresh edge")
        _ = p}
    do {let (h,p)=setup();p.buttonMenu.isPressed=true;p.buttonX.isPressed=true;p.rightTrigger.isPressed=true;p.leftThumbstickButton?.isPressed=true;p.leftThumbstick.yAxis.value=0.8
        let f=h.poll();check(h.events==[.pause]&&h.renderer?.jumps==0 && !f.firing && !f.horn,"Menu owns simultaneous gameplay controls in its opening frame")
        close(h);p.buttonMenu.isPressed=false;let held=h.poll();check(!held.allowed && !held.firing,"Menu release alone cannot rearm held gameplay controls")
        p.buttonMenu.isPressed=true;_ = h.poll();check(h.events==[.pause,.pause],"fresh navigation remains available while gameplay axes are held")}
    do {let (h,p)=setup();let next=GCExtendedGamepad();GCController.attached=[GCController(next)];_ = h.poll();next.buttonMenu.isPressed=true;_ = h.poll()
        check(h.events==[.pause],"new already-up owner preserves first fresh Menu");_ = p}
    for mode in [NativeGameBindings.Mode.foot,.vehicle("car"),.swim,.jetpack,.parachute,.climb] {
        let (h,p)=setup();h.context.mode=mode;h.network.isReady=false;_ = h.poll();p.buttonMenu.isPressed=true;_ = h.poll()
        check(h.events==[.pause],"offline navigation is independent of movement context")
    }
    do {let (h,p)=setup();_=h.trafficVehicleEntry.request(17,at:100);h.resetControls();check(h.trafficVehicleEntry.pending==nil,"Input boundary retained old materialization request");_ = p}
    // Gameplay release-to-rearm remains strict after source/connection replacement.
    for mode in [NativeGameBindings.Mode.foot,.vehicle("car"),.swim,.jetpack,.parachute,.climb] {
        let (h,p)=setup();h.context.mode=mode
        if case .vehicle=mode{h.currentVehicle=Vehicle(id:"new-owner",code:"596");h.renderer?.vehicleKind="car"}
        p.buttonX.isPressed=true;p.rightTrigger.isPressed=true;p.leftThumbstickButton?.isPressed=true;p.leftThumbstick.yAxis.value=0.7
        h.network.isReady=false;h.resetControls();_ = h.poll();h.network.isReady=true;h.resetControls()
        for i in 0..<3 {let f=h.poll(milliseconds:Double(i*100));check(!f.allowed && !f.firing && !f.horn && !f.siren,"held gameplay stays unarmed after reconnect")}
        check(h.renderer?.jumps==0 && !h.events.contains(.attack),"no stale jump/fire dispatch")
        p.neutral();_ = h.poll(milliseconds:350);let neutral=h.poll(milliseconds:360);check(neutral.allowed,"genuine full neutral rearms")
    }
    do {let (h,p)=setup();h.currentVehicle=Vehicle(id:"emergency",code:"596");h.context.mode = .vehicle("car")
        p.leftThumbstickButton?.isPressed=true;_ = h.poll(milliseconds:0);h.network.isReady=false;h.resetControls();_ = h.poll(milliseconds:50)
        h.network.isReady=true;h.resetControls();_ = h.poll(milliseconds:100);p.neutral();let f=h.poll(milliseconds:150)
        check(!f.siren,"canceled held horn cannot become a stale short-tap siren edge")
        p.leftThumbstickButton?.isPressed=true;_ = h.poll(milliseconds:200);p.leftThumbstickButton?.isPressed=false;let tapped=h.poll(milliseconds:250)
        check(tapped.siren,"fresh real horn tap retains siren mapping")}
    do {let (h,p)=setup();p.buttonX.isPressed=true;_ = h.poll();check(h.renderer?.jumps==1,"fresh X still jumps")
        p.neutral();_ = h.poll();p.rightTrigger.isPressed=true;_ = h.poll();_ = h.poll();check(h.events.filter{$0 == .attack}.count==1,"fresh RT preserves native edge ownership")
        p.neutral();_ = h.poll();p.buttonY.isPressed=true;_ = h.poll();check(h.events.contains(.enter),"fresh Y still enters")}
    print("Controller navigation PASS \(checks) literal-owner checks")
}

#if CONTROLLER_PROFILES
// Actual selection/presentation owners and cancellation, not physical hardware.
do {
    GCController.attached=[]
    let h=Harness();h.updateControllerPresentation()
    check(!h.gameplayTouchControls.isHidden && h.gameplayTouchControls.isUserInteractionEnabled,"No pad keeps touch usable")
    let control=UIControl(),gesture=UIGestureRecognizer()
    control.gestureRecognizers=[gesture];h.gameplayTouchControls.subviews=[control]
    h.run=true;h.firePressed=true;h.gasPressed=true;h.aiming=true;h.stick.value=CGPoint(x:1,y:0)
    h.touchZoomIn=true;h.touchZoomOut=true
    #if TOUCH_AIRCRAFT
    h.rudderLeftPressed=true;h.rudderRightPressed=true
    h.gameplayTouchControls.subviews += [h.rudderLeftButton,h.rudderRightButton]
    #endif
    let pad=GCExtendedGamepad(),device=GCController(pad)
    GCController.attached=[device];h.updateControllerPresentation()
    check(h.gameplayTouchControls.isHidden && !h.gameplayTouchControls.isUserInteractionEnabled && h.gameplayTouchControls.accessibilityElementsHidden,"Auto hides, disables and removes accessibility of whole gameplay touch layer")
    check(!h.run && !h.firePressed && !h.gasPressed && !h.aiming && h.stick.value == .zero,"Connecting releases held touchscreen movement/fire/throttle/aim")
    check(!h.touchZoomIn && !h.touchZoomOut,"Connecting releases held scope zoom")
    #if TOUCH_AIRCRAFT
    check(!h.rudderLeftPressed && !h.rudderRightPressed,"Connecting leaves no hidden touch yaw")
    check(h.rudderLeftButton.cancellations>0 && h.rudderRightButton.cancellations>0,"Connecting did not cancel rudder tracking")
    #endif
    check(control.cancellations==1 && gesture.isEnabled,"Cancels tracked controls without losing configured gesture state")
    check(h.gameplayTouchControls.hitTest(.zero,with:nil)==nil,"Hidden touch regions cannot hit-test")
    control.isHidden=false;h.updateControllerPresentation()
    check(h.gameplayTouchControls.isHidden && control.cancellations==1,"Contextual child reveal cannot reveal parent or repeat cancellation every frame")
    h.appSettings.snapshot.touchControlsAlwaysVisible=true;h.updateControllerPresentation()
    check(!h.gameplayTouchControls.isHidden && h.gameplayTouchControls.isUserInteractionEnabled,"Always Show restores mixed input immediately")
    check(h.gameplayTouchControls.hitTest(.zero,with:nil)==nil,"Empty visible layer passes through rather than stealing touches")
    h.gameplayTouchControls.hitTarget=control
    check(h.gameplayTouchControls.hitTest(.zero,with:nil) === control,"Visible gameplay child remains interactive")
    h.appSettings.snapshot.touchControlsAlwaysVisible=false;h.updateControllerPresentation()
    GCController.attached=[];h.updateControllerPresentation()
    check(!h.gameplayTouchControls.isHidden && !h.gameplayTouchControls.accessibilityElementsHidden && h.controllerGate.needsNeutral,"Last disconnect restores touch and fences stale controller input")
    let snapshot=GCController(GCExtendedGamepad());snapshot.isSnapshot=true
    let touch=GCController(GCExtendedGamepad());touch.productCategory="Touch Controller"
    let virtual=GCController(GCExtendedGamepad());NativePhysicalController.excludeVirtual(virtual)
    GCController.attached=[snapshot,touch,virtual];h.updateControllerPresentation()
    check(h.activeGameController == nil && !h.gameplayTouchControls.isHidden,"Snapshots, Apple touch and registered virtual devices do not hide controls")
    GCController.attached=[]
}
print("PASS actual controller registry/touch presentation ownership; total \(checks) checks; authored platform spies, no physical-controller claim")

#if TOUCH_AIRCRAFT
for kind in ["helicopter","plane"] {for source in ["touch","keyboard","modern","classic"] {for right in [false,true] {
    let (h,p)=setup()
    if source=="touch" || source=="keyboard" {GCController.attached=[];_=h.poll()}
    h.currentVehicle=Vehicle(id:"aircraft-yaw",code:kind=="plane" ? "593":"487")
    h.context=NativeGameBindings.Context(mode:.vehicle(kind))
    h.renderer?.driving=true;h.renderer?.vehicleKind=kind
    if source=="touch" {h.rudderLeftPressed = !right;h.rudderRightPressed=right}
    else if source=="keyboard" {h.heldKeys=[HID(rawValue:(right ? NativeGameBindings.Key.d:NativeGameBindings.Key.a).rawValue)]}
    else if source=="modern" {p.leftShoulder.isPressed = !right;p.rightShoulder.isPressed=right}
    else {
        h.appSettings.snapshot.controllerPreset = NativeGameBindings.ControllerPreset.classic.rawValue
        _=h.poll() // Admit a real neutral frame after changing the preset.
        p.leftTrigger.isPressed = !right;p.rightTrigger.isPressed=right
    }
    let frame=h.poll()
    check(frame.sideways==(right ? 1:-1) && h.renderer?.vehicleInput.yaw==(right ? 1:-1),"Actual aircraft yaw lost its device-independent physics path: "+source)
    check(h.sampledKeys.keys & 320 == (right ? 64:256),"Actual aircraft control did not reach original shoulder key flags: "+source)
    h.rudderLeftPressed=false;h.rudderRightPressed=false;h.heldKeys=[];p.neutral();_=h.poll()
    check(h.sampledKeys.keys & 320 == 0,"Released aircraft rudder bit persisted: "+source)
    h.network.originalInputBlocked=true;p.leftShoulder.isPressed=true;_=h.poll()
    check(h.sampledKeys == .init(),"Server-disabled aircraft transmitted held controls")
    GCController.attached=[]
}}}

do {
    let (h,p)=setup();GCController.attached=[];_=h.poll()
    h.currentVehicle=Vehicle(id:"touch-aircraft",code:"520")
    h.context=NativeGameBindings.Context(mode:.vehicle("plane"))
    h.renderer?.driving=true;h.renderer?.vehicleKind="plane"
    h.stick.value=CGPoint(x:0.6,y:-0.4)
    h.rudderLeftPressed=true
    check(h.poll().sideways == -1 && h.renderer?.vehicleInput.yaw == -1,"Actual game poll/physics mapping lost touch rudder without a keyboard or controller")
    h.rudderRightPressed=true
    check(h.poll().sideways==0,"Actual poll failed to neutralize opposed yaw holds")
    h.rudderRightPressed=false;h.heldKeys=[HID(rawValue:NativeGameBindings.Key.d.rawValue)]
    check(h.poll().sideways==1,"Active keyboard yaw did not take priority")
    h.heldKeys=[]
    check(h.poll().sideways == -1,"Neutral keyboard erased remaining touch yaw")
    h.network.originalInputBlocked=true
    check(h.poll().sideways==0 && !h.rudderLeftPressed && !h.rudderRightPressed,"Server freeze retained touch yaw")
    h.network.originalInputBlocked=false
    check(h.poll().sideways==0,"Unfreeze resumed an abandoned rudder hold")
    h.rudderRightPressed=true
    h.present(UIViewController(),animated:false)
    check(!h.rudderRightPressed && h.poll().sideways==0,"Modal presentation retained yaw")
    p.neutral();GCController.attached=[]
}
do {
    let (h,p)=setup()
    h.appSettings.snapshot.touchControlsAlwaysVisible=true;_=h.poll()
    h.currentVehicle=Vehicle(id:"mixed-aircraft",code:"520")
    h.context=NativeGameBindings.Context(mode:.vehicle("plane"))
    h.renderer?.driving=true;h.renderer?.vehicleKind="plane"
    h.rudderLeftPressed=true;p.leftThumbstick.xAxis.value=0.6
    check(h.poll().sideways == -1 && (h.renderer?.vehicleInput.steer ?? 0)>0,"Independent pad roll erased touch yaw in Always Show mode")
    p.rightShoulder.isPressed=true
    check(h.poll().sideways==1,"Active physical rudder did not take priority")
    p.rightShoulder.isPressed=false
    check(h.poll().sideways == -1,"Neutral physical rudder erased mixed touch yaw")
    h.context.mode = .vehicle("car");h.renderer?.vehicleKind="car"
    check(h.poll().sideways==0,"Held aircraft yaw leaked into a road vehicle")
    p.neutral();GCController.attached=[]
}
#endif

do {
    let (h,p)=setup()
    h.appSettings.snapshot.controllerPreset=1;_=h.poll()
    h.context=NativeGameBindings.Context(gun:true)
    p.leftTrigger.isPressed=true;_=h.poll()
    check(h.events.last == .weaponPrevious && !h.aiming && h.renderer?.weaponTriggerHeld == false,"Classic L2 cycles instead of aiming/firing through actual game poll")
    p.neutral();_=h.poll();p.rightShoulder.isPressed=true;_=h.poll()
    check(h.aiming && h.events.last != .weaponNext,"Classic R1 aims without changing weapon")
    p.leftShoulder.isPressed=true;_=h.poll()
    check(h.renderer?.weaponTriggerHeld == true,"Classic L1 reaches actual weapon trigger owner")
    p.neutral();_=h.poll();h.context=NativeGameBindings.Context(mode:.vehicle("car"));h.currentVehicle=Vehicle(id:"controller-car",code:"411")
    h.renderer?.driving=true;h.renderer?.vehicleKind="car";h.resetControls();_=h.poll()
    p.buttonA.isPressed=true;let gas=h.poll()
    check(gas.forward==1 && h.sampledKeys.keys&8 != 0 && h.renderer?.vehicleHandbrake == false,"Classic A/Cross accelerates through actual physics and canonical legacy key")
    p.buttonA.isPressed=false;p.buttonX.isPressed=true;let braking=h.poll()
    check(braking.forward == -1 && h.sampledKeys.keys&32 != 0 && h.renderer?.vehicleHandbrake == false,"Classic X/Square is brake/reverse, not handbrake")
    p.buttonX.isPressed=false;p.rightShoulder.isPressed=true;_=h.poll()
    check(h.renderer?.vehicleHandbrake == true,"Classic R1 reaches actual car handbrake owner")
    p.neutral();p.rightTrigger.isPressed=true;let peek=h.poll()
    check(peek.forward==0 && h.renderer?.cameraLookDirection=="right","Classic R2 peeks without accelerating")
    h.appSettings.snapshot.controllerPreset=0;let switched=h.poll()
    check(!switched.allowed && switched.forward==0,"Changing preset while trigger held cannot turn peek into acceleration")
    p.neutral();_=h.poll();p.rightTrigger.isPressed=true;let modern=h.poll()
    check(modern.allowed && modern.forward==1 && h.sampledKeys.keys&8 != 0,"Neutral release and fresh Modern RT press reach the same canonical accelerator")
    GCController.attached=[]
}
print("PASS Classic/Modern real poll, driver pedals and neutral preset handoff; total \(checks) checks; no physical-controller claim")

do {
    let p=GCExtendedGamepad(),device=GCController(p);GCController.attached=[device]
    let panel=NativePausePanel()
    p.buttonMenu.isPressed=true;p.buttonA.isPressed=true
    panel.installMenuHandlers()
    func dispatch(_ button:ButtonInput,_ down:Bool) {
        button.isPressed=down;button.pressedChangedHandler?(button,down ? 1:0,down)
        RunLoop.main.run(until:Date().addingTimeInterval(0.01))
    }
    dispatch(p.buttonMenu,true);dispatch(p.buttonA,true)
    check(panel.dismissals==0 && panel.menuButtons.allSatisfy{$0.activations==0},"Opening held Menu/confirm cannot close or activate Pause")
    dispatch(p.buttonA,false);dispatch(p.buttonMenu,false)
    dispatch(p.dpad.down,true);dispatch(p.dpad.down,false)
    dispatch(p.buttonA,true);dispatch(p.buttonA,true);dispatch(p.buttonA,false)
    check(panel.selectedButton==1 && panel.menuButtons[1].activations==1,"Pause Dpad selects and A activates the real selected button once")
    panel.presentedViewController=UIViewController();dispatch(p.buttonB,true)
    check(panel.dismissals==0,"Covered Pause cannot consume back for an Options child")
    panel.presentedViewController=nil;dispatch(p.buttonB,false);dispatch(p.buttonB,true)
    check(panel.dismissals==1,"Fresh B backs out of uncovered Pause")
    let stale=p.buttonA.pressedChangedHandler
    GCController.attached=[GCController(GCExtendedGamepad())]
    stale?(p.buttonA,1,true);RunLoop.main.run(until:Date().addingTimeInterval(0.01))
    check(panel.menuButtons[1].activations==1,"Replaced controller's queued confirm cannot activate Pause")
    panel.restoreMenuHandlers()
    check(p.buttonA.pressedChangedHandler == nil && p.buttonMenu.pressedChangedHandler == nil,"Pause restores inherited input handlers on dismissal")
    GCController.attached=[]
}
print("PASS actual Pause controller selection, confirm/back and owner restoration; total \(checks) checks; no physical-controller claim")

for blocked in [false,true] {
    let (h,p)=setup();let owner=h.activeGameController!
    p.leftThumbstick.yAxis.value=0.7;p.rightTrigger.isPressed=true;p.buttonX.isPressed=true
    h.controllerGate.reset();h.carriedMovementController=owner;h.exitControllerCarry.begin(admitted:true)
    h.network.originalInputBlocked=blocked
    let carried=h.poll()
    check(!carried.allowed && carried.forward==(blocked ? 0:0.7),"Exit carries only admitted movement across the neutral gate")
    check(!carried.firing && !carried.running && h.renderer?.jumps==0,"Held vehicle buttons became foot fire/jump/sprint")
    if !blocked {
        p.rightTrigger.isPressed=false;p.buttonX.isPressed=false
        let neutral=h.poll()
        check(neutral.allowed && neutral.forward==0.7 && !h.exitControllerCarry.pending,"Other inputs rearm without centering continuing movement")
        p.buttonX.isPressed=true;_=h.poll()
        check(h.renderer?.jumps==1,"Fresh jump after rearm was lost")
    }else{check(!h.exitControllerCarry.pending,"Server freeze retained a movement carry")}
    GCController.attached=[]
}
for change in ["release","owner","modal","nan","rightNan"] {
    let (h,p)=setup();let owner=h.activeGameController!
    h.controllerGate.reset();h.carriedMovementController=owner;h.exitControllerCarry.begin(admitted:true)
    p.leftThumbstick.yAxis.value=0.7;p.rightTrigger.isPressed=true
    if change=="release"{p.leftThumbstick.yAxis.value=0}
    if change=="owner"{GCController.attached=[GCController(GCExtendedGamepad())]}
    if change=="modal"{h.presentedViewController=UIViewController()}
    if change=="nan"{p.leftThumbstick.yAxis.value = .nan}
    if change=="rightNan"{p.rightThumbstick.yAxis.value = .nan}
    let frame=h.poll()
    check(frame.forward==0 && !h.exitControllerCarry.pending,"Exit carry survived release/owner/modal/nonfinite boundary: "+change)
    GCController.attached=[]
}
do {
    let (h,p)=setup();h.currentVehicle=Vehicle(id:"car",code:"411")
    h.heldKeys=[HID(rawValue:26)];h.updateExitMovementIntent()
    check(h.renderer?.exitFootIntent==true,"Actual intent owner ignored movement key")
    h.heldKeys=[HID(rawValue:44)];h.updateExitMovementIntent()
    check(h.renderer?.exitFootIntent==false,"Handbrake/sprint alone skips outside close")
    h.heldKeys=[];p.leftThumbstick.xAxis.value=0.4;h.updateExitMovementIntent()
    check(h.renderer?.exitFootIntent==true,"Admitted pad stick did not skip outside close")
    h.network.originalInputBlocked=true;h.updateExitMovementIntent()
    check(h.renderer?.exitFootIntent==false,"Blocked actual owner skipped outside close")
    h.network.originalInputBlocked=false;h.admittedInputController=nil;h.updateExitMovementIntent()
    check(h.renderer?.exitFootIntent==false,"Unadmitted controller supplied exit intent")
    GCController.attached=[]
}
print("PASS actual exit intent and continuing controller movement; total \(checks) checks; physical pad remains unverified")

#endif
