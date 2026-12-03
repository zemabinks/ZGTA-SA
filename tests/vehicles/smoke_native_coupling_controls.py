#!/usr/bin/env python3
"""Actual GameVC coupling, spectator publication and working touch dispatch.

Renderer/network/button carriers are explicit spies. These checks do not send
packets, render a camera, or reproduce a physical vehicle/wreck simulation.
"""

import sys as _zgta_sys
from pathlib import Path as _zgta_Path
_ZGTA_ROOT = _zgta_Path(__file__).resolve().parents[2]
if str(_ZGTA_ROOT) not in _zgta_sys.path: _zgta_sys.path.insert(0, str(_ZGTA_ROOT))

from pathlib import Path
import hashlib,json,subprocess,tempfile
from tests.movement.smoke_native_climb_runtime import function
ROOT=Path(__file__).resolve().parents[2]
OUT=ROOT/'local-only/research/coupling-integration';OUT.mkdir(parents=True,exist_ok=True)
FILES=['ios/App/NativeGameViewController.swift','ios/App/NativeGameBindings.swift','ios/App/NativeVehicleCoupling.swift','ios/App/NativeMultiplayerClient.swift','ios/App/ServerAddress.swift','ios/App/NativeInventoryPrediction.swift','ios/App/NativeOriginalWorldArsenal.swift','ios/App/NativeWeaponState.swift','tests/vehicles/smoke_native_coupling_controls.py','tests/vehicles/smoke_native_coupling_controls.swift','ios/App/NativeVehicleDamageController.swift','ios/App/NativePersonalFlightController.swift']
def main():
 inputs={n:(ROOT/n).read_bytes() for n in FILES};vc=inputs[FILES[0]].decode();mp=inputs[FILES[3]].decode();coupling=inputs[FILES[2]].decode()
 markers=['private func requestVehicleCoupling(','private func sendCurrentPosition(','private func completeVehicleExit(',
  'private func updateAuxiliaryControls(','private func setDrivingControls(','private func updateMovementTouchControls(','@objc private func toggleCrouch()',
  '@objc private func pressNozzleUp()','@objc private func pressNozzleDown()','@objc private func releaseNozzleUp()','@objc private func releaseNozzleDown()',
  'private var usingPistol:','private var usingMelee:','private var magazine:','private var reserve:']
 markers += ['@objc private func '+name+'()' for name in ('pressGas','releaseGas','pressBrake','releaseBrake','pressHandbrake','releaseHandbrake')]
 methods='\n'.join(function(vc,m).replace('@objc ','').replace('private ','') for m in markers)
 callbacks='\n'.join(function(vc,m) for m in ['        network.onInventoryConnection =','        network.onCouplings =','        renderer?.onCouplingRequest ='])
 reset=next(line.strip() for line in vc.splitlines() if line.strip().startswith('hornPressed = false; bunnyHopPressed=false;'))+'\n'+next(line.strip() for line in vc.splitlines() if line.strip().startswith('renderer?.vehicleWorkingControl=0;vehicleTuck=0'))
 axis=next(line.strip() for line in vc.splitlines() if line.strip().startswith('renderer?.vehicleWorkingControl = acceptsInput'))
 position=function(mp,'    func sendPosition(');position=position[:position.index('{')]
 exit_method=function(mp,'    func sendExit(');exit_method=exit_method[:exit_method.index('{')]
 spectator=function(mp,'    @discardableResult func sendSpectatorPosition(');spectator=spectator[:spectator.index('{')]
 types='\n'+function(mp,'struct NativeVehicleSeatSession {')+'\n'+function(mp,'struct RemoteVehicle {')+'\n'+function(mp,'struct NativeCouplingLink:')+'\nfinal class NativeVehicleCoupling {\n'+function(coupling,'    enum Kind:')+'\n'+function(coupling,'    struct Request:')+'\n}\n'
 event=function(inputs['ios/App/NativeVehicleDamageController.swift'].decode(),'    struct Event {')
 types+='\nenum NativeBikeEjection {typealias V=SIMD3<Double>;'+event+'}\n'
 source='import Foundation\nimport simd\n'+types
 # The runtime below dispatches the actual handlers. Check the release events
 # installed by UIKit as well, including cancellation and release off-button.
 hud=function(vc,'private func installHUD()')
 for button,press,release in [('gasButton','pressGas','releaseGas'),('brakeButton','pressBrake','releaseBrake'),('handbrakeButton','pressHandbrake','releaseHandbrake')]:
  events=''.join(hud.split())
  assert button+'.addTarget(self,action:#selector('+press+'),for:.touchDown)' in events
  assert button+'.addTarget(self,action:#selector('+release+'),for:[.touchUpInside,.touchUpOutside,.touchCancel])' in events
 assert 'pressFlightBrake' not in hud
 frame_markers=['let touchRun =','let touchJump =','let running = acceptsInput','renderer?.personalFlightDown=acceptsInput','renderer?.personalFlightBrake=acceptsInput']
 frame='\n'.join(next(line.strip() for line in vc.splitlines() if line.strip().startswith(marker)) for marker in frame_markers)
 source +='\n'+inputs['ios/App/NativePersonalFlightController.swift'].decode()
 source+='\n'+'\n'.join(inputs[n].decode() for n in ['ios/App/NativeGameBindings.swift','ios/App/ServerAddress.swift','ios/App/NativeInventoryPrediction.swift','ios/App/NativeOriginalWorldArsenal.swift','ios/App/NativeWeaponState.swift'])
 source+='\n'+inputs['tests/vehicles/smoke_native_coupling_controls.swift'].decode().replace('// ACTUAL_METHODS',methods).replace('// ACTUAL_CALLBACKS',callbacks).replace('// ACTUAL_RESET_AUX',reset).replace('// ACTUAL_AXIS',axis)
 source=source.replace('// ACTUAL_FLIGHT_FRAME',frame)
 source=source.replace('// ACTUAL_POSITION_SIGNATURE',position).replace('// ACTUAL_EXIT_SIGNATURE',exit_method)
 source=source.replace('// ACTUAL_SPECTATOR_SIGNATURE',spectator)
 with tempfile.TemporaryDirectory(prefix='run-',dir=OUT) as temp:
  p=Path(temp);(p/'main.swift').write_text(source);exe=p/'verify'
  compiled=subprocess.run(['xcrun','swiftc','-whole-module-optimization','-Onone','-num-threads','1','-module-cache-path',str(OUT/'modules'),str(p/'main.swift'),'-o',str(exe)],capture_output=True,text=True,timeout=900)
  (OUT/'compile.log').write_text(compiled.stdout+compiled.stderr)
  if compiled.returncode:print(compiled.stdout+compiled.stderr);compiled.check_returncode()
  result=subprocess.run([str(exe)],capture_output=True,text=True)
  (OUT/'report.json').write_text(json.dumps({'status':'PASS' if result.returncode==0 else 'FAIL','output':result.stdout+result.stderr,
   'sourceHashes':{n:hashlib.sha256(v).hexdigest() for n,v in inputs.items()},
   'limits':['Extracted actual GameVC methods and callbacks plus real bindings/inventory/request types; controlled Renderer/network/button carriers',
             'Spectator camera eye is supplied by a Renderer spy; actual dispatch preserves its exact value, axes and keys without ordinary position traffic',
             'No UIKit rendering, physical controller, native joint, wreck callback, or retail runtime claim; URLSession packet ordering has a separate real wire gate']},indent=2)+'\n')
  print(result.stdout,end='');print(result.stderr,end='');result.check_returncode()
if __name__=='__main__':main()
