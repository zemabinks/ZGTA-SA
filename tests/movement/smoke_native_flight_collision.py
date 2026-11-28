#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Actual flight collision response, sliding and resource-pause transitions."""
from pathlib import Path
import hashlib,json,os,platform,runpy,subprocess,time
root=Path(__file__).resolve().parents[2]
out=root/'local-only/research/flight-collision';out.mkdir(parents=True,exist_ok=True)
os.setpriority(os.PRIO_PROCESS,0,15)
scope=runpy.run_path(str(root/'tests/movement/smoke_native_fixed_velocity.py'))
driver=(root/'tests/movement/smoke_native_fixed_velocity.py').read_text()
body=driver[driver.index('    renderer ='):driver.index('    output =')]
exec(compile(body.replace('\n    ','\n').lstrip(),str(out/'assembly.py'),'exec'),scope)
source=scope['source'].split('@main enum Gate {')[0]+Path(__file__).with_suffix('.swift').read_text()
work=out/str(time.time_ns());work.mkdir();(work/'main.swift').write_text(source)
names=['SwiftRapierWorld','NativeCharacterMotor','NativeRapierCharacterQueries','NativeCharacterController','NativeGameInput']
files=list((root/'ios/App').glob('*.swift'))+[Path(__file__),Path(__file__).with_suffix('.swift'),root/'tests/movement/smoke_native_fixed_velocity.py',root/'tests/movement/smoke_native_fixed_velocity.swift',root/'tests/movement/smoke_native_flight_contexts.swift',root/'local-only/site/game/native/models/animations.clips.bin']
sha=lambda p:hashlib.sha256(p.read_bytes()).hexdigest()
frozen={str(p):sha(p)for p in files}
report={'status':'RUNNING','startedAt':time.time(),'sourceHashes':frozen}
def save():(work/'report.json').write_text(json.dumps(report,indent=2)+'\n')
save()
try:
 cmd=['xcrun','swiftc','-parse-as-library','-whole-module-optimization','-Onone','-num-threads','1','-j','1','-module-cache-path',str(out/'modules'),'-I',str(root/'native-physics/include'),*[str(root/'ios/App'/f'{n}.swift')for n in names],str(work/'main.swift'),'-L',str(root/f'local-only/native-physics/macos-{platform.machine()}'),'-lzgtasa_native_physics','-framework','Security','-framework','CoreFoundation','-o',str(work/'verify')]
 r=subprocess.run(cmd,capture_output=True,text=True,timeout=600);(work/'compile.log').write_text(r.stdout+r.stderr);report['compileExit']=r.returncode;save();assert r.returncode==0
 r=subprocess.run([str(work/'verify'),str(root),str(work/'cases.json')],capture_output=True,text=True,timeout=180);(work/'runtime.log').write_text(r.stdout+r.stderr);report['runtimeExit']=r.returncode;save()
 assert r.returncode==0
 actual=json.loads((work/'cases.json').read_text());report.update(status=actual['status'],cases=len(actual['cases']),differences=actual['differences']);assert len(actual['cases'])==28 and actual['differences']==0
except BaseException as e:
 report.update(status='FAIL',error=repr(e));raise
finally:
 report.update(sourceHeld=all(sha(Path(p))==h for p,h in frozen.items()),completedAt=time.time());save()
(out/'latest.json').write_text(json.dumps(dict(report,path=str(work)),indent=2)+'\n')
print(report['status'],report.get('cases'),report.get('differences'),flush=True)
