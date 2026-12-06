#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Actual parked forces, damage and Rapier contacts; no proprietary fixtures."""
from pathlib import Path
import argparse, hashlib, json, os, platform, subprocess, sys, tempfile

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT))
from tests.vehicles.smoke_native_parked_phase import NAMES

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--library',type=Path,default=ROOT/'local-only/native-physics'/('macos-'+platform.machine()))
    args = parser.parse_args()
    os.nice(12)
    out = ROOT/'local-only/research/parked-impact-controls'
    out.mkdir(parents=True,exist_ok=True)
    archive = args.library/'libzgtasa_native_physics.a'
    assert archive.is_file(), 'Use the existing verified host physics archive'
    paths = ['ios/App/'+name+'.swift' for name in NAMES]
    paths += ['ios/App/NativeOriginalPathQuery.swift','native-installer/swift/NativeOriginalZoneInitialization.swift',
              'tests/vehicles/smoke_native_parked_impacts.swift','tests/vehicles/smoke_native_parked_impacts.py']
    frozen = {name:(ROOT/name).read_bytes() for name in paths}
    with tempfile.TemporaryDirectory(dir=out,prefix='gate-') as name:
        work = Path(name)
        sources = []
        for path,data in frozen.items():
            if path.endswith('.swift'):
                p = work/Path(path).name;p.write_bytes(data);sources.append(str(p))
        command = ['xcrun','swiftc','-parse-as-library','-whole-module-optimization','-Onone','-j','1','-num-threads','1','-module-cache-path',str(out/'modules'),
            '-I',str(ROOT/'native-physics/include'),*sources,str(archive),'-framework','CoreFoundation','-framework','Security','-o',str(work/'verify')]
        result = subprocess.run(command,capture_output=True,text=True)
        (out/'compile.log').write_text(result.stdout+result.stderr)
        if result.returncode: print(result.stderr);result.check_returncode()
        result = subprocess.run([str(work/'verify')],capture_output=True,text=True)
        held = all((ROOT/name).read_bytes() == data for name,data in frozen.items())
        report = dict(status='PASS' if held and result.returncode == 0 else 'FAIL',sourceUnchanged=held,
            sourceHashes={name:hashlib.sha256(data).hexdigest() for name,data in frozen.items()},output=result.stdout+result.stderr,
            archiveSHA256=hashlib.sha256(archive.read_bytes()).hexdigest(),
            limits=['Actual native forces, damage and Rapier with authored handling, free-flight carriers and solid wall controls; local physics ownership, incoming momentum and revoked-owner handoffs.',
                    'Does not verify wheel/water damage calibration, original asset compatibility, app rendering or retail timings.'])
        (out/'report.json').write_text(json.dumps(report,indent=2)+'\n')
        print(report['output'],end='');result.check_returncode();assert held

if __name__ == '__main__': main()
