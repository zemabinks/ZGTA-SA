#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Compile once, then test209 on an explicitly owned loopback fixture server.

Run smoke_samp_unoccupied.pwn on that server first. This runner never downloads
server software or starts Docker. --compile-only prepares without claiming a join.
"""
import argparse
import hashlib
import ipaddress
import json
from pathlib import Path
import platform
import subprocess
import sys

ROOT=Path(__file__).resolve().parents[2]
if str(ROOT) not in sys.path:sys.path.insert(0,str(ROOT))
from tests.network.smoke_samp_controls import NAMES


def sha(path):return hashlib.sha256(path.read_bytes()).hexdigest()


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--profile',choices=['037','dl'],default='037')
    parser.add_argument('--address',default='127.0.0.1:17777')
    parser.add_argument('--compile-only',action='store_true')
    args=parser.parse_args()
    host,port=args.address.rsplit(':',1)
    assert ipaddress.ip_address(host).is_loopback and 1<=int(port)<=65535,'Use an owned loopback fixture'
    out=ROOT/'local-only/research/samp-unoccupied';out.mkdir(parents=True,exist_ok=True)
    sources=[ROOT/'ios/App'/(n+'.swift') for n in NAMES]
    actor=ROOT/'ios/App/NativeActorAnimation.swift'
    test=Path(__file__).with_suffix('.swift')
    library=ROOT/'local-only/native-samp'/('macos-'+platform.machine())/'libzgtasa_samp.a'
    assert library.is_file(),'Build the independent native transport first'
    inputs={str(p.relative_to(ROOT)):sha(p) for p in [*sources,actor,test,library]}
    key=hashlib.sha256(json.dumps(inputs,sort_keys=True).encode()).hexdigest()
    work=out/('binary-'+key[:16]);exe=work/'verify';receipt=work/'compiled.json'
    reused=False
    if receipt.is_file() and exe.is_file():
        prior=json.loads(receipt.read_text())
        reused=prior['inputs']==inputs and sha(exe)==prior['binarySHA256']
    if not reused:
        work.mkdir(exist_ok=True)
        body=actor.read_text();motion=work/'PedestrianMotion.swift'
        motion.write_text('import Foundation\nimport simd\n'+body[body.index('struct NativePedestrianMotion {'):body.index('struct NativeWeaponAnimation {')])
        entry=work/'main.swift';entry.write_bytes(test.read_bytes())
        command=['xcrun','swiftc','-Onone','-j','1','-num-threads','1','-module-cache-path',str(ROOT/'local-only/swift-modules'),
                 '-I',str(ROOT/'native-samp/include'),*map(str,sources),str(motion),str(entry),str(library),
                 '-lresolv','-framework','CoreFoundation','-framework','Security','-o',str(exe)]
        with (work/'compile.log').open('w') as log:
            built=subprocess.run(command,stdout=log,stderr=subprocess.STDOUT,timeout=300)
        if built.returncode:print((work/'compile.log').read_text()[-7000:]);built.check_returncode()
        assert all(sha(ROOT/name)==value for name,value in inputs.items()),'Source changed during compile'
        receipt.write_text(json.dumps(dict(inputs=inputs,binarySHA256=sha(exe),command=command),indent=2)+'\n')
    if args.compile_only:
        print('PREPARED',exe,'reused' if reused else 'compiled','no server acceptance inferred')
        return
    result=out/(args.profile+'-result.json')
    if result.exists():result.rename(out/(args.profile+'-previous-result.json'))
    run=subprocess.run([str(exe),args.profile,args.address,str(result)],capture_output=True,text=True,timeout=120)
    (out/(args.profile+'-client.log')).write_text(run.stdout+run.stderr)
    print(run.stdout+run.stderr,end='');run.check_returncode()
    row=json.loads(result.read_text());row['binarySHA256']=sha(exe);row['compiledInputs']=inputs
    row['testFixtureSHA256']=sha(Path(__file__).with_suffix('.pwn'))
    result.write_text(json.dumps(row,indent=2)+'\n')


if __name__=='__main__':main()
