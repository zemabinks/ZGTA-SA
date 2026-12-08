#!/usr/bin/env python3
"""Literal GVC controller polling/dispatch owner regression; no hardware/UI.

--prepare-only freezes the carrier without invoking Swift. Historical mode uses
an unchanged older checkout and expects the diagnosed offline Menu loss.
"""

import sys as _zgta_sys
from pathlib import Path as _zgta_Path
_ZGTA_ROOT = _zgta_Path(__file__).resolve().parents[2]
if str(_ZGTA_ROOT) not in _zgta_sys.path: _zgta_sys.path.insert(0, str(_ZGTA_ROOT))

import argparse,hashlib,json,pathlib,shutil,subprocess,tempfile
ROOT=pathlib.Path(__file__).resolve().parents[2]

def method(source,marker):
    start=source.index(marker);brace=source.index('{',start);level=1;end=brace+1
    while level:
        level+=(source[end]=='{')-(source[end]=='}');end+=1
    return source[start:end].replace('private ','').replace('@objc ','')

def main():
    p=argparse.ArgumentParser();p.add_argument('--prepare-only',action='store_true');p.add_argument('--baseline',type=pathlib.Path);p.add_argument('--expect-historical-drop',action='store_true');a=p.parse_args()
    root=(a.baseline or ROOT).resolve();out=ROOT/'local-only/research/input-audit-117';out.mkdir(parents=True,exist_ok=True)
    names=['ios/App/NativeGameViewController.swift','ios/App/NativeGameInput.swift','ios/App/NativeGameBindings.swift','ios/App/NativeVehicleHornController.swift','ios/App/NativeGameAudio.swift']
    inputs={n:(root/n).read_text() for n in names};vc=inputs[names[0]]
    traffic=ROOT/'ios/App/NativeTrafficVehicleEntry.swift'
    inputs['ios/App/NativeTrafficVehicleEntry.swift']=traffic.read_text()
    availability=vc.index('        var acceptsInput = active && presentedViewController == nil &&')
    availability_end=vc.index('\n',vc.index('        inputWasAvailable = acceptsInput',availability))
    select='        updateControllerPresentation()' if '        updateControllerPresentation()\n        let controller = activeGameController?.extendedGamepad' in vc else '        let controller = GCController.controllers().compactMap(\\.extendedGamepad).first'
    owner_new='        pollControllerMenu(controller)' in vc
    top=vc[vc.rfind(select,0,availability):availability_end] if owner_new else vc[availability:availability_end]
    local_start=vc.index('        var forward = Float(-stick.value.y)',availability)
    local_end=vc.index('\n',vc.index('        var gamepadAttacking = keyboard.attack',local_start))
    locals_=vc[local_start:local_end]
    gate_start=vc.find('        var vehiclePadAxes =',local_end)
    if gate_start < 0:gate_start=vc.index('        var controllerAllowed = false',local_end)
    gate_end=vc.index('\n        acceptsInput = acceptsInput && presentedViewController == nil',gate_start)
    gate=vc[gate_start:gate_end]
    if not owner_new:gate=select+'\n'+gate
    # Literal same-frame modal suppression and combat/horn output owners.
    block_start=vc.index('        // Opening a panel from a controller',gate_end)
    block_end=vc.index('        // Pad jump edges',block_start)
    blocked=vc[block_start:block_end]
    horn_start=vc.find('        let hornVehicle=',block_end)
    if horn_start < 0:horn_start=vc.index('        let hornState=audio.vehicleHornInput',block_end)
    horn_end=vc.index('\n',vc.index('        lastAttackButton = gamepadAttacking',horn_start))
    fight_start=vc.index('        let canFight = acceptsInput',horn_end)
    fight_end=vc.index('\n',vc.index('        renderer?.weaponTriggerHeld = canFight',fight_start))
    wire_start=vc.find('        var legacyInput=NativeSAMPInput.State()',horn_end)
    wire_pedals = ''
    if wire_start >= 0:
        wire_pedals=vc[wire_start:vc.index('        legacyInput.crouch=',wire_start)]
        wire_pedals+='\n        sampledKeys = NativeSAMPInput.encode(legacyInput)'
    pedal_end=vc.index('        let walking =',horn_end)
    pedals=vc[horn_end:pedal_end]
    pad_owner=next(line for line in vc.splitlines() if 'renderer?.vehicleControllerInput =' in line)
    brake_start=vc.index('        let handbrakeInput = ')
    handbrake=vc[brake_start:vc.index('        renderer?.vehicleControllerInput =',brake_start)]

    move_start=vc.index('            renderer?.move(forward: forward',pedal_end)
    move=vc[move_start:vc.index('\n            reconcileAimOwnership()',move_start)]
    if 'surfaceSwimStick:' in move:
        start = vc.index('        if !acceptsInput || currentVehicle != nil { footMovementFromStick = false }', pedal_end)
        move = vc[start:vc.index('        renderer?.beginGameplayFrame()', start)] + move
    for n in ['ios/App/NativeWorldRenderer.swift','ios/App/NativeVehicleDynamics.swift']:
        inputs[n]=(root/n).read_text()
    render=inputs['ios/App/NativeWorldRenderer.swift']; dynamics=inputs['ios/App/NativeVehicleDynamics.swift']
    axes=next(line for line in render.splitlines() if 'var vehicleControllerInput =' in line)
    mapping=render[render.index('                input.throttle = Double(throttle)'):render.index('                if vehicleKind=="helicopter" {input.drive')]
    engine_start=vc.find('        if network.legacy != nil, let vehicle = currentVehicle {')
    engine_owner='' if engine_start<0 else vc[engine_start:vc.index('        if availableMouseInput != nil',engine_start)]
    if engine_owner:
        mapping=next(line for line in render.splitlines() if 'input.engineRunning = vehicleEngineRunning' in line)+'\n'+mapping
    air='input.airbornePadControl' if 'var airbornePadControl:' in dynamics else 'input.pad ? SIMD2(input.steer,input.lean) : .zero'
    running='\n'.join(x for x in vc.splitlines() if x.strip().startswith(('let touchRun =','let running = acceptsInput')))
    held_aim=''
    if 'renderer?.updateJetpackSteering(' in vc:
        held_aim = next(line for line in vc.splitlines() if line.strip().startswith('let heldAim='))
        routing = method(vc, '        if jetpackTouchControls, acceptsInput {')
        aim_update = next(line for line in vc.splitlines() if line.strip().startswith('if let cameraAim=NativeGameBindings.cameraAimUpdate('))
        aim_previous = next(line for line in vc.splitlines() if line.strip() == 'lastGamepadAim=heldAim')
        running = aim_update + '\n' + aim_previous + '\n' + routing + '\n' + running
    markers=['private var canNavigateMenus:','private var acceptsHeldInput:','private func resetControls()',
             'private func updateExitMovementIntent()',
             'private func performBinding(','@objc private func jump()',
             'override func present(_ viewControllerToPresent:']
    if owner_new:markers+=['private func resetControllerMenuInput()','private func pollControllerMenu(']
    if 'private func updateControllerPresentation()' in vc:markers+=['private func updateControllerPresentation()']
    if 'private func cancelSightZoomTouch()' in vc:
        markers+=['private var canUseSightZoom:','private func cancelSightZoomTouch()',
                  'private func updateSightZoomControls()', 'private func advanceSightZoom(']
    drag_method = 'private func usesFootLookDrag(' if 'private func usesFootLookDrag(' in vc else 'private func usesTouchPitchDrag('
    touch_pitch = drag_method in vc
    if touch_pitch:
        markers.extend(['private var canUseMouseLook:', drag_method])
    if 'private func cancelTrafficApproach()' in vc:
        markers.append('private func cancelTrafficApproach()')
    touch_aircraft='private func cancelTouchRudder()' in vc
    if touch_aircraft:markers.append('private func cancelTouchRudder()')
    methods='\n'.join(method(vc,m) for m in markers)
    session=method(vc,'private var sessionPlayable:') if 'private var sessionPlayable:' in vc else 'var sessionPlayable:Bool { network.isReady }'
    methods=methods+'\n'+session
    audio=inputs[names[4]]
    audio_methods=method(audio,'    func cancelHornInput()')+'\n'+method(audio,'    func vehicleHornInput(')
    skeleton=(ROOT/'tests/ui/smoke_native_controller_navigation.swift').read_text()
    generated=skeleton.replace('// ACTUAL_AUDIO_METHODS',audio_methods).replace('// ACTUAL_OWNER_METHODS',methods)
    generated=generated.replace('// DYNAMICS_INPUT',method(dynamics,'    struct Input {')).replace('// RENDER_PAD_OWNER',axes)
    generated=generated.replace('// RENDER_VEHICLE_INPUT',mapping).replace('// AIRBORNE_AXES','return '+air)
    condition='        if airbornePad != .zero &&' if 'var airbornePadControl:' in dynamics else '        if input.pad &&'
    airborne=('let airbornePad=input.airbornePadControl\n' if 'var airbornePadControl:' in dynamics else '')+method(dynamics,condition)
    response = 'steering = table.lock * Double.pi / 180 *'
    if 'steering = configuration.steeringAngle(' in dynamics:
        response = 'steering = configuration.steeringAngle('
        configuration = 'struct Configuration { let kind="car"; let table=(model:400,lock:30.0)\n'+method(dynamics,'func steeringAngle(')+'\n}'
        generated = generated.replace('struct Configuration { let kind="car" }', configuration)
    curve='\n'.join(next(line for line in dynamics.splitlines() if line.strip().startswith(x)) for x in ('steeringInput = Self.clamp(steeringInput +', response))
    generated=generated.replace('// ACTUAL_CAR_RESPONSE',curve+'\n'+airborne)
    body='''
    func poll(milliseconds:Double=0) -> PollFrame {
        let active=applicationActive && view.window != nil
        let delta:Float=1.0/60.0,link=Link(timestamp:milliseconds/1000)
'''+top+'\n'+locals_+'\n'+gate+'\n'+held_aim+'\n'+blocked+'\n'+vc[horn_start:horn_end]+'\n'+pedals+'\n'+running+'\n'+engine_owner+'\n'+handbrake+'\n'+pad_owner+'\n'+vc[fight_start:fight_end]+'\n'+wire_pedals+'\n        let step = Double(delta)\n'+move+'''
        return PollFrame(allowed:controllerAllowed,forward:forward,sideways:sideways,running:running,
                         firing:renderer?.weaponTriggerHeld == true,horn:renderer?.vehicleHorn == true,siren:renderer?.vehicleSiren == true)
    }
'''
    generated=generated.replace('// ACTUAL_POLL_OWNER',body)
    if 'private func selectMenuButton(' in (root/'ios/App/NativePausePanel.swift').read_text():
        pause='ios/App/NativePausePanel.swift';inputs[pause]=(root/pause).read_text()
        pause_methods='\n'.join(method(inputs[pause],marker) for marker in ['private func restoreMenuHandlers()','private func selectMenuButton(','private func installMenuHandlers()'])
        generated=generated.replace('// ACTUAL_PAUSE_MENU_METHODS',pause_methods)

    if 'private func updateControllerPresentation()' in vc:
        support='ios/App/NativeControllerSupport.swift'
        inputs[support]=(root/support).read_text()
        generated=generated.replace('// ACTUAL_CONTROLLER_SUPPORT',inputs[support].replace('import UIKit','').replace('import GameController',''))
    else:
        generated=generated.replace('// ACTUAL_CONTROLLER_SUPPORT','enum NativePhysicalController {static func active()->GCController? {GCController.controllers().first}}')

    generated=generated.replace('// EXPECTED_HISTORICAL',f'let expectedHistorical={str(a.expect_historical_drop).lower()}')
    # Historical carriers must use the property names of their supplied source.
    # Keep the older Menu regression runnable as camera ownership expands.
    if 'mouseOwnsCameraLook' not in vc:
        generated=generated.replace('mouseOwnsCameraLook','mouseOwnsFootLook')
    if 'var acceptsMouseLook:' not in render:
        generated=generated.replace('acceptsMouseLook','acceptsFootMouseLook')
    work=pathlib.Path(tempfile.mkdtemp(prefix='controller-owner-',dir=out));(work/'main.swift').write_text(generated)
    compile_inputs=[]
    for name in [*names[1:4],'ios/App/NativeAppSettings.swift','ios/App/NativeVehicleExitInput.swift']:
        if name not in inputs:inputs[name]=(root/name).read_text()
        target=work/pathlib.Path(name).name;target.write_text(inputs[name]);compile_inputs.append(str(target))
    samp_name='ios/App/NativeSAMPInput.swift'
    inputs[samp_name]=(ROOT/samp_name).read_text()
    samp_copy=work/'NativeSAMPInput.swift';samp_copy.write_text(inputs[samp_name]);compile_inputs.append(str(samp_copy))
    traffic_copy=work/'NativeTrafficVehicleEntry.swift';traffic_copy.write_text(inputs['ios/App/NativeTrafficVehicleEntry.swift']);compile_inputs.append(str(traffic_copy))
    exe=work/'verify';command=['xcrun','swiftc','-j','1','-O','-whole-module-optimization','-num-threads','1','-swift-version','5','-module-cache-path',str(out/'modules'),*compile_inputs,str(work/'main.swift'),'-o',str(exe)]
    if 'private func updateControllerPresentation()' in vc: command.extend(['-D','CONTROLLER_PROFILES'])
    if touch_pitch: command.extend(['-D','RELATIVE_FOOT_PITCH'])
    if 'private func usesFootLookDrag(' in vc: command.extend(['-D','RELATIVE_FOOT_LOOK'])
    if touch_aircraft:command.extend(['-D','TOUCH_AIRCRAFT'])
    manifest={'prepared':True,'compiled':False,'executed':False,'sourceRoot':str(root),'historical':a.expect_historical_drop,
              'sourceHashes':{n:hashlib.sha256(v.encode()).hexdigest() for n,v in inputs.items()},
              'testHashes':{n:hashlib.sha256((ROOT/n).read_bytes()).hexdigest() for n in ['tests/ui/smoke_native_controller_navigation.py','tests/ui/smoke_native_controller_navigation.swift']},
              'carrier':str(work/'main.swift'),'carrierSHA256':hashlib.sha256(generated.encode()).hexdigest(),'command':command,
              'scope':'Actual extracted poll/gate/dispatch/reset/present/audio owner source with authored UIKit/GameController spies; no real UIKit/controller/device'}
    mp=work/'manifest.json';mp.write_text(json.dumps(manifest,indent=2)+'\n')
    print(mp,flush=True)
    if a.prepare_only:return
    subprocess.run(command,check=True,timeout=180)
    result=subprocess.run([str(exe)],capture_output=True,text=True,timeout=30)
    if result.returncode:
        print(result.stdout+result.stderr,flush=True);result.check_returncode()
    manifest.update(compiled=True,executed=True,output=result.stdout);mp.write_text(json.dumps(manifest,indent=2)+'\n')
    (out/('historical-result.json' if a.expect_historical_drop else 'current-result.json')).write_text(json.dumps(manifest,indent=2)+'\n')
    print(result.stdout,end='')
if __name__=='__main__':main()
