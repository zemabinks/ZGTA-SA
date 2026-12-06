#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Verify native van seats with an explicit owner-supplied compatible PC installation."""
import argparse,hashlib,json,os,subprocess,time
from pathlib import Path
ROOT=Path(__file__).resolve().parents[2]
def main():
 p=argparse.ArgumentParser(description=__doc__);p.add_argument('game',type=Path);args=p.parse_args()
 out=ROOT/'local-only/research/original-van-rider'/str(time.time_ns());out.mkdir(parents=True)
 names=['NativeRenderWareDFF','NativeRenderWareTXD','NativeRenderWareModel','NativeRenderWareSkeleton','NativeRenderWareCollision',
        'NativeRenderWarePedModel','NativeOriginalCarPhysics','NativeInstalledCarRider','NativeActorAnimation','NativeFootAnimation',
        'NativeGunAnimation','NativeFlightAnimation','NativeSwimAnimation','NativeRiderAnimation','NativeRiderPlayback','NativeBoardingAnimation','NativeSkeletalActor']
 sources=[ROOT/'ios/App'/(n+'.swift') for n in names]
 sources += [ROOT/'native-installer/swift'/(n+'.swift') for n in ['NativeISOExtraction','NativeRawResourceSelection','NativeVER2Archive','NativeIFPAnimation','NativeOriginalVehicleHandling']]
 sources.append(Path(__file__).with_suffix('.swift'));frozen={str(f.relative_to(ROOT)):hashlib.sha256(f.read_bytes()).hexdigest() for f in [*sources,Path(__file__)]}
 originals=[args.game/n for n in ['models/gta3.img','anim/anim.img','anim/ped.ifp','data/handling.cfg','data/vehicles.ide']]
 before={str(f):[f.stat().st_ino,f.stat().st_size,f.stat().st_mtime_ns] for f in originals}
 report={'status':'RUNNING','sourceHashes':frozen,'originalIdentities':before,'privateOutput':str(out)}
 try:
  cmd=['xcrun','swiftc','-parse-as-library','-Onone','-j','1','-num-threads','1','-module-cache-path',str(ROOT/'local-only/swift-modules'),'-I',str(ROOT/'native-installer/include'),*map(str,sources),str(ROOT/'local-only/native-installer/host/libzgtasa_installer.a'),'-lz','-o',str(out/'verify')]
  with (out/'compile.log').open('w') as log:result=subprocess.run(cmd,stdout=log,stderr=subprocess.STDOUT,timeout=300)
  assert result.returncode==0,(out/'compile.log').read_text()[-2500:]
  with (out/'run.log').open('w') as log:result=subprocess.run([str(out/'verify'),str(args.game.resolve()),str(out/'original-resources.json')],stdout=log,stderr=subprocess.STDOUT,timeout=180)
  assert result.returncode==0,(out/'run.log').read_text()[-2500:]
  assert all([Path(f).stat().st_ino,Path(f).stat().st_size,Path(f).stat().st_mtime_ns]==v for f,v in before.items())
  assert all(hashlib.sha256((ROOT/f).read_bytes()).hexdigest()==v for f,v in frozen.items())
  report.update(status='PASS',originalFilesUnchanged=True);print((out/'run.log').read_text().strip())
 except BaseException as e:report.update(status='FAIL',error=repr(e));raise
 finally:
  (out/'report.json').write_text(json.dumps(report,indent=2)+'\n');print('Evidence:',out)
if __name__=='__main__':main()
