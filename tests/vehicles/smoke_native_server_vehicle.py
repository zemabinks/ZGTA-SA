#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Actual server vehicle relocation and heading with optional private original models.

No server, GPU, ISO import or installed app is used. Keep owned inputs local.
"""
from pathlib import Path
import argparse,hashlib,json,os,subprocess,sys,time
ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT))
from tests.vehicles.smoke_native_parked_phase import NAMES
from tests.movement.smoke_native_climb_runtime import function

def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('--library',type=Path,required=True)
    p.add_argument('--owned-vehicles',type=Path)
    a=p.parse_args();os.nice(12)
    out=ROOT/'local-only/research/server-vehicle'/str(time.time_ns());out.mkdir(parents=True)
    paths=['ios/App/'+n+'.swift'for n in NAMES]+[
        'ios/App/NativeOriginalCarPhysics.swift','ios/App/NativeRenderWareDFF.swift','ios/App/NativeRenderWareCollision.swift',
        'native-installer/swift/NativeOriginalVehicleHandling.swift','ios/App/NativeOriginalPathQuery.swift',
        'native-installer/swift/NativeOriginalZoneInitialization.swift','tests/vehicles/smoke_native_server_vehicle.swift',
        'tests/vehicles/smoke_native_server_vehicle.py','ios/App/NativeSAMPProtocol.swift',
        'ios/App/NativeSAMPVehicleCoordinates.swift','ios/App/NativeWorldRenderer.swift']
    frozen={n:(ROOT/n).read_bytes()for n in paths}
    sources=[]
    for path,data in frozen.items():
        if not path.endswith('.swift'):continue
        if path=='ios/App/NativeWorldRenderer.swift':continue
        file=out/Path(path).name;file.write_bytes(data);sources.append(str(file))
    # Compile the exact production getter against real owned Rapier bodies.
    # Only the surrounding Metal/UI owner is replaced; no quaternion logic is.
    getter=function(frozen['ios/App/NativeWorldRenderer.swift'].decode(),'var legacyVehicleQuaternion:')
    motion='\n'.join(function(frozen['ios/App/NativeWorldRenderer.swift'].decode(),marker).replace('private func','func',1)
        for marker in ['private func receiveLegacyVehicleVelocity(','private func applyLegacyVehicleMotion('])
    projection=out/'RendererWireProjection.swift'
    projection.write_text('import Foundation\nimport simd\nfinal class RendererWireProjection {\n'
        'var driving=true\nvar isPassenger=false\nvar currentVehicleID:String?="1"\nvar drivingSpeed:Float=0\n'
        'var pendingLegacyVehicleMotion:(id:String,linear:SIMD3<Float>?,angular:SIMD3<Float>?)?\n'
        'var groundVehicle:NativeGroundVehicle?\n'+getter+'\n'+motion+'\n}\n')
    sources.append(str(projection))
    archive=a.library.resolve(strict=True)
    env=dict(os.environ,TMPDIR=str(out)+'/')
    command=['xcrun','swiftc','-parse-as-library','-whole-module-optimization','-Onone','-j','1','-num-threads','1',
        '-module-cache-path',str(out.parent/'modules'),'-I',str(ROOT/'native-physics/include'),*sources,str(archive),
        '-framework','CoreFoundation','-framework','Security','-o',str(out/'verify')]
    with(out/'compile.log').open('w')as f:subprocess.run(command,stdout=f,stderr=subprocess.STDOUT,check=True,env=env)
    command=[str(out/'verify')]+([str(a.owned_vehicles.resolve(strict=True))]if a.owned_vehicles else[])
    result=subprocess.run(command,capture_output=True,text=True,env=env)
    (out/'run.log').write_text(result.stdout+result.stderr)
    held=all((ROOT/path).read_bytes()==data for path,data in frozen.items())
    report=dict(status='PASS'if held and result.returncode==0 else'FAIL',exitCode=result.returncode,sourceUnchanged=held,
        sourceHashes={path:hashlib.sha256(data).hexdigest()for path,data in frozen.items()},
        archiveSHA256=hashlib.sha256(archive.read_bytes()).hexdigest(),output=result.stdout+result.stderr,
        originalInputsUsed=bool(a.owned_vehicles),limits=[
            'Actual native relocation, heading and Rapier contact/state retention, with authored or optional owned original vehicle files.',
            'Production renderer quaternion getter runs against real bodies; no Metal draw or remote rendered client.',
            'No retail executable or matched retail timings.'])
    (out/'report.json').write_text(json.dumps(report,indent=2)+'\n')
    print(str(out),flush=True);print(report['output'],end='')
    result.check_returncode();assert held
if __name__=='__main__':main()
