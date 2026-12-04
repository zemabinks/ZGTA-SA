#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Literal native pickup clocks, pause/cold/expiry at 15/30/60/120 Hz; authored context."""
from pathlib import Path
import subprocess,json,hashlib,sys,argparse
repo=Path(__file__).resolve().parents[2];p=repo/'local-only/research/installed-pickup-clock';p.mkdir(parents=True,exist_ok=True)
parser=argparse.ArgumentParser(description=__doc__)
parser.add_argument('--previous-renderer',type=Path)
args=parser.parse_args()
source=args.previous_renderer or repo/'ios/App/NativeWorldRenderer.swift'
def block(s,signature):
 start=s.index(signature);at=s.index('{',start)+1;depth=1
 while depth:
  depth+=(s[at]=='{')-(s[at]=='}');at+=1
 return s[start:at]
s=source.read_text()
signatures=['    func advanceOfflineClock(by seconds: Double)',
 '    func enableInstalledWeaponPickups(resuming saved:',
 '    var installedPickupCooldowns:',
 '    func collectInstalledWeaponPickup(at time:',
 '    func nearbyInstalledWeaponPickups(',
 '    func collectInstalledGoodiePickup(at time:']
methods='\n'.join(block(s,signature)for signature in signatures)
if '    private var installedWeaponPickupTime:' in s:methods=block(s,'    private var installedWeaponPickupTime:')+'\n'+methods
if '    private var installedPickupPosition:' in s:methods=block(s,'    private var installedPickupPosition:')+'\n'+methods
for helper in ['    private var installedPickupCooldownPosition:', '    private func touchesInstalledPickup(']:
 if helper in s:methods=block(s,helper)+'\n'+methods
start=s.index('        let seconds =',s.index('    private func drawInstalledWeaponPickups('));end=s.index('        let c =',start)
code=Path(__file__).with_suffix('.swift').read_text().replace('// ACTUAL_METHODS',methods).replace('// ACTUAL_SPIN',s[start:end])
section=(repo/'ios/App/NativeInstalledWorldSection.swift').read_text()
code=code.replace('// ACTUAL_VISIBILITY',block(section,'    func pickupVisible('))
if not args.previous_renderer:
 code=code.replace('// RETAIL_SPIN_CHECK', 'checkSpin(require)')
if 'ownsWeapon:' in methods:
 adapter='func collectInstalledWeaponPickup(at time:TimeInterval, accept:(Int,Int)->Bool) { collectInstalledWeaponPickup(at:time,ownsWeapon:{_ in false},accept:accept) }'
else:
 adapter='func collectInstalledWeaponPickup(at time:TimeInterval, ownsWeapon:(Int)->Bool, accept:(Int,Int)->Bool) { collectInstalledWeaponPickup(at:time,accept:accept) }'
code=code.replace('// TEST_COLLECTION_ADAPTER',adapter)
mode='previous' if args.previous_renderer else 'current';f=p/(mode+'-main.swift');f.write_text(code)
with(p/(mode+'-build.log')).open('w')as log:subprocess.run(['xcrun','swiftc','-parse-as-library','-j','1','-module-cache-path',str(p/'modules'),str(repo/'native-installer/swift/NativeOriginalZoneInitialization.swift'),str(repo/'ios/App/NativeInstalledWalkResume.swift'),str(f),'-o',str(p/(mode+'-check'))],stdout=log,stderr=subprocess.STDOUT,check=True,timeout=300)
r=subprocess.run([str(p/(mode+'-check'))],capture_output=True,text=True,timeout=30)
assert r.returncode==0,(r.returncode,r.stdout,r.stderr)
d=json.loads(r.stdout)
(p/(mode+'-proof.json')).write_text(json.dumps(dict(result=d,sourceSHA256=hashlib.sha256(s.encode()).hexdigest(),actualExtractedMethods=True,authoredClockAndSceneContext=True),indent=2)+'\n')
assert hashlib.sha256(source.read_bytes()).hexdigest()==hashlib.sha256(s.encode()).hexdigest()
print(r.stdout)
