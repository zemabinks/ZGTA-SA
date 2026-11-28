#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Actual foot landing event and audio dispatch; speaker output is recorded."""
from pathlib import Path
import argparse,hashlib,json,os,platform,runpy,subprocess,textwrap,time
BASE=Path(__file__).resolve().parents[2];root=BASE
parser=argparse.ArgumentParser(description=__doc__)
parser.add_argument('--expect-missing-landings',action='store_true')
args=parser.parse_args();os.setpriority(os.PRIO_PROCESS,0,15)
out=BASE/'local-only/research/jump-landing-213';out.mkdir(parents=True,exist_ok=True)
driver=(BASE/'tests/movement/smoke_native_forward_jump.py').read_text()
a=driver.index(' helper=runpy.run_path(');b=driver.index(' work=out/(label+',a)
builder=textwrap.dedent(driver[a:b]);needle="(BASE/'tests/movement/smoke_native_forward_jump.swift')"
assert builder.count(needle)==1
builder=builder.replace(needle,"(BASE/'tests/audio/smoke_native_jump_landing.swift')")
exec(compile(builder,str(out/'selected-assembly.py'),'exec'))
audio=(BASE/'ios/App/NativeGameAudio.swift').read_text()
source=source.replace('// ACTUAL_AUDIO_DISPATCH',function(audio,'func footstep('))
source+='\n'+(BASE/'ios/App/NativeFootstepAudio.swift').read_text()
work=out/str(time.time_ns());work.mkdir();(work/'main.swift').write_text(source)
physics=['SwiftRapierWorld','NativeCharacterMotor','NativeRapierCharacterQueries','NativeCharacterController','NativeClimbController','NativeRapierClimbQueries']
files=[BASE/'ios/App'/f'{n}.swift'for n in physics+names+['NativeSkeletalActor','NativeWorldRenderer','NativeGameAudio','NativeFootstepAudio']]+[Path(__file__),Path(__file__).with_suffix('.swift'),BASE/'tests/movement/smoke_native_climb_runtime.swift',BASE/'tests/movement/smoke_native_forward_jump.py',BASE/'local-only/site/game/native/models/animations.clips.bin',BASE/'local-only/site/game/native/foot-animation.json',BASE/'local-only/site/game/native/audio.json']
sha=lambda p:hashlib.sha256(p.read_bytes()).hexdigest();frozen={str(p):sha(p)for p in files}
report={'status':'RUNNING','startedAt':time.time(),'inputs':frozen,'carrierSHA256':hashlib.sha256(source.encode()).hexdigest()}
def save():(work/'report.json').write_text(json.dumps(report,indent=2)+'\n')
save()
try:
 command=['xcrun','swiftc','-parse-as-library','-whole-module-optimization','-Onone','-num-threads','1','-j','1','-module-cache-path',str(BASE/'local-only/research/forward-jump-210/modules'),'-I',str(BASE/'native-physics/include'),*[str(BASE/'ios/App'/f'{n}.swift')for n in physics],str(work/'main.swift'),'-L',str(BASE/f'local-only/native-physics/macos-{platform.machine()}'),'-lzgtasa_native_physics','-framework','Security','-framework','CoreFoundation','-o',str(work/'verify')]
 r=subprocess.run(command,capture_output=True,text=True,timeout=600);(work/'compile.log').write_text(r.stdout+r.stderr);report['compileExit']=r.returncode;save();assert r.returncode==0
 r=subprocess.run([str(work/'verify'),str(BASE),str(work/'actual-cases.json')]+(['before']if args.expect_missing_landings else []),capture_output=True,text=True,timeout=90);(work/'runtime.log').write_text(r.stdout+r.stderr);report['runtimeExit']=r.returncode;save();assert r.returncode==(42 if args.expect_missing_landings else 0)
 actual=json.loads((work/'actual-cases.json').read_text());report.update(status=actual['status'],differences=actual['differences'])
except BaseException as e:
 report.update(status='FAIL',error=repr(e));raise
finally:
 report.update(inputsHeld=all(sha(Path(p))==h for p,h in frozen.items()),completedAt=time.time(),path=str(work));save();(out/'latest.json').write_text(json.dumps(report,indent=2)+'\n')
assert report['inputsHeld'];print(report['status'],report['differences'])
