#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Actual original sprint-stop owner; independently authored CLP tracks."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import subprocess
import time

ROOT = Path(__file__).resolve().parents[2]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--negative-foot-source', type=Path)
    args = parser.parse_args()
    os.setpriority(os.PRIO_PROCESS, 0, max(15, os.getpriority(os.PRIO_PROCESS, 0)))
    out = ROOT / 'local-only/research/original-sprint-stop-654' / str(time.time_ns())
    out.mkdir(parents=True)
    names = ['NativeSkeletalActor', 'NativeGunAnimation', 'NativeSwimAnimation',
             'NativeFlightAnimation', 'NativeFootAnimation', 'NativeWorldRenderer']
    paths = [ROOT / 'ios/App' / (name + '.swift') for name in names]
    paths += [Path(__file__), Path(__file__).with_suffix('.swift')]
    if args.negative_foot_source:
        paths.append(args.negative_foot_source)
    saved = {str(p.resolve()): p.read_bytes() for p in paths}
    actor = paths[0].read_text()
    source = actor[:actor.index('struct NativeSkinVertex')].replace('import Metal', '')
    source += '\nfinal class NativeSkeletalActor {\n' + actor[actor.index('    struct OriginalAim {'):actor.index('    struct Pose {')] + '}\n'
    for path in paths[1:4]:
        source += '\n' + path.read_text()
    foot = paths[4].read_text()
    if args.negative_foot_source:
        foot = args.negative_foot_source.read_text()
        # Interface-only carrier; retain the complete historical algorithm.
        marker = '    struct Input {\n'
        assert marker in foot and 'var originalMovementRequested:' not in foot
        foot = foot.replace(marker, marker + '        var originalMovementRequested: Bool?\n', 1)
    renderer = paths[5].read_text()
    owner = next(line.strip() for line in renderer.splitlines()
                 if 'animation.originalMovementRequested =' in line)
    source += '\n' + foot + '\n' + paths[7].read_text().replace('/* ACTUAL_LOCAL_INTENT */', owner)
    generated = out / 'main.swift'
    generated.write_text(source)
    report = {'scope': 'Actual CLP decoder, animation and literal local input owner; authored tracks. No GPU or original-game acceptance.',
              'negativeInterfaceOnly': bool(args.negative_foot_source),
              'hashes': {p: hashlib.sha256(data).hexdigest() for p, data in saved.items()}}
    with (out / 'compile.log').open('x') as log:
        result = subprocess.run(['xcrun', 'swiftc', '-j', '1', '-whole-module-optimization', '-num-threads', '1', '-Onone',
            '-module-cache-path', str(ROOT/'local-only/swift-modules'), str(generated), '-o', str(out/'verify')],
            stdout=log, stderr=subprocess.STDOUT, timeout=240)
    report['compilerExit'] = result.returncode
    if result.returncode == 0:
        result = subprocess.run([str(out/'verify')], capture_output=True, text=True, timeout=45)
        report.update(exitCode=result.returncode, output=result.stdout+result.stderr)
        (out/'runtime.log').write_text(report['output'])
    else:
        report['compileDiagnostic'] = (out/'compile.log').read_text()[-4000:]
    report['sourcesHeld'] = all(Path(p).read_bytes() == data for p, data in saved.items())
    report['status'] = 'PASS' if result.returncode == 0 and report['sourcesHeld'] else 'FAIL'
    (out/'report.json').write_text(json.dumps(report, indent=2)+'\n')
    print(json.dumps({k: v for k, v in report.items() if k != 'hashes'}))
    raise SystemExit(result.returncode or (0 if report['sourcesHeld'] else 2))


if __name__ == '__main__':
    main()
