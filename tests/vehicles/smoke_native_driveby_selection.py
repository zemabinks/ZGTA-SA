#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Actual shared drive-by association selector with authored orientation controls."""
from pathlib import Path
import hashlib,json,os,subprocess,time
ROOT=Path(__file__).resolve().parents[2]

def block(source,marker):
    start=source.index(marker);at=source.index('{',start);depth=1;end=at+1
    while depth:depth+=(source[end]=='{')-(source[end]=='}');end+=1
    return source[start:end]

def main():
    os.setpriority(os.PRIO_PROCESS,0,15)
    rider=ROOT/'ios/App/NativeRiderAnimation.swift';fixture=Path(__file__).with_suffix('.swift')
    frozen={str(p):hashlib.sha256(p.read_bytes()).hexdigest()for p in [rider,fixture]}
    out=ROOT/'local-only/research/driveby-selection'/str(time.time_ns());out.mkdir(parents=True)
    source='import Foundation\n'+block(rider.read_text(),'enum NativeDriveByResources {')+'\n'+fixture.read_text()
    (out/'main.swift').write_text(source)
    result=subprocess.run(['xcrun','swiftc','-Onone','-j','1','-num-threads','1','-module-cache-path',str(out.parent/'modules'),str(out/'main.swift'),'-o',str(out/'verify')],capture_output=True,text=True,timeout=120)
    (out/'compile.log').write_text(result.stdout+result.stderr);result.check_returncode()
    result=subprocess.run([str(out/'verify')],capture_output=True,text=True,timeout=30)
    held=all(hashlib.sha256(Path(p).read_bytes()).hexdigest()==h for p,h in frozen.items())
    (out/'report.json').write_text(json.dumps(dict(status='PASS'if result.returncode==0 and held else'FAIL',sourceHashes=frozen,sourceHeld=held,output=result.stdout+result.stderr,scope='Association selection only; original resource loading, pose blending, input, weapon firing, camera and multiplayer remain separate gates'),indent=2)+'\n')
    print(result.stdout+result.stderr);print(out/'report.json');result.check_returncode();assert held
if __name__=='__main__':main()
