#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Run actual touch rudder handlers and the canonical bindings, without assets."""
from pathlib import Path
import hashlib,json,subprocess,tempfile
ROOT=Path(__file__).resolve().parents[2]
def block(source,marker):
 start=source.index(marker);end=source.index('{',start)+1;depth=1
 while depth:
  depth+=(source[end]=='{')-(source[end]=='}');end+=1
 return source[start:end].replace('private ','').replace('@objc ','')
def main():
 paths=[ROOT/'ios/App/NativeGameViewController.swift',ROOT/'ios/App/NativeGameBindings.swift',ROOT/'ios/App/NativeGameInput.swift',Path(__file__).with_suffix('.swift')]
 hashes={str(p.relative_to(ROOT)):hashlib.sha256(p.read_bytes()).hexdigest()for p in paths}
 source=paths[0].read_text()
 handlers='\n'.join(block(source,m)for m in ('    @objc private func pressRudderLeft(', '    @objc private func pressRudderRight(', '    @objc private func releaseRudderLeft(', '    @objc private func releaseRudderRight(', '    private func cancelTouchRudder('))
 for marker in ('    private func resetControls(', '    override func viewSafeAreaInsetsDidChange(', '    private func updateAuxiliaryControls('):assert 'cancelTouchRudder()'in block(source,marker)
 assert 'if rudderLeftPressed || rudderRightPressed {cancelTouchRudder()}'in source
 assert 'sideways=keyboard.sideways != 0 ? keyboard.sideways:NativeGameBindings.touchAircraftRudder('in source
 # Parent visibility owns these children too; inspect the actual control setup.
 begin=source.index('        for (button,press,release,name,symbol,id) in [')
 setup=source[begin:source.index('        handbrakeButton.translates',begin)]
 assert 'gameplay.rudderLeft'in setup and 'gameplay.rudderRight'in setup
 assert 'gameplayTouchControls.addSubview(button)'in setup and '.touchUpInside,.touchUpOutside,.touchCancel'in setup
 out=ROOT/'local-only/research/touch-aircraft-610';out.mkdir(parents=True,exist_ok=True)
 with tempfile.TemporaryDirectory(prefix='gate-',dir=out)as folder:
  work=Path(folder);probe=work/'main.swift';probe.write_text(paths[3].read_text().replace('// ACTUAL_HANDLERS',handlers))
  c=subprocess.run(['xcrun','swiftc','-parse-as-library','-j','1','-whole-module-optimization','-module-cache-path',str(ROOT/'local-only/swift-modules'),str(paths[1]),str(paths[2]),str(probe),'-o',str(work/'verify')],capture_output=True,text=True,timeout=180)
  (out/'compile.log').write_text(c.stdout+c.stderr)
  if c.returncode:print(c.stdout+c.stderr);c.check_returncode()
  r=subprocess.run([str(work/'verify')],capture_output=True,text=True,timeout=30)
  held=all(hashlib.sha256((ROOT/n).read_bytes()).hexdigest()==v for n,v in hashes.items())
  (out/'report.json').write_text(json.dumps({'status':'PASS'if r.returncode==0 and held else'FAIL','sourceHashes':hashes,'sourceHeld':held,'output':r.stdout+r.stderr},indent=2)+'\n')
  print(r.stdout+r.stderr);r.check_returncode();assert held
if __name__=='__main__':main()
