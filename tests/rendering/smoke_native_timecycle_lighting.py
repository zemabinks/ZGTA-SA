#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Original lighting-table parsing/interpolation; optional owner-local timecyc.

CI uses independently authored weather rows. No commercial values are embedded.
This verifies data availability, not Metal rendering or retail visual parity.
"""
import argparse,hashlib,json,math,subprocess,time
from pathlib import Path
ROOT=Path(__file__).resolve().parents[2]
HOURS=[0,5,6,7,12,19,20,22]

def authored():
    lines=[]
    for weather in range(23):
        lines.append('//// AUTHORED_'+str(weather))
        for sample in range(8):
            row=[0.0]*51
            row[:6]=[20+sample,30+weather,40,32+sample*8,80+weather*2,120+sample]
            row[9:15]=[80,90,100,120,130,140]
            row[24]=90;row[27:29]=[1000,700];row[36:40]=[50,70,90,128]
            row[50]=(weather+sample)%3+0.25
            lines.append(' '.join(map(str,row)))
    return '\n'.join(lines)+'\n'

def oracle(text):
    rows=[]
    for line in text.splitlines():
        line=line.strip()
        if line.startswith('////'):rows.append([]);continue
        values=line.split('//',1)[0].split()
        if not values:continue
        raw=list(map(float,values))
        rows[-1].append([v/255 for v in raw[:6]]+[((int(raw[-1])*100)&255)/100*255/256] if len(raw)==51 else None)
    assert len(rows)==23 and all(len(w)==8 for w in rows)
    return rows

def mix(a,b,t):
    if t==0:return a
    if t==1:return b
    return None if a is None or b is None else [x*(1-t)+y*t for x,y in zip(a,b)]

def expected(rows,w,h,alt):
    if w in (2,3) and alt>=220:return expected(rows,w-2,h,alt)
    index=max(i for i,v in enumerate(HOURS) if v<=h)
    share=(h-HOURS[index])/((HOURS+[24])[index+1]-HOURS[index])
    value=mix(rows[w if 0<=w<23 else 10][index],rows[w if 0<=w<23 else 10][(index+1)%8],share)
    if w in (2,3):value=mix(value,expected(rows,w-2,h,alt),max(0,min(1,(alt-20)/200)))
    return value

SWIFT=r'''
import Foundation
@main enum TimecycleLightingGate {
 static func main() throws {
  let environment=try NativeWorldEnvironment(original:Data(contentsOf:URL(fileURLWithPath:CommandLine.arguments[1])))
  let cases=try JSONSerialization.jsonObject(with:Data(contentsOf:URL(fileURLWithPath:CommandLine.arguments[2]))) as! [[String:Any]]
  var checks=0
  for row in cases {
   let a=environment.sample(weatherFrom:row["from"] as! Int,to:row["to"] as! Int,blend:(row["blend"] as! NSNumber).floatValue,
      hour:(row["hour"] as! NSNumber).floatValue,altitude:(row["altitude"] as! NSNumber).floatValue,
      interiorSky:(row["interior"] as? NSNumber).map{$0.uint8Value}).entityLighting
   if let target=row["expected"] as? [NSNumber] {
    guard let a else{fatalError("Missing valid original entity light: \(row)")}
    let actual=[a.ambient.x,a.ambient.y,a.ambient.z,a.objectAmbient.x,a.objectAmbient.y,a.objectAmbient.z,a.directional]
    for i in actual.indices {precondition(abs(actual[i]-target[i].floatValue)<0.000002,"Lighting value mismatch");checks+=1}
   }else{precondition(a==nil,"Invented light for an incomplete ambient row");checks+=1}
  }
  let legacy:[String:Any]=["hours":[0,5,6,7,12,19,20,22],"weatherNames":(0..<23).map{"authored-\($0)"},
    "colors":Array(repeating:Array(repeating:Array(repeating:Float(0),count:12),count:8),count:23)]
  let prepared=try NativeWorldEnvironment(data:JSONSerialization.data(withJSONObject:legacy))
  precondition(prepared.sample(weatherFrom:0,to:0,blend:0,hour:12,altitude:0).entityLighting==nil);checks+=1
  for night:Float in [0,0.5,1] {
   precondition(NativeWorldEnvironment.contactLighting([255,255,255,255],night:night)==0.5);checks+=1
   precondition(NativeWorldEnvironment.contactLighting([0,0,0,0],night:night)==0);checks+=1
   precondition(NativeWorldEnvironment.contactLighting([15,15,15,15],night:night)==0.5*(1-night));checks+=1
   precondition(NativeWorldEnvironment.contactLighting([240,240,240,240],night:night)==0.5*night);checks+=1
  }
  precondition(NativeWorldEnvironment.contactLighting([nil,0,0,0],night:0)==nil);checks+=1
  precondition(NativeWorldEnvironment.contactLighting([0,0],night:0)==nil);checks+=1
  precondition(NativeWorldEnvironment.contactLighting([0,0,0,0],night:.nan)==nil);checks+=1
  let lighting=NativeWorldEnvironment.EntityLighting(ambient:SIMD3(0.1,0.2,0.3),objectAmbient:SIMD3(0.3,0.4,0.5),directional:0.8)
  let day=lighting.modelLighting(contacts:[15,15,15,15],hour:12,sun:nil,flash:false)!
  precondition(abs(day.ambient-0.715)<0.000001 && abs(day.diffuse-0.572)<0.000001 && day.ambientColor==SIMD3(0.3,0.4,0.5));checks+=1
  let dark=lighting.modelLighting(contacts:[15,15,15,15],hour:22,sun:nil,flash:false)!
  precondition(abs(dark.ambient-0.24)<0.000001 && abs(dark.diffuse-0.192)<0.000001);checks+=1
  precondition(lighting.modelLighting(contacts:[15,15,15,15],hour:12,sun:nil,flash:true)!.ambientColor==SIMD3(repeating:1));checks+=1
  precondition(lighting.modelLighting(contacts:[nil,15,15,15],hour:12,sun:nil,flash:false)==nil);checks+=1
  print("{\"status\":\"PASS\",\"checks\":\(checks),\"cases\":\(cases.count),\"renderedAcceptance\":false}")
 }
}
'''

def main():
    parser=argparse.ArgumentParser(description=__doc__);parser.add_argument('--original',type=Path);args=parser.parse_args()
    out=ROOT/'local-only/research/timecycle-lighting-597'/str(time.time_ns());out.mkdir(parents=True)
    original=args.original.resolve() if args.original else out/'authored.dat'
    if not args.original:original.write_text(authored())
    text=original.read_text(encoding='ascii');rows=oracle(text);cases=[]
    for weather in range(23):
        for hour in [*HOURS,5.5,6.5,19.5,23]:
            for altitude in [0,120,220]:
                cases.append(dict(from_=weather,to=weather,blend=0,hour=hour,altitude=altitude))
    cases += [dict(from_=2,to=8,blend=blend,hour=6.5,altitude=120) for blend in [0,.25,.5,1]]
    cases += [dict(from_=-1,to=24,blend=.5,hour=23,altitude=0)]
    cases += [dict(from_=0,to=0,blend=0,hour=12,altitude=0,interior=i) for i in range(1,17)]
    for case in cases:
        case['from']=case.pop('from_')
        value=mix(expected(rows,case['from'],case['hour'],case['altitude']),expected(rows,case['to'],case['hour'],case['altitude']),case['blend'])
        if 'interior' in case:i=case['interior']-1;value=rows[21+i//8][i%8]
        case['expected']=value
    (out/'cases.json').write_text(json.dumps(cases));(out/'Carrier.swift').write_text(SWIFT)
    sources=[ROOT/'ios/App/NativeWorldEnvironment.swift',ROOT/'ios/App/ServerAddress.swift']
    held={str(p):hashlib.sha256(p.read_bytes()).hexdigest() for p in [*sources,Path(__file__),original]}
    with(out/'compile.log').open('x') as log:
        result=subprocess.run(['xcrun','swiftc','-Onone','-whole-module-optimization','-j','1','-num-threads','1','-module-cache-path',str(ROOT/'local-only/swift-modules'),*map(str,sources),str(out/'Carrier.swift'),'-o',str(out/'verify')],stdout=log,stderr=subprocess.STDOUT,timeout=180)
    if result.returncode:print((out/'compile.log').read_text()[-4000:]);raise SystemExit(result.returncode)
    result=subprocess.run([str(out/'verify'),str(original),str(out/'cases.json')],capture_output=True,text=True,timeout=30)
    assert all(hashlib.sha256(Path(p).read_bytes()).hexdigest()==sha for p,sha in held.items())
    report={'exit':result.returncode,'sourceAndOriginalUnchanged':True,'ownerOriginalUsed':bool(args.original),'output':result.stdout+result.stderr,'sourceHashes':held}
    (out/'report.json').write_text(json.dumps(report,indent=2)+'\n');print({k:v for k,v in report.items() if k!='sourceHashes'});raise SystemExit(result.returncode)

if __name__=='__main__':main()
