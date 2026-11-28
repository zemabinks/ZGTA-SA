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
    exe = output / "check-radio"
    subprocess.run(["xcrun", "swiftc", "-swift-version", "5", "-parse-as-library", "-j1", "-whole-module-optimization",
                    "-num-threads", "1", "-module-cache-path", output / "modules",
                    "-I", root / "native-audio/include", "-I", root / "native-installer/include",
                    *files, Path(__file__).with_suffix(".swift"),
                    root / f"local-only/native-audio/targets/macos-{platform.machine()}/libzgtasa_native_audio.a",
                    root / "local-only/native-installer/host/libzgtasa_installer.a", "-lz", "-lm", "-o", exe], check=True)
    subprocess.run([exe, "install", iso, output / "store"], check=True)
    subprocess.run([exe, "reopen", output / "no-source-mounted", output / "store"], check=True)


if __name__ == "__main__":
    main()
