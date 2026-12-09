#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Actual native launch/CLP/motor gate for forward obstacle jumps.

Original assets remain local. The optional historical root executes unchanged
preceding owners; authored beam removal isolates subsequent in-air forces.
"""
from pathlib import Path
import argparse,hashlib,json,os,platform,runpy,subprocess,time
BASE=Path(__file__).resolve().parents[2]
parser=argparse.ArgumentParser(description=__doc__)
negative=parser.add_mutually_exclusive_group()
negative.add_argument('--negative-root',type=Path)
negative.add_argument('--negative-renderer-source',type=Path)
parser.add_argument('--physics-library',type=Path,help='Host Rapier archive matching the C ABI')
parser.add_argument('--animation-clips',type=Path,help='CLP1 library from a local installed original character')
parser.add_argument('--output',type=Path,default=BASE/'local-only/research/forward-jump-210')
args=parser.parse_args()
os.setpriority(os.PRIO_PROCESS,0,15)
out=args.output.resolve();out.mkdir(parents=True,exist_ok=True)
library=(args.physics_library or BASE/f'local-only/native-physics/macos-{platform.machine()}/libzgtasa_native_physics.a').resolve(strict=True)
clips=(args.animation_clips or BASE/'local-only/site/game/native/models/animations.clips.bin').resolve(strict=True)
sha=lambda p:hashlib.sha256(p.read_bytes()).hexdigest()
reports=[]
prior=([('historical',args.negative_root.resolve())]if args.negative_root else [('momentum-before',BASE)]if args.negative_renderer_source else [])
for label,root in prior+[('current',BASE)]:
 helper=runpy.run_path(str(root/'tests/movement/smoke_native_climb_runtime.py'),run_name='forward_jump_helpers')
 rendererPath=root/'ios/App/NativeWorldRenderer.swift'
 if (negativeRenderer:=getattr(globals().get('args'),'negative_renderer_source',None)) and globals().get('label')=='momentum-before':rendererPath=negativeRenderer.resolve()
 function=helper['function'];renderer=rendererPath.read_text()
 methods=['func jump(', 'private func combatEligibility(','var canEmitFootWeaponShot:','var canEmitFootCombatMarker:','var hasNativeFootWeaponTiming:','private func footMotion(','private func beginClimb(','private func climbingMotion(','private func emitFootWeaponEvents(','func cancelWeaponInput(','func cancelGameplayInput(','func letGoOfLedge(','private var activeFootWeaponProfile:','private var activeMeleeDefinition:','var hasNativeFootMeleeTiming:','var canNativeFootMeleeGuard:','private func meleeControls(','private func advanceMelee(','private func cancelFootAimForTask(']
 extracted='\n\n'.join(function(renderer,m)for m in methods)
 shot=renderer[renderer.index('    private var weaponEventFeet:'):renderer.index('    func weaponMuzzle(',renderer.index('    private var weaponEventFeet:'))]
 skeletal=(root/'ios/App/NativeSkeletalActor.swift').read_text();source=skeletal[:skeletal.index('struct NativeSkinVertex')].replace('import Metal','')
 source+='\nfinal class NativeSkeletalActor {\n'+skeletal[skeletal.index('    struct OriginalAim {'):skeletal.index('    struct Pose {')]+'}\n'
 names=['NativeCombatEligibility','NativeGunAnimation','NativeSwimAnimation','NativeFlightAnimation','NativeFootAnimation','NativePersonalFlightController','NativeFootLocomotion','NativeHeadingContinuity','NativeSprintController','NativeMelee','NativeMeleeInput','NativeFallDamage']
 for name in names:source+='\n'+(root/'ios/App'/f'{name}.swift').read_text()
 harness=(root/'tests/movement/smoke_native_climb_runtime.swift').read_text().split('@main enum ClimbRuntimeSmoke {')[0]
 assert harness.count('// ACTUAL_RENDERER_METHODS')==1
 harness=harness.replace('// ACTUAL_RENDERER_METHODS',shot+'\n'+extracted)
 assert harness.count('    var health=100')==1 and harness.count('            expectedHeld=motion.heldFeet')==1
 harness=harness.replace('    var health=100','    var firstLaunch:SIMD3<Double>?\n    var firstLaunchClips:[String]?\n    var launchMotorRows=[[Double]]()\n    var launchBeam:UInt64?\n    var characterActive=true\n    var health=100')
 harness=harness.replace('            expectedHeld=motion.heldFeet',"""            if motion.jump>0,firstLaunch==nil {
                 firstLaunch=SIMD3(Double(motion.displacement.x)/step,Double(motion.displacement.y)/step,motion.jump)
                 firstLaunchClips=footAnimationFrame?.blends.filter{$0.weight>0}.map(\\.clip)
                 if let launchBeam {world.removeCollider(launchBeam);self.launchBeam=nil}
             }
             expectedHeld=motion.heldFeet""")
 assert harness.count('            fixedSteps += 1')==1
 harness=harness.replace('            fixedSteps += 1',"""            fixedSteps += 1
             if firstLaunch != nil {
                 let pose=footAnimationFrame?.blends.first{$0.clip=="ped/climb_jump" && $0.weight>0}
                 launchMotorRows.append([Double(fixedSteps),character!.motor.rising,pose?.time ?? -1,pose?.weight ?? 0])
             }""")
 source+='\n'+harness+'\n'+(BASE/'tests/movement/smoke_native_forward_jump.swift').read_text()
 work=out/(label+'-'+str(time.time_ns()));work.mkdir()
 clip_path='root.appendingPathComponent("local-only/site/game/native/models/animations.clips.bin")'
 assert source.count(clip_path)==1
 source=source.replace(clip_path,'URL(fileURLWithPath:CommandLine.arguments[3])')
 if label!='historical':
  source=function(renderer,'enum NativeInstalledPlayerMode {')+'\n'+source
  assert source.count('var usesClassicPlayerMovement = false') == 1
  source=source.replace('var usesClassicPlayerMovement = false','var installedPlayerMode: NativeInstalledPlayerMode?\n'+function(renderer,'private var usesClassicPlayerMovement:'))
 (work/'main.swift').write_text(source)
 physics=['SwiftRapierWorld','NativeCharacterMotor','NativeRapierCharacterQueries','NativeCharacterController','NativeClimbController','NativeRapierClimbQueries']
 files=[root/'ios/App'/f'{n}.swift'for n in physics+names]+[root/'ios/App/NativeWorldRenderer.swift',root/'ios/App/NativeSkeletalActor.swift',root/'tests/movement/smoke_native_climb_runtime.swift',BASE/'tests/movement/smoke_native_forward_jump.swift',Path(__file__).resolve(),library,clips,BASE/'local-only/site/game/native/foot-animation.json']
 files.append(rendererPath)
 frozen={str(p):sha(p)for p in files}
 report=dict(label=label,status='RUNNING',startedAt=time.time(),sourceHashes=frozen,carrierSHA256=hashlib.sha256(source.encode()).hexdigest())
 def save():(work/'report.json').write_text(json.dumps(report,indent=2)+'\n')
 save()
 try:
  features=[('INSTALLED_PLAYER_MODE',label!='historical'),
            ('ORIGINAL_JUMP_BODY','NativeOriginalJumpProfile' in renderer),
            ('ORIGINAL_AIR_ASSIST_BUDGET','floor(delta*1000)/1000' in renderer),
            ('ORIGINAL_LANDING_BODY_RATE','animation.originalLandingBodyModifier = ' in renderer)]
  defines=[argument for name,enabled in features if enabled for argument in ['-D',name]]
  command=['xcrun','swiftc',*defines,'-parse-as-library','-whole-module-optimization','-Onone','-num-threads','1','-module-cache-path',str(out/'modules'),'-I',str(BASE/'native-physics/include'),*[str(root/'ios/App'/f'{n}.swift')for n in physics],str(work/'main.swift'),str(library),'-framework','Security','-framework','CoreFoundation','-o',str(work/'verify')]
  r=subprocess.run(command,capture_output=True,text=True,timeout=600);(work/'compile.log').write_text(r.stdout+r.stderr);report['compileExit']=r.returncode;save();assert r.returncode==0,'Compile failure is not a reproduced gameplay difference'
  command=[str(work/'verify'),str(BASE),str(work/'actual-cases.json'),str(clips)]+(['legacy']if label=='historical'else ['momentum-before']if label=='momentum-before'else [])
  r=subprocess.run(command,capture_output=True,text=True,timeout=120);(work/'runtime.log').write_text(r.stdout+r.stderr);report['runtimeExit']=r.returncode;save();assert r.returncode==(0 if label=='current'else 42)
  actual=json.loads((work/'actual-cases.json').read_text());assert len(actual['cases'])==140 and actual['differences']==(40 if label=='historical'else 0)
  momentum = len(actual['momentum'])
  assert momentum == (0 if label == 'historical' else 36)
  assert actual['momentumDifferences']==(8 if label=='momentum-before'else 0)
  assert len(actual['landings']) == (0 if label=='historical' else 6)
  assistCases=len(actual.get('assistance',[]))
  assert assistCases==(3 if label!='historical' and 'floor(delta*1000)/1000' in renderer else 0)
  report['assistanceCases']=assistCases
  report.update(landingCases=len(actual['landings']),momentumCases=momentum,momentumDifferences=actual['momentumDifferences'],status='EXPECTED_OLD_DIFFERENCES'if label!='current'else'PASS',cases=140,differences=actual['differences'])
 finally:
  if report['status']=='RUNNING':report['status']='FAIL'
  report.update(sourceHeld=all(sha(Path(p))==h for p,h in frozen.items()),completedAt=time.time(),path=str(work));save()
 assert report['sourceHeld'];reports.append(report)
(out/'report.json').write_text(json.dumps(dict(status='PASS',results=reports,actualNice=os.getpriority(os.PRIO_PROCESS,0),scope='Actual selected Renderer/CLP/controller/Rapier owners; authored beam removal after admission isolates first free in-air force ticks. Original-binary analysis qualifies the squared momentum comparison; no original-PC timing, normal App, hardware or complete animation parity claim.'),indent=2)+'\n')
print('PASS actual forward-jump owners:',[(r['label'],r['cases'],r['differences'],r['momentumDifferences'])for r in reports],flush=True)
