#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Exercise Files-compatible archives and actual decoding with authored model data."""
import argparse
import io
from pathlib import Path
import subprocess
import sys
import zipfile

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))
from tests.resources.smoke_native_renderware_dff import chunk, pack
from tests.resources.test_native_renderware_txd import native, txd


def model(texture, frame_name=None):
    frame = pack('I12fiI', 1, 1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, -1, 0)
    name = chunk(0x253f2fe, frame_name + b'\0') if frame_name else b''
    frames = chunk(14, chunk(1, frame) + chunk(3, name))
    material_texture = chunk(6, chunk(1, pack('I', 0x1102)) + chunk(2, texture + b'\0') + chunk(2, b'\0') + chunk(3))
    material = chunk(7, chunk(1, pack('I4BII3f', 0, 255, 255, 255, 255, 0, 1, 1, 1, 1)) + material_texture + chunk(3))
    materials = chunk(8, chunk(1, pack('Ii', 1, -1)) + material)
    geometry = pack('HBBIII', 6, 1, 0, 1, 3, 1) + pack('6f', 0, 0, 1, 0, 0, 1) + pack('4H', 1, 0, 0, 2)
    geometry += pack('4fII9f', 0, 0, 0, 2, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1)
    geometries = chunk(26, chunk(1, pack('I', 1)) + chunk(15, chunk(1, geometry) + materials + chunk(3)))
    atomic = chunk(20, chunk(1, pack('4I', 0, 0, 5, 0)) + chunk(3))
    return chunk(16, chunk(1, pack('III', 1, 0, 0)) + frames + geometries + atomic + chunk(3))


class SequentialOutput(io.BytesIO):
    def seekable(self):
        return False

    def seek(self, *_):
        raise io.UnsupportedOperation("sequential ZIP output")


def collision(name, top):
    wall = pack('10f', 6, 0, 0, 0, -2, -2, -1, 2, 2, top)
    wall += pack('III6f', 0, 0, 1, -2, -2, -1, 2, 2, top) + bytes([4, 0, 0, 255])
    wall += pack('II', 0, 0)
    return pack('4sI22sH', b'COLL', len(wall) + 24, name, 42) + wall


def fixtures(folder):
    texture_name = "teal_grid"
    mesh = model(texture_name.encode())
    texture = txd([native(texture_name, 21, 2, 2, [bytes([160, 80, 20, 255]) * 4])])
    replacement = txd([native(texture_name, 21, 2, 2, [bytes([12, 210, 230, 255]) * 4])])
    with zipfile.ZipFile(folder / "Authored Models.zip", "w", zipfile.ZIP_DEFLATED) as archive:
        archive.writestr("ModLoader/Teal Grid/Marker.DFF", mesh)
        archive.writestr("modloader/Teal Grid/marker.TXD", texture)
        archive.writestr("ModLoader/Teal Grid/Readme.txt", "Authored model preview fixture.")
        archive.writestr("ModLoader/Teal Grid/Extra.TXD", texture)
        archive.writestr("ModLoader/Teal Grid/Unsupported.asi", "An inert test label.")
    output = SequentialOutput()
    with zipfile.ZipFile(output, "w", zipfile.ZIP_DEFLATED) as archive:
        archive.writestr("marker.dff", mesh)
        archive.writestr("marker.txd", replacement)
    (folder / "Replacement.zip").write_bytes(output.getvalue())
    with zipfile.ZipFile(folder / "Incomplete.zip", "w") as archive:
        archive.writestr("marker.dff", mesh)
    with zipfile.ZipFile(folder / "Wrong Texture.zip", "w") as archive:
        archive.writestr("marker.dff", model(b"missing_texture"))
        archive.writestr("marker.txd", texture)
    with zipfile.ZipFile(folder / "Texture Only.zip", "w", zipfile.ZIP_DEFLATED) as archive:
        alpha = bytes([12, 210, 230, 120]) * 4
        archive.writestr("ModLoader/Scenery/Extra.TXD", txd([native(texture_name.upper(), 21, 2, 2, [alpha])]))
    with zipfile.ZipFile(folder / "Malformed Texture.zip", "w") as archive:
        archive.writestr("extra.txd", b"invalid")
    for label, top in [("Collision Pack", 2), ("Collision Update", 3)]:
        with zipfile.ZipFile(folder / (label + ".zip"), "w", zipfile.ZIP_DEFLATED) as archive:
            archive.writestr("ModLoader/Scenery/shared.COL", collision(b"marker", top) + collision(b"other", 1))
    with zipfile.ZipFile(folder / "Duplicate Collision.zip", "w") as archive:
        archive.writestr("shared.col", collision(b"marker", 2) + collision(b"MARKER", 3))
    vehicle = model(texture_name.encode(), frame_name=b'chassis_dummy')
    with zipfile.ZipFile(folder / "Vehicle Pack.zip", "w", zipfile.ZIP_DEFLATED) as archive:
        archive.writestr("ModLoader/City Fleet/Infernus.DFF", vehicle)
        archive.writestr("ModLoader/City Fleet/Infernus.TXD", replacement)
        archive.writestr("ModLoader/City Fleet/Landstal.DFF", vehicle)
    with zipfile.ZipFile(folder / "Stored.zip", "w", zipfile.ZIP_STORED) as archive:
        archive.writestr("models/marker.dff", mesh)
        archive.writestr("models/marker.txd", texture)
    with zipfile.ZipFile(folder / "Ambiguous.zip", "w", zipfile.ZIP_DEFLATED) as archive:
        for variant in ["First", "Second"]:
            archive.writestr(variant + "/marker.dff", mesh)
            archive.writestr(variant + "/marker.txd", texture)
    raw = (folder / "Stored.zip").read_bytes()
    start = raw.index(mesh)
    (folder / "Corrupt.zip").write_bytes(raw[:start] + bytes([mesh[0] ^ 1]) + raw[start + 1:])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", type=Path, default=ROOT / "local-only/mod-library-test")
    args = parser.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    fixtures(args.out)
    app = ROOT / "ios/App"
    source_names = ['NativeModZIP', 'NativePersonalModLibrary', 'NativeRenderWareDFF', 'NativeRenderWareTXD',
                    'NativeRenderWareModel', 'NativeRenderWareCollision']
    binary = args.out / "test-mod-library"
    subprocess.run(["xcrun", "swiftc", "-j", "1", "-swift-version", "5", "-module-cache-path", str(args.out / "modules"),
                    *[str(app / (name + ".swift")) for name in source_names],
                    str(Path(__file__).with_suffix(".swift")), "-o", str(binary)], check=True)
    subprocess.run([binary, args.out], check=True)


if __name__ == "__main__":
    main()
