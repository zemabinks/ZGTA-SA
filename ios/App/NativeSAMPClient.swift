import Foundation
import ZGTASAMPTransport

/// Actual legacy transport and game handshake. RakNet acceptance alone never
/// sets `spawned`: the server's class/spawn transaction must complete first.
/// Native rendering/input remain outside this client; no bot movement loop.
final class NativeSAMPClient {
    enum State: String { case stopped, connecting, accepted, selecting, spawning, spawned, wasted, failed }
    struct Vehicle {let id:UInt16,model:Int;var position:SIMD3<Float>;var heading:Float;var health:Float;let colors:[Int];var pitch:Float=0,roll:Float=0
        var damage = NativeSAMPProtocol.VehicleDamage()
        var parameters = NativeSAMPProtocol.VehicleParameters()
        var sirenInstalled = false
        var sirenRevision: UInt64 = 0
        var flightKit: [Float]?
        /// A streamed train starts on the original rails. Once a driver owns
        /// its pose, that wire pose must not be reinterpreted as a new spawn.
        var hasDriverPose = false
        /// Wire velocities remain in GTA units; this never grants driver ownership.
        var unoccupiedMotion:NativeSAMPProtocol.Unoccupied?
        var isTrain:Bool {[449,537,538,569,570,590].contains(model)}
        var trailerID: UInt16?
        mutating func moveTrailer(_ frame: NativeSAMPProtocol.Trailer) {
            unoccupiedMotion=nil
            let q = frame.rotation
            let angles = NativeSAMPProtocol.nativeAngles(q / sqrt(q.x*q.x + q.y*q.y + q.z*q.z + q.w*q.w))
            position = frame.position
            heading = angles.heading
            pitch = angles.pitch
            roll = angles.roll
        }
    }
    enum VehicleOccupancy: Equatable {
        case onFoot
        case driving(vehicle: UInt16)
        case seated(vehicle: UInt16, seat: Int)
        case awaitingPosition
        var vehicleID:UInt16? {
            switch self {case .driving(let id),.seated(let id,_):return id;default:return nil}
        }
    }
    struct LocalSync {
        let root:SIMD3<Float>
        let occupancy:VehicleOccupancy
        var lastEquippedAnimation: NativeSAMPProtocol.EquippedAnimation?
    }
    struct Player {
        let id: UInt16
        var name: String
        var skin = 7
        var customSkin: Int?
        var position = SIMD3<Float>.zero
        var heading: Float = 0, pitch: Float = 0, roll: Float = 0
        var health = 100, armour = 0, weapon = 0
        var weaponSkills = NativeSAMPProtocol.defaultWeaponSkills
        var team:UInt8=255
        var fightingStyle:UInt8=4
        var driverSteering: NativeSAMPProtocol.SteeringSample?
        var driverSignals = 0
        var driverKeys:UInt16=0
        var driverEpoch:UInt64=0
        var forwardSpeed: Float = 0
        var footSupport: NativeSAMPProtocol.FootSupport?
        var footAxes = SIMD2<Int16>.zero
        var footKeys: UInt16 = 0
        var passengerDriveBy = false, passengerCuffed = false
        var passengerEpoch:UInt64=0
        var passengerKeys: UInt16 = 0
        var passengerAxes = SIMD2<Int16>.zero
        var footAnimation: (id: UInt16, flags: UInt16) = (0, 0)
        var cameraFront: SIMD3<Float>?
        var cameraMode:UInt8=0, cameraWeaponState:UInt8=0
        var aimWeapon: Int?
        var holdingStreamFire: Bool {
            guard occupancy == .onFoot, health > 0, !serverReportedDeath,
                  weapon == 37 || weapon == 41 || weapon == 42,
                  action == 0 || (action == 1 && weapon == 41) else { return false }
            return footKeys & 4 != 0 && aimWeapon == weapon && cameraFront != nil
                && (cameraWeaponState == 1 || cameraWeaponState == 2)
        }
        var lookPitch: Float = 0
        var shotCount = 0
        var aimPitch: Float? {
            guard occupancy == .onFoot, !serverReportedDeath, weapon != 0, footKeys & (128 | 4) != 0 else { return nil }
            return lookPitch
        }
        var aimYaw: Float {
            guard aimPitch != nil, let front = cameraFront, hypot(front.x, front.y) > 0.00001 else { return 0 }
            let delta = heading - atan2(front.x, front.y)
            return min(1.4, max(-1.4, atan2(sin(delta), cos(delta))))
        }
        var velocity = SIMD3<Float>.zero
        var occupancy: VehicleOccupancy = .onFoot
        var vehicle: UInt16? {
            if case .driving(let id) = occupancy { return id }
            return nil
        }
        var passenger:(vehicle:UInt16,seat:Int)? {
            if case .seated(let vehicle,let seat)=occupancy{return(vehicle,seat)}
            return nil
        }
        var action = 0
        var receivedAt: Double = 0
        var serverReportedDeath = false
    }
    let address:String,nickname:String,version:NativeSAMPProtocol.Version,installationID:String
    private let password:String
    private var handle:UInt64=0
    private var timer:DispatchSourceTimer?
    private var vehicleSirenEpoch: UInt64 = 0
    private var passengerEpoch:UInt64=0
    private var driverEpoch:UInt64=0
    private var joined=false
    private var spawnRequested=false
    private var reportedWeaponSlots: [Int: NativeSAMPProtocol.WeaponSlot] = [:]
    private var nextWeaponReport = -Double.infinity
    private var spawnInfo:NativeSAMPProtocol.Spawn?
    private(set) var state:State = .stopped
    /// Retain the cause through automatic retries; a successful spawn clears it.
    private(set) var lastFailure: String?
    private(set) var terminalJoinFailure: String?
    private(set) var localWeaponSkills: [UInt16] = []
    var onLocalWeaponSkills: (([UInt16]) -> Void)?
    private(set) var localFightingStyle:UInt8=4
    var onLocalFightingStyle:((UInt8)->Void)?
    private var initialFightingStyles=[UInt16:UInt8]()
    private var initialTeams=[UInt16:UInt8]()
    private(set) var localTeam:UInt8=255
    private(set) var lagCompensation=1,vehicleFriendlyFire=false
    // NO_TEAM is255. Ordinary hits between members of a non-neutral team do
    // no injury; the separate knife stealth-kill task is still unimplemented.
    private static func canDamageTeams(_ source:UInt8,_ target:UInt8)->Bool {
        source==255 || target==255 || source != target
    }
    func canDamagePlayer(_ id:UInt16)->Bool {
        guard localID != nil,id != localID,let target=players[id],!target.serverReportedDeath else{return false}
        return Self.canDamageTeams(localTeam,target.team)
    }
    func canDamageLocalPlayer(from id:UInt16)->Bool {
        guard localID != nil,id != localID,let source=players[id],!source.serverReportedDeath else{return false}
        return Self.canDamageTeams(source.team,localTeam)
    }
    func canDamageLocalDrivenVehicle(from id:UInt16)->Bool {
        guard localID != nil,id != localID,let source=players[id],!source.serverReportedDeath else{return false}
        return vehicleFriendlyFire || Self.canDamageTeams(source.team,localTeam)
    }
    // A gamemode may call SetPlayerSkillLevel in OnPlayerConnect, before
    // InitGame establishes our player ID. Keep only the latest value per slot.
    private var initialWeaponSkills: [UInt16: [UInt16]] = [:]
    private(set) var localID:UInt16?
    var onLocalIdentity: ((UInt16?) -> Void)?
    private(set) var classCount=0,classIndex=0
    private(set) var footMilliseconds=30,carMilliseconds=30,weaponMilliseconds=30
    var onEnvironment:((Int?,Int?,Int?,Bool?)->Void)?
    private(set) var players:[UInt16:Player]=[:]
    /// ServerJoin membership outlives streamed entities. A nil callback resets
    /// snapshot readiness only when the actual transport/session is reset.
    private(set) var roster:[UInt16:String]=[:]
    var onRoster:(([UInt16:String]?)->Void)?
    private(set) var vehicles:[UInt16:Vehicle]=[:]
    private(set) var receivedRPCs=Set<UInt8>()
    var onState:((State)->Void)?
    var onGameplayCommand:((NativeSAMPGameplayCommands.Event)->Void)?
    private(set) var gameplayGeneration:UInt64=0
    private var gameplaySequence:UInt64=0
    private(set) var controllable=true,spectating=false
    private(set) var manualVehicleEngineAndLights = false
    private(set) var gravity:Float?
    var onStatus:((String)->Void)?
    var onClass:((NativeSAMPProtocol.Spawn)->Void)?
    /// RPC68 changes the next spawn data; it does not authorize selection or
    /// respawn a live actor. Keep this separate from accepted RPC128 classes.
    var onSpawnInfo:((NativeSAMPProtocol.Spawn)->Void)?
    var onSpawn:((NativeSAMPProtocol.Spawn)->Void)?
    var onPosition: ((SIMD3<Float>, Float?, Bool) -> Void)?
    var onHeading:((Float)->Void)?
    var onPlayers:(([Player])->Void)?
    var onRemoteBullet: ((NativeSAMPCombatSync.Remote<NativeSAMPCombatSync.Bullet>, Bool) -> Void)?
    var onVehicles:(([Vehicle])->Void)?
    var onVehicleCondition:((UInt16,Float?,String?)->Void)?
    var onVitals:((Int?,Int?)->Void)?
    /// Exact server RPC14/66 float values, separate from quantized sync bytes.
    var onPreciseVitals:((Float?,Float?)->Void)?
    private(set) var preciseHealth:Float=100,preciseArmour:Float=0
    private(set) var lastQueuedCar:NativeSAMPProtocol.Car?
    private(set) var lastQueuedLocalSync:LocalSync?
    var onChat:((String)->Void)?
    var onRawRPC:((NativeSAMPProtocol.RPC)->Void)?
    var onSkin:((Int)->Void)?
    var onEnter:((UInt16,UInt8)->Void)?
    var onRequestedVehicleExit: ((@escaping () -> Void) -> Bool)?
    var onExit: ((_ forced: Bool) -> Void)?
    private var vehicleRemovalRevision: UInt64 = 0
    var onLocalTasksCleared:(()->Void)?
    enum WeaponCommand {case give(Int,Int),ammo(Int,Int),reset,select(Int)}
    var onWeaponCommand:((WeaponCommand)->Void)?
    private(set) var health=100,armour=0
    private(set) var interior:UInt8=0
    var onInterior:((UInt8)->Void)?
    var onSpecialAction:((UInt8)->Void)?

