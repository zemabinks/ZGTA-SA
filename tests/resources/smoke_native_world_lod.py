#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Far/detail grouping; optional independent archived-browser runtime reference."""
from pathlib import Path
import argparse, hashlib, json, os, subprocess, time

ROOT=Path(__file__).resolve().parents[2]

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--reference',type=Path)
    args=parser.parse_args();os.setpriority(os.PRIO_PROCESS,0,15)
    out=ROOT/'local-only/research/world-lod';out.mkdir(parents=True,exist_ok=True)
    work=out/str(time.time_ns());work.mkdir()
    paths=[ROOT/'ios/App/NativeWorldLOD.swift',ROOT/'tests/resources/smoke_native_world_lod.swift',Path(__file__).resolve()]
    if args.reference:paths += [args.reference.resolve(),ROOT/'local-only/site/game/world/index.json']
    sha=lambda p:hashlib.sha256(p.read_bytes()).hexdigest()
    frozen={str(p):sha(p)for p in paths};report={'status':'RUNNING','inputs':frozen,'startedAt':time.time()}
    try:
        command=['xcrun','swiftc','-parse-as-library','-j','1','-num-threads','1',str(paths[0]),str(paths[1]),'-o',str(work/'verify')]
        r=subprocess.run(command,capture_output=True,text=True,timeout=120);(work/'compile.log').write_text(r.stdout+r.stderr)
        report['compileExit']=r.returncode;assert r.returncode==0,'Compilation failure is not a gameplay difference'
        command=[str(work/'verify')]+([str(args.reference.resolve()),str(paths[-1])]if args.reference else [])
        r=subprocess.run(command,capture_output=True,text=True,timeout=30);(work/'runtime.log').write_text(r.stdout+r.stderr)
        report.update(runtimeExit=r.returncode,output=r.stdout);assert r.returncode==0
        report['status']='PASS'
    finally:
        report.update(inputsHeld=all(sha(Path(p))==h for p,h in frozen.items()),completedAt=time.time(),path=str(work))
        (work/'report.json').write_text(json.dumps(report,indent=2)+'\n');(out/'latest.json').write_text(json.dumps(report,indent=2)+'\n')
    assert report['inputsHeld'];print(report['output'],end='')

if __name__=='__main__':main()
