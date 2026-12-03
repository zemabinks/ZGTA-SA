#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Actual surface/underwater swim collision response and wall sliding."""
from pathlib import Path
import argparse,hashlib,json,os,platform,runpy,subprocess,time
root=Path(__file__).resolve().parents[2]
parser=argparse.ArgumentParser(description=__doc__)
parser.add_argument('--physics-library',type=Path,default=root/f'local-only/native-physics/macos-{platform.machine()}/libzgtasa_native_physics.a')
parser.add_argument('--output',type=Path,default=root/'local-only/research/swim-collision')
args=parser.parse_args(); library=args.physics_library.resolve(strict=True)
out=args.output.resolve();out.mkdir(parents=True,exist_ok=True)
os.setpriority(os.PRIO_PROCESS,0,15)
scope=runpy.run_path(str(root/'tests/movement/smoke_native_fixed_velocity.py'))
driver=(root/'tests/movement/smoke_native_fixed_velocity.py').read_text()
body=driver[driver.index('    renderer ='):driver.index('    output =')]
exec(compile(body.replace('\n    ','\n').lstrip(),str(out/'assembly.py'),'exec'),scope)
renderer=scope['renderer']; function=scope['function']
mode=function(renderer,'enum NativeInstalledPlayerMode {')
carrier=scope['source'].split('@main enum Gate {')[0]
marker='final class FixedVelocityHarness {'
assert carrier.count(marker)==1
policy=function(renderer,'private var installedPlayerMode:').replace('private var installedPlayerMode:', 'var installedPlayerMode:', 1)
policy+='\n'+function(renderer,'private var usesClassicPlayerMovement:')
source=mode+'\n'+carrier.replace(marker,marker+'\n'+policy)+Path(__file__).with_suffix('.swift').read_text()
work=out/str(time.time_ns());work.mkdir();(work/'main.swift').write_text(source)
names=['SwiftRapierWorld','NativeCharacterMotor','NativeRapierCharacterQueries','NativeCharacterController','NativeGameInput']
owners=names+['NativeWorldRenderer','NativeSkeletalActor','NativeCombatEligibility','NativeGunAnimation','NativeSwimAnimation','NativeFlightAnimation','NativeFootAnimation','NativePersonalFlightController','NativeFootLocomotion','NativeHeadingContinuity','NativeSprintController','NativeSwimController','NativeMelee']
files=[root/'ios/App'/f'{name}.swift' for name in owners]+[library,Path(__file__),Path(__file__).with_suffix('.swift'),root/'tests/movement/smoke_native_fixed_velocity.py',root/'tests/movement/smoke_native_fixed_velocity.swift',root/'local-only/site/game/native/models/animations.clips.bin']
sha=lambda p:hashlib.sha256(p.read_bytes()).hexdigest()
frozen={str(p):sha(p)for p in files}
report={'status':'RUNNING','startedAt':time.time(),'sourceHashes':frozen}
def save():(work/'report.json').write_text(json.dumps(report,indent=2)+'\n')
save()
try:
 cmd=['xcrun','swiftc','-parse-as-library','-whole-module-optimization','-Onone','-num-threads','1','-j','1','-module-cache-path',str(out/'modules'),'-I',str(root/'native-physics/include'),*[str(root/'ios/App'/f'{n}.swift')for n in names],str(work/'main.swift'),str(library),'-framework','Security','-framework','CoreFoundation','-o',str(work/'verify')]
 r=subprocess.run(cmd,capture_output=True,text=True,timeout=600);(work/'compile.log').write_text(r.stdout+r.stderr);report['compileExit']=r.returncode;save();assert r.returncode==0
 r=subprocess.run([str(work/'verify'),str(root),str(work/'cases.json')],capture_output=True,text=True,timeout=180);(work/'runtime.log').write_text(r.stdout+r.stderr);report['runtimeExit']=r.returncode;save()
 assert r.returncode==0
 actual=json.loads((work/'cases.json').read_text());report.update(status=actual['status'],cases=len(actual['cases']),destinations=len(actual['movement']),differences=actual['differences']);assert len(actual['cases'])==20 and len(actual['movement'])==3 and actual['differences']==0
except BaseException as e:
 report.update(status='FAIL',error=repr(e));raise
finally:
 report.update(sourceHeld=all(sha(Path(p))==h for p,h in frozen.items()),completedAt=time.time());save()
(out/'latest.json').write_text(json.dumps(dict(report,path=str(work)),indent=2)+'\n')
print(report['status'],report.get('cases'),report.get('differences'),flush=True)
