#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Actual light owner policies using independently authored input boundaries."""
import argparse,hashlib,json,os,subprocess,sys,time
from pathlib import Path
ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT))
from tests.resources.smoke_native_actor_selection import extract

def main():
    parser=argparse.ArgumentParser(description=__doc__);parser.add_argument('--negative-policy',type=Path);args=parser.parse_args()
    os.setpriority(os.PRIO_PROCESS,0,15)
    out=ROOT/'local-only/research/point-lights'/str(time.time_ns());out.mkdir(parents=True)
    paths=[ROOT/'ios/App/NativeRenderWareDFF.swift',args.negative_policy or ROOT/'ios/App/NativeOriginalPointLights.swift',
        ROOT/'ios/App/NativeWorldEnvironment.swift',ROOT/'ios/App/ServerAddress.swift',Path(__file__).with_suffix('.swift'),Path(__file__),ROOT/'ios/App/NativeInstalledWorldGeometry.swift']
    held={str(p.resolve()):hashlib.sha256(p.read_bytes()).hexdigest()for p in paths}
    geometry=paths[-1].read_text()
    binding='\n'.join(extract(geometry,marker).replace('private struct','struct',1) for marker in ['    private struct PointEmitter {','    func pointLights(context:','    private func distantPlacements('])
    (out/'Carrier.swift').write_text(paths[4].read_text().replace('    // ACTUAL_WORLD_LIGHT_REGISTRY',binding))
    with(out/'compile.log').open('x')as log:
        built=subprocess.run(['xcrun','swiftc','-Onone','-whole-module-optimization','-j','1','-num-threads','1','-module-cache-path',str(ROOT/'local-only/swift-modules'),*map(str,paths[:4]),str(out/'Carrier.swift'),'-o',str(out/'verify')],stdout=log,stderr=subprocess.STDOUT,timeout=180)
    if built.returncode:print((out/'compile.log').read_text()[-4000:]);raise SystemExit(built.returncode)
    result=subprocess.run([str(out/'verify')],capture_output=True,text=True,timeout=30)
    report={'exit':result.returncode,'output':result.stdout+result.stderr,'inputsHeld':all(hashlib.sha256(Path(p).read_bytes()).hexdigest()==sha for p,sha in held.items()),'inputs':held,'scope':'Actual CPU policies and literal resident-world registry with authored boundaries. GPU, SDK and original rendered lighting acceptance remain separate.'}
    (out/'report.json').write_text(json.dumps(report,indent=2)+'\n');print({k:v for k,v in report.items()if k!='inputs'});assert report['inputsHeld'];raise SystemExit(result.returncode)
if __name__=='__main__':main()
