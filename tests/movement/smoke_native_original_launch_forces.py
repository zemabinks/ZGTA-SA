#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Actual motor force-order gate; authored free queries and legacy-unit table."""
import argparse,hashlib,json,os,subprocess,time
from pathlib import Path

ROOT=Path(__file__).resolve().parents[2]
p=argparse.ArgumentParser(description=__doc__)
p.add_argument('--negative-motor-source',type=Path)
args=p.parse_args();os.setpriority(os.PRIO_PROCESS,0,15)
out=ROOT/'local-only/research/original-launch-forces'/str(time.time_ns());out.mkdir(parents=True)
motor=ROOT/'ios/App/NativeCharacterMotor.swift'
inputs=[motor,ROOT/'ios/App/NativeCharacterController.swift',ROOT/'ios/App/NativeWorldRenderer.swift',Path(__file__),Path(__file__).with_suffix('.swift')]
if args.negative_motor_source:inputs.append(args.negative_motor_source.resolve())
frozen={str(f):hashlib.sha256(f.read_bytes()).hexdigest()for f in inputs}
renderer=inputs[2].read_text();controller=inputs[1].read_text()
assert renderer.count('motion.applyGravityOnLaunch = usesClassicPlayerMovement')==1
assert controller.count('applyGravityOnLaunch: input.applyGravityOnLaunch')==1
rows=[]
for label,path in ([('previous',args.negative_motor_source)]if args.negative_motor_source else [])+[('current',motor)]:
    source=path.read_text();interfaceOnly=False
    if label=='previous':
        # Introduce only the new unused argument in the old interface. The
        # historical force algorithm remains byte-preserved and must execute.
        old='carrying: UInt64? = nil) {'
        assert source.count(old)==1 and 'applyGravityOnLaunch'not in source
        source=source.replace(old,'carrying: UInt64? = nil,applyGravityOnLaunch:Bool=false) {')
        interfaceOnly=True
    generated=out/(label+'.swift');generated.write_text(source+'\n'+inputs[4].read_text());binary=out/label
    with(out/(label+'-compile.log')).open('x')as log:
        result=subprocess.run(['xcrun','swiftc','-parse-as-library','-j','1','-whole-module-optimization','-Onone','-num-threads','1','-module-cache-path',str(ROOT/'local-only/swift-modules'),str(generated),'-o',str(binary)],stdout=log,stderr=subprocess.STDOUT,timeout=120)
    assert result.returncode==0,'Compile failure is not a force-order witness'
    result=subprocess.run([str(binary)],capture_output=True,text=True,timeout=20)
    (out/(label+'-runtime.log')).write_text(result.stdout+result.stderr)
    rows.append({'label':label,'exit':result.returncode,'interfaceOnly':interfaceOnly,'output':result.stdout})
    if label=='previous':assert result.returncode==42 and 'original launch gravity delivery'in result.stdout
    else:assert result.returncode==0 and 'PASS'in result.stdout
held=all(hashlib.sha256(Path(n).read_bytes()).hexdigest()==sha for n,sha in frozen.items());assert held
report={'status':'PASS','results':rows,'inputs':frozen,'inputsHeld':held,'scope':'Actual motor and literal production flag forwarding; authored free space and independently calculated legacy-unit force table. No original trajectory, full-vector air drag, collision, normal app or hardware acceptance.'}
(out/'report.json').write_text(json.dumps(report,indent=2)+'\n');print(json.dumps({'status':'PASS','results':rows,'report':str(out/'report.json')}))
