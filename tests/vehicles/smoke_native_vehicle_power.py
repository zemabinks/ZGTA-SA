#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Focused actual engine-force and passive-audio ownership checks."""
from pathlib import Path
import hashlib,json,subprocess,tempfile

ROOT=Path(__file__).resolve().parents[2]
NAMES=['NativeVehicleDynamics','NativeVehicleForces','NativeVehicleBuoyancy','NativeFlightDynamics','NativeBikeDynamics','NativeTrainDynamics',
       'NativeVehicleInputOwnership','NativeVehicleAudioDynamics']
out=ROOT/'local-only/research/vehicle-power'
out.mkdir(parents=True,exist_ok=True)
paths=[ROOT/'ios/App'/(name+'.swift') for name in NAMES]+[Path(__file__),Path(__file__).with_suffix('.swift')]
before={p:p.read_bytes() for p in paths}
with tempfile.TemporaryDirectory(dir=out,prefix='gate-') as name:
    work=Path(name)
    sources=[]
    for path in paths:
        if path.suffix=='.swift':
            dest=work/path.name;dest.write_bytes(before[path]);sources.append(str(dest))
    compiled=subprocess.run(['xcrun','swiftc','-parse-as-library','-j','1','-num-threads','1',
        '-module-cache-path',str(out/'modules'),*sources,'-o',str(work/'verify')],capture_output=True,text=True)
    (out/'compile.log').write_text(compiled.stdout+compiled.stderr)
    if compiled.returncode:print(compiled.stderr);compiled.check_returncode()
    result=subprocess.run([str(work/'verify')],capture_output=True,text=True)
    held=all(path.read_bytes()==data for path,data in before.items())
    report={'status':'PASS' if result.returncode==0 and held else 'FAIL','sourceUnchanged':held,
        'sourceHashes':{str(path.relative_to(ROOT)):hashlib.sha256(data).hexdigest() for path,data in before.items()},
        'output':result.stdout+result.stderr,'limits':['Authored handling, no-contact road/bike carriers and a flat-water boat; no original corpus, renderer, Rapier integration, network, device or retail acceptance.','Train owner integration, grounded motorcycle/bicycle power policy on stock clients and aircraft autorotation need separate checks.']}
    (out/'report.json').write_text(json.dumps(report,indent=2)+'\n')
    print(result.stdout+result.stderr,end='');result.check_returncode();assert held
