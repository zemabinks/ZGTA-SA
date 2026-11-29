#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Validate the on-device installer and offline radio against an explicitly supplied PC disc.

The private output must be new and have room for the original station packs.
The resulting audio resources are intentionally excluded from source control.
"""
import argparse
from pathlib import Path
import platform
import subprocess


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("iso", type=Path)
    parser.add_argument("private_output", type=Path)
    parser.add_argument("--simulator", metavar="UDID", help="Compile for iOS and run on this booted Simulator")
    args = parser.parse_args()
    root = Path(__file__).resolve().parents[2]
    iso = args.iso.resolve(strict=True)
    output = args.private_output.resolve()
    if not output.is_relative_to((root / "local-only").resolve()):
        parser.error("Choose a fresh private directory under local-only.")
    output.mkdir(parents=True, exist_ok=False)
    app = root / "ios/App"
    native = root / "native-installer/swift"
    files = [app / (name + ".swift") for name in [
        "NativeResourceManifest", "NativeResourceStore", "NativeRawResourceLease", "NativeRawResourceStore",
        "NativeRadioArchive", "NativeRadioProgram", "NativeOriginalRadioTimeline", "NativeRadioPCMWindow",
        "NativeLocalRadioProvider", "ServerAddress", "NativeRadioPlayback"]]
    files.extend(native / name for name in ["NativeISOExtraction.swift", "NativeRawResourceSelection.swift"])
    arch = platform.machine()
    sdk_flags = []
    launch = []
    audio_target = f"macos-{arch}"
    installer_target = "host"
    if args.simulator:
        sdk = subprocess.check_output(
            ["xcrun", "--sdk", "iphonesimulator", "--show-sdk-path"], text=True
        ).strip()
        sdk_flags = ["-sdk", sdk, "-target", f"{arch}-apple-ios16.0-simulator"]
        launch = ["xcrun", "simctl", "spawn", args.simulator]
        audio_target = f"ios-simulator-{arch}"
        installer_target = "simulator"
    exe = output / "check-radio"
    subprocess.run(["xcrun", "swiftc", *sdk_flags, "-swift-version", "5", "-parse-as-library", "-j1", "-whole-module-optimization",
                    "-num-threads", "1", "-module-cache-path", output / "modules",
                    "-I", root / "native-audio/include", "-I", root / "native-installer/include",
                    *files, Path(__file__).with_suffix(".swift"),
                    root / "local-only/native-audio/targets" / audio_target / "libzgtasa_native_audio.a",
                    root / "local-only/native-installer" / installer_target / "libzgtasa_installer.a",
                    "-lz", "-lm", "-o", exe], check=True)
    subprocess.run([*launch, exe, "install", iso, output / "store"], check=True)
    subprocess.run([*launch, exe, "reopen", output / "no-source-mounted", output / "store"], check=True)


if __name__ == "__main__":
    main()
