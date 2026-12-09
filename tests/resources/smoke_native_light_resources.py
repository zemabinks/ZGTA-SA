#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Real DFF decoder light metadata; authored CI models, optional private originals."""
import argparse,hashlib,json,math,os,struct,subprocess,sys,time
from pathlib import Path
ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT))
from tests.resources.smoke_native_renderware_dff import synthetic,chunk

def block(kind,body,position=(1.,2.,3.),declared=None):
    return struct.pack('<3fII',*position,kind,len(body) if declared is None else declared)+body

def payload(size=76,bad=False):
    data=struct.pack('<4B4f5B24s24sbB',11,22,33,255,123.,float('nan') if bad else 7.25,.5,1.75,
        3,1,2,97,0x68,b'authored-corona',b'authored-shadow',-3,0x19)
    assert len(data)==75
    return data+(bytes([245]) if size==76 else struct.pack('<bbb2x',-2,5,-100))

def model(effect):
    def replace(data):
        kind,size,version=struct.unpack_from('<III',data);assert len(data)==size+12
        if kind not in (16,26,15):return data
        parts=[];offset=12
        while offset<len(data):
            k,n,_=struct.unpack_from('<III',data,offset);part=data[offset:offset+12+n];assert len(part)==12+n
            if kind==15 and k==3:part=chunk(3,part[12:]+chunk(0x253f2f8,effect))
            else:part=replace(part)
            parts.append(part);offset+=12+n
        return chunk(kind,b''.join(parts),version)
    return replace(synthetic())

def expected(size,index):
    return dict(effectIndex=index,coronaFarClip=123.,pointRange=7.25,coronaSize=.5,shadowSize=1.75,
        flashMode=3,reflection=True,flare=2,shadowStrength=97,flags=0x1968,
        coronaTexture='authored-corona',shadowTexture='authored-shadow',shadowZDistance=-3,
        directionOffset=[0,0,100] if size==76 else [-2,5,-100])

def light(configuration):return dict(position=[1.,2.,3.],color=[11,22,33,255],configuration=configuration)

def original(data):
    lights=[]
    def visit(start):
        kind,size,_=struct.unpack_from('<III',data,start);end=start+12+size;assert end<=len(data)
        if kind==0x253f2f8:
            count,=struct.unpack_from('<I',data,start+12);p=start+16
            assert count<=256
            for index in range(count):
                x,y,z,t,n=struct.unpack_from('<3fII',data,p);p+=20;assert p+n<=end
                if t==0 and n in (76,80):
                    a=struct.unpack_from('<4B4f5B24s24sbB',data,p)
                    names=[b.split(b'\0',1)[0].decode('ascii') or None for b in a[13:15]]
                    c=dict(effectIndex=index,coronaFarClip=a[4],pointRange=a[5],coronaSize=a[6],shadowSize=a[7],
                        flashMode=a[8],reflection=a[9]!=0,flare=a[10],shadowStrength=a[11],flags=a[12]|a[16]<<8,
                        coronaTexture=names[0],shadowTexture=names[1],shadowZDistance=a[15],
                        directionOffset=list(struct.unpack_from('<bbb',data,p+75)) if n==80 else [0,0,100])
                    lights.append(dict(position=[x,y,z],color=list(a[:4]),configuration=c))
                p+=n
            assert p==end
        elif kind in (16,26,15,3):
            p=start+12
            while p<end:
                _,n,_=struct.unpack_from('<III',data,p);assert p+12+n<=end
                visit(p);p+=12+n
            assert p==end
    visit(0)
    return lights

SWIFT=r'''
import Foundation
func report(_ light: NativeRenderWareDFF.Light)->[String:Any] {
 var configuration:Any=NSNull()
 // METADATA
 return ["position":[light.position.x,light.position.y,light.position.z],
         "color":[light.color.x,light.color.y,light.color.z,light.color.w],"configuration":configuration]
}
@main enum LightResourceGate {
 static func main() throws {
  let cases=try JSONSerialization.jsonObject(with:Data(contentsOf:URL(fileURLWithPath:CommandLine.arguments[1]))) as! [[String:Any]]
  var output=[[String:Any]]()
  for item in cases {
   let model=try NativeRenderWareDFF.decode(Data(contentsOf:URL(fileURLWithPath:item["path"] as! String)))
   output.append(["name":item["name"] as! String,"lights":model.geometries.flatMap{$0.lights}.map(report)])
  }
  try JSONSerialization.data(withJSONObject:output,options:[.prettyPrinted,.sortedKeys]).write(to:URL(fileURLWithPath:CommandLine.arguments[2]))
 }
}
'''
METADATA=r'''
 if let p=light.configuration {
  configuration=["effectIndex":p.effectIndex,"coronaFarClip":p.coronaFarClip,"pointRange":p.pointRange,
   "coronaSize":p.coronaSize,"shadowSize":p.shadowSize,"flashMode":p.flashMode,"reflection":p.reflection,
   "flare":p.flare,"shadowStrength":p.shadowStrength,"flags":p.flags,
   "coronaTexture":p.coronaTexture as Any? ?? NSNull(),"shadowTexture":p.shadowTexture as Any? ?? NSNull(),
   "shadowZDistance":p.shadowZDistance,"directionOffset":[p.directionOffset.x,p.directionOffset.y,p.directionOffset.z]] as [String:Any]
 }
'''

