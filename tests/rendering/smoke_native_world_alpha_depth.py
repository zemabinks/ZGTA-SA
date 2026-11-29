#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Metal occlusion regression for opaque coverage in mixed-alpha world materials."""
import argparse
import hashlib
import json
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--require-gpu', action='store_true')
    args = parser.parse_args()
    parent = ROOT / 'local-only/research/world-alpha-depth'
    parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=parent) as temporary:
        out = Path(temporary)
        paths = [ROOT / 'ios/App' / (name + '.swift') for name in
                 ('NativeRenderWareDFF', 'NativeRenderWareTXD', 'NativeRenderWareModel')]
        paths += [Path(__file__).with_suffix('.swift')]
        shader = ROOT / 'ios/App/NativeRenderWareModel.metal'
        held = {str(p): hashlib.sha256(p.read_bytes()).hexdigest() for p in [*paths, shader]}
        subprocess.run(['xcrun', 'swiftc', '-parse-as-library', '-j', '1', '-num-threads', '1',
                        '-module-cache-path', str(parent / 'modules'), *map(str, paths),
                        '-o', str(out / 'check')], cwd=ROOT, check=True)
        command = [str(out / 'check'), str(shader)]
        if args.require_gpu:
            command.append('--require-gpu')
        result = subprocess.run(command, cwd=ROOT, capture_output=True, text=True, timeout=120)
        print(result.stdout, end='')
        print(result.stderr, end='')
        report = dict(exitCode=result.returncode, output=result.stdout + result.stderr,
                      sourceSHA256=held, originalFilesUsed=False,
                      sourcesHeld=all(hashlib.sha256(Path(p).read_bytes()).hexdigest() == digest
                                      for p, digest in held.items()))
        (parent / 'latest.json').write_text(json.dumps(report, indent=2) + '\n')
        result.check_returncode()
        assert report['sourcesHeld']


if __name__ == '__main__':
    main()
