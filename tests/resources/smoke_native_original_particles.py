#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Local FXP/TXD receipt, disk reopen, actual native runtime and optional Metal draw."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[2]
if str(ROOT) not in sys.path: sys.path.insert(0,str(ROOT))
from tests.artwork_session.fixtures import assets


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--owned-directory',type=Path)
    parser.add_argument('--module-cache',type=Path)
    parser.add_argument('--require-metal',action='store_true')
    args = parser.parse_args()
    out = ROOT/'local-only/research/original-particle-resources'; out.mkdir(parents=True,exist_ok=True)
    sources = [ROOT/'native-installer/swift/NativeFXP.swift', *[ROOT/'ios/App'/name for name in
        ('NativeRenderWareTXD.swift','NativeOriginalFXTextures.swift','NativeOriginalParticleResources.swift',
         'NativeParticleEffects.swift','NativeParticleRenderer.swift')]]
    fixture = Path(__file__).with_suffix('.swift'); shared = ROOT/'tests/resources/smoke_native_fxp.swift'
    held = {str(f):hashlib.sha256(f.read_bytes()).hexdigest() for f in sources+[fixture,shared]}
    if args.owned_directory:
        for name in ('effects.fxp','particle.txd','effectsPC.txd'):
            path = args.owned_directory/name; held[str(path)] = hashlib.sha256(path.read_bytes()).hexdigest()
    with tempfile.TemporaryDirectory(dir=out) as directory:
        work = Path(directory); (work/'fixture.txd').write_bytes(assets()[1])
        (work/'main.swift').write_text(fixture.read_text().replace('// SHARED_AUTHORED_FXP',shared.read_text().split('var malformed =',1)[0]))
        cache = (args.module_cache or out/'modules').resolve(); cache.mkdir(parents=True,exist_ok=True)
        temporary = out/'tmp'; temporary.mkdir(exist_ok=True)
        env = dict(os.environ,TMPDIR=str(temporary.resolve())+'/')
        with (out/'compile.log').open('w') as log:
            subprocess.run(['xcrun','swiftc','-whole-module-optimization','-num-threads','1','-j','1','-module-cache-path',str(cache),*map(str,sources),
                            str(work/'main.swift'),'-o',str(work/'verify')],stdout=log,stderr=subprocess.STDOUT,check=True,timeout=600,env=env)
        cases = [("authored", "-")]
        if args.owned_directory:
            cases.append(("original", str(args.owned_directory.resolve(strict=True))))
        output = []
        for label, source in cases:
            store = work / label
            store.mkdir()
            command = [str(work/'verify'), str(work/'fixture.txd'), str(store), source,
                       str(ROOT/'ios/App/NativeParticleShaders.metal'), '1' if args.require_metal else '0']
            result = subprocess.run(command, capture_output=True, text=True, timeout=90)
            output.append(label + "\n" + result.stdout + result.stderr)
            (out/'runtime.log').write_text("\n".join(output))
            result.check_returncode()
    assert all(hashlib.sha256(Path(p).read_bytes()).hexdigest()==v for p,v in held.items())
    (out/'proof.json').write_text(json.dumps(dict(passed=True,sourceHashes=held,ownedDataUsed=bool(args.owned_directory),
        requiredMetal=args.require_metal,output="\n".join(output),scope='Actual pack/disk/runtime/GPU checks; Files import and iPhone acceptance remain separate'),indent=2)+'\n')
    print('\n'.join(output), end='')


if __name__ == '__main__':main()
