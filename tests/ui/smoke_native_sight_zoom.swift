// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

final class UIButton {
    var isHidden=true,isUserInteractionEnabled=true,cancels=0
    func cancelTracking(with unused:Int?) {cancels+=1}
}
final class ZoomRenderer {
    let gameCamera=NativeGameCamera(persistViews:false)
    var aiming=true,canMaintainFootAim=true,acceptsFootMouseLook=true,equippedWeapon=34
    init(){gameCamera.setInstalledWorldProfile(true)}
    // ACTUAL_RENDERER
    func draw(_ delta:Float)->NativeGameCamera.Frame {
        gameCamera.followFoot(.init(position:.zero,weapon:equippedWeapon,aiming:aiming,
            sight:gameCamera.sightForWeapon(equippedWeapon)),delta:delta)!
    }
}
final class ZoomVC {
    let renderer:ZoomRenderer?=ZoomRenderer()
    let zoomInButton=UIButton(),zoomOutButton=UIButton(),runButton=UIButton(),jumpButton=UIButton()
    let gameplayTouchControls=UIButton()
    var gameStopped=false,acceptsHeldInput=true,aiming=true,jetpackTouchControls=false
    var currentVehicle:Int?,touchZoomIn=false,touchZoomOut=false
    init(){gameplayTouchControls.isHidden=false;_=renderer!.draw(0)}
    // ACTUAL_VC
}
struct Axis {var value:Float=0}
struct PadDevice {var rightTrigger=Axis(),leftTrigger=Axis()}
func actualPad(_ buttons:NativeGameBindings.Pad,context:NativeGameBindings.Context,
               controllerPreset:NativeGameBindings.ControllerPreset,aiming:Bool,renderer:ZoomRenderer?)
    ->(NativeGameBindings.ControllerFrame,NativeGameBindings.Context) {
    let pad=PadDevice(),touchMeleeGuard=false,keyboard=NativeGameBindings.Frame()
    var padFrame=NativeGameBindings.ControllerFrame()
    // ACTUAL_PAD_CONTEXT
    return(padFrame,padContext)
}

