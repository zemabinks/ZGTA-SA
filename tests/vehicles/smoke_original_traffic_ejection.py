#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Compare the native victim phase against a supplied original PED.IFP and prepared rider tables."""
import argparse
import json
from pathlib import Path
import subprocess
import sys
import tempfile

root = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(root))
from tools.assets.prepare_native_animations import clips_from_anp3

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("ped_ifp", type=Path)
    parser.add_argument("riders", type=Path)
    args = parser.parse_args()
    names = {stem + side for stem in ("car_open_", "car_jacked", "car_ljacked") for side in ("lhs","rhs")}
    table = {}
    for name, (duration, tracks) in clips_from_anp3(args.ped_ifp, names).items():
        point = tracks[0][0][2]
        assert point is not None and duration > 0
        table["ped/" + name] = dict(duration=duration, root=point)
    with tempfile.TemporaryDirectory(prefix="traffic-driver-") as folder:
        work = Path(folder)
        data = work / "original-measurements.json"
        data.write_text(json.dumps(table))
        subprocess.run(["xcrun","swiftc","-j1","-parse-as-library","-module-cache-path",str(work/"modules"),
                        str(root/"ios/App/NativeRiderAnimation.swift"), str(Path(__file__).with_suffix(".swift")),
                        "-o",str(work/"run")], check=True)
        subprocess.run([work/"run",args.riders.absolute(),data],check=True)

if __name__ == "__main__":
    main()
