#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Actual original-table parser and installed animation binding; authored by default.

Optional owner-local weapon.dat and CLP1 inputs verify retained original rows and
clip durations. No original content, renderer or audio device is distributed.
"""
from pathlib import Path
import argparse, hashlib, json, struct, subprocess, sys, tempfile

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))
from tests.audio.smoke_native_traffic_audio import declaration


def durations(data):
    magic, count, aliases, version = struct.unpack_from('<4sIII', data)
    assert magic == b'CLP1' and version == 1 and 0 < count <= 20_000
    at = 16
    result = {}
    def string():
        nonlocal at
        size = struct.unpack_from('<H', data, at)[0]; at += 2
        value = data[at:at+size].decode(); at += size
        assert at <= len(data)
        return value
    for _ in range(count):
        name = string(); length, tracks = struct.unpack_from('<fI', data, at); at += 8
        assert name not in result and tracks <= 512
        result[name] = length
        for _ in range(tracks):
            _, keys, positioned = struct.unpack_from('<iII', data, at); at += 12
            assert 0 < keys <= 100_000 and positioned <= 1
            at += keys * (32 if positioned else 20)
            assert at <= len(data)
    for _ in range(aliases):
        name, source, _ = string(), string(), string()
        assert source in result
        result[name] = result[source]
    assert at == len(data)
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--owned-table', type=Path)
    parser.add_argument('--owned-clips', type=Path)
    args = parser.parse_args()
    if bool(args.owned_table) != bool(args.owned_clips):
        parser.error('Supply both original table and installed clip inputs.')
    output = ROOT/'local-only/research/installed-firearms'
    output.mkdir(parents=True, exist_ok=True)
    model = (ROOT/'ios/App/NativeISOWeaponModels.swift').read_text()
    renderer = (ROOT/'ios/App/NativeWorldRenderer.swift').read_text()
    avatar = (ROOT/'ios/App/NativeISOAvatarInstallation.swift').read_text()
    start = model.index('    private static let names =')
    end = model.index('    private static func dictionary(', start)
    # The dictionary literal has no braces; include its full wrapped line.
    constants = model[start:end] + model[model.index('    private static let projectileInventoryIDs:'):model.index('\n\n    static func firearmID')]
    constants += '\n    private static let tableLimit = 64 << 10\n'
    body = constants + declaration(model, '    struct Firearm {')
    body += '\n' + declaration(model, '    static func decodeFirearms(')
    bind = declaration(renderer, '    private func installOriginalFirearmAnimations(').replace('private func', 'func', 1)
    bind += '\n'+declaration(renderer,'    private func installedPlayerFirearm(')+'\n'+declaration(renderer,'    func applyInstalledWeaponSkills(')
    profile = (ROOT/'ios/App/NativeGunAnimation.swift').read_text()
    locomotion = (ROOT/'ios/App/NativeFootLocomotion.swift').read_text()
    attachment = (ROOT/'ios/App/NativeWeaponAttachment.swift').read_text()
    audio_task = declaration((ROOT/'ios/App/NativeShotAudioPlan.swift').read_text(),'struct NativeMinigunAudioTask {')
    eligibility = (ROOT/'ios/App/NativeCombatEligibility.swift').read_text()

    source = '\n'.join([profile,locomotion,attachment,audio_task,eligibility]) + '''
enum NativeMeleeDefinitions { enum OriginalWeapons { static let modelNames: [Int:String] = [:] } }
enum NativeISOExtraction { enum Failure: Error { case invalid(String) } }
''' + 'enum NativeISOWeaponModels {\n' + body + '\n}\n'
    foot = (ROOT/'ios/App/NativeFootAnimation.swift').read_text()
    spin = declaration(renderer,'    private func advanceMinigunBarrel(').replace('private func','func',1)
    association = declaration(foot,'    var gunAssociationTime:')
    audio_mode = declaration(renderer,'    var nativeMinigunAudioMode:')
    fixture = Path(__file__).with_suffix('.swift').read_text().replace('// ACTUAL_BIND', bind).replace('// ACTUAL_SPIN_OWNER',spin).replace('// ACTUAL_ASSOCIATION',association).replace('// ACTUAL_AUDIO_MODE',audio_mode)
    required_clips = declaration(avatar, '    private static let requiredActivityClips:') + '()'
    current_check = declaration(avatar, '    static func hasCurrentActivityAnimations(')
    fixture = fixture.replace('// ACTUAL_REQUIRED_ACTIVITY_CLIPS', required_clips)
    fixture = fixture.replace('// ACTUAL_ACTIVITY_CHECK', current_check)
    paths = ['ios/App/NativeISOAvatarInstallation.swift','ios/App/NativeISOWeaponModels.swift','ios/App/NativeWorldRenderer.swift','ios/App/NativeGunAnimation.swift','ios/App/NativeFootLocomotion.swift','ios/App/NativeWeaponAttachment.swift','ios/App/NativeFootAnimation.swift','ios/App/NativeShotAudioPlan.swift','ios/App/NativeCombatEligibility.swift']
    held = {n: hashlib.sha256((ROOT/n).read_bytes()).hexdigest() for n in paths}
    with tempfile.TemporaryDirectory(dir=output) as tmp:
        work = Path(tmp); (work/'main.swift').write_text(source + fixture)
        subprocess.run(['xcrun','swiftc','-j','1','-module-cache-path',str(output/'modules'),
                        str(work/'main.swift'),'-o',str(work/'check')],check=True,timeout=180)
        command = [str(work/'check')]
        if args.owned_table:
            clips = work/'durations.json'; clips.write_text(json.dumps(durations(args.owned_clips.read_bytes())))
            command += [str(args.owned_table.resolve(strict=True)),str(clips)]
        result = subprocess.run(command, capture_output=True,text=True,timeout=30)
        print(result.stdout + result.stderr,end=''); result.check_returncode()
    assert all(hashlib.sha256((ROOT/n).read_bytes()).hexdigest()==h for n,h in held.items())
    (output/'proof.json').write_text(json.dumps(dict(passed=True,ownedDataUsed=bool(args.owned_table),
        sourceSHA256=held,output=result.stdout,retailRuntimeComparison=False),indent=2)+'\n')


if __name__ == '__main__': main()