    init(address:String,nickname:String,version:NativeSAMPProtocol.Version,installationID:String,password:String="") {
        self.address=address;self.nickname=nickname;self.version=version;self.installationID=installationID;self.password=password
    }
    deinit{timer?.cancel();if handle != 0{zgtasa_samp_close(handle)}}
    private func setState(_ next:State){guard state != next else{return};state=next;if next == .spawned{lastFailure=nil};onState?(next)}
    func connect(automaticPolling:Bool=true){
        let expected=gameplayGeneration &+ 1
        disconnect();guard gameplayGeneration==expected,handle==0,state == .stopped else{return}
        guard zgtasa_samp_abi_version()==1 else{fail("UNSUPPORTED NATIVE TRANSPORT ABI", retry: false);return}
        guard (try? NativeSAMPProtocol.join(version:version,nickname:nickname,installationID:installationID,challenge:0)) != nil else{fail("INVALID PLAYER NAME OR INSTALLATION ID", retry: false);return}
        let pass=Data(password.utf8)
        handle=address.withCString {p in pass.withUnsafeBytes {b in zgtasa_samp_open(p,UInt32(address.utf8.count),b.bindMemory(to:UInt8.self).baseAddress,UInt32(pass.count),15000)}}
        guard handle != 0 else{fail("INVALID LEGACY SERVER ADDRESS", retry: false);return};setState(.connecting)
        if automaticPolling{let t=DispatchSource.makeTimerSource(queue:.main);t.schedule(deadline:.now(),repeating:.milliseconds(10));t.setEventHandler{[weak self]in self?.poll()};timer=t;t.resume()}
    }
    func disconnect(){
        timer?.cancel();timer=nil;if handle != 0{zgtasa_samp_close(handle);handle=0}
        resetWeaponReports()
        terminalJoinFailure = nil
        let hadLocalIdentity = localID != nil
        joined=false;spawnRequested=false;spawnInfo=nil;localID=nil
        let hadLocalSkills = !localWeaponSkills.isEmpty
        localWeaponSkills.removeAll()
        initialWeaponSkills.removeAll();initialFightingStyles.removeAll();localFightingStyle=4
        initialTeams.removeAll();localTeam=255;lagCompensation=1;vehicleFriendlyFire=false
        players.removeAll();roster.removeAll();vehicles.removeAll();receivedRPCs.removeAll()
        health=100;armour=0;preciseHealth=100;preciseArmour=0;lastQueuedCar=nil;lastQueuedLocalSync=nil;gameplayGeneration &+= 1;gameplaySequence=0;controllable=true;spectating=false;gravity=nil;manualVehicleEngineAndLights=false
        let epoch=gameplayGeneration;setState(.stopped)
        if hadLocalIdentity, gameplayGeneration == epoch { onLocalIdentity?(nil) }
        if hadLocalSkills, gameplayGeneration == epoch { onLocalWeaponSkills?([]) }
        if gameplayGeneration==epoch {onLocalFightingStyle?(4)}
        guard gameplayGeneration==epoch else{return};onRoster?(nil)
        guard gameplayGeneration==epoch else{return};onGameplayCommand?(.init(generation:epoch,sequence:0,command:.reset))
    }
    private func fail(_ reason: String, retry: Bool = true) {
        let epoch = gameplayGeneration &+ 1
        disconnect()
        guard gameplayGeneration == epoch, state == .stopped else { return }
        lastFailure = reason
        terminalJoinFailure = retry ? nil : reason
        setState(.failed)
        guard gameplayGeneration == epoch else { return }
        onStatus?(reason)
    }
    func poll(){
        guard handle != 0 else{return}
        let epoch=gameplayGeneration
        for _ in 0..<128 {
            var required:UInt32=0
            var kind=zgtasa_samp_poll(handle,nil,0,&required)
            if kind==0{return}
            guard kind == -2,required>0,required<=1_048_576 else{fail("LEGACY TRANSPORT CLOSED");return}
            var buffer=[UInt8](repeating:0,count:Int(required))
            kind=buffer.withUnsafeMutableBufferPointer{zgtasa_samp_poll(handle,$0.baseAddress,UInt32($0.count),&required)}
            guard required<=buffer.count else{fail("INVALID TRANSPORT EVENT");return}
            let packet=Data(buffer.prefix(Int(required)))
            if kind == 3 {
                switch String(decoding: packet, as: UTF8.self) {
                case "raknet: invalid password":
                    fail("The server declined this password. Check it and join again.", retry: false)
                case "raknet: handshake failed: reliable packet retry limit" where !password.isEmpty:
                    fail("The server did not confirm the join request. Check the connection and room password, then try again.", retry: false)
                case "raknet: connection banned":
                    fail("This server has banned this connection.", retry: false)
                case let reason:
                    fail(reason)
                }
                return
            }
            guard kind==1 || kind==2 else{fail("INVALID TRANSPORT EVENT");return}
            do{try receive(packet)}catch{onStatus?("INVALID LEGACY PACKET: \(error)")}
            guard handle != 0,gameplayGeneration==epoch else{return}
        }
    }
    @discardableResult func send(_ data:Data,reliability:UInt32=8,channel:UInt32=0)->Bool {
        guard handle != 0,!data.isEmpty,data.count<=8191 else{return false}
        let result=data.withUnsafeBytes{zgtasa_samp_send(handle,$0.bindMemory(to:UInt8.self).baseAddress,UInt32($0.count),reliability,channel)}
        if result != 0{onStatus?("LEGACY SEND QUEUE: \(result)")};return result==0
    }
    @discardableResult func sendRPC(_ id:UInt8,_ payload:NativeSAMPProtocol.Writer=NativeSAMPProtocol.Writer())->Bool{send(NativeSAMPProtocol.rpc(id,payload))}
    private func publishGameplay(_ command:NativeSAMPGameplayCommands.Command){gameplaySequence &+= 1;onGameplayCommand?(.init(generation:gameplayGeneration,sequence:gameplaySequence,command:command))}
    @discardableResult private func acceptServerSpawn(_ info:NativeSAMPProtocol.Spawn)->Bool {
        let epoch=gameplayGeneration;guard sendRPC(52)else{return false}
        if spectating{spectating=false;publishGameplay(.spectating(false))}
        guard gameplayGeneration==epoch else{return false}
        if !controllable{controllable=true;publishGameplay(.controllable(true))}
        guard gameplayGeneration==epoch else{return false}
        vehicleRemovalRevision &+= 1
        preciseHealth=100;preciseArmour=0;health=100;armour=0;lastQueuedCar=nil;lastQueuedLocalSync=nil;localTeam=info.team
        resetWeaponReports()
        spawnRequested=false;setState(.spawned);guard gameplayGeneration==epoch else{return false};onSpawn?(info)
        for (weapon,amount)in info.weapons{guard gameplayGeneration==epoch else{return false};onWeaponCommand?(.give(weapon,amount))}
        return true
    }
    /// One trailer per driver packet. Streamed vehicle lifetimes own the links.
    @discardableResult private func setTrailer(_ trailer: UInt16?, for cab: UInt16) -> Bool {
        guard vehicles[cab] != nil, vehicles[cab]?.trailerID != trailer else { return false }
        if let trailer {
            guard trailer != cab, vehicles[trailer] != nil else { return false }
            let previous = vehicles.values.filter { $0.trailerID == trailer || $0.trailerID == cab }.map(\.id)
            for id in previous { vehicles[id]?.trailerID = nil }
            vehicles[trailer]?.trailerID = nil
        }
        vehicles[cab]?.trailerID = trailer
        return true
    }

