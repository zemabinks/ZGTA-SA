#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Drive the normal installed-view mouse handler through connection, input and camera ownership changes."""
from pathlib import Path
import argparse
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]


def method(source, marker):
    start = source.index(marker)
    brace = source.index('{', start)
    depth = 1
    end = brace + 1
    while depth:
        depth += (source[end] == '{') - (source[end] == '}')
        end += 1
    return source[start:end].replace('private ', '')


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--source',type=Path,default=ROOT)
    parser.add_argument('--output',type=Path,default=ROOT/'local-only/research/mouse-look')
    parser.add_argument('--sdk-typecheck',action='store_true')
    args=parser.parse_args();src=args.source/'ios/App';args.output.mkdir(parents=True,exist_ok=True)
    vc=(src/'NativeGameViewController.swift').read_text();renderer=(src/'NativeWorldRenderer.swift').read_text()
    has_mouse='mouseMovedHandler =' in vc
    if has_mouse:
        assert 'updateMouseLook(enabled: false)' in method(vc,'private func resetControls()')
        assert 'if availableMouseInput != nil { updateMouseLook(enabled: acceptsInput && canUseMouseLook) }' in method(vc,'func tick(')
        assert 'startMouseDiscovery()' in method(vc,'override func viewDidLoad()')
        assert 'resetControls()' in method(vc,'override func present(')
        assert 'resetControls()' in method(vc,'private func stopGame(')
        assert 'resetControls()' in method(vc,'private func applicationResigned(')
        assert 'resetControls()' in method(vc,'private func setDrivingControls(')
        assert 'renderer?.cancelCameraInput()' in method(vc,'private func resetControls()')
        assert 'mouseLookInput?.mouseMovedHandler = nil' in method(vc,'deinit {')
    actor = ''.join(method(vc, x)+'\n' for x in ['override var prefersPointerLocked:', 'private var canUseMouseLook:', 'private var mouseOwnsCameraLook:', 'private func startMouseDiscovery()', 'private func mouseDevicesChanged()', 'private func updateMouseLook(']) if has_mouse else 'override var prefersPointerLocked:Bool {false}; func startMouseDiscovery(){}; func updateMouseLook(enabled:Bool){}'
    has_drag = 'func dragFootLook(' in renderer
    methods = ['var acceptsMouseLook:', 'var acceptsFootMouseLook:', 'func lookMouse(', 'func lookInstalledWalk(', 'func cancelCameraInput()']
    if 'private var vehicleFollowCameraActive:' in renderer:
        methods.append('private var vehicleFollowCameraActive:')
    if has_drag: methods.append('func dragFootLook(')
    look = ''.join(method(renderer,x)+'\n' for x in methods) if has_mouse else ''
    template = Path(__file__).with_suffix('.swift').read_text()
    # Check the actual UIKit/GC axis and time conversions used in gameplay before exercising them below.
    if has_drag:
        assert 'usesFootLookDrag(in: context.mode) ? CGPoint.zero : lookStick.value' in vc
        assert 'usesFootLookDrag(in: self.bindingMode)' in vc and 'self.renderer?.dragFootLook(travel' in vc
    elif 'func dragFootPitch(' in renderer:
        assert 'usesTouchPitchDrag(in: context.mode) ? 0 : Float(-lookStick.value.y)' in vc
    else:
        assert 'var lookVertical = Float(-lookStick.value.y)' in vc
    assert 'lookVertical = right.y' in vc
    assert 'gameCamera.lookAnalog(x: turn,y: -lookVertical,delta: delta,' in renderer
    resources=[src/'NativeGameCamera.swift',src/'NativeGameInput.swift',src/'ServerAddress.swift']
    flags=['xcrun','swiftc','-j','1','-swift-version','5','-module-cache-path',str(args.output/'modules')]
    if has_drag: flags.extend(['-D','RELATIVE_FOOT_LOOK'])
    with tempfile.TemporaryDirectory(dir=args.output) as folder:
        work=Path(folder);source=work/'main.swift'
        source.write_text(template.replace('// RENDERER',look).replace('// OWNER',actor))
        subprocess.run([*flags,*resources,source,'-o',work/'check'],check=True)
        subprocess.run([work/'check'],check=True)
        if args.sdk_typecheck:
            sdk=subprocess.check_output(['xcrun','--sdk','iphoneos','--show-sdk-path'],text=True).strip()
            subprocess.run([*flags,'-D','CHECK_IPHONE_SDK','-typecheck','-sdk',sdk,'-target','arm64-apple-ios16.0',*resources,source],check=True)

if __name__=='__main__':main()
