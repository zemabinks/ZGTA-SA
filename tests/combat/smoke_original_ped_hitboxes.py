#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Owner PC collision-node data against original DFF/IFP skin-palette poses."""
import argparse
import hashlib
import json
import math
import os
from pathlib import Path
import struct
import subprocess
import tempfile
import time

ROOT = Path(__file__).resolve().parents[2]


def block(source, marker):
    start = source.index(marker)
    end = source.index('{', start) + 1
    depth = 1
    while depth:
        depth += (source[end] == '{') - (source[end] == '}')
        end += 1
    return source[start:end].replace('private ', '')


def reference(executable):
    data = executable.read_bytes()
    identity = hashlib.sha256(data).hexdigest()
    assert identity == '8c609f108ad737deffbd0d17c702f5974d290c4379de742277b809f80350da1c'
    assert data[:2] == b'MZ' and len(data) <= 32 << 20
    u16 = lambda at: struct.unpack_from('<H', data, at)[0]
    u32 = lambda at: struct.unpack_from('<I', data, at)[0]
    pe = u32(60)
    assert 64 <= pe <= len(data) - 24 and data[pe:pe+4] == b'PE\0\0'
    assert u16(pe+4) == 0x14c and u16(pe+24) == 0x10b
    count, optional = u16(pe+6), u16(pe+20)
    start = pe+24+optional
    assert 1 <= count <= 96 and optional >= 96 and start+count*40 <= len(data)
    rva = 0x8a6308-u32(pe+24+28)
    offsets = []
    for index in range(count):
        at = start+index*40
        address, size, offset = u32(at+12), u32(at+16), u32(at+20)
        assert offset+size <= len(data)
        if address <= rva and rva+336 <= address+size:
            assert data[at:at+8].split(b'\0')[0] == b'.data'
            offsets.append(offset+rva-address)
    assert len(offsets) == 1
    table = data[offsets[0]:offsets[0]+336]
    nodes = []
    for index in range(12):
        padding, bone, piece, x, y, z, radius = struct.unpack_from('<Iiiffff', table, index*28)
        assert padding == 0 and 1 <= bone <= 54 and 3 <= piece <= 9
        assert all(math.isfinite(v) and abs(v) < 2 for v in (x,y,z,radius)) and 0 < radius < 1
        nodes.append(dict(bone=bone, piece=piece, centre=[x,y,z], radius=radius))
    return dict(executableSHA256=identity, tableSHA256=hashlib.sha256(table).hexdigest(),
                fileOffset=offsets[0], nodes=nodes)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--owned-game', type=Path, required=True)
    parser.add_argument('--output', type=Path)
    args = parser.parse_args()
    game = args.owned_game.resolve()
    out = (args.output or ROOT/'local-only/research/ped-hit-collision'/str(time.time_ns())).resolve()
    assert out.is_relative_to(ROOT/'local-only'), 'Original-data test output must stay private'
    out.mkdir(parents=True, exist_ok=False)
    expected = reference(game/'gta_sa.exe')
    app = ['NativeRenderWareDFF','NativeRenderWareTXD','NativeRenderWareModel',
           'NativeRenderWareSkeleton','NativeRenderWarePedModel','NativeActorAnimation',
           'NativeFootAnimation','NativeGunAnimation','NativeFlightAnimation','NativeSwimAnimation',
           'NativeRiderAnimation','NativeSkeletalActor','NativeAmbientPedestrianProtocol',
           'NativeAmbientTrafficProtocol','NativeOrdinaryShot','NativeLocalShots',
           'NativeLocalShotMesh','NativeLocalShotPackets','NativeMelee']
    files = [ROOT/'ios/App'/(name+'.swift') for name in app]
    files += [ROOT/'native-installer/swift'/(name+'.swift') for name in
              ['NativeISOExtraction','NativeRawResourceSelection','NativeVER2Archive','NativeIFPAnimation']]
    fixture=Path(__file__).with_suffix('.swift')
    renderer=ROOT/'ios/App/NativeWorldRenderer.swift'
    held = {str(p): hashlib.sha256(p.read_bytes()).hexdigest() for p in [*files, fixture, renderer, Path(__file__)]}
    originals = [game/'models/gta3.img', game/'anim/ped.ifp', game/'gta_sa.exe']
    identity = {str(p): (p.stat().st_ino,p.stat().st_size,p.stat().st_mtime_ns) for p in originals}
    with tempfile.TemporaryDirectory(dir=out, prefix='verify-') as name:
        work = Path(name)
        carrier=fixture.read_text()
        for marker,token in [
            ('    private var installedPoliceFootTarget:', '// ACTUAL_POLICE_FOOT_TARGET'),
            ('    private func installedOwnFootShotPerson(', '// ACTUAL_OWN_SHOT_PERSON'),
            ('    private func shotSpheres(', '// ACTUAL_SHOT_SPHERES'),
            ('    private static func translation(', '// ACTUAL_TRANSLATION'),
            ('    private static func rotationZ(', '// ACTUAL_ROTATION_Z'),
        ]:
            carrier=carrier.replace(token,block(renderer.read_text(),marker))
        body=block(renderer.read_text(),'    private func installedOwnFootShotPerson(')
        assert not any(token in body for token in ['.update(','.advance(','.step(','scopedCameraHidesPlayer','localTrafficPedestrian('])
        gate=work/'Gate.swift';gate.write_text(carrier)
        (work/'original-nodes.json').write_text(json.dumps(expected))
        command = ['xcrun','swiftc','-parse-as-library','-Onone','-j','1','-num-threads','1',
                   '-module-cache-path',os.environ.get('SWIFT_MODULECACHE_PATH',str(ROOT/'local-only/swift-modules')),
                   '-I',str(ROOT/'native-installer/include'),*map(str,files),str(gate),
                   str(ROOT/'local-only/native-installer/host/libzgtasa_installer.a'),'-lz','-o',str(work/'verify')]
        with (out/'body-build.log').open('w') as log:
            subprocess.run(command,stdout=log,stderr=subprocess.STDOUT,check=True,timeout=600)
        run = subprocess.run([str(work/'verify'),str(game),str(work/'original-nodes.json'),str(out)],
                             capture_output=True,text=True,timeout=120)
        (out/'body-run.log').write_text(run.stdout+run.stderr)
        print(run.stdout+run.stderr,end='')
        run.check_returncode()
    assert all(hashlib.sha256(Path(p).read_bytes()).hexdigest() == sha for p,sha in held.items())
    assert all((Path(p).stat().st_ino,Path(p).stat().st_size,Path(p).stat().st_mtime_ns) == value for p,value in identity.items())
    report = json.loads((out/'body-report.json').read_text())
    report.update(sourceAndOriginalInputsHeld=True,sourceHashes=held,
                  originalExecutableSHA256=expected['executableSHA256'],originalTableSHA256=expected['tableSHA256'],
                  scope='Actual original PC collision-node table and original DFF/IFP poses; palette-derived reference and native ray hits. Phone/retail gameplay remains separate.')
    (out/'body-report.json').write_text(json.dumps(report,indent=2)+'\n')


if __name__ == '__main__':
    main()