@main enum Verify {
    static var checks=0
    static func check(_ ok:Bool,_ message:String){checks+=1;precondition(ok,message)}
    static func horizontal(_ frame:NativeGameCamera.Frame)->Double {
        2*atan(tan(Double(frame.verticalFov)*Double.pi/360)/0.75)*180/Double.pi
    }
    static func settle(_ r:ZoomRenderer)->Double {
        var frame=r.draw(0)
        for _ in 0..<120 {frame=r.draw(1/60)}
        return horizontal(frame)
    }
    static func main(){
        typealias B=NativeGameBindings
        let scope=B.Context(sightZoom:true),plain=B.Context()
        for key in [B.Key.x,.pageUp] {
            check(B.keyboard([key.rawValue],context:scope).zoomIn,"PC zoom-in key missing")
            check(!B.keyboard([key.rawValue],context:plain).zoomIn,"ordinary foot zoom")
        }
        for key in [B.Key.z,.pageDown] {check(B.keyboard([key.rawValue],context:scope).zoomOut,"PC zoom-out key missing")}
        for preset in [B.ControllerPreset.modern,.classic] {
            for inward in [true,false] {
                var button=B.Pad();if inward{button.x=true}else{button.a=true}
                let f=B.controller(button,triggers:.zero,context:scope,preset:preset)
                check(f.zoomIn==inward && f.zoomOut != inward && !f.jump && !f.sprint,"scope face buttons jump/sprint")
                check(!B.padActions(button,previous:.init(),context:scope,preset:preset).contains(.jump),"scope jump edge")
            }
            var buttons=B.Pad()
            if preset == .modern {buttons.lt=true;buttons.lb=true}else{buttons.rb=true;buttons.lt=true}
            let r=ZoomRenderer() // Scope is not rendered yet: simultaneous target must still reserve zoom.
            let (f,c)=actualPad(buttons,context:plain,controllerPreset:preset,aiming:false,renderer:r)
            check(c.sightZoom && f.zoomIn,"simultaneous target/zoom missed scope context")
            check(!B.padActions(buttons,previous:.init(),context:c,preset:preset).contains(.weaponPrevious),"zoom switched weapon")
            check(B.padActions(buttons,previous:.init(),context:plain,preset:preset).contains(.weaponPrevious),"ordinary weapon cycle lost")
        }
        var finals:[Double]=[]
        for hz in [15,30,60,120,144] {
            let vc=ZoomVC(),r=vc.renderer!
            vc.updateSightZoomControls()
            check(!vc.zoomInButton.isHidden && vc.runButton.isHidden && vc.jumpButton.isHidden,"scope controls do not replace run/jump")
            vc.pressSightZoomIn()
            for _ in 0..<hz {
                vc.advanceSightZoom(keyboard:.init(),pad:.init(),active:true,delta:1/Float(hz));_=r.draw(1/Float(hz))
            }
            vc.releaseSightZoom(vc.zoomInButton)
            let zoom=settle(r);finals.append(zoom)
            let expected=70*pow(1.0255,-50.0)
            check(abs(zoom-expected)<0.6,"elapsed zoom differs from retained response at \(hz) Hz")
            for _ in 0..<hz {vc.advanceSightZoom(keyboard:.init(),pad:.init(),active:true,delta:1/Float(hz));_=r.draw(1/Float(hz))}
            check(abs(settle(r)-zoom)<0.001,"release retained zoom")
            vc.touchZoomIn=true;vc.touchZoomOut=true
            vc.advanceSightZoom(keyboard:.init(),pad:.init(),active:true,delta:0.1)
            check(abs(settle(r)-zoom)<0.001,"opposing touches did not cancel")
            vc.touchZoomIn=false;vc.touchZoomOut=false
            let before=settle(r)
            for dt:Float in [0,-1,.nan,.infinity,1] {r.advanceCameraSightZoom(direction:-1,delta:dt)}
            r.zoomCameraSight(0);r.zoomCameraSight(.nan);r.zoomCameraSight(.infinity)
            check(abs(settle(r)-before)<0.001,"invalid delta or zero wheel changed zoom")
            vc.pressSightZoomIn();vc.advanceSightZoom(keyboard:.init(),pad:.init(),active:false,delta:0.1)
            check(!vc.touchZoomIn && !vc.touchZoomOut && abs(settle(r)-before)<0.001,"blocked input leaked zoom")
            vc.pressSightZoomIn();vc.cancelSightZoomTouch();check(!vc.touchZoomIn && vc.zoomInButton.cancels>0,"reset held zoom")
            for field in 0..<2 {
                vc.gameplayTouchControls.isHidden=field==0;vc.gameplayTouchControls.isUserInteractionEnabled=field==0
                vc.pressSightZoomIn();vc.pressSightZoomOut();check(!vc.touchZoomIn && !vc.touchZoomOut,"hidden/disabled controller-mode touch generated zoom")
            }
            vc.gameplayTouchControls.isHidden=false;vc.gameplayTouchControls.isUserInteractionEnabled=true
            for _ in 0..<3*hz {r.advanceCameraSightZoom(direction:-1,delta:1/Float(hz));_=r.draw(1/Float(hz))}
            check(abs(settle(r)-15)<0.6,"minimum scope FOV")
            for _ in 0..<3*hz {r.advanceCameraSightZoom(direction:1,delta:1/Float(hz));_=r.draw(1/Float(hz))}
            check(abs(settle(r)-70)<0.6,"maximum scope FOV")
            r.aiming=false;vc.aiming=false;_=r.draw(0);vc.updateSightZoomControls()
            check(!vc.canUseSightZoom && vc.zoomInButton.isHidden && !vc.runButton.isHidden,"scope exit retained controls")
            r.zoomCameraSight(-2);r.advanceCameraSightZoom(direction:-1,delta:0.1)
            r.aiming=true;vc.aiming=true;_=r.draw(0);check(abs(settle(r)-70)<0.6,"inactive scope retained zoom command")
            r.canMaintainFootAim=false;check(!vc.canUseSightZoom,"ineligible combat retained scope input")
        }
        check(finals.max()!-finals.min()!<0.7,"refresh-dependent held zoom")
        let vc=ZoomVC(),r=vc.renderer!;r.zoomCameraSight(-2)
        check(settle(r)<69,"wheel zoom never reaches camera")
        let prior=settle(r);r.acceptsFootMouseLook=false
        check(!r.canZoomCameraSight && !vc.canUseSightZoom,"scripted, spectator or occupied camera accepted sight input")
        r.zoomCameraSight(-2);r.advanceCameraSightZoom(direction:-1,delta:0.1)
        check(abs(settle(r)-prior)<0.001,"server camera ownership accepted a held/wheel zoom request")
        r.acceptsFootMouseLook=true
        r.equippedWeapon=22;_=r.draw(0);check(!r.canZoomCameraSight && !r.supportsCameraSightZoom,"ordinary gun accepted scope zoom")
        print("PASS \(checks) sight zoom checks: actual native camera/bindings/VC/renderer owners; 15–144Hz, touch holds/cancel, keyboard, controller contexts and invalid input. Authored platform carriers; no physical controller or retail timing claim.")
    }
}
