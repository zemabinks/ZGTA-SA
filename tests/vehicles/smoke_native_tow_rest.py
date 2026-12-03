#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Actual confirmed towing parent, pooled force owner and idle-reset transitions."""
from pathlib import Path
import hashlib
import json
import os
import platform
import runpy
import subprocess
import time

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / 'local-only/research/tow-rest'


def main():
    os.setpriority(os.PRIO_PROCESS, 0, 15)
    OUT.mkdir(parents=True, exist_ok=True)
    work = OUT / str(time.time_ns())
    work.mkdir()
    names = runpy.run_path(str(ROOT / 'tests/vehicles/smoke_native_parked_phase.py'))['NAMES']
    library = ROOT / f'local-only/native-physics/macos-{platform.machine()}'
    inputs = [ROOT / 'ios/App' / f'{name}.swift' for name in names]
    inputs += [Path(__file__), Path(__file__).with_suffix('.swift'),
               library / 'libzgtasa_native_physics.a']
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
        command += [str(ROOT / 'ios/App' / f'{name}.swift') for name in names]
        command += [str(Path(__file__).with_suffix('.swift')), '-L', str(library),
                    '-lzgtasa_native_physics', '-framework', 'Security',
                    '-framework', 'CoreFoundation', '-o', str(work / 'verify')]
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
        assert report['cases'] == 18 and report['differences'] == 0
    except BaseException as error:
        report.update(status='FAIL', error=repr(error))
        raise
    finally:
        report.update(sourceHeld=all(sha(Path(path)) == value for path, value in frozen.items()),
                      completedAt=time.time())
        save()
        (OUT / 'latest.json').write_text(json.dumps(dict(report, path=str(work)), indent=2) + '\n')
    print('PASS', report['cases'], 'actual tow-parent and release contexts')


if __name__ == '__main__':
    main()
