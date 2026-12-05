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
def hospital(x=1.25,y=-3.5,z=1,heading=90,progress=0,opcode=0x16c):
    return command(opcode,point(x),point(y),point(z),point(heading),number(progress,4))
def pickup(model=336,kind=15,x=1.25,opcode=0x213):
    args=[number(model),number(kind,4)]
    if opcode & 0x7fff == 0x32b:args.append(number(7))
    return command(opcode,*args,point(x),point(-3.5),point(7.75),b'\x02\0\0')

def with_objects(body,names):
    initial=NAME+body
    main=command(0x3a4,b'\x09MAIN\0\0\0\0')+STOP
    objects=struct.pack('<I',len(names))+b''.join(name.ljust(24,b'\0') for name in names)
    begin=68+len(objects)+len(main)
    result=bytearray()
    for kind in (ord('s'),0,1,2,3,4):
        payload=objects if kind==0 else struct.pack('<IIHHII',begin,len(initial),1,0,0,begin) if kind==1 else b''
        result+=b'\x02\0\x01'+struct.pack('<I',len(result)+8+len(payload))+bytes([kind])+payload
    return bytes(result)+main+initial

def main():
    models=[321,322,323,324,325,326,331,333,334,335,336,337,338,339,341]
    rows=[]
    def case(name,body,expected=None,ammo=None,raw=None,goodies=None,hospitals=0,police_stations=0):
        rows.append(dict(name=name,data=base64.b64encode(raw if raw is not None else script(RESET+SET+body+STOP)[0]).decode(),models=expected,ammo=ammo,goodies=goodies or [],hospitals=hospitals,policeStations=police_stations))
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
    case('hospitals preserve all literal declarations',hospital()*10,[],[],hospitals=10)
    police = hospital(opcode=0x16d)
    case('police declarations remain separate from hospitals',hospital()+police*10,[],[],hospitals=1,police_stations=10)
    case('police restart count bound',police*11)
    case('negated police command',hospital(opcode=0x816d))
    case('invalid police restart progress',hospital(progress=3,opcode=0x16d))
    case('conditional police restart omitted',b'',[],[],raw=script(body+command(0x4d,number(-(len(NAME)+len(body)+7+len(police))))+police+STOP)[0])
    case('hospital count bound',hospital()*11)
    case('hospital angle must be finite',hospital(heading=float('inf')))
    case('negated hospital command',hospital(opcode=0x816c))
    case('variable hospital coordinate',hospital().replace(point(1.25),b'\x02\0\0',1),[],[])
    case('conditional hospital omitted',b'',[],[],raw=script(body+command(0x4d,number(-(len(NAME)+len(body)+7+len(hospital()))))+hospital()+STOP)[0])
    valid=script(RESET+SET+pickup()+STOP)[0]
    case('truncated operand',b'',raw=valid[:-4])
    case('literal health and armour',pickup(1240)+pickup(1242),[],[],goodies=['health','armour'])
    names=[b'',b'BODYARMOUR',b'HEALTH',b'OTHER']
    symbolic=with_objects(RESET+SET+pickup(-1)+pickup(-2)+pickup(-3)+STOP,names)
    case('symbolic table names, unsupported name skipped',b'',[],[],raw=symbolic,goodies=['armour','health'])
    case('swapped symbolic table',b'',[],[],raw=with_objects(RESET+SET+pickup(-1)+pickup(-2)+STOP,[b'',b'HEALTH',b'BODYARMOUR']),goodies=['health','armour'])
    case('symbolic index outside table',b'',raw=with_objects(RESET+SET+pickup(-4)+STOP,names))
    case('unterminated symbolic name',b'',raw=with_objects(RESET+SET+pickup(-1)+STOP,[b'',b'A'*24]))
    case('symbolic name has trailing data',b'',raw=with_objects(RESET+SET+pickup(-1)+STOP,[b'',b'BODYARMOUR\0X']))
    broken=bytearray(symbolic);objectStart=struct.unpack_from('<I',broken,3)[0];struct.pack_into('<I',broken,objectStart+8,5)
    case('symbolic count differs from chunk extent',b'',raw=bytes(broken))
    case('nonstreet symbolic pickup stays excluded',b'',[],[],raw=with_objects(RESET+SET+pickup(-1,kind=3)+STOP,names))
    conditional=RESET+SET+command(0x4d,number(-destination))+pickup(1242)+STOP
    case('conditional goodie not universal',b'',[],[],raw=script(conditional)[0])
    folder=ROOT/'local-only/research/original-pickup-tests';folder.mkdir(parents=True,exist_ok=True)
    with tempfile.TemporaryDirectory(dir=folder)as work:
        work=Path(work);(work/'cases.json').write_text(json.dumps(rows))
        data=work/'data';(data/'script').mkdir(parents=True)
        for name,value in {'pedgrp.dat':groups(57),'cargrp.dat':groups(34),'popcycle.dat':cycle(),'info.zon':ZONE,'map.zon':ZONE.replace('synth, 0,','synth, 3,')}.items():(data/name).write_text(value)
        hospitals=hospital(0,0,0,45,0)+hospital(11,0,0,90,1)+hospital(11,0,0,180,2)
        stations=hospital(30,0,0,100,0,opcode=0x16d)+hospital(45,0,0,110,2,opcode=0x16d)
        (data/'script/main.scm').write_bytes(with_objects(RESET+SET+pickup(-1)+pickup(1240)+pickup()+hospitals+stations+STOP,[b'',b'BODYARMOUR']))
        source=ROOT/'native-installer/swift/NativeOriginalZoneInitialization.swift'
        (work/'main.swift').write_bytes(Path(__file__).with_suffix('.swift').read_bytes())
        subprocess.run(['xcrun','swiftc','-j','1','-module-cache-path',str(folder/'modules'),str(source),str(work/'main.swift'),'-o',str(work/'check')],check=True,cwd=ROOT)
        subprocess.run([str(work/'check'),str(work)],check=True)

if __name__=='__main__':main()
