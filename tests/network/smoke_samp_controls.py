#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Actual native NMP adapter controls and driver transitions on owned open.mp.

Requires the existing owner-local official open.mp QA image; never downloads
unofficial server distributions. Uses separate matching loopbackUDP7791.
"""

import sys as _zgta_sys
from pathlib import Path as _zgta_Path
_ZGTA_ROOT = _zgta_Path(__file__).resolve().parents[2]
if str(_ZGTA_ROOT) not in _zgta_sys.path: _zgta_sys.path.insert(0, str(_ZGTA_ROOT))

from pathlib import Path
import argparse,hashlib,json,platform,subprocess,tempfile,time,uuid
ROOT=Path(__file__).resolve().parents[2]
BASE='zgta-openmp-qa:1.6.7.3218-files'
NAMES=['NativeConnectionRecovery','ServerAddress','NativeInventoryPrediction','NativeShotTargeting',
       'NativeStreamShotClaims','NativeSAMPGameplayCommands','NativeOriginalWorldProtocol','NativeOriginalWorldCommands',
       'NativeOriginalWorldVitals','NativeSAMPLocalVitals','NativeAmbientPedestrianProtocol','NativeAmbientTrafficProtocol','NativeOrdinaryShot','NativeLocalShots','NativeLocalShotPackets','NativeMultiplayerClient','NativeSAMPSkinCatalog',
       'NativeSAMPProtocol','NativeSAMPCombatSync','NativeSAMPBulletReplay','NativeSAMPVehicleCoordinates','NativeSAMPClient','NativeSAMPWorldConnection','NativeSAMPInput']

def run(args,**kwargs):return subprocess.run(args,check=True,**kwargs)
def validate_server(lines,cases):
    rows=[]
    for line in lines.splitlines():
        if 'ZGTA_QA {' in line:rows.append(json.loads(line.split('ZGTA_QA ',1)[1]))
    results=[]
    for case in cases:
        own=[row for row in rows if row['name']==case['nickname']]
        for phase,expected,state in [('foot_pressed',case['expectedFoot'],1),('car_pressed',case['expectedCar'],2)]:
            # Additional keys occupy the weapon byte's high2bits in sync; the
            # actual server combines them into the documented GetPlayerKeys.
            additional={0:0,1:65536,2:131072,3:262144}[expected['special']]
            wanted=dict(keys=expected['keys']|additional,lr=expected['lr'],ud=expected['ud'],weapon=expected['weapon'],state=state)
            assert any(row['phase']==phase and row['event']=='update' and all(row[k]==v for k,v in wanted.items())for row in own),(case['profile'],phase,wanted,own)
            expected_z=13.5 if phase=='foot_pressed'else case['networkCarPressed'][2]
            assert any(row['phase']==phase and row['event']=='update' and abs(row['z']-expected_z)<0.0001 for row in own),'Nativefeet/modelroot conversion disagrees with actualserverposition'
        for phase,state in [('foot_released',1),('car_released',2),('exit_foot',1)]:
            assert any(row['phase']==phase and row['event']=='update' and row['state']==state and row['keys']==row['lr']==row['ud']==0 for row in own),(case['profile'],phase,own)
        assert any(row['phase']=='passenger_sync' and row['event']=='update' and row['state']==3 and row['weapon']==0 for row in own),'No actual server passenger update'
        assert any(row['phase']=='passenger_request' and row['event']=='enter_rpc' for row in own),'No actual client passenger entry notification'
        assert any(row['phase']=='passenger_request' and row['event']=='update' and row['state']==3 for row in own),'Local passenger request never became a server seat'
        assert any(row['phase']=='passenger_leave' and row['event']=='exit_rpc' for row in own),'No actual passenger exit notification'
        for start, leaving, state in [('exit_request','driver_leaving',2),('passenger_leave','passenger_leaving',3)]:
            announced=next(i for i,row in enumerate(own) if row['phase']==start and row['event']=='exit_rpc')
            seated=next(i for i,row in enumerate(own) if i>announced and row['phase']==leaving and row['state']==state and row['event']=='update')
            assert any(row['state']==1 for row in own[seated+1:]),(case['profile'],leaving,'missing foot release')
        for role in ['driver', 'passenger']:
            phase = 'teleport_' + role
            assert any(row['phase'] == phase and row['event'] == 'update' and row['state'] == 1 and
                       abs(row['x'] - 1512) < 0.02 and abs(row['y'] + 1718) < 0.02 for row in own), (case['profile'], phase)
            assert not any(row['phase'] == phase and row['event'] == 'exit_rpc' for row in own), (case['profile'], phase)
        assert any(row['phase']=='frozen'and row['event']=='update'and row['keys']==row['lr']==row['ud']==0 for row in own),'Server freeze leaked held controls'
        assert any(row['phase']=='spectating'and row['state']==9 and abs(row['z']-20)<0.0001 and row['keys']==8 and row['lr']==-128 and row['ud']==128 for row in own),'Actual spectator212 camera/axes did not reach server unchanged'
        assert sum(row['event']=='spawn'for row in own)==3,'Each of two spectator exits must complete exactlyone server spawn'
        enter=next(i for i,row in enumerate(own)if row['event']=='enter_rpc')
        driver=next(i for i,row in enumerate(own)if i>enter and row['state']==2)
        leave=next(i for i,row in enumerate(own)if i>driver and row['event']=='exit_rpc')
        foot=next(i for i,row in enumerate(own)if i>leave and row['state']==1)
        assert sum(row['event']=='enter_rpc'for row in own)==4,'Each locally initiated boarding must notify enter once'
        assert sum(row['event']=='enter_rpc' and row['phase']=='teleport_driver_seat' for row in own)==1
        assert sum(row['event']=='exit_rpc'for row in own)==3,'Each driver episode and the local passenger must notify exit once'
        for phase,point,hp in [('cache_driver',case['cachePoses']['driver'],875),('cache_exit',case['cachePoses']['final'],840),('cache_respawn',case['cachePoses']['final'],840)]:
            assert any(row['phase']==phase and all(abs(row[k]-v)<.001 for k,v in zip(['carX','carY','carZ'],point))and row['carHP']==hp for row in own),(phase,point,hp,own)
        results.append({'profile':case['profile'],'status':'PASS','serverRows':own,
                        'transitionRowIndices':dict(enterRPC=enter,firstDriver=driver,exitRPC=leave,onFoot=foot)})
    return results

def validate_rendered_server(lines,cases):
    rows=[json.loads(line.split('ZGTA_QA ',1)[1]) for line in lines.splitlines() if 'ZGTA_QA {' in line]
    assert [case['profile'] for case in cases]==['037','dl']
    results=[]
    for case in cases:
        driver=[row for row in rows if row['name']==case['driver']]
        passenger=[row for row in rows if row['name']==case['passenger']]
        def event(events,phase,kind,state=None):
            match=[row for row in events if row['phase']==phase and row['event']==kind
                   and (state is None or row['state']==state)]
            assert match,(case['profile'],phase,kind,state)
            return match[0]
        event(driver,'render_driver','enter_rpc')
        event(passenger,'render_passenger','enter_rpc')
        start=event(driver,'render_driver','update',2)
        seat=event(passenger,'render_passenger','update',3)
        assert start['vehicle']==seat['vehicle']==int(case['vehicle'])
        # The phase echo can precede the last stationary update. The changed
        # key state creates a separate report after actual movement.
        assert any(row['phase']=='render_moved' and row['event']=='update' and row['state']==2
                   and abs(row['x']-start['x']-3)<0.1 for row in driver),case['profile']
        event(passenger,'render_exit','exit_rpc')
        event(passenger,'render_exit','update',1)
        results.append({'profile':case['profile'],'driver':driver,'passenger':passenger})
    return results

def validate_trailer_server(lines,cases):
    assert [(row['profile'],row['cab'],row['trailer']) for row in cases] == [
        ('037',403,435),('dl',403,435),('037',525,411),('dl',525,411)]
    reports=[]
    for row in cases:
        assert row['scriptedAttachDetach'] and row['driverAttachDetach'] and row['driverExitReleasedControl']
        assert row['observedMetres']==8
        if row['cab'] == 403:
            assert row['observedObjectAttachMoveRelease']
            samples = [line.split('ZGTA_PLATFORM ', 1)[1].split() for line in lines.splitlines() if 'ZGTA_PLATFORM ' in line]
            assert any(sample[0] == 'TowViewer_' + row['profile']
                       and all(abs(float(a) - b) < 0.002 for a, b in zip(sample[2:], (0.6, -0.75, 2)))
                       for sample in samples), (row['profile'], 'No matching server object support offset')
        driver=('TowHook_' if row['cab']==525 else 'TowDriver_')+row['profile']
        # Player IDs may be reused when the second pair joins. Scope the
        # server coordinates to this specific driver's connected lifetime.
        active=False
        samples=[]
        for line in lines.splitlines():
            if '[join]' in line and driver in line:
                active=True
            if '[part]' in line and driver in line:
                break
            if active and 'ZGTA_TOW ' in line:
                _,_,x,y,z=line.split('ZGTA_TOW ',1)[1].split()
                samples.append(tuple(map(float,(x,y,z))))
        assert samples and any(abs(x-samples[0][0]-8)<0.01 for x,_,_ in samples), (driver,samples)
        reports.append({'profile':row['profile'],'cab':row['cab'],'serverSamples':len(samples)})
    return reports

def validate_train_server(lines, native):
    expected=[0.25,-0.5,0,1]
    assert [case['profile'] for case in native['cases']]==['037','dl']
    assert all(case['serverTrainSpeeds']==expected and case['roadUnionZero']
               and case['hydraThrust']==2250 for case in native['cases'])
    observed=[float(line.split('ZGTA_TRAIN_SPEED ',1)[1])
              for line in lines.splitlines() if 'ZGTA_TRAIN_SPEED ' in line]
    assert observed==expected*2,observed
    return [{'serverTrainSpeeds':observed,'profiles':['037','dl']}]

def validate_vehicle_pose_server(lines,native):
    assert [case['profile']for case in native['cases']]==['037','dl']
    rows=[line.split('ZGTA_POSE_READ ',1)[1].split()for line in lines.splitlines()if 'ZGTA_POSE_READ 'in line]
    results=[]
    for case in native['cases']:
        assert case['driverQueueCorrected'] and case['nativeOriginOnce'] and case['footOwnerPreserved']
        own=[list(map(float,row[1:]))for row in rows if row[0]==case['nickname']]
        for expected in [(1515,-1710,15,90),(1518,-1705,16,180)]:
            assert any(len(row)==4 and all(abs(a-b)<0.001 for a,b in zip(row[:3],expected[:3]))
                and abs((row[3]-expected[3]+180)%360-180)<0.001 for row in own),(case['profile'],expected,own)
        feet=[line.split('ZGTA_POSE_FOOT ',1)[1].split()for line in lines.splitlines()if 'ZGTA_POSE_FOOT 'in line]
        assert case['footAngles']==[90,270]
        for expected in [90,270]:
            assert any(row[0]==case['nickname'] and abs((float(row[1])-expected+180)%360-180)<0.001 for row in feet)
        velocity=[line.split('ZGTA_VELOCITY_READ ',1)[1].split()for line in lines.splitlines()if 'ZGTA_VELOCITY_READ 'in line]
        assert case['angularVelocityDelivered'] and len(case['linearVelocityReadback'])==3
        assert all(abs(a-b)<0.0001 for a,b in zip(case['linearVelocityReadback'],[.2,-.4,.6]))
        assert any(row[0]==case['nickname'] and len(row)==4 and all(abs(float(a)-b)<0.0001 for a,b in zip(row[1:],[.2,-.4,.6]))for row in velocity)
        results.append({'profile':case['profile'],'serverReadbacks':own,'linearVelocity':[.2,-.4,.6],'angularDelivery':True})
    return results

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--vehicle-metadata',type=Path,help='Explicit owner-generated vehicles.physics.json; exercises nativebody/modelroot conversion through realUDP')
    modes=parser.add_mutually_exclusive_group()
    modes.add_argument('--trailers',action='store_true',help='Verify server and driver trailer attachment, pose and release with two native clients per profile')
    modes.add_argument('--rendered-passengers', action='store_true',
                        help='Render live driver and passenger rows with independent Metal geometry')
    modes.add_argument('--trains',action='store_true',
                       help='Read actual signed native train speeds from open.mp and check the shared aircraft/road union')
    modes.add_argument('--vehicle-transforms',action='store_true',help='Verify driver and parked server pose commands and native DFF-origin conversion')
    options=parser.parse_args()
    if options.rendered_passengers and options.vehicle_metadata:
        parser.error('rendered passengers use only independently authored geometry')
    if options.trailers and not options.vehicle_metadata:
        parser.error('--trailers requires --vehicle-metadata')
    if options.trains and options.vehicle_metadata:
        parser.error('--trains uses authored poses without original resource files')
    if options.vehicle_transforms and options.vehicle_metadata:
        parser.error('--vehicle-transforms uses an explicit authored origin; original-resource app testing is separate')
    metadata=options.vehicle_metadata.read_bytes()if options.vehicle_metadata else None
    fixture='tests/network/smoke_samp_controls.pwn'
    if options.vehicle_transforms:
        out=ROOT/'local-only/research/samp-vehicle-pose'/str(time.time_ns())
        witness='tests/network/smoke_samp_vehicle_pose.swift'
        fixture='tests/network/smoke_samp_vehicle_pose.pwn'
    elif options.trains:
        out=ROOT/'local-only/research/samp-trains'/str(time.time_ns())
        witness='tests/network/smoke_samp_trains.swift'
        fixture='tests/network/smoke_samp_trains.pwn'
    elif options.trailers:
        out=ROOT/'local-only/research/samp-trailers'/str(time.time_ns())
        witness='tests/network/smoke_samp_trailers.swift'
        fixture='tests/network/smoke_samp_trailers.pwn'
    elif options.rendered_passengers:
        out=ROOT/'local-only/research/samp-passenger-render'/str(time.time_ns())
        witness='tests/network/smoke_samp_passenger_render.swift'
    else:
        out=ROOT/('local-only/research/samp-controls-catalog'if metadata is not None else'local-only/research/samp-controls')
        witness='tests/network/smoke_samp_controls.swift'
    out.mkdir(parents=True,exist_ok=True)
    names = NAMES + (['NativeSAMPObjects', 'NativeSAMPTextCodec'] if options.trailers else [])
    paths=[f'ios/App/{n}.swift'for n in names]+['ios/App/NativeActorAnimation.swift',
           'tests/network/smoke_samp_controls.py',witness,fixture]
    before={p:(ROOT/p).read_bytes()for p in paths}
    image='zgtasa-controls-qa:'+uuid.uuid4().hex[:10];name='zgtasa-controls-qa-'+uuid.uuid4().hex[:10]
    config_path=ROOT/'local-only/interop-openmp/release/Server/config.json'
    if not config_path.exists():config_path=ROOT.parent/'ZGTA-SA-core-101/local-only/interop-openmp/release/Server/config.json'
    base_metadata=json.loads(subprocess.check_output(['docker','image','inspect',BASE,'--format','{{json .}}'],text=True))
    with tempfile.TemporaryDirectory(dir=out,prefix='snapshot-')as temp:
        work=Path(temp);work.chmod(0o777)
        sources=[]
        for n in names:
            p=work/(n+'.swift');p.write_bytes(before[f'ios/App/{n}.swift']);sources.append(str(p))
        actor=before['ios/App/NativeActorAnimation.swift'].decode()
        motion=actor[actor.index('struct NativePedestrianMotion {'):actor.index('struct NativeWeaponAnimation {')]
        (work/'PedestrianMotion.swift').write_text('import Foundation\nimport simd\n'+motion);sources.append(str(work/'PedestrianMotion.swift'))
        (work/'main.swift').write_bytes(before[witness])
        if metadata is not None:(work/'vehicle-metadata.json').write_bytes(metadata)
        command=['xcrun','swiftc','-Onone','-j','1','-num-threads','1','-module-cache-path',str(out/'modules'),'-I',str(ROOT/'native-samp/include'),
                 *sources,str(work/'main.swift'),'-L',str(ROOT/('local-only/native-samp/macos-'+platform.machine())),
                 '-lzgtasa_samp','-lresolv','-framework','CoreFoundation','-framework','Security','-o',str(work/'verify')]
        compiled=subprocess.run(command,capture_output=True,text=True);(out/'compile.log').write_text(compiled.stdout+compiled.stderr)
        if compiled.returncode:print(compiled.stdout+compiled.stderr);compiled.check_returncode()
        pawn=before[fixture]
        if options.rendered_passengers:
            # Skin zero lets the real adapter publish a protocol identity
            # without loading a stock catalogue. The witness draws no game model.
            assert pawn.count(b'AddPlayerClass(287,')==1
            pawn=pawn.replace(b'AddPlayerClass(287,',b'AddPlayerClass(0,')
        server_context=work/'server'
        server_context.mkdir(mode=0o777)
        server_context.chmod(0o777)
        (server_context/'fixture.pwn').write_bytes(pawn)
        command=['docker','run','--rm','--pull=never','--network=none','--entrypoint','/bin/sh','-v',str(server_context)+':/qa',BASE,'-c',
                 'LD_LIBRARY_PATH=/srv/openmp/qawno /srv/openmp/qawno/pawncc /qa/fixture.pwn -i/srv/openmp/qawno/include -o/qa/controls.amx']
        compiled=subprocess.run(command,capture_output=True,text=True);(out/'pawn-compile.log').write_text(compiled.stdout+compiled.stderr)
        if compiled.returncode:print(compiled.stdout+compiled.stderr);compiled.check_returncode()
        config=json.loads(config_path.read_text());config.update(name='ZGTA isolated controls QA',announce=False,max_players=8)
        config['network'].update(port=7791,bind='0.0.0.0',public_addr='127.0.0.1',minimum_connection_time=0,use_lan_mode=True,
                                 on_foot_sync_rate=45,in_vehicle_sync_rate=55,aiming_sync_rate=65,stream_rate=100)
        config['pawn'].update(main_scripts=['controls 1'],side_scripts=[],legacy_plugins=[])
        config['artwork'].update(enable=False)
        config['rcon'].update(enable=False,password=uuid.uuid4().hex)
        (server_context/'config.json').write_text(json.dumps(config,indent=2)+'\n')
        (server_context/'Dockerfile').write_text('FROM '+BASE+'\nCOPY --chown=65534:65534 config.json /srv/openmp/config.json\nCOPY --chown=65534:65534 controls.amx /srv/openmp/gamemodes/controls.amx\n')
        with(out/'docker-build.log').open('w')as log:run(['docker','build','--pull=false','-t',image,str(server_context)],stdout=log,stderr=subprocess.STDOUT)
        started=False
        try:
            run(['docker','run','--rm','--pull=never','-d','--name',name,'-p','127.0.0.1:7791:7791/udp',image],stdout=subprocess.DEVNULL);started=True
            deadline=time.monotonic()+12
            while time.monotonic()<deadline:
                logs=subprocess.run(['docker','logs',name],capture_output=True,text=True)
                if 'Legacy Network started on'in logs.stdout+logs.stderr:break
                time.sleep(0.2)
            native_path=out/'native-report.json'
            arguments=[str(work/'verify'),'127.0.0.1:7791',str(out if options.rendered_passengers else native_path)]
            if metadata is not None:arguments.append(str(work/'vehicle-metadata.json'))
            result=subprocess.run(arguments,capture_output=True,text=True,timeout=80)
            (out/'native.log').write_text(result.stdout+result.stderr)
            logs=subprocess.run(['docker','logs',name],capture_output=True,text=True);server_log=logs.stdout+logs.stderr;(out/'server.log').write_text(server_log)
            native=json.loads(native_path.read_text())if native_path.exists()else {}
            unchanged=all((ROOT/p).read_bytes()==b for p,b in before.items())
            server_checks=[];validation_error=None
            if result.returncode==0:
                try:
                    if options.vehicle_transforms:
                        server_checks=validate_vehicle_pose_server(server_log,native)
                    elif options.trains:
                        server_checks=validate_train_server(server_log,native)
                    elif options.trailers:
                        server_checks=validate_trailer_server(server_log,native)
                    else:
                        validator=validate_rendered_server if options.rendered_passengers else validate_server
                        server_checks=validator(server_log,native['cases'])
                except Exception as e:validation_error=repr(e)
            report={'status':'PASS'if result.returncode==0 and unchanged and validation_error is None else'FAIL',
                    'sourceUnchanged':unchanged,'sourceHashes':{p:hashlib.sha256(b).hexdigest()for p,b in before.items()},
                    'native':native,'serverChecks':server_checks,'serverValidationError':validation_error,'output':result.stdout+result.stderr,
                    'serverImage':BASE,'serverImageID':base_metadata['Id'],'compiledIndependentFixtureSHA256':hashlib.sha256((server_context/'controls.amx').read_bytes()).hexdigest(),
                    'vehicleMetadata':None if metadata is None else {'sha256':hashlib.sha256(metadata).hexdigest(),'sourceUnchanged':options.vehicle_metadata.read_bytes()==metadata,'mode':'actual owner-generated catalog; numeric origin data stays local'},
                    'ports':'Separate matching loopback7791UDP;7777,8801,phone and production services untouched',
                    'limits':(['Actual NMP/adapter/owned open.mp driver and parked pose commands, native authored origin and server readbacks on both protocols.',
                              'Headless packet/authority test; original-resource physics, app rendering and retail behavior need separate acceptance.'] if options.vehicle_transforms else
                             ['Actual NMP to legacy adapter to owned open.mp GetVehicleTrainSpeed readback for both profiles; shared Hydra/road union checked at the actual queued frame',
                              'Headless authored poses isolate protocol conversion; separate original-resource, rendered touch driving, consist and retail behavior gates remain'] if options.trains else
                             ['Two live native clients per profile verify scripted and driver-initiated hitch changes and rotated poses with an owned open.mp server. The script supplies the motion.'] if options.trailers else ['Three real peers on each legacy profile; observer consumes NativeMultiplayerClient rows and renders neutral geometry to a Metal texture',
                              'Validates distinct seats, synchronized movement and seat retirement; does not exercise the complete app renderer, gameplay physics or phone'] if options.rendered_passengers else
                              ['Actual native semantic input→NMP→legacyadapter→GoUDP→official open.mpGetPlayerKeys/state/weapon callbacks and separate stationary native observer',
                              'Independent disposable Pawn mode creates a real stock411; deterministic native poses isolate protocol/ownership and do not validate driving physics or rendered touch/controller hardware',
                              '037 andDL stock protocol profiles on officialopen.mp; no universal proprietarySA-MP/plugin, custommodel, retail1:1 or thirdpartyservice claim'])}
            (out/'report.json').write_text(json.dumps(report,indent=2)+'\n');print(result.stdout+result.stderr,end='')
            if options.rendered_passengers:print('Rendered observer evidence:',out)
            if validation_error:print(validation_error)
            result.check_returncode();assert unchanged;assert validation_error is None,validation_error
        finally:
            if started:subprocess.run(['docker','stop','--time','1',name],stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
            subprocess.run(['docker','image','rm',image],stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
if __name__=='__main__':main()