    /// Publish a locally acquired/released hitch using ordinary driver sync.
    /// Scripted attach and detach commands also update this same vehicle state.
    func changeDriverTrailer(cab: UInt16, trailer: UInt16?) -> Bool {
        guard var car = lastQueuedCar, car.id == cab, vehicles[cab] != nil else { return false }
        if let trailer {
            guard trailer != cab, vehicles[trailer] != nil,
                  !vehicles.values.contains(where: { $0.id != cab && $0.trailerID == trailer }) else { return false }
        }
        car.trailer = trailer ?? 0
        guard sendCar(car) else { return false }
        if setTrailer(trailer, for: cab) { publishedVehicles() }
        return true
    }

    func sendTrailer(_ frame: NativeSAMPProtocol.Trailer, cab: UInt16) -> Bool {
        guard state == .spawned, !spectating, lastQueuedCar?.id == cab, lastQueuedCar?.trailer == frame.id,
              vehicles[cab]?.trailerID == frame.id, let data = try? NativeSAMPProtocol.trailer(frame) else { return false }
        guard send(data, reliability: 7) else { return false }
        // The server broadcasts to other players. Retain our own last published pose for dismount and restream.
        vehicles[frame.id]?.moveTrailer(frame)
        return true
    }

    @discardableResult func requestClass(_ index: Int) -> Bool {
        guard joined, state == .selecting, !spawnRequested, Int32(exactly: index) != nil else { return false }
        let count=max(1,classCount),selected=(index%count+count)%count
        var w=NativeSAMPProtocol.Writer();w.integer(UInt32(selected),size:4)
        guard sendRPC(128,w) else { return false }
        classIndex = selected
        return true
    }
    @discardableResult func requestSpawn() -> Bool {
        guard state == .selecting, spawnInfo != nil, !spawnRequested, sendRPC(129) else { return false }
        spawnRequested = true
        setState(.spawning)
        return true
    }
    private func resetWeaponReports() {
        reportedWeaponSlots.removeAll()
        nextWeaponReport = -.infinity
    }

    func syncWeaponSlots(now: Double, snapshot: () -> [Int: (id: Int, ammo: Int)]?) {
        guard state == .spawned, !spectating, now.isFinite, now >= nextWeaponReport else { return }
        nextWeaponReport = now + Double(weaponMilliseconds) / 1000
        guard let snapshot = snapshot(), snapshot.values.allSatisfy({ $0.ammo >= 0 }) else { return }
        // Grants use 32 bits. A slot report can carry only the low 16 bits of the total.
        let current = snapshot.mapValues { NativeSAMPProtocol.WeaponSlot(id: $0.id, ammo: Int(UInt16(truncatingIfNeeded: $0.ammo))) }
        // Absent slots may hold unsupported server weapons. Forget their old
        // baseline locally; only explicit zero-ammo/empty records go on wire.
        reportedWeaponSlots = reportedWeaponSlots.filter { current[$0.key] != nil }
        let changed = current.filter { reportedWeaponSlots[$0.key] != $0.value }
        // The client currently has no tracked player/actor aim targets.
        guard !changed.isEmpty,
              let packet = try? NativeSAMPProtocol.weaponUpdate(changed, targetPlayer: nil, targetActor: nil) else { return }
        let generation = gameplayGeneration
        guard send(packet, reliability: 9, channel: 1), generation == gameplayGeneration, state == .spawned else { return }
        reportedWeaponSlots = current
    }

