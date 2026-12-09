#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Original-table colour pipeline; authored CI rows, optional private original/GPU."""
import argparse,hashlib,json,os,subprocess,time
from pathlib import Path
ROOT=Path(__file__).resolve().parents[2]
HOURS=[0,5,6,7,12,19,20,22]

def authored():
    lines=[]
    for w in range(23):
        lines.append('//// Authored-'+str(w))
        for h in range(8):
            row=[0.0]*51;row[9:15]=[80,90,100,120,130,140]
            row[27:29]=[1000,700];row[36:40]=[10,20,30,128]
            row[40:48]=[35+h*2,15+w,20+h,35+w,70+h,90-w,60+h,25+w]
            lines.append(' '.join(map(str,row)))
    return '\n'.join(lines)+'\n'

def oracle(text):
    rows=[]
    for line in text.splitlines():
        line=line.strip()
        if line.startswith('////'):rows.append([]);continue
        vals=line.split('//',1)[0].split()
        if not vals:continue
        raw=list(map(float,vals));start=40 if len(raw)==51 else 38
        a=raw[start:start+8]
        rows[-1].append([int(a[i])%256 for i in [1,2,3]]+[int(a[0]*2)%256]+[int(a[i])%256 for i in [5,6,7]]+[int(a[4]*2)%256])
    assert len(rows)==23 and all(len(w)==8 for w in rows)
    return rows

def mix(a,b,t):return [x*(1-t)+y*t for x,y in zip(a,b)]
def sample(rows,w,h,alt):
    i=max(i for i,v in enumerate(HOURS) if v<=h);t=(h-HOURS[i])/((HOURS+[24])[i+1]-HOURS[i])
    value=mix(rows[w if 0<=w<23 else 10][i],rows[w if 0<=w<23 else 10][(i+1)%8],t)
    if w in (2,3):value=mix(value,sample(rows,w-2,h,alt),max(0,min(1,(alt-20)/200)))
    return value

def main():
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('--original',type=Path);p.add_argument('--gpu',action='store_true');a=p.parse_args()
    os.setpriority(os.PRIO_PROCESS,0,15)
    out=ROOT/'local-only/research/scene-colour'/str(time.time_ns());out.mkdir(parents=True)
    original=a.original.resolve() if a.original else out/'authored.dat'
    if not a.original:original.write_text(authored())
    rows=oracle(original.read_text(encoding='ascii'));cases=[]
    for w in range(23):
        for h in [0,5.5,12,19.5,23]:
            for water in [0,.5,1]:
                value=sample(rows,w,h,120);value=mix(value,sample(rows,20,h,120),water)
                cases.append(dict(from_=w,to=w,blend=0,hour=h,altitude=120,water=water,expected=value))
    for interior in range(1,17):
        i=interior-1;value=mix(rows[21+i//8][i%8],sample(rows,20,6.5,0),.25)
        cases.append(dict(from_=2,to=8,blend=.6,hour=6.5,altitude=0,interior=interior,water=.25,expected=value))
    for w,to,t,h,alt in [(2,8,.35,6.5,220),(-1,26,.4,23,0),(3,1,.7,19.5,20)]:
        cases.append(dict(from_=w,to=to,blend=t,hour=h,altitude=alt,water=0,expected=mix(sample(rows,w,h,alt),sample(rows,to,h,alt),t)))
    for case in cases:case['from']=case.pop('from_')
    (out/'cases.json').write_text(json.dumps(cases))
    paths=[ROOT/'ios/App'/n for n in ['NativeWorldEnvironment.swift','ServerAddress.swift','NativeSceneColourRenderer.swift','NativeSceneColourShaders.metal']]+[Path(__file__),Path(__file__).with_suffix('.swift'),original]
    held={str(p.resolve()):hashlib.sha256(p.read_bytes()).hexdigest()for p in paths}
    with(out/'compile.log').open('x')as log:
        built=subprocess.run(['xcrun','swiftc','-Onone','-whole-module-optimization','-j','1','-num-threads','1','-module-cache-path',str(ROOT/'local-only/swift-modules'),*[str(p) for p in paths if p.suffix=='.swift'],'-o',str(out/'verify')],stdout=log,stderr=subprocess.STDOUT,timeout=180)
    if built.returncode:print((out/'compile.log').read_text()[-4000:]);raise SystemExit(built.returncode)
    commands=[[str(out/'verify'),str(original),str(out/'cases.json')]]
    if a.gpu:commands.append([str(out/'verify'),'--gpu',str(ROOT/'ios/App/NativeSceneColourShaders.metal')])
    results=[]
    for command in commands:
        result=subprocess.run(command,capture_output=True,text=True,timeout=60)
        results.append({'exit':result.returncode,'output':result.stdout+result.stderr});print(results[-1])
        if result.returncode:break
    report={'results':results,'ownerOriginalUsed':bool(a.original),'gpuRequested':a.gpu,'inputs':held,'inputsHeld':all(hashlib.sha256(Path(p).read_bytes()).hexdigest()==sha for p,sha in held.items()),'scope':'Actual weather parser, interpolation, contact state and optional actual Metal owner; no complete visual parity claim.'}
    (out/'report.json').write_text(json.dumps(report,indent=2)+'\n')
    assert report['inputsHeld'];raise SystemExit(results[-1]['exit'])
if __name__=='__main__':main()
