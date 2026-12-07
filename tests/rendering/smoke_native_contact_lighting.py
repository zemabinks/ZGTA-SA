#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Preserve original COL lighting through actual suspension query owners."""
import hashlib,json,subprocess,tempfile,time
from pathlib import Path
ROOT=Path(__file__).resolve().parents[2]

def block(source,marker):
    start=source.index(marker);at=source.index('{',start);depth=1;end=at+1
    while depth:
        depth+=(source[end]=='{')-(source[end]=='}');end+=1
    return source[start:end]

def main():
    out=ROOT/'local-only/research/contact-lighting-597'/str(time.time_ns());out.mkdir(parents=True)
    names=['NativeVehicleDynamics','NativeVehicleForces','NativeFlightDynamics','NativeVehicleBuoyancy','NativeBikeDynamics','NativeRemoteSuspension','NativeVehicleLightingContacts']
    compiled=[ROOT/'ios/App'/(n+'.swift') for n in names]
    driven,other,renderer=[ROOT/'ios/App'/(n+'.swift') for n in ['NativeGroundVehicle','NativeUnattendedVehicle','NativeWorldRenderer']]
    paths=[*compiled,driven,other,renderer,ROOT/'ios/App/NativeOtherVehicles.swift',Path(__file__),Path(__file__).with_suffix('.swift')]
    digest=lambda p:hashlib.sha256(p.read_bytes()).hexdigest()
    held={str(p):digest(p) for p in paths}
    source=Path(__file__).with_suffix('.swift').read_text()
    for token,path,marker in [('LITERAL_DRIVEN_RAY',driven,'            let cast: (SIMD3<Double>,SIMD3<Double>,Double)->NativeVehicleDynamics.RayHit?'),
                              ('LITERAL_UNATTENDED_RAY',other,'        let ray:(V,V,Double)->NativeVehicleDynamics.RayHit?'),
                              ('LITERAL_METADATA_BINDING',renderer,'        groundVehicle?.collisionLighting =')]:
        source=source.replace(token,block(path.read_text(),marker))
    (out/'Carrier.swift').write_text(source)
    command=['xcrun','swiftc','-Onone','-whole-module-optimization','-j','1','-num-threads','1','-module-cache-path',str(ROOT/'local-only/swift-modules'),*map(str,compiled),str(out/'Carrier.swift'),'-o',str(out/'verify')]
    with(out/'compile.log').open('x') as log:
        result=subprocess.run(command,stdout=log,stderr=subprocess.STDOUT,timeout=240)
    if result.returncode:
        print((out/'compile.log').read_text()[-5000:]);raise SystemExit(result.returncode)
    ran=subprocess.run([str(out/'verify')],capture_output=True,text=True,timeout=30)
    (out/'runtime.log').write_text(ran.stdout+ran.stderr)
    assert held=={str(p):digest(p) for p in paths},'Sources changed during verification'
    report={'exit':ran.returncode,'sourceUnchanged':True,'sourceHashes':held,'output':ran.stdout+ran.stderr}
    (out/'report.json').write_text(json.dumps(report,indent=2)+'\n')
    print(json.dumps({k:v for k,v in report.items() if k!='sourceHashes'}));raise SystemExit(ran.returncode)

if __name__=='__main__':main()
