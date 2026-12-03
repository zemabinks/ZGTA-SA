#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Bounded native data-only PE/audio routing. Optional owner files stay local."""
from pathlib import Path
import argparse, hashlib, json, os, subprocess, tempfile

ROOT = Path(__file__).resolve().parents[2]

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--owned-executable', type=Path)
    parser.add_argument('--owned-audio', type=Path)
    parser.add_argument('--previous-fleet', type=Path, help='Optional owner-local VSFB/VSFC pack for compatibility/upgrade verification')
    args = parser.parse_args()
    if bool(args.owned_executable) != bool(args.owned_audio):
        parser.error('Supply both optional owner inputs.')
    if args.previous_fleet and not args.owned_executable:
        parser.error('--previous-fleet requires the original owner inputs.')
    out = ROOT/'local-only/research/original-audio-routing'
    out.mkdir(parents=True, exist_ok=True)
    names = ['ios/App/NativeOriginalVehicleSFX.swift', 'tests/audio/smoke_original_audio_routing.swift', 'tests/audio/smoke_original_audio_routing.py', 'ios/App/NativeGameAudio.swift', 'ios/App/NativeVehicleAudioDynamics.swift']
    frozen = {n: (ROOT/n).read_bytes() for n in names}
    env = dict(os.environ, TMPDIR=str(out)+'/')
    with tempfile.TemporaryDirectory(dir=out, prefix='gate-') as name:
        work = Path(name)
        for n in names[:2]: (work/Path(n).name).write_bytes(frozen[n])
        audio = frozen[names[3]].decode()
        start = audio.index('            for (model,route) in vehicle.roadVoices {')
        end = audio.index('            for (model, bank) in NativeOriginalVehicleSFX.propellerBanks {', start)
        branch = audio[start:end]
        witness = '''import Foundation
enum InstalledRouteWitness {
 static func profiles(_ vehicle: NativeOriginalVehicleSFX.Library) -> [String:[NSNumber]] {
  var road: [String:[NSNumber]] = [:]
  var trains: [String:[NSNumber]] = [:]
''' + branch + '''
  return road
 }
 static func trainProfiles(_ vehicle: NativeOriginalVehicleSFX.Library) -> [String:[NSNumber]] {
  var road: [String:[NSNumber]] = [:]
  var trains: [String:[NSNumber]] = [:]
'''+branch+'''
  return trains
 }
}
'''
        (work/'InstalledRouteWitness.swift').write_text(witness)
        (work/'NativeVehicleAudioDynamics.swift').write_bytes(frozen[names[4]])
        command = ['xcrun','swiftc','-parse-as-library','-j','1','-num-threads','1','-module-cache-path',str(out/'modules'),
                   *[str(work/Path(n).name) for n in names[:2]],str(work/'InstalledRouteWitness.swift'),str(work/'NativeVehicleAudioDynamics.swift'),'-o',str(work/'verify')]
        result = subprocess.run(command, capture_output=True, text=True, env=env)
        (out/'compile.log').write_text(result.stdout+result.stderr)
        if result.returncode: print(result.stderr);result.check_returncode()
        command = [str(work/'verify')]
        if args.owned_executable: command += [str(args.owned_executable),str(args.owned_audio),str(work/'owned-fleet.bin')]
        if args.previous_fleet: command.append(str(args.previous_fleet))
        result = subprocess.run(command, capture_output=True, text=True, env=env)
        payload = work/'owned-fleet.bin'
        payload_hash = hashlib.sha256(payload.read_bytes()).hexdigest() if payload.exists() else None
        if payload_hash:
            destination = out/('owned-fleet-'+payload_hash+'.bin')
            if destination.exists(): assert destination.read_bytes() == payload.read_bytes()
            else: payload.rename(destination)
        unchanged = all((ROOT/n).read_bytes() == data for n,data in frozen.items())
        report = dict(status='PASS' if result.returncode == 0 and unchanged else 'FAIL',sourceUnchanged=unchanged,
            sourceHashes={n:hashlib.sha256(data).hexdigest() for n,data in frozen.items()},output=result.stdout+result.stderr,
            ownedInputUsed=bool(args.owned_executable),privatePayloadSHA256=payload_hash,
            limits=['Actual native parser/converter with authored malformed files and optional owned original data.',
                    'Does not execute the PC image or establish retail audio mixing, timing or physical phone acceptance.'])
        reports = out/'reports'
        reports.mkdir(exist_ok=True)
        identity = hashlib.sha256(json.dumps(report['sourceHashes'],sort_keys=True).encode()).hexdigest()
        scope = 'owned' if args.owned_executable else 'authored'
        record = json.dumps(report,indent=2)+'\n'
        (reports/(scope+'-'+identity+'.json')).write_text(record)
        (out/('report-'+scope+'.json')).write_text(record)
        (out/'report.json').write_text(record)
        print(report['output'],end='');result.check_returncode();assert unchanged

if __name__ == '__main__': main()
