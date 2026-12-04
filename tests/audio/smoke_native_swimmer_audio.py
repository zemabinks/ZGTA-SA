#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Test swimmer voice ownership. Optionally mix locally owned PC clips to memory."""
import argparse
import os
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--game", type=Path, help="Local compatible PC installation")
    parser.add_argument("--fleet", type=Path, help="Previously verified local vehicle audio pack")
    args = parser.parse_args()
    if bool(args.game) != bool(args.fleet):
        parser.error("--game and --fleet must be supplied together")
    output = ROOT / "local-only/research/swimmer-audio"
    output.mkdir(parents=True, exist_ok=True)
    sources = ["NativeContactAudio", "NativeOriginalFootSFX", "NativeOriginalVehicleSFX",
               "NativeVehicleAudioDynamics", "NativeVehicleAudioSpatial", "NativeVehicleLoopAudio",
               "NativeAudioPanSweep", "NativeRateAudio"]
    with tempfile.TemporaryDirectory(dir=output) as temp:
        binary = Path(temp) / "swimmer-audio"
        env = dict(os.environ, TMPDIR=temp + "/")
        subprocess.run(["xcrun", "swiftc", "-j", "1", "-module-cache-path", str(output / "modules"),
                        *(ROOT / "ios/App" / (name + ".swift") for name in sources),
                        Path(__file__).with_suffix(".swift"), "-o", binary], check=True, env=env)
        inputs = [args.game, args.fleet] if args.game else []
        subprocess.run([binary, *inputs], check=True, env=env)

if __name__ == "__main__":
    main()
