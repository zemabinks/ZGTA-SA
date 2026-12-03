#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Original-resource acceptance for the real local/remote fighting task owners.

Supply a private directory containing weapon.dat, melee.dat and the native
full-activity-reference.clp produced by NativeIFPAnimation. No assets are fetched
or published. The separate original-melee gate covers invented resource tables.
"""
from pathlib import Path
import argparse, hashlib, json, os, subprocess, time
ROOT=Path(__file__).resolve().parents[2]

def block(source, marker):
    start=source.index(marker);at=source.index('{',start);depth=1;end=at+1
    while depth:
        depth+=(source[end]=='{')-(source[end]=='}');end+=1
    return source[start:end]

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--owned-directory',type=Path,required=True)
    parser.add_argument('--browser-reference',type=Path,help='Optional private actual archived style-profile observation JSON')
    args=parser.parse_args();os.setpriority(os.PRIO_PROCESS,0,15)
    owned=args.owned_directory.resolve()
    limits={'weapon.dat':65536,'melee.dat':65536,'full-activity-reference.clp':8*1048576}
    for name,limit in limits.items():assert 0<(owned/name).stat().st_size<=limit
    out=ROOT/'local-only/research/fighting-style-runtime'/str(time.time_ns());out.mkdir(parents=True)
    names=['NativeGunAnimation','NativeSwimAnimation','NativeFlightAnimation','NativeFootAnimation','NativeFootLocomotion','NativeMelee','NativeMeleeInput','NativePedestrianReaction','NativeWeaponAttachment','NativeRemoteFootAnimation']
    paths=[ROOT/'ios/App'/(n+'.swift')for n in names]+[ROOT/'ios/App/NativeSkeletalActor.swift',ROOT/'ios/App/NativeWorldRenderer.swift',ROOT/'ios/App/NativeISOAvatarInstallation.swift',Path(__file__),Path(__file__).with_suffix('.swift')]
    paths += [ROOT/'ios/App'/name for name in ['NativeISOAvatarInstallation.swift','NativeRiderAnimation.swift','NativeWorldRenderer.swift','NativeSkeletalActor.swift']]
    paths += [Path(__file__).resolve(),Path(__file__).with_suffix('.swift')]
    paths += [owned/n for n in limits]
    if args.browser_reference:
        assert 0<args.browser_reference.stat().st_size<=1048576
        paths.append(args.browser_reference.resolve())
    frozen={str(p):hashlib.sha256(p.read_bytes()).hexdigest()for p in paths}
    actor=(ROOT/'ios/App/NativeSkeletalActor.swift').read_text()
    source=actor[:actor.index('struct NativeSkinVertex')].replace('import Metal','')
    source+='\nfinal class NativeSkeletalActor {\n'+actor[actor.index('    struct OriginalAim {'):actor.index('    struct Pose {')]+'}\n'
    source+='\n'+'\n'.join((ROOT/'ios/App'/(n+'.swift')).read_text()for n in names)
    avatar=(ROOT/'ios/App/NativeISOAvatarInstallation.swift').read_text()
    park=avatar[avatar.index('    static let parkSittingClips:'):avatar.index('    static let currentActivityRevision')]
    required=block(avatar,'    private static let requiredActivityClips:').replace('private ','')+'()'
    rider=(ROOT/'ios/App/NativeRiderAnimation.swift').read_text()
    source+='\n'+block(rider,'enum NativeDriveByResources {')
    source+='\nenum ActivityRequirements {\n'+park+required+'\n}\n'
    renderer=(ROOT/'ios/App/NativeWorldRenderer.swift').read_text()
    markers=['func jump(','var nativeFootPoseClip:','private var activeFootWeaponProfile:','private var activeMeleeDefinition:','var hasNativeFootMeleeTiming:','var canNativeFootMeleeTarget:','var canNativeFootMeleeGuard:','var canNativeFootMeleeAlternate:','func setNativeFightingStyle(','@discardableResult func requestFootMeleeAttack(','private func meleeControls(','private func advanceMelee(']
    markers.append('func toggleCrouch(')
    methods='\n'.join(block(renderer,m)for m in markers)
    identity=block(renderer,'    var legacyLocalPlayerID:')
    motion=block(renderer,'private func footMotion(')
    start=motion.index('        let definition = ');end=motion.index('\n',motion.index('        animator.arm(definition)',start))
    arm=motion[start:end]
    source+='\n'+Path(__file__).with_suffix('.swift').read_text().replace('// ACTUAL_RENDERER_METHODS',methods).replace('// ACTUAL_ROUTINE_ARM',arm).replace('// ACTUAL_CONNECTION_ID',identity)
    (out/'main.swift').write_text(source)
    result=subprocess.run(['xcrun','swiftc','-Onone','-j','1','-num-threads','1','-module-cache-path',str(out.parent/'modules'),str(out/'main.swift'),'-o',str(out/'verify')],capture_output=True,text=True,timeout=240)
    (out/'compile.log').write_text(result.stdout+result.stderr)
    if result.returncode:print(result.stdout+result.stderr);result.check_returncode()
    result=subprocess.run([str(out/'verify'),str(owned),*([str(args.browser_reference.resolve())]if args.browser_reference else[])],capture_output=True,text=True,timeout=60)
    held=all(hashlib.sha256(Path(p).read_bytes()).hexdigest()==h for p,h in frozen.items())
    report=dict(status='PASS'if result.returncode==0 and held else'FAIL',sourcesHeld=held,sourceHashes=frozen,output=result.stdout+result.stderr,
        limits=['Actual native CLP, local renderer task methods and remote animation owners; no GPU or retail timing observation','Original data stays private; physical rendering and live server acceptance are separate gates'])
    (out/'report.json').write_text(json.dumps(report,indent=2)+'\n')
    print(result.stdout+result.stderr);print(out/'report.json');result.check_returncode();assert held
if __name__=='__main__':main()
