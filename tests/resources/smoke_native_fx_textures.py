#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Original particle texture-array preparation without network or image resizing."""
import argparse
import hashlib
import json
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--owned-directory', type=Path)
    parser.add_argument('--module-cache', type=Path)
    args = parser.parse_args()
    out = ROOT/'local-only/research/original-fx-textures'
    out.mkdir(parents=True, exist_ok=True)
    inputs = [ROOT/'native-installer/swift/NativeFXP.swift',ROOT/'ios/App/NativeRenderWareTXD.swift',
              ROOT/'ios/App/NativeOriginalFXTextures.swift',Path(__file__).with_suffix('.swift'),
              ROOT/'tests/resources/smoke_native_fxp.swift']
    if args.owned_directory:
        inputs += [args.owned_directory/name for name in ('effects.fxp','particle.txd','effectsPC.txd')]
    held = {str(f):hashlib.sha256(f.read_bytes()).hexdigest() for f in inputs}
    shared = inputs[4].read_text().split('var malformed =',1)[0]
    with tempfile.TemporaryDirectory(dir=out) as directory:
        work = Path(directory)
        (work/'main.swift').write_text(shared+'\n'+inputs[3].read_text())
        cache = (args.module_cache or out/'modules').resolve(); cache.mkdir(parents=True,exist_ok=True)
        with (out/'compile.log').open('w') as log:
            subprocess.run(['xcrun','swiftc','-j','1','-module-cache-path',str(cache),
                            *map(str,inputs[:3]),str(work/'main.swift'),'-o',str(work/'verify')],
                           stdout=log,stderr=subprocess.STDOUT,check=True,timeout=240)
        command = [str(work/'verify')]
        if args.owned_directory:command.append(str(args.owned_directory.resolve(strict=True)))
        result = subprocess.run(command,capture_output=True,text=True,timeout=30)
        (out/'runtime.log').write_text(result.stdout+result.stderr)
        if result.returncode:raise RuntimeError(result.stdout+result.stderr)
    assert all(hashlib.sha256(Path(p).read_bytes()).hexdigest()==v for p,v in held.items())
    (out/'proof.json').write_text(json.dumps(dict(passed=True,sourceHashes=held,ownedDataUsed=bool(args.owned_directory),
        output=result.stdout,scope='Actual source texture-array conversion; installation, Metal and gameplay remain separate gates'),indent=2)+'\n')
    print(result.stdout,end='')


if __name__ == '__main__':main()
