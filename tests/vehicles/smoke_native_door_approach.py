#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Exercise the production pre-seat walking task, without claiming physics QA."""
from pathlib import Path
import subprocess
import tempfile

ROOT=Path(__file__).resolve().parents[2]
source=ROOT/'ios/App/NativeTrafficVehicleEntry.swift'
original=source.read_text()
with tempfile.TemporaryDirectory(prefix='door-approach-') as temporary:
    work=Path(temporary)
    main=work/'main.swift'
    main.write_text(Path(__file__).with_suffix('.swift').read_text())
    binary=work/'verify'
    subprocess.run(['xcrun','swiftc','-j1','-whole-module-optimization','-module-cache-path',
        str(ROOT/'local-only/swift-modules'),str(source),str(main),'-o',str(binary)],check=True)
    subprocess.run([str(binary)],check=True)
    assert source.read_text()==original

# These owners remain separate: walking does not acquire a vehicle, and the
# normal accepted grant retains its existing server-placement semantics.
controller=(ROOT/'ios/App/NativeGameViewController.swift').read_text()
assert controller.index('vehicleDoorApproach.begin(')<controller.index('if installedWorld == .offline {',controller.index('private func requestRegisteredVehicle('))
assert 'case .arrived(let completed):' in controller
assert 'requestRegisteredVehicle(car,passengerOnly:completed.passengerOnly)' in controller
assert 'reachedDoor:' not in controller
assert 'side:task.side' in controller
assert 'renderer?.walkHeld = acceptsInput && currentVehicle == nil && (keyboard.walk || approachingDoor)' in controller
assert 'vehicleDoorApproach.cancel()' in controller[controller.index('private func resetControls()'):controller.index('private func resetControls()')+100]
print('PASS normal-controller request and lifecycle wiring; real motor, original resources and device rendering are separate gates')
