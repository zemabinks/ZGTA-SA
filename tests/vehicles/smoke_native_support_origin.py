#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Actual Rapier support/climb point velocity with an offset centre of mass."""
from pathlib import Path
import hashlib,json,os,platform,runpy,subprocess,time
root=Path(__file__).resolve().parents[2]
out=root/'local-only/research/support-origin';out.mkdir(parents=True,exist_ok=True)
os.setpriority(os.PRIO_PROCESS,0,15)
work=out/str(time.time_ns());work.mkdir()
names=runpy.run_path(str(root/'tests/vehicles/smoke_native_parked_phase.py'))['NAMES']
names+=['NativeVehicleSupportScene','NativeVehicleTread','NativeMovingSupport','NativeClimbController','NativeRapierClimbQueries']
library=root/f'local-only/native-physics/macos-{platform.machine()}'
sources=[root/'ios/App'/f'{n}.swift' for n in names]
sources += [root/'ios/App/NativeOriginalPathQuery.swift',
            root/'native-installer/swift/NativeOriginalZoneInitialization.swift']
files=sources+[Path(__file__).with_suffix('.swift'),Path(__file__),library/'libzgtasa_native_physics.a']
sha=lambda p:hashlib.sha256(p.read_bytes()).hexdigest()
frozen={str(p):sha(p)for p in files}
report={'status':'RUNNING','startedAt':time.time(),'sourceHashes':frozen}
def save():(work/'report.json').write_text(json.dumps(report,indent=2)+'\n')
save()
try:
 cmd=['xcrun','swiftc','-parse-as-library','-whole-module-optimization','-Onone','-num-threads','1','-j','1','-module-cache-path',str(out/'modules'),'-I',str(root/'native-physics/include')]
 cmd += [str(source) for source in sources]+[str(Path(__file__).with_suffix('.swift')),'-L',str(library),'-lzgtasa_native_physics','-framework','Security','-framework','CoreFoundation','-o',str(work/'verify')]
 for label,cmd in [('compile',cmd),('runtime',[str(work/'verify'),str(work/'cases.json')])]:
  result=subprocess.run(cmd,capture_output=True,text=True,timeout=600);(work/(label+'.log')).write_text(result.stdout+result.stderr)
  report[label+'Exit']=result.returncode;save();assert result.returncode==0,label
 actual=json.loads((work/'cases.json').read_text());report.update(status=actual['status'],cases=len(actual['cases']),differences=actual['differences'])
except BaseException as error:report.update(status='FAIL',error=repr(error));raise
finally:
 report.update(sourceHeld=all(sha(Path(n))==h for n,h in frozen.items()),completedAt=time.time());save()
 (out/'latest.json').write_text(json.dumps(dict(report,path=str(work)),indent=2)+'\n')
print({k:report[k]for k in ['status','cases','differences','sourceHeld']})
