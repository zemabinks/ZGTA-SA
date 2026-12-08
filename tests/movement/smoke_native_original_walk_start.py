#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Actual original walk-start owner; independently authored CLP tracks."""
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
    parser.add_argument('--negative-locomotion-source', type=Path)
    parser.add_argument('--negative-renderer-source', type=Path)
    args = parser.parse_args()
    os.setpriority(os.PRIO_PROCESS, 0, max(15, os.getpriority(os.PRIO_PROCESS, 0)))
    out = ROOT / 'local-only/research/original-walk-start-658' / str(time.time_ns())
    out.mkdir(parents=True)
    names = ['NativeSkeletalActor', 'NativeGunAnimation', 'NativeSwimAnimation',
             'NativeFlightAnimation', 'NativeFootAnimation', 'NativeWorldRenderer']
    paths = [ROOT / 'ios/App' / (name + '.swift') for name in names]
    paths += [Path(__file__), Path(__file__).with_suffix('.swift')]
    if args.negative_foot_source:
        paths.append(args.negative_foot_source)
    paths.append(ROOT/'ios/App/NativeFootLocomotion.swift')
    paths += [p for p in (args.negative_locomotion_source,args.negative_renderer_source) if p]
    saved = {str(p.resolve()): p.read_bytes() for p in paths}
    actor = paths[0].read_text()
    source = actor[:actor.index('struct NativeSkinVertex')].replace('import Metal', '')
    source += '\nfinal class NativeSkeletalActor {\n' + actor[actor.index('    struct OriginalAim {'):actor.index('    struct Pose {')] + '}\n'
    for path in paths[1:4]:
        source += '\n' + path.read_text()
    foot = paths[4].read_text()
    if args.negative_foot_source:
        foot = args.negative_foot_source.read_text()
    renderer = (args.negative_renderer_source or paths[5]).read_text()
    owner = next(line.strip() for line in renderer.splitlines()
                 if 'animation.originalMovementRequested =' in line)
    profile = next((line.strip() for line in renderer.splitlines() if 'control.originalPlayerMovement =' in line), '')
    assert profile or args.negative_renderer_source, 'Expected one actual original input profile owner'
    controller = (args.negative_locomotion_source or ROOT/'ios/App/NativeFootLocomotion.swift').read_text()
    if args.negative_locomotion_source and 'var originalPlayerMovement' not in controller:
        marker = '    struct Input {\n'
        assert controller.count(marker) == 1
        controller = controller.replace(marker,marker+'        var originalPlayerMovement = false\n',1)
    harness = paths[7].read_text().replace('/* ACTUAL_LOCAL_INTENT */',owner).replace('/* ACTUAL_ORIGINAL_INPUT_PROFILE */',profile)
    source += '\n' + controller + '\n' + foot + '\n' + harness
    generated = out / 'main.swift'
    generated.write_text(source)
    report = {'scope': 'Actual CLP decoder, animation and literal local input owner; authored tracks. No GPU or original-game acceptance.',
              'negativeHistoricalAlgorithm': bool(args.negative_foot_source),
              'negativeControllerInterfaceOnly': bool(args.negative_locomotion_source),
              'negativeRenderer': bool(args.negative_renderer_source),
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
