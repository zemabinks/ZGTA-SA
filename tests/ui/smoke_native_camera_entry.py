#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Actual camera transition, input and collision regression; no game assets.

The renderer's mode gate is extracted. Its UIKit draw loop has structural checks;
physical rendered acceptance and exact retail timing remain separate.
"""
from pathlib import Path
import subprocess
import tempfile

ROOT=Path(__file__).resolve().parents[2]

def block(text,marker):
    start=text.index(marker);end=text.index('{',start)+1;depth=1
    while depth:
        depth+=(text[end]=='{')-(text[end]=='}');end+=1
    return text[start:end].replace('private ','')

def main():
    renderer=(ROOT/'ios/App/NativeWorldRenderer.swift').read_text()
    assert 'cameraWasDriving != vehicleFollowCameraActive' in renderer
    assert 'if driving,!vehicleFollowCameraActive {' in renderer
    assert 'position:boardingCameraFeet' in renderer
    for marker in ('    func enter(_ source:', '    @discardableResult func enterPassenger('):
        method=block(renderer,marker)
        assert method.index('vehicleExitSerial &+= 1')<method.index('captureBoardingCameraOrigin()')<method.index('loadNearby()')
    for marker in ('    private func discardOwnedVehicle()', '    func teleport('):
        assert 'boardingCameraAnchor=nil' in block(renderer,marker)
    assert 'gameCamera.beginVehicle(from:seatPlacedByServer || controllingRCVehicle ? nil:gameCameraFrame)' in renderer
    for marker in ('    func lookInstalledWalk(', '    func lookMouse(', '    func lookCamera('):
        assert 'driving: vehicleFollowCameraActive' in block(renderer,marker)
    source=Path(__file__).with_suffix('.swift').read_text().replace('// ACTUAL_CAMERA_MODE_GATE',block(renderer,'    private var vehicleFollowCameraActive:'))
    helpers='\n'.join(block(renderer,marker) for marker in ('    private var boardingCameraModel:',
        '    private func captureBoardingCameraOrigin(', '    private var boardingCameraFeet:',
        '    private static func translation(', '    private static func rotationX(',
        '    private static func rotationY(', '    private static func rotationZ('))
    source=source.replace('// ACTUAL_BOARDING_CAMERA_ANCHOR',helpers)
    with tempfile.TemporaryDirectory(prefix='camera-entry-') as folder:
        work=Path(folder);swift=work/'main.swift';swift.write_text(source)
        files=[ROOT/'ios/App'/(n+'.swift') for n in ('ServerAddress','NativeGameInput','NativeGameCamera')]
        binary=work/'check'
        subprocess.run(['xcrun','swiftc','-j1','-whole-module-optimization','-module-cache-path',
            str(ROOT/'local-only/swift-modules'),*map(str,files),str(swift),'-o',str(binary)],check=True)
        subprocess.run([str(binary)],check=True)

if __name__=='__main__':main()
