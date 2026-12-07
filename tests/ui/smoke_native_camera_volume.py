#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Projection, camera-call and literal installed/grid volume-coverage checks.

No assets, device, server or physics archive are needed here. Real Rapier
off-axis contacts are covered separately by smoke_native_camera_policy.py.
"""
from pathlib import Path
import hashlib,json,subprocess,tempfile

ROOT=Path(__file__).resolve().parents[2]

def block(text,marker):
    start=text.index(marker);end=text.index('{',start)+1;depth=1
    while depth:
        depth+=(text[end]=='{')-(text[end]=='}');end+=1
    return text[start:end].replace('private ','')

def main():
    out=ROOT/'local-only/research/camera-volume';out.mkdir(parents=True,exist_ok=True)
    names=['ServerAddress','NativeGameInput','NativeGameCamera','NativeWorldRay']
    files=[ROOT/'ios/App'/(n+'.swift') for n in names]
    installed=ROOT/'ios/App/NativeInstalledSectionCollision.swift'
    renderer=ROOT/'ios/App/NativeWorldRenderer.swift'
    harness=Path(__file__).with_suffix('.swift')
    frozen={p:p.read_bytes() for p in [*files,installed,renderer,harness,Path(__file__)]}
    methods='\n'.join(block(frozen[installed].decode(),m) for m in ['    func containsMappedPosition(',
        '    func residentCoveredDistance(', '    func coveredDistance('])
    source=frozen[harness].decode().replace('// ACTUAL_INSTALLED_COVERAGE',methods)
    text=frozen[renderer].decode()
    source=source.replace('// ACTUAL_RENDERER_LOOK_AT',block(text,'    static func lookAt('))
    assert 'gameCamera.viewportAspect=aspect' in text
    binding=block(text,'        gameCamera.volumeTrace =')
    assert 'originalVehiclePolicy:self.vehicleFollowCameraActive && !self.isPassenger' in binding
    assert 'nativeFootPolicy:!self.vehicleFollowCameraActive,radius:radius' in binding
    with tempfile.TemporaryDirectory(prefix='camera-volume-',dir=out) as folder:
        work=Path(folder);swift=work/'main.swift';swift.write_text(source);exe=work/'verify'
        command=['xcrun','swiftc','-j1','-whole-module-optimization','-num-threads','1',
            '-module-cache-path',str(ROOT/'local-only/swift-modules'),*map(str,files),str(swift),'-o',str(exe)]
        with (out/'compile.log').open('w') as log:
            result=subprocess.run(command,stdout=log,stderr=subprocess.STDOUT,timeout=240)
        if result.returncode:print((out/'compile.log').read_text()[-5000:]);result.check_returncode()
        result=subprocess.run([str(exe)],capture_output=True,text=True,timeout=30)
        (out/'runtime.log').write_text(result.stdout+result.stderr)
        report={'status':'PASS' if result.returncode==0 else 'FAIL','output':result.stdout+result.stderr,
            'sourcesHeld':all(p.read_bytes()==data for p,data in frozen.items()),
            'sourceHashes':{str(p.relative_to(ROOT)):hashlib.sha256(data).hexdigest() for p,data in frozen.items()},
            'limits':'Actual camera and literal installed/grid coverage; authored metadata/index boundaries, no GPU/device or retail timing acceptance'}
        (out/'report.json').write_text(json.dumps(report,indent=2)+'\n')
        print(result.stdout+result.stderr,end='');result.check_returncode();assert report['sourcesHeld']

if __name__=='__main__':main()
