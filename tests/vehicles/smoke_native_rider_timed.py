#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Execute actual rider time admission and literal renderer clock/command blocks.

All tracks and geometry are invented. The carrier does not draw with Metal,
schedule real UIKit callbacks, run a server or claim retail acceptance.
"""

import sys as _zgta_sys
from pathlib import Path as _zgta_Path
_ZGTA_ROOT = _zgta_Path(__file__).resolve().parents[2]
if str(_ZGTA_ROOT) not in _zgta_sys.path: _zgta_sys.path.insert(0, str(_ZGTA_ROOT))

from pathlib import Path
import argparse
import hashlib
import json
import os
import signal
import subprocess
import time

ROOT = Path(__file__).resolve().parents[2]


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def block(text, marker):
    start = text.index(marker)
    opening = text.index('{', start)
    depth, quoted, escaped = 0, False, False
    for at in range(opening, len(text)):
        c = text[at]
        if quoted:
            if escaped:
                escaped = False
            elif c == '\\':
                escaped = True
            elif c == '"':
                quoted = False
            continue
        if c == '"':
            quoted = True
        elif c == '{':
            depth += 1
        elif c == '}':
            depth -= 1
            if depth == 0:
                return text[start:at+1]
    raise ValueError('Unclosed source block: ' + marker)


def carrier(renderer, historical=None):
    draw = block(renderer, '    private func drawActors(')
    begin = draw.index('        let riderTime = ')
    clock = draw[begin:draw.index('        let riderIDs = ', begin)]
    # Select the actual passenger/foot presentation loop, rather than an
    # earlier vehicle-physics loop. Newer renderers share presented roots with
    # targeting; the rider cache/action assertions below remain unchanged.
    loops = ['        for player in presentedRemotePlayers {',
             '        for player in remotePlayers {']
    marker = next(value for value in loops if value+'\n            // A passenger' in draw)
    remote = draw[draw.index(marker):]
    start = remote.index('                let input=NativeRiderAnimation.Input(dead:player.life<=0),playbackKey=')
    passenger_cache = remote[start:remote.index('                let pose:NativeSkeletalActor.Pose', start)]
    # This gate executes admission/cache/boarding commands, not the adjacent
    # combat poser. That literal helper and its real clips have their own
    # driveby_presentation gate. Do not fabricate its app/weapon dependencies.
    if '                func combatPose(' in passenger_cache:
        passenger_cache=passenger_cache.replace(block(passenger_cache,'                func combatPose('),'',1)
    passenger_action = block(remote, '                    if remoteRiderActions[player.id] != action {')
    driver = remote[remote.index('            let playbackKey="\\(player.vehicleID'):]
    driver_cache = driver[:driver.index('            if let playback {')]
    driver_action = block(driver, '                if remoteRiderActions[player.id] != action {')
    local_passenger = block(draw, '        if driving,isPassenger,!legacySpectating,')
    own_passenger = block(local_passenger, '                if !usesInstalledGameplay {')
    passenger_update = next(line.strip() for line in local_passenger.splitlines()
                            if 'ownRiderPlayback?.update(interval:riderPoseInterval, input:' in line)
    passenger_input = passenger_update.split('input: ', 1)[1][:-1]
    release_marker='                    if let release=sample.releasedDoor,let id=currentVehicleID {'
    passenger_release=block(local_passenger,release_marker) if release_marker in local_passenger else ''
    other_release=block((ROOT/'ios/App/NativeOtherVehicles.swift').read_text(),'    func releaseDoor(')
    own_driver = block(draw, '                        if ownRiderPlayback==nil,let playback=NativeRiderPlayback(definition:definition,library:library) {')
    completion_driver = block(draw, '                            if !usesInstalledGameplay, frame.state == .stood,')
    completion_passenger = block(draw, '                    if !usesInstalledGameplay, sample.state == .stood,')
    release = block(draw, '                            if let release=frame.releasedDoor,let damage=')
    installed_entry=block(renderer,'    private func advanceDriverBoarding(')
    entry_start=installed_entry.index('            ownRiderSide = ')
    installed_entry=installed_entry[entry_start:installed_entry.index('\n        }\n',entry_start)]
    old_begin=old_clock=''
    if historical is not None:
        old_draw = block(historical, '    private func drawActors(')
        old_begin = block(historical,'    @discardableResult func beginVehicleExit(').replace('func beginVehicleExit(', 'func beginHistoricalVehicleExit(',1)
        begin = old_draw.index('        let riderTime = ')
        old_clock = old_draw[begin:old_draw.index('        let riderIDs = ', begin)]
    declarations = '\n'.join(line for line in renderer.splitlines() if line.strip().startswith((
        'private var lastRiderDraw:', 'private var riderPoseClock=', 'private var riderMonotonicNow:')))
    clear_line = next(line for line in renderer.splitlines() if 'lastRiderDraw=0;' in line)
    reset = block(renderer, '    func resetMultiplayerSession()')
    assert '        discardOwnedVehicle()' in reset
    revoke = block(renderer, '    func revokeVehicleForServerPlacement()')
    assert 'discardOwnedVehicle()' in revoke
    enter = block(renderer, '    func enter(_ source: RemoteVehicle, kind: String,')
    enter_reset = next(line for line in enter.splitlines() if 'vehicleExitSerial &+= 1' in line)
    passenger_enter = block(renderer, '    @discardableResult func enterPassenger(')
    passenger_reset = next(line for line in passenger_enter.splitlines() if 'vehicleExitSerial &+= 1' in line)
    # Fail closed on a moved/extra consumer or changed fallback ownership.
    traffic = block(draw, '        for seat in NativeTrafficOccupants.followOrder(trafficOccupantSeats) {')
    assert traffic.count('owner.update(interval:riderPoseInterval,') == 1
    assert traffic.count('.update(interval:riderPoseInterval,') == 1
    detached = block(draw, '        for entry in trafficRiderRetention.detached {')
    assert detached.count('owner.update(interval:riderPoseInterval,') == 1
    human_draw=draw.replace(traffic,'',1).replace(detached,'',1)
    assert human_draw.count('.update(interval:riderPoseInterval,') == 9
    assert draw.count('.update(interval:riderPoseInterval,') == 11
    traffic_owner=(ROOT/'ios/App/NativeTrafficRiderActor.swift').read_text()
    assert traffic_owner.count('animator.update(interval:interval,') == 1
    assert traffic_owner.count('fall.update(delta:delta)') == 1
    foot_clocked = 'animator.update(at:riderTime,' in draw
    assert foot_clocked,'Remote foot retains its independently owned timestamp adapter'
    assert draw.count('.update(delta:riderDelta,') == 0
    assert draw.count('delta:riderDelta,') == 0
    assert draw.count('presentationDelta:riderDelta,') == 1 # actual remote-bike presentation owner
    if foot_clocked:
        # NPCs use the same admitted display timestamp but own a separate
        # animation collection. Keep the human clock assertion scoped to its
        # actual loop, and fail closed if either consumer moves or multiplies.
        human, ambient = draw.split('        for npc in presentedAmbientPedestrians {', 1)
        assert human.count('animator.update(at:riderTime,') == 1
        assert ambient.count('animator.update(at:riderTime,') == 1
    passenger_start = block(renderer, '    private func startPassengerBoarding(')
    assert draw.count('playback.enter(') == 3 and passenger_start.count('playback.enter(') == 1
    assert local_passenger.count('startPassengerBoarding(') == 1 and draw.count('playback.leave(') == 2
    assert 'guard let drawable = view.currentDrawable' not in draw
    drawable = renderer.index('view.currentDrawable')
    draw_call = renderer.index('drawActors(encoder:', drawable)
    assert drawable < draw_call
    return r'''
import Foundation
import simd
// Test adapters: no UIKit, device or real asynchronous dispatch occurs here.
enum AppState {case active,inactive}
final class UIApplication {static let shared=UIApplication();var applicationState:AppState = .active}
final class View {var window:Int?=1}
final class ProcessInfo {static let processInfo=ProcessInfo();var systemUptime:Double=0}
final class DispatchQueue {
    static let main=DispatchQueue();var queued:[()->Void]=[]
    func async(execute:@escaping()->Void){queued.append(execute)}
    func flush(){let all=queued;queued=[];all.forEach{$0()}}
}
struct RenderClock {var resets=0;mutating func reset(){resets+=1}}
final class RemoteFootClockSpy {var resets=0;func resetDisplayClock(){resets+=1}}
// Original-resource pose blending is exercised separately. Observe the actual
// renderer's clock/reset/retention dispatch without replacing that algorithm.
final class RemotePoseOwnerSpy {
    var resets=0,retains=0,ids=Set<String>()
    func reset(){resets+=1;ids=[]}
    func retain(_ ids:Set<String>,at:Double){retains+=1;self.ids=ids}
}
final class Actor {}
struct Player {
    var id="remote",vehicleID:String?="car",ridingSeat=1,action=1,life=100
    var vehicleDamage=""
}
struct Vehicle {var damage="";var id="same-id";var health=1000}
struct Shared {var vehicle=Vehicle(); var transform=matrix_identity_float4x4}
enum NativeVehicleDamage {
    struct Decoded {var open=Array(repeating:false,count:8)}
    // Authored damage adapter: numeric bit mask, not the production wire codec.
    static func decode(_ text:String)->Decoded? {
        guard let bits=UInt8(text) else{return nil}
        var value=Decoded()
        for part in value.open.indices{value.open[part]=(bits & (1 << part)) != 0}
        return value
    }
}
final class DamageState {
    struct Door {var open:Double=1,closed:Double=0,angle:Double=0}
    var doors=Array(repeating:Door(),count:8),releases:[(Int,Double)]=[]
    var openParts=Set<Int>()
    var burning=false
    func isOpen(_ part:Int)->Bool{openParts.contains(part)}
    func letGo(_ part:Int,angle:Double){releases.append((part,angle))}
}
final class DamageController {let state=DamageState()}
final class OtherDoorEntry {
    struct Source {var offlineDamage=true}
    final class Rig {var damage:DamageState?=DamageState()}
    var source=Source(),rig:Rig?=Rig()
}
final class OtherPool {
    var entries:[String:OtherDoorEntry]=[:],snapshots:[String:Ground.Other]=[:]
    subscript(_ id:String)->Ground.Other? {get{snapshots[id]}set{snapshots[id]=newValue}}
    func removeAll(){snapshots.removeAll()}
''' + other_release + r'''
}
final class Ground {
    var active = true
    var nativeLinearVelocity = SIMD3<Float>.zero
    struct Output {var steering:Double=0}
    struct Other {var health=1000;var burning:Bool?}
    var output:Output?,bikeLean:Float=0,bicyclePedal:Int?,bicycleCrank:Float=0,bicycleHop:Float=0
    var bicycleHopClipTime:Double?,bicycleHopClipWeight:Double?
    var others=OtherPool()
    func otherVehicle(_ id:String)->Other?{others[id]}
    let damageController: DamageController? = DamageController()
    let chassisColliders = Set<UInt64>()
    func shotVehicleColliders(_ id: String) -> Set<UInt64> { [] }
    func exit() {}
}
final class Coupling {func setOwnedVehicle(_ id:String?){}}
final class MovingExitClip {
    var available = true
    func canRollOut(_ side: Int) -> Bool { available }
}
final class RendererCarrier {
''' + declarations + r'''
    let remoteRiderFootHandoff=RemotePoseOwnerSpy()
    var remotePlayers=[Player()]
    let remoteGunAudio=NativeRemoteGunAudio(),weaponFlashes=NativeWeaponFlash()
    var onRemoteGunAudio:((NativeRemoteGunAudio.Event)->Void)?
    var legacyNetworkCamera: UInt8? = 53 // A previously completed frame.
    var localShotVehicles=[42],localShotPeople=[43],localShotVehicleSource:String?="old-source"
    var now:Double=0
    let view=View();var renderClock=RenderClock()
    var remoteServerTimeOffsetMilliseconds:Double?=1
    var driving=true,pendingVehicleExit:(()->Void)?,pendingExitPlacement:(()->Void)?
    var vehicleExitSerial:UInt64=0,currentVehicleID:String?="same-id"
    typealias Feet = (position: SIMD3<Float>, heading: Float)
    var ownRiderPlayback:NativeRiderPlayback?,ownRiderFeet:Feet?,ownRiderSide = -1
    var entryOrigin = SIMD3<Float>(10,20,5), entryStarted: Double = 0, controllingRCVehicle = false
    var usesInstalledGameplay = false
    var usesClassicPlayerMovement = false
    var footAnimator: MovingExitClip? = MovingExitClip()
    func prepareFootAnimation() {}
    var movingDriverExit: (side: Int, velocity: SIMD3<Float>)?
    var installedOffline = false
    var nativeVehicleTransform: simd_float4x4?
    var nativeVehicleWheels: [(index: Int, compression: Double)] = []
    var checkedDoorLanding: SIMD3<Float>?
    var lastDoorTarget: SIMD3<Float>?
    var exitGround: SIMD3<Float>?
    var crawlClear = true
    enum ExitPlacement {case ready(SIMD3<Float>?),unavailable}
    func resolveVehicleExit(wanted:SIMD3<Float>?,requireClearance:Bool=false,side:Int?=nil,occupiedDoorOnly:Bool=false)->ExitPlacement {
        if occupiedDoorOnly { lastDoorTarget = wanted; return exitGround.map { .ready($0) } ?? .unavailable }
        return requireClearance ? .ready(exitGround) : .unavailable
    }
    func supportedCrawlLanding(_ feet:SIMD3<Float>)->SIMD3<Float>? { feet }
    func crawlExitPathClear(from:SIMD3<Float>,to:SIMD3<Float>,excluding:Set<UInt64>=[])->Bool { crawlClear }
    var installedFeetForTest:Feet?
    var exitCaptureCount=0
    func captureInstalledExitPose(_ frame:NativeRiderPlayback.Frame){exitCaptureCount+=1}
    func installedExitFeet(_ frame:NativeRiderPlayback.Frame)->Feet?{installedFeetForTest}
    var entryFacing: Float = 0, actorHeading: Float = 0, health = 100
    var skeletalLibrary: NativeSkeletalAnimationLibrary?
    func advanceDriverBoarding(delta: Double) {}
    func cancelOfflineVehicleCapture() {}
    var ownRiderCapture:Int?,ownRiderPrevious:Int?,ownRiderAnimation:Int?
    var ownFootEntryCapture:Int?,boardingCameraAnchor:Int? // Presentation caches; actual teardown is extracted.
    var passengerAccumulator:Double=0,drivingSpeed:Float=0,flightVerticalSpeed:Float=0
    var vehiclePitch:Float=0,vehicleFallbackRoll:Float=0,activeModelOrigin:Float=0,pendingVehicleSnapshot:Int?
    var entryFlightKit:[Float]?,pullingTrafficDriver=false
    var pendingLegacyVehicleMotion:(id:String,linear:SIMD3<Float>?,angular:SIMD3<Float>?)?
    // Opaque pre130 carrier for the optional historical control only.
    var pendingVehicleBodyPose:Int?
    var activeHandling:Int?,vehicleKind="car",vehicleHorn=false,vehicleSiren=false,steeringInput:Float=0
    var vehicleWorkingControl:Float=0,vehicleLeanInput:Float=0,vehicleHop=false,exitFootIntent=false,riderDoorHolds:[String:[Int:Double]]=[:]
    var vehicleCoupling:Coupling?=Coupling()
    var riderDefinitions:NativeRiderDefinitions?,activeVehicleModel="invented",passengerSeat:Int?
    var isPassenger:Bool{passengerSeat != nil}
    var seatPlacedByServer = false
    var passengerFrame:Shared?,groundVehicle:Ground?=Ground()
    var remoteRiderPlayback:[String:(String,NativeRiderPlayback)]=[:],remoteRiderActions:[String:Int]=[:]
    var remoteRiderCapture:[String:Int]=[:],remoteRiderPrevious:[String:Int]=[:]
    var remoteFootAnimations:[String:(String,RemoteFootClockSpy)]=[:]
    // Explicit presentation-owner boundary; world-root playback is exercised
    // with its actual implementation by smoke_native_remote_motion.py.
    var remoteRootClockResets=0
    func resetRemoteFootPresentation(){remoteRootClockResets+=1}
    init(){riderMonotonicNow = {[unowned self] in self.now}}
    static func sharedDoorOpen(_ part:Int?,damage:String)->Bool{false}
''' + '\n'.join(block(renderer, marker) for marker in [
    '    private var localExitSkipsOutsideClose:', '    private var driverRiderInput:',
    '    var boardingFacing:', '    private var boardingInProgress:', '    var passengerBoardingFeet:',
    '    var driverBoardingFeet:', '    private func startPassengerBoarding(', '    private func advancePassengerBoarding(',
    '    func finishServerSeatPlacement(', '    func requestServerVehicleExit(', '    private func finishInstalledVehicleExit(',
    '    private var ownRiderExitSide:', '    private func beginMovingDriverExit(', '    private func startLocalExitPlayback(']) + r'''
    func advancePassengerForTest(_ dt: Double) { advancePassengerBoarding(delta: dt) }
    var driverInputForTest:NativeRiderAnimation.Input{driverRiderInput}
    func checkInstalledExitForTest()->Bool{finishInstalledVehicleExit()}
''' + block(renderer, '    var riderWireAction:Int') + '\n' + block(renderer, '    func deferVehicleExit(') + '\n' + block(renderer, '    func resetDisplayClock()') + '\n' + block(renderer, '    @discardableResult func beginVehicleExit(') + '\n' + old_begin + '\n' + block(renderer,'    private func discardOwnedVehicle()') + '\n' + revoke + r'''
    func resetOwnerForTest(){
''' + next(line for line in reset.splitlines() if line.strip()=='discardOwnedVehicle()') + r'''
    }
    func admitOwnerForTest(_ value:NativeRiderPlayback,passenger:Bool=false){
        if passenger {
''' + passenger_reset + r'''
        }else{
''' + enter_reset + r'''
        }
        driving=true;currentVehicleID="same-id";ownRiderPlayback=value
    }
    func clearPoseClock(){
''' + clear_line + r'''
    }
    func successfulDraw()->(Double,Double,NativeRiderPoseClock.Interval){
''' + clock + r'''
        return (riderTime,riderDelta,riderPoseInterval)
    }
    func ownPassenger(_ interval:NativeRiderPoseClock.Interval,at riderTime:Double,definition:NativeRiderDefinitions.Definition,library:NativeSkeletalAnimationLibrary,dead:Bool=false)->NativeRiderPlayback.Frame? {
        let seat=passengerSeat ?? 1,frame=passengerFrame ?? Shared(),health=dead ? 0:self.health
''' + own_passenger + r'''
        guard let sample=ownRiderPlayback?.update(interval:interval,input:''' + passenger_input + r''') else{return nil}
''' + passenger_release + r'''
        return sample
    }
    func ownDriver(_ interval:NativeRiderPoseClock.Interval,at riderTime:Double,age time:Double,definition:NativeRiderDefinitions.Definition,library:NativeSkeletalAnimationLibrary,input:NativeRiderAnimation.Input = .init(),entryOrigin:SIMD3<Float> = SIMD3(-1,0,0))->NativeRiderPlayback.Frame? {
        let sourceSeat=definition.seats[0],car=matrix_identity_float4x4
''' + own_driver + r'''
        return ownRiderPlayback?.update(interval:interval,input:input)
    }
    func installedDriverCommand(definition:NativeRiderDefinitions.Definition,library:NativeSkeletalAnimationLibrary,
                                entryOrigin:SIMD3<Float>,damage:String)->NativeRiderPlayback.Frame? {
        guard let seat=definition.seats.first,let playback=NativeRiderPlayback(definition:definition,library:library) else{return nil}
        let car=matrix_identity_float4x4,activeVehicleDamage=damage
''' + installed_entry + r'''
        return ownRiderPlayback?.update(delta:0,input:.init())
    }
    func passenger(_ interval:NativeRiderPoseClock.Interval,at riderTime:Double,player:Player,vehicleID:String,model:String="invented",damage:String="",actor:Actor,definition:NativeRiderDefinitions.Definition,library:NativeSkeletalAnimationLibrary)->NativeRiderPlayback.Frame? {
        let shared=Shared(vehicle:Vehicle(damage:damage))
''' + passenger_cache + r'''
        if let playback {
            let action=player.action&63,sourceSeat=definition.seats[player.ridingSeat]
''' + passenger_action + r'''
            return playback.update(interval:interval,input:input)
        }
        return nil
    }
    func driver(_ interval:NativeRiderPoseClock.Interval,at riderTime:Double,player:Player,model:String="invented",actor:Actor,source:NativeRiderDefinitions.Definition,library:NativeSkeletalAnimationLibrary)->NativeRiderPlayback.Frame? {
        let sourceSeat=source.seats[0],input=NativeRiderAnimation.Input(dead:player.life<=0)
''' + driver_cache + r'''
        if let playback {
            let action=player.action&63
''' + driver_action + r'''
            return playback.update(interval:interval,input:input)
        }
        return nil
    }
    func consumeDriver(_ frame:NativeRiderPlayback.Frame){
''' + release + '\n' + completion_driver + r'''
    }
    func consumePassenger(_ sample:NativeRiderPlayback.Frame){
''' + completion_passenger + r'''
    }
}
''' + (r'''
final class HistoricalRendererCarrier {
    private var lastRiderDraw: Double = 0
    func successfulDraw(at time:Double)->Double {
        ProcessInfo.processInfo.systemUptime=time
''' + old_clock + r'''
        return riderDelta
    }
}
''' if historical is not None else '')


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--historical-root',type=Path,help='Optional frozen Core115 checkout for literal historical controls, read only.')
    parser.add_argument('--before-burning-bindings',action='store_true',
                        help='Negative control: restore the three pre-fix local input bindings while retaining the current interface.')
    parser.add_argument('--before-passenger-release-bindings',action='store_true',
                        help='Negative control: restore both pre-fix local passenger release consumers.')
    parser.add_argument('--out',type=Path,default=ROOT/'local-only/research/rider-timed-116/gate')
    args=parser.parse_args()
    out=Path(os.path.abspath(args.out))
    if not out.is_relative_to(ROOT/'local-only') or any(p.is_symlink() for p in [out,*out.parents]):
        raise SystemExit('Use a regular local-only output directory.')
    if out.exists():raise SystemExit('Output exists; retain immutable prior evidence and choose a new output.')
    out.mkdir(parents=True,mode=0o700)
    old=args.historical_root.resolve() if args.historical_root else None
    if old==ROOT:raise SystemExit('Historical controls require a separate frozen checkout; current is never a historical substitute.')
    paths=[ROOT/'ios/App'/name for name in ['NativeSkeletalActor.swift','NativeRiderAnimation.swift',
        'NativeBoardingAnimation.swift','NativeRiderPlayback.swift','NativeWorldRenderer.swift']]
    paths += [ROOT/'tests/vehicles/smoke_native_rider_clock.swift',Path(__file__).resolve(),ROOT/'tests/vehicles/smoke_native_rider_timed.swift']
    shot_sources=[ROOT/'ios/App'/name for name in ['NativeAmbientPedestrianProtocol.swift','NativeAmbientTrafficProtocol.swift','NativeOrdinaryShot.swift','NativeRemoteGunAudio.swift','NativeWeaponFlash.swift']]
    shot_sources.append(ROOT/'ios/App/NativeVehicleExitInput.swift')
    paths += shot_sources
    paths += [ROOT/'ios/App/NativeOtherVehicles.swift']
    if old is not None:
        paths += [old/'ios/App'/name for name in ['NativeRiderPlayback.swift','NativeWorldRenderer.swift',
            'NativeRiderAnimation.swift','NativeBoardingAnimation.swift']]
    before={str(p):sha(p) for p in paths}
    current=paths[3].read_text();historical=None
    if old is not None:
        historical=(old/'ios/App/NativeRiderPlayback.swift').read_text()
        consumer=block(current,'    func update(delta dt:Double,')
        assert consumer==block(historical,'    func update(delta dt:Double,'),'Direct delta consumer changed.'
        name='NativeRiderAnimation.swift'
        assert block((ROOT/'ios/App'/name).read_text(),'    func update(delta dt:Double,')==block((old/'ios/App'/name).read_text(),'    func update(delta dt:Double,'),'Legacy rider equations changed.'
        name='NativeBoardingAnimation.swift'
        assert (ROOT/'ios/App'/name).read_bytes()==(old/'ios/App'/name).read_bytes(),'Legacy boarding equations changed.'
    library=paths[0].read_text().split('struct NativeSkeletalLayer {',1)[0].replace('import Metal\n','')
    fixture=paths[5].read_text().replace('@main enum RiderClockSmoke {','enum RiderClockSmoke {')
    renderer=paths[4].read_text()
    if args.before_burning_bindings:
        binding='skipOutsideClose: localExitSkipsOutsideClose'
        assert renderer.count(binding)==3,'Local close-skip binding ownership changed.'
        renderer=renderer.replace(binding,'skipOutsideClose: exitFootIntent')
    if args.before_passenger_release_bindings:
        marker='        if let release = ownRiderPlayback?.advanceSimulation(delta: delta, input: .init(dead: health <= 0, skipOutsideClose: localExitSkipsOutsideClose)), let id = currentVehicleID {'
        old='        ownRiderPlayback?.advanceSimulation(delta: delta, input: .init(dead: health <= 0, skipOutsideClose: localExitSkipsOutsideClose))'
        assert renderer.count(marker)==1
        renderer=renderer.replace(block(renderer,marker),old,1)
        marker='                    if let release=sample.releasedDoor,let id=currentVehicleID {'
        assert renderer.count(marker)==1
        renderer=renderer.replace(block(renderer,marker),'',1)
    renderer_carrier=carrier(renderer,(old/'ios/App/NativeWorldRenderer.swift').read_text() if old else None)
    placeholder='    static func sharedDoorOpen(_ part:Int?,damage:String)->Bool{false}'
    assert renderer_carrier.count(placeholder)==1
    renderer_carrier=renderer_carrier.replace(placeholder,block(paths[4].read_text(),
        '    private static func sharedDoorOpen(').replace('private static func','static func',1))
    snapshots={'ActualClipLibrary.swift':library,'RiderAnimation.swift':paths[1].read_text(),
        'BoardingAnimation.swift':paths[2].read_text(),'Playback.swift':current,
        'Fixtures.swift':fixture,'RendererCarrier.swift':renderer_carrier,
        'TimedTests.swift':paths[7].read_text()}
    for path in shot_sources:snapshots[path.name]=path.read_text()
    if historical is not None:
        snapshots['HistoricalPlayback.swift']=historical.replace('final class NativeRiderPlayback {','final class HistoricalRiderPlayback {',1)
    for name,text in snapshots.items():(out/name).write_text(text)
    binary=out/'verify'
    command=['xcrun','swiftc','-Onone','-whole-module-optimization','-j','1','-num-threads','1','-module-cache-path',str(out/'modules'),
        *[str(out/name) for name in snapshots],'-o',str(binary)]
    if historical is not None:command[2:2]=['-D','HISTORICAL_CONTROLS']
    start=time.monotonic()
    with (out/'compile.log').open('w') as log:
        process=subprocess.Popen(command,stdout=log,stderr=subprocess.STDOUT,start_new_session=True)
        (out/'compiler-process.json').write_text(json.dumps(dict(pid=process.pid,processGroup=process.pid,command=command))+'\n')
        try:compile_exit=process.wait(timeout=900)
        except subprocess.TimeoutExpired:
            os.killpg(process.pid,signal.SIGKILL);process.wait()
            (out/'compile-timeout.json').write_text(json.dumps(dict(timeoutSeconds=900,killedOwnProcessGroup=process.pid))+'\n')
            raise
    if compile_exit:
        print((out/'compile.log').read_text()[-6000:])
        raise RuntimeError('Actual-source carrier compile failed; see '+str(out/'compile.log'))
    ran=subprocess.run([str(binary)],capture_output=True,text=True,timeout=30)
    (out/'runtime.log').write_text(ran.stdout+ran.stderr)
    data=json.loads(ran.stdout)
    after={p:sha(Path(p)) for p in before}
    assert before==after,'Source or fixture changed during test.'
    report=dict(status='PASS' if ran.returncode==0 else 'FAIL',compileExit=compile_exit,runExit=ran.returncode,
        seconds=time.monotonic()-start,sourceHashes=before,sourceUnchanged=True,
        historicalExecuted=data.get('historicalExecuted',False),historicalRequested=old is not None,directDeltaConsumerUnchanged=True if old else None,
        literalRendererClockAndCommandBlocks=True,historicalClassRenameOnly=True if old else None,result=data,
        beforeBurningBindings=args.before_burning_bindings,
        beforePassengerReleaseBindings=args.before_passenger_release_bindings,
        scope='Actual CLP1 reader/planner/playback, actual clock and extracted literal renderer admission/cache/completion blocks; invented tracks and adapters. No UIKit/Metal/device/server/retail acceptance.')
    (out/'report.json').write_text(json.dumps(report,indent=2,sort_keys=True)+'\n')
    print(json.dumps(report,indent=2,sort_keys=True))
    if ran.returncode:raise SystemExit(ran.returncode)
    assert data['historicalExecuted']==(old is not None),'Historical control reporting mismatch.'


if __name__=='__main__':main()
