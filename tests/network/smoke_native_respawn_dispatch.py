#!/usr/bin/env python3
"""Actual native dead-attack/respawn callbacks with controlled health ACKs."""

import sys as _zgta_sys
from pathlib import Path as _zgta_Path
_ZGTA_ROOT = _zgta_Path(__file__).resolve().parents[2]
if str(_ZGTA_ROOT) not in _zgta_sys.path: _zgta_sys.path.insert(0, str(_ZGTA_ROOT))

from pathlib import Path
import hashlib,json,subprocess,tempfile

ROOT=Path(__file__).resolve().parents[2]
OUT=ROOT/'local-only/native-physics/tests/respawn-dispatch';OUT.mkdir(parents=True,exist_ok=True)
APP=['NativeOriginalWorldVitals','NativeOriginalWorldEffects','NativeOriginalWorldProtocol','ServerAddress','NativeInventoryPrediction','NativeOriginalWorldArsenal','NativeWeaponState','NativeWeaponShotDelivery','NativeInstalledWalkResume']
FILES=[f'ios/App/{name}.swift' for name in APP]+['ios/App/NativeGameViewController.swift','ios/App/NativeMultiplayerClient.swift','ios/App/NativeActorAnimation.swift','ios/App/NativeGameInput.swift','tests/network/smoke_native_respawn_dispatch.py']
inputs={p:(ROOT/p).read_bytes() for p in FILES}
def extract(source,marker):
    start=source.index(marker);at=source.index('{',start);depth=1;end=at+1
    while depth:
        depth+=(source[end]=='{')-(source[end]=='}');end+=1
    return source[start:end].replace('@objc ','').replace('private ','')
vc=inputs['ios/App/NativeGameViewController.swift'].decode()
mp=inputs['ios/App/NativeMultiplayerClient.swift'].decode()
prediction=extract(mp,'struct NativeHealthPrediction {')
network_methods='\n'.join(extract(mp,marker) for marker in ['    func cancelOriginalFatal()','    func respawn()','    func syncVitals(','    private func sendHealthRequest(','    @discardableResult private func applyAcknowledgedVitals('])
game_methods='\n'.join(extract(vc,marker) for marker in [
    '@objc private func attack()','    private var canUseOfflineMelee:',
    '    private func placeServerPlayer(','    private func finishRespawn()','    private func leaveForOriginalTeleport()',
    '    private func respawnInInstalledWorld()','    private func advanceOfflineArrest(', '    private func applyOfflineVitals('])
