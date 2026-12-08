#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Literal renderer helper with actual drive-by task and typed app boundaries."""
from pathlib import Path
import argparse,hashlib,json,os,subprocess,time
import sys
ROOT=Path(__file__).resolve().parents[2]
if str(ROOT) not in sys.path:sys.path.insert(0,str(ROOT))
from tests.vehicles.smoke_native_driveby_selection import block

def main():
    parser=argparse.ArgumentParser(description=__doc__);parser.add_argument('--clips',type=Path);args=parser.parse_args()
    os.setpriority(os.PRIO_PROCESS,0,15)
    paths=[ROOT/'ios/App'/name for name in ['NativeRiderAnimation.swift','NativeRiderPlayback.swift','NativeWorldRenderer.swift','NativeMultiplayerClient.swift']]
    fixture=Path(__file__).with_suffix('.swift');paths.append(fixture)
    source='import Foundation\nimport simd\n'+paths[0].read_text()+'\n'
    source+=block(paths[1].read_text(),'struct NativeRiderPoseClock {')+'\n'+block(paths[1].read_text(),'final class NativeDriveByAnimation {')+'\n'+block(paths[1].read_text(),'final class NativeDriverDriveByAnimation {')+'\n'
    source+=block(paths[3].read_text(),'struct RemotePlayer {')+'\n'
    if args.clips:
        assert 0<args.clips.stat().st_size<=8*1048576
        actor=ROOT/'ios/App/NativeSkeletalActor.swift';paths+=[actor,args.clips.resolve()]
        data=actor.read_text();source=data[:data.index('struct NativeSkinVertex')].replace('import Metal','')+'\n'+source
        source+='typealias TestLibrary=NativeSkeletalAnimationLibrary\nlet testLibrary=TestLibrary(data:try Data(contentsOf:URL(fileURLWithPath:CommandLine.arguments[1])))!\n'
    else:source+='final class TestLibrary {func duration(of clip:String)->Double? {0.9};func contains(_ clip:String)->Bool {duration(of:clip) != nil}}\ntypealias NativeSkeletalAnimationLibrary=TestLibrary\nlet testLibrary=TestLibrary()\n'
    builder=ROOT/'ios/App/NativeInstalledCarRider.swift';paths.append(builder);source+='\n'+builder.read_text()+'\n'
    helper=block(paths[2].read_text(),'    private func remotePassengerCombatFrame(')
    helper+='\n'+block(paths[2].read_text(),'    private func remoteDriverCombatFrame(')
    source+=fixture.read_text().replace('// ACTUAL_RENDERER_HELPER',helper)
    frozen={str(p):hashlib.sha256(p.read_bytes()).hexdigest()for p in paths}
    out=ROOT/'local-only/research/driveby-presentation'/str(time.time_ns());out.mkdir(parents=True)
    (out/'main.swift').write_text(source)
    result=subprocess.run(['xcrun','swiftc','-Onone','-j','1','-num-threads','1','-module-cache-path',str(out.parent/'modules'),str(out/'main.swift'),'-o',str(out/'verify')],capture_output=True,text=True,timeout=180)
    (out/'compile.log').write_text(result.stdout+result.stderr)
    if result.returncode:print(result.stdout+result.stderr);result.check_returncode()
    result=subprocess.run([str(out/'verify'),*([str(args.clips.resolve())]if args.clips else[])],capture_output=True,text=True,timeout=30)
    held=all(hashlib.sha256(Path(p).read_bytes()).hexdigest()==h for p,h in frozen.items())
    (out/'report.json').write_text(json.dumps(dict(status='PASS'if result.returncode==0 and held else'FAIL',sourceHashes=frozen,sourceHeld=held,originalClips=bool(args.clips),output=result.stdout+result.stderr,scope='Actual renderer helper and task; typed app/section boundaries, no GPU or retail process'),indent=2)+'\n')
    print(result.stdout+result.stderr);print(out/'report.json');result.check_returncode();assert held
if __name__=='__main__':main()
