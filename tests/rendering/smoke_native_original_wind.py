#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Check actual weather sampling and transitions against an independent oracle.

Optional original tables/executable stay owner-local. CI uses authored tables.
No retail timing, renderer, sound or hardware acceptance is inferred.
"""
import argparse
import hashlib
import json
import math
from pathlib import Path
import subprocess
import tempfile

ROOT=Path(__file__).resolve().parents[2]


def sample(ms, strength, gusts, directions):
    wind=min(strength,1)
    def lerp(values, index, fraction):
        i=index%16
        return values[i]*(1-fraction)+values[(i+1)%16]*fraction
    slow=int(ms//1024)
    blend=(1-math.cos((ms%1024)/1024*math.pi))/2
    xyz=[wind*.7+lerp(gusts,slow,blend)*wind*.4,
         wind*.7+lerp(gusts,slow+3,blend)*wind*.4,
         lerp(gusts,slow+6,blend)*wind*.2]
    if wind>.5:
        extra=(wind-.5)*.4
        for axis, offset in enumerate([0,3,6]):xyz[axis]+=lerp(gusts,int(ms//256)+offset,(ms%256)/256)*extra
    factor=lerp(directions,int(ms//2048),(1-math.cos((ms%2048)/2048*math.pi))/2)
    return [v*factor for v in xyz]


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--tables',type=Path)
    parser.add_argument('--executable',type=Path)
    args=parser.parse_args()
    assert not args.executable or args.tables, 'Owner executable checks require its owner-derived tables.'
    data=json.loads(args.tables.read_text()) if args.tables else dict(
        wind=[i/15 for i in range(23)],gusts=[math.sin(i)*.6 for i in range(16)],directions=[math.cos(i/3) for i in range(16)])
    assert len(data['wind'])==23 and len(data['gusts'])==len(data['directions'])==16
    times=[0.,.01,255.999,256.,1023.999,1024.,2047.999,2048.,16383.999,16384.,32767.999,32768.,1234567.89]
    cases=[dict(time=ms,strength=strength,expected=sample(ms,strength,data['gusts'],data['directions']))
           for strength in [*data['wind'],0.,.5,.50001,1.,2.] for ms in times]
    output=ROOT/'local-only/research/original-wind'
    output.mkdir(parents=True,exist_ok=True)
    with tempfile.TemporaryDirectory(dir=output,prefix='checks-') as name:
        work=Path(name)
        (work/'cases.json').write_text(json.dumps(dict(tables=data,cases=cases)))
        sources=[ROOT/'ios/App/NativeWeatherParticles.swift',ROOT/'native-installer/swift/NativeOriginalWeatherTables.swift',Path(__file__).with_suffix('.swift')]
        before={p:p.read_bytes() for p in sources}
        frozen=[]
        for p,raw in before.items():
            target=work/p.name;target.write_bytes(raw);frozen.append(str(target))
        compiled=subprocess.run(['xcrun','swiftc','-parse-as-library','-j','1','-num-threads','1','-module-cache-path',str(output/'modules'),*frozen,'-o',str(work/'check')],capture_output=True,text=True)
        (output/'compile.log').write_text(compiled.stdout+compiled.stderr)
        if compiled.returncode:print(compiled.stderr);compiled.check_returncode()
        command=[str(work/'check'),str(work/'cases.json')]
        if args.executable:command.append(str(args.executable))
        result=subprocess.run(command,capture_output=True,text=True)
        held=all(p.read_bytes()==raw for p,raw in before.items())
        report=dict(status='PASS' if result.returncode==0 and held else 'FAIL',sourceUnchanged=held,
            ownerTables=bool(args.tables),ownerExecutable=bool(args.executable),reference='https://github.com/gta-reversed/gta-reversed/blob/7beed6d04dc4a113dcce06e096c1d432882896de/source/game_sa/Weather.cpp',
            hashes={str(p.relative_to(ROOT)):hashlib.sha256(raw).hexdigest() for p,raw in before.items()},
            ownerHashes={str(p):hashlib.sha256(p.read_bytes()).hexdigest() for p in [args.tables,args.executable] if p},
            output=result.stdout+result.stderr,limitations=['Actual production weather class and owner-data reader; network transport, particle quad carrier and weather audio are explicit inactive edges.',
            'No sound playback, render, physical-device, direct retail phase/timing or 1:1 claim.'])
        (output/('owner-report.json' if args.tables else 'authored-report.json')).write_text(json.dumps(report,indent=2)+'\n')
        print(result.stdout+result.stderr,end='');result.check_returncode();assert held


if __name__=='__main__':main()
