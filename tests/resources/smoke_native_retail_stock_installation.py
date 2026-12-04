#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Install and reopen original stock objects from a locally supplied PC disc."""

import argparse
from pathlib import Path
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[2]


def routine(source, signature):
    start = source.index(signature)
    opening = source.index('{', start)
    depth = 1
    end = opening + 1
    while depth:
        depth += (source[end] == '{') - (source[end] == '}')
        end += 1
    return source[start:end]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('iso', type=Path, help='Compatible original San Andreas PC disc image')
    parser.add_argument('--out', type=Path, default=ROOT / 'local-only/retail-stock-test')
    args = parser.parse_args()
    iso = args.iso.resolve(strict=True)
    output = args.out.resolve()
    output.mkdir(parents=True, exist_ok=True)
    subprocess.run([sys.executable, 'build_installer_bridge.py', '--platform', 'host'], cwd=ROOT, check=True)
    app = ROOT / 'ios/App'
    region = (app / 'NativeISORegionInstallation.swift').read_text()
    methods = ('static func exact(_ size:', 'static func digest(_ data:', 'private static func fail(_ description:')
    sources = [ROOT / 'native-installer/swift' / (name + '.swift') for name in (
        'NativeISOExtraction', 'NativeRawResourceSelection', 'NativeVER2Archive', 'NativeWorldPlacement',
    )]
    sources.extend(app / (name + '.swift') for name in (
        'NativeRawResourceLease', 'NativeResourceManifest', 'NativeResourceStore', 'NativeRenderWareDFF',
        'NativeRenderWareTXD', 'NativeRenderWareModel', 'NativeRenderWareCollision', 'NativeISOArchiveModel',
        'NativeISOModelInstallation', 'NativeSAMPRetailTexturePack', 'NativeSAMPInstalledAddOn',
        'NativeSAMPRetailStockCache',
    ))
    with tempfile.TemporaryDirectory(dir=output, prefix='build-') as name:
        work = Path(name)
        support = work / 'RegionReceiptPrimitives.swift'
        support.write_text('import Foundation\nimport CryptoKit\nenum NativeISORegionInstallation {\n' +
                           '\n'.join(routine(region, signature) for signature in methods) + '\n}\n')
        binary = work / 'stock-test'
        subprocess.run([
            'xcrun', 'swiftc', '-parse-as-library', '-whole-module-optimization', '-j', '1', '-num-threads', '1',
            '-module-cache-path', str(output / 'modules'), '-I', 'native-installer/include', *map(str, sources),
            str(support), str(Path(__file__).with_suffix('.swift')),
            'local-only/native-installer/host/libzgtasa_installer.a', '-lz', '-o', str(binary),
        ], cwd=ROOT, check=True, timeout=600)
        subprocess.run([str(binary), str(iso), str(output)], cwd=ROOT, check=True, timeout=600)


if __name__ == '__main__':
    main()
