#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Actual touch-preservation method and input policy; explicit UIKit carriers."""
import sys
from pathlib import Path
ROOT=Path(__file__).resolve().parents[2]
if str(ROOT) not in sys.path:sys.path.insert(0,str(ROOT))
import hashlib,json,subprocess,tempfile
from tests.movement.smoke_native_climb_runtime import function

def main():
    out=ROOT/'local-only/research/exit-movement-590/touch';out.mkdir(parents=True,exist_ok=True)
    paths=['ios/App/NativeVirtualStick.swift','ios/App/NativeGameInput.swift',
           'ios/App/NativeVehicleExitInput.swift','tests/ui/smoke_native_vehicle_exit_input.py']
    before={name:(ROOT/name).read_bytes() for name in paths}
    method=function(before[paths[0]].decode(),'    func preserveGesture(')
    carrier=r'''
import Foundation
final class Window {}
final class Touch {enum Phase {case began,moved,stationary,ended,cancelled};var phase=Phase.moved}
final class Control {var isHidden=true}
final class Stick {
    var window:Window?=Window(),bounds=CGRect(x:0,y:0,width:240,height:160)
    var state=NativeVirtualStickState(),activeTouch:Touch?
    let ring=Control(),knob=Control();var showsControl=true,layouts=0
    func setNeedsLayout(){layouts+=1}
    func reset(){state.reset();activeTouch=nil;ring.isHidden=true;knob.isHidden=true}
    // METHOD
}
var checks=0
func check(_ value:Bool,_ message:String){checks+=1;if !value{print("FAIL:",message);exit(1)}}
for (velocity, expected) in [(SIMD3<Float>(0, 0, 25), false),
                             (SIMD3(15, 5, 0), true), (SIMD3(15, 4.9, 0), false),
                             (SIMD3(-25, 25, 0), true), (SIMD3(25, 25.1, 0), false),
                             (SIMD3(0, -26.4, 0), true), (SIMD3(.nan, 25, 0), false)] {
    check(NativeVehicleExitInput.canRollOut(velocity: velocity) == expected, "moving car exit speed")
}
for condition in ["normal","ended","cancelled","began","stationary","window","bounds","newTouch","inactive","hidden"] {
    let stick=Stick(),touch=Touch();stick.activeTouch=touch
    stick.state.begin(at:CGPoint(x:100,y:80),bounds:stick.bounds)
    _=stick.state.move(to:CGPoint(x:115,y:53));let wanted=stick.state.value
    if condition=="inactive"{stick.state.reset()}
    if condition=="hidden"{stick.showsControl=false}
    stick.preserveGesture {
        stick.reset()
        if condition=="ended"{touch.phase = .ended}
        if condition=="cancelled"{touch.phase = .cancelled}
        if condition=="began"{touch.phase = .began}
        if condition=="stationary"{touch.phase = .stationary}
        if condition=="window"{stick.window=Window()}
        if condition=="bounds"{stick.bounds.size.width+=1}
        if condition=="newTouch"{stick.activeTouch=Touch()}
    }
    let preserve=["normal","began","stationary","hidden"].contains(condition)
    check(stick.state.active==preserve,"Touch admission "+condition)
    check(stick.state.value==(preserve ? wanted:.zero),"Touch vector continuity "+condition)
    if preserve {
        check(stick.activeTouch === touch,"Lost actual touch identity")
        check(stick.ring.isHidden == !stick.showsControl && stick.knob.isHidden == !stick.showsControl,"Touch visual policy")
        _=stick.state.move(to:CGPoint(x:122,y:60))
        check(stick.state.value==CGPoint(x:0.5,y:-20.0/44),"Touch origin was recentered at handoff")
    }
    stick.reset();check(!stick.state.active && stick.state.value == .zero,"Release did not clear carried gesture")
}
check(NativeVehicleExitInput.movementKeys==Set([4,7,22,26,79,80,81,82]),"Action key entered movement whitelist")
for active in [false,true] {for voluntary in [false,true] {for alive in [false,true] {
    check(NativeVehicleExitInput.canContinue(active:active,voluntary:voluntary,alive:alive)==(active && voluntary && alive),"Carry admission")
}}}
for axis in [SIMD2<Float>(0,0),SIMD2(0.01,-0.4),SIMD2(.nan,1),SIMD2(0,.infinity)] {
    let valid=axis.x.isFinite && axis.y.isFinite && axis != .zero
    check(NativeVehicleExitInput.hasMovement(axis)==valid,"Finite movement boundary")
}
print("PASS actual touch gesture preservation and input admission: \(checks) checks; UIKit carriers, no hardware claim")
'''.replace('// METHOD',method)
    with tempfile.TemporaryDirectory(prefix='verify-',dir=out) as folder:
        work=Path(folder);source=work/'main.swift';source.write_text(carrier)
        binary=work/'verify'
        built=subprocess.run(['xcrun','swiftc','-j','1','-O','-module-cache-path',str(out/'modules'),
            str(ROOT/paths[1]),str(ROOT/paths[2]),str(source),'-o',str(binary)],capture_output=True,text=True,timeout=120)
        (out/'compile.log').write_text(built.stdout+built.stderr);built.check_returncode()
        ran=subprocess.run([str(binary)],capture_output=True,text=True,timeout=20)
        unchanged=all((ROOT/name).read_bytes()==value for name,value in before.items())
        report={'status':'PASS' if ran.returncode==0 and unchanged else 'FAIL','output':ran.stdout+ran.stderr,
                'sourceUnchanged':unchanged,'sourceHashes':{n:hashlib.sha256(v).hexdigest() for n,v in before.items()},
                'limits':['Literal touch preservation and real state/policy with explicit platform carriers.',
                          'Actual GameVC polling/exit and real hardware remain separate acceptance.']}
        (out/'report.json').write_text(json.dumps(report,indent=2)+'\n')
        print(ran.stdout+ran.stderr,end='');ran.check_returncode();assert unchanged
if __name__=='__main__':main()
