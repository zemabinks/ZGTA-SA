#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Render exact owner-supplied pedestrian geometry and ANP3 poses into Metal shadows."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--owned-game', type=Path, required=True)
    args = parser.parse_args()
    game = args.owned_game.resolve()
    out = ROOT / 'local-only/research/animated-character-shadows'
    out.mkdir(parents=True, exist_ok=True)
    app = ['NativeRenderWareDFF', 'NativeRenderWareTXD', 'NativeRenderWareModel',
           'NativeRenderWareSkeleton', 'NativeRenderWarePedModel', 'NativeActorAnimation',
           'NativeFootAnimation', 'NativeGunAnimation', 'NativeFlightAnimation',
           'NativeSwimAnimation', 'NativeRiderAnimation', 'NativeSkeletalActor',
           'NativeSimpleShadows', 'NativeSimpleShadowRenderer', 'NativeAnimatedShadowRenderer']
    names = [f'ios/App/{name}.swift' for name in app]
    names += [f'native-installer/swift/{name}.swift' for name in
              ['NativeISOExtraction', 'NativeRawResourceSelection', 'NativeVER2Archive', 'NativeIFPAnimation']]
    files = [ROOT / name for name in names] + [Path(__file__).with_suffix('.swift')]
    shaders = [ROOT / 'ios/App/NativeAnimatedShadowShaders.metal', ROOT / 'ios/App/NativeSimpleShadowShaders.metal']
    held = {str(p): hashlib.sha256(p.read_bytes()).hexdigest() for p in [*files, *shaders, Path(__file__)]}
    originals = [game / 'models/gta3.img', game / 'anim/ped.ifp']
    identity = {str(p): (p.stat().st_ino, p.stat().st_size, p.stat().st_mtime_ns) for p in originals}
    with tempfile.TemporaryDirectory(dir=out, prefix='verify-') as name:
        work = Path(name)
        command = ['xcrun', 'swiftc', '-parse-as-library', '-Onone', '-j', '1', '-num-threads', '1',
                   '-module-cache-path', os.environ.get('SWIFT_MODULECACHE_PATH', str(ROOT/'local-only/swift-modules')),
                   '-I', str(ROOT/'native-installer/include'), *map(str, files),
                   str(ROOT/'local-only/native-installer/host/libzgtasa_installer.a'), '-lz', '-o', str(work/'verify')]
        with (out/'build.log').open('w') as log:
            subprocess.run(command, cwd=ROOT, stdout=log, stderr=subprocess.STDOUT, check=True, timeout=600)
        result = subprocess.run([str(work/'verify'), str(game), str(out), *map(str, shaders)],
                                capture_output=True, text=True, timeout=180)
        (out/'run.log').write_text(result.stdout+result.stderr)
        result.check_returncode()
        print(result.stdout, end='')
    assert all(hashlib.sha256(Path(p).read_bytes()).hexdigest() == sha for p, sha in held.items())
    assert all((Path(p).stat().st_ino, Path(p).stat().st_size, Path(p).stat().st_mtime_ns) == x for p, x in identity.items())
    report = json.loads((out/'report.json').read_text())
    report.update(sourceHashes=held, sourceAndOriginalInputsHeld=True,
                  scope='Actual original VER2/DFF/TXD/ANP3 and posed-geometry Metal mask/filter/projection. Normal iOS gameplay and direct PC retail comparison are separate.')
    (out/'report.json').write_text(json.dumps(report, indent=2)+'\n')


if __name__ == '__main__':
    main()
