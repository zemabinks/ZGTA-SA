#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Exercise a running stock SA-MP Windows server through two macOS native transport clients.

Start the owner-supplied server with bind 127.0.0.1, announce 0, rcon 0,
query 0, chatlogging 1, gamemode0 bare 1 and no plugins or filterscripts. For DL use
useartwork 0. Build the local bridge using build_samp_transport.py --platform host.

    python3 tests/network/smoke_samp_standalone.py --server-dir PATH

The test identifies the server edition from the executable and verifies the
original stock game mode. Only the test clients are started or stopped.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import platform
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]
SOURCE = ('NativeSAMPProtocol', 'NativeSAMPGameplayCommands', 'NativeSAMPCombatSync',
          'NativeSAMPClient', 'ServerAddress', 'NativeConnectionRecovery',
          'NativeInventoryPrediction', 'NativeOriginalWorldArsenal', 'NativeWeaponState')
SERVER_IMAGES = {
    '62f846ce73ec301125c2eb896cf24ce6a5d02c0be6e897cdd358bc84287fe320': '037',
    '96e3a6a41c8e84adfd633a5292ca2a8c3fd474ded022d85e79796f86caab6a4a': 'dl',
}
BARE_MODE = 'b1f37bd4ebef013d53789c7d82e81ddd1afd3ffeeaef2ea2194278ac9832d651'

def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()

def match_server(folder):
    profile = SERVER_IMAGES.get(digest(folder / 'samp-server.exe'))
    if profile is None or digest(folder / 'gamemodes/bare.amx') != BARE_MODE:
        raise ValueError('Expected the stock 0.3.7-R2-2-1 or 0.3.DL-R1 Windows server and its bare.amx.')
    config = {}
    for line in (folder / 'server.cfg').read_text(encoding='latin-1').splitlines():
        pieces = line.split(None, 1)
        if len(pieces) == 2 and not line.lstrip().startswith(('#','//')):
            config[pieces[0].lower()] = pieces[1].strip()
    expected = {'bind':'127.0.0.1', 'announce':'0', 'rcon':'0', 'query':'0', 'chatlogging':'1', 'gamemode0':'bare 1'}
    if profile=='dl':
        expected['useartwork']='0'
    if any(config.get(k)!=v for k,v in expected.items()) or any(config.get(k) for k in ('plugins','filterscripts')):
        raise ValueError('Use the isolated loopback server configuration in the test description.')
    port=int(config['port'])
    if not 0 < port <= 65535:
        raise ValueError('Invalid loopback port.')
    return profile,port,config.get('password', '')

def main():
    parser=argparse.ArgumentParser(description=__doc__,formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('--server-dir',type=Path,required=True,help='Directory of the already running stock server')
    parser.add_argument('--bridge-dir', type=Path, default=ROOT/'local-only/native-samp', help='Local output of build_samp_transport.py')
    args=parser.parse_args()
    folder=args.server_dir.resolve()
    profile,port,password=match_server(folder)
    if platform.system()!='Darwin':
        parser.error('This fixture uses the macOS native transport archive.')
    bridge=args.bridge_dir.resolve()/('macos-'+platform.machine())/'libzgtasa_samp.a'
    if not bridge.is_file():
        parser.error('Run python3 build_samp_transport.py --platform host to prepare the host bridge.')
    output=ROOT/'local-only/research/samp-standalone'
    output.mkdir(parents=True,exist_ok=True)
    work=Path(tempfile.mkdtemp(prefix=profile+'-',dir=output))
    compiler_env=dict(os.environ,TMPDIR=str(work))
    fixture=Path(__file__).with_suffix('.swift')
    sources=[ROOT/'ios/App'/(name+'.swift') for name in SOURCE]
    public_headers=sorted((ROOT/'native-samp/include').glob('*'))
    provenance=[digest(f) for f in [*sources,fixture,bridge,Path(__file__),*public_headers] if f.is_file()]
    provenance.append(subprocess.check_output(['xcrun','swiftc','--version'],text=True,env=compiler_env))
    executable=output/('pair-'+hashlib.sha256(''.join(provenance).encode()).hexdigest())
    if not executable.is_file():
        shutil.copyfile(fixture,work/'main.swift')
        subprocess.run(['xcrun','swiftc','-Onone','-j','1','-whole-module-optimization','-num-threads','1',
                        '-module-cache-path',str(output/'modules'),'-I',str(ROOT/'native-samp/include'),
                        *map(str,sources),str(work/'main.swift'),str(bridge),'-lresolv','-framework','CoreFoundation',
                        '-framework','Security','-o',str(work/'pair')],check=True,timeout=180,env=compiler_env)
        os.replace(work/'pair',executable)
    log=folder/'server_log.txt'
    with log.open('rb') as serverlog:
        serverlog.seek(0,2)
        offset=serverlog.tell()
        serverlog.seek(max(0,offset-65536))
        if b'Bare Script' not in serverlog.read(65536):
            raise RuntimeError('Expected the running stock Bare Script game mode.')
        with (work/'native.log').open('w') as record:
            completed=subprocess.run([str(executable),profile,str(port)],input=password.encode('utf-8')+b'\n',stdout=record,stderr=record,timeout=52)
        completed.check_returncode()
        serverlog.seek(offset)
        messages=serverlog.read(65536).decode('latin-1')
    confirmations=('[chat] [QAWalker]: normal walking test','[chat] [QAObserver]: observer confirms')
    if not all(text in messages for text in confirmations):
        raise RuntimeError('The server did not record both ordinary chat messages. Enable chatlogging 1 in server.cfg.')
    if '[join] QAControl ' in messages:
        raise RuntimeError('The stock server admitted the known-invalid control.')
    lines=(work/'native.log').read_text().splitlines()
    summary=next(line for line in lines if line.startswith('summary '))
    report=dict(profile=profile,clientScope='two macOS native transport instances',serverImage=digest(folder/'samp-server.exe'),
                modeImage=BARE_MODE,passwordProtected=bool(password),clientSource=digest(fixture),hostBridge=digest(bridge),observations=summary)
    (work/'result.json').write_text(json.dumps(report,indent=2)+'\n')
    print(summary)
    print(work/'result.json')

if __name__=='__main__':
    main()
