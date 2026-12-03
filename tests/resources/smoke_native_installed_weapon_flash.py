#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Authored embedded-weapon resources and actual flash clock/readiness bindings.

Metal readback is optional on CI and mandatory with --require-metal. The input
clump and texture are independently generated; owned original acceptance is
recorded separately. No ISO, original assets or network connection is needed.
"""
from pathlib import Path
import argparse
import hashlib
import json
import struct
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[2]
if str(ROOT) not in sys.path: sys.path.insert(0, str(ROOT))
from tests.artwork_session.fixtures import assets, chunk, p
from tests.resources.smoke_native_iso_avatar import host_inputs
from tests.movement.smoke_native_climb_runtime import function


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--require-metal', action='store_true')
    args = parser.parse_args()
    output = ROOT / 'local-only/research/installed-weapon-flash'
    output.mkdir(parents=True, exist_ok=True)
    subprocess.run([sys.executable, str(ROOT / 'build_installer_bridge.py'), '--platform', 'host'], cwd=ROOT, check=True)
    files, links = host_inputs(True, False)
    files.append('ios/App/NativeWeaponFlash.swift')
    renderer = ROOT / 'ios/App/NativeWorldRenderer.swift'
    fixture = Path(__file__).with_suffix('.swift')
    metal = ROOT / 'ios/App/NativeRenderWareModel.metal'
    paths = [ROOT / f for f in files] + [renderer, fixture, metal, Path(__file__)]
    held = {str(f): hashlib.sha256(f.read_bytes()).hexdigest() for f in paths}
    source = renderer.read_text()
    clock = next(line.strip().replace('private var', 'var', 1) for line in source.splitlines()
                 if 'private var weaponFlashTime:' in line)
    ready = function(source, '    private func weaponFlashReady(').replace('private func', 'func', 1)
    start = source.index('        weaponFlashes.fire(identity:"own"')
    fire = source[start:source.index('        beforePellets()', start)]
    assert source.count('left: false, at: weaponFlashTime)') == 1
    assert source.count('left: true, at: weaponFlashTime)') == 1
    bind = function(source, '    private func bindInstalledSection(')
    assert 'weaponFlashes.clear()' in bind
    carrier = fixture.read_text().replace('// ACTUAL_CLOCK', clock).replace('// ACTUAL_READY', ready).replace('// ACTUAL_FIRE', fire)
    authored, txd = assets()
    cursor = 12; geometry = None
    end = 12 + struct.unpack_from('<I', authored, 4)[0]
    while cursor < end:
        kind, size, _ = struct.unpack_from('<III', authored, cursor)
        if kind == 26: geometry = authored[cursor:cursor + 12 + size]
        cursor += 12 + size
    assert geometry is not None and cursor == end
    frames = p('I', 3)
    for parent, x in [(-1, 0), (0, 2), (1, 3)]:
        frames += p('12fiI', 1,0,0,0,1,0,0,0,1,x,0,0,parent,0)
    frame = chunk(14, chunk(1, frames) + b''.join(chunk(3, chunk(0x253f2fe, name + b'\0'))
                   for name in [b'body', b'GuNfLaSh', b'child']))
    atomics = b''.join(chunk(20, chunk(1, p('4I', index,0,5,0)) + chunk(3)) for index in [0,2])
    clump = chunk(16, chunk(1,p('3I',2,0,0)) + frame + geometry + atomics + chunk(3))
    with tempfile.TemporaryDirectory(dir=output) as temporary:
        work = Path(temporary)
        (work / 'fixture.dff').write_bytes(clump); (work / 'fixture.txd').write_bytes(txd)
        (work / 'main.swift').write_text(carrier)
        command = ['xcrun','swiftc','-parse-as-library','-whole-module-optimization','-j','1','-num-threads','1',
                   '-module-cache-path',str(output/'modules'),'-I','native-installer/include',
                   *files,str(work/'main.swift'),*links,'-o',str(work/'check')]
        subprocess.run(command, cwd=ROOT, check=True, timeout=1200)
        result = subprocess.run([str(work/'check'),str(work/'fixture.dff'),str(work/'fixture.txd'),str(metal),
                                 '1' if args.require_metal else '0'], capture_output=True, text=True, timeout=120)
        print(result.stdout + result.stderr, end='')
        report = dict(exitCode=result.returncode, output=result.stdout + result.stderr, sourceSHA256=held,
                      originalFilesUsed=False, requireMetal=args.require_metal,
                      sourcesHeld=all(hashlib.sha256(Path(f).read_bytes()).hexdigest()==h for f,h in held.items()))
        (output/'latest.json').write_text(json.dumps(report, indent=2)+'\n')
        result.check_returncode(); assert report['sourcesHeld']


if __name__ == '__main__': main()
