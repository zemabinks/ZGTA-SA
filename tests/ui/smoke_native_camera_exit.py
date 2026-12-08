#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Actual camera exit-mode integration; authored geometry, no game assets."""
from pathlib import Path
import hashlib,json,subprocess,tempfile
ROOT=Path(__file__).resolve().parents[2]
def block(s,marker):
 start=s.index(marker);end=s.index('{',start)+1;depth=1
 while depth:depth+=(s[end]=='{')-(s[end]=='}');end+=1
 return s[start:end]
def main():
 renderer=(ROOT/'ios/App/NativeWorldRenderer.swift').read_text()
 # Forced world replacement must retain its immediate reset. Normal completed
 # offline/independent and legacy exits opt into the actual camera handoff.
 normal=block(renderer,'    func exitVehicle(')
 assert 'transition:!forced && exactFeet != nil,bike:exitCameraBike' in normal
 release=block(renderer,'    private func releaseServerSeat(')
 assert release.index('let previousView=gameCameraFrame')<release.index('discardOwnedVehicle()')
 assert release.index('teleport(x:feet.x')<release.index('resumeFoot(from:previousView')
 assert 'transition:standing != nil' in block(renderer,'    func releaseServerVehicle(')
 out=ROOT/'local-only/research/camera-exit-608';out.mkdir(parents=True,exist_ok=True)
 paths=[ROOT/'ios/App'/(n+'.swift') for n in ('ServerAddress','NativeGameInput','NativeGameCamera')]
 paths+=[Path(__file__).with_suffix('.swift'),ROOT/'ios/App/NativeWorldRenderer.swift']
 hashes={str(p.relative_to(ROOT)):hashlib.sha256(p.read_bytes()).hexdigest() for p in paths}
 with tempfile.TemporaryDirectory(prefix='gate-',dir=out)as folder:
  work=Path(folder);source=work/'main.swift';source.write_bytes(paths[3].read_bytes());exe=work/'verify'
  subprocess.run(['xcrun','swiftc','-j','1','-whole-module-optimization','-num-threads','1','-Onone','-module-cache-path',str(out/'modules'),*map(str,paths[:3]),str(source),'-o',str(exe)],check=True)
  r=subprocess.run([str(exe)],capture_output=True,text=True)
  same=all(hashlib.sha256((ROOT/p).read_bytes()).hexdigest()==h for p,h in hashes.items())
  report=dict(status='PASS' if r.returncode==0 and same else 'FAIL',sourceHashes=hashes,sourceHeld=same,output=r.stdout+r.stderr)
  (out/'report.json').write_text(json.dumps(report,indent=2)+'\n');print(r.stdout+r.stderr);r.check_returncode();assert same
if __name__=='__main__':main()
