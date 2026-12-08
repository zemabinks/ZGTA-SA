#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Exercise the actual isolated-camera lifecycle without game resources."""
from pathlib import Path
import subprocess, tempfile
ROOT=Path(__file__).resolve().parents[2]
def method(source, marker):
    start=source.index(marker); end=source.index('{',start)+1; depth=1
    while depth:
        depth+=(source[end]=='{')-(source[end]=='}'); end+=1
    return source[start:end]
def main():
    source=(ROOT/'ios/App/NativeGameViewController.swift').read_text()
    update=method(source,'    private func updateOriginalCameraTrace(').replace('private func','func')
    finish=method(source,'    private func finishOriginalCameraTrace(').replace('private func','func')
    stop=method(source,'    private func stopGame(')
    assert stop.index('finishOriginalCameraTrace()')<stop.index('renderer?.endInstalledGameplay()')
    assert '--record-original-camera' in source and '--isolated-original-disc-test' in source
    harness=r'''import Foundation
final class NativeWorldRenderer {
    var starts=0,stops=0,canStart=true
    func beginPassiveCameraTrace(maximumRecords:Int,maximumBytes:Int)->Bool {
        precondition(maximumRecords==7200 && maximumBytes==8*1024*1024)
        starts+=1;return canStart
    }
    func endPassiveCameraTrace(completion:(Int?)->Void){stops+=1;completion(1)}
}
final class Capture {
    var recordIsolatedGameplay=false,recordOriginalCamera=false,sessionPlayable=false
    var originalCameraTraceBegan:TimeInterval?,didRecordOriginalCamera=false
    let renderer:NativeWorldRenderer?=NativeWorldRenderer()
''' + update + "\n" + finish + r'''
}
var checks=0
func check(_ value:Bool){precondition(value);checks+=1}
for isolated in [false,true] {
    for enabled in [false,true] where !isolated || !enabled {
        let c=Capture();c.recordIsolatedGameplay=isolated;c.recordOriginalCamera=enabled;c.sessionPlayable=true
        c.updateOriginalCameraTrace(renderer:c.renderer!,now:10);c.finishOriginalCameraTrace()
        check(c.renderer!.starts==0 && c.renderer!.stops==0)
    }
}
let c=Capture();c.recordIsolatedGameplay=true;c.recordOriginalCamera=true
c.updateOriginalCameraTrace(renderer:c.renderer!,now:10);check(c.renderer!.starts==0)
c.sessionPlayable=true;c.updateOriginalCameraTrace(renderer:c.renderer!,now:20)
check(c.renderer!.starts==1 && c.originalCameraTraceBegan==20)
c.updateOriginalCameraTrace(renderer:c.renderer!,now:64.99);check(c.renderer!.stops==0)
c.updateOriginalCameraTrace(renderer:c.renderer!,now:65);check(c.renderer!.stops==1 && c.originalCameraTraceBegan==nil)
c.updateOriginalCameraTrace(renderer:c.renderer!,now:100);c.finishOriginalCameraTrace()
check(c.renderer!.starts==1 && c.renderer!.stops==1)
let early=Capture();early.recordIsolatedGameplay=true;early.recordOriginalCamera=true;early.sessionPlayable=true
early.updateOriginalCameraTrace(renderer:early.renderer!,now:1);early.finishOriginalCameraTrace();early.finishOriginalCameraTrace()
check(early.renderer!.stops==1)
let failed=Capture();failed.recordIsolatedGameplay=true;failed.recordOriginalCamera=true;failed.sessionPlayable=true;failed.renderer!.canStart=false
failed.updateOriginalCameraTrace(renderer:failed.renderer!,now:1);failed.updateOriginalCameraTrace(renderer:failed.renderer!,now:2);failed.finishOriginalCameraTrace()
check(failed.renderer!.starts==1 && failed.renderer!.stops==0)
print("PASS \(checks) actual isolated camera lifecycle checks")
'''
    out=ROOT/'local-only/research/camera-capture-626';out.mkdir(parents=True,exist_ok=True)
    with tempfile.TemporaryDirectory(prefix='focused-',dir=out)as folder:
        folder=Path(folder); main=folder/'main.swift';main.write_text(harness);exe=folder/'verify'
        subprocess.run(['xcrun','swiftc','-j','1','-whole-module-optimization','-num-threads','1','-Onone','-module-cache-path',str(out/'modules'),str(main),'-o',str(exe)],check=True)
        subprocess.run([str(exe)],check=True)
if __name__=='__main__':main()
