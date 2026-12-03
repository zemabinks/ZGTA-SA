#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Exercise the native pack-generation cache and original pair-header decoder on a private test store."""
import argparse
import hashlib
import json
from pathlib import Path
import struct
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / 'local-only/research/packed-model-headers'


def block(source, signature):
    start = source.index(signature)
    pos = source.index('{', start) + 1
    level = 1
    while level:
        level += (source[pos] == '{') - (source[pos] == '}')
        pos += 1
    return source[start:pos]


def read_header(stream, offset, size, magic, limit, digest=None):
    stream.seek(offset)
    prefix = stream.read(44)
    assert len(prefix) == 44 and prefix[:8] == magic
    count, = struct.unpack_from('<I', prefix, 8)
    assert 0 < count <= limit and count + 44 <= size
    raw = stream.read(count)
    assert len(raw) == count and hashlib.sha256(raw).digest() == prefix[12:]
    if digest:
        assert prefix[12:].hex() == digest
    return json.loads(raw), 44 + count


def owned_rows(root):
    # Read only bounded, authenticated indexes. The actual nested header bytes are read in Swift.
    seed = root / 'installed-lae-section-v1.zgta'
    with seed.open('rb') as stream:
        primary, _ = read_header(stream, 0, seed.stat().st_size, b'ZGTA-LA4', 4 << 20)
    ids = [primary['adjacentReceiptID']] + primary['additionalReceiptIDs']
    index = 0
    for pack in primary['sectorPacks']:
        sizes = pack['bytesPerSector']
        assert 0 < len(sizes) <= 32 and len(ids[index:index + len(sizes)]) == len(sizes)
        identity = ''.join(f'{key}:{size}\n' for key, size in zip(ids[index:], sizes))
        assert hashlib.sha256(identity.encode()).hexdigest() == pack['digest']
        source = root / ('walking-world-' + pack['digest'] + '.zgtapack')
        assert source.stat().st_size == sum(sizes)
        rows, sectors = [], []
        with source.open('rb') as stream:
            start = 0
            for size in sizes:
                child, header_size = read_header(stream, start, size, b'ZGTA-LA4', 4 << 20, ids[index])
                sectors.append(dict(offset=start, extent=size, digest=ids[index]))
                index += 1
                offset = start + header_size + (child.get('loadingArtwork') or {}).get('bytes', 0)
                for m in child['models']:
                    extent = m['dataBytes']
                    assert extent > 0 and start <= offset and offset + extent <= start + size
                    digest = (m.get('streaming') or {}).get('dictionaryManifestDigest')
                    if len(rows) < 5 and m['textureOwner'] == m['id'] and digest and not m.get('animation'):
                        rows.append(dict(offset=offset, extent=extent, model=m['name'].lower() + '.dff',
                                         texture=m['dictionary'].lower() + '.txd', digest=digest))
                    offset += extent + m['collisionBytes'] + (m.get('animation') or {}).get('bytes', 0)
                start += size
        if len(rows) == 5:
            return source, pack['digest'], rows, sectors
    raise ValueError('No published pack with five pageable dictionary owners')


