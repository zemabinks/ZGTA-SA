#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
from pathlib import Path
import hashlib,json,os,platform,runpy,subprocess,textwrap,time
root=Path(__file__).resolve().parents[2];BASE=root
import argparse
parser=argparse.ArgumentParser(description='Actual jump/support/gravity context regression')
parser.add_argument('--expect-gravity-differences',action='store_true');args=parser.parse_args()
os.setpriority(os.PRIO_PROCESS,0,15)
out=root/'local-only/research/jump-contexts-212';out.mkdir(parents=True,exist_ok=True)
driver=(root/'tests/movement/smoke_native_forward_jump.py').read_text()
a=driver.index(' helper=runpy.run_path(');b=driver.index(' work=out/(label+',a)
builder=textwrap.dedent(driver[a:b]);needle="(BASE/'tests/movement/smoke_native_forward_jump.swift')"
assert builder.count(needle)==1;builder=builder.replace(needle,"(root/'tests/movement/smoke_native_jump_contexts.swift')")
exec(compile(builder,str(out/'selected-assembly.py'),'exec'))
extra='''
    lazy var supportScene=NativeVehicleSupportScene(world:world)
    lazy var movingSupport:NativeMovingSupport?=NativeMovingSupport(scene:supportScene)
    var supportLinear=SIMD3<Double>.zero
    var supportSpin=SIMD3<Double>.zero
    func configureSupportForTest() { configureMovingSupport() }
    func synchronizeMovingSupport() {
        guard let body=carrierBody,let state=world.bodyState(body)else{return}
        supportScene.synchronize([],objects:[.init(id:"object:authored-platform",body:body,
            position:SIMD3<Double>(state.position),rotation:NativeUnattendedVehicle.quaternion(state.rotation),
            velocity:supportLinear,spin:supportSpin,additionalBodies:[])])
    }
'''
assert source.count('    func prepareFootAnimation()')==1
source=source.replace('    func prepareFootAnimation()',extra+'\n'+function(renderer,'private func configureMovingSupport(')+'\n    func prepareFootAnimation()')
assert source.count('    var firstLaunch:SIMD3<Double>?')==1
source=source.replace('    var firstLaunch:SIMD3<Double>?','    var fallQuery:[String:Any]?\n    var firstLaunchContact:SIMD3<Float>?\n    var firstLaunchHeading:Float?\n    var firstLaunch:SIMD3<Double>?')
needle='firstLaunch=SIMD3('
assert source.count(needle)==1
source=source.replace(needle,'firstLaunchContact=state.feet;firstLaunchHeading=actorHeading;'+needle)

anchor='            if motion.jump>0,firstLaunch==nil {'
assert source.count(anchor)==1
source=source.replace(anchor,"""            if fallQuery==nil,!state.grounded,state.rising < -5 {
                let originalOrigin=SwiftRapierWorld.gtaToRapier(state.feet+SIMD3(0,0,1))
                let hit=world.queryRay(origin:originalOrigin,direction:SIMD3(0,-1,0),distance:4,groups:0xffff0001)
                fallQuery=["feet":[state.feet.x,state.feet.y,state.feet.z],"rising":state.rising,"originalRootRayHit":hit != nil,"expectedFall":hit == nil,"actualFall":footAirFell,"actualClips":footAnimationFrame?.blends.filter{$0.weight>0}.map(\\.clip) ?? []]
            }
"""+anchor)


for name in ['NativeMovingSupport','NativeVehicleSupportScene','NativeVehicleTread']:
 source+='\n'+(root/'ios/App'/f'{name}.swift').read_text()
owners=runpy.run_path(str(root/'tests/vehicles/smoke_native_parked_phase.py'))['NAMES']
names=list(dict.fromkeys(owners+['NativeCharacterMotor','NativeRapierCharacterQueries','NativeCharacterController','NativeClimbController','NativeRapierClimbQueries']))
extraSources=[root/'ios/App/NativeOriginalPathQuery.swift',root/'native-installer/swift/NativeOriginalZoneInitialization.swift']
work=out/str(time.time_ns());work.mkdir();(work/'main.swift').write_text(source)
sha=lambda p:hashlib.sha256(p.read_bytes()).hexdigest()
inputs=list((root/'ios/App').glob('*.swift'))+extraSources+[root/'tests/movement/smoke_native_jump_contexts.swift',Path(__file__).resolve(),root/'local-only/site/game/native/models/animations.clips.bin',root/'local-only/site/game/native/foot-animation.json']
frozen={str(p):sha(p)for p in inputs}
report={'status':'RUNNING','startedAt':time.time(),'inputs':frozen,'carrierSHA256':hashlib.sha256(source.encode()).hexdigest()}
def save():(work/'report.json').write_text(json.dumps(report,indent=2)+'\n')
save()
try:
 command=['xcrun','swiftc','-parse-as-library','-whole-module-optimization','-Onone','-num-threads','1','-j','1','-module-cache-path',str(out/'modules'),'-I',str(root/'native-physics/include'),*[str(root/'ios/App'/f'{n}.swift')for n in names],*[str(p)for p in extraSources],str(work/'main.swift'),'-L',str(root/f'local-only/native-physics/macos-{platform.machine()}'),'-lzgtasa_native_physics','-framework','Security','-framework','CoreFoundation','-o',str(work/'verify')]
 r=subprocess.run(command,capture_output=True,text=True,timeout=600);(work/'compile.log').write_text(r.stdout+r.stderr);report['compileExit']=r.returncode;save();assert r.returncode==0
 r=subprocess.run([str(work/'verify'),str(root),str(work/'actual-cases.json')]+(['gravity-before']if args.expect_gravity_differences else []),capture_output=True,text=True,timeout=120);(work/'runtime.log').write_text(r.stdout+r.stderr);report['runtimeExit']=r.returncode;save();assert r.returncode==(42 if args.expect_gravity_differences else 0)
 actual=json.loads((work/'actual-cases.json').read_text());report.update(status=actual['status'],differences=actual['gravityDifferences'])
except BaseException as error:
 report.update(status='FAIL',error=repr(error));raise
finally:
 report.update(inputsHeld=all(sha(Path(p))==h for p,h in frozen.items()),completedAt=time.time(),path=str(work));save();(out/'latest.json').write_text(json.dumps(report,indent=2)+'\n')
assert report['inputsHeld'];print(report['status'],report.get('differences'))
