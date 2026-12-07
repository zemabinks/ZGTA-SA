#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Exercise pre-seat intent, literal pace binding and the actual locomotion owner."""
from pathlib import Path
import subprocess
import tempfile

ROOT=Path(__file__).resolve().parents[2]
source=ROOT/'ios/App/NativeTrafficVehicleEntry.swift'
locomotion=ROOT/'ios/App/NativeFootLocomotion.swift'
controller_path=ROOT/'ios/App/NativeGameViewController.swift'
harness=Path(__file__).with_suffix('.swift')
frozen={p:p.read_text() for p in (source,locomotion,controller_path,harness)}
controller=frozen[controller_path]
pace_block=controller[controller.index('let approachingDoor=doorMovement != nil'):]
pace_block=pace_block[:pace_block.index('if network.legacy != nil, let vehicle')]
bindings='\n'.join(next(line.strip() for line in pace_block.splitlines() if line.strip().startswith(marker))
    for marker in ('let running = acceptsInput','renderer?.walkHeld ='))
with tempfile.TemporaryDirectory(prefix='door-approach-') as temporary:
    work=Path(temporary)
    copies=[]
    for p in (source,locomotion):
        clone=work/p.name;clone.write_text(frozen[p]);copies.append(str(clone))
    main=work/'main.swift'
    main.write_text(frozen[harness].replace('// ACTUAL_APPROACH_PACE_BINDING',bindings))
    binary=work/'verify'
    subprocess.run(['xcrun','swiftc','-j1','-whole-module-optimization','-module-cache-path',
        str(ROOT/'local-only/swift-modules'),*copies,str(main),'-o',str(binary)],check=True)
    subprocess.run([str(binary)],check=True)
    assert all(p.read_text()==text for p,text in frozen.items()),'Source changed during the immutable gate'

# These owners remain separate: walking does not acquire a vehicle, and the
# normal accepted grant retains its existing server-placement semantics.
assert controller.index('vehicleDoorApproach.begin(')<controller.index('if installedWorld == .offline {',controller.index('private func requestRegisteredVehicle('))
assert 'case .arrived(let completed):' in controller
assert 'requestRegisteredVehicle(car,passengerOnly:completed.passengerOnly)' in controller
assert 'reachedDoor:' not in controller
assert 'side:task.side' in controller
assert 'vehicleDoorApproach.cancel()' in controller[controller.index('private func resetControls()'):controller.index('private func resetControls()')+100]
print('PASS normal-controller request and lifecycle wiring; real motor, original resources and device rendering are separate gates')
