#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Literal player gait/cache policy; authored styles, no game assets."""
from pathlib import Path
import hashlib,json,subprocess,tempfile,sys
ROOT=Path(__file__).resolve().parents[2]
if str(ROOT)not in sys.path:sys.path.insert(0,str(ROOT))
from tests.resources.smoke_native_actor_selection import extract

def main():
 out=ROOT/'local-only/research/player-gait-617';out.mkdir(parents=True,exist_ok=True)
 names=['ios/App/NativeFootAnimation.swift','ios/App/NativeWorldRenderer.swift','tests/ui/smoke_native_player_gait.py','tests/ui/smoke_native_player_gait.swift']
 saved={n:(ROOT/n).read_bytes()for n in names};renderer=saved[names[1]].decode()
 assert 'playerFootStyle(for: model, library: library)' in extract(renderer,'    private func prepareFootAnimation(')
 assert 'let style=playerFootStyle(for:name,library:library)' in renderer
 assert 'let style=self.footStyle(for:name,library:library)' in renderer
 assert 'let style = footStyle(for: name, library: library)' in renderer
 source=saved[names[3]].decode().replace('// ACTUAL_STYLE',extract(saved[names[0]].decode(),'struct NativeFootAnimationStyle {'))
 for token,marker in [('PLAYER_STYLE','    private func playerFootStyle('),('POLICY','    private func setLegacyPlayerPedAnimations(')]:source=source.replace('// ACTUAL_'+token,extract(renderer,marker).replace('private ',''))
 with tempfile.TemporaryDirectory(prefix='gate-',dir=out)as folder:
  work=Path(folder);(work/'main.swift').write_text(source)
  build=subprocess.run(['xcrun','swiftc','-j','1','-whole-module-optimization','-num-threads','1','-Onone','-module-cache-path',str(ROOT/'local-only/swift-modules'),str(work/'main.swift'),'-o',str(work/'verify')],capture_output=True,text=True,timeout=120)
  (out/'compile.log').write_text(build.stdout+build.stderr)
  if build.returncode:print(build.stdout+build.stderr);build.check_returncode()
  result=subprocess.run([str(work/'verify')],capture_output=True,text=True,timeout=30)
  same=all((ROOT/n).read_bytes()==v for n,v in saved.items())
  (out/'report.json').write_text(json.dumps(dict(status='PASS'if result.returncode==0 and same else'FAIL',sourcesHeld=same,hashes={n:hashlib.sha256(v).hexdigest()for n,v in saved.items()},output=result.stdout+result.stderr,scope='Actual style/policy/cache bodies; explicit base-style and cache-identity carriers. No GPU, server, original assets or physical gameplay claim.'),indent=2)+'\n')
  print(result.stdout+result.stderr);result.check_returncode();assert same
if __name__=='__main__':main()
