#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Original owner tables/COL -> Rapier face metadata -> native tyre contact."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import platform
import struct
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--owned-game', type=Path, required=True)
    args = parser.parse_args()
    out = ROOT / 'local-only/research/tyre-surfaces'
    out.mkdir(parents=True, exist_ok=True)
    table = args.owned_game / 'data/surfinfo.dat'
    archive = args.owned_game / 'models/gta3.img'
    identity = archive.stat()
    selected = []
    with archive.open('rb') as stream:
        magic, count = struct.unpack('<4sI', stream.read(8))
        assert magic == b'VER2' and count <= 100_000
        directory = stream.read(count * 32)
        assert len(directory) == count * 32
        for index in range(count):
            offset, length, _, raw = struct.unpack_from('<IHH24s', directory, index * 32)
            name = raw.split(b'\0')[0].decode('ascii').lower()
            if name in ['lae2_1.col', 'lae2_2.col', 'lae2_3.col']:
                assert 0 < length <= 2048 and (offset + length) * 2048 <= identity.st_size
                stream.seek(offset * 2048)
                data = stream.read(length * 2048)
                assert len(data) == length * 2048
                selected.append((name, data))
    assert len(selected) == 3
    names = ['NativeVehicleDynamics', 'NativeVehicleForces', 'NativeFlightDynamics',
             'NativeVehicleBuoyancy', 'SwiftRapierWorld', 'NativeRenderWareCollision']
    paths = [ROOT / 'ios/App' / (name + '.swift') for name in names]
    held = {str(p): hashlib.sha256(p.read_bytes()).hexdigest()
            for p in [*paths, table, Path(__file__), Path(__file__).with_suffix('.swift')]}
    library = ROOT / 'local-only/native-physics' / ('macos-arm64' if platform.machine() == 'arm64' else 'macos-x86_64')
    subprocess.run(['python3', str(ROOT / 'native-physics/source_stamp.py'), 'check', str(library)], check=True)
    with tempfile.TemporaryDirectory(dir=out, prefix='verify-') as name:
        work = Path(name)
        for filename, data in selected:
            (work / filename).write_bytes(data)
        sources = []
        for source in paths:
            target = work / source.name
            target.write_bytes(source.read_bytes())
            sources.append(str(target))
        (work / 'main.swift').write_bytes(Path(__file__).with_suffix('.swift').read_bytes())
        command = ['xcrun', 'swiftc', '-Onone', '-j', '1', '-num-threads', '1',
                   '-module-cache-path', os.environ.get('SWIFT_MODULECACHE_PATH', str(out / 'modules')),
                   '-I', str(ROOT / 'native-physics/include'), *sources, str(work / 'main.swift'),
                   '-L', str(library), '-lzgtasa_native_physics', '-framework', 'Security',
                   '-framework', 'CoreFoundation', '-o', str(work / 'verify')]
        with (out / 'build.log').open('w') as log:
            subprocess.run(command, stdout=log, stderr=subprocess.STDOUT, check=True, timeout=600)
        result = subprocess.run([str(work / 'verify'), str(table), str(work), str(out)],
                                capture_output=True, text=True, timeout=120)
        (out / 'run.log').write_text(result.stdout + result.stderr)
        print(result.stdout + result.stderr, end='')
        result.check_returncode()
    assert all(hashlib.sha256(Path(p).read_bytes()).hexdigest() == sha for p, sha in held.items())
    after = archive.stat()
    assert (identity.st_dev, identity.st_ino, identity.st_size, identity.st_mtime_ns) == (
        after.st_dev, after.st_ino, after.st_size, after.st_mtime_ns)
    report = json.loads((out / 'report.json').read_text())
    report.update(sourceAndOriginalInputsUnchanged=True, sourceHashes=held,
                  originalCollisionHashes={n: hashlib.sha256(d).hexdigest() for n, d in selected},
                  scope='Actual owner surfinfo and COL faces through native Rapier; phone and direct retail driving feel remain separate.')
    (out / 'report.json').write_text(json.dumps(report, indent=2) + '\n')


if __name__ == '__main__':
    main()
