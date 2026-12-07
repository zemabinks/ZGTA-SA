#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Original CULL parsing and geometry; optional privately supplied PC data."""
import argparse
import hashlib
import os
from pathlib import Path
import signal
import subprocess
import time

ROOT = Path(__file__).resolve().parents[2]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    original = parser.add_mutually_exclusive_group()
    original.add_argument('--original-root', type=Path)
    original.add_argument('--original-iso', type=Path)
    args = parser.parse_args()
    originals = []
    if args.original_root:
        for name in ['cull.ipl', 'tunnels.ipl']:
            folder = args.original_root
            for component in ['data', 'maps', name]:
                matches = [p for p in folder.iterdir() if p.name.casefold() == component]
                if len(matches) != 1:
                    parser.error('The supplied original installation has no unique ' + name)
                folder = matches[0]
            originals.append(folder)
    subprocess.run(['python3', 'build_installer_bridge.py', '--platform', 'host'], cwd=ROOT, check=True)
    work = ROOT / 'local-only/research/original-cull-zones' / str(time.time_ns())
    work.mkdir(parents=True)
    renderer = (ROOT / 'ios/App/NativeWorldRenderer.swift').read_text()
    weather = renderer.index('        let sampledWeatherFrom =')
    start = renderer.index('        let weatherPlayerRoot: SIMD3<Float>', weather)
    end = renderer.index('        atmosphereAir =', start)
    assert end - start < 2000, 'Weather owner extraction exceeded its expected method boundary'
    frame = next(line for line in renderer.splitlines() if 'weatherSnapshot = indoors' in line)
    fixture = Path(__file__).with_suffix('.swift').read_text()
    fixture = fixture.replace('// ACTUAL_WEATHER_ROOT', renderer[start:end]).replace('// ACTUAL_WEATHER_FRAME', frame)
    (work / 'main.swift').write_text(fixture)
    installed = ROOT / 'ios/App/NativeInstalledWorldSection.swift'
    accessor = next(line for line in installed.read_text().splitlines() if 'var cullZones:' in line)
    (work / 'main.swift').write_text(fixture.replace('// ACTUAL_INSTALLED_CULL_ACCESSOR', accessor))
    sources = [ROOT / ('native-installer/swift/' + n + '.swift') for n in [
        'NativeISOExtraction', 'NativeRawResourceSelection', 'NativeVER2Archive',
        'NativeWorldPlacement', 'NativeWorldStreamIPL']]
    sources.append(ROOT / 'ios/App/NativeWeatherAudio.swift')
    held = [*sources, installed, ROOT / 'ios/App/NativeWorldRenderer.swift', Path(__file__), Path(__file__).with_suffix('.swift')]
    hashes = {p: hashlib.sha256(p.read_bytes()).hexdigest() for p in held}
    command = ['xcrun', 'swiftc', '-parse-as-library', '-whole-module-optimization',
                    '-Onone', '-j', '1', '-num-threads', '1', '-module-cache-path', str(work.parent / 'modules'),
                    '-I', str(ROOT / 'native-installer/include'), *map(str, sources),
                    str(work / 'main.swift'),
                    str(ROOT / 'local-only/native-installer/host/libzgtasa_installer.a'), '-lz', '-o', str(work / 'probe')]
    with (work / 'compile.log').open('x') as log:
        process = subprocess.Popen(command, cwd=ROOT, stdout=log, stderr=subprocess.STDOUT, start_new_session=True)
        try:
            code = process.wait(timeout=180)
        except subprocess.TimeoutExpired:
            os.killpg(process.pid, signal.SIGTERM)
            process.wait(timeout=10)
            raise
    if code:
        print((work / 'compile.log').read_text()[-5000:])
        raise subprocess.CalledProcessError(code, command)
    if args.original_iso:
        originals = ['--iso', args.original_iso.resolve(strict=True), work]
    result = subprocess.run([str(work / 'probe'), *map(str, originals)], cwd=ROOT, capture_output=True, text=True, timeout=180)
    (work / 'runtime.log').write_text(result.stdout + result.stderr)
    print(result.stdout + result.stderr, end='')
    result.check_returncode()
    assert hashes == {p: hashlib.sha256(p.read_bytes()).hexdigest() for p in held}, 'Owner sources changed during verification'
    print('Evidence:', work)


if __name__ == '__main__':
    main()
