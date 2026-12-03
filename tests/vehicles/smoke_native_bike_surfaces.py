#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Actual motorcycle/bicycle force response to translating/rotating wheel-contact bodies."""
from pathlib import Path
import hashlib
import json
import os
import platform
import subprocess
import time

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / 'local-only/research/bike-surfaces'
NAMES = ['SwiftRapierWorld', 'NativeVehicleDynamics', 'NativeVehicleForces',
         'NativeVehicleBuoyancy', 'NativeFlightDynamics', 'NativeBikeDynamics']


def main():
    os.setpriority(os.PRIO_PROCESS, 0, 15)
    OUT.mkdir(parents=True, exist_ok=True)
    work = OUT / str(time.time_ns())
    work.mkdir()
    library = ROOT / f'local-only/native-physics/macos-{platform.machine()}'
    subprocess.run(['python3', str(ROOT / 'native-physics/source_stamp.py'),
                    'check', str(library)], check=True)
    renderer = ROOT / 'ios/App/NativeGroundVehicle.swift'
    text = renderer.read_text()
    start = text.index('            let cast: (SIMD3<Double>,SIMD3<Double>,Double)')
    cast = text[start:text.index('            let result:', start)]
    unattended = ROOT / 'ios/App/NativeUnattendedVehicle.swift'
    text = unattended.read_text()
    start = text.index('        let ray:(V,V,Double)')
    cast += text[start:text.index('        let gravity=', start)]
    template = Path(__file__).with_suffix('.swift')
    source = 'import Foundation\nimport simd\n' + template.read_text().replace(
        '// ACTUAL_NATIVE_WHEEL_CAST', cast)
    generated = work / 'main.swift'
    generated.write_text(source)
    inputs = [ROOT / 'ios/App' / f'{name}.swift' for name in NAMES]
    inputs += [renderer, unattended, template, Path(__file__), library / 'libzgtasa_native_physics.a']
    sha = lambda path: hashlib.sha256(path.read_bytes()).hexdigest()
    frozen = {str(path): sha(path) for path in inputs}
    report = {'status': 'RUNNING', 'sourceHashes': frozen, 'startedAt': time.time()}

    def save():
        (work / 'report.json').write_text(json.dumps(report, indent=2) + '\n')

    save()
    try:
        command = ['xcrun', 'swiftc', '-parse-as-library', '-whole-module-optimization',
                   '-Onone', '-num-threads', '1', '-j', '1', '-module-cache-path',
                   str(OUT / 'modules'), '-I', str(ROOT / 'native-physics/include')]
        command += [str(ROOT / 'ios/App' / f'{name}.swift') for name in NAMES]
        command += [str(generated), '-L', str(library), '-lzgtasa_native_physics',
                    '-framework', 'Security', '-framework', 'CoreFoundation',
                    '-o', str(work / 'verify')]
        for label, command in [('compile', command),
                               ('runtime', [str(work / 'verify'), str(work / 'cases.json')])]:
            result = subprocess.run(command, capture_output=True, text=True, timeout=600)
            (work / f'{label}.log').write_text(result.stdout + result.stderr)
            report[label + 'Exit'] = result.returncode
            save()
            assert result.returncode == 0, label
        actual = json.loads((work / 'cases.json').read_text())
        report.update(status=actual['status'], cases=len(actual['cases']),
                      differences=actual['differences'])
        assert report['cases'] == 72 and report['differences'] == 0
    except BaseException as error:
        report.update(status='FAIL', error=repr(error))
        raise
    finally:
        report.update(sourceHeld=all(sha(Path(path)) == value for path, value in frozen.items()),
                      completedAt=time.time())
        save()
        (OUT / 'latest.json').write_text(json.dumps(dict(report, path=str(work)), indent=2) + '\n')
    print('PASS', report['cases'], 'moving-wheel and removal contexts')


if __name__ == '__main__':
    main()
