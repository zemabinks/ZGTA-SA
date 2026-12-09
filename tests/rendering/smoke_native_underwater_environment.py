#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Actual environment decoder and literal renderer binding; authored weather by default."""
import argparse,hashlib,json,os,subprocess,time
from pathlib import Path
ROOT=Path(__file__).resolve().parents[2]

def authored():
    lines=[]
    for w in range(23):
        lines.append('//// AUTHORED_'+str(w))
        for s in range(8):
            row=[0.0]*51;row[:6]=[20+w,30+s,40,32+s*8,80+w*2,120+s]
            row[9:15]=[80+w,90+s,100,120+w,130+s,140]
            row[24]=90+w;row[27:29]=[1000+w*30,400+w*5]
            row[36:40]=[50+w,70+s,90,128];row[50]=(w+s)%3+0.25
            lines.append(' '.join(map(str,row)))
    return '\n'.join(lines)+'\n'

def main():
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('--original',type=Path);p.add_argument('--negative-environment',type=Path);p.add_argument('--negative-renderer',type=Path);a=p.parse_args()
    os.setpriority(os.PRIO_PROCESS,0,15)
    paths=[ROOT/'ios/App'/n for n in ['NativeWorldEnvironment.swift','NativeWorldRenderer.swift','ServerAddress.swift']]+[Path(__file__),Path(__file__).with_suffix('.swift')]
    paths += [p for p in [a.original,a.negative_environment,a.negative_renderer]if p]
    held={str(p.resolve()):hashlib.sha256(p.read_bytes()).hexdigest()for p in paths}
    out=ROOT/'local-only/research/underwater-environment'/str(time.time_ns());out.mkdir(parents=True)
    original=a.original or out/'authored.dat'
    if not a.original:original.write_text(authored())
    renderer=(a.negative_renderer or paths[1]).read_text();start=renderer.index('        conditions = environment?.sample(')
    prefix=renderer.rfind('        waterWaves.set(',0,start)
    # Current source advances the wave clock before the camera query. The
    # preceding renderer has no query; add only its harmless wave-clock carrier.
    if prefix<renderer.index('        let weather: NativeRegionalWeather.State'):
        binding='        waterWaves.set(timeMilliseconds: atmosphereMilliseconds,roughness:0.5)\n'+renderer[start:renderer.index('\n        if recordIsolatedDrawing',start)]
    else:binding=renderer[prefix:renderer.index('\n        if recordIsolatedDrawing',start)]
    environment=(a.negative_environment or paths[0]).read_text()
    if a.negative_environment:
        environment+='''\nextension NativeWorldEnvironment {
            func sample(weatherFrom:Int,to:Int,blend:Float,hour:Float,altitude:Float,interiorSky:UInt8?=nil,underwater:Float)->Conditions {
                sample(weatherFrom:weatherFrom,to:to,blend:blend,hour:hour,altitude:altitude,interiorSky:interiorSky)
            }
            static func originalUnderwaterShare(camera:SIMD3<Float>,forward:SIMD3<Float>,water:(SIMD3<Float>)->Float?)->Float {0}
        }\n'''
    (out/'Environment.swift').write_text(environment)
    (out/'main.swift').write_text(paths[4].read_text().replace('        // ACTUAL_RENDERER_WATER_ENVIRONMENT',binding))
    with(out/'compile.log').open('x')as log:
        built=subprocess.run(['xcrun','swiftc','-Onone','-whole-module-optimization','-j','1','-num-threads','1','-module-cache-path',str(ROOT/'local-only/swift-modules'),str(out/'Environment.swift'),str(paths[2]),str(out/'main.swift'),'-o',str(out/'verify')],stdout=log,stderr=subprocess.STDOUT,timeout=180)
    report={'compilerExit':built.returncode,'ownedOriginalUsed':bool(a.original),'negativeEnvironment':bool(a.negative_environment),'negativeRenderer':bool(a.negative_renderer),'inputs':held,'scope':'Actual environment/camera helper and literal production binding. Authored table unless supplied privately; no GPU, original waterline runtime or full visual parity claim.'}
    if built.returncode==0:
        ran=subprocess.run([str(out/'verify'),str(original)],capture_output=True,text=True,timeout=30)
        report.update(exit=ran.returncode,output=ran.stdout+ran.stderr);(out/'runtime.log').write_text(report['output'])
    else:report['diagnostic']=(out/'compile.log').read_text()[-2500:]
    report['inputsHeld']=all(hashlib.sha256(Path(p).read_bytes()).hexdigest()==sha for p,sha in held.items())
    report['status']='PASS'if built.returncode==0 and report.get('exit')==0 and report['inputsHeld']else'FAIL'
    (out/'report.json').write_text(json.dumps(report,indent=2)+'\n');print(json.dumps({k:v for k,v in report.items()if k!='inputs'}));raise SystemExit(built.returncode or report.get('exit',2))
if __name__=='__main__':main()
