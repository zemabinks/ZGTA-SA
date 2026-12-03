#!/usr/bin/env python3
"""Compile the actual Renderer vehicle mapping against real native bodies."""

import sys as _zgta_sys
from pathlib import Path as _zgta_Path
_ZGTA_ROOT = _zgta_Path(__file__).resolve().parents[2]
if str(_ZGTA_ROOT) not in _zgta_sys.path: _zgta_sys.path.insert(0, str(_ZGTA_ROOT))

from pathlib import Path
import os
import platform
import re
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]
CONTEXT = '''
struct RendererInputContext {
 var inside=true,hop=false,brake=false,pad=false
 var health=100,vehicleHealth=1000
 var forward:Float=0,turn:Float=0,sideways:Float=0,lookVertical:Float=0,lift:Float=0,jets:Float=0,wetness:Float=0
 var kind="bicycle"
 var roadPedals: SIMD2<UInt8>?
}
struct RiderInputStub {let inside:Bool}
func rendererInput(_ vehicle:NativeGroundVehicle,_ context:RendererInputContext)->NativeVehicleDynamics.Input {
 let vehicleHealth=context.vehicleHealth,health=context.health,roadPedals=context.roadPedals
 let ownRiderPlayback:RiderInputStub?=RiderInputStub(inside:context.inside)
 let entryStarted=0.0,controllingRCVehicle=false
 let forward=context.forward,turn=context.turn,sideways=context.sideways,lookVertical=context.lookVertical,lift=context.lift
 let vehicleHandbrake=context.brake,vehicleHop=context.hop,vehicleControllerInput=(steering:context.pad,pitch:context.pad),vehicleJetControl=context.jets,roadWetness=context.wetness,vehicleKind=context.kind
 // This fixture drives an ordinary bicycle, without a staged working rig or
 // negotiated coupling baseline. Use the real ownership helper nonetheless.
 let currentVehicleID:String?="fixture-bike"
 let vehicleCoupling:NativeVehicleCoupling?=NativeVehicleCoupling(ground:vehicle)
 let hasVehicleWorkingControls=false,vehicleWorkingControl:Float=0
 var steeringInput:Float=0
 var groundVehicle:NativeGroundVehicle?=vehicle
 func advanceDriverBoarding(delta: Double) {}
 let delta: Float = 1.0 / 60.0
 __PREFIX__
 guard let groundVehicle else{fatalError("Missing test vehicle")}
 __MAPPING__
 return __ACTUAL_INPUT__
}
'''


def main():
    source = (ROOT / 'ios/App/NativeWorldRenderer.swift').read_text()
    anchor = source.index('let start = camera')
    start = source.index('if driving {', anchor) + len('if driving {')
    prefix = source[start:source.index('let table = activeHandling', start)]
    ground = source.index('if let groundVehicle, groundVehicle.active {', start)
    start = source.index('var input = NativeVehicleDynamics.Input()', ground)
    finish = source.index('groundVehicle.update(', start)
    mapping = source[start:finish]
    argument = re.match(r'groundVehicle\.update\([^\n]*input:\s*(\w+),', source[finish:])
    assert argument, 'Renderer native-input call boundary changed; review extraction'
    assert 'vehicleHop' in mapping, 'Renderer still couples bicycle hop to its brake'
    assert 'groundVehicle?.cancelPendingInput()' in source, 'Renderer cancellation does not clear pending hop'
    function = CONTEXT.replace('__PREFIX__', prefix).replace('__MAPPING__', mapping).replace('__ACTUAL_INPUT__', argument[1])
    output = ROOT / 'local-only/native-physics/tests/bicycle-input'
    output.mkdir(parents=True, exist_ok=True)
    machine = platform.machine()
    assert machine in ['arm64', 'x86_64']
    names = ['SwiftRapierWorld','NativeGroundVehicle','NativeOtherVehicles','NativeUnattendedVehicle','NativeVehicleDamage','NativeVehicleDamageController','NativeVehicleDynamics','NativeVehicleForces','NativeBikeDynamics','NativeFlightDynamics','NativeVehicleBuoyancy','NativeTrainDynamics','NativeSprintController','NativeVehicleInputOwnership','NativeVehicleCoupling']
    with tempfile.TemporaryDirectory(prefix='snapshot-', dir=output) as temporary:
        snapshot=Path(temporary);files=[]
        for name in names:
            file=snapshot/(name+'.swift');shutil.copyfile(ROOT/'ios/App'/file.name,file);files.append(file)
        (snapshot/'main.swift').write_text('import Foundation\n'+function+(ROOT/'tests/vehicles/smoke_bicycle_input.swift').read_text())
        environment=os.environ.copy();environment.pop('SDKROOT',None)
        subprocess.run(['xcrun','swiftc','-parse-as-library','-whole-module-optimization','-target',machine+'-apple-macosx13.0','-module-cache-path',str(ROOT/'local-only/native-physics/swift-module-cache'),'-I',str(ROOT/'native-physics/include'),*map(str,files),str(snapshot/'main.swift'),'-L',str(ROOT/('local-only/native-physics/macos-'+machine)),'-lzgtasa_native_physics','-framework','Security','-framework','CoreFoundation','-o',str(snapshot/'verify')],env=environment,check=True)
        subprocess.run([str(snapshot/'verify'),str(ROOT)],check=True)


if __name__ == '__main__':
    main()
