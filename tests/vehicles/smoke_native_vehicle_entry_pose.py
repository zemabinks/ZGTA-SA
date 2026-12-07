#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Actual renderer entry capture with explicitly supplied original rig/clips.

No assets are included. GPU allocation is real; UIKit, transport and driving
physics are outside this coordinate/pose ownership gate.
"""
from pathlib import Path
import argparse
import subprocess
import tempfile

ROOT=Path(__file__).resolve().parents[2]

def block(text,marker):
    start=text.index(marker);end=text.index('{',start)+1;depth=1
    while depth:
        depth+=(text[end]=='{')-(text[end]=='}');end+=1
    return text[start:end].replace('private ','')

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    for name in ['rig','clips','riders']:parser.add_argument(name,type=Path)
    args=parser.parse_args()
    for path in [args.rig,args.clips,args.riders]:
        if not path.is_file():parser.error('Missing owner-supplied resource: '+str(path))
    renderer=(ROOT/'ios/App/NativeWorldRenderer.swift').read_text()
    for marker in ['    func enter(_ source:', '    @discardableResult func enterPassenger(']:
        method=block(renderer,marker)
        assert method.index('rememberFootEntryPose(allow:!serverPlacement)')<method.index('footAnimator?.rest(cut:true)')
    for marker in ['    private func discardOwnedVehicle()', '    func teleport(']:
        assert 'ownFootEntryCapture=nil' in block(renderer,marker)
    fields='\n'.join(next(line for line in renderer.splitlines() if 'private var '+name+':' in line).replace('private ','')
                     for name in ['ownFootEntryCapture','ownFootExitBlend'])
    methods='\n'.join(block(renderer,marker) for marker in ['    private func rememberFootEntryPose(',
        '    private func takeFootEntryPose(', '    private func localRiderPose(', '    private func localFootPose(',
        '    private static func translation(', '    private static func rotationX(', '    private static func rotationZ('])
    carrier='''
final class EntryOwner {
    var usesInstalledGameplay=true,driving=false,health=100,swimming=false,climb:Int?
    var localSkin=7,pedModels=["7":"ped"],skeletalActors:[String:NativeSkeletalActor]=[:]
    var skeletalLibrary:NativeSkeletalAnimationLibrary?,footAnimationFrame:NativeFootAnimation.Frame?
    var footPresentationPosition=SIMD3<Float>.zero,actorHeading:Float=0
    var camera=SIMD3<Float>.zero,heading:Float=0,vehiclePitch:Float=0
    var isPassenger=false,seatPlacedByServer=false
    struct PassengerFrame {let transform:simd_float4x4}
    var passengerFrame:PassengerFrame?,nativeVehicleTransform:simd_float4x4?
    var ownRiderCapture:NativeSkeletalActor.Pose?,ownRiderPrevious:NativeSkeletalActor.Pose?
    var vehicleExitSerial:UInt64=1,now=10.0
    var riderMonotonicNow:()->Double {{self.now}}
'''+fields+'\n'+methods+'\n}\n'
    names=['NativeSkeletalActor','NativeActorAnimation','NativeGunAnimation','NativeSwimAnimation',
           'NativeFlightAnimation','NativeFootAnimation','NativeRiderAnimation','NativeBoardingAnimation','NativeRiderPlayback']
    frozen={name:(ROOT/'ios/App'/(name+'.swift')).read_text() for name in names}
    with tempfile.TemporaryDirectory(prefix='vehicle-entry-pose-') as temporary:
        work=Path(temporary);source=work/'main.swift';binary=work/'verify'
        source.write_text('\n'.join(frozen.values())+'\n'+carrier+'\n'+Path(__file__).with_suffix('.swift').read_text())
        subprocess.run(['xcrun','swiftc','-j1','-whole-module-optimization','-module-cache-path',
            str(ROOT/'local-only/swift-modules'),str(source),'-o',str(binary)],check=True)
        subprocess.run([str(binary),str(args.rig.resolve()),str(args.clips.resolve()),str(args.riders.resolve())],check=True)
    assert renderer==(ROOT/'ios/App/NativeWorldRenderer.swift').read_text()
    assert all(value==(ROOT/'ios/App'/(name+'.swift')).read_text() for name,value in frozen.items())

if __name__=='__main__':main()
