#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Exercise the actual driver-entry handoff with explicit platform carriers."""
import hashlib
import json
from pathlib import Path
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[2]
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))
from tests.movement.smoke_native_climb_runtime import function


def main():
    paths = ['ios/App/NativeGameViewController.swift', 'ios/App/NativeGameBindings.swift',
             'tests/ui/smoke_native_vehicle_entry_input.py']
    inputs = {name: (ROOT / name).read_bytes() for name in paths}
    method = function(inputs[paths[0]].decode(), '    private func enterAsDriver(').replace('private ', '')
    out = ROOT / 'local-only/native-physics/tests/vehicle-entry-input'
    out.mkdir(parents=True, exist_ok=True)
    source = r'''
import Foundation
struct UIKeyboardHIDUsage:Hashable { let rawValue:Int }
struct RemoteVehicle { let code:String }
final class Network { var health:Float=100 }
final class Audio {func cancelReload(){}}
final class Button {func setTitle(_ title:String,for state:Int){}}
extension Int {static let normal=0}
final class Status {var text:String?}
final class HUD {func updateVehicle(name:String,speed:Int){}}
final class Radio {func stop(){};func enter(model:Int){}}
final class Renderer {
    var entries=0
    func enter(_ vehicle:RemoteVehicle,kind:String,serverPlacement:Bool){entries+=1}
}
final class Game {
    let network=Network(),audio=Audio(),vehicleButton=Button(),status=Status(),gameHUD=HUD(),radio=Radio()
    var renderer:Renderer?=Renderer(),currentVehicle:RemoteVehicle?,acceptsHeldInput=true
    var heldKeys:Set<UIKeyboardHIDUsage>=[],kind="car",resets=0
    func saveOfflinePosition(){};func cancelTrafficApproach(){}
    func vehicleModelType(_ vehicle:RemoteVehicle)->String{kind}
    func vehicleModelName(_ vehicle:RemoteVehicle)->String{"Infernus"}
    func setDrivingControls(_ driving:Bool){resets+=1;heldKeys.removeAll()}
    func updateRadioControl(){}
    // ENTRY
}
var checks=0
func check(_ value:Bool,_ message:String){checks+=1;if !value{print("FAIL:",message);exit(42)}}
let actionKeys=Set([4,7,9,22,26,40,44,79,80,81,82,224,225,226])
for kind in ["car","motorbike","bicycle","boat","plane","helicopter"] {
    for glance in [Set<Int>(),Set([20]),Set([8]),Set([20,8])] {
        for condition in ["normal","forced","blocked","dead","already-seated"] {
            let g=Game();g.kind=kind
            g.heldKeys=Set(actionKeys.union(glance).map{UIKeyboardHIDUsage(rawValue:$0)})
            if condition=="blocked" {g.acceptsHeldInput=false}
            if condition=="dead" {g.network.health=0}
            if condition=="already-seated" {g.currentVehicle=RemoteVehicle(code:"400")}
            g.enterAsDriver(RemoteVehicle(code:"411"),serverPlacement:condition=="forced")
            let expected=condition=="normal" ? glance:Set<Int>()
            check(Set(g.heldKeys.map{$0.rawValue})==expected,"Entry ownership: \(kind) \(condition) \(glance)")
            check(g.resets==1 && g.renderer?.entries==1 && g.currentVehicle?.code=="411","Ordinary entry/reset path changed")
            let frame=NativeGameBindings.keyboard(Set(g.heldKeys.map{$0.rawValue}),context:.init(mode:.vehicle(kind)))
            let look=expected==Set([20,8]) ? "behind":expected==Set([20]) ? "left":expected==Set([8]) ? "right":nil
            check(frame.look==look && !frame.moving && !frame.attack && !frame.handbrake,"Camera carry activated vehicle controls")
            for key in Array(g.heldKeys) {g.heldKeys.remove(key)} // Ordinary key-up ownership.
            check(NativeGameBindings.keyboard(Set(g.heldKeys.map{$0.rawValue}),context:.init(mode:.vehicle(kind))).look==nil,"Release latched entry glance")
        }
    }
}
print("PASS actual driver-entry input handoff: \(checks) checks; platform carriers, no hardware claim")
'''.replace('// ENTRY', method)
    with tempfile.TemporaryDirectory(prefix='verify-', dir=out) as folder:
        work = Path(folder)
        (work / 'main.swift').write_text(source)
        built = subprocess.run(['xcrun', 'swiftc', '-j', '1', '-O', '-module-cache-path', str(out / 'modules'),
                                str(ROOT / paths[1]), str(work / 'main.swift'), '-o', str(work / 'verify')],
                               capture_output=True, text=True, timeout=120)
        (out / 'compile.log').write_text(built.stdout + built.stderr)
        built.check_returncode()
        ran = subprocess.run([str(work / 'verify')], capture_output=True, text=True, timeout=20)
        unchanged = all((ROOT / name).read_bytes() == value for name, value in inputs.items())
        (out / 'report.json').write_text(json.dumps({
            'status': 'PASS' if ran.returncode == 0 and unchanged else 'FAIL',
            'output': ran.stdout + ran.stderr, 'sourceUnchanged': unchanged,
            'sourceHashes': {name: hashlib.sha256(value).hexdigest() for name, value in inputs.items()},
            'limits': ['Actual driver-entry method with explicit UIKit/renderer carriers; hardware and camera trajectory are separate acceptance.']
        }, indent=2) + '\n')
        print(ran.stdout + ran.stderr, end='')
        ran.check_returncode()
        assert unchanged


if __name__ == '__main__':
    main()
