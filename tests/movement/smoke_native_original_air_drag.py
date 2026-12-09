#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Execute actual renderer drag and motor against authored vector witnesses."""
import argparse,hashlib,json,os,subprocess,time
from pathlib import Path
ROOT=Path(__file__).resolve().parents[2]
p=argparse.ArgumentParser(description=__doc__)
p.add_argument('--negative-motor-source',type=Path)
p.add_argument('--negative-renderer-source',type=Path)
args=p.parse_args();os.setpriority(os.PRIO_PROCESS,0,15)
paths=[ROOT/'ios/App/NativeCharacterMotor.swift',ROOT/'ios/App/NativeCharacterController.swift',
       ROOT/'ios/App/NativeWorldRenderer.swift',Path(__file__),Path(__file__).with_suffix('.swift'),
       ROOT/'tests/movement/smoke_native_original_launch_forces.swift']
paths += [p.resolve()for p in [args.negative_motor_source,args.negative_renderer_source]if p]
frozen={str(p):hashlib.sha256(p.read_bytes()).hexdigest()for p in paths}
controller=paths[1].read_text();currentRenderer=paths[2].read_text()
def block(text,marker):
    start=text.index(marker);opening=text.index('{',start);depth=1;end=opening+1
    while depth:
        depth+=(text[end]=='{')-(text[end]=='}');end+=1
    return text[start:end]
assert controller.count('airResistanceHorizontalSpeed: input.airResistanceHorizontalSpeed')==1
assert controller.count('input.airResistanceHorizontalSpeed.map({$0.isFinite && $0>=0}) != false')==1
types='enum NativeCharacterController {\n'+block(controller,'struct Output {')+'\n'+block(controller,'struct Motion {')+'\n}\n'
queries=paths[5].read_text().split('private enum Failure:Error')[0]
out=ROOT/'local-only/research/original-air-drag'/str(time.time_ns());out.mkdir(parents=True)
cases=[]
if args.negative_motor_source:cases.append(('previous-motor',args.negative_motor_source,paths[2],'vertical full-vector drag'))
if args.negative_renderer_source:cases.append(('previous-renderer',paths[0],args.negative_renderer_source,'horizontal post-gravity drag'))
cases.append(('current',paths[0],paths[2],None));results=[]
for label,motorPath,rendererPath,witness in cases:
    motor=motorPath.read_text();renderer=rendererPath.read_text();adapter=[]
    if label=='previous-motor':
        old='applyGravityOnLaunch: Bool = false) {'
        assert motor.count(old)==1 and 'airResistanceHorizontalSpeed'not in motor
        motor=motor.replace(old,'applyGravityOnLaunch: Bool = false,airResistanceHorizontalSpeed:Double?=nil) {')
        # Interface-only argument; old gravity/step bodies stay unchanged.
        # The new shared factor is needed only by the current renderer owner.
        motor+='\nextension NativeCharacterMotor {\n'+block(paths[0].read_text(),'static func airResistance(')+'\n}\n'
        adapter=['unused optional argument','factor helper for current renderer only']
    start=renderer.index('            motion.airResistanceHorizontalSpeed = nil')if label!='previous-renderer'else renderer.index('            let magnitude = sqrt(simd_length_squared(footAirVelocity)+state.rising*state.rising)')
    end=renderer.index('            travel = SIMD3(Float(footAirVelocity.x*delta)',start)
    actual=renderer[start:end]
    if label=='previous-renderer':
        actual='motion.airResistanceHorizontalSpeed = nil\n'+actual
        adapter=['clear newly introduced optional interface input']
    source=motor+'\n'+queries+'\n'+types+'\n'+paths[4].read_text().replace('// ACTUAL_RENDERER_AIR_DRAG',actual)
    generated=out/(label+'.swift');generated.write_text(source)
    with(out/(label+'-compile.log')).open('x')as log:
        r=subprocess.run(['xcrun','swiftc','-parse-as-library','-j','1','-whole-module-optimization','-Onone','-num-threads','1','-module-cache-path',str(ROOT/'local-only/swift-modules'),str(generated),'-o',str(out/label)],stdout=log,stderr=subprocess.STDOUT,timeout=120)
    assert r.returncode==0,'Compilation failure is not a vector-drag witness'
    r=subprocess.run([str(out/label)],capture_output=True,text=True,timeout=30)
    (out/(label+'-runtime.log')).write_text(r.stdout+r.stderr)
    assert r.returncode==(42 if witness else 0)and(witness or'PASS')in r.stdout
    results.append({'label':label,'exit':r.returncode,'output':r.stdout,'interfaceAdapter':adapter})
held=all(hashlib.sha256(Path(p).read_bytes()).hexdigest()==h for p,h in frozen.items());assert held
report={'status':'PASS','results':results,'inputs':frozen,'inputsHeld':held,'scope':'Literal production drag block, controller data declarations and actual motor; authored free queries and independent vector witnesses. No collision, full original trajectory, ordinary app or hardware acceptance.'}
(out/'report.json').write_text(json.dumps(report,indent=2)+'\n');print(json.dumps({'status':'PASS','results':results,'report':str(out/'report.json')}))
