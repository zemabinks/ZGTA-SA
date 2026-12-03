#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Actual renderer mode hook and Rapier gravity, without game assets or a GPU."""
from pathlib import Path
import argparse, hashlib, json, os, subprocess, sys, time

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))
from tests.resources.smoke_native_actor_selection import extract


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--physics-library', type=Path)
    parser.add_argument('--expected-physics-sha256')
    args = parser.parse_args()
    os.setpriority(os.PRIO_PROCESS, 0, 15)
    if args.physics_library:
        library = args.physics_library.resolve(strict=True)
        assert library.name == 'libzgtasa_native_physics.a'
        assert args.expected_physics_sha256 and len(args.expected_physics_sha256) == 64
        assert hashlib.sha256(library.read_bytes()).hexdigest() == args.expected_physics_sha256
    else:
        assert not args.expected_physics_sha256
        import platform
        library = ROOT/('local-only/native-physics/macos-'+platform.machine())/'libzgtasa_native_physics.a'
        subprocess.run([sys.executable, str(ROOT/'native-physics/source_stamp.py'), 'check', str(library.parent)], check=True)
    out = ROOT/'local-only/research/original-gravity-profile'/str(time.time_ns())
    out.mkdir(parents=True)
    renderer = ROOT/'ios/App/NativeWorldRenderer.swift'
    ground = ROOT/'ios/App/NativeGroundVehicle.swift'
    paths = [renderer, ground, ROOT/'ios/App/SwiftRapierWorld.swift', library,
             Path(__file__), Path(__file__).with_suffix('.swift'), ROOT/'native-physics/include/ZGTARapier.h']
    frozen = {str(p): hashlib.sha256(p.read_bytes()).hexdigest() for p in paths}
    source = renderer.read_text()
    mode = extract(source, 'enum NativeInstalledPlayerMode {')
    hook = extract(source, '    private var installedPlayerMode:').replace('private ', '', 1)
    classic = extract(source, '    private var usesClassicPlayerMovement:')
    constructor = extract(ground.read_text(), '    init?() {')
    # Keep the actual constructor's world creation/stepping profile. Vehicle
    # catalogs, ocean geometry and callbacks are unrelated to this force test.
    start = constructor.index('        guard let world = SwiftRapierWorld(')
    end = constructor.index('\n', constructor.index('        world.enableArchivedStepping()', start))
    fixture = Path(__file__).with_suffix('.swift').read_text()
    fixture = fixture.replace('// ACTUAL_MODE', mode).replace('// ACTUAL_PROFILE_HOOK', hook+'\n'+classic)
    fixture = fixture.replace('// ACTUAL_WORLD_CREATION', constructor[start:end])
    gate = out/'Gate.swift'; gate.write_text(fixture)
    command = ['xcrun', 'swiftc', '-parse-as-library', '-Onone', '-j', '1', '-num-threads', '1',
               '-module-cache-path', str(out.parent/'modules'), '-I', str(ROOT/'native-physics/include'),
               str(ROOT/'ios/App/SwiftRapierWorld.swift'), str(gate), str(library), '-o', str(out/'verify')]
    compiled = subprocess.run(command, capture_output=True, text=True, timeout=180)
    (out/'compile.log').write_text(compiled.stdout+compiled.stderr)
    if compiled.returncode:
        print(compiled.stdout+compiled.stderr); compiled.check_returncode()
    result = subprocess.run([str(out/'verify')], capture_output=True, text=True, timeout=30)
    held = all(hashlib.sha256(Path(p).read_bytes()).hexdigest() == h for p, h in frozen.items())
    report = dict(status='PASS' if result.returncode == 0 and held else 'FAIL', sourceHashes=frozen,
                  sourcesHeld=held, output=result.stdout+result.stderr,
                  scope='Actual mode observer and native Rapier bodies; no rendered/device or retail timing claim.')
    (out/'report.json').write_text(json.dumps(report, indent=2)+'\n')
    print(result.stdout+result.stderr, end=''); print(out/'report.json')
    result.check_returncode(); assert held


if __name__ == '__main__': main()
