#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Actual installed sound conversion, route replacement and melee dispatch.

Default inputs are authored PCM/banks; no output device or server is opened.
Optional owned PC audio + reference manifest compare original WAV contents.
"""
from pathlib import Path
import argparse, hashlib, json, subprocess, sys, tempfile

ROOT = Path(__file__).resolve().parents[2]
if str(ROOT) not in sys.path: sys.path.insert(0, str(ROOT))
from tests.audio.smoke_native_traffic_audio import declaration

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--owned-audio', type=Path)
    parser.add_argument('--reference-manifest', type=Path)
    parser.add_argument('--reference-wavs', type=Path)
    parser.add_argument('--previous-audio', type=Path)
    parser.add_argument('--previous-controller', type=Path)
    args = parser.parse_args()
    if any([args.owned_audio,args.reference_manifest,args.reference_wavs]) and not all([args.owned_audio,args.reference_manifest,args.reference_wavs]):
        parser.error('Supply all three optional owner inputs.')
    output = ROOT/'local-only/research/installed-melee-audio'
    output.mkdir(parents=True, exist_ok=True)
    game = (args.previous_audio or ROOT/'ios/App/NativeGameAudio.swift').read_text()
    controller = (args.previous_controller or ROOT/'ios/App/NativeGameViewController.swift').read_text()
    names = ['NativeOriginalVehicleSFX.swift','NativeOriginalFootSFX.swift','NativeFootstepAudio.swift','NativeInstalledWalkResume.swift']
    source = '\n'.join((ROOT/'ios/App'/n).read_text() for n in names)
    helpers=['native-installer/swift/NativeOriginalZoneInitialization.swift']
    source += '\n'+'\n'.join((ROOT/n).read_text() for n in helpers)
    source += '\n' + declaration((ROOT/'ios/App/NativeShotAudioPlan.swift').read_text(),'struct NativeMinigunAudioTask {')
    source += '\n' + Path(__file__).with_suffix('.swift').read_text()
    nested = '\n'.join(declaration(game, '    private struct '+n).replace('private struct','struct',1)
                       for n in ['StreamSound','Footsteps','Sample'])
    nested += '\n' + declaration(game, '    enum Pickup:')
    methods = '\n'.join(declaration(game, '    func '+n)
                        for n in ['useInstalledSounds(', 'swing(', 'meleeHit(', 'pickup(', 'acceptedMinigunShot(', 'updateMinigunAudio(', 'cancelMinigunAudio(', 'stream('])
    source = source.replace('// ACTUAL_AUDIO_TYPES', nested).replace('// ACTUAL_AUDIO_METHODS', methods)
    hit = declaration(controller, '    private func consumeFootMeleeHit(').replace('private func','func',1)
    start = controller.index('        renderer?.onMeleeSwing = ')
    swing = controller[start:controller.index('\n',start)]
    source = source.replace('// ACTUAL_HIT_METHOD', hit).replace('// ACTUAL_SWING_BRIDGE', swing)
    bridges='\n'.join(declaration(controller,'    private func '+n).replace('private func','func',1)
                      for n in ['collectOfflineWeaponPickup(', 'collectOfflineGoodie('])
    if 'private var currentOfflineVitals:' in controller:
        bridges += '\n' + declaration(controller, '    private var currentOfflineVitals:').replace('private var', 'var', 1)
    source=source.replace('// ACTUAL_PICKUP_BRIDGES',bridges)
    paths = ['ios/App/'+n for n in names] + helpers + ['ios/App/NativeGameAudio.swift','ios/App/NativeGameViewController.swift','ios/App/NativeShotAudioPlan.swift']
    held = {n:hashlib.sha256((ROOT/n).read_bytes()).hexdigest() for n in paths}
    payload_digest = None
    with tempfile.TemporaryDirectory(dir=output) as temporary:
        work=Path(temporary);(work/'main.swift').write_text(source)
        subprocess.run(['xcrun','swiftc','-j','1','-module-cache-path',str(output/'modules'),
                        str(work/'main.swift'),'-o',str(work/'check')],check=True,timeout=180)
        command=[str(work/'check'),str(work)]
        if args.owned_audio:
            command += [str(args.owned_audio.resolve(strict=True)),str(args.reference_manifest.resolve(strict=True)),str(args.reference_wavs.resolve(strict=True))]
        subprocess.run(command,check=True,timeout=90)
        if args.owned_audio:
            payload=(work/'owned-sounds.bin').read_bytes()
            payload_digest=hashlib.sha256(payload).hexdigest()
            target=output/('owned-sounds-'+payload_digest+'.bin')
            if target.exists(): assert target.read_bytes()==payload
            else: target.write_bytes(payload)
    assert all(hashlib.sha256((ROOT/n).read_bytes()).hexdigest()==digest for n,digest in held.items())
    (output/'proof.json').write_text(json.dumps(dict(passed=True,sourceSHA256=held,
        ownedDataUsed=bool(args.owned_audio),ownedPayloadSHA256=payload_digest,historicalControl=bool(args.previous_audio or args.previous_controller),audioOutputDeviceUsed=False,
        scope='Actual conversion/upgrade, installed routing and controller dispatch; retail mix/timing and hardware listening remain separate'),indent=2)+'\n')

if __name__ == '__main__': main()
