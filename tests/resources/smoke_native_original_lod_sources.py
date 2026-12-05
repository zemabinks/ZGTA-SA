#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Render the original San Fierro jetty from supplied PC resources using the native Metal renderer."""
import argparse
import os
import platform
from pathlib import Path
import subprocess
import sys
import tempfile

import sys as _zgta_sys
from pathlib import Path as _zgta_Path
_ZGTA_ROOT = _zgta_Path(__file__).resolve().parents[2]
if str(_ZGTA_ROOT) not in _zgta_sys.path:
    _zgta_sys.path.insert(0, str(_ZGTA_ROOT))

from tests.resources.smoke_native_iso_avatar import ROOT, host_inputs


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('iso', type=Path)
    parser.add_argument('archive', type=Path, help='Original gta3.img')
    parser.add_argument('--simulator', metavar='UDID', help='Compile for iOS and run on this booted Simulator')
    parser.add_argument('--checkpoint', type=Path, nargs=2, metavar=('INDEX', 'PAYLOAD'),
                        help='Also verify a previously installed original animated LOD pack')
    parser.add_argument('--texture-pack', type=Path, help='An authored ZIP overriding original lodjetty_sfx material textures')
    args = parser.parse_args()
    inputs = [p.resolve(strict=True) for p in [args.iso, args.archive, *(args.checkpoint or [])]]
    output = ROOT / 'local-only/research/original-lod-sources'
    output.mkdir(parents=True, exist_ok=True)
    target = 'simulator' if args.simulator else 'host'
    subprocess.run([sys.executable, 'build_installer_bridge.py', '--platform', target], cwd=ROOT, check=True)
    sources, links = host_inputs(whole_section=True, verify_physics=True, platform_directory=target)
    sdk_flags = []
    launch = []
    environment = os.environ.copy()
    if args.texture_pack:
        key = 'SIMCTL_CHILD_ZGTA_TEST_LOD_TEXTURE_PACK' if args.simulator else 'ZGTA_TEST_LOD_TEXTURE_PACK'
        environment[key] = str(args.texture_pack.resolve(strict=True))
    if args.simulator:
        launch = ['xcrun', 'simctl', 'spawn', args.simulator]
        arch = platform.machine()
        if arch not in ('arm64', 'x86_64'):
            parser.error(f'Unsupported iOS Simulator architecture {arch!r}')
        sdk = subprocess.check_output(['xcrun', '--sdk', 'iphonesimulator', '--show-sdk-path'], text=True).strip()
        sdk_flags = ['-sdk', sdk, '-target', f'{arch}-apple-ios16.0-simulator']
        environment['SIMCTL_CHILD_ZGTA_TEST_SHADER_PATH'] = str(ROOT / 'ios/App/NativeRenderWareModel.metal')
    with tempfile.TemporaryDirectory(dir=output) as temporary:
        binary = Path(temporary) / 'check'
        subprocess.run(['xcrun', 'swiftc', *sdk_flags, '-parse-as-library', '-whole-module-optimization', '-j', '1',
                        '-num-threads', '1', '-module-cache-path', str(ROOT / 'local-only/research/iso-model-install/modules'),
                        '-D', 'ZGTA_ISO_SECTION', '-D', 'ZGTA_ISO_PHYSICS', '-I', 'native-installer/include',
                        '-I', 'native-physics/include', *sources, 'ios/App/NativeInstalledWorldGeometry.swift',
                        'ios/App/NativePersonalModLibrary.swift', 'ios/App/NativeModZIP.swift',
                        'tests/resources/smoke_native_original_lod_sources.swift', *links, '-o', binary],
                       cwd=ROOT, check=True)
        subprocess.run([*launch, binary, *inputs[:2], temporary, *inputs[2:]], cwd=ROOT, env=environment, check=True)


if __name__ == '__main__':
    main()
