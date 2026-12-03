#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Exercise installed door and driving animations against user-supplied original resources."""
import argparse
from pathlib import Path
import subprocess
import tempfile


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("handling",type=Path,help="Original PC data/handling.cfg")
    parser.add_argument("riders",type=Path,help="Owner-local prepared riders.json")
    parser.add_argument("clips",type=Path,help="Owner-local prepared animations.clips.bin")
    args=parser.parse_args()
    root=Path(__file__).resolve().parents[2]
    app=root/"ios/App"
    with tempfile.TemporaryDirectory(prefix="zgta-door-families-") as directory:
        work=Path(directory)
        library=work/"OriginalClipLibrary.swift"
        actor=(app/"NativeSkeletalActor.swift").read_text()
        library.write_text(actor[:actor.index("struct NativeSkinVertex")].replace("import Metal\n",""))
        binary=work/"doors"
        subprocess.run(["xcrun","swiftc","-j1","-parse-as-library","-module-cache-path",work/"modules",
                        library,app/"NativeRiderAnimation.swift",root/"native-installer/swift/NativeOriginalVehicleHandling.swift",
                        root/"native-installer/swift/NativeVER2Archive.swift",app/"NativeRenderWareDFF.swift",
                        app/"NativeRenderWareCollision.swift",app/"NativeOriginalCarPhysics.swift",
                        app/"NativeInstalledCarRider.swift",Path(__file__).with_suffix(".swift"),"-o",binary],check=True)
        subprocess.run([binary,args.handling,args.riders,args.clips],check=True)


if __name__=="__main__":
    main()
