#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Exercise the literal multiplayer passenger sender with a typed transport boundary."""
from pathlib import Path
import hashlib,json,os,signal,subprocess,time
import sys
ROOT=Path(__file__).resolve().parents[2]
if str(ROOT) not in sys.path:sys.path.insert(0,str(ROOT))
from tests.vehicles.smoke_native_driveby_selection import block
def main():
    os.setpriority(os.PRIO_PROCESS,0,15)
    source=ROOT/'ios/App/NativeMultiplayerClient.swift';fixture=Path(__file__).with_suffix('.swift')
    paths=[source,fixture,Path(__file__).resolve()]
    frozen={str(p):hashlib.sha256(p.read_bytes()).hexdigest()for p in paths}
    body=block(source.read_text(),'    func sendPassengerPosition(')
    session = block(source.read_text(), 'struct NativeVehicleSeatSession {')
    code='import Foundation\nimport simd\n'+session+'\n'+fixture.read_text().replace('// ACTUAL_PASSENGER_SENDER',body)
    out=ROOT/'local-only/research/passenger-controls'/str(time.time_ns());out.mkdir(parents=True)
    (out/'main.swift').write_text(code)
    command = ['xcrun', 'swiftc', '-Onone', '-j', '1', '-num-threads', '1', '-module-cache-path',
               str(out.parent/'modules'), str(out/'main.swift'), '-o', str(out/'verify')]
    with (out/'compile.log').open('w') as log:
        compiler = subprocess.Popen(command, stdout=log, stderr=subprocess.STDOUT, start_new_session=True)
        try:
            status = compiler.wait(timeout=900)
        except subprocess.TimeoutExpired:
            os.killpg(compiler.pid, signal.SIGKILL)
            compiler.wait()
            raise
    if status:
        print((out/'compile.log').read_text())
        raise subprocess.CalledProcessError(status, command)
    result=subprocess.run([str(out/'verify')],capture_output=True,text=True,timeout=30)
    held=all(hashlib.sha256(Path(p).read_bytes()).hexdigest()==h for p,h in frozen.items())
    (out/'report.json').write_text(json.dumps(dict(status='PASS'if result.returncode==0 and held else'FAIL',sourceHashes=frozen,sourceHeld=held,output=result.stdout+result.stderr,scope=__doc__),indent=2)+'\n')
    print(result.stdout+result.stderr);print(out/'report.json');result.check_returncode();assert held
if __name__=='__main__':main()
