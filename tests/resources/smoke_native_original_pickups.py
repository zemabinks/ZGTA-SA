#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Independently authored SCM fixtures through the production native decoder."""
from pathlib import Path
import base64,json,struct,subprocess,sys,tempfile
ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT))
from tests.resources.test_zone_initialization import script,command,number,NAME,RESET,SET,STOP,ZONE
from tests.resources.test_population_tables import cycle,groups

def point(value): return b'\x06'+struct.pack('<f',value)
def pickup(model=336,kind=15,x=1.25,opcode=0x213):
    args=[number(model),number(kind,4)]
    if opcode & 0x7fff == 0x32b:args.append(number(7))
    return command(opcode,*args,point(x),point(-3.5),point(7.75),b'\x02\0\0')

def main():
    models=[321,322,323,324,325,326,331,333,334,335,336,337,338,339,341]
    rows=[]
    def case(name,body,expected=None,ammo=None,raw=None):
        rows.append(dict(name=name,data=base64.b64encode(raw if raw is not None else script(RESET+SET+body+STOP)[0]).decode(),models=expected,ammo=ammo))
    case('all melee models and firearm with ammo',b''.join(pickup(m)for m in models)+pickup(346,opcode=0x32b),models+[346],[1]*15+[7])
    case('unrelated model, nonweapon type and no implicit firearm ammo',pickup(999)+pickup(kind=2)+pickup(346),[],[])
    case('variable coordinates excluded',pickup().replace(point(1.25),b'\x02\0\0',1),[],[])
    case('nonfinite coordinates',pickup(x=float('nan')))
    case('out of world bounds',pickup(x=4097))
    case('negated constructor',pickup(opcode=0x8213))
    case('negated ammo constructor',pickup(346,opcode=0x832b))
    case('declaration count bound',pickup()*1025)
    body=RESET+SET
    destination=len(NAME)+len(body)+7+len(pickup())
    conditional=body+command(0x4d,number(-destination))+pickup()+STOP
    case('conditional pickup not universal',b'',[],[],raw=script(conditional)[0])
    valid=script(RESET+SET+pickup()+STOP)[0]
    case('truncated operand',b'',raw=valid[:-4])
    folder=ROOT/'local-only/research/original-pickup-tests';folder.mkdir(parents=True,exist_ok=True)
    with tempfile.TemporaryDirectory(dir=folder)as work:
        work=Path(work);(work/'cases.json').write_text(json.dumps(rows))
        data=work/'data';(data/'script').mkdir(parents=True)
        for name,value in {'pedgrp.dat':groups(57),'cargrp.dat':groups(34),'popcycle.dat':cycle(),'info.zon':ZONE,'map.zon':ZONE.replace('synth, 0,','synth, 3,')}.items():(data/name).write_text(value)
        (data/'script/main.scm').write_bytes(valid)
        source=ROOT/'native-installer/swift/NativeOriginalZoneInitialization.swift'
        (work/'main.swift').write_bytes(Path(__file__).with_suffix('.swift').read_bytes())
        subprocess.run(['xcrun','swiftc','-j','1','-module-cache-path',str(folder/'modules'),str(source),str(work/'main.swift'),'-o',str(work/'check')],check=True,cwd=ROOT)
        subprocess.run([str(work/'check'),str(work)],check=True)

if __name__=='__main__':main()
