#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Focused original fighter-axis gate; independently authored analytic controls."""
from pathlib import Path
import hashlib,json,os,subprocess,time
ROOT=Path(__file__).resolve().parents[2]

def main():
    os.setpriority(os.PRIO_PROCESS,0,15)
    paths=[ROOT/'ios/App/NativeFootLocomotion.swift',Path(__file__).with_suffix('.swift'),Path(__file__).resolve()]
    frozen={str(p):hashlib.sha256(p.read_bytes()).hexdigest()for p in paths}
    world=(ROOT/'ios/App/NativeWorldRenderer.swift').read_text()
    assert world.count('control.originalFightingMovement=usesClassicPlayerMovement')==1
    out=ROOT/'local-only/research/fighter-control'/str(time.time_ns());out.mkdir(parents=True)
    main=out/'main.swift';main.write_text(paths[0].read_text()+'\n'+paths[1].read_text())
    compile=subprocess.run(['xcrun','swiftc','-Onone','-j','1','-num-threads','1','-module-cache-path',str(out.parent/'modules'),str(main),'-o',str(out/'verify')],capture_output=True,text=True,timeout=120)
    (out/'compile.log').write_text(compile.stdout+compile.stderr);compile.check_returncode()
    result=subprocess.run([str(out/'verify')],capture_output=True,text=True,timeout=30)
    held=all(hashlib.sha256(Path(p).read_bytes()).hexdigest()==h for p,h in frozen.items())
    report=dict(status='PASS'if result.returncode==0 and held else'FAIL',sourceHashes=frozen,sourceHeld=held,output=result.stdout+result.stderr,
        reference='PC PlayerControlFighter movement-axis approach .07 per 50 Hz gameplay tick; reconstructed source reference, not live retail measurement',
        limits=['Guard locomotion only; target selection, fighter task transitions and exact original animation/root travel remain separate gates'])
    (out/'report.json').write_text(json.dumps(report,indent=2)+'\n')
    print(result.stdout+result.stderr);print(out/'report.json');result.check_returncode();assert held
if __name__=='__main__':main()
