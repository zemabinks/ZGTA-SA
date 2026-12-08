#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Actual driver clock and resource builder, separate from passenger firing."""
from pathlib import Path
import argparse,hashlib,json,subprocess,tempfile,sys
ROOT=Path(__file__).resolve().parents[2]
if str(ROOT) not in sys.path:sys.path.insert(0,str(ROOT))
from tests.vehicles.smoke_native_driveby_selection import block

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--clips',type=Path)
    args=parser.parse_args()
    names=['ios/App/NativeRiderAnimation.swift','ios/App/NativeRiderPlayback.swift',
           'ios/App/NativeInstalledCarRider.swift','ios/App/NativeWorldRenderer.swift',
           'tests/vehicles/smoke_native_driver_driveby.py','tests/vehicles/smoke_native_driver_driveby.swift']
    frozen={n:(ROOT/n).read_bytes() for n in names}
    source='import Foundation\nimport simd\n'+frozen[names[0]].decode()+'\n'
    playback=frozen[names[1]].decode()
    for marker in ['struct NativeRiderPoseClock {','final class NativeDriverDriveByAnimation {','final class NativeDriveByAnimation {']:
        source+=block(playback,marker)+'\n'
    if args.clips:
        assert 0<args.clips.stat().st_size<=8*1048576
        actor=ROOT/'ios/App/NativeSkeletalActor.swift'
        frozen['ios/App/NativeSkeletalActor.swift']=actor.read_bytes()
        data=actor.read_text();source=data[:data.index('struct NativeSkinVertex')].replace('import Metal','')+'\n'+source
        source+='typealias TestLibrary=NativeSkeletalAnimationLibrary\nlet library=TestLibrary(data:try Data(contentsOf:URL(fileURLWithPath:CommandLine.arguments[1])))!\n'
    else:
        source+='''final class TestLibrary {
            func duration(of clip:String)->Double? {clip.hasPrefix("ped/driveby") ? 0.2:0.9}
            func contains(_ clip:String)->Bool {duration(of:clip) != nil}
        }
        typealias NativeSkeletalAnimationLibrary=TestLibrary
        let library=TestLibrary()
        '''
    source+=frozen[names[2]].decode()+'\n'
    for name in ['NativeInventoryPrediction','NativeOriginalWorldArsenal','NativeWeaponState']:
        path='ios/App/'+name+'.swift';frozen[path]=(ROOT/path).read_bytes()
        source+=frozen[path].decode()+'\n'
    renderer=frozen[names[3]].decode()
    owner=block(renderer,'    var canDriverDriveBy: Bool {')
    advance=block(renderer,'    func advanceDriverDriveBy(')
    capture=block(renderer,'    private func captureDriverShot(')
    assert 'driverDriveByLeft' in owner and 'NativeDriveByAnimation.loopEnd' not in owner
    assert 'NativeDriverDriveByAnimation(duration:' in advance and 'captureDriverShot(weapon: weapon, clip: clip, time: time' in advance
    assert 'time: time, weight: 1' in capture and 'NativeDriveByAnimation.fireTime' not in capture
    controller=(ROOT/'ios/App/NativeGameViewController.swift').read_bytes()
    frozen['ios/App/NativeGameViewController.swift']=controller
    assert 'consumeDriverAnimationShot(weapon:weapon.id)' in block(controller.decode(),'    private func advanceDriverCombat(')
    source+=frozen[names[-1]].decode()
    out=ROOT/'local-only/research/driver-driveby-618';out.mkdir(parents=True,exist_ok=True)
    with tempfile.TemporaryDirectory(prefix='gate-',dir=out) as folder:
        work=Path(folder);(work/'main.swift').write_text(source)
        build=subprocess.run(['xcrun','swiftc','-Onone','-j','1','-num-threads','1','-module-cache-path',str(ROOT/'local-only/swift-modules'),str(work/'main.swift'),'-o',str(work/'verify')],capture_output=True,text=True,timeout=180)
        (out/'compile.log').write_text(build.stdout+build.stderr)
        if build.returncode:print(build.stdout+build.stderr);build.check_returncode()
        result=subprocess.run([str(work/'verify'),*([str(args.clips)] if args.clips else [])],capture_output=True,text=True,timeout=30)
        held=all((ROOT/n).read_bytes()==v for n,v in frozen.items())
        (out/('original-report.json' if args.clips else 'report.json')).write_text(json.dumps(dict(status='PASS' if result.returncode==0 and held else 'FAIL',sourceHeld=held,hashes={n:hashlib.sha256(v).hexdigest() for n,v in frozen.items()},output=result.stdout+result.stderr,originalClips=bool(args.clips),scope='Actual driver clock and rider builder; authored time/permission inputs unless original clips supplied. Renderer routing assertions, no GPU, hardware controller or retail execution claim.'),indent=2)+'\n')
        print(result.stdout+result.stderr);result.check_returncode();assert held
if __name__=='__main__':main()
