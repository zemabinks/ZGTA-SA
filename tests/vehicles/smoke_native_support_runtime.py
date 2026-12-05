#!/usr/bin/env python3
"""Actual Renderer support callbacks, native controller/world and imported meshes."""

import sys as _zgta_sys
from pathlib import Path as _zgta_Path
_ZGTA_ROOT = _zgta_Path(__file__).resolve().parents[2]
if str(_ZGTA_ROOT) not in _zgta_sys.path: _zgta_sys.path.insert(0, str(_ZGTA_ROOT))

from pathlib import Path
import hashlib,json,os,platform,subprocess,tempfile
from tests.movement.smoke_native_climb_runtime import function
from tests.vehicles.smoke_native_parked_phase import NAMES
ROOT=Path(__file__).resolve().parents[2]
OUT=ROOT/'local-only/native-physics/tests/support-runtime'
def main():
    OUT.mkdir(parents=True,exist_ok=True)
    names=[n for n in NAMES if not n.startswith('NativeAmbient')]+['NativeAmbientTrafficBodies','NativeRenderWareCollision','NativeRenderWareCollisionWorld','NativeSAMPObjectSimulationClock','NativeSAMPProtocol','NativeVehicleTread','NativeMovingSupport','NativeVehicleSupportScene','NativeFootLocomotion','NativeHeadingContinuity','NativeCharacterMotor','NativeRapierCharacterQueries','NativeCharacterController','NativeOriginalPathQuery']
    subprocess.run(['python3',str(ROOT/'native-physics/source_stamp.py'),'check',str(ROOT/('local-only/native-physics/macos-'+platform.machine()))],check=True)
    paths=[f'ios/App/{name}.swift' for name in names]+['ios/App/NativeWorldRenderer.swift','ios/App/NativeSAMPWorldConnection.swift','native-installer/swift/NativeOriginalZoneInitialization.swift','tests/vehicles/smoke_native_support_runtime.swift','tests/vehicles/smoke_native_support_runtime.py','tests/vehicles/smoke_native_parked_phase.py']
    snapshot={p:(ROOT/p).read_bytes() for p in paths}
    renderer=snapshot['ios/App/NativeWorldRenderer.swift'].decode()
    methods='\n'.join(function(renderer,marker) for marker in ['private func configureMovingSupport(','private func synchronizeMovingSupport(','private func remoteSupportTransform(','private func remoteSupportPosition(','func legacySupportedObjectRoot(','var footWireSupport:','private func climbBodyResolver('])
    ped_coordinates=function(snapshot['ios/App/NativeSAMPWorldConnection.swift'].decode(),'enum NativeSAMPPedCoordinates {')
    kinematic_callback=function(renderer,'groundVehicle?.onKinematicStep =')
    with tempfile.TemporaryDirectory(prefix='snapshot-',dir=OUT) as temp:
        work=Path(temp);sources=[]
        for name in names:
            p=work/(name+'.swift');p.write_bytes(snapshot[f'ios/App/{name}.swift']);sources.append(str(p))
        zone='native-installer/swift/NativeOriginalZoneInitialization.swift'
        (work/'NativeOriginalZoneInitialization.swift').write_bytes(snapshot[zone]);sources.append(str(work/'NativeOriginalZoneInitialization.swift'))
        main=work/'main.swift';main.write_text(ped_coordinates+'\n'+snapshot['tests/vehicles/smoke_native_support_runtime.swift'].decode().replace('// ACTUAL_CALLBACKS',methods).replace('// ACTUAL_KINEMATIC_CALLBACK',kinematic_callback));sources.append(str(main))
        compiled=subprocess.run(['xcrun','swiftc','-parse-as-library','-whole-module-optimization','-num-threads','1','-j','1','-target',platform.machine()+'-apple-macosx13.0','-module-cache-path',str(OUT/'modules'),'-I',str(ROOT/'native-physics/include'),*sources,'-L',str(ROOT/('local-only/native-physics/macos-'+platform.machine())),'-lzgtasa_native_physics','-framework','Security','-framework','CoreFoundation','-o',str(work/'verify')],capture_output=True,text=True)
        (OUT/'compile.log').write_text(compiled.stdout+compiled.stderr)
        if compiled.returncode:print(compiled.stdout+compiled.stderr);compiled.check_returncode()
        result=subprocess.run([str(work/'verify'),str(ROOT)],capture_output=True,text=True)
        unchanged=all((ROOT/p).read_bytes()==data for p,data in snapshot.items())
        report={'status':'PASS' if result.returncode==0 and unchanged else 'FAIL','sourceUnchanged':unchanged,'sourceHashes':{p:hashlib.sha256(data).hexdigest() for p,data in snapshot.items()},'output':result.stdout+result.stderr,
                'limits':['Actual native physical world, parked bodies, authored COL kinematic objects, imported local support geometry and unchanged extracted Renderer callback methods','The exact Renderer clock callback delegates to an explicit authored-pose probe; complete object Store/import staging has separate integration gates','The knock animator is an explicit recording double; clip/blend behavior is covered by separate actual animation gates','No GPU, retail executable, iPhone input or live network claim']}
        (OUT/'report.json').write_text(json.dumps(report,indent=2)+'\n');print(result.stdout+result.stderr,end='');result.check_returncode();assert unchanged
if __name__=='__main__':main()
