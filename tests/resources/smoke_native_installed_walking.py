#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Test local ped movement, falls and coverage on two source-matched original PC roads."""
import argparse
import json
from hashlib import sha256
from pathlib import Path
import platform
import shutil
import subprocess
import tempfile


ROOT = Path(__file__).resolve().parents[2]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("text_ipl", type=Path)
    parser.add_argument("bridge_col", type=Path)
    parser.add_argument("road_col", type=Path)
    parser.add_argument("ide", type=Path)
    parser.add_argument("neighbour_ipl", type=Path)
    parser.add_argument("neighbour_col", type=Path)
    parser.add_argument("--water", type=Path, help="Optional actual original water.dat for a covered water-only swim")
    media = [path.resolve(strict=True) for path in vars(parser.parse_args()).values() if path is not None]
    library = ROOT / "local-only/native-physics" / ("macos-" + platform.machine())
    subprocess.run(["python3", "native-physics/source_stamp.py", "check", str(library)], cwd=ROOT, check=True)
    subprocess.run(["python3", "build_installer_bridge.py", "--platform", "host", "--check"], cwd=ROOT, check=True)
    work = ROOT / "local-only/research/world-placement-import"
    work.mkdir(parents=True, exist_ok=True)
    paths = [f"ios/App/{name}.swift" for name in (
        "NativeInstalledSectionCollision", "NativeCharacterController", "NativeCharacterMotor", "NativeWorldWater", "NativeSwimController",
        "NativeRapierCharacterQueries", "NativeRenderWareCollision", "NativeRenderWareCollisionWorld", "SwiftRapierWorld",
    )] + [f"native-installer/swift/{name}.swift" for name in (
        "NativeWorldPlacement", "NativeWorldStreamIPL", "NativeISOExtraction", "NativeRawResourceSelection",
    )] + ["native-installer/tests/world_collision.swift"]
    with tempfile.TemporaryDirectory(dir=work, prefix="coverage-inputs-") as temporary:
        source = Path(temporary)
        frozen = [shutil.copyfile(ROOT / path, source / Path(path).name) for path in paths]
        hashes = {path: sha256(item.read_bytes()).hexdigest() for path, item in zip(paths, frozen)}
        binary = work / "coverage-fall-smoke"
        subprocess.run([
            "xcrun", "swiftc", "-parse-as-library", "-j", "1", "-num-threads", "1", "-whole-module-optimization",
            "-module-cache-path", str(work / "host-modules"), "-I", "native-physics/include", "-I", "native-installer/include",
            *frozen, "-L", str(library), "-lzgtasa_native_physics", "local-only/native-installer/host/libzgtasa_installer.a",
            "-lz", "-framework", "Security", "-framework", "CoreFoundation", "-o", str(binary),
        ], check=True, cwd=ROOT)
        result = subprocess.run([str(binary), *media], cwd=ROOT, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
        print(result.stdout, end="")
        (work / "coverage-fall-regression.log").write_text(result.stdout)
        result.check_returncode()
        (work / "coverage-fall-sources.json").write_text(json.dumps(hashes, indent=2, sort_keys=True) + "\n")


if __name__ == "__main__":
    main()
