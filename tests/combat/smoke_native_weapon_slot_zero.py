#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Actual slot-zero inventory, chooser and cycling owners; authored inputs."""
from pathlib import Path
import subprocess,hashlib,json,tempfile
ROOT=Path(__file__).resolve().parents[2]
def main():
    output=ROOT/'local-only/research/weapon-slot-zero';output.mkdir(parents=True,exist_ok=True)
    names=['ServerAddress','NativeConnectionRecovery','NativeInventoryPrediction','NativeOriginalWorldArsenal','NativeWeaponState','NativeGameInput']
    files=[ROOT/'ios/App'/(name+'.swift')for name in names]
    fixture=Path(__file__).with_suffix('.swift')
    held={str(f):hashlib.sha256(f.read_bytes()).hexdigest()for f in [*files,fixture]}
    with tempfile.TemporaryDirectory(dir=output)as folder:
        binary=Path(folder)/'check'
        subprocess.run(['xcrun','swiftc','-parse-as-library','-j','1','-num-threads','1','-module-cache-path',str(output/'modules'),*map(str,files),str(fixture),'-o',str(binary)],check=True)
        result=subprocess.run([str(binary)],capture_output=True,text=True,timeout=30)
        print(result.stdout+result.stderr,end='');result.check_returncode()
        assert all(hashlib.sha256(Path(f).read_bytes()).hexdigest()==v for f,v in held.items())
        (output/'latest.json').write_text(json.dumps(dict(passed=True,sourceSHA256=held,result=json.loads(result.stdout)),indent=2)+'\n')
if __name__=='__main__':main()
