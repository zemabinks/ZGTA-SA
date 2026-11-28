#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Actual ordinary walking departure, airborne wall contact and released input."""
from pathlib import Path
import hashlib,json,os,platform,runpy,subprocess,textwrap,time
root=Path(__file__).resolve().parents[2];BASE=root;out=root/'local-only/research/foot-collision';out.mkdir(parents=True,exist_ok=True)
os.setpriority(os.PRIO_PROCESS,0,15)
driver=(root/'tests/movement/smoke_native_forward_jump.py').read_text();a=driver.index(' helper=runpy.run_path(');b=driver.index(' work=out/(label+',a)
builder=textwrap.dedent(driver[a:b]);needle="(BASE/'tests/movement/smoke_native_forward_jump.swift').read_text()";assert builder.count(needle)==1
builder=builder.replace(needle,"Path(__file__).with_suffix('.swift').read_text()")
exec(compile(builder,str(out/'selected-assembly.py'),'exec'))
work=out/str(time.time_ns());work.mkdir();(work/'main.swift').write_text(source)
names=['SwiftRapierWorld','NativeCharacterMotor','NativeRapierCharacterQueries','NativeCharacterController','NativeClimbController','NativeRapierClimbQueries']
sha=lambda p:hashlib.sha256(p.read_bytes()).hexdigest()
files=list((root/'ios/App').glob('*.swift'))+[Path(__file__),Path(__file__).with_suffix('.swift'),root/'tests/movement/smoke_native_climb_runtime.swift',root/'tests/movement/smoke_native_forward_jump.py',root/'local-only/site/game/native/models/animations.clips.bin',root/'local-only/site/game/native/foot-animation.json']
frozen={str(p):sha(p)for p in files};report={'status':'RUNNING','startedAt':time.time(),'sourceHashes':frozen}
def save():(work/'report.json').write_text(json.dumps(report,indent=2)+'\n')
save()
try:
 cmd=['xcrun','swiftc','-parse-as-library','-whole-module-optimization','-Onone','-num-threads','1','-j','1','-module-cache-path',str(out/'modules'),'-I',str(root/'native-physics/include'),*[str(root/'ios/App'/f'{n}.swift')for n in names],str(work/'main.swift'),'-L',str(root/f'local-only/native-physics/macos-{platform.machine()}'),'-lzgtasa_native_physics','-framework','Security','-framework','CoreFoundation','-o',str(work/'verify')]
 r=subprocess.run(cmd,capture_output=True,text=True,timeout=600);(work/'compile.log').write_text(r.stdout+r.stderr);report['compileExit']=r.returncode;save();assert r.returncode==0
 r=subprocess.run([str(work/'verify'),str(root),str(work/'cases.json')],capture_output=True,text=True,timeout=180);(work/'runtime.log').write_text(r.stdout+r.stderr);report['runtimeExit']=r.returncode;save();assert r.returncode==0
 d=json.loads((work/'cases.json').read_text());report.update(status=d['status'],cases=len(d['cases']),differences=d['differences']);assert len(d['cases'])==30 and d['differences']==0
except BaseException as e:report.update(status='FAIL',error=repr(e));raise
finally:report.update(sourceHeld=all(sha(Path(p))==h for p,h in frozen.items()),completedAt=time.time());save()
(out/'latest.json').write_text(json.dumps(dict(report,path=str(work)),indent=2)+'\n');print(report['status'],report['cases'],report['differences'],flush=True)
