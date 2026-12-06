#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Actual COL receiver poses, clipped projection, timecycle and Metal shadow pass."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import platform
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--owned-models', type=Path)
    parser.add_argument('--owned-timecycle', type=Path)
    parser.add_argument('--require-metal', action='store_true')
    parser.add_argument('--projection-only', action='store_true', help='Skip the Rapier owner when no native host library is available')
    args = parser.parse_args()
    out = ROOT/'local-only/research/simple-ground-shadows'
    out.mkdir(parents=True, exist_ok=True)
    library = ROOT/'local-only/native-physics'/('macos-arm64' if platform.machine() == 'arm64' else 'macos-x86_64')
    if not args.projection_only:
        subprocess.run(['python3',str(ROOT/'native-physics/source_stamp.py'),'check',str(library)],check=True)
    names = ['NativeSimpleShadows.swift','NativeSimpleShadowRenderer.swift','NativeRenderWareTXD.swift',
             'NativeWorldEnvironment.swift','ServerAddress.swift','NativeOriginalParticleResources.swift',
             'NativeOriginalFXTextures.swift']
    if not args.projection_only:
        names += ['NativeRenderWareCollision.swift','NativeRenderWareCollisionWorld.swift','SwiftRapierWorld.swift']
    sources = [ROOT/'ios/App'/name for name in names]+[ROOT/'native-installer/swift/NativeFXP.swift']
    originals = [args.owned_models/n for n in ('particle.txd','effectsPC.txd','effects.fxp')] if args.owned_models else []
    if args.owned_timecycle:
        originals.append(args.owned_timecycle)
    held = {str(p): hashlib.sha256(p.read_bytes()).hexdigest() for p in [*sources,*originals,
        Path(__file__),Path(__file__).with_suffix('.swift'),ROOT/'ios/App/NativeSimpleShadowShaders.metal']}
    cache = Path(os.environ.get('SWIFT_MODULECACHE_PATH',str(out/'modules')))
    cache.mkdir(parents=True,exist_ok=True)
    with tempfile.TemporaryDirectory(dir=out,prefix='verify-') as name:
        work = Path(name)
        (work/'main.swift').write_text(Path(__file__).with_suffix('.swift').read_text())
        command = ['xcrun','swiftc','-Onone','-j','1','-num-threads','1','-module-cache-path',str(cache),
                   *([] if args.projection_only else ['-D','ZGTA_SHADOW_COLLISION_QA','-I',str(ROOT/'native-physics/include'),'-L',str(library),'-lzgtasa_native_physics']),
                   *map(str,sources),str(work/'main.swift'),'-framework','Security','-framework','CoreFoundation',
                   '-o',str(work/'verify')]
        with (out/'build.log').open('w') as log:
            subprocess.run(command,stdout=log,stderr=subprocess.STDOUT,check=True,timeout=600)
        result = subprocess.run([str(work/'verify'),str(out),str(ROOT/'ios/App/NativeSimpleShadowShaders.metal'),
            str(args.owned_models.resolve()) if args.owned_models else '-',
            str(args.owned_timecycle.resolve()) if args.owned_timecycle else '-',
            '1' if args.require_metal else '0'],capture_output=True,text=True,timeout=120)
        (out/'run.log').write_text(result.stdout+result.stderr)
        result.check_returncode()
        print(result.stdout,end='')
    assert all(hashlib.sha256(Path(p).read_bytes()).hexdigest() == sha for p,sha in held.items())
    report = json.loads((out/'report.json').read_text())
    report.update(sourceAndOriginalInputsUnchanged=True,sourceHashes=held,
                  scope='Actual native projection/COL/Metal; normal iOS gameplay and direct PC retail comparison are separate')
    (out/'report.json').write_text(json.dumps(report,indent=2)+'\n')


if __name__ == '__main__':
    main()
