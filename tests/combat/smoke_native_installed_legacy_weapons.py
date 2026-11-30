#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Actual ISO metadata-to-legacy-arsenal binding; explicit asset/renderer boundary."""
from pathlib import Path
import argparse,hashlib,json,subprocess,tempfile,sys
ROOT=Path(__file__).resolve().parents[2]
if str(ROOT)not in sys.path:sys.path.insert(0,str(ROOT))
from tests.audio.smoke_native_traffic_audio import declaration

def main():
 p=argparse.ArgumentParser(description=__doc__);p.add_argument('--owned-table',type=Path);args=p.parse_args()
 out=ROOT/'local-only/research/installed-legacy-weapons';out.mkdir(parents=True,exist_ok=True)
 names=['ServerAddress','NativeConnectionRecovery','NativeInventoryPrediction','NativeOriginalWorldArsenal','NativeWeaponState']
 paths=[ROOT/'ios/App'/(n+'.swift')for n in names]+[ROOT/'ios/App/NativeISOWeaponModels.swift',ROOT/'ios/App/NativeGameViewController.swift',Path(__file__),Path(__file__).with_suffix('.swift')]
 frozen={str(f):hashlib.sha256(f.read_bytes()).hexdigest()for f in paths}
 model=paths[-4].read_text();vc=paths[-3].read_text()
 a=model.index('    private static let names =');b=model.index('    private static func dictionary(',a)
 constants=model[a:b]+model[model.index('    private static let weaponByModel ='):model.index('\n\n    static func firearmID')]
 decoder='enum NativeMeleeDefinitions {enum OriginalWeapons {static let modelNames:[Int:String]=[:]}}\nenum NativeISOExtraction {enum Failure:Error {case invalid(String)}}\nenum NativeISOWeaponModels {\n'+constants+'\nprivate static let tableLimit=64<<10\n'+declaration(model,'    struct Firearm {')+'\n'+declaration(model,'    static func decodeFirearms(')+'\n}\n'
 a=vc.index('                        let originalFirearms = section.installedFirearms.compactMap');b=vc.index('                        self.waitingForInstalledPlay =',a)
 fixture=paths[-1].read_text().replace('// ACTUAL_INSTALLED_LEGACY_BINDING',vc[a:b])
 with tempfile.TemporaryDirectory(dir=out)as temp:
  work=Path(temp);(work/'Gate.swift').write_text(decoder+fixture)
  cmd=['xcrun','swiftc','-parse-as-library','-j','1','-num-threads','1','-module-cache-path',str(out/'modules'),*map(str,paths[:len(names)]),str(work/'Gate.swift'),'-o',str(work/'gate')]
  built=subprocess.run(cmd,capture_output=True,text=True,timeout=180);(out/'compile.log').write_text(built.stdout+built.stderr);assert built.returncode==0,built.stderr[-4000:]
  result=subprocess.run([str(work/'gate'),*([str(args.owned_table.resolve())]if args.owned_table else[])],capture_output=True,text=True,timeout=30);(out/'runtime.log').write_text(result.stdout+result.stderr);assert result.returncode==0,result.stdout+result.stderr
 assert all(hashlib.sha256(Path(f).read_bytes()).hexdigest()==v for f,v in frozen.items())
 report=dict(passed=True,sourceHashes=frozen,ownedDataUsed=bool(args.owned_table),output=result.stdout,scope='Actual original-table decoder, literal GameVC installed binding and real WeaponState/Arsenal/FIFO. Authored metadata by default, optional owned table. Asset-admission/renderer boundaries are explicit; no models, Metal, socket, app or retail claim.')
 (out/'proof.json').write_text(json.dumps(report,indent=2)+'\n');print(result.stdout,end='')
if __name__=='__main__':main()
