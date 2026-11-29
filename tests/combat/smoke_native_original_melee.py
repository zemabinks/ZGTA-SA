#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Authored PC-format melee tables through the actual native parser/profile owner.

The optional owned-data acceptance is separate. These invented marker values
and tiny metadata fixtures do not contain original game resources.
"""
from pathlib import Path
import hashlib
import json
import os
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]

def main():
    output = ROOT / 'local-only/research/original-melee'
    output.mkdir(parents=True, exist_ok=True)
    profile = (ROOT / 'ios/App/NativeGunAnimation.swift').read_text().split('final class NativeGunAnimation')[0]
    paths = ['ios/App/NativeMelee.swift', 'ios/App/NativeOriginalWorldArsenal.swift', 'ios/App/NativeMeleeInput.swift']
    source = profile + '\n' + '\n'.join((ROOT / p).read_text() for p in paths)
    source += Path(__file__).with_suffix('.swift').read_text()
    with tempfile.TemporaryDirectory(dir=output) as temporary:
        work = Path(temporary)
        (work/'main.swift').write_text(source)
        subprocess.run(['xcrun','swiftc','-j','1','-module-cache-path',str(output/'modules'),
                        str(work/'main.swift'),'-o',str(work/'check')],cwd=ROOT,check=True,timeout=180)
        result = subprocess.run([str(work/'check')],cwd=ROOT,capture_output=True,text=True,timeout=30)
        print(result.stdout + result.stderr,end='')
        (output/'authored.json').write_text(json.dumps(dict(exitCode=result.returncode,
            output=result.stdout+result.stderr, originalFilesUsed=False,
            sourceSHA256={p:hashlib.sha256((ROOT/p).read_bytes()).hexdigest() for p in paths}),indent=2)+'\n')
        result.check_returncode()

if __name__ == '__main__': main()
