#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Actual locomotion/frame clock schedule regression; optional local replay data."""
import argparse,hashlib,json,subprocess,tempfile
from pathlib import Path
ROOT=Path(__file__).resolve().parents[2]

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--source',type=Path,default=ROOT/'ios/App/NativeFootLocomotion.swift')
    parser.add_argument('--negative-source',type=Path)
    parser.add_argument('--reference',type=Path,help='Private controlled original-clause numeric replay; never bundled.')
    parser.add_argument('--out',type=Path,default=ROOT/'local-only/research/ground-momentum-591')
    args=parser.parse_args();out=args.out.resolve()
    if not out.is_relative_to(ROOT/'local-only'):raise SystemExit('Keep output local-only.')
    out.mkdir(parents=True,exist_ok=True)
    sources=[args.source.resolve(),ROOT/'ios/App/NativeGameInput.swift',Path(__file__).resolve(),ROOT/'tests/vehicles/smoke_native_ground_momentum.swift']
    if args.reference:
        args.reference=args.reference.resolve()
        if args.reference.stat().st_size>256*1024:raise SystemExit('Replay metadata exceeds256KiB.')
        sources.append(args.reference)
    if args.negative_source:sources.append(args.negative_source.resolve())
    digest=lambda p:hashlib.sha256(p.read_bytes()).hexdigest()
    before={str(p):digest(p) for p in sources};rows=[]
    with tempfile.TemporaryDirectory(prefix='verify-',dir=out) as folder:
        work=Path(folder)
        def verify(label,source):
            snapshot=work/'Locomotion.swift';snapshot.write_bytes(source.read_bytes());binary=work/label
            command=['xcrun','swiftc','-O','-j','1','-module-cache-path',str(ROOT/'local-only/swift-modules'),
                str(snapshot),str(sources[1]),str(sources[3]),'-o',str(binary)]
            built=subprocess.run(command,capture_output=True,text=True,timeout=150)
            (out/(label+'-compile.log')).write_text(built.stdout+built.stderr);built.check_returncode()
            ran=subprocess.run([str(binary)]+([str(args.reference)] if args.reference else []),capture_output=True,text=True,timeout=30)
            (out/(label+'-runtime.log')).write_text(ran.stdout+ran.stderr)
            row={'label':label,'exit':ran.returncode,'sourceSHA256':digest(source),'result':json.loads(ran.stdout)};rows.append(row);return row
        if args.negative_source:
            old=verify('historical-negative',args.negative_source.resolve())
            assert old['exit']!=0 and old['result']['failure']=='grounded momentum depends on render schedule',old
        current=verify('current',args.source.resolve());assert current['exit']==0 and current['result']['status']=='PASS',current
    assert before=={str(p):digest(p) for p in sources},'Source or replay changed during test.'
    report={'status':'PASS','sourceUnchanged':True,'sourceHashes':before,'results':rows,
            'scope':'Actual native foot momentum and production frame clock; authored schedule tests and optional exact archived-clause numeric replay. No collision, rendering, retail or hardware qualification.'}
    (out/'report.json').write_text(json.dumps(report,indent=2)+'\n');print(json.dumps(report,indent=2))
if __name__=='__main__':main()
