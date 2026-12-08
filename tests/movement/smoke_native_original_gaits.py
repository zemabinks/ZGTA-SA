#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Actual gait owner and sprint counter; authored tracks, no original assets."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import time

ROOT = Path(__file__).resolve().parents[2]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--negative-foot-source', type=Path)
    parser.add_argument('--negative-renderer-source', type=Path)
    parser.add_argument('--negative-sprint-source', type=Path)
    args = parser.parse_args()
    os.setpriority(os.PRIO_PROCESS, 0, max(15, os.getpriority(os.PRIO_PROCESS, 0)))
    out = ROOT / 'local-only/research/original-gaits-649' / str(time.time_ns())
    out.mkdir(parents=True)
    names = ['NativeSkeletalActor','NativeGunAnimation','NativeSwimAnimation',
             'NativeFlightAnimation','NativeSprintController','NativeFootAnimation','NativeWorldRenderer']
    paths = [ROOT / 'ios/App' / (name + '.swift') for name in names]
    paths += [Path(__file__), Path(__file__).with_suffix('.swift')]
    paths += [p for p in (args.negative_foot_source, args.negative_renderer_source, args.negative_sprint_source) if p]
    saved = {str(p.resolve()): p.read_bytes() for p in paths}
    actor = paths[0].read_text()
    source = actor[:actor.index('struct NativeSkinVertex')].replace('import Metal', '')
    source += '\nfinal class NativeSkeletalActor {\n' + actor[actor.index('    struct OriginalAim {'):actor.index('    struct Pose {')] + '}\n'
    for path in paths[1:5]:
        source += '\n' + (args.negative_sprint_source if path == paths[4] and args.negative_sprint_source else path).read_text()
    foot = paths[5].read_text()
    if args.negative_foot_source:
        old = args.negative_foot_source.read_text()
        start, end = 'struct NativeFootAnimationStyle {', '/// Reads the original archived'
        # Interface-only carrier: the historical animation algorithm stays intact.
        foot = old[:old.index(start)] + foot[foot.index(start):foot.index(end)] + old[old.index(end):]
    renderer = (args.negative_renderer_source or paths[6]).read_text()
    profile = re.findall(r'sprintController\.control\((\.forMode\(\.foot(?:,[^)]*)?\)),ticks:', renderer)
    assert len(profile) == 1, 'Expected one actual foot sprint owner'
    source += '\n' + foot + '\n' + paths[8].read_text().replace('/* ACTUAL_FOOT_SPRINT_PROFILE */', profile[0])
    generated = out / 'main.swift'; generated.write_text(source)
    report = {'status': 'RUNNING', 'scope': 'Actual CLP decoder, animation and sprint control; authored tracks and literal production profile selection. No GPU, socket or original-game acceptance.',
              'negativeFootInterfaceOnly': bool(args.negative_foot_source), 'negativeRenderer': bool(args.negative_renderer_source),
              'negativeSprint': bool(args.negative_sprint_source),
              'hashes': {p: hashlib.sha256(data).hexdigest() for p, data in saved.items()}}
    with (out / 'compile.log').open('x') as log:
        result = subprocess.run(['xcrun','swiftc','-j','1','-whole-module-optimization','-num-threads','1','-Onone',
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
    print(json.dumps({k:v for k,v in report.items() if k != 'hashes'}))
    raise SystemExit(result.returncode or (0 if report['sourcesHeld'] else 2))


if __name__ == '__main__':
    main()
