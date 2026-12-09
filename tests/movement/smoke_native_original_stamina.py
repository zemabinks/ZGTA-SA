#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Actual stamina/counter and literal renderer profile selection; asset-free."""
import hashlib,json,os,subprocess,time
from pathlib import Path
ROOT=Path(__file__).resolve().parents[2]
os.setpriority(os.PRIO_PROCESS,0,15)
paths=[ROOT/'ios/App/NativeSprintController.swift',ROOT/'ios/App/NativeWorldRenderer.swift',Path(__file__),Path(__file__).with_suffix('.swift')]
frozen={str(p):hashlib.sha256(p.read_bytes()).hexdigest()for p in paths}
renderer=paths[1].read_text()
def block(marker):
    start=renderer.index(marker);opening=renderer.index('{',start);depth=1;end=opening+1
    while depth:
        depth+=(renderer[end]=='{')-(renderer[end]=='}');end+=1
    return renderer[start:end]
assert renderer.count('configureInstalledStamina()')==2
setter=block('private var installedPlayerMode:')
assert setter.count('configureInstalledStamina()')==1
owner=block('private var usesClassicPlayerMovement:')+'\n'+block('private func configureInstalledStamina()')
source=paths[0].read_text()+'\n'+block('enum NativeInstalledPlayerMode {')+'\n'+paths[3].read_text().replace('// ACTUAL_ORIGINAL_STAMINA_OWNER',owner)
out=ROOT/'local-only/research/original-stamina'/str(time.time_ns());out.mkdir(parents=True)
generated=out/'main.swift';generated.write_text(source)
with(out/'compile.log').open('x')as log:
    result=subprocess.run(['xcrun','swiftc','-parse-as-library','-j','1','-whole-module-optimization','-Onone','-num-threads','1','-module-cache-path',str(ROOT/'local-only/swift-modules'),str(generated),'-o',str(out/'verify')],stdout=log,stderr=subprocess.STDOUT,timeout=120)
assert result.returncode==0,'Compilation failure is not stamina acceptance'
result=subprocess.run([str(out/'verify')],capture_output=True,text=True,timeout=30)
(out/'runtime.log').write_text(result.stdout+result.stderr)
held=all(hashlib.sha256(Path(p).read_bytes()).hexdigest()==sha for p,sha in frozen.items())
report={'status':'PASS'if result.returncode==0 and held else'FAIL','exit':result.returncode,'output':result.stdout+result.stderr,'inputs':frozen,'inputsHeld':held,'scope':'Actual stamina/counter and renderer selection; independently calculated expectations and authored schedules. No full stat progression, swimming/bike exhaustion, normal app or hardware acceptance.'}
(out/'report.json').write_text(json.dumps(report,indent=2)+'\n');print(json.dumps({k:v for k,v in report.items()if k!='inputs'}));raise SystemExit(result.returncode or(0 if held else 2))
