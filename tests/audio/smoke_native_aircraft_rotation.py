#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Actual Rapier aircraft -> audio snapshot -> complete local voice planner.

Optional original Dodo files stay private. No audio output or server is opened.
"""
from pathlib import Path
import argparse,hashlib,json,os,subprocess,sys,time
ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT))
from tests.vehicles.smoke_native_parked_phase import NAMES
from tests.audio.smoke_native_traffic_audio import declaration

def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('--library',type=Path,required=True)
    p.add_argument('--owned-vehicle',type=Path)
    p.add_argument('--audio-source',type=Path)
    a=p.parse_args();os.nice(12)
    out=ROOT/'local-only/research/aircraft-rotation'/str(time.time_ns());out.mkdir(parents=True)
    paths=['ios/App/'+n+'.swift'for n in NAMES]+['ios/App/NativeVehicleAudioDynamics.swift',
        'ios/App/NativeOriginalCarPhysics.swift','ios/App/NativeRenderWareDFF.swift','ios/App/NativeRenderWareCollision.swift',
        'native-installer/swift/NativeOriginalVehicleHandling.swift','ios/App/NativeOriginalPathQuery.swift',
        'native-installer/swift/NativeOriginalZoneInitialization.swift','tests/audio/smoke_native_aircraft_rotation.swift']
    frozen={n:(ROOT/n).read_bytes()for n in paths}
    audio_path=a.audio_source or ROOT/'ios/App/NativeGameAudio.swift'
    game=audio_path.read_bytes()
    method=declaration(game.decode(),'    func updateVehicle(')
    files=[]
    for n,b in frozen.items():
        dst=out/Path(n).name
        if n.endswith('smoke_native_aircraft_rotation.swift'):b=b.replace(b'    // ACTUAL_LOCAL_AUDIO_CONSUMER',method.encode())
        dst.write_bytes(b);files.append(str(dst))
    library=a.library.resolve(strict=True)
    command=['xcrun','swiftc','-parse-as-library','-whole-module-optimization','-Onone','-j','1','-num-threads','1','-module-cache-path',str(out.parent/'modules'),
        '-I',str(ROOT/'native-physics/include'),*files,str(library),'-framework','CoreFoundation','-framework','Security','-o',str(out/'verify')]
    env=dict(os.environ,TMPDIR=str(out)+'/')
    with(out/'compile.log').open('w')as f:subprocess.run(command,stdout=f,stderr=subprocess.STDOUT,check=True,env=env)
    command=[str(out/'verify')]+([str(a.owned_vehicle.resolve(strict=True))]if a.owned_vehicle else[])
    result=subprocess.run(command,capture_output=True,text=True,env=env)
    (out/'run.log').write_text(result.stdout+result.stderr)
    unchanged=all((ROOT/n).read_bytes()==b for n,b in frozen.items()) and audio_path.read_bytes()==game
    report=dict(status='PASS'if result.returncode==0 and unchanged else'FAIL',exitCode=result.returncode,output=result.stdout+result.stderr,
        sourceUnchanged=unchanged,sourceHashes={n:hashlib.sha256(b).hexdigest()for n,b in frozen.items()},
        audioSHA256=hashlib.sha256(game).hexdigest(),librarySHA256=hashlib.sha256(library.read_bytes()).hexdigest(),
        originalVehicleUsed=bool(a.owned_vehicle),limits=['Actual force owner, Rapier body, snapshots and complete local consumer; inert voice/preload backend.',
        'Optional owned Dodo uses actual original handling/geometry. No phone, waveform playback, acoustic capture or matched retail acceptance.'])
    (out/'report.json').write_text(json.dumps(report,indent=2)+'\n');print(str(out),flush=True);print(result.stdout+result.stderr,end='')
    result.check_returncode();assert unchanged
if __name__=='__main__':main()
