#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Actual pedestrian contact owner, shared lighting and literal renderer binding."""
import argparse,hashlib,json,os,subprocess,sys,time
from pathlib import Path
ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT))
from tests.resources.smoke_native_actor_selection import extract

def main():
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('--negative-renderer',type=Path);a=p.parse_args();os.setpriority(os.PRIO_PROCESS,0,15)
    paths=[ROOT/'ios/App'/n for n in ['NativeWorldEnvironment.swift','NativeWorldRenderer.swift','ServerAddress.swift']]+[Path(__file__),Path(__file__).with_suffix('.swift')]
    paths += [ROOT/'ios/App/NativeRenderWareDFF.swift',ROOT/'ios/App/NativeOriginalPointLights.swift']
    if a.negative_renderer:paths.append(a.negative_renderer)
    held={str(p.resolve()):hashlib.sha256(p.read_bytes()).hexdigest()for p in paths}
    renderer=(a.negative_renderer or paths[1]).read_text()
    anchor='                var overrides=NativeRenderWareModel.DrawOverrides();overrides.tint.w=opacity'
    region=renderer[renderer.index(anchor):]
    binding=extract(region,'                if usesInstalledGameplay {')
    binding=binding.replace('queued?.identity','queuedIdentity')
    if a.negative_renderer:
        helper=''
    else:
        helper=extract(renderer,'    private func pedestrianModelLighting(')
        assert 'pedestrianModelLighting(identity:queuedIdentity' in binding
        assert 'overrides.ambientColor = pedestrianLighting.ambientColor' in binding
        assert 'pedestrianLightingRayBudget = 8'in renderer and 'pedestrianLightingRayBudget-=1'in renderer
    carrier=paths[4].read_text().replace('    // ACTUAL_HELPER',helper).replace('        // ACTUAL_BINDING','        let modelLighting=fallback\n'+binding)
    out=ROOT/'local-only/research/pedestrian-lighting'/str(time.time_ns());out.mkdir(parents=True);(out/'main.swift').write_text(carrier)
    with(out/'compile.log').open('x')as log:
        built=subprocess.run(['xcrun','swiftc','-Onone','-whole-module-optimization','-j','1','-num-threads','1','-module-cache-path',str(ROOT/'local-only/swift-modules'),str(ROOT/'ios/App/NativeRenderWareDFF.swift'),str(ROOT/'ios/App/NativeOriginalPointLights.swift'),str(paths[0]),str(paths[2]),str(out/'main.swift'),'-o',str(out/'verify')],stdout=log,stderr=subprocess.STDOUT,timeout=180)
    report={'compilerExit':built.returncode,'negativeRenderer':bool(a.negative_renderer),'inputs':held,'scope':'Real environment/contact owner and literal renderer helper/shader assignments with authored query boundaries. No Rapier/GPU or complete original lighting claim.'}
    if built.returncode==0:
        ran=subprocess.run([str(out/'verify')],capture_output=True,text=True,timeout=30);report.update(exit=ran.returncode,output=ran.stdout+ran.stderr);(out/'runtime.log').write_text(report['output'])
    else:report['diagnostic']=(out/'compile.log').read_text()[-2500:]
    report['inputsHeld']=all(hashlib.sha256(Path(p).read_bytes()).hexdigest()==sha for p,sha in held.items())
    report['status']='PASS'if built.returncode==0 and report.get('exit')==0 and report['inputsHeld']else'FAIL';(out/'report.json').write_text(json.dumps(report,indent=2)+'\n');print(json.dumps({k:v for k,v in report.items()if k!='inputs'}));raise SystemExit(built.returncode or report.get('exit',2))
if __name__=='__main__':main()
