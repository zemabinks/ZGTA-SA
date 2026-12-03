#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Actual offline inventory deadlines and controller elapsed-time admission.

Numeric inventory and view/render boundaries are authored. No game files,
network or retail-runtime claim; installed gameplay acceptance is separate.
"""
from pathlib import Path
import hashlib
import json
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]


def block(source, signature):
    start = source.index(signature)
    at = source.index('{', start) + 1
    depth = 1
    while depth:
        depth += (source[at] == '{') - (source[at] == '}')
        at += 1
    return source[start:at]


def main():
    output = ROOT / 'local-only/research/offline-action-time'
    output.mkdir(parents=True, exist_ok=True)
    names = ['ServerAddress', 'NativeConnectionRecovery', 'NativeInventoryPrediction',
             'NativeOriginalWorldArsenal', 'NativeWeaponState', 'NativeGameInput']
    sources = [ROOT / 'ios/App' / (name + '.swift') for name in names]
    controller = ROOT / 'ios/App/NativeGameViewController.swift'
    fixture = Path(__file__).with_suffix('.swift')
    held = {str(path.relative_to(ROOT)): hashlib.sha256(path.read_bytes()).hexdigest()
            for path in sources + [controller, fixture, Path(__file__)]}
    source = controller.read_text()
    start = source.index('        guard installedWorld == nil || installedWorldReady else { return }', source.index('@objc private func tick('))
    end = source.index('        renderer?.advanceRemoteFootPresentation', start)
    constructor = next(line.strip() for line in source.splitlines() if 'self.weapons = NativeWeaponState(policy: .installedOffline' in line)
    code = fixture.read_text().replace('// ACTUAL_CONSTRUCTOR', constructor)
    code = code.replace('// ACTUAL_SESSION', block(source, '    private var sessionPlayable: Bool'))
    code = code.replace('// ACTUAL_TIMING', source[start:end])
    with tempfile.TemporaryDirectory(dir=output) as temporary:
        work = Path(temporary)
        (work / 'check.swift').write_text(code)
        subprocess.run(['xcrun', 'swiftc', '-parse-as-library', '-j', '1', '-num-threads', '1',
                        '-module-cache-path', str(output / 'modules'), *map(str, sources),
                        str(work / 'check.swift'), '-o', str(work / 'check')], check=True, cwd=ROOT)
        result = subprocess.run([str(work / 'check')], capture_output=True, text=True, timeout=30)
        print(result.stdout + result.stderr, end='')
        report = dict(exitCode=result.returncode, output=result.stdout + result.stderr,
                      sourceSHA256=held, originalFilesUsed=False,
                      sourcesHeld=all(hashlib.sha256((ROOT / path).read_bytes()).hexdigest() == digest
                                      for path, digest in held.items()))
        (output / 'latest.json').write_text(json.dumps(report, indent=2) + '\n')
        result.check_returncode()
        assert report['sourcesHeld']


if __name__ == '__main__':
    main()