    @discardableResult func sendFoot(_ frame:NativeSAMPProtocol.Foot)->Bool {
        var frame=frame
        if !controllable{frame.keys=0;frame.lr=0;frame.ud=0;frame.specialKeys=0}
        guard state == .spawned,!spectating,let data=try?NativeSAMPProtocol.onFoot(frame)else{return false}
        health=Int(frame.health);armour=Int(frame.armour)
        let generation=gameplayGeneration,sent=send(data,reliability:7,channel:1)
        if sent,generation==gameplayGeneration,state == .spawned {
            lastQueuedCar=nil;lastQueuedLocalSync = .init(root:frame.position,occupancy:.onFoot,
                                                          lastEquippedAnimation:frame.lastEquippedAnimation)
        }
        return sent
    }
    /// Eligibility follows the legacy server's seat/proximity rules. The
    /// server still validates its complete streamed-player view and callbacks.
    static func unoccupiedSeat(local:LocalSync,localID:UInt16,vehicle:Vehicle,
                               players:[UInt16:Player].Values)->UInt8? {
        guard !vehicle.isTrain,!players.contains(where:{$0.vehicle==vehicle.id})else{return nil}
        switch local.occupancy {
        case .seated(let id,let seat):
            return id==vehicle.id && (1...63).contains(seat) ? UInt8(seat):nil
        case .driving(let id) where id==vehicle.id:return nil
        case .awaitingPosition:return nil
        default:break
        }
        func distance(_ p:SIMD3<Float>)->Float{let d=p-vehicle.position;return d.x*d.x+d.y*d.y+d.z*d.z}
        let own=distance(local.root)
        guard own.isFinite,!players.contains(where:{$0.id != localID && distance($0.position)<own})else{return nil}
        return 0
    }
    func eligibleUnoccupiedSeat(for id:UInt16)->UInt8? {
        guard state == .spawned || state == .wasted,!spectating,let localID,
              let local=lastQueuedLocalSync,let vehicle=vehicles[id],!vehicle.isTrain,
              !vehicles.values.contains(where:{$0.trailerID==id}) else{return nil}
        let effective=state == .wasted ? LocalSync(root:local.root,occupancy:.onFoot):local
        return Self.unoccupiedSeat(local:effective,localID:localID,vehicle:vehicle,players:players.values)
    }
    func canSimulateUnoccupiedVehicle(_ id:UInt16)->Bool {
        guard let vehicle=vehicles[id],!vehicle.isTrain else{return false}
        if let cab=vehicles.values.first(where:{$0.trailerID==id}) {
            // The cab driver keeps the real coupled solver, even when a
            // passenger is closer. Packet210 owns this motion: sending209
            // would detach the trailer on a conforming legacy server.
            return state == .spawned && !spectating && lastQueuedCar?.id==cab.id &&
                lastQueuedLocalSync?.occupancy == .driving(vehicle:cab.id)
        }
        return eligibleUnoccupiedSeat(for:id) != nil
    }
    @discardableResult func sendUnoccupied(_ frame:NativeSAMPProtocol.Unoccupied)->Bool {
        guard eligibleUnoccupiedSeat(for:frame.id)==frame.seat,
              let data=try?NativeSAMPProtocol.unoccupied(frame)else{return false}
        let generation=gameplayGeneration
        guard send(data,reliability:7,channel:1)else{return false}
        if generation==gameplayGeneration,var vehicle=vehicles[frame.id] {
            let a=frame.angles;vehicle.position=frame.position;vehicle.heading=a.heading
            vehicle.pitch=a.pitch;vehicle.roll=a.roll;vehicle.health=frame.health
            vehicle.unoccupiedMotion=frame;vehicles[frame.id]=vehicle
            publishedVehicles()
        }
        // Queuing is not a server ACK and must not invent a local occupant.
        return true
    }
    @discardableResult func reportVehicleDamage(_ id:UInt16,appearance:String)->Bool {
        guard state == .spawned,controllable,!spectating,lastQueuedCar?.id==id,
              let vehicle=vehicles[id],
              let damage=NativeSAMPProtocol.VehicleDamage(nativeAppearance:appearance,previous:vehicle.damage) else {return false}
        guard damage != vehicle.damage else {return true}
        var writer=NativeSAMPProtocol.Writer()
        writer.integer(UInt32(id),size:2);writer.integer(damage.panels,size:4);writer.integer(damage.doors,size:4)
        writer.integer(UInt32(damage.lights),size:1);writer.integer(UInt32(damage.tyres),size:1)
        let generation=gameplayGeneration
        guard sendRPC(106,writer) else {return false}
        if gameplayGeneration==generation {vehicles[id]?.damage=damage}
        return true
    }

    @discardableResult func sendCar(_ frame:NativeSAMPProtocol.Car)->Bool{
        var frame=frame;if !controllable{frame.keys=0;frame.lr=0;frame.ud=0;frame.specialKeys=0}
        guard state == .spawned,!spectating,let data=try?NativeSAMPProtocol.car(frame)else{return false}
        let generation=gameplayGeneration
        guard send(data,reliability:7)else{return false}
        if gameplayGeneration==generation,state == .spawned{
            lastQueuedCar=frame;lastQueuedLocalSync = .init(root:frame.position,occupancy:.driving(vehicle:frame.id))
        }
        if gameplayGeneration==generation,state == .spawned,var vehicle=vehicles[frame.id]{
            let q=frame.quaternion,n=sqrt(q.x*q.x+q.y*q.y+q.z*q.z+q.w*q.w)
            if n.isFinite,n>0.000001{
                let angles=NativeSAMPProtocol.nativeAngles(q/n)
                vehicle.position=frame.position;vehicle.heading=angles.heading;vehicle.pitch=angles.pitch;vehicle.roll=angles.roll;vehicle.health=frame.health
                vehicle.hasDriverPose = true
                vehicle.unoccupiedMotion=nil
                vehicle.parameters.siren = frame.siren != 0
                vehicle.flightKit = NativeSAMPProtocol.flightKit(model: vehicle.model, gearRaised: frame.gear != 0,
                                                               thrust: frame.hydraThrust ?? 0, previous: vehicle.flightKit)
                // This is the last successfully queued local driver pose, not
                // a new server ACK. Keep it for the next real spawn snapshot;
                // publishing it every tick would reset the local controller.
                vehicles[frame.id]=vehicle
            }
        }
        return true
    }
    @discardableResult func sendSpectatorPosition(_ point:SIMD3<Float>,keys:UInt16=0,axes:SIMD2<Int16> = .zero)->Bool{guard joined,spectating,let data=try?NativeSAMPGameplayCommands.spectator(position:point,keys:controllable ? keys:0,axes:controllable ? axes:.zero)else{return false};return send(data,reliability:7,channel:1)}
    @discardableResult
    func sendPassenger(vehicleID: UInt16, seat: Int, position: SIMD3<Float>,
                       health: UInt8, armour: UInt8, weapon: Int = 0, driveBy: Bool = false,
                       cuffed: Bool = false, keys: UInt16 = 0, lr: Int16 = 0, ud: Int16 = 0,
                       specialKeys: UInt8 = 0) -> Bool {
        guard state == .spawned, !spectating, vehicles[vehicleID] != nil,
              let data = try? NativeSAMPProtocol.passenger(vehicleID: vehicleID, seat: seat,
                                                          position: position, health: health, armour: armour,
                                                          weapon: weapon, driveBy: driveBy, cuffed: cuffed, keys: keys,
                                                          lr: lr, ud: ud, specialKeys: specialKeys)
        else { return false }
        let generation=gameplayGeneration,sent = send(data, reliability: 7, channel: 1)
        if sent,generation==gameplayGeneration,state == .spawned {
            lastQueuedCar = nil;lastQueuedLocalSync = .init(root:position,occupancy:.seated(vehicle:vehicleID,seat:seat))
        }
        return sent
    }
    @discardableResult func reportDeath(reason:UInt8=255,killer:UInt16=65535)->Bool{
        guard state == .spawned else{return false};var w=NativeSAMPProtocol.Writer();w.integer(UInt32(reason),size:1);w.integer(UInt32(killer),size:2)
        guard sendRPC(53,w)else{return false};health=0;setState(.wasted);return true
    }
    func requestRespawn(){guard state == .wasted else{return};spawnInfo=nil;spawnRequested=false;setState(.selecting);requestClass(0)}
    func sendChat(_ text:String){
        guard joined,let bytes=text.data(using:.windowsCP1252),!bytes.isEmpty else{return}
        var w=NativeSAMPProtocol.Writer()
        if text.hasPrefix("/"){guard bytes.count<=1024 else{return};w.integer(UInt32(bytes.count),size:4);w.bytes(bytes);_=sendRPC(50,w)}
        else{guard bytes.count<=144 else{return};w.text8(bytes);_=sendRPC(101,w)}
    }
    @discardableResult func enterVehicle(_ id:UInt16,passenger:Bool=false)->Bool{guard state == .spawned,controllable,!spectating,let vehicle=vehicles[id],vehicle.parameters.locked != true else{return false};var w=NativeSAMPProtocol.Writer();w.integer(UInt32(id),size:2);w.integer(passenger ? 1:0,size:1);return sendRPC(26,w)}
    @discardableResult func notifyVehicleExit(_ id: UInt16) -> Bool {
        guard state == .spawned, controllable, !spectating else { return false }
        var writer = NativeSAMPProtocol.Writer()
        writer.integer(UInt32(id), size: 2)
        return sendRPC(154, writer)
    }

