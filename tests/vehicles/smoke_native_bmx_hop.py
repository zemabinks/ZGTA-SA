#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Actual bike/rider/Rapier hop timing using the owner-provided original clip."""
from pathlib import Path
import hashlib,json,mmap,os,platform,struct,subprocess,time
ROOT=Path(__file__).resolve().parents[2]
OUT=ROOT/'local-only/research/bmx-hop';OUT.mkdir(parents=True,exist_ok=True)
os.setpriority(os.PRIO_PROCESS,0,15)
asset=ROOT/'local-only/site/game/native/models/animations.clips.bin'
with asset.open('rb')as stream,mmap.mmap(stream.fileno(),0,access=mmap.ACCESS_READ)as data:
    assert data[:4]==b'CLP1'
    name=b'bmx/bmx_bunnyhop';offset=data.find(name)
    assert offset>2 and struct.unpack_from('<H',data,offset-2)[0]==len(name)
    duration=struct.unpack_from('<f',data,offset+len(name))[0]
    assert 0.2<duration<10
work=OUT/str(time.time_ns());work.mkdir()
names=['SwiftRapierWorld','NativeVehicleDynamics','NativeVehicleForces','NativeVehicleBuoyancy','NativeFlightDynamics','NativeBikeDynamics','NativeRiderAnimation']
library=ROOT/f'local-only/native-physics/macos-{platform.machine()}'
subprocess.run(['python3',str(ROOT/'native-physics/source_stamp.py'),'check',str(library)],check=True)
inputs=[ROOT/'ios/App'/f'{n}.swift'for n in names]
inputs += [ROOT/'ios/App/NativeGroundVehicle.swift',ROOT/'ios/App/NativeWorldRenderer.swift',asset,Path(__file__),Path(__file__).with_suffix('.swift'),library/'libzgtasa_native_physics.a']
sha=lambda path:hashlib.sha256(path.read_bytes()).hexdigest()
frozen={str(path):sha(path)for path in inputs}
report={'status':'RUNNING','sourceHashes':frozen,'clipDuration':duration,'startedAt':time.time()}
def save():(work/'report.json').write_text(json.dumps(report,indent=2)+'\n')
save()
try:
    command=['xcrun','swiftc','-parse-as-library','-whole-module-optimization','-Onone','-num-threads','1','-j','1','-module-cache-path',str(OUT/'modules'),'-I',str(ROOT/'native-physics/include')]
    command += [str(ROOT/'ios/App'/f'{name}.swift')for name in names]
    command += [str(Path(__file__).with_suffix('.swift')),'-L',str(library),'-lzgtasa_native_physics','-framework','Security','-framework','CoreFoundation','-o',str(work/'verify')]
    for label,command in [('compile',command),('runtime',[str(work/'verify'),str(duration),str(work/'cases.json')])]:
        result=subprocess.run(command,capture_output=True,text=True,timeout=600)
        (work/f'{label}.log').write_text(result.stdout+result.stderr)
        report[label+'Exit']=result.returncode;save();assert result.returncode==0,label
    actual=json.loads((work/'cases.json').read_text())
    report.update(status=actual['status'],cases=len(actual['cases']),differences=actual['differences'])
    assert report['cases']==37 and report['differences']==0
except BaseException as error:
    report.update(status='FAIL',error=repr(error));raise
finally:
    report.update(sourceHeld=all(sha(Path(path))==value for path,value in frozen.items()),completedAt=time.time())
    save();(OUT/'latest.json').write_text(json.dumps(dict(report,path=str(work)),indent=2)+'\n')
print(report['status'],report['cases'],'BMX timing/contact/ownership contexts')
