#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Actual minimum-force block and CLP landing-rate owner; authored fixtures."""
import argparse,hashlib,json,os,subprocess,time
from pathlib import Path
ROOT=Path(__file__).resolve().parents[2]
p=argparse.ArgumentParser(description=__doc__)
p.add_argument('--negative-renderer-source',type=Path)
p.add_argument('--negative-foot-source',type=Path)
p.add_argument('--negative-ground-sprint-source',type=Path)
args=p.parse_args();os.setpriority(os.PRIO_PROCESS,0,15)
names=['NativeSkeletalActor','NativeGunAnimation','NativeSwimAnimation','NativeFlightAnimation','NativeSprintController','NativeFootAnimation','NativeWorldRenderer']
paths=[ROOT/'ios/App'/(n+'.swift')for n in names]+[ROOT/'tests/movement/smoke_native_landing_gait.swift',Path(__file__),Path(__file__).with_suffix('.swift')]
paths += [p.resolve()for p in [args.negative_renderer_source,args.negative_foot_source,args.negative_ground_sprint_source]if p]
frozen={str(p):hashlib.sha256(p.read_bytes()).hexdigest()for p in paths}
actor=paths[0].read_text();common=actor[:actor.index('struct NativeSkinVertex')].replace('import Metal','')
common+='\nfinal class NativeSkeletalActor {\n'+actor[actor.index('    struct OriginalAim {'):actor.index('    struct Pose {')]+'}\n'
for path in paths[1:5]:common+='\n'+path.read_text()
fixture=paths[7].read_text().split('let kinds=')[0]
def block(text,marker):
    start=text.index(marker);opening=text.index('{',start);depth=1;end=opening+1
    while depth:
        depth+=(text[end]=='{')-(text[end]=='}');end+=1
    return text[start:end]
current=paths[6].read_text()
assert current.count('animation.originalLandingBodyModifier = NativeOriginalJumpProfile.initial.modifier')==1
out=ROOT/'local-only/research/original-air-transitions'/str(time.time_ns());out.mkdir(parents=True)
cases=[]
if args.negative_renderer_source:cases.append(('previous-renderer',paths[5],args.negative_renderer_source,'original assistance spent budget'))
if args.negative_foot_source:cases.append(('previous-foot',args.negative_foot_source,paths[6],'original landing body rate'))
if args.negative_ground_sprint_source:cases.append(('previous-ground-sprint',args.negative_ground_sprint_source,paths[6],'retained original sprint landing state'))
cases.append(('current',paths[5],paths[6],None));results=[]
for label,footPath,rendererPath,witness in cases:
    foot=footPath.read_text();adapter=False
    if label=='previous-foot':
        marker='var originalLandingSprintHeld: Bool?'
        assert foot.count(marker)==1 and 'originalLandingBodyModifier'not in foot
        foot=foot.replace(marker,marker+'\n        var originalLandingBodyModifier:Double=1')
        adapter=True # Unused interface field only; action algorithm unchanged.
    actual=block(rendererPath.read_text(),'if footJumped && !climbJump && state.rising > 0 && footJumpMinimum < 1 {')
    text=common+'\n'+foot+'\n'+fixture+'\n'+paths[9].read_text().replace('// ACTUAL_MINIMUM_FORWARD_OWNER',actual)
    generated=out/(label+'.swift');generated.write_text(text)
    with(out/(label+'-compile.log')).open('x')as log:
        r=subprocess.run(['xcrun','swiftc','-parse-as-library','-j','1','-whole-module-optimization','-Onone','-num-threads','1','-module-cache-path',str(ROOT/'local-only/swift-modules'),str(generated),'-o',str(out/label)],stdout=log,stderr=subprocess.STDOUT,timeout=180)
    assert r.returncode==0,'Compilation failure is not an airtime/landing witness'
    r=subprocess.run([str(out/label)],capture_output=True,text=True,timeout=30)
    (out/(label+'-runtime.log')).write_text(r.stdout+r.stderr)
    assert r.returncode==(42 if witness else 0)and(witness or'PASS')in r.stdout
    results.append({'label':label,'exit':r.returncode,'output':r.stdout,'interfaceOnly':adapter})
held=all(hashlib.sha256(Path(p).read_bytes()).hexdigest()==h for p,h in frozen.items());assert held
report={'status':'PASS','results':results,'inputs':frozen,'inputsHeld':held,'scope':'Literal production forward-assist block, actual foot/CLP animation and authored tracks. Not full landing anticipation, original trajectories, full sprint-state ownership, ordinary app or hardware acceptance.'}
(out/'report.json').write_text(json.dumps(report,indent=2)+'\n');print(json.dumps({'status':'PASS','results':results,'report':str(out/'report.json')}))
