#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Exercise vehicle rendering and seated playback with explicit, private original source files."""
import argparse
from pathlib import Path
import shutil
import subprocess
import tempfile
import sys as _zgta_sys
from pathlib import Path as _zgta_Path
_ZGTA_ROOT = _zgta_Path(__file__).resolve().parents[2]
if str(_ZGTA_ROOT) not in _zgta_sys.path:
    _zgta_sys.path.insert(0, str(_ZGTA_ROOT))

from tests.resources.smoke_native_iso_avatar import clip_names, reference

p = argparse.ArgumentParser()
p.add_argument("vehicle", type=Path)
p.add_argument("browser_physics", type=Path)
p.add_argument("ped_ifp", type=Path)
a = p.parse_args()
root = Path(__file__).resolve().parents[2]
names = ("NativeOriginalCarPhysics","NativeRenderWareDFF","NativeRenderWareTXD","NativeRenderWareCollision",
         "NativeRenderWareModel","NativeRenderWareVehicle","NativeSkeletalActor","NativeInstalledCarRider",
         "NativeRiderAnimation","NativeRiderPlayback","NativeBoardingAnimation","NativeActorAnimation","NativeFootAnimation",
         "NativeGunAnimation","NativeFlightAnimation","NativeSwimAnimation","NativeVehiclePaint","NativeVehicleRig","NativeInstalledVehicleRig")
sources = [root / "ios/App" / (name + ".swift") for name in names]
sources += [root / "native-installer/swift/NativeOriginalVehicleHandling.swift",Path(__file__).with_suffix(".swift")]
with tempfile.TemporaryDirectory(prefix="original-infernus-rider-") as temporary:
    work = Path(temporary)
    files = [shutil.copy2(source, work / source.name) for source in sources]
    binary, clips = work / "run", work / "ped.clp1"
    clips.write_bytes(reference(a.ped_ifp, clip_names(a.ped_ifp)))
    subprocess.run(["xcrun","swiftc","-j1","-whole-module-optimization","-module-cache-path",
                    str(root / "local-only/native-physics/swift-module-cache"),*files,"-o",binary],check=True)
    subprocess.run([binary,a.vehicle.resolve(),a.browser_physics.absolute(),clips],check=True)
