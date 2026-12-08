#!/usr/bin/env python3
"""Deterministic native target/LOS/emission regression without UIKit or Metal."""

import sys as _zgta_sys
from pathlib import Path as _zgta_Path
_ZGTA_ROOT = _zgta_Path(__file__).resolve().parents[2]
if str(_ZGTA_ROOT) not in _zgta_sys.path: _zgta_sys.path.insert(0, str(_ZGTA_ROOT))

from pathlib import Path
import subprocess,tempfile
from tests.movement.smoke_native_climb_runtime import function
ROOT=Path(__file__).resolve().parents[2]

def main():
 vc=(ROOT/'ios/App/NativeGameViewController.swift').read_text()
 timing_state=next(line for line in vc.splitlines() if line.strip().startswith('private var isolatedShotCosts:'))
 methods=function(vc,'private struct ShotCost {')+'\n'+timing_state+'\n'
 methods+='\n'.join(function(vc,marker) for marker in ['private func measuringShot<','private struct CapturedWeaponShot {','private func currentShotRay(','private func emitWeaponShot('])
 renderer=(ROOT/'ios/App/NativeWorldRenderer.swift').read_text()
 admission=(function(renderer,'var nonPassiveRemotePlayers:')+'\n'+function(renderer,'var livingRemotePlayers:')).replace('[RemotePlayer]','[FixturePlayer]')
 source=(ROOT/'tests/combat/smoke_native_shot_targeting.swift').read_text().replace('// ACTUAL_EMISSION_METHODS',methods).replace('// ACTUAL_PASSIVE_ADMISSION',admission)
 out=ROOT/'local-only/research/shot-targeting';out.mkdir(parents=True,exist_ok=True)
 with tempfile.TemporaryDirectory(prefix='zgtasa-shot-targets-',dir=out) as temporary:
  work=Path(temporary);(work/'verify.swift').write_text(source)
  subprocess.run(['swiftc','-parse-as-library','-j','1','-num-threads','1','-whole-module-optimization','-Onone','-module-cache-path',str(out/'modules'),
    *[str(ROOT/'ios/App'/(n+'.swift'))for n in ['NativeShotTargeting','NativeWeaponMuzzle','NativeStreamShotClaims','WorldCollision','NativeInventoryPrediction','NativeAmbientPedestrianProtocol','NativeAmbientTrafficProtocol','NativeOrdinaryShot','NativeLocalShots']],str(work/'verify.swift'),'-o',str(work/'verify')],check=True)
  subprocess.run([str(work/'verify'),str(ROOT)],check=True)
if __name__=='__main__':main()