def synthetic(work):
    rows = []
    source = work / 'authored.pack'
    with source.open('wb') as stream:
        stream.write(bytes(127))
        for i in range(5):
            model, texture = f'object{i}.dff', f'object{i}.txd'
            payload = b'dt'
            empty = hashlib.sha256(b'').hexdigest()
            manifest = dict(schema=1, modelPath=model, texturePath=texture, modelBytes=1, textureBytes=1, rgbaBytes=0,
                            modelSHA256=hashlib.sha256(payload[:1]).hexdigest(), textureSHA256=hashlib.sha256(payload[1:]).hexdigest(),
                            rgbaSHA256=empty, dictionaryVersion=9, deviceID=2, textures=[])
            raw = json.dumps(manifest, separators=(',', ':')).encode()
            digest = hashlib.sha256(raw).digest()
            header = b'ZGTA-RW1' + struct.pack('<I', len(raw)) + digest + raw
            rows.append(dict(offset=stream.tell(), extent=len(header)+2, model=model, texture=texture, digest=digest.hex()))
            stream.write(header + payload)
        sectors = []
        for i in range(4):
            text = json.dumps(dict(schema=4, label=i)).encode()
            digest = hashlib.sha256(text).digest()
            prefix = b'ZGTA-LA4' + struct.pack('<I', len(text)) + digest
            sectors.append(dict(offset=stream.tell(), extent=len(prefix)+len(text)+1, digest=digest.hex()))
            stream.write(prefix + text + bytes(1))
    return source, hashlib.sha256(b'authored pack catalog').hexdigest(), rows, sectors


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--installed-store', type=Path)
    args = parser.parse_args()
    OUT.mkdir(parents=True, exist_ok=True)
    model = (ROOT / 'ios/App/NativeISOModelInstallation.swift').read_text()
    owner = (ROOT / 'ios/App/NativeISOGeographicSection.swift').read_text()
    resource = (ROOT / 'ios/App/NativeResourceManifest.swift').read_text()
    assert 'let pairs = pagingGeometry ? Headers(source: input, packDigest: pack.digest, slot: pack.number) : nil' in owner
    assert 'let headers = published && pagingGeometry && window != nil && expectedID != nil ? sectorHeaders : nil' in owner
    assert 'sectorHeaders?.containsHeader(at: window.start) != true' in owner
    assert 'let value = try JSONDecoder().decode(Manifest.self, from: header)' in owner
    assert 'if let digest = saved?.dictionaryManifestDigest' in owner and 'expectedDigest: digest, cache: pairHeaders, offset: offset' in owner
    constants = [line for line in model.splitlines() if any(f' let {name} =' in line for name in ('magic','sourceLimit','headerLimit','rgbaLimit','maxTextures'))]
    parts = ['import Foundation\nimport CryptoKit\nimport Darwin', 'enum NativeResourceManifest {',
             block(resource, '    static func validDigest('), '}', 'enum NativeISOModelInstallation {', *constants]
    # Only the file-read entry point is instrumented. The production validation and cache code are compiled verbatim.
    for sig in ['    struct SupplementRecord:', '    struct Manifest:', '    fileprivate struct TextureRecord:',
                '    fileprivate struct MipRecord:', '    private static func digest(', '    static func dictionaryIdentity(',
                '    final class PackManifestCache', '    static func readManifest(from file:', '    private static func readManifest(fileSize:',
                '    private static func openRegular(', '    private static func readExactly(', '    private static func posixError(']:
        body = block(model, sig)
        if 'func readExactly(' in sig:
            body = body.replace('var result = Data()', 'if file.fileDescriptor == watchedFD { sourceReads += 1 }\n        var result = Data()')
        parts.append(body)
    parts += ['private static func invalid(_ text: String) -> NSError { NSError(domain: text, code: 1) }', '}']
    region = (ROOT / 'ios/App/NativeISORegionInstallation.swift').read_text()
    exact = block(region, '    static func exact(_ size:')
    exact = exact.replace('guard size >= 0', 'if file.fileDescriptor == watchedFD { sourceReads += 1 }\n        guard size >= 0')
    parts += ['enum Section {', 'static func fail(_ reason: String) -> NSError { NSError(domain: reason, code: 1) }', exact, '}',
              'enum Geo {', 'static func fail(_ reason: String) -> NSError { Section.fail(reason) }',
              next(l for l in owner.splitlines() if 'static let magic =' in l), next(l for l in owner.splitlines() if 'let headerLimit =' in l),
              block(owner,'    private static func sectorHeader(').replace('private static func sectorHeader','static func sectorHeader'), '}']
    results = {}
    with tempfile.TemporaryDirectory(dir=OUT) as temp:
        work = Path(temp)
        mainfile = work / 'main.swift'
        mainfile.write_text('\n'.join(parts) + '\n' + Path(__file__).with_suffix('.swift').read_text())
        exe = work / 'check'
        subprocess.run(['xcrun','swiftc','-j','1','-num-threads','1','-module-cache-path',str(OUT/'modules'),str(mainfile),'-o',str(exe)], check=True)
        inputs = [('authored', synthetic(work))]
        if args.installed_store:
            inputs.append(('original', owned_rows(args.installed_store.resolve(strict=True))))
        for label, (source, digest, rows, sectors) in inputs:
            dst = work / label
            dst.mkdir()
            path = dst / 'rows.json'
            path.write_text(json.dumps(rows))
            (dst/'sectors.json').write_text(json.dumps(sectors))
            result = subprocess.run([str(exe), str(source), digest, str(path), str(dst)], check=True, capture_output=True, text=True)
            results[label] = json.loads(result.stdout)
            print(label, result.stdout.strip())
    (OUT/'latest.json').write_text(json.dumps(results, indent=2) + '\n')


if __name__ == '__main__':
    main()
