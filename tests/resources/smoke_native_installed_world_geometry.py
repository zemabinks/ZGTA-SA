#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Exercise Metal streaming from original, already installed local region receipts."""
import argparse
import errno
import hashlib
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

import sys as _zgta_sys
from pathlib import Path as _zgta_Path
_ZGTA_ROOT = _zgta_Path(__file__).resolve().parents[2]
if str(_ZGTA_ROOT) not in _zgta_sys.path:
    _zgta_sys.path.insert(0, str(_ZGTA_ROOT))

from tests.resources.smoke_native_iso_avatar import ROOT, host_inputs


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("receipt_store", type=Path, help="Directory with a verified original primary region and linked adjacent regions")
    parser.add_argument("--require-lod", action="store_true", help="Require an actual near/far linked pair from the saved district")
    parser.add_argument("--paged", action="store_true", help="Exercise the gameplay reader and the same Metal frames with disk-backed models")
    parser.add_argument("--cancel-only", action="store_true", help="Check cancellation on the verified original scene without repeating the streaming replay")
    parser.add_argument("--stock-spawn-jump", action="store_true", help="Exercise walking and takeoff against the original Las Venturas spawn geometry")
    parser.add_argument("--collision-pack", type=Path, help="Exercise an authored laeroad39 COL overlay on an original placement")
    args = parser.parse_args()
    source = args.receipt_store.resolve(strict=True)
    if not (source / "installed-lae-section-v1.zgta").is_file():
        parser.error("Missing original primary region receipt")
    destination = ROOT / "local-only/research/iso-model-game-files/geometry-residency"
    destination.mkdir(parents=True, exist_ok=True)
    files, links = host_inputs(True, True)
    files.extend(["ios/App/NativeCharacterMotor.swift", "ios/App/NativeRapierCharacterQueries.swift",
                  "ios/App/NativeCharacterController.swift", "ios/App/NativeInstalledWorldGeometry.swift",
                  "ios/App/NativePersonalModLibrary.swift", "ios/App/NativeModZIP.swift",
                  "tests/resources/smoke_native_installed_world_geometry.swift"])
    with tempfile.TemporaryDirectory(dir=destination, prefix="host-") as temp:
        temp = Path(temp)
        # The installer constructor prepares its working subdirectories. Keep
        # the original installation read-only by building this private view of it.
        store = temp / "store"
        store.mkdir()
        for item in [source / "installed-lae-section-v1.zgta", *source.glob("walking-east-*.zgta"),
                     *source.glob("walking-world-*.zgtapack")]:
            if item.is_symlink() or not item.is_file():
                raise ValueError("Expected regular committed resource")
            try:
                os.link(item, store / item.name)
            except OSError as error:
                if error.errno not in (errno.EXDEV, errno.EPERM):
                    raise
                shutil.copyfile(item, store / item.name)
        swift = [shutil.copyfile(ROOT / f, temp / Path(f).name) for f in files]
        command = ["xcrun", "swiftc", "-parse-as-library", "-whole-module-optimization", "-j", "1", "-num-threads", "1",
                   "-module-cache-path", str(ROOT / "local-only/research/iso-model-install/modules"),
                   "-I", "native-installer/include", "-I", "native-physics/include"]
        # Reopen multiple genuine stores with the same binary when all source,
        # compiler, options and linked bridge bytes match the first verified run.
        key = hashlib.sha256(subprocess.check_output(["xcrun","swiftc","--version"]))
        for rel, frozen in zip(files, swift):
            key.update(rel.encode())
            key.update(frozen.read_bytes())
        for flag in command + links:
            key.update(str(flag).encode())
        libraries = [ROOT / "local-only/native-installer/host/libzgtasa_installer.a", Path(links[links.index("-L") + 1]) / "libzgtasa_native_physics.a"]
        for library in libraries:
            with library.open("rb") as stream:
                for block in iter(lambda: stream.read(1024*1024), b""):
                    key.update(block)
        binary = destination / ("residency-" + key.hexdigest())
        if not binary.is_file():
            linked = temp / "residency"
            subprocess.run(command + swift + links + ["-o", str(linked)], cwd=ROOT, check=True)
            linked.replace(binary)
        flags = [flag for flag, enabled in [("--require-lod", args.require_lod), ("--paged", args.paged),
                                            ("--cancel-only", args.cancel_only), ("--stock-spawn-jump", args.stock_spawn_jump)] if enabled]
        if args.collision_pack:
            flags.extend(["--collision-pack", str(args.collision_pack.resolve(strict=True))])
        subprocess.run([str(binary), str(store), *flags], cwd=ROOT, check=True)


if __name__ == "__main__":
    main()