    @discardableResult func exitVehicle(_ id: UInt16, notify: Bool = true) -> Bool {
        let generation = gameplayGeneration
        guard state == .spawned, !spectating, !notify || notifyVehicleExit(id),
              generation == gameplayGeneration, state == .spawned else { return false }
        let wasDriving = lastQueuedCar?.id == id
        lastQueuedCar = nil
        lastQueuedLocalSync=nil
        // Driver sync updates our private vehicle cache without publishing on
        // every tick. Transfer that last queued state back to the world when
        // releasing the seat, so the next boarding sees current signals,
        // attitude and condition rather than the original entry snapshot.
        if wasDriving { publishedVehicles() }
        return true
    }
    private func publishAfterLeavingCab(_ cab: UInt16?) {
        if let cab, vehicles[cab]?.trailerID != nil {
            // Leaving a cab changes the hitch and its driver's presentation together.
            publishedVehicles()
        } else {
            publishedPlayers()
        }
    }
    private func publishedPlayers() {
        onPlayers?(players.keys.sorted().compactMap { players[$0] })
    }
    private func publishedVehicles() {
        let generation = gameplayGeneration
        onVehicles?(vehicles.keys.sorted().compactMap { vehicles[$0] })
        guard gameplayGeneration == generation else { return }
        // Passenger and driver poses depend on the updated vehicle snapshot.
        publishedPlayers()
    }
    private func receive(_ data:Data)throws{
        guard let tag=data.first else{return}
        switch tag{
        case 12:
            guard data.count>=2,Int(data[1])+2<=data.count else{throw NativeSAMPProtocol.Error.truncated}
            _=send(NativeSAMPProtocol.auth(data.subdata(in:2..<(2+Int(data[1])))))
        case 34:
            guard !joined,data.count>=13 else{return};var r=try NativeSAMPProtocol.Reader(data.subdata(in:9..<13));let challenge=try r.integer(4)
            if send(try NativeSAMPProtocol.join(version:version,nickname:nickname,installationID:installationID,challenge:challenge)){joined=true;setState(.accepted)}
        case 203:
            let aim = try NativeSAMPCombatSync.serverAim(data)
            guard aim.player != localID, var player = players[aim.player], !player.serverReportedDeath,
                  player.occupancy == .onFoot || player.passenger != nil else { return }
            // AimZ is the ped's look pitch. The separate camera front supplies
            // horizontal direction, even when the camera and arm elevations differ.
            let pitch = min(Float.pi / 2, max(-Float.pi / 2, aim.value.aimZ))
            guard player.aimWeapon != player.weapon || player.cameraFront != aim.value.front || player.lookPitch != pitch ||
                  player.cameraMode != aim.value.cameraMode || player.cameraWeaponState != aim.value.weaponState else { return }
            player.aimWeapon = player.weapon
            player.cameraFront = aim.value.front
            player.lookPitch = pitch
            player.cameraMode=aim.value.cameraMode;player.cameraWeaponState=aim.value.weaponState
            players[aim.player] = player
            if player.aimPitch != nil || player.passengerDriveBy { publishedPlayers() }
        case 206:
            let bullet = try NativeSAMPCombatSync.serverBullet(data)
            guard bullet.player != localID, var player = players[bullet.player], !player.serverReportedDeath else { return }
            let usesFootMarker = player.occupancy == .onFoot && player.weapon == Int(bullet.value.weapon)
            let passengerShot = player.passenger != nil && player.passengerDriveBy && !player.passengerCuffed && player.weapon == Int(bullet.value.weapon)
            let generation = gameplayGeneration
            if usesFootMarker || passengerShot {
                player.shotCount += 1
                players[player.id] = player
            }
            onRemoteBullet?(bullet, usesFootMarker)
            if usesFootMarker || passengerShot, generation == gameplayGeneration { publishedPlayers() }
        case 207:try remoteFoot(data)
        case 200:try remoteCar(data)
        case 209:
            let (sender,frame)=try NativeSAMPProtocol.remoteUnoccupied(data)
            guard sender != localID,(roster[sender] != nil || players[sender] != nil),
                  var vehicle=vehicles[frame.id],!vehicle.isTrain,
                  lastQueuedCar?.id != frame.id,
                  !players.values.contains(where:{$0.vehicle==frame.id}) else{return}
            // A delayed209 must not replace a subsequently acquired driver.
            // Its sender is a syncer, not an occupant. A known syncer may be
            // dead or outside the ped stream; retain that independent lifetime.
            let angles=frame.angles
            vehicle.position=frame.position;vehicle.heading=angles.heading
            vehicle.pitch=angles.pitch;vehicle.roll=angles.roll;vehicle.health=frame.health
            vehicle.unoccupiedMotion=frame
            vehicles[frame.id]=vehicle
            publishedVehicles()
        case 210:
            let (sender, frame) = try NativeSAMPProtocol.remoteTrailer(data)
            guard let player = players[sender], !player.serverReportedDeath, let cab = player.vehicle,
                  vehicles[cab]?.trailerID == frame.id, var vehicle = vehicles[frame.id] else { return }
            vehicle.moveTrailer(frame)
            vehicles[frame.id] = vehicle
            publishedVehicles()
        case 211:try remotePassenger(data)
        case 20,40:
            let rpc=try NativeSAMPProtocol.rpc(data);receivedRPCs.insert(rpc.id);try handleRPC(rpc)
        case 32,33:fail("SERVER CLOSED THE LEGACY SESSION (\(tag))")
        default:break
        }
    }
    private func handleRPC(_ rpc:NativeSAMPProtocol.RPC)throws{
        if let command=try NativeSAMPGameplayCommands.decode(rpc){
            let epoch=gameplayGeneration,wasSpectating=spectating
            switch command{case .controllable(let enabled):controllable=enabled
            case .spectating(let enabled):spectating=enabled;if enabled{lastQueuedLocalSync=nil}
            case .gravity(let value):gravity=value
            case .vehicleVelocity(let angular,let value):
                if !angular,var queued=lastQueuedCar {queued.velocity=value;lastQueuedCar=queued}
            case .vehiclePosition(let id,let point):
                guard var vehicle=vehicles[id]else{return}
                vehicle.position=point;vehicle.hasDriverPose=false;vehicle.unoccupiedMotion=nil;vehicles[id]=vehicle
                if var queued=lastQueuedCar,queued.id==id {queued.position=point;queued.velocity = .zero;lastQueuedCar=queued}
                for var player in players.values.filter({$0.vehicle==id}) {
                    player.position=point;player.velocity = .zero;players[player.id]=player
                }
                publishedVehicles();guard gameplayGeneration==epoch else{return};publishedPlayers()
            case .vehicleHeading(let id,let heading):
                guard var vehicle=vehicles[id],!vehicle.isTrain else{return}
                vehicle.heading=heading;vehicle.pitch=0;vehicle.roll=0;vehicle.unoccupiedMotion=nil;vehicles[id]=vehicle
                if var queued=lastQueuedCar,queued.id==id {
                    queued.quaternion=SIMD4(cos(heading/2),0,0,sin(heading/2));lastQueuedCar=queued
                }
                for var player in players.values.filter({$0.vehicle==id}) {
                    player.heading=heading;player.pitch=0;player.roll=0;players[player.id]=player
                }
                publishedVehicles();guard gameplayGeneration==epoch else{return};publishedPlayers()
            default:break}
            guard gameplayGeneration==epoch else{return}
            publishGameplay(command)
            guard gameplayGeneration==epoch else{return}
            if command == .spectating(false),wasSpectating {
                // Official server setSpectating(false) authorizes the normal
                // PlayerSpawn52 transaction (toSpawn_/leavingSpec_), with no
                // fabricated inventory ACK or client-check response.
                if let info=spawnInfo{_=acceptServerSpawn(info)}
                else{setState(.selecting);onStatus?("SERVER HAS NOT PROVIDED SPAWN DATA AFTER SPECTATING")}
            }
            return
        }
        var r=try NativeSAMPProtocol.Reader(rpc.data,bits:rpc.bits)
        switch rpc.id{
        case 130:fail("SERVER REJECTED THE CLIENT (\(try r.integer(1)))", retry: false)
        case 139:
            let intro=try NativeSAMPProtocol.introduction(&r)
            guard NativeSAMPGameplayCommands.validGravity(intro.gravity)else{throw NativeSAMPProtocol.Error.invalid}
            let epoch=gameplayGeneration
            localFightingStyle=initialFightingStyles[intro.id] ?? 4
            initialFightingStyles.removeAll()
            localWeaponSkills = initialWeaponSkills[intro.id] ?? NativeSAMPProtocol.defaultWeaponSkills
            initialWeaponSkills.removeAll()
            localID=intro.id;classCount=intro.classes;classIndex=0
            localTeam=initialTeams[intro.id] ?? 255;initialTeams.removeAll()
            lagCompensation=intro.lagCompensation;vehicleFriendlyFire=intro.vehicleFriendlyFire
            footMilliseconds=intro.footMilliseconds;carMilliseconds=intro.carMilliseconds;weaponMilliseconds=intro.weaponMilliseconds
            manualVehicleEngineAndLights = intro.manualVehicleEngineAndLights
            players.removeAll();vehicles.removeAll();spawnInfo=nil;spawnRequested=false
            // Initial gravity precedes outward class/state notifications.
            // Any outward callback may retire the connection reentrantly.
            gravity=intro.gravity;publishGameplay(.gravity(intro.gravity))
            guard gameplayGeneration==epoch else{return}
            publishGameplay(.playerPedAnimations(intro.usePlayerPedAnimations))
            guard gameplayGeneration==epoch else{return};onLocalIdentity?(intro.id)
            guard gameplayGeneration==epoch else{return};onLocalWeaponSkills?(localWeaponSkills)
            guard gameplayGeneration==epoch else{return};onLocalFightingStyle?(localFightingStyle)
            guard gameplayGeneration==epoch else{return};publishedVehicles()
            guard gameplayGeneration==epoch else{return};setState(.selecting)
            guard gameplayGeneration==epoch else{return};roster[intro.id]=nickname;onRoster?(roster)
            guard gameplayGeneration==epoch else{return};onEnvironment?(intro.hour,0,intro.weather,false)
            guard gameplayGeneration==epoch else{return};requestClass(0)
        case 128:
            guard try r.integer(1) != 0 else{onStatus?("CLASS UNAVAILABLE");if let info=spawnInfo{onClass?(info)};return}
            let info=try NativeSAMPProtocol.spawn(&r,version:version);spawnInfo=info;spawnRequested=false;setState(.selecting);onClass?(info)
        case 68:let info=try NativeSAMPProtocol.spawn(&r,version:version);spawnInfo=info;onSpawnInfo?(info)
        case 129:
            let result=try r.integer(1)
            if result == 0 {
                guard spawnRequested, state == .spawning, spawnInfo != nil else { return }
                let epoch = gameplayGeneration
                spawnRequested = false
                setState(.selecting)
                guard gameplayGeneration == epoch else { return }
                onStatus?("SPAWN DECLINED")
                if gameplayGeneration == epoch, state == .selecting, let info = spawnInfo { onClass?(info) }
                return
            }
            guard result==1 && spawnRequested || result==2,let info=spawnInfo else{return}
            _=acceptServerSpawn(info)
        case 12, 13:
            let position = try r.vector()
            vehicleRemovalRevision &+= 1
            let generation = gameplayGeneration
            let wasDriving = lastQueuedCar != nil
            lastQueuedCar = nil
            lastQueuedLocalSync=nil
            onPosition?(position, nil, rpc.id == 13)
            if wasDriving && generation == gameplayGeneration && state == .spawned { publishedVehicles() }
        case 19:onHeading?(-(try r.float()) * .pi/180)
        case 29:onEnvironment?(Int(try r.integer(1)),Int(try r.integer(1)),nil,nil)
        case 94:
            // open.mp SetPlayerWorldTime carries one hour byte. It changes
            // the world clock without resetting weather or clock-running state.
            guard rpc.bits == 8 else { throw NativeSAMPProtocol.Error.invalid }
            let hour=Int(try r.integer(1))
            guard hour < 24 else { throw NativeSAMPProtocol.Error.invalid }
            onEnvironment?(hour,0,nil,nil)
        case 30:onEnvironment?(nil,nil,nil,try r.integer(1) != 0)
        case 152:
            guard rpc.bits == 8 else { throw NativeSAMPProtocol.Error.invalid }
            onEnvironment?(nil,nil,Int(try r.integer(1)),nil)
        case 156:
            interior=UInt8(try r.integer(1));onInterior?(interior)
            var reply=NativeSAMPProtocol.Writer();reply.integer(UInt32(interior),size:1);_=sendRPC(118,reply)
        case 88:onSpecialAction?(UInt8(try r.integer(1)))
        case 14:
            let value=try r.float();guard (0...1_000_000).contains(value)else{throw NativeSAMPProtocol.Error.invalid}
            preciseHealth=value;health=Int(value)
            let epoch=gameplayGeneration;onPreciseVitals?(preciseHealth,nil)
            if gameplayGeneration==epoch{onVitals?(health,nil)}
        case 66:
            let value=try r.float();guard (0...1_000_000).contains(value)else{throw NativeSAMPProtocol.Error.invalid}
            preciseArmour=value;armour=Int(value)
            let epoch=gameplayGeneration;onPreciseVitals?(nil,preciseArmour)
            if gameplayGeneration==epoch{onVitals?(nil,armour)}
        case 69:
            let id=UInt16(try r.integer(2)),team=UInt8(try r.integer(1))
            guard id != .max else{throw NativeSAMPProtocol.Error.invalid}
            if id==localID {localTeam=team;publishedPlayers()}
            else if var player=players[id] {player.team=team;players[id]=player;publishedPlayers()}
            else if localID==nil,state == .accepted {
                guard initialTeams[id] != nil || initialTeams.count<1000 else{return}
                initialTeams[id]=team
            }
        case 89:
            let update=try NativeSAMPProtocol.FightingStyleUpdate(reading:&r)
            if update.player==localID {
                guard localFightingStyle != update.style else{return}
                localFightingStyle=update.style;onLocalFightingStyle?(update.style)
            }else if var player=players[update.player] {
                guard player.fightingStyle != update.style else{return}
                player.fightingStyle=update.style;players[update.player]=player;publishedPlayers()
            }else if localID==nil,state == .accepted {
                guard initialFightingStyles[update.player] != nil || initialFightingStyles.count<1000 else{return}
                initialFightingStyles[update.player]=update.style
            }
        case 34:
            let update = try NativeSAMPProtocol.WeaponSkillUpdate(reading: &r)
            if update.player == localID {
                guard localWeaponSkills[update.index] != update.level else { return }
                localWeaponSkills[update.index] = update.level
                onLocalWeaponSkills?(localWeaponSkills)
            } else if var player = players[update.player] {
                guard player.weaponSkills[update.index] != update.level else { return }
                player.weaponSkills[update.index] = update.level
                players[update.player] = player
                publishedPlayers()
            } else if localID == nil, state == .accepted {
                // Bound temporarily retained IDs to the legacy server player limit.
                guard initialWeaponSkills[update.player] != nil || initialWeaponSkills.count < 1000 else { return }
                initialWeaponSkills[update.player, default: NativeSAMPProtocol.defaultWeaponSkills][update.index] = update.level
            }
        case 22:let id=Int(try r.integer(4)),amount=Int(try r.integer(4));guard id<=46 else{throw NativeSAMPProtocol.Error.invalid};onWeaponCommand?(.give(id,amount))
        case 21:onWeaponCommand?(.reset)
        case 67:let id=Int(try r.integer(4));guard id<=46 else{throw NativeSAMPProtocol.Error.invalid};onWeaponCommand?(.select(id))
        case 145:let id=Int(try r.integer(1)),amount=Int(try r.integer(2));guard id<=46 else{throw NativeSAMPProtocol.Error.invalid};onWeaponCommand?(.ammo(id,amount))
        case 70:
            let id=UInt16(try r.integer(2)),seat=UInt8(try r.integer(1))
            lastQueuedLocalSync=nil;onEnter?(id,seat)
        case 71, 87:
            let clearsTasks = rpc.id == 87
            if clearsTasks {
                let target = UInt16(try r.integer(2))
                guard target == localID, state == .spawned else { return }
            }
            vehicleRemovalRevision &+= 1
            let revision = vehicleRemovalRevision
            let generation = gameplayGeneration
            let release = { [weak self] in
                guard let self, self.gameplayGeneration == generation, self.vehicleRemovalRevision == revision else { return }
                self.vehicleRemovalRevision &+= 1
                let wasDriving = self.lastQueuedCar != nil
                self.lastQueuedCar = nil
                self.lastQueuedLocalSync=nil
                self.onExit?(clearsTasks)
                guard self.gameplayGeneration == generation, self.state == .spawned else { return }
                if clearsTasks { self.onLocalTasksCleared?() }
                if wasDriving && self.gameplayGeneration == generation && self.state == .spawned { self.publishedVehicles() }
            }
            if clearsTasks || state != .spawned || onRequestedVehicleExit?(release) != true { release() }
        case 137:
            let id=UInt16(try r.integer(2));_=try r.integer(4);_=try r.integer(1);let name=try r.text8()
            roster[id]=name;onRoster?(roster)
            if var player=players[id]{player.name=name;players[id]=player;publishedPlayers()}
        case 138:
            let id = UInt16(try r.integer(2))
            roster.removeValue(forKey: id)
            let formerCab = players.removeValue(forKey: id)?.vehicle
            onRoster?(roster)
            publishAfterLeavingCab(formerCab)
        case 32:
            let id=UInt16(try r.integer(2)),team=UInt8(try r.integer(1));let skin=Int(try r.integer(4));let custom=version == .dl ? Int(Int32(bitPattern:try r.integer(4))):nil
            let point=try r.vector(),angle=try r.float();_=try r.integer(4)
            var player = Player(id: id, name: roster[id] ?? "Player \(id)")
            player.team=team
            let combat=try NativeSAMPProtocol.StreamCombat(reading:&r)
            player.weaponSkills=combat.skills;player.fightingStyle=combat.style
            player.skin = skin
            player.customSkin = custom.flatMap { (20001...30000).contains($0) ? $0 : nil }
            player.position = point
            player.heading = -angle * .pi / 180
            player.receivedAt = ProcessInfo.processInfo.systemUptime
            let formerCab = players.updateValue(player, forKey: id)?.vehicle
            publishAfterLeavingCab(formerCab)
        case 163:
            let id = UInt16(try r.integer(2))
            let formerCab = players.removeValue(forKey: id)?.vehicle
            publishAfterLeavingCab(formerCab)
        case 166:
            let id = UInt16(try r.integer(2))
            guard var player = players[id], !player.serverReportedDeath else { return }
            // Death carries only the player ID. Keep the last world position
            // until the server restreams this actor at the next spawn.
            if case .seated(let vehicleID, _) = player.occupancy, let vehicle = vehicles[vehicleID] {
                player.position = vehicle.position
                player.heading = vehicle.heading
            }
            if player.occupancy != .awaitingPosition { player.occupancy = .onFoot }
            player.serverReportedDeath = true
            player.health = 0
            player.velocity = .zero
            player.action = 0
            player.weapon = 0
            player.pitch = 0
            player.roll = 0
            player.receivedAt = ProcessInfo.processInfo.systemUptime
            let formerCab = players.updateValue(player, forKey: id)?.vehicle
            publishAfterLeavingCab(formerCab)
        case 153:
            let id=try r.integer(version == .dl ? 2:4),skin=Int(try r.integer(4));let raw=version == .dl ? Int(Int32(bitPattern:try r.integer(4))):nil
            let custom=raw.flatMap{(20001...30000).contains($0) ? $0:nil}
            if id==localID.map(UInt32.init){onSkin?(custom ?? skin)}else if id<=UInt16.max,var player=players[UInt16(id)]{player.skin=skin;player.customSkin=custom;players[UInt16(id)]=player;publishedPlayers()}
        case 93:
            _=try r.integer(4);let count=Int(try r.integer(4));guard count<=4096 else{throw NativeSAMPProtocol.Error.invalid};onChat?(NativeSAMPProtocol.Reader.text(try r.bytes(count*8)))
        case 101:let id=UInt16(try r.integer(2)),line=try r.text8();onChat?("\(players[id]?.name ?? "Player \(id)"): \(line)")
        case 164:
            let id=UInt16(try r.integer(2)),model=Int(try r.integer(4)),point=try r.vector(),angle=try r.float(),c1=Int(try r.integer(1)),c2=Int(try r.integer(1)),hp=try r.float()
            guard (400...611).contains(model)else{onStatus?("CUSTOM VEHICLE MODEL NEEDS AN IMPORTER");return}
            var vehicle = Vehicle(id:id,model:model,position:point,heading:-angle * .pi/180,health:hp,colors:[c1,c2])
            if r.remaining > 0 {
                _ = try r.integer(1) // Interior
                let doors = try r.integer(4), panels = try r.integer(4)
                let lights = UInt8(try r.integer(1)), tyres = UInt8(try r.integer(1))
                vehicle.damage = .init(panels:panels,doors:doors,lights:lights,tyres:tyres)
                let siren = try r.integer(1)
                guard siren <= 1 else { throw NativeSAMPProtocol.Error.invalid }
                vehicle.sirenInstalled = siren == 1
            }
            vehicleSirenEpoch &+= 1
            vehicle.sirenRevision = vehicleSirenEpoch
            vehicles[id]=vehicle;publishedVehicles()
        case 148:
            let trailer = UInt16(try r.integer(2)), cab = UInt16(try r.integer(2))
            if setTrailer(trailer, for: cab) { publishedVehicles() }
        case 149:
            let cab = UInt16(try r.integer(2))
            let changed = setTrailer(nil, for: cab)
            // open.mp holds the cab in detaching state until the driver reports zero.
            // A new nearby hitch can otherwise arrive before the next movement tick.
            if var pose = lastQueuedCar, pose.id == cab, pose.trailer != 0 {
                pose.trailer = 0
                _ = sendCar(pose)
            }
            if changed { publishedVehicles() }
        case 165:
            let id = UInt16(try r.integer(2))
            for cab in vehicles.values.filter({ $0.trailerID == id }).map(\.id) { vehicles[cab]?.trailerID = nil }
            if lastQueuedCar?.id == id { lastQueuedCar = nil }
            if lastQueuedLocalSync?.occupancy.vehicleID==id {lastQueuedLocalSync=nil}
            vehicles.removeValue(forKey: id)
            for (playerID, player) in players {
                if player.footSupport?.vehicleID == id { players[playerID]?.footSupport = nil }
                switch player.occupancy {
                case .driving(id), .seated(id, _):
                    players[playerID]?.occupancy = .awaitingPosition
                default:
                    break
                }
            }
            publishedVehicles()
        case 24:
            let id = UInt16(try r.integer(2))
            let parameters = try NativeSAMPProtocol.VehicleParameters.read(from: &r)
            guard var vehicle = vehicles[id] else { return }
            vehicle.parameters = vehicle.parameters.applying(parameters)
            // A command is an edge, not a permanent ban on driver input.
            // Repeated explicit OFF commands must also reset a local toggle.
            if parameters.siren != nil {
                vehicleSirenEpoch &+= 1
                vehicle.sirenRevision = vehicleSirenEpoch
            }
            vehicles[id] = vehicle
            publishedVehicles()
        case 106:
            let id = UInt16(try r.integer(2))
            let damage = try NativeSAMPProtocol.VehicleDamage.read(from: &r)
            guard vehicles[id] != nil else { return }
            vehicles[id]?.damage = damage
            let generation = gameplayGeneration
            publishedVehicles()
            if generation == gameplayGeneration { onVehicleCondition?(id,nil,damage.nativeAppearance) }
        case 147:
            let id = UInt16(try r.integer(2)), health = try r.float()
            guard vehicles[id] != nil else { return }
            vehicles[id]?.health = health
            let generation = gameplayGeneration
            publishedVehicles()
            if generation == gameplayGeneration { onVehicleCondition?(id,health,nil) }
        default:onRawRPC?(rpc)
        }
    }
    private func remoteFoot(_ data:Data)throws{
        var r=try NativeSAMPProtocol.Reader(data);_=try r.integer(1);let id=UInt16(try r.integer(2))
        guard var player = players[id], !player.serverReportedDeath else { return }
        let sideways = try r.bit() ? Int16(bitPattern: UInt16(r.integer(2))) : 0
        let forward = try r.bit() ? Int16(bitPattern: UInt16(r.integer(2))) : 0
        let keys=UInt16(try r.integer(2));let point=try r.vector(),q=try r.quaternion(),hp=try r.integer(1),weapon=Int(try r.integer(1))&63,action=Int(try r.integer(1)),velocity=try r.compressedVector()
        if player.weapon != weapon || player.occupancy != .onFoot { player.aimWeapon = nil }
        if player.occupancy != .onFoot { player.cameraFront = nil; player.lookPitch = 0;player.cameraMode=0;player.cameraWeaponState=0 }
        player.passengerDriveBy=false;player.passengerCuffed=false;player.passengerKeys=0;player.passengerAxes = .zero
        player.driverKeys=0
        let extras = try NativeSAMPProtocol.footExtras(from: &r)
        player.footAnimation = extras.animation
        player.footSupport = extras.support
        player.footAxes = SIMD2(sideways, forward)
        player.footKeys = keys
        player.position=point
        let angles=NativeSAMPProtocol.nativeAngles(q);player.heading=angles.heading;player.pitch=angles.pitch;player.roll=angles.roll
        func life(_ n:UInt32)->Int{n==15 ? 100:Int(n)*7}
        player.health=life(hp>>4);player.armour=life(hp&15);player.weapon=weapon;player.action=action;player.velocity=velocity*50;player.occupancy = .onFoot
        player.receivedAt=ProcessInfo.processInfo.systemUptime
        let formerCab = players.updateValue(player, forKey: id)?.vehicle
        publishAfterLeavingCab(formerCab)
    }
    private func remoteCar(_ data:Data)throws{
        var r=try NativeSAMPProtocol.Reader(data);_=try r.integer(1);let playerID=UInt16(try r.integer(2)),vehicleID=UInt16(try r.integer(2))
        guard var player = players[playerID], !player.serverReportedDeath else { return }
        player.passengerDriveBy=false;player.passengerCuffed=false;player.passengerKeys=0;player.passengerAxes = .zero
        let steering = Int16(bitPattern: UInt16(try r.integer(2)))
        _ = try r.integer(2) // Up/down axis
        let keys = try r.integer(2)
        let q=try r.quaternion(),point=try r.vector(),velocity=try r.compressedVector(),hp=try r.integer(2),life=try r.integer(1),weapon=Int(try r.integer(1))&63
        let siren = try r.bit()
        let gearRaised = try r.bit()
        let thrust: UInt32 = try r.bit() ? r.integer(4) : 0
        let attached = try r.bit() ? UInt16(try r.integer(2)) : nil
        _ = setTrailer(attached, for: vehicleID)
        if player.vehicle != vehicleID {driverEpoch &+= 1;player.driverEpoch=driverEpoch}
        player.driverKeys=UInt16(keys)
        let angles=NativeSAMPProtocol.nativeAngles(q),heading=angles.heading
        player.position=point;player.heading=heading;player.pitch=angles.pitch;player.roll=angles.roll;player.velocity=velocity*50;player.weapon=weapon
        // A vehicle's local +Y is forward in the stock GTA coordinate system.
        let forward = SIMD3(sin(heading) * cos(angles.pitch), cos(heading) * cos(angles.pitch), sin(angles.pitch))
        player.forwardSpeed = player.velocity.x * forward.x + player.velocity.y * forward.y + player.velocity.z * forward.z
        let time = ProcessInfo.processInfo.systemUptime
        let axis = min(1, max(-1, Float(steering) / 128))
        let previous = player.vehicle == vehicleID ? player.driverSteering : nil
        player.footSupport = nil
        player.driverSteering = previous?.updating(to: axis, at: time) ?? .init(start: axis, target: axis, changedAt: time)
        player.driverSignals = (keys & 2 == 0 ? 0 : 1) | (siren ? 2 : 0)
        player.occupancy = vehicles[vehicleID] == nil ? .awaitingPosition : .driving(vehicle: vehicleID)
        player.health=life>>4==15 ? 100:Int(life>>4)*7;player.armour=life&15==15 ? 100:Int(life&15)*7
        player.receivedAt=time;players[playerID]=player
        if var vehicle=vehicles[vehicleID] {
            vehicle.position=point;vehicle.heading=heading;vehicle.pitch=angles.pitch;vehicle.roll=angles.roll;vehicle.health=Float(hp)
            vehicle.hasDriverPose = true
            vehicle.unoccupiedMotion=nil
            vehicle.parameters.siren = siren
            vehicle.flightKit=NativeSAMPProtocol.flightKit(model:vehicle.model,gearRaised:gearRaised,thrust:thrust,previous:vehicle.flightKit)
            vehicles[vehicleID]=vehicle
        }
        publishedVehicles()
    }

