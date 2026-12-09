#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Actual jump profile and literal renderer admission; asset-free numeric gate."""
import argparse,hashlib,json,os,subprocess,time
from pathlib import Path
ROOT=Path(__file__).resolve().parents[2]
p=argparse.ArgumentParser(description=__doc__)
p.add_argument('--negative-renderer-source',type=Path)
args=p.parse_args();os.setpriority(os.PRIO_PROCESS,0,15)
paths=[ROOT/'ios/App/NativeFootLocomotion.swift',ROOT/'ios/App/NativeWorldRenderer.swift',Path(__file__),Path(__file__).with_suffix('.swift')]
if args.negative_renderer_source:paths.append(args.negative_renderer_source.resolve())
frozen={str(p):hashlib.sha256(p.read_bytes()).hexdigest()for p in paths}
out=ROOT/'local-only/research/original-jump-body'/str(time.time_ns());out.mkdir(parents=True)
results=[]
cases=([('previous',args.negative_renderer_source)]if args.negative_renderer_source else [])+[('current',paths[1])]
for label,path in cases:
    lines=path.read_text().splitlines()
    force=[s.strip()for s in lines if 'motion.jump = 'in s and 'jumping = true'in s]
    target=[s.split('let originalLaunchSpeed = ',1)[1]for s in lines if 'let originalLaunchSpeed = 'in s]
    assert len(force)==len(target)==1,'Expected the single actual jump admission and target'
    source=paths[0].read_text()+'\n'+paths[3].read_text().replace('// ACTUAL_JUMP_FORCE',force[0]).replace('/* ACTUAL_JUMP_TARGET */',target[0])
    generated=out/(label+'.swift');generated.write_text(source)
    with(out/(label+'-compile.log')).open('x')as log:
        r=subprocess.run(['xcrun','swiftc','-parse-as-library','-j','1','-whole-module-optimization','-Onone','-num-threads','1','-module-cache-path',str(ROOT/'local-only/swift-modules'),str(generated),'-o',str(out/label)],stdout=log,stderr=subprocess.STDOUT,timeout=120)
    assert r.returncode==0,'Compilation failure is not a body-profile witness'
    r=subprocess.run([str(out/label)],capture_output=True,text=True,timeout=30)
    (out/(label+'-runtime.log')).write_text(r.stdout+r.stderr)
    assert r.returncode==(42 if label=='previous'else 0)
    assert ('original player jump default'if label=='previous'else'PASS')in r.stdout
    results.append({'label':label,'exit':r.returncode,'output':r.stdout})
held=all(hashlib.sha256(Path(p).read_bytes()).hexdigest()==h for p,h in frozen.items());assert held
report={'status':'PASS','results':results,'inputs':frozen,'inputsHeld':held,'scope':'Actual profile and literal jump-admission expressions; independent numeric table. Not full x87 precision, stat progression, actual clearance/controller, original trajectory or hardware acceptance.'}
(out/'report.json').write_text(json.dumps(report,indent=2)+'\n');print(json.dumps({'status':'PASS','results':results,'report':str(out/'report.json')}))
