#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Native original-effects metadata compatibility; authored inputs by default."""
import argparse
import hashlib
import json
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--owned-fxp', type=Path)
    parser.add_argument('--module-cache', type=Path)
    args = parser.parse_args()
    out = ROOT/'local-only/research/original-fxp'
    out.mkdir(parents=True, exist_ok=True)
    files = [ROOT/'native-installer/swift/NativeFXP.swift', Path(__file__).with_suffix('.swift')]
    if args.owned_fxp:
        files.append(args.owned_fxp.resolve(strict=True))
    held = {str(f):hashlib.sha256(f.read_bytes()).hexdigest() for f in files}
    with tempfile.TemporaryDirectory(dir=out) as directory:
        work = Path(directory)
        (work/'main.swift').write_text(files[1].read_text())
        cache = (args.module_cache or out/'modules').resolve()
        cache.mkdir(parents=True, exist_ok=True)
        with (out/'compile.log').open('w') as log:
            subprocess.run(['xcrun','swiftc','-j','1','-module-cache-path',str(cache),
                            str(files[0]),str(work/'main.swift'),'-o',str(work/'verify')],
                           stdout=log,stderr=subprocess.STDOUT,check=True,timeout=240)
        command = [str(work/'verify')]
        if args.owned_fxp:
            command.append(str(args.owned_fxp.resolve(strict=True)))
        result = subprocess.run(command,capture_output=True,text=True,timeout=30)
        (out/'runtime.log').write_text(result.stdout+result.stderr)
        if result.returncode:
            raise RuntimeError(result.stdout+result.stderr)
    assert all(hashlib.sha256(Path(p).read_bytes()).hexdigest()==v for p,v in held.items())
    (out/'proof.json').write_text(json.dumps(dict(passed=True,sourceHashes=held,
        ownedDataUsed=bool(args.owned_fxp),output=result.stdout,
        scope='Actual native FXP parser and lossless ordered metadata; not installation or gameplay/render acceptance'),indent=2)+'\n')
    print(result.stdout,end='')


if __name__ == '__main__':
    main()