def main():
    parser=argparse.ArgumentParser(description=__doc__);parser.add_argument('--original-dir',type=Path);parser.add_argument('--negative-decoder',type=Path);a=parser.parse_args()
    os.setpriority(os.PRIO_PROCESS,0,15)
    out=ROOT/'local-only/research/light-resources'/str(time.time_ns());out.mkdir(parents=True)
    cases=[]
    def add(name,effects,lights):
        f=out/(name+'.dff');f.write_bytes(model(effects));cases.append(dict(name=name,path=str(f),expected=lights))
    add('original-index-and-76-80-padding',struct.pack('<I',4)+block(9,b'ignored')+block(0,payload())+block(5,b'other')+block(0,payload(80)),[light(expected(76,1)),light(expected(80,3))])
    add('bad-optional-float-keeps-legacy-colour',struct.pack('<I',2)+block(0,payload(bad=True))+block(0,payload(80)),[light(None),light(expected(80,1))])
    add('unknown-size-keeps-following-record',struct.pack('<I',2)+block(0,b'X'*75)+block(0,payload()),[light(expected(76,1))])
    add('truncated-effect-does-not-overread',struct.pack('<I',1)+block(0,payload(80)[:-1],declared=80),[])
    originalHashes={}
    if a.original_dir:
        for path in sorted(a.original_dir.glob('*.dff')):
            data=path.read_bytes();cases.append(dict(name=path.name,path=str(path.resolve()),expected=original(data)))
            originalHashes[str(path.resolve())]=hashlib.sha256(data).hexdigest()
        assert originalHashes and any(c['expected']for c in cases[4:]),'No genuine original light records'
    (out/'cases.json').write_text(json.dumps(cases,allow_nan=False))
    decoder=a.negative_decoder or ROOT/'ios/App/NativeRenderWareDFF.swift'
    source=out/'gate.swift';source.write_text(SWIFT.replace('// METADATA','' if a.negative_decoder else METADATA))
    held={str(p.resolve()):hashlib.sha256(p.read_bytes()).hexdigest()for p in [decoder,Path(__file__),source]};held.update(originalHashes)
    with(out/'compile.log').open('x')as log:
        built=subprocess.run(['xcrun','swiftc','-Onone','-whole-module-optimization','-j','1','-num-threads','1','-module-cache-path',str(ROOT/'local-only/swift-modules'),str(decoder),str(source),'-o',str(out/'verify')],stdout=log,stderr=subprocess.STDOUT,timeout=180)
    if built.returncode:print((out/'compile.log').read_text()[-4000:]);raise SystemExit(built.returncode)
    result=subprocess.run([str(out/'verify'),str(out/'cases.json'),str(out/'actual.json')],capture_output=True,text=True,timeout=30)
    if result.returncode:print(result.stdout+result.stderr);raise SystemExit(result.returncode)
    actual=json.loads((out/'actual.json').read_text());fail=[c['name']for c,r in zip(cases,actual)if c['name']!=r['name']or c['expected']!=r['lights']]
    assert len(actual)==len(cases)
    report={'status':'FAIL' if fail else'PASS','cases':len(cases),'originalModels':len(originalHashes),'originalLights':sum(len(c['expected'])for c in cases[4:]),'negativeDecoder':bool(a.negative_decoder),'compilerExit':0,'failures':fail,'inputsHeld':all(hashlib.sha256(Path(p).read_bytes()).hexdigest()==sha for p,sha in held.items()),'inputs':held,'scope':'Actual DFF decoder and light metadata. No runtime light activation, shader or complete photometric claim.'}
    (out/'report.json').write_text(json.dumps(report,indent=2)+'\n');print({k:v for k,v in report.items()if k!='inputs'})
    assert report['inputsHeld'];raise SystemExit(2 if fail else 0)
if __name__=='__main__':main()
