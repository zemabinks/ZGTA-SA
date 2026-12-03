#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Exercise the native converter using independently authored ISO9660 and BMP bytes."""
from pathlib import Path
import argparse
import struct
import subprocess
import tempfile

import sys as _zgta_sys
from pathlib import Path as _zgta_Path
_ZGTA_ROOT = _zgta_Path(__file__).resolve().parents[2]
if str(_ZGTA_ROOT) not in _zgta_sys.path:
    _zgta_sys.path.insert(0, str(_ZGTA_ROOT))

from tests.resources.smoke_native_game_files import ROOT, iso, record


def make_iso(*files):
    volume = iso([name for name, _ in files])
    offset = 20 * 2048 + 68
    sector = 21
    for name, payload in files:
        entry = record(name, extent=sector, length_bytes=len(payload))
        volume[offset:offset + len(entry)] = entry
        offset += len(entry)
        volume[sector * 2048:sector * 2048 + len(payload)] = payload
        sector += (len(payload) + 2047) // 2048
    return volume


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--metal", action="store_true", help="also render the verified local texture on a host GPU")
    args = parser.parse_args()
    out = ROOT / "local-only/research/iso-texture"
    out.mkdir(parents=True, exist_ok=True)
    subprocess.run(["python3", "build_installer_bridge.py", "--platform", "host"], cwd=ROOT, check=True)
    # Bottom-up RGB primaries and white, encoded in the BMP BGR order.
    pixels = bytes.fromhex("ff0000ffffff0000 0000ff00ff000000")
    bmp = (struct.pack("<2sIHHI", b"BM", 54 + len(pixels), 0, 0, 54)
           + struct.pack("<IiiHHIIIIII", 40, 2, 2, 1, 24, 0, len(pixels), 0, 0, 0, 0) + pixels)
    fixture = out / "TEXTURE-SAMPLE.iso"
    fixture.write_bytes(make_iso(("TEXTURE.BMP", bmp)))
    with tempfile.TemporaryDirectory(dir=out, prefix="run-") as temporary:
        work = Path(temporary)
        (work / "malformed.iso").write_bytes(make_iso(("TEXTURE.BMP", b"not an image")))
        (work / "missing.iso").write_bytes(make_iso(("README.TXT", b"no texture")))
        (work / "replacement.iso").write_bytes(make_iso(("TEXTURE.BMP", bmp[:54] + bytes(len(pixels)))))
        mesh = b"""v -1 -1 0
v 1 -1 0
v 1 1 0
v -1 1 0
vt 0 0
vt 1 0
vt 1 1
vt 0 1
f 1/1 2/2 3/3
f -4/-4 -2/-2 -1/-1
"""
        (work / "scene.iso").write_bytes(make_iso(("TEXTURE.BMP", bmp), ("MESH.OBJ", mesh)))
        files = ["native-installer/swift/NativeISOExtraction.swift", "native-installer/swift/NativeRawResourceSelection.swift",
                 "native-installer/swift/NativeISOMeshImport.swift", "native-installer/swift/NativeOBJMesh.swift",
                 "ios/App/NativeResourceManifest.swift", "ios/App/NativeResourceStore.swift", "ios/App/NativeISOTextureImport.swift",
                 "tests/resources/smoke_native_iso_texture.swift"]
        command = ["xcrun", "swiftc", "-parse-as-library", "-j", "1", "-num-threads", "1",
                   "-module-cache-path", str(out / "modules"), "-I", str(ROOT / "native-installer/include")]
        command += files + [str(ROOT / "local-only/native-installer/host/libzgtasa_installer.a"),
                            "-lz", "-o", str(work / "check")]
        subprocess.run(command, cwd=ROOT, check=True)
        check = [str(work / "check"), str(fixture), str(work)]
        if args.metal:
            check.append("--metal")
        subprocess.run(check, check=True, timeout=45)


if __name__ == "__main__":
    main()
