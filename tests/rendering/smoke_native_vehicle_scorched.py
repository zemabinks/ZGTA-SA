#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Exercise real rig frames and the ISO car's literal material draw owner.

Authored materials and encoder spies qualify state dispatch, not Metal pixels,
original assets, physical-device gameplay or retail visual parity.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import signal
import subprocess
import time

ROOT = Path(__file__).resolve().parents[2]


def block(text, marker):
    start = text.index(marker)
    opening = text.index('{', start)
    depth, quoted, escaped = 0, False, False
    for at in range(opening, len(text)):
        value = text[at]
        if quoted:
            if escaped: escaped = False
            elif value == '\\': escaped = True
            elif value == '"': quoted = False
            continue
        if value == '"': quoted = True
        elif value == '{': depth += 1
        elif value == '}':
            depth -= 1
            if depth == 0: return text[start:at + 1]
    raise ValueError('Unclosed selected source block')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--before-root', type=Path, help='Read frozen pre-fix app sources without modifying them.')
    parser.add_argument('--out', type=Path, default=ROOT/'local-only/research/vehicle-scorched-596/current')
    args = parser.parse_args()
    out = Path(os.path.abspath(args.out))
    if not out.is_relative_to(ROOT/'local-only') or any(p.is_symlink() for p in (out, *out.parents)):
        raise SystemExit('Use a regular local-only output directory.')
    out.mkdir(parents=True, exist_ok=False)
    source = args.before_root.resolve() if args.before_root else ROOT/'ios/App'
    paths = [source/name for name in ['NativeVehicleRig.swift', 'NativeVehiclePaint.swift',
             'WorldBinary.swift', 'NativeInstalledRoadCar.swift', 'NativeRenderWareVehicle.swift', 'NativeWorldRenderer.swift']]
    paths += [Path(__file__).resolve(), ROOT/'tests/rendering/smoke_native_vehicle_scorched.swift']
    digest = lambda p: hashlib.sha256(p.read_bytes()).hexdigest()
    before = {str(p): digest(p) for p in paths}
    car, vehicle, renderer = paths[3].read_text(), paths[4].read_text(), paths[5].read_text()
    carrier = paths[7].read_text().replace('LITERAL_ENCODE', block(car, '    @discardableResult func encode(appearance:'))
    carrier = carrier.replace('LITERAL_PAINT_SLOT', block(vehicle, '    static func paintSlot('))
    carrier = carrier.replace('LITERAL_LIGHT_SLOT', block(vehicle, '    static func lightSlot('))
    context = block(renderer, '    private struct VehicleDrawContext {').replace('private struct', 'struct', 1)
    start = renderer.index('                    let submitted = try originalCar.encode(')
    end = renderer.index('\n                    if submitted', start)
    binding = renderer[start:end].replace('let submitted = try', 'return try', 1)
    carrier = carrier.replace('LITERAL_CONTEXT', context).replace('LITERAL_BINDING', binding)
    (out/'Carrier.swift').write_text(carrier)
    command = ['xcrun', 'swiftc', '-Onone', '-whole-module-optimization', '-j', '1', '-num-threads', '1',
               '-module-cache-path', str(out/'modules'), *map(str, paths[:3]), str(out/'Carrier.swift'), '-o', str(out/'verify')]
    start = time.monotonic()
    with (out/'compile.log').open('x') as log:
        process = subprocess.Popen(command, stdout=log, stderr=subprocess.STDOUT, start_new_session=True)
        try: compiled = process.wait(timeout=180)
        except subprocess.TimeoutExpired:
            os.killpg(process.pid, signal.SIGKILL); process.wait(); raise
    if compiled:
        print((out/'compile.log').read_text()[-4000:])
        raise SystemExit(compiled)
    ran = subprocess.run([str(out/'verify')], text=True, capture_output=True, timeout=30)
    (out/'runtime.log').write_text(ran.stdout + ran.stderr)
    result = json.loads(ran.stdout)
    assert before == {str(p): digest(p) for p in paths}, 'Source changed during verification'
    report = dict(status='PASS' if ran.returncode == 0 else 'FAIL', compileExit=compiled, runExit=ran.returncode,
                  beforeRoot=str(source) if args.before_root else None, seconds=time.monotonic()-start,
                  sourceHashes=before, sourceUnchanged=True, result=result,
                  scope='Actual rig/paint and extracted ISO encode/material selection; authored data and encoder spies. No GPU/device/original-resource/retail acceptance.')
    (out/'report.json').write_text(json.dumps(report, indent=2)+'\n')
    print(json.dumps({key: report[key] for key in ['status', 'compileExit', 'runExit', 'seconds', 'result', 'scope']}))
    raise SystemExit(ran.returncode)


if __name__ == '__main__': main()
