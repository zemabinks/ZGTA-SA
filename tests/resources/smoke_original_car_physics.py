#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Build the host equivalent of the device car converter, with two explicitly supplied owner-local inputs."""
import argparse
import os
from pathlib import Path
import platform
import shutil
import subprocess
import tempfile

p = argparse.ArgumentParser()
p.add_argument("source", type=Path, help="directory containing infernus.dff, data/vehicles.ide and data/handling.cfg")
p.add_argument("browser_physics", type=Path, help="independently prepared vehicles.physics.json")
p.add_argument("--road", type=Path, help="original laeroad39 COL record for an actual Rapier drive")
p.add_argument("--cab-directory", type=Path, help="local directory containing original taxi.dff and cabbie.dff")
a = p.parse_args()
root = Path(__file__).resolve().parents[2]
sources = [root / "ios/App" / (name + ".swift") for name in (
    "NativeOriginalCarPhysics", "NativeRenderWareDFF", "NativeRenderWareCollision",
    "NativeVehicleDynamics", "NativeVehicleForces", "NativeFlightDynamics", "NativeVehicleBuoyancy")]
sources += [root / "native-installer/swift/NativeOriginalVehicleHandling.swift", Path(__file__).with_suffix(".swift").resolve()]
extra = []
if a.road:
    names = ("SwiftRapierWorld", "NativeGroundVehicle", "NativeOtherVehicles", "NativeVehicleDamage",
             "NativeVehicleDamageController", "NativeBikeDynamics", "NativeUnattendedVehicle",
             "NativeTrainDynamics", "NativeRenderWareCollisionWorld")
    sources.extend(root / "ios/App" / (name + ".swift") for name in names)
    lib = root / ("local-only/native-physics/macos-" + platform.machine())
    extra = ["-D", "INSTALLED_CAR_RAPIER", "-I", str(root / "native-physics/include"),
             "-L", str(lib), "-lzgtasa_native_physics", "-framework", "Security", "-framework", "CoreFoundation"]
with tempfile.TemporaryDirectory(prefix="owned-car-solver-") as work:
    staging = Path(work)
    files = [shutil.copy2(s, staging / s.name) for s in sources]
    binary = staging / "solver"
    subprocess.run(["xcrun", "swiftc", "-j1", "-whole-module-optimization",
                    "-module-cache-path", str(root / "local-only/native-physics/swift-module-cache"), *extra, *files, "-o", binary], check=True)
    settings = os.environ.copy()
    if a.cab_directory:
        settings["ZGTA_PHYSICS_CAB_DIRECTORY"] = str(a.cab_directory.resolve(strict=True))
    subprocess.run([binary, a.source.resolve(), a.browser_physics.absolute(), *([a.road.resolve()] if a.road else [])], env=settings, check=True)
