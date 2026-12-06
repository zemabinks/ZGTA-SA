#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Actual adapter damage/RPC tests, optionally against an owned fixture server.

Start smoke_samp_combat_damage.pwn on an owned SA-MP/open.mp server. Live mode
requires its log; a successful client send alone never passes server acceptance.
No server binaries, original resources or account data are distributed here.
"""
import argparse
import hashlib
import json
import platform
import subprocess
import sys
import time
from pathlib import Path
ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT))
from tests.network.smoke_samp_controls import NAMES

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--address')
    parser.add_argument('--profile',choices=['037','dl'],default='037')
    parser.add_argument('--server-log',type=Path)
    args=parser.parse_args()
    if bool(args.address)!=bool(args.server_log):parser.error('Live mode needs both --address and --server-log')
    library=ROOT/'local-only/native-samp'/('macos-'+platform.machine())/'libzgtasa_samp.a'
    if not library.is_file():parser.error('Prepare the existing host SA-MP bridge first')
    compile_names=[*NAMES,'NativeLocalShotMesh','NativeOwnedVehicleShotScene']
    paths=[ROOT/'ios/App'/(name+'.swift') for name in compile_names]
    actor=ROOT/'ios/App/NativeActorAnimation.swift'
    paths += [Path(__file__),Path(__file__).with_suffix('.swift'),Path(__file__).with_suffix('.pwn'),library,actor]
    frozen={str(p):hashlib.sha256(p.read_bytes()).hexdigest() for p in paths}
    out=ROOT/'local-only/research/samp-combat-damage'/str(time.time_ns())
    out.mkdir(parents=True)
    cache=out.parent/'compiled';cache.mkdir(exist_ok=True)
    stamp=hashlib.sha256(json.dumps(frozen,sort_keys=True).encode()).hexdigest()
    executable=cache/stamp
    if not executable.exists():
        main_source=out/'main.swift';main_source.write_bytes(Path(__file__).with_suffix('.swift').read_bytes())
        # The complete network owner needs the actual motion-name translator,
        # but not unrelated actor presentation declarations from the same file.
        text=actor.read_text()
        motion=out/'PedestrianMotion.swift'
        motion.write_text('import Foundation\nimport simd\n'+text[text.index('struct NativePedestrianMotion {'):text.index('struct NativeWeaponAnimation {')])
        command=['xcrun','swiftc','-Onone','-j','1','-num-threads','1',
                 '-module-cache-path',str(ROOT/'local-only/swift-modules'),
                 '-I',str(ROOT/'native-samp/include'),*[str(ROOT/'ios/App'/(name+'.swift')) for name in compile_names],
                 str(motion),str(main_source),str(library),'-lresolv','-framework','CoreFoundation','-framework','Security','-o',str(out/'gate')]
        built=subprocess.run(command,capture_output=True,text=True,timeout=300)
        (out/'compile.log').write_text(built.stdout+built.stderr)
        if built.returncode:print(built.stderr[-5000:]);built.check_returncode()
        (out/'gate').replace(executable)
    offset=args.server_log.stat().st_size if args.server_log else 0
    output=out/'native.json'
    options=[args.address,args.profile,str(output)] if args.address else ['--unit']
    run=subprocess.run([str(executable),*options],capture_output=True,text=True,timeout=35)
    (out/'native.log').write_text(run.stdout+run.stderr)
    report=dict(status='FAIL',sourceHashes=frozen,sourceUnchanged=False,output=str(out),liveServer=False)
    try:
        if run.returncode:print(run.stdout+run.stderr);run.check_returncode()
        if args.server_log:
            with args.server_log.open('rb') as stream:
                stream.seek(offset);logs=stream.read(128*1024).decode('latin-1')
            (out/'server.log').write_text(logs)
            native=json.loads(output.read_text())
            rows=[json.loads(line.split('ZGTA_DAMAGE ',1)[1]) for line in logs.splitlines() if 'ZGTA_DAMAGE {' in line]
            rows=[r for r in rows if r['name']==native['name']]
            assert len(rows)==len(native['expected']),(rows,native['expected'])
            for expected in native['expected']:
                matches=[r for r in rows if r['phase']==expected['phase']]
                assert len(matches)==1 and all(matches[0][k]==expected[k] for k in ['target','weapon','selected','body']),matches
                assert abs(matches[0]['amount']-expected['amount'])<0.00002,matches
            taken=[json.loads(line.split('ZGTA_TAKE ',1)[1]) for line in logs.splitlines() if 'ZGTA_TAKE {' in line]
            own_taken=[r for r in taken if r['name']==native['name']]
            seated=[r for r in own_taken if r['phase']=='seated']
            assert len(seated)==native['seated']['count']==1,seated
            assert all(seated[0][key]==native['seated'][key] for key in ['source','weapon','body','amount']),seated
            taken=[r for r in own_taken if r['phase']=='incoming']
            incoming=native['incoming']
            assert len(taken)==incoming['count']==14,taken
            assert all(all(row[k]==incoming[k] for k in ['source','weapon','body']) and abs(row['amount']-incoming['amount'])<0.00002 for row in taken),taken
            deaths=[json.loads(line.split('ZGTA_COMBAT_DEATH ',1)[1]) for line in logs.splitlines() if 'ZGTA_COMBAT_DEATH {' in line]
            deaths=[r for r in deaths if r['name']==native['name']]
            assert len(deaths)==1 and deaths[0]['killer']==incoming['source'] and deaths[0]['reason']==incoming['weapon'],deaths
            assert incoming['health']==incoming['armour']==0,incoming
            hull=[json.loads(line.split('ZGTA_HULL ',1)[1]) for line in logs.splitlines() if 'ZGTA_HULL {' in line]
            hull=[r for r in hull if r['name']==native['name']]
            expected_hull=[1000,975,950] if args.profile=='dl' else [1000,975]
            assert [r['health'] for r in hull]==expected_hull,hull
            assert all(r['vehicle']==native['vehicle']['id'] for r in hull),hull
            assert hull[-1]['health']==native['vehicle']['health'],(hull,native['vehicle'])
            assert native['passengerRoot']['expected']==native['passengerRoot']['observed'],native['passengerRoot']
            report.update(liveServer=True,profile=args.profile,serverCallbacks=rows,takenCallbacks=taken,seatedCallbacks=seated,death=deaths[0],hullCallbacks=hull)
        report['sourceUnchanged']=all(hashlib.sha256(Path(p).read_bytes()).hexdigest()==sha for p,sha in frozen.items())
        assert report['sourceUnchanged']
        report['status']='PASS'
    finally:
        report['sourceUnchanged']=all(hashlib.sha256(Path(p).read_bytes()).hexdigest()==sha for p,sha in frozen.items())
        (out/'report.json').write_text(json.dumps(report,indent=2)+'\n')
        print(json.dumps({k:v for k,v in report.items() if k!='sourceHashes'},indent=2))

if __name__=='__main__':main()
