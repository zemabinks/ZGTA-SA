#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Actual native body-point velocity, including rotated nonzero mass centre."""
from pathlib import Path
import hashlib,json,os,platform,subprocess,time
root=Path(__file__).resolve().parents[2]
os.setpriority(os.PRIO_PROCESS,0,15)
out=root/'local-only/research/point-velocity';out.mkdir(parents=True,exist_ok=True)
work=out/str(time.time_ns());work.mkdir()
lib=root/f'local-only/native-physics/macos-{platform.machine()}'
subprocess.run(['python3',str(root/'native-physics/source_stamp.py'),'check',str(lib)],check=True)
paths=[root/'ios/App/SwiftRapierWorld.swift',root/'native-physics/include/ZGTARapier.h',lib/'libzgtasa_native_physics.a',lib/'source-stamp.json',Path(__file__),Path(__file__).with_suffix('.swift')]
paths+=list((root/'native-physics/src').rglob('*.rs'))
sha=lambda p:hashlib.sha256(p.read_bytes()).hexdigest()
frozen={str(p):sha(p)for p in paths}
report={'status':'RUNNING','startedAt':time.time(),'sourceHashes':frozen,'scope':'Actual pinned Rapier/C/Swift query with authored mass, rotation, velocity and world points. Read-only state and invalid-input boundaries; no game assets, GPU, retail contact or hardware claim.'}
def save():(work/'report.json').write_text(json.dumps(report,indent=2)+'\n')
save()
try:
 cmd=['xcrun','swiftc','-parse-as-library','-whole-module-optimization','-Onone','-num-threads','1','-j','1','-module-cache-path',str(out/'modules'),'-I',str(root/'native-physics/include'),str(root/'ios/App/SwiftRapierWorld.swift'),str(Path(__file__).with_suffix('.swift')),'-L',str(lib),'-lzgtasa_native_physics','-framework','Security','-framework','CoreFoundation','-o',str(work/'verify')]
 r=subprocess.run(cmd,capture_output=True,text=True,timeout=600);(work/'compile.log').write_text(r.stdout+r.stderr);report['compileExit']=r.returncode;save();assert r.returncode==0,'Compile failure is not physics evidence'
 r=subprocess.run([str(work/'verify')],capture_output=True,text=True,timeout=60);(work/'runtime.log').write_text(r.stdout+r.stderr);report['runtimeExit']=r.returncode;save();assert r.returncode==0
 report.update(status='PASS',output=r.stdout.strip())
except BaseException as e:report.update(status='FAIL',error=repr(e));raise
finally:
 report.update(sourceHeld=all(sha(Path(p))==h for p,h in frozen.items()),completedAt=time.time());save();(out/'latest.json').write_text(json.dumps(dict(report,path=str(work)),indent=2)+'\n')
print(report['status'],report.get('output'),flush=True)
