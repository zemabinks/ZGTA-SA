#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Actual camera, bindings and extracted VC/renderer scope-zoom owners.

Platform buttons and gameplay admission are explicit authored carriers. This
does not qualify real UIKit, a physical controller, or original retail timing.
"""
import hashlib
import json
from pathlib import Path
import subprocess
import time

ROOT=Path(__file__).resolve().parents[2]

def block(text,marker):
    start=text.index(marker);end=text.index('{',start)+1;depth=1
    while depth:
        depth+=(text[end]=='{')-(text[end]=='}');end+=1
    return text[start:end].replace('private ','').replace('@objc ','')

def main():
    names=['ios/App/'+n+'.swift' for n in ['ServerAddress','NativeGameCamera','NativeGameBindings']]
    names+=['ios/App/NativeGameViewController.swift','ios/App/NativeWorldRenderer.swift',
            'tests/ui/smoke_native_sight_zoom.swift','tests/ui/smoke_native_sight_zoom.py']
    data={n:(ROOT/n).read_bytes() for n in names}
    vc=data[names[3]].decode();renderer=data[names[4]].decode()
    owners='\n'.join(block(vc,m) for m in ['private var canUseSightZoom:',
        '@objc private func pressSightZoomIn(', '@objc private func pressSightZoomOut(',
        '@objc private func releaseSightZoom(', 'private func cancelSightZoomTouch(',
        'private func updateSightZoomControls(', 'private func advanceSightZoom('])
    render='\n'.join(block(renderer,m) for m in ['var canZoomCameraSight:',
        'var supportsCameraSightZoom:', 'func zoomCameraSight(', 'func advanceCameraSightZoom('])
    first=vc.index('            var padContext=context')
    last=vc.index('            let actions=NativeGameBindings.padActions',first)
    pad=vc[first:last]
    assert len(pad)<1800
    assert 'cancelSightZoomTouch()' in block(vc,'private func resetControls()')
    assert 'cancelSightZoomTouch()' in block(vc,'override func viewSafeAreaInsetsDidChange()')
    assert 'advanceSightZoom(keyboard:keyboard,pad:padFrame,active:acceptsInput,delta:delta)' in block(vc,'func tick(')
    assert 'sightZoom:canUseSightZoom' in block(vc,'private var bindingContext:')
    for button in ['zoomInButton','zoomOutButton']:
        assert button in vc[vc.index('for (button,selector,name,symbol)'):vc.index('gasButton.setTitle')]
    template=data[names[5]].decode().replace('// ACTUAL_VC',owners).replace('// ACTUAL_RENDERER',render).replace('// ACTUAL_PAD_CONTEXT',pad)
    out=ROOT/'local-only/research/sight-zoom'/str(time.time_ns());out.mkdir(parents=True)
    carrier=out/'verify.swift';carrier.write_text(template)
    command=['xcrun','swiftc','-j','1','-whole-module-optimization','-num-threads','1','-Onone',
        '-module-cache-path',str(ROOT/'local-only/swift-modules'),*[str(ROOT/n) for n in names[:3]],str(carrier),'-o',str(out/'verify')]
    with (out/'compile.log').open('x') as log:
        result=subprocess.run(command,stdout=log,stderr=subprocess.STDOUT,timeout=180)
    if result.returncode:print((out/'compile.log').read_text()[-6000:]);result.check_returncode()
    run=subprocess.run([str(out/'verify')],capture_output=True,text=True,timeout=30)
    (out/'runtime.log').write_text(run.stdout+run.stderr)
    same=all((ROOT/n).read_bytes()==b for n,b in data.items())
    report={'status':'PASS' if run.returncode==0 and same else 'FAIL','sourceHeld':same,
        'sourceHashes':{n:hashlib.sha256(b).hexdigest() for n,b in data.items()},
        'output':run.stdout+run.stderr,'scope':__doc__}
    (out/'report.json').write_text(json.dumps(report,indent=2)+'\n')
    (out.parent/'latest.json').write_text(json.dumps({'path':str(out),**report},indent=2)+'\n')
    print(run.stdout+run.stderr);run.check_returncode();assert same

if __name__=='__main__':main()
