#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Original jetpack near-stop outcomes, no reversal and hosted-profile isolation."""
import argparse,hashlib,json,os,subprocess,time
from pathlib import Path
ROOT=Path(__file__).resolve().parents[2]

def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('--negative-controller',type=Path);p.add_argument('--negative-renderer',type=Path)
    a=p.parse_args();os.setpriority(os.PRIO_PROCESS,0,15)
    controller=ROOT/'ios/App/NativePersonalFlightController.swift';renderer=ROOT/'ios/App/NativeWorldRenderer.swift'
    paths=[controller,renderer,Path(__file__),Path(__file__).with_suffix('.swift')]+[x for x in [a.negative_controller,a.negative_renderer]if x]
    held={str(x.resolve()):hashlib.sha256(x.read_bytes()).hexdigest()for x in paths}
    source=(a.negative_controller or controller).read_text()
    if a.negative_controller:
        # Add only the new call boundary; the original body remains unchanged.
        source=source.replace('gravityAcceleration:Double=20)->Step?', 'gravityAcceleration:Double=20,originalJetpack:Bool=false)->Step?')
        if 'func canTakeOff(' not in source:
            # Older flight owners exposed only the ground-independent decision.
            source += '\nextension NativePersonalFlightController { func canTakeOff(grounded: Bool, original: Bool) -> Bool { lifts } }\n'
    text=(a.negative_renderer or renderer).read_text();start=text.index('        let stepped=personalFlight.step(delta:delta,')
    cursor=text.index('(',start);depth=1;end=cursor+1
    while depth:
        depth+=(text[end]=='(')-(text[end]==')');end+=1
    call=text[start:end]
    source+='\n'+paths[3].read_text().replace('    // ACTUAL_RENDERER_CALL',call)
    out=ROOT/'local-only/research/original-jetpack-brake'/str(time.time_ns());out.mkdir(parents=True)
    (out/'main.swift').write_text(source)
    with(out/'compile.log').open('x')as log:
        built=subprocess.run(['xcrun','swiftc','-Onone','-whole-module-optimization','-j','1','-num-threads','1','-module-cache-path',str(ROOT/'local-only/swift-modules'),str(out/'main.swift'),'-o',str(out/'verify')],stdout=log,stderr=subprocess.STDOUT,timeout=180)
    r={'compilerExit':built.returncode,'negativeController':bool(a.negative_controller),'negativeRenderer':bool(a.negative_renderer),'inputs':held,'scope':'Actual controller and literal renderer call; independently authored inputs and static arithmetic anchors. No GPU, matched original runtime or complete flight parity claim.'}
    if built.returncode==0:
        ran=subprocess.run([str(out/'verify')],capture_output=True,text=True,timeout=30);r.update(exit=ran.returncode,output=ran.stdout+ran.stderr)
    else:r['diagnostic']=(out/'compile.log').read_text()[-4000:]
    r['inputsHeld']=all(hashlib.sha256(Path(n).read_bytes()).hexdigest()==v for n,v in held.items())
    r['status']='PASS'if built.returncode==0 and r.get('exit')==0 and r['inputsHeld']else'FAIL'
    (out/'report.json').write_text(json.dumps(r,indent=2)+'\n');print(json.dumps({k:v for k,v in r.items()if k!='inputs'}));raise SystemExit(built.returncode or r.get('exit',2))
if __name__=='__main__':main()
