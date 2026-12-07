#!/usr/bin/env python3
"""Exercise the actual motor/camera and Renderer call across display cadences.

This checks native fixed-step ownership, not original retail camera equality.
Owner-provided camera metadata and the local native physics library are needed.
"""

import sys as _zgta_sys
from pathlib import Path as _zgta_Path
_ZGTA_ROOT = _zgta_Path(__file__).resolve().parents[2]
if str(_ZGTA_ROOT) not in _zgta_sys.path: _zgta_sys.path.insert(0, str(_ZGTA_ROOT))

from pathlib import Path
import argparse
import hashlib
import json
import platform
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--camera',type=Path,default=ROOT/'local-only/site/game/native/camera.json')
    args=parser.parse_args()
    if not args.camera.is_file():parser.error('Required owner camera table is missing: '+str(args.camera))
    renderer = (ROOT / 'ios/App/NativeWorldRenderer.swift').read_text()
    # Boarding now has its own foot-camera call. This fixture exercises the
    # walking motor's presentation boundary, not the separate rider subject.
    marker='gameCameraFrame=gameCamera.followFoot(.init(position:footPresentationPosition'
    assert renderer.count(marker)==1
    start = renderer.index(marker)
    end = start + len('gameCameraFrame=gameCamera.followFoot(')
    depth = 1
    while depth:
        depth += (renderer[end] == '(') - (renderer[end] == ')')
        end += 1
    call = renderer[start:end]
    line_start = renderer.rfind('\n', 0, start) + 1
    prefix = renderer[renderer.rfind('\n', 0, line_start - 1) + 1:line_start]
    if 'let cameraAiming=' in prefix:
        call = prefix + call
    def property_(marker):
        first = renderer.index(marker)
        opening = renderer.index('{', first)
        depth = 1
        last = opening + 1
        while depth:
            depth += (renderer[last] == '{') - (renderer[last] == '}')
            last += 1
        return renderer[first:last].replace('private ', '')
    aim = '\n'.join(property_(marker) for marker in
                    ['var supportsFootWeaponAim:', 'var canMaintainFootAim:'])
    marker = '    private var currentFootVelocity:'
    velocity = renderer[renderer.index(marker):renderer.index('\n', renderer.index(marker))].replace('private ', '')
    source = (ROOT / 'tests/ui/smoke_native_camera_motion.swift').read_text().replace('// ACTUAL_RENDERER_CAMERA_CALL', call)
    source = source.replace('// ACTUAL_RENDERER_CURRENT_VELOCITY', velocity)
    source = source.replace('// ACTUAL_RENDERER_AIM_PREDICATES', aim)
    source = source.replace('// ACTUAL_RENDERER_PRESENTATION', property_('private var footPresentationPosition:'))
    out = ROOT / 'local-only/research/camera-motion'
    out.mkdir(parents=True, exist_ok=True)
    (out / 'renderer-call.sha256').write_text(hashlib.sha256(call.encode()).hexdigest() + '\n')
    with tempfile.TemporaryDirectory(prefix='camera-motion-', dir=out) as directory:
        work = Path(directory)
        swift = work / 'verify.swift'
        swift.write_text(source)
        names = ['ServerAddress', 'NativeGameInput', 'NativeGameCamera', 'SwiftRapierWorld',
                 'NativeCharacterMotor', 'NativeRapierCharacterQueries', 'NativeCharacterController']
        subprocess.run(['nice', '-n', '15', 'xcrun', 'swiftc', '-O', '-whole-module-optimization',
                        '-num-threads', '1', '-module-cache-path', str(out / 'modules'),
                        '-I', str(ROOT / 'native-physics/include'),
                        *[str(ROOT / 'ios/App' / (name + '.swift')) for name in names], str(swift),
                        '-L', str(ROOT / f'local-only/native-physics/macos-{platform.machine()}'),
                        '-lzgtasa_native_physics', '-framework', 'Security', '-framework', 'CoreFoundation',
                        '-o', str(work / 'verify')], check=True)
        result = subprocess.run([str(work / 'verify'), str(args.camera.resolve())],
                                capture_output=True, text=True)
        if result.returncode:
            (out/'failure.json').write_text(json.dumps(dict(exitCode=result.returncode,
                stdout=result.stdout,stderr=result.stderr),indent=2)+'\n')
            print(result.stdout+result.stderr,flush=True)
            result.check_returncode()
        report = json.loads(result.stdout)
        (out / 'report.json').write_text(json.dumps(report, indent=2) + '\n')
        print(f"PASS camera motor ownership: {report['checks']} checks at15/30/60/120/144Hz and jitter; "
              'actual Renderer call, committed Rapier travel, repeated poses/substeps, stop/start, reset and invalid hints')


if __name__ == '__main__':
    main()
