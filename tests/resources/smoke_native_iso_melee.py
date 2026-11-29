#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Upgrade an isolated APFS clone using an owner-supplied compatible PC ISO.

Requires macOS/Xcode/Metal and an existing complete native Resources-v1 folder.
The source installation and ISO remain unchanged. All generated assets, cloned
resources and reports remain in ignored local-only/. No Mac asset server is used.
Normal iOS controls, Files selection and retail gameplay are separate acceptance.
"""
from pathlib import Path
import argparse
import hashlib
import json
import subprocess
import sys
import time

ROOT = Path(__file__).resolve().parents[2]
if str(ROOT) not in sys.path: sys.path.insert(0, str(ROOT))
from tests.resources.smoke_native_iso_avatar import host_inputs


def stamp(path):
    s = path.stat()
    return [s.st_dev, s.st_ino, s.st_size, s.st_mtime_ns, s.st_ctime_ns]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('iso', type=Path)
    parser.add_argument('installation', type=Path, help='Owner-local complete Resources-v1 folder; never modified')
    parser.add_argument('--legacy-archive', type=Path, help='Optional owned PC gta3.img for focused older-format repair acceptance')
    args = parser.parse_args()
    iso = args.iso.resolve(strict=True)
    source = args.installation.resolve(strict=True)
    if not iso.is_file() or not source.is_dir() or not (source/'installed-lae-section-v1.zgta').is_file():
        parser.error('Choose a compatible original disc and a complete native resource installation.')
    output = ROOT/'local-only/research/iso-melee-compatibility'
    output.mkdir(parents=True, exist_ok=True)
    if output.resolve().is_relative_to(source):
        parser.error('The acceptance output must be outside the source installation.')
    for path in source.rglob('*'):
        if path.is_symlink(): parser.error('Use an isolated source folder without symbolic links.')
    protected = {str(p): stamp(p) for p in source.rglob('*') if p.is_file()}
    protected[str(iso)] = stamp(iso)
    run = output/str(time.time_ns())
    run.mkdir()
    # cp -c creates distinct copy-on-write files, not hard links to the base.
    # Failure stays explicit; do not silently duplicate multi-gigabyte resources.
    subprocess.run(['/bin/cp','-cR',str(source),str(run/'Resources-v1')], check=True)
    subprocess.run([sys.executable,str(ROOT/'build_installer_bridge.py'),'--platform','host'],cwd=ROOT,check=True)
    files, links = host_inputs(True, False)
    fixture = Path(__file__).with_suffix('.swift')
    held = {str(p):hashlib.sha256(p.read_bytes()).hexdigest() for p in [*(ROOT/f for f in files),fixture,Path(__file__)]}
    command = ['xcrun','swiftc','-parse-as-library','-whole-module-optimization','-j','1','-num-threads','1',
               '-module-cache-path',str(output/'modules'),'-I','native-installer/include',
               *files,str(fixture),*links,'-o',str(run/'check')]
    with (run/'compile.log').open('x') as log:
        subprocess.run(command,cwd=ROOT,stdout=log,stderr=subprocess.STDOUT,check=True,timeout=1200)
    with (run/'runtime.log').open('x') as log:
        legacy = ['--legacy-archive',str(args.legacy_archive.resolve(strict=True))] if args.legacy_archive else []
        subprocess.run([str(run/'check'),str(iso),str(run/'Resources-v1'),str(run/'proof.json'),*legacy],
                       cwd=ROOT,stdout=log,stderr=subprocess.STDOUT,check=True,timeout=1800)
    assert all(stamp(Path(f))==s for f,s in protected.items()), 'An original input changed'
    assert all(hashlib.sha256(Path(f).read_bytes()).hexdigest()==s for f,s in held.items()), 'Source changed during acceptance'
    proof = json.loads((run/'proof.json').read_text())
    proof.update(originalInputsPreserved=True, sourcesHeld=True, sourceSHA256=held, work=str(run))
    (run/'proof.json').write_text(json.dumps(proof,indent=2)+'\n')
    print(json.dumps(proof,indent=2))


if __name__ == '__main__': main()
