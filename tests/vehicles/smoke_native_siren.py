#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Actual horn controller and literal local signal routing; authored audio sink."""
from pathlib import Path
import hashlib, json, os, re, subprocess, tempfile
import sys

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))
from tests.audio.smoke_native_traffic_audio import declaration

def main():
    out = ROOT / 'local-only/research/siren-controls'
    out.mkdir(parents=True, exist_ok=True)
    names = ['ios/App/NativeVehicleHornController.swift', 'ios/App/NativeOriginalVehicleSFX.swift',
             'ios/App/NativeGameAudio.swift', 'ios/App/NativeGameViewController.swift',
             'tests/vehicles/smoke_native_siren.py', 'tests/vehicles/smoke_native_siren.swift']
    frozen = {n: (ROOT/n).read_bytes() for n in names}
    game = frozen[names[2]].decode()
    routes = frozen[names[1]].decode()
    properties = '\n'.join(re.findall(r'^    static let sirens?\b.*$|^    static let sirenModels\b.*$', routes, re.M))
    assert 'static let sirens =' in properties and 'static let sirenModels:' in properties
    installed = re.search(r'            if NativeOriginalVehicleSFX\.sirens\.values\.allSatisfy\(\{[^\n]+\}\) \{\n.*?\n            \}', game, re.S).group()
    methods = '\n'.join(declaration(game, marker) for marker in
                        ('    func vehicleHornInput(', '    func horn('))
    vc = frozen[names[3]].decode()
    begin = vc.index('        let hornVehicle=')
    handoff = vc[begin:vc.index('        renderer?.vehicleHorn=', begin)]
    late_call = vc[vc.index('            audio.horn(model:'):vc.index('            audio.updateRemoteVehicles(')]
    assert 'sirenInstalled:hornVehicle?.legacySirenInstalled == true' in late_call
    stub = '''import Foundation
enum NativeOriginalVehicleSFX {
''' + properties + '''
}
final class Audio {
 var suspended=false, sirens:[String:String]=[:], sirenModels=Set<Int>(), samples:[String:Int]=[:]
 let hornController=NativeVehicleHornController()
 var road:[String:[NSNumber]]=["411":[0,0,1,0,8,1.122]]
 var special:[String:[Any]]=[:]
 struct Voice {let sample:String, rate:Float, gain:Float}
 var voices:[String:Voice]=[:]
 func stopLoop(_ id:String){voices.removeValue(forKey:id)}
 func loop(_ id:String,sample:String,rate:Float,gain:Float){voices[id]=Voice(sample:sample,rate:rate,gain:gain)}
 func install(_ available:Set<String>) {
  samples=Dictionary(uniqueKeysWithValues:available.map{($0,1)});sirens.removeAll();sirenModels.removeAll()
''' + installed + '\n }\n' + methods + '''
}
struct Car {let id:String,code:String;var legacySirenInstalled=false;var legacySiren:(value:Bool,revision:UInt64)?}
struct Network {var vehicles:[String:Car]=[:]}
struct Renderer {var hasVehicleHorn=true}
struct Link {var timestamp:Double}
func productionInput(_ audio:Audio,currentVehicle:Car?,network:Network,pressed horn:Bool,at seconds:Double)->NativeVehicleHornController.Frame {
 let renderer:Renderer?=Renderer(), acceptsInput=true, link=Link(timestamp:seconds)
''' + handoff + '''
 return hornState
}
'''
    with tempfile.TemporaryDirectory(dir=out, prefix='gate-') as name:
        work = Path(name)
        (work/'Audio.swift').write_text(stub)
        (work/'Horn.swift').write_bytes(frozen[names[0]])
        (work/'Tests.swift').write_bytes(frozen[names[-1]])
        result = subprocess.run(['xcrun','swiftc','-parse-as-library','-j','1','-num-threads','1',
            '-module-cache-path',str(out/'modules'),str(work/'Horn.swift'),str(work/'Audio.swift'),
            str(work/'Tests.swift'),'-o',str(work/'verify')], capture_output=True, text=True)
        (out/'compile.log').write_text(result.stdout+result.stderr)
        if result.returncode: print(result.stderr);result.check_returncode()
        result = subprocess.run([str(work/'verify')], capture_output=True, text=True)
        same = all((ROOT/n).read_bytes()==data for n,data in frozen.items())
        report = dict(status='PASS' if same and result.returncode==0 else 'FAIL', sourceUnchanged=same,
            sourceHashes={n:hashlib.sha256(data).hexdigest() for n,data in frozen.items()},output=result.stdout+result.stderr,
            limits=['Actual controller, resource-registration branch, GVC input statement and audio routing with authored key availability and inert loop sink.',
                    'No original samples, PCM playback, physical phone, live server, or matched retail gesture timing acceptance.'])
        (out/'report.json').write_text(json.dumps(report,indent=2)+'\n')
        print(report['output'],end='');result.check_returncode();assert same

if __name__ == '__main__': main()
