#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Actual CPU CLP/remote animation clock; authored tracks, no original assets."""

import sys as _zgta_sys
from pathlib import Path as _zgta_Path
_ZGTA_ROOT = _zgta_Path(__file__).resolve().parents[2]
if str(_ZGTA_ROOT) not in _zgta_sys.path: _zgta_sys.path.insert(0, str(_ZGTA_ROOT))

from pathlib import Path
import argparse, hashlib, json, os, subprocess, tempfile, time
from tests.resources.smoke_native_actor_selection import extract

ROOT = Path(__file__).resolve().parents[2]

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--negative-root', type=Path)
    parser.add_argument('--negative-transition-source', type=Path)
    parser.add_argument('--owned-library', type=Path)
    parser.add_argument('--owned-definitions', type=Path)
    args = parser.parse_args()
    os.setpriority(os.PRIO_PROCESS, 0, 15)
    out = ROOT/'local-only/research/remote-foot-clock-121'
    out.mkdir(parents=True, exist_ok=True)
    names = ['NativeSkeletalActor', 'NativeGunAnimation', 'NativeSwimAnimation',
             'NativeFlightAnimation', 'NativeFootAnimation', 'NativePedestrianReaction',
             'NativeRemoteFootAnimation', 'NativeWorldRenderer']
    paths = [ROOT/'ios/App'/(n+'.swift') for n in names]
    paths += [Path(__file__).resolve(), ROOT/'tests/movement/smoke_native_remote_foot_clock.swift']
    paths.append(ROOT/'ios/App/NativeWeaponAttachment.swift')
    paths += [ROOT/'ios/App'/(n+'.swift') for n in ['NativeMelee','NativeMeleeInput']]
    if args.owned_library: paths.append(args.owned_library.resolve())
    if args.owned_definitions:
        assert args.owned_library, '--owned-definitions requires --owned-library'
        paths.append(args.owned_definitions.resolve())
    before = {str(p):hashlib.sha256(p.read_bytes()).hexdigest() for p in paths}
    actor = paths[0].read_text()
    # The real decoder and real aim value type, without any Metal actor code.
    common = actor[:actor.index('struct NativeSkinVertex')].replace('import Metal\n','').replace('import CryptoKit\n','')
    common += '\nfinal class NativeSkeletalActor {\n'+actor[actor.index('    struct OriginalAim {'):actor.index('    struct Pose {')]+'}\n'
    for path in paths[1:6]: common += '\n'+path.read_text()
    for name in ['NativeMelee','NativeMeleeInput']: common += '\n'+(ROOT/'ios/App'/(name+'.swift')).read_text()
    common += '\n'+(ROOT/'ios/App/NativeWeaponAttachment.swift').read_text()
    renderer = paths[7].read_text()
    assert 'originalMovementRequested:player.legacyFootMovementRequested' in renderer
    assert 'animator.update(delta:riderDelta,nowMilliseconds:riderTime*1000,snapshot:state)' not in renderer
    assert 'cached.1.resetDisplayClock()' in renderer
    assert 'sampledRemoteFootIDs.insert(player.id)' in renderer
    start = renderer.index('animator.update(at:riderTime,')
    end = renderer.index('snapshot:state)', start)+len('snapshot:state)')
    call = renderer[start:end].replace('animator.', 'engine.').replace('riderTime', 'time')
    call = call.replace('UIApplication.shared.applicationState == .active && view.window != nil', 'active')
    assert 'UIApplication' not in call
    canopy_start = renderer.index('        let targets=canopySamples.isEmpty ? [flight.canopy]:canopySamples')
    targets_end = renderer.index('\n', canopy_start)
    canopy_dispatch = renderer[canopy_start:targets_end] + '\n' + extract(renderer[targets_end:], '        for target in targets {')
    begin = renderer.index('barrel: queued?.ownFoot == true ?') + len('barrel: ')
    # Select this argument, not the remaining arguments of encodeHeldWeapon.
    # The optional remote-owner expression contains a nested closure.
    depth = 0
    end = begin
    while end < len(renderer):
        token = renderer[end]
        if depth == 0 and token in ',)': break
        if token in '([{': depth += 1
        elif token in ')]}': depth -= 1
        assert depth >= 0, 'Unbalanced held-weapon barrel expression'
        end += 1
    assert end < len(renderer) and depth == 0, 'Unterminated barrel argument'
    barrel_read = renderer[begin:end].strip()
    assert 'remoteFootAnimations[$0]?.1.minigunBarrel' in barrel_read
    harness = paths[9].read_text().replace('// ACTUAL_CANOPY_DISPATCH',canopy_dispatch).replace('// ACTUAL_BARREL_READ',barrel_read)
    results = []
    with tempfile.TemporaryDirectory(prefix='gate-',dir=out) as directory:
        work = Path(directory)
        def run(label, remote, adapter):
            source = common+'\n'+remote+'\n'+adapter+'\n'+harness
            p = work/(label+'.swift');p.write_text(source)
            binary = work/label
            command = ['xcrun','swiftc','-O','-whole-module-optimization','-num-threads','1',
                       '-module-cache-path',str(out/'modules'),str(p),'-o',str(binary)]
            started = time.monotonic()
            if label in {'current','previous-transitions'}: command[2:2] = ['-D','LEGACY_AIR_ANIMATION']
            built = subprocess.run(command,capture_output=True,text=True,timeout=240)
            (out/(label+'-compile.log')).write_text(built.stdout+built.stderr)
            if built.returncode:
                print((built.stdout+built.stderr)[-6000:],file=_zgta_sys.stderr)
                raise RuntimeError(label+' compilation failed; see retained log')
            command = [str(binary),label]+([str(args.owned_library)] if args.owned_library else [])
            if args.owned_definitions: command.append(str(args.owned_definitions))
            executed = subprocess.run(command,capture_output=True,text=True,timeout=60)
            (out/(label+'-runtime.log')).write_text(executed.stdout+executed.stderr)
            row = dict(label=label,exitCode=executed.returncode,seconds=time.monotonic()-started,
                       generatedSourceSHA256=hashlib.sha256(source.encode()).hexdigest(),output=executed.stdout)
            results.append(row)
            if label=='historical':
                assert executed.returncode==2 and 'elapsed root travel lost' in executed.stdout,row
            elif label=='previous-transitions':
                assert executed.returncode==2 and 'Stock grounded takeoff missing' in executed.stdout,row
            else: assert executed.returncode==0 and 'PASS' in executed.stdout,row
        if args.negative_root:
            old = args.negative_root.resolve()/'ios/App'
            text = (old/'NativeWorldRenderer.swift').read_text()
            cap = next(l.strip() for l in text.splitlines() if 'let riderDelta = lastRiderDraw > 0' in l)
            adapter = '''final class DrawOwner {
                let engine:NativeRemoteFootAnimation
                var lastRiderDraw:Double=0
                init(_ engine:NativeRemoteFootAnimation){self.engine=engine}
                func reset(){lastRiderDraw=0}
                func sample(_ time:Double,_ active:Bool,_ state:NativeRemoteFootAnimation.Snapshot)->NativeFootAnimation.Frame? {
                    let riderTime=time
                    CAP
                    lastRiderDraw=riderTime
                    return engine.update(delta:riderDelta,nowMilliseconds:time*1000,snapshot:state)
                }
            }'''.replace('CAP',cap)
            run('historical',(old/'NativeRemoteFootAnimation.swift').read_text(),adapter)
        adapter = '''final class DrawOwner {
            let engine:NativeRemoteFootAnimation
            init(_ engine:NativeRemoteFootAnimation){self.engine=engine}
            func reset(){engine.resetDisplayClock()}
            func sample(_ time:Double,_ active:Bool,_ state:NativeRemoteFootAnimation.Snapshot)->NativeFootAnimation.Frame? {
                return CALL
            }
        }'''.replace('CALL',call)
        if args.negative_transition_source:
            old=args.negative_transition_source.read_text()
            # Only add newly transported snapshot fields so the preceding
            # controller compiles against the same witnesses. Its transition
            # selection, timing and animation implementation stay unchanged.
            marker='        var legacyAirClip: String?'
            assert old.count(marker)==1 and 'var legacyJumpTransition:' not in old
            old=old.replace(marker,marker+'\n        var legacyJumpTransition: String?\n        var originalBodyModifier: Double = 1',1)
            run('previous-transitions',old,adapter)
        run('current',paths[6].read_text(),adapter)
    assert before=={p:hashlib.sha256(Path(p).read_bytes()).hexdigest() for p in before}
    report=dict(status='PASS',results=results,sourceUnchanged=True,sourceHashes=before,
                actualNice=os.getpriority(os.PRIO_PROCESS,0),literalRendererCall=call,
                literalCanopyDispatch=canopy_dispatch,
                scope='Actual CLP decoder, gun/swim/flight/foot/reaction/remote code; authored tracks. Optional owned library is private CPU evidence only.',
                noGPUOrLiveWorldOrRetailClaim=True)
    (out/'report.json').write_text(json.dumps(report,indent=2)+'\n')
    print(json.dumps({k:report[k] for k in ['status','actualNice','results']},indent=2))

if __name__=='__main__': main()
