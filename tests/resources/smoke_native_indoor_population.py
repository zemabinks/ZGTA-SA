#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Actual random-population admission and immediate area-lifetime regressions.

Routing and density fixtures are independently authored. No game files, GPU,
server or network connection is needed; owner-ISO acceptance is separate.
"""
from pathlib import Path
import hashlib
import json
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]


def main():
    output = ROOT / 'local-only/research/indoor-population'
    output.mkdir(parents=True, exist_ok=True)
    sources = [ROOT / path for path in [
        'ios/App/NativeOriginalPathQuery.swift',
        'native-installer/swift/NativeOriginalZoneInitialization.swift',
        'ios/App/NativeGunAnimation.swift', 'ios/App/NativeMelee.swift', 'ios/App/NativeFallDamage.swift',
        'ios/App/NativeOriginalWorldEffects.swift',
        'ios/App/NativeInstalledWalkResume.swift',
        'ios/App/NativeInstalledCivilianPopulation.swift',
        'tests/resources/smoke_native_indoor_population.swift',
    ]]
    held = {str(path): hashlib.sha256(path.read_bytes()).hexdigest() for path in sources}
    with tempfile.TemporaryDirectory(dir=output) as temporary:
        binary = Path(temporary) / 'check'
        subprocess.run(['xcrun', 'swiftc', '-parse-as-library', '-j', '1', '-num-threads', '1',
                        '-module-cache-path', str(output / 'modules'), *map(str, sources),
                        '-o', str(binary)], check=True, cwd=ROOT)
        result = subprocess.run([str(binary)], capture_output=True, text=True, timeout=120)
        print(result.stdout, end='')
        print(result.stderr, end='')
        report = dict(exitCode=result.returncode, output=result.stdout + result.stderr,
                      sourceSHA256=held, originalFilesUsed=False,
                      sourcesHeld=all(hashlib.sha256(Path(path).read_bytes()).hexdigest() == digest
                                      for path, digest in held.items()))
        (output / 'latest.json').write_text(json.dumps(report, indent=2) + '\n')
        result.check_returncode()
        assert report['sourcesHeld']


if __name__ == '__main__':
    main()