callback='\n'.join(extract(vc,marker) for marker in ['        network.onVitals =','        network.onRespawn ='])
animation=extract(inputs['ios/App/NativeActorAnimation.swift'].decode(),'struct NativeWeaponAnimation {')
elapsed_clock=extract(inputs['ios/App/NativeGameInput.swift'].decode(),'final class NativeGameplayElapsedClock {')
death_tick=extract(vc,'        if offline {\n            let now = offlineActionTime.seconds')
SWIFT=r'''
import Foundation
import CoreFoundation
var checks=0
func check(_ value:@autoclosure()->Bool,_ message:String){checks+=1;precondition(value(),message)}
HEALTH_PREDICTION
final class Socket {}
final class DisabledLegacy {func send(_ packet:[String:Any])->Bool{preconditionFailure("Legacy branch in strict self-host test")}}
final class Network {
    var healthPrediction=NativeHealthPrediction(),health=0,armour=25
    var passive=false,isReady=true,usesClientOwnedWeapons=false,transportGeneration:UInt64=1,deliveredRespawnSequence=0
    var positionAcknowledgements=false
    let originalVitals=NativeOriginalWorldVitals()
    var originalRespawnWasDead=false
    var originalRespawnRequested:Double?
    var usesOriginalWorldProtocol=false
    var legacy:DisabledLegacy?
    func clock()->Double{0}
    func sendOriginal(_ packet:[String:Any])->Bool{preconditionFailure("Original branch in strict self-host test")}
    var inventoryConnection:String?="peer-one",socket:Socket?=Socket()
    var onVitals:((Int,Int)->Void)?,onRespawn:(()->Void)?
    var requests:[[String:Any]]=[]
    func send(_ value:[String:Any]){requests.append(value)}
    func reserveShot()->NativeShotTicket?{nil}
    func detonateSatchels(){}
    func begin(_ nonce:String="peer-one",health:Int=0){
        transportGeneration+=1;inventoryConnection=nonce;socket=Socket();deliveredRespawnSequence=0
        healthPrediction.begin(connection:nonce,health:health,armour:25,revision:0,processed:0)
        self.health=health;armour=25
    }
    func disconnect(){transportGeneration+=1;inventoryConnection=nil;socket=nil;isReady=false;healthPrediction.disconnect();deliveredRespawnSequence=0}
    @discardableResult func receive(_ health:Int,processed:Int,revision:Int,respawned:Int?=nil,connection:String="peer-one")->Bool {
        var ack:[String:Any]=["connection":connection,"processed":processed,"revision":revision]
        if let respawned{ack["respawned"]=respawned}
        return applyAcknowledgedVitals(["health":health,"armour":0,"healthAck":ack])
    }
    NETWORK_METHODS
}
enum ControlState {case normal}
final class Button {var title="";func setTitle(_ value:String,for state:ControlState){title=value}}
final class Label {var text:String?=""}
final class Loading {
    var isHidden=true, detail=""
    func report(_ text:String){detail=text}
    func show(title:String,detail:String){self.detail=detail;isHidden=false}
}
final class Radio {var stops=0;func stop(){stops+=1}}
final class HUD {var samples:[Int]=[],vehicleUpdates=0;func updateVitals(health:Int,armour:Int){samples.append(health)};func updateVehicle(name:String?,speed:Float){vehicleUpdates+=1}}
struct WeaponCycle {var busy=false}
struct Ray {}
final class Renderer {
    var networkInterior:Int?,rejectInstalled=false
    var localRespawns=0, atHospital=true
    var offerArrest=false, offlineArrestIsActive=false, cancelledArrests=0, stationRestarts=0
    var driving = false, offerVehicleCapture = false, offlineVehicleCapturePending = false
    var vehiclePulloutDidEnd: (() -> Void)?
    func advanceOfflineVehicleCapture(onStart: () -> Void, onReady: @escaping () -> Void) {
        guard offerVehicleCapture, !offlineVehicleCapturePending else { return }
        offlineVehicleCapturePending = true
        vehiclePulloutDidEnd = onReady
        onStart()
    }
    func cancelOfflineVehicleCapture() { offlineVehicleCapturePending = false }
    func finishOfflineVehicleCapture() -> Bool {
        guard offlineVehicleCapturePending else { return false }
        cancelOfflineVehicleCapture()
        offerArrest = true
        return true
    }
    func beginOfflineArrest() -> Bool {
        guard offerArrest else { return false }
        offerArrest=false; offlineArrestIsActive=true
        return true
    }
    func cancelOfflineArrest(){cancelledArrests+=1;offlineArrestIsActive=false}
    func finishOfflineArrest() throws {
        guard !rejectInstalled else {throw NSError(domain:"Station placement",code:1)}
        stationRestarts+=1;offlineArrestIsActive=false
    }
    func respawnInInstalledWorld()throws -> Bool {
        guard !rejectInstalled else {throw NSError(domain:"Installed coverage",code:1)}
        localRespawns+=1
        return atHospital
    }
    func placeInstalledNetworkPlayer(at point:SIMD3<Float>,heading:Float?,interior:Int,ground:Bool)throws {
        guard !rejectInstalled && interior==0 else {throw NSError(domain:"Installed coverage",code:1)}
        teleport(x:point.x,y:point.y,z:point.z,direction:heading)
    }
    var isChuting=false,isClimbing=false,swimming=false,wearingJetpack=false,crouching=false
    var canRequestFootWeaponFire=true,canUseFootUtility=true
    var hasNativeFootWeaponTiming=false,hasNativeFootMeleeTiming=false
    var health=0,exits=0,deploys=0,teleports:[SIMD3<Float>]=[],feet=SIMD3<Float>(100,200,30)
    func openParachute(){deploys+=1}
    func requestFootWeaponFire()->Bool{false}
    func requestFootMeleeAttack()->Bool{false}
    func fireWeapon(clip:String,duration:Float){}
    // Controlled renderer boundary records ownership/effect calls; the actual
    // Renderer implementation is exercised by the original-renderer gate.
    var originalLeaves=0,effectClears=0
    func leaveVehicleForOriginalTeleport(){originalLeaves+=1}
    func revokeVehicleForServerPlacement(){exits+=1}
    func setOriginalActorEffects(burning:Bool,coughing:Bool){check(!burning && !coughing,"Respawn re-enabled actor effects");effectClears+=1}
    func exitVehicle(){exits+=1}
    func teleport(x:Float,y:Float,z:Float,direction:Float?=nil){feet=SIMD3(x,y,z);teleports.append(feet)}
}
final class ReloadAudio {var cancels=0;func cancelReload(){cancels+=1}}
enum InstalledWorld {case offline,multiplayer}
final class Game {
    func detonateSatchels() { network.detonateSatchels() }
    let worldLoading=Loading()
    let offlineActionTime=NativeGameplayElapsedClock()
    final class Fade {var alpha=CGFloat.zero}
    let offlineDeathFade=Fade()
    func advanceDeath(offline: Bool = true, populationActive: Bool = true) { DEATH_TICK }
    var offlineDeathRecovery = NativeInstalledWalkResume.DeathRecovery.alive
    var installedWorld:InstalledWorld?,installedServerPlaced=false,lastNetwork=10.0,issue:String?
    var recordIsolatedGameplay=false,isolatedPlacementCount=0,installedWorldReady=true
    var previousAudioPosition:SIMD3<Float>? = .zero
    var offlineDamageRemainder=0.25
    var offlineArmourDamageRemainder: Double?
    var offlineSaves:[NativeInstalledWalkResume.Vitals]=[]
    func refreshInstalledParking(_ renderer:Renderer) {}
    func saveOfflinePosition(){
        offlineSaves.append(.init(health:network.health,armour:network.armour,damageRemainder:offlineDamageRemainder))
    }
    func showInstallationIssue(_ explanation:String,canImport:Bool){issue=explanation}
    var acceptsHeldInput=true,currentVehicle:Int?=42,renderer:Renderer?=Renderer(),weaponCycle=WeaponCycle()
    func completeVehicleExit(afterExit: () -> Void) {
        currentVehicle = nil
        renderer?.driving = false
        afterExit()
    }
    let originalEffects=NativeOriginalWorldEffects()
    let audio=ReloadAudio()
    var originalExitToken:UInt64?
    let network:Network, weapons:NativeWeaponState
    let status=Label(),vitals=Label(),vehicleButton=Button(),attackButton=Button(),radio=Radio(),gameHUD=HUD()
    var lastAttackTime:Double = -.infinity,resets=0,heldFire=true,drivingChanges:[Bool]=[]
    var usingPistol:Bool{weapons.current.isGun}
    init(_ network:Network=Network(), weapons:NativeWeaponState=NativeWeaponState(allowLegacySnapshots:true)) {
        self.network=network;self.weapons=weapons;installCallbacks()
    }
    func installCallbacks(){
        CALLBACKS
    }
    func resetControls(){resets+=1;heldFire=false}
    func updateAuxiliaryControls(){} // Actual UI-context dispatch is a separate gate.
    func setDrivingControls(_ driving:Bool){drivingChanges.append(driving)}
    func updateWeaponHUD(){}
    func currentShotRay(weapon:Int,left:Bool)->Ray?{nil}
    func emitWeaponShot(weapon:Int,left:Bool,ticket:NativeShotTicket?,ray:Ray){}
    GAME_METHODS
}
@main enum Verify {
    static func main(){
        let accepted=Game();accepted.network.begin();let initial=accepted.renderer!.feet
        accepted.attack()
        check(accepted.network.requests.count==1 && accepted.network.requests[0]["kind"] as? String=="respawn","Dead attack did not submit one health request")
        check(accepted.network.health==0 && accepted.currentVehicle==42 && accepted.renderer!.feet==initial && accepted.renderer!.exits==0 && accepted.resets==0 && accepted.heldFire,"Respawn request teleported/reset before acceptance")
        check(accepted.status.text=="RESPAWN REQUESTED","Request feedback lost")
        accepted.attack();check(accepted.network.requests.count==1 && accepted.renderer!.teleports.isEmpty,"Held/repeated request duplicated pending respawn")
        let beforeReloadCancels=accepted.audio.cancels
        check(accepted.network.receive(100,processed:1,revision:1,respawned:1),"Accepted acknowledgement was rejected")
        check(accepted.audio.cancels==beforeReloadCancels+1,"Accepted respawn retained queued reload audio")
        check(accepted.network.health==100 && accepted.currentVehicle==nil && accepted.renderer!.exits==1 && accepted.radio.stops==1 && accepted.drivingChanges==[false],"Accepted respawn did not transfer vehicle/control ownership")
        check(accepted.resets==1 && !accepted.heldFire && accepted.renderer!.teleports==[SIMD3(1480,-1738,13)],"Accepted respawn must reset/teleport exactly once")
        check(accepted.status.text=="RESPAWNED AT THE CITY CENTRE" && accepted.vehicleButton.title=="ENTER CAR","Accepted callback presentation missing")
        _=accepted.network.receive(100,processed:1,revision:1,respawned:1)
        check(accepted.resets==1 && accepted.renderer!.teleports.count==1 && accepted.renderer!.exits==1,"Duplicate acknowledgement displaced player again")
        check(accepted.audio.cancels==beforeReloadCancels+1,"Duplicate live acknowledgement canceled a fresh reload owner")

        let rejected=Game();rejected.network.begin();rejected.attack()
        check(rejected.network.receive(0,processed:1,revision:1),"Rejected request was not acknowledged")
        // The real onVitals(0) cancels dead input. It is not finishRespawn and
        // must preserve vehicle/world position until a real accepted respawn.
        check(rejected.network.health==0 && rejected.currentVehicle==42 && rejected.renderer!.feet==initial && rejected.renderer!.teleports.isEmpty && rejected.renderer!.exits==0 && rejected.radio.stops==0 && rejected.drivingChanges.isEmpty,"Rejected respawn executed the respawn reset")
        check(rejected.resets==1 && rejected.status.text=="RESPAWN REQUESTED","Death vitals callback or request state was hidden")
        rejected.attack();check(rejected.network.requests.count==2,"Rejected respawn blocked a fresh retry")
        check(rejected.network.receive(100,processed:2,revision:2,respawned:2),"Retry acceptance rejected")
        check(rejected.renderer!.teleports.count==1 && rejected.currentVehicle==nil,"Retry did not complete exactly once")

        for marker in [nil,0,9] as [Int?] {
            let healed=Game();healed.network.begin();healed.attack()
            check(healed.network.receive(50,processed:1,revision:1,respawned:marker),"Authoritative unrelated heal rejected")
            check(healed.network.health==50 && healed.renderer!.teleports.isEmpty && healed.currentVehicle==42 && healed.resets==0,"Unrelated heal or mismatched respawn marker displaced the player")
        }
        let unsolicited=Game();unsolicited.network.begin()
        check(unsolicited.network.receive(100,processed:0,revision:1,respawned:0),"Server heal without request rejected")
        check(unsolicited.renderer!.teleports.isEmpty && unsolicited.currentVehicle==42 && unsolicited.resets==0,"No-pending marker fabricated a respawn")

        let replaced=Game();replaced.network.begin();replaced.attack();replaced.network.begin("peer-two")
        check(!replaced.network.receive(100,processed:1,revision:1,respawned:1),"Foreign-peer acknowledgement accepted")
        check(replaced.renderer!.teleports.isEmpty && replaced.network.health==0,"Old peer displaced replacement world")
        replaced.attack();check(replaced.network.receive(100,processed:1,revision:1,respawned:1,connection:"peer-two"),"New peer acceptance rejected")
        check(replaced.renderer!.teleports.count==1,"New peer callback missing")

        let legacy=Game();legacy.attack()
        check(legacy.network.health==100 && legacy.renderer!.teleports.count==1 && legacy.resets==1 && legacy.currentVehicle==nil && legacy.network.requests.isEmpty,"Legacy synchronous callback behavior was lost")
        check(legacy.status.text=="RESPAWNED AT THE CITY CENTRE","Inline accepted feedback overwritten by request label")
        legacy.network.respawn();check(legacy.renderer!.teleports.count==1,"Live legacy player respawned twice")
        let legacyHeal=Game();legacyHeal.network.syncVitals(from:["health":100,"armour":0])
        check(legacyHeal.renderer!.teleports.isEmpty && legacyHeal.resets==0,"Legacy ordinary heal became respawn")

        // Exercise the actual newly linked original branch, with real effect
        // and fatal-token owners plus recorded Renderer/UI call boundaries.
        for wasDead in [false,true] {
            let original=Game();original.network.usesOriginalWorldProtocol=true
            original.network.originalRespawnWasDead=wasDead;original.originalExitToken=17
            _=original.originalEffects.light();original.originalEffects.whiff(random:{0.5})
            _=original.network.originalVitals.deferMovingCarSelfKill(nowMilliseconds:0,drivingCar:true,speed:2)
            original.finishRespawn()
            check(original.network.originalVitals.pendingFatal==nil && original.originalExitToken==nil,"Original respawn retained delayed vehicle fatal ownership")
            check(original.currentVehicle==nil && original.renderer!.originalLeaves==1 && original.radio.stops==1 && original.drivingChanges==[false] && original.gameHUD.vehicleUpdates==1,"Original respawn failed vehicle/UI ownership transfer")
            check(original.renderer!.teleports==[SIMD3(1154.13,-1771.15,16.6)] && original.status.text=="RESPAWNED" && original.resets==1,"Original spawn destination/reset diverged")
            check(original.renderer!.effectClears==(wasDead ? 1:0) && original.originalEffects.burning == !wasDead && original.originalEffects.coughing == !wasDead,"Original living teleport cleared effects or dead respawn retained them")
        }

        let originalISO=Game();originalISO.installedWorld = .multiplayer;originalISO.network.usesOriginalWorldProtocol=true
        originalISO.renderer!.rejectInstalled=true;originalISO.finishRespawn()
        check(originalISO.renderer!.teleports.isEmpty && originalISO.issue != nil && !originalISO.network.isReady && !originalISO.installedServerPlaced && originalISO.status.text != "RESPAWNED","Unsupported original-service respawn reported success or published an unverified position")
        for didPlace in [false,true] {
            let inventory=NativeWeaponState(policy:.installedOffline)
            inventory.configureOfflineArsenal([.init(id:22,slot:2,capacity:17,kind:"INSTANT_HIT",wait:0,reload:1)])
            inventory.restoreOfflineRounds([(id:22,clip:5,reserve:30)],selected:22)
            let offlineISO=Game(weapons:inventory);offlineISO.installedWorld = .offline;offlineISO.network.isReady=false
            offlineISO.renderer!.rejectInstalled = !didPlace
            offlineISO.attack()
            check(offlineISO.network.requests.isEmpty && offlineISO.renderer!.teleports.isEmpty &&
                  offlineISO.resets==1 && offlineISO.audio.cancels==1,"Offline ISO respawn must reset input and avoid a network request")
            check(offlineISO.renderer!.localRespawns==(didPlace ? 1:0) &&
                  offlineISO.network.health==(didPlace ? 100:0) && offlineISO.network.armour==(didPlace ? 0:25),
                  "Offline vitals changed before accepting installed placement")
            check(didPlace ? offlineISO.currentVehicle == nil && offlineISO.status.text == "RECOVERED AT HOSPITAL"
                           : offlineISO.currentVehicle == 42 && offlineISO.radio.stops == 0,
                  "Offline recovery lost the vehicle on rejection or reported the wrong destination")
            check(offlineISO.worldLoading.isHidden != didPlace, "Recovery scenery cover did not follow the accepted spawn")
            check(didPlace ? inventory.offlineRounds.isEmpty && inventory.selected == 0
                           : inventory.ownsOfflineWeapon(22) && inventory.rounds == 5 && inventory.reserve == 30,
                  "Weapon loss must happen only on accepted offline recovery")
            check(didPlace ? offlineISO.offlineSaves == [.init(health:100,armour:0,damageRemainder:0)]
                           : offlineISO.offlineSaves.isEmpty && offlineISO.issue != nil,
                  "Offline respawn saved healthy progress before accepting installed placement")
        }
        let partial=Game();partial.installedWorld = .offline;partial.renderer!.atHospital=false
        partial.attack()
        check(partial.status.text=="RECOVERED IN SAN ANDREAS" && partial.network.health==100,
              "Partial installations must identify the fallback recovery")
        for hz in [15,30,60,120] {
            var recovery = NativeInstalledWalkResume.DeathRecovery.alive
            check(!recovery.isDue(health:0, at:10), "Death skipped its presentation")
            for frame in 0..<(5*hz) {
                let elapsed=Double(frame)/Double(hz), now=10+elapsed
                check(!recovery.isDue(health:0, at:now), "Early hospital placement")
                check(abs(recovery.blackOpacity(at:now)-max(0,(elapsed-3)/2))<0.000001,
                      "The death scene did not hold and then fade smoothly to black")
            }
            check(recovery.blackOpacity(at:15)==1 && recovery.isDue(health:0, at:15), "Placement must wait for full black")
            check(!recovery.isDue(health:0, at:100), "Unresolved placement retried on its own")
            check(!recovery.isDue(health:100, at:101) && !recovery.isDue(health:0, at:102) &&
                  recovery.isDue(health:0, at:107), "Second life did not get a fresh death timer")
            recovery = .arriving(since: 15)
            for frame in 0...(3*hz) {
                let elapsed=Double(frame)/Double(hz), now=15+elapsed
                check(!recovery.isDue(health:100,at:now) && abs(recovery.blackOpacity(at:now)-(1-elapsed/3))<0.000001,
                      "The accepted hospital scene did not reveal over three seconds")
            }
        }
        var interrupted=NativeInstalledWalkResume.DeathRecovery.arriving(since: 0)
        check(!interrupted.isDue(health:0,at:1) && abs(interrupted.blackOpacity(at:1)-2.0/3)<0.000001,
              "Dying during hospital arrival introduced a flash")
        check(interrupted.blackOpacity(at:3)==0 && interrupted.blackOpacity(at:5)==0.5 &&
              interrupted.isDue(health:0,at:6), "A subsequent death lost its own hold and fade")
        let visual=Game();visual.installedWorld = .offline
        visual.advanceDeath()
        for _ in 0..<8 { visual.offlineActionTime.advance(by:0.5);visual.advanceDeath() }
        check(visual.offlineDeathFade.alpha==0.5 && visual.renderer!.localRespawns==0, "Visual fade did not precede placement")
        for _ in 0..<5 { visual.advanceDeath(populationActive:false) }
        check(visual.offlineDeathFade.alpha==0.5, "A suspended game advanced the fade")
        for _ in 0..<2 { visual.offlineActionTime.advance(by:0.5);visual.advanceDeath() }
        check(visual.offlineDeathFade.alpha==1 && visual.renderer!.localRespawns==1, "Hospital transfer exposed a partial frame")
        for _ in 0..<6 { visual.offlineActionTime.advance(by:0.5);visual.advanceDeath() }
        check(visual.offlineDeathFade.alpha==0 && visual.renderer!.localRespawns==1, "Hospital never cleared the fade")
        for outcome in ["placed","obstructed","interrupted","death"] {
            let arsenal=NativeWeaponState(policy:.installedOffline)
            arsenal.configureOfflineArsenal([.init(id:22,slot:2,capacity:17,kind:"INSTANT_HIT",wait:0,reload:1)])
            arsenal.restoreOfflineRounds([(id:22,clip:5,reserve:30)],selected:22)
            let game=Game(weapons:arsenal);game.installedWorld = .offline;game.currentVehicle=nil
            game.network.health=45
            game.network.isReady=false
            game.renderer!.offerArrest=true
            game.advanceOfflineArrest(at:0)
            check(game.offlineDeathRecovery.arrestPending && game.heldFire==false && game.status.text=="BUSTED",
                  "Custody did not block input and show the arrest")
            for frame in 1..<300 {
                let now=Double(frame)/60
                game.advanceOfflineArrest(at:now)
                check(game.renderer!.stationRestarts==0 && game.offlineDeathRecovery.arrestPending, "Custody skipped its fade")
                check(abs(game.offlineDeathRecovery.blackOpacity(at:now)-max(0,(now-3)/2))<0.000001,
                      "Custody changed the hold and fade schedule")
            }
            game.renderer!.rejectInstalled = outcome=="obstructed"
            if outcome=="interrupted" {game.renderer!.offlineArrestIsActive=false}
            if outcome=="death" {game.network.health=0}
            game.advanceOfflineArrest(at:5)
            game.advanceOfflineArrest(at:6)
            check(!game.offlineDeathRecovery.arrestPending && game.renderer!.localRespawns==0,
                  "Custody used hospital recovery or never cleared")
            check(game.network.requests.isEmpty && game.renderer!.stationRestarts==(outcome=="placed" ? 1:0),
                  "Custody sent network state or used unverified placement")
            if outcome=="placed" {
                check(game.network.health==100 && game.network.armour==0 && arsenal.offlineRounds.isEmpty &&
                      game.offlineSaves.count==1 && game.status.text=="RELEASED AT POLICE STATION" &&
                      game.offlineDeathRecovery.blackOpacity(at:5)==1, "Verified station placement did not recover and save")
            } else {
                check(game.renderer!.cancelledArrests==1 && game.network.health==(outcome=="death" ? 0:45) &&
                      arsenal.ownsOfflineWeapon(22) && game.offlineSaves.isEmpty, "Interrupted custody confiscated inventory or saved")
            }
        }
        let captured = Game()
        captured.installedWorld = .offline
        captured.network.health = 100
        captured.renderer!.driving = true
        captured.renderer!.offerVehicleCapture = true
        captured.advanceOfflineArrest(at: 0)
        check(captured.offlineDeathRecovery.vehicleCapturePending && !captured.heldFire,
              "Driver capture failed to hold vehicle inputs")
        captured.advanceOfflineArrest(at: 8)
        check(captured.offlineDeathRecovery.blackOpacity(at: 8) == 0 && captured.currentVehicle == 42 &&
              captured.renderer!.stationRestarts == 0 && captured.offlineSaves.isEmpty,
              "Driver capture restarted before vehicle egress")
        captured.renderer!.vehiclePulloutDidEnd?()
        check(captured.currentVehicle == nil && !captured.offlineDeathRecovery.arrestPending,
              "Driver capture failed to hand back to foot ownership")
        captured.advanceOfflineArrest(at: 8)
        captured.advanceOfflineArrest(at: 12.9)
        check(captured.offlineDeathRecovery.arrestPending && captured.renderer!.stationRestarts == 0,
              "Foot custody inherited the driver's elapsed fade")
        captured.advanceOfflineArrest(at: 13)
        check(captured.renderer!.stationRestarts == 1 && captured.offlineSaves.count == 1,
              "Driver exit never reached verified station placement")
        var overnight = NativeInstalledWalkResume.WorldClock(restored: 7*1_440_000 - 60_000 + 450, epochMilliseconds:0)
        overnight.advanceForRestart()
        check(overnight.milliseconds == 660_000, "Hospital stay missed week rollover or retained a partial game minute")
        let offline=Game();offline.network.begin();offline.acceptsHeldInput=false;offline.attack()
        check(offline.network.requests.isEmpty && offline.renderer!.teleports.isEmpty,"Offline input requested a respawn")
        offline.acceptsHeldInput=true;offline.network.isReady=false;offline.attack()
        check(offline.network.requests.isEmpty && offline.network.health==0 && offline.renderer!.teleports.isEmpty,"Lost-ready race optimistically respawned")
        let blocked=Game();blocked.network.begin();blocked.weaponCycle.busy=true;blocked.attack()
        check(blocked.network.requests.isEmpty,"Busy action passed attack ownership guard")
        let foot=Game();foot.currentVehicle=nil;foot.network.begin();foot.attack();_=foot.network.receive(100,processed:1,revision:1,respawned:1)
        check(foot.renderer!.teleports.count==1 && foot.renderer!.exits==0 && foot.radio.stops==0 && foot.drivingChanges.isEmpty,"On-foot respawn manufactured vehicle exit")
        let deadCanopy=Game();deadCanopy.network.begin();deadCanopy.renderer!.isChuting=true;deadCanopy.attack()
        check(deadCanopy.network.requests.count==1 && deadCanopy.renderer!.deploys==0 && deadCanopy.renderer!.teleports.isEmpty,"Dead parachutist deployed instead of requesting acknowledged respawn")

        // API callbacks may synchronously change world ownership. The ACK
        // caller must recheck that boundary before moving a replacement world.
        for boundary in ["disconnect","replace"] {
            let h=Game();h.network.begin();h.attack();let normal=h.network.onVitals
            h.network.onVitals={hp,armour in normal?(hp,armour);if boundary=="disconnect"{h.network.disconnect()}else{h.network.begin("replacement")}}
            _=h.network.receive(100,processed:1,revision:1,respawned:1)
            check(h.renderer!.teleports.isEmpty && h.currentVehicle==42,"Accepted old ACK crossed a reentrant \(boundary) boundary")
        }
        // A sequenced respawn ACK can arrive after a newer authoritative
        // placement. Its presentation callback must not move/revoke that world.
        let strict=Game();strict.network.positionAcknowledgements=true;strict.network.begin();strict.attack()
        let newerPlacement=SIMD3<Float>(700,800,60);strict.renderer!.feet=newerPlacement
        check(strict.network.receive(100,processed:1,revision:1,respawned:1),"Strict accepted respawn ACK rejected")
        check(strict.renderer!.feet==newerPlacement && strict.renderer!.teleports.isEmpty,"Late strict respawn ACK overwrote a newer server placement")
        check(strict.currentVehicle==42 && strict.renderer!.exits==0 && strict.radio.stops==0 && strict.drivingChanges.isEmpty,"Late strict respawn ACK revoked a newer role")
        check(strict.resets==1 && !strict.heldFire && strict.status.text=="RESPAWNED","Strict accepted respawn presentation did not complete once")
        _=strict.network.receive(100,processed:1,revision:1,respawned:1)
        check(strict.resets==1 && strict.renderer!.teleports.isEmpty && strict.currentVehicle==42,"Duplicate strict respawn ACK repeated presentation or placement")
        print("PASS actual respawn dispatch and offline custody: \(checks) checks; transport ownership, death and arrest timing, verified placement, and interrupted recovery")
    }
}
'''

