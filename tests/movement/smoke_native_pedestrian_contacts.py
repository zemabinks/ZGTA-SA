#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Use the installed host Rapier bridge to check pedestrian contact bodies."""
from pathlib import Path
import platform
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[2]


def main():
    library = ROOT / "local-only/native-physics" / ("macos-" + platform.machine())
    subprocess.run([sys.executable, "native-physics/source_stamp.py", "check", library], cwd=ROOT, check=True)
    output = ROOT / "local-only/research/pedestrian-contacts"
    output.mkdir(parents=True, exist_ok=True)
    names = ("NativeAmbientPedestrianProtocol", "NativeAmbientPedestrianPaths", "NativeAmbientPedestrians",
             "NativeAmbientPedestrianBodies", "NativeAmbientTrafficBodies", "SwiftRapierWorld",
             "NativeCharacterMotor", "NativeRapierCharacterQueries")
    inputs = [ROOT / "ios/App" / (name + ".swift") for name in names]
    with tempfile.TemporaryDirectory(dir=output) as temporary:
        binary = Path(temporary) / "check"
        subprocess.run(["xcrun", "swiftc", "-j", "1", "-parse-as-library", "-whole-module-optimization", "-Onone",
                        "-module-cache-path", output / "modules",
                        "-I", ROOT / "native-physics/include", *inputs, Path(__file__).with_suffix(".swift"),
                        "-L", library, "-lzgtasa_native_physics", "-framework", "Security", "-framework", "CoreFoundation",
                        "-o", binary], cwd=ROOT, check=True)
        subprocess.run([binary], check=True)


if __name__ == "__main__":
    main()
