#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Exercise the alarm clock and actual audio consumer with an inert voice sink."""
import hashlib
import json
from pathlib import Path
import subprocess
import sys
import tempfile

ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT))
from tests.audio.smoke_native_traffic_audio import declaration


def main():
    paths=['ios/App/NativeVehicleHornController.swift','ios/App/NativeGameAudio.swift',
           'ios/App/NativeMultiplayerClient.swift','ios/App/NativeVehicleAudioSpatial.swift',
           'ios/App/NativeVehicleAudioDynamics.swift',str(Path(__file__).relative_to(ROOT)),
           'tests/audio/smoke_native_vehicle_alarm.swift']
    original={path:(ROOT/path).read_bytes() for path in paths}
    network=original[paths[2]].decode()
    audio=original[paths[1]].decode()
    dynamics=original[paths[4]].decode()
    source='import Foundation\nimport CoreFoundation\nimport simd\n'
    source+=declaration(network,'struct NativeVehicleSeatSession {')+'\n'
    source+=declaration(network,'struct RemoteVehicle {')+'\n'
    source+='enum NativeVehicleAudioDynamics {\n'+declaration(dynamics,'struct Layer {')+'\n'
    source+=declaration(dynamics,'struct Plan {')+'\n}\n'
    source+='''
enum SwiftRapierWorld {
 static func gtaToRapier(_ point:SIMD3<Float>)->SIMD3<Float>{SIMD3(point.x,point.z,-point.y)}
}
final class Clock {static let processInfo=Clock();var systemUptime=0.0}
final class Sink {
 var cleared=Set<String>()
 func apply(_ plan:NativeVehicleAudioDynamics.Plan,prefix:String){if plan.layers.isEmpty{cleared.insert(prefix)}}
}
final class Audio {
 typealias ProcessInfo=Clock
 var suspended=false
 var road:[String:[NSNumber]]=["411":[10,20,1,0,3,1.25]]
 var sirenModels=Set<Int>()
 let vehicleAlarmController=NativeVehicleAlarmController()
 var soundingVehicleAlarms=Set<String>()
 let vehicleLoops=Sink()
 var plans:[String:NativeVehicleAudioDynamics.Plan]=[:]
 var positions:[String:SIMD3<Double>]=[:]
 func applyVehiclePlan(_ plan:NativeVehicleAudioDynamics.Plan,prefix:String,position:SIMD3<Double>?,panner:NativeVehicleAudioSpatial.Panner?){
  plans[prefix]=plan;positions[prefix]=position
 }
'''+declaration(audio,'func updateVehicleAlarms(')+'\n}\n'
    out=ROOT/'local-only/research/vehicle-alarm'
    out.mkdir(parents=True,exist_ok=True)
    with tempfile.TemporaryDirectory(dir=out,prefix='run-') as name:
        work=Path(name);carrier=work/'Carrier.swift';carrier.write_text(source)
        test=work/'main.swift';test.write_bytes(original[paths[-1]])
        command=['xcrun','swiftc','-parse-as-library','-j','1','-module-cache-path',str(out/'modules'),
                 str(ROOT/paths[0]),str(ROOT/paths[3]),str(carrier),str(test),'-o',str(work/'check')]
        compiled=subprocess.run(command,capture_output=True,text=True,timeout=240)
        (out/'compile.log').write_text(compiled.stdout+compiled.stderr)
        if compiled.returncode: print(compiled.stdout+compiled.stderr)
        compiled.check_returncode()
        result=subprocess.run([str(work/'check')],capture_output=True,text=True,timeout=20)
        unchanged=all((ROOT/path).read_bytes()==data for path,data in original.items())
        report={'status':'PASS' if result.returncode==0 and unchanged else 'FAIL',
                'sourceHashes':{path:hashlib.sha256(data).hexdigest() for path,data in original.items()},
                'sourceUnchanged':unchanged,'output':result.stdout+result.stderr,
                'scope':'Actual alarm clock, RemoteVehicle parser and audio consumer. Authored routing metadata and inert output. No audible playback, physical device, legacy-server or retail claim.'}
        (out/'report.json').write_text(json.dumps(report,indent=2)+'\n')
        print(result.stdout+result.stderr,end='');result.check_returncode();assert unchanged


if __name__=='__main__': main()
