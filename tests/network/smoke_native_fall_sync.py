#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Exercise actual local falling publication and native remote playback.

Original resources remain local. Snapshot delivery and the fixed platform
are authored boundaries, not socket or rendered acceptance.
"""
from pathlib import Path
import argparse, hashlib, json, os, platform, runpy, subprocess, textwrap, time

BASE = Path(__file__).resolve().parents[2]

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--negative-root', type=Path, help='Previous213owners with the local fall selector but no fall publication')
    args = parser.parse_args()
    os.setpriority(os.PRIO_PROCESS, 0, 15)
    out = BASE/'local-only/research/fall-animation-sync'
    out.mkdir(parents=True, exist_ok=True)
    reports = []
    sha = lambda p: hashlib.sha256(p.read_bytes()).hexdigest()
    for label, root in ([('historical', args.negative_root.resolve())] if args.negative_root else [])+[('current', BASE)]:
        # Reuse the existing actual launch/physics carrier without executing its
        # separate regression. Production methods are extracted byte-for-byte.
        driver = (root/'tests/movement/smoke_native_forward_jump.py').read_text()
        start = driver.index(' helper=runpy.run_path(')
        end = driver.index(' work=out/(label+', start)
        builder = textwrap.dedent(driver[start:end])
        needle = "(BASE/'tests/movement/smoke_native_forward_jump.swift')"
        assert builder.count(needle) == 1
        builder = builder.replace(needle, "(BASE/'tests/network/smoke_native_fall_sync.swift')")
        scope = dict(root=root, BASE=BASE, runpy=runpy, out=out)
        exec(compile(builder, str(out/'selected-assembly.py'), 'exec'), scope)
        source, function, renderer = (scope[n] for n in ['source', 'function', 'renderer'])
        assert source.count('    var characterActive=true') == 1
        source = source.replace('    var characterActive=true', '    var originalActorBurning=false\n    var characterActive=true')
        getters = '\n'.join(function(renderer, n) for n in ['var footWireAction:', 'var footWireAnimation:', 'var footWireAirborne:'])
        assert source.count('    func prepareFootAnimation()') == 1
        source = source.replace('    func prepareFootAnimation()', getters+'\n    func prepareFootAnimation()')
        for name in ['NativeMelee','NativeMeleeInput','NativeRemoteFootAnimation', 'NativePedestrianReaction', 'NativeWeaponAttachment']:
            source += '\n'+(root/'ios/App'/f'{name}.swift').read_text()
        owners = runpy.run_path(str(root/'tests/vehicles/smoke_native_parked_phase.py'))['NAMES']
        names = list(dict.fromkeys(owners+['NativeCharacterMotor', 'NativeRapierCharacterQueries', 'NativeCharacterController', 'NativeClimbController', 'NativeRapierClimbQueries']))
        work = out/(label+'-'+str(time.time_ns())); work.mkdir()
        (work/'main.swift').write_text(source)
        inputs = list((root/'ios/App').glob('*.swift'))
        inputs += [root/'tests/movement/smoke_native_climb_runtime.swift', root/'tests/movement/smoke_native_forward_jump.py', BASE/'tests/network/smoke_native_fall_sync.swift', Path(__file__).resolve()]
        originals = [BASE/'local-only/site'/n for n in ['game/native/vehicles.physics.json', 'game/native/models/animations.clips.bin', 'game/native/foot-animation.json']]
        frozen = {str(p): sha(p) for p in inputs+originals}
        report = dict(label=label, status='RUNNING', startedAt=time.time(), sourceHashes=frozen, carrierSHA256=hashlib.sha256(source.encode()).hexdigest())
        def save(): (work/'report.json').write_text(json.dumps(report, indent=2)+'\n')
        save()
        try:
            command = ['xcrun', 'swiftc', '-parse-as-library', '-whole-module-optimization', '-Onone', '-num-threads', '1', '-j', '1', '-module-cache-path', str(out/'modules'), '-I', str(BASE/'native-physics/include'), *[str(root/'ios/App'/f'{n}.swift') for n in names], str(work/'main.swift'), '-L', str(BASE/f'local-only/native-physics/macos-{platform.machine()}'), '-lzgtasa_native_physics', '-framework', 'Security', '-framework', 'CoreFoundation', '-o', str(work/'verify')]
            r = subprocess.run(command, capture_output=True, text=True, timeout=600)
            (work/'compile.log').write_text(r.stdout+r.stderr); report['compileExit'] = r.returncode; save()
            assert r.returncode == 0, 'Compilation failure is not gameplay evidence'
            command = [str(work/'verify'), str(BASE), str(work/'actual-cases.json')]+(['historical'] if label == 'historical' else [])
            r = subprocess.run(command, capture_output=True, text=True, timeout=180)
            (work/'runtime.log').write_text(r.stdout+r.stderr); report['runtimeExit'] = r.returncode; save()
            assert r.returncode == (42 if label == 'historical' else 0)
            actual = json.loads((work/'actual-cases.json').read_text())
            assert len(actual['cases']) == 5 and actual['differences'] == (5 if label == 'historical' else 0)
            report.update(status=actual['status'], cases=5, differences=actual['differences'], checks=actual['checks'])
        finally:
            report.update(inputsHeld=all(sha(Path(p)) == h for p, h in frozen.items()), completedAt=time.time(), path=str(work)); save()
        assert report['inputsHeld']; reports.append(report)
    (out/'report.json').write_text(json.dumps(dict(status='PASS', results=reports), indent=2)+'\n')
    print('PASS fall-animation publication:', [(r['label'], r['cases'], r['differences']) for r in reports])

if __name__ == '__main__':
    main()
