#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Literal renderer weather selection and controller binding; authored boundaries."""
import hashlib,json,subprocess,sys,time
from pathlib import Path
ROOT=Path(__file__).resolve().parents[2]
if str(ROOT) not in sys.path:sys.path.insert(0,str(ROOT))
from tests.resources.smoke_native_actor_selection import extract

def main():
    out=ROOT/'local-only/research/legacy-weather-599'/str(time.time_ns());out.mkdir(parents=True)
    renderer=ROOT/'ios/App/NativeWorldRenderer.swift';controller=ROOT/'ios/App/NativeGameViewController.swift'
    paths=[renderer,controller,Path(__file__),Path(__file__).with_suffix('.swift')]
    sha=lambda p:hashlib.sha256(p.read_bytes()).hexdigest()
    before={str(p):sha(p) for p in paths}
    source=renderer.read_text();start=source.index('        let weather: NativeRegionalWeather.State\n')
    end=source.index('        let sampledWeatherFrom',start)
    fixture=paths[-1].read_text().replace('// ACTUAL_SETTER',extract(source,'    func setLegacyWeather('))
    fixture=fixture.replace('// ACTUAL_SELECTION',source[start:end])
    fixture=fixture.replace('// ACTUAL_CONTROLLER_BINDING',extract(controller.read_text(),'        network.onEnvironment ='))
    (out/'main.swift').write_text(fixture)
    with (out/'compile.log').open('x') as log:
        build=subprocess.run(['xcrun','swiftc','-Onone','-whole-module-optimization','-j','1','-num-threads','1',
            '-module-cache-path',str(ROOT/'local-only/swift-modules'),str(out/'main.swift'),'-o',str(out/'verify')],stdout=log,stderr=subprocess.STDOUT,timeout=120)
    if build.returncode:print((out/'compile.log').read_text()[-4000:]);build.check_returncode()
    ran=subprocess.run([str(out/'verify')],capture_output=True,text=True,timeout=20)
    (out/'runtime.log').write_text(ran.stdout+ran.stderr)
    assert before=={str(p):sha(p) for p in paths},'Owner sources changed during verification'
    report={'exit':ran.returncode,'sourcesHeld':True,'hashes':before,'output':ran.stdout+ran.stderr,
        'scope':'Literal weather setter/selection and UIKit controller binding; authored regional/offline/network boundaries. No App, original data or retail comparison.'}
    (out/'report.json').write_text(json.dumps(report,indent=2)+'\n');print({k:v for k,v in report.items() if k!='hashes'});raise SystemExit(ran.returncode)

if __name__=='__main__':main()
