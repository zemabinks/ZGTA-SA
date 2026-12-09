#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Actual root sampler and swim resistance with authored phase/axis witnesses."""
import argparse,hashlib,json,os,subprocess,time
from pathlib import Path
ROOT=Path(__file__).resolve().parents[2]

def block(text,marker):
    a=text.index(marker);i=text.index('{',a)+1;depth=1
    while depth:depth+=(text[i]=='{')-(text[i]=='}');i+=1
    return text[a:i]

def main():
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('--negative-animation',type=Path);p.add_argument('--negative-controller',type=Path);p.add_argument('--owned-library',type=Path);a=p.parse_args()
    os.setpriority(os.PRIO_PROCESS,0,15)
    app=ROOT/'ios/App';paths=[app/(n+'.swift')for n in ['NativeSkeletalActor','NativeFootAnimation','NativeSwimAnimation','NativeSwimController','NativeWorldRenderer']]
    paths += [Path(__file__),Path(__file__).with_suffix('.swift')]
    hashes={str(f):hashlib.sha256(f.read_bytes()).hexdigest()for f in paths}
    if a.owned_library:hashes[str(a.owned_library.resolve())]=hashlib.sha256(a.owned_library.read_bytes()).hexdigest()
    actor=paths[0].read_text();common=actor[:actor.index('struct NativeSkinVertex')].replace('import Metal\n','').replace('import CryptoKit\n','')
    common+='\n'+block(paths[1].read_text(),'struct NativeSkeletalBlend {')+'\n'+paths[3].read_text()+'\n'+paths[-1].read_text()
    foot=paths[1].read_text();world=paths[4].read_text()
    assert 'self.library.travel(clip,at:time)'in foot and 'swimAnimation.rootVelocity'in block(foot,'var originalSwimRootVelocity:')
    assert 'originalMoveVelocity:previousSwimRootVelocity)'in world
    out=ROOT/'local-only/research/original-swim-root'/str(time.time_ns());out.mkdir(parents=True);results=[]
    def run(label,animation,controller=None):
        carrier=common if controller is None else common.replace(paths[3].read_text(),controller,1)
        f=out/(label+'.swift');f.write_text(animation+'\n'+carrier)
        with(out/(label+'-compile.log')).open('x')as log:
            built=subprocess.run(['xcrun','swiftc','-parse-as-library','-Onone','-j','1','-num-threads','1','-module-cache-path',str(ROOT/'local-only/swift-modules'),str(f),'-o',str(out/label)],stdout=log,stderr=subprocess.STDOUT,timeout=120)
        assert built.returncode==0,'Compilation failure is not acceptance: '+label
        command=[str(out/label)]+([str(a.owned_library)]if a.owned_library else [])
        ran=subprocess.run(command,capture_output=True,text=True,timeout=40);(out/(label+'-runtime.log')).write_text(ran.stdout+ran.stderr)
        row=dict(label=label,compileExit=built.returncode,exit=ran.returncode,output=ran.stdout+ran.stderr);results.append(row)
        if label=='preceding':assert ran.returncode==2 and 'Original root interval was not sampled'in ran.stdout,row
        elif label=='preceding-resistance':assert ran.returncode==2 and 'Original resistance ignored its animation root interval'in ran.stdout,row
        else:assert ran.returncode==0 and 'PASS'in ran.stdout,row
    if a.negative_animation:
        old=a.negative_animation.read_text();assert 'rootVelocity'not in old
        # Interface adapter only: the preceding animation still has no root owner.
        old+='\nextension NativeSwimAnimation {\n convenience init(rootPosition:((String,Double)->SIMD2<Double>)?,duration:@escaping(String)->Double?){self.init(duration:duration)}\n var rootVelocity:SIMD2<Double>?{nil}\n}\n'
        run('preceding',old)
    if a.negative_controller:
        old=a.negative_controller.read_text();assert 'originalMoveVelocity'not in old
        old+='''\nextension NativeSwimController {
            func step(delta:Double,depth:Double?,grounded:Bool=false,heading:Double=0,
                feet:V?=nil,jump:Bool=false,ledge:(()->V?)?=nil,dead:Bool=false,
                strokeEffort:Double=0,surfaceSubmergence:Double=0.55,
                originalMoveVelocity:SIMD2<Double>?)->Output? {
                step(delta:delta,depth:depth,grounded:grounded,heading:heading,
                     feet:feet,jump:jump,ledge:ledge,dead:dead,
                     strokeEffort:strokeEffort,surfaceSubmergence:surfaceSubmergence)
            }
        }\n'''
        run('preceding-resistance',paths[2].read_text(),old)
    run('current',paths[2].read_text())
    assert hashes=={name:hashlib.sha256(Path(name).read_bytes()).hexdigest()for name in hashes}
    report=dict(status='PASS',results=results,inputs=hashes,inputsHeld=True,scope='Actual animation/controller with authored roots; optional owned CLP stays local. No device, GPU or original trajectory claim.')
    (out/'report.json').write_text(json.dumps(report,indent=2)+'\n');(out.parent/'latest.json').write_text(json.dumps(dict(path=str(out),status='PASS'))+'\n');print(json.dumps({k:v for k,v in report.items()if k!='inputs'}))
if __name__=='__main__':main()