def main():
    with tempfile.TemporaryDirectory(prefix='run-',dir=OUT) as temporary:
        folder=Path(temporary);sources=[]
        for name in APP:
            p=folder/(name+'.swift');p.write_bytes(inputs[f'ios/App/{name}.swift']);sources.append(str(p))
        main=SWIFT.replace('HEALTH_PREDICTION',prediction).replace('NETWORK_METHODS',network_methods).replace('CALLBACKS',callback).replace('GAME_METHODS',game_methods).replace('DEATH_TICK',death_tick)+'\n'+animation+'\n'+elapsed_clock
        p=folder/'main.swift';p.write_text(main);sources.append(str(p));exe=folder/'verify'
        compile=subprocess.run(['xcrun','swiftc','-whole-module-optimization','-Onone','-num-threads','1','-parse-as-library','-module-cache-path',str(OUT/'module-cache'),*sources,'-o',str(exe)],capture_output=True,text=True,timeout=900)
        (OUT/'compile.log').write_text(compile.stdout+compile.stderr)
        if compile.returncode:print(compile.stdout+compile.stderr);compile.check_returncode()
        result=subprocess.run([str(exe)],capture_output=True,text=True)
        print(result.stdout,end='');print(result.stderr,end='')
        (OUT/'report.json').write_text(json.dumps({'status':'PASS' if result.returncode==0 else 'FAIL','output':result.stdout+result.stderr,
            'sourceHashes':{p:hashlib.sha256(data).hexdigest() for p,data in inputs.items()},
            'liveFilesStillMatchSnapshot':{p:(ROOT/p).read_bytes()==data for p,data in inputs.items()},
            'evidence':'Extracted actual GameVC attack/finishRespawn/onVitals/onRespawn plus health prediction and network ACK methods; controlled send/UI carriers',
            'limit':'No HTTP/WS listener, Renderer/UI/device or retail-runtime execution; separate actual health wire gate validates transport'},indent=2)+'\n')
        result.check_returncode()
if __name__=='__main__':main()