    private func remotePassenger(_ data: Data) throws {
        let frame = try NativeSAMPProtocol.remotePassenger(data)
        guard var player = players[frame.playerID], !player.serverReportedDeath else { return }
        let next:VehicleOccupancy=vehicles[frame.vehicleID] == nil ? .awaitingPosition:.seated(vehicle:frame.vehicleID,seat:frame.seat)
        if player.occupancy != next {
            passengerEpoch &+= 1;player.passengerEpoch=passengerEpoch
            player.cameraFront=nil;player.lookPitch=0;player.cameraMode=0;player.cameraWeaponState=0
        }
        player.passengerDriveBy=frame.driveBy;player.passengerCuffed=frame.cuffed
        player.driverKeys=0
        player.passengerKeys=frame.keys;player.passengerAxes=frame.axes
        player.footSupport = nil
        player.position = frame.position
        player.health = frame.health
        player.armour = frame.armour
        player.weapon = frame.weapon
        player.velocity = .zero
        player.action = 0
        player.receivedAt = ProcessInfo.processInfo.systemUptime
        // Wait for a fresh sync if the vehicle is missing. A reused ID cannot
        // revive a seat assignment from a removed vehicle.
        player.occupancy = next
        let formerCab = players.updateValue(player, forKey: frame.playerID)?.vehicle
        publishAfterLeavingCab(formerCab)
    }
}
