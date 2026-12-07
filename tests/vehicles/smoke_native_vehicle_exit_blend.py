#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Verify the actual local rider-to-foot poser with explicitly supplied resources.

No assets are included. Run with a compatible prepared pedestrian rig, CLP1
library and rider definitions from the owner's local installation. This checks
pose continuity and ownership, not retail timing or physical input acceptance.
"""
import argparse
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]


def block(text, marker):
    start = text.index(marker)
    end = text.index('{', start) + 1
    depth = 1
    while depth:
        depth += (text[end] == '{') - (text[end] == '}')
        end += 1
    return text[start:end].replace('private ', '')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('rig', type=Path)
    parser.add_argument('clips', type=Path)
    parser.add_argument('riders', type=Path)
    parser.add_argument('--vertices', type=int, default=822)
    args = parser.parse_args()
    for path in (args.rig,args.clips,args.riders):
        if not path.is_file():
            parser.error('Required owner-supplied resource is missing: '+str(path))
    renderer = (ROOT / 'ios/App/NativeWorldRenderer.swift').read_text()
    # Presentation, hit volumes and the firing hand must share the same pose.
    assert renderer.count('localFootPose(actor:actor,library:library,frame:') == 4
    assert 'localFootPose(actor:actor,library:library,frame:' in block(renderer,'    private func rememberFootEntryPose(')
    exit_body = block(renderer, '    func exitVehicle(')
    assert exit_body.index('beginFootExitBlend(allow:!forced && exactFeet != nil && placedFeet != nil,riderModel:blendModel)') < exit_body.index('ownRiderPlayback=nil;ownRiderPrevious=nil;')
    assert 'if !forced,exactFeet != nil {primeFootExitAnimation()}' in exit_body
    assert 'if footAnimationFrame==nil {pedestrian.perform(' in exit_body
    assert 'ownFootExitBlend=nil' in block(renderer, '    func teleport(')
    finish = block(renderer, '    private func installedExitFeet(')
    assert 'ownRiderPrevious=pose' in finish
    assert 'actor.footHeading(fromRider:placement.heading,library:' in block(renderer, '    private func localRiderFeet(')
    traffic = block(renderer, '    private func advanceInstalledTrafficDrivers(')
    assert 'actor.footHeading(fromRider:$0.heading,library:library)' in traffic
    assert traffic.index('guard let pedestrianID') < traffic.index('beginInstalledCivilianExitBlend(') < traffic.index('installedTrafficDrivers[id] = nil',traffic.index('guard let pedestrianID'))
    assert 'installedCivilianExitPose(walker:' in block(renderer, '    private func installedCivilianPose(')
    for reset in ('    private func resetInstalledPedestrianStreaming(', '    func enableInstalledCivilianPopulation('):
        assert 'installedCivilianExitBlends.removeAll()' in block(renderer,reset)
    declaration = next(line for line in renderer.splitlines() if 'private var ownFootExitBlend:' in line)
    carrier = '''
final class ExitBlendOwner {
    var ownRiderPrevious:NativeSkeletalActor.Pose?
    var pedModels=["7":"ped"],skeletalActors:[String:NativeSkeletalActor]=[:]
    var localSkin=7,health=100,driving=false,swimming=false,climb:Int?
    var vehicleExitSerial:UInt64=1,now=10.0
    var camera=SIMD3<Float>(10,20,3),actorHeading:Float=0.7
    var footAnimator:NativeFootAnimation?,footAnimationFrame:NativeFootAnimation.Frame?
    var skeletalLibrary:NativeSkeletalAnimationLibrary?
    var prepared=0
    func prepareFootAnimation(){prepared+=1}
    var riderMonotonicNow:()->Double { {self.now} }
'''+declaration.replace('private ', '')+'\n'+block(renderer, '    private func beginFootExitBlend(')+'\n'+block(renderer, '    private func primeFootExitAnimation(')+'\n'+block(renderer, '    private func localFootPose(')+'\n}\n'
    civilian_declaration=renderer[renderer.index('    private var installedCivilianExitBlends:'):renderer.index('=[:]',renderer.index('    private var installedCivilianExitBlends:'))+5]
    carrier+='''
enum NativeInstalledCivilianPopulation {
    struct Walker {
        var id:UInt64=1,feet:SIMD3<Double>,heading:Double,health:Double=100,reaction:Int?=nil
    }
}
final class CivilianBlendOwner {
'''+civilian_declaration.replace('private ','')+'\n'+block(renderer,'    private func beginInstalledCivilianExitBlend(')+'\n'+block(renderer,'    private func installedCivilianExitPose(')+'\n}\n'
    # Both network-observed ejections and fallen bike arrivals must retain
    # their frozen model matrix; the normal ambient draw owns the same poser.
    draw=block(renderer,'    private func drawActors(')
    assert 'actor:entry.owner.actor,pose:output.pose,model:output.model' in draw
    assert 'heading:facing,at:riderTime)' in draw
    assert 'heading:Double(actor.footHeading(fromRider:feet.heading,library:library))' in draw
    assert 'blend:releasedTrafficBlends[destination] ?? arrival?.blend' in draw
    assert 'model:landed.transform,feet:drawPosition,heading:drawHeading' in draw
    carrier+='\nfinal class AmbientBlendOwner {\n'+block(renderer,'    private struct AmbientFootBlend {')+'\n'+block(renderer,'    private func ambientRiderFootBlend(')+'\n'+block(renderer,'    private func ambientRiderFootPose(')+'\n}\n'
    assert draw.count('remoteRiderFootHandoff.observe(')==2
    assert 'pose=remoteRiderFootHandoff.pose(id:player.id,name:name,actor:actor,library:library,' in draw
    assert 'frame:frame,feet:footPosition,heading:player.heading,' in draw
    assert draw.index('remoteRiderFootHandoff.retain(')<draw.index('remoteRiderPrevious=remoteRiderPrevious.filter')
    assert 'remoteRiderFootHandoff.reset()' in block(renderer,'    private func clearMultiplayerPresentation()')
    names = ['NativeSkeletalActor', 'NativeActorAnimation', 'NativeGunAnimation', 'NativeSwimAnimation',
             'NativeFlightAnimation', 'NativeFootAnimation', 'NativeRiderAnimation', 'NativeBoardingAnimation', 'NativeRiderPlayback',
             'NativeTrafficOccupants','NativeTrafficRiderFall','NativeTrafficRiderActor','NativeRemoteRiderFootHandoff']
    with tempfile.TemporaryDirectory(prefix='vehicle-exit-blend-') as temporary:
        work = Path(temporary)
        source = work / 'main.swift'
        source.write_text('\n'.join((ROOT / 'ios/App' / (name+'.swift')).read_text() for name in names)+'\n'+carrier+'\n'+Path(__file__).with_suffix('.swift').read_text())
        binary = work / 'verify'
        subprocess.run(['xcrun', 'swiftc', '-j1', '-whole-module-optimization', '-module-cache-path',
                        str(ROOT / 'local-only/swift-modules'), str(source), '-o', str(binary)], check=True)
        subprocess.run([str(binary), str(args.rig.resolve()), str(args.clips.resolve()),
                        str(args.riders.resolve()), str(args.vertices)], check=True)


if __name__ == '__main__':
    main()
