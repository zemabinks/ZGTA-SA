#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Optional owned-media acceptance. Original files and output stay private."""
import argparse,hashlib,json,subprocess
from pathlib import Path
ROOT=Path(__file__).resolve().parents[2]
def main():
 parser=argparse.ArgumentParser(description=__doc__)
 parser.add_argument('iso',type=Path);parser.add_argument('accepted_gta_dat',type=Path)
 parser.add_argument('output',type=Path);parser.add_argument('--expected-iso-sha256',required=True)
 args=parser.parse_args();iso=args.iso.resolve(strict=True);accepted=args.accepted_gta_dat.resolve(strict=True)
 if len(args.expected_iso_sha256)!=64 or any(c not in '0123456789abcdef'for c in args.expected_iso_sha256):parser.error('Supply a verified SHA-256 receipt')
 output=args.output.resolve();output.mkdir(parents=True,exist_ok=True)
 subprocess.run(['python3','build_installer_bridge.py','--platform','host','--check'],cwd=ROOT,check=True)
 files=[ROOT/'ios/App/NativeRawResourceLease.swift',ROOT/'ios/App/NativeOriginalSourceStore.swift',ROOT/'native-installer/swift/NativeISOExtraction.swift',ROOT/'native-installer/swift/NativeRawResourceSelection.swift',Path(__file__).with_suffix('.swift')]
 hashes={str(p.relative_to(ROOT)):hashlib.sha256(p.read_bytes()).hexdigest()for p in files}
 binary=output/'verify'
 c=subprocess.run(['xcrun','swiftc','-parse-as-library','-j','1','-whole-module-optimization','-num-threads','1','-module-cache-path',str(output/'modules'),'-I',str(ROOT/'native-installer/include'),*map(str,files),str(ROOT/'local-only/native-installer/host/libzgtasa_installer.a'),'-lz','-o',str(binary)],capture_output=True,text=True,timeout=240)
 (output/'compile.log').write_text(c.stdout+c.stderr)
 if c.returncode:print(c.stdout+c.stderr);c.check_returncode()
 subprocess.run([str(binary),str(iso),str(output/'OriginalSources-v1'),str(accepted),args.expected_iso_sha256,str(output/'acceptance.json')],cwd=ROOT,check=True,timeout=1200)
 assert all(hashlib.sha256((ROOT/n).read_bytes()).hexdigest()==v for n,v in hashes.items())
 (output/'source-hashes.json').write_text(json.dumps(hashes,indent=2)+'\n')
if __name__=='__main__':main()
