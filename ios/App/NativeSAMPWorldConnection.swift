import Foundation
import simd

/// CPed network positions are model roots, while the native motor publishes
/// feet. The original CPedPlacement ground placement adds1m and its standard
/// collision box extends to−1m: gta-reversed/gta-reversed943c2a37,
/// source/game_sa/PedPlacement.cpp:22 and Collision/TempColModels.cpp:41.
/// The official SimpleTDM class root10.8203 sits above imported ground9.8203125.
/// This coordinate convention does not claim retail animation/contact parity.
enum NativeSAMPPedCoordinates {
    static let rootAboveFeet:Float=1
    static func feet(_ root:SIMD3<Float>)->SIMD3<Float>{root-SIMD3(0,0,rootAboveFeet)}
    static func root(_ feet:SIMD3<Float>)->SIMD3<Float>{feet+SIMD3(0,0,rootAboveFeet)}
}

/// Maps semantic native controls to a real legacy client. This adapter never
/// uses our self-host HTTP APIs or pretends that SA-MP sends inventory ACKs.
final class NativeSAMPWorldConnection:NativeLegacyWorldConnection {
    let client:NativeSAMPClient
    private(set) var state:NativeConnectionRecovery.State = .stopped
    var onState:((NativeConnectionRecovery.State)->Void)?
    var onStatus:((String)->Void)?
    var onPlayers:(([RemotePlayer])->Void)?
    var onVehicles:(([RemoteVehicle])->Void)?
    var onEvent:(([String:Any])->Void)?
    var onRequestedVehicleExit: ((@escaping () -> Void) -> Bool)?
    var supportedObjectRoot: ((UInt16) -> SIMD3<Float>?)?
    var remoteDriverRoot:((UInt16)->SIMD3<Float>?)?
    private var desired=false,active=true
    private var retryAt:Double?,failures=0
    private var trailerLinks: [NativeCouplingLink]?
    private var trailerRevision = 0
    private var lastDeath=false
    private var skinCatalog:NativeSAMPSkinCatalog?
    private var vehicleCoordinates:NativeSAMPVehicleCoordinates?
    private let requiresVehicleCoordinates:Bool
    private let installedSkinsOnly: Bool
    private let requiresInstalledResources: Bool
    private var unavailableVehicleModels=Set<Int>()
    var shouldWaitForVehiclePage: ((Int) -> Bool)?
    var requestedSeatModel: Int? {
        pendingServerEnter.flatMap { client.vehicles[$0.id]?.model }
    }
    private var pendingServerEnter:(id:UInt16,seat:UInt8,generation:UInt64,streamed:Bool)?
    private struct FootClipClock {
        let skin: Int
        let clip: String
        let started: Double
    }
    private var footClipClocks: [UInt16: FootClipClock] = [:]
    private var unsupportedSkins=Set<Int>()
    func canSimulateUnoccupiedVehicle(_ id:String)->Bool {
        guard let id=UInt16(id)else{return false}
        return client.canSimulateUnoccupiedVehicle(id)
    }
    private var clockMinute=720.0,clockEpoch=0.0,clockRunning=false
    private var worldWeather:Int?
    var importedPedestrianAvailable: ((Int) -> Bool)?
    func refreshImportedPedestrians() {
        guard installedSkinsOnly, client.version == .dl else { return }
        client.onPlayers?(client.players.values.sorted { $0.id < $1.id })
    }
    /// Raw PC weapon intensity; the adapter applies the player-victim factor
    /// once. Incoming server health and locally reported injuries are separate.
    var weaponDamage:((Int)->Float?)?
    var meleeIntensity:((Int,Int,String?)->Float?)?
    static func playerDamage(intensity:Float,pellets:Int=1)->Float? {
        guard intensity.isFinite,intensity>0,(1...15).contains(pellets) else{return nil}
        let value=intensity*Float(pellets)*0.33
        return value.isFinite && value>0 && value<=10000 ? value:nil
    }
    /// Without an asset origin/catalog this is a raw-coordinate protocol probe.
    /// Native gameplay always supplies an origin and waits for exact metadata.
    init(client:NativeSAMPClient,assetServer:ServerAddress?=nil,vehicleCoordinates:NativeSAMPVehicleCoordinates?=nil,skinCatalog:NativeSAMPSkinCatalog?=nil,requiresInstalledResources:Bool=false){
        self.client=client;self.vehicleCoordinates=vehicleCoordinates;self.skinCatalog=skinCatalog
        self.requiresInstalledResources = requiresInstalledResources
        requiresVehicleCoordinates=requiresInstalledResources || assetServer != nil || vehicleCoordinates != nil
        installedSkinsOnly = requiresInstalledResources || (assetServer == nil && skinCatalog != nil)
        install()
        if let assetServer {NativeResourceTransport.dataTask(with:assetServer.path("game/native/samp-skins.json")){[weak self] data,response,_ in
            DispatchQueue.main.async {
                guard let self,let data,(response as?HTTPURLResponse)?.statusCode==200,let catalog=try?NativeSAMPSkinCatalog(data:data)else{return}
                self.skinCatalog=catalog;self.client.onPlayers?(self.client.players.values.sorted{$0.id<$1.id})
            }
        }.resume()}
        if let assetServer{NativeResourceTransport.dataTask(with:assetServer.path("game/native/vehicles.physics.json")){[weak self]data,response,_ in
            DispatchQueue.main.async {
                guard let self,let data,(response as?HTTPURLResponse)?.statusCode==200,
                      let catalog=try?NativeSAMPVehicleCoordinates(metadata:data)else{self?.onStatus?("NATIVE VEHICLE ORIGIN METADATA IS UNAVAILABLE");return}
                self.vehicleCoordinates=catalog;self.unavailableVehicleModels.removeAll()
                self.client.onVehicles?(self.client.vehicles.values.sorted{$0.id<$1.id})
            }
        }.resume()}
    }
    deinit{client.disconnect()}
    private func setState(_ next:NativeConnectionRecovery.State){guard state != next else{return};state=next;onState?(next)}
    func bindOriginalMetadata(skins: NativeSAMPSkinCatalog, coordinates: NativeSAMPVehicleCoordinates) -> Bool {
        guard requiresInstalledResources, !desired, client.state == .stopped, !skins.mappings.isEmpty else { return false }
        skinCatalog = skins
        vehicleCoordinates = coordinates
        unsupportedSkins.removeAll()
        unavailableVehicleModels.removeAll()
        return true
    }
    /// Resource demand for older installed catalogs with no indexed DFF origin.
    /// These raw roots are only used to choose nearby pages. A drawable still
    /// requires a verified origin and the normal protocol coordinate conversion.
    var unplacedVehicleRoots: [(model: Int, root: SIMD3<Float>)] {
        guard !unavailableVehicleModels.isEmpty else { return [] }
        return client.vehicles.values.compactMap { vehicle in
            unavailableVehicleModels.contains(vehicle.model) ? (vehicle.model, vehicle.position) : nil
        }
    }

    func updateInstalledVehicleOrigin(_ origin: Float, model: Int) {
        guard vehicleCoordinates?.updateInstalledOrigin(origin, model: model) == true else { return }
        unavailableVehicleModels.remove(model)
        if client.vehicles.values.contains(where: { $0.model == model }) {
            client.onVehicles?(client.vehicles.values.sorted { $0.id < $1.id })
        }
    }

    func connect(){
        guard !requiresInstalledResources || (skinCatalog != nil && vehicleCoordinates != nil) else {
            onStatus?("The server connection is waiting for your verified original ISO installation.")
            return
        }
        desired=true;retryAt=nil;failures=0;client.connect()
    }
    func disconnect(){desired=false;retryAt=nil;client.disconnect();setState(.stopped)}
    func setActive(_ value:Bool){active=value;if value{tick(now:ProcessInfo.processInfo.systemUptime)}}
    func tick(now:Double){guard desired,active,now.isFinite,let retryAt,now>=retryAt else{return};self.retryAt=nil;client.connect()}
    private func install(){
        client.onGameplayCommand = { [weak self] event in
            if event.command == .reset {
                self?.pendingServerEnter = nil
                self?.trailerLinks = nil
                self?.trailerRevision = 0
                self?.footClipClocks.removeAll()
            }
            self?.onEvent?(["t":"sampGameplay","event":event])
        }
        client.onRoster = { [weak self] names in
            guard let names else{self?.onEvent?(["t":"rosterReset"]);return}
            self?.onEvent?(["t":"roster","players":Dictionary(uniqueKeysWithValues:names.map{(String($0.key),$0.value)})])
        }
        client.onState = { [weak self] next in
            guard let self else{return}
            switch next {
            case .spawned,.wasted:self.failures=0;self.setState(.ready)
            case .failed:
                if self.client.terminalJoinFailure != nil {
                    self.desired = false
                    self.retryAt = nil
                    self.setState(.stopped)
                    return
                }
                self.setState(self.desired ? .reconnecting:.stopped)
                if self.desired{self.failures+=1;self.retryAt=ProcessInfo.processInfo.systemUptime+min(60,pow(2,Double(min(5,self.failures))))}
            case .stopped:self.setState(self.desired ? .connecting:.stopped)
            default:self.setState(.connecting)
            }
        }
        client.onStatus = { [weak self]in self?.onStatus?($0) }
        func effectiveSkin(_ info:NativeSAMPProtocol.Spawn)->Int{info.customSkin.map(Int.init).flatMap{(20001...30000).contains($0) ? $0:nil} ?? Int(info.skin)}
        client.onClass = { [weak self] info in self?.onEvent?(["t":"class","skin":effectiveSkin(info),"point":NativeSAMPPedCoordinates.feet(info.position),"heading":info.heading]) }
        client.onSpawnInfo = { [weak self] info in
            guard let self else{return}
            self.onEvent?(["t":"spawnInfo","skin":effectiveSkin(info),
                "selection":self.client.state == .selecting || self.client.state == .spawning])
        }
        client.onSpawn = { [weak self] info in
            guard let self else{return};let point=NativeSAMPPedCoordinates.feet(info.position);self.lastDeath=false
            self.trailerLinks = nil
            let generation=self.client.gameplayGeneration
            self.onEvent?(["t":"spawn","skin":effectiveSkin(info),"point":point,"heading":info.heading])
            guard self.client.gameplayGeneration==generation else{return}
            self.onEvent?(["t":"position","point":point,"heading":info.heading])
            guard self.client.gameplayGeneration==generation,self.client.state == .spawned else{return}
            // Class selection clears NMP's old actor/controller ownership.
            // The server may retain unchanged stream membership across spawn,
            // so republish only the actual current Client streamed snapshots.
            self.client.onRoster?(self.client.roster)
            guard self.client.gameplayGeneration==generation,self.client.state == .spawned else{return}
            self.client.onVehicles?(self.client.vehicles.values.sorted{$0.id<$1.id})
            guard self.client.gameplayGeneration==generation,self.client.state == .spawned else{return}
            self.client.onPlayers?(self.client.players.values.sorted{$0.id<$1.id})
        }
        client.onPosition = { [weak self] point, heading, findGround in
            self?.pendingServerEnter = nil
            var event: [String: Any] = ["t": "position", "point": NativeSAMPPedCoordinates.feet(point), "findGround": findGround]
            if let heading { event["heading"] = heading }
            self?.onEvent?(event)
        }
        client.onHeading = { [weak self] heading in self?.onEvent?(["t": "facing", "heading": heading]) }
        client.onEnvironment = { [weak self] hour,minute,weather,running in
            guard let self else{return};let now=Date().timeIntervalSince1970*1000
            if self.clockRunning{self.clockMinute += max(0,now-self.clockEpoch)/1000}
            if let hour{self.clockMinute=Double(hour*60+(minute ?? 0))}
            if let running{self.clockRunning=running};self.clockEpoch=now
            if let weather{self.worldWeather=weather}
            var packet:[String:Any]=["t":"environment","shift":self.clockMinute*1000-now,"hold":self.clockRunning ? NSNull():self.clockMinute*1000]
            if let weather=self.worldWeather{packet["weather"]=weather};self.onEvent?(packet)
        }
        client.onInterior = { [weak self]in self?.onEvent?(["t":"interior","id":Int($0)]) }
        client.onSpecialAction = { [weak self]in self?.onEvent?(["t":"specialAction","id":Int($0)]) }
        client.onSkin = { [weak self]in self?.onEvent?(["t":"skin","id":$0]) }
        client.onPreciseVitals = { [weak self] hp,ap in var event:[String:Any]=["t":"vitals"];if let hp{event["health"]=hp};if let ap{event["armour"]=ap};self?.onEvent?(event) }
        client.onChat = { [weak self]in self?.onEvent?(["t":"chat","text":$0]) }
        client.onEnter = { [weak self] id,seat in
            guard let self else{return}
            self.pendingServerEnter=(id,seat,self.client.gameplayGeneration,false);self.flushServerEnter()
        }
        client.onRequestedVehicleExit = { [weak self] release in
            guard let self else { return false }
            self.pendingServerEnter = nil
            return self.onRequestedVehicleExit?(release) ?? false
        }
        client.onExit = { [weak self] forced in
            guard let self else { return }
            if forced || self.client.state != .spawned { self.pendingServerEnter = nil }
            self.onEvent?(["t": "exitForced", "useStandingPose": !forced && self.client.state == .spawned])
        }
        client.onLocalTasksCleared = { [weak self] in self?.onEvent?(["t": "sampLocalTasksCleared"]) }
        client.onRemoteBullet = { [weak self] remote, usesFootMarker in
            guard let self else{return}
            self.onEvent?(["t":"sampBullet","bullet":remote,"usesFootMarker":usesFootMarker,
                "canDamageLocalPlayer":self.client.lagCompensation != 0 && self.client.canDamageLocalPlayer(from:remote.player),
                "canDamageLocalDrivenVehicle":self.client.lagCompensation != 0 && self.client.canDamageLocalDrivenVehicle(from:remote.player)])
        }
        client.onLocalIdentity = { [weak self] id in
            var event: [String: Any] = ["t": "sampLocalIdentity"]
            event["id"] = id
            self?.onEvent?(event)
        }
        client.onLocalFightingStyle = { [weak self] style in
            self?.onEvent?(["t":"fightingStyle","style":style])
        }
        client.onLocalWeaponSkills = { [weak self] levels in
            self?.onEvent?(["t": "weaponSkills", "levels": levels])
        }
        client.onWeaponCommand = { [weak self] command in
            var event:[String:Any]=["t":"weapon"]
            switch command{case .give(let id,let amount):event.merge(["action":"give","id":id,"amount":amount]){_,new in new}
            case .ammo(let id,let amount):event.merge(["action":"ammo","id":id,"amount":amount]){_,new in new}
            case .reset:event["action"]="reset"
            case .select(let id):event.merge(["action":"select","id":id]){_,new in new}}
            self?.onEvent?(event)
        }
        client.onRawRPC = { [weak self]in self?.onEvent?(["t":"rpc","id":Int($0.id),"data":$0.data,"bits":$0.bits]) }
        client.onPlayers = { [weak self] values in
            guard let self else{return}
            let now = ProcessInfo.processInfo.systemUptime
            var visibleFootClocks: [UInt16: FootClipClock] = [:]
            let rows=values.filter{$0.id != self.client.localID}.compactMap {p->RemotePlayer? in
                // Zero has an unambiguous canonical player identity. The
                // renderer admits its explicit composite profile separately;
                // retaining this row never substitutes an ordinary pedestrian.
                if self.installedSkinsOnly {
                    if let custom = p.customSkin, (20001...30000).contains(custom) {
                        guard self.client.version == .dl, self.importedPedestrianAvailable?(custom) == true else { return nil }
                    } else if self.skinCatalog?.model(forLegacy: p.skin) == nil {
                        if self.unsupportedSkins.insert(p.skin).inserted { self.onStatus?("SKIN \(p.skin) IS OUTSIDE THE INSTALLED ISO ROSTER") }
                        return nil
                    }
                }
                guard let skin=NativeSAMPSkinCatalog.canonicalSkin(legacyID:p.skin,customID:p.customSkin,catalog:self.skinCatalog)else{
                    if self.skinCatalog != nil,self.unsupportedSkins.insert(p.skin).inserted{self.onStatus?("SKIN \(p.skin) NEEDS ITS ORIGINAL MODEL ASSETS")};return nil
                }
                let vehicleID: UInt16?
                let passengerSeat: Int?
                switch p.occupancy {
                case .seated(let id, let seat):
                    vehicleID = id
                    passengerSeat = seat
                case .awaitingPosition:
                    return nil
                case .driving(let id):
                    vehicleID = id
                    passengerSeat = nil
                case .onFoot:
                    vehicleID = nil
                    passengerSeat = nil
                }
                let vehicle = vehicleID.flatMap { self.client.vehicles[$0] }
                if vehicleID != nil, vehicle == nil { return nil }
                let code = passengerSeat == nil
                    ? vehicle.map { "\($0.model).\($0.colors[0]).\($0.colors[1]).0." } ?? "s\(skin)"
                    : "s\(skin)"
                let footSpeed = hypot(p.velocity.x, p.velocity.y)
                let driving = p.vehicle != nil
                let speed = driving ? p.forwardSpeed : footSpeed
                let position:SIMD3<Float>
                let heading = passengerSeat == nil ? p.heading : vehicle?.heading ?? p.heading
                let pitch = passengerSeat == nil ? p.pitch : vehicle?.pitch ?? p.pitch
                let roll = passengerSeat == nil ? p.roll : vehicle?.roll ?? p.roll
                if let vehicle {
                    let root = passengerSeat == nil ? p.position : vehicle.position
                    guard let body = self.nativeVehiclePosition(root, model: vehicle.model,
                                                                heading: heading, pitch: pitch, roll: roll) else { return nil }
                    position = body
                }else{position=NativeSAMPPedCoordinates.feet(p.position)}
                let swim = vehicleID == nil && !p.serverReportedDeath && p.health > 0 && p.action == 0 && p.footSupport == nil
                    ? NativeSAMPProtocol.SwimAnimation(index: p.footAnimation.id) : nil
                let clip = swim?.association.clip ?? (speed > 0.15 ? "run_player/l/1" : "idle_stance/l/1")
                var clipStarted = now
                if vehicleID == nil, !p.serverReportedDeath, p.health > 0 {
                    if let previous = self.footClipClocks[p.id], previous.skin == skin, previous.clip == clip {
                        clipStarted = previous.started
                    }
                    visibleFootClocks[p.id] = FootClipClock(skin: skin, clip: clip, started: clipStarted)
                }
                var row = RemotePlayer(id:String(p.id),name:p.name,position:position,code:code,heading:heading,pitch:pitch,roll:roll,speed:speed,steer:0,skin:skin,animation:clip,animationStarted:clipStarted,weapon:p.weapon,vehicleID:p.vehicle.map(String.init),vehicleHealth:vehicle.map{Int(max(0,min(1000,$0.health)))} ?? 1000,movementRatio:min(3,footSpeed/2),velocity:p.velocity,packetReceivedAt:p.receivedAt,life:Double(p.health),armour:Double(p.armour))
                if let swim { row.action = swim.rawValue }
                // SA-MP special action 1 is a detected on-foot duck. Other SA-MP
                // action numbers have different meanings in the browser protocol.
                row.vehicleDamage = vehicle?.damage.nativeAppearance ?? ""
                row.crouching = vehicleID == nil && p.action == 1
                if vehicleID == nil, !p.serverReportedDeath, p.health > 0, p.action != 2,
                   let support = p.footSupport {
                    if let id = support.vehicleID, self.client.vehicles[id] != nil {
                        row.supportVehicleID = String(id)
                        row.legacyFootSupport = (support.id, support.offset)
                    } else if support.objectID != nil {
                        row.legacyFootSupport = (support.id, support.offset)
                    }
                    // Carry motion belongs to the platform. A stationary rider keeps the idle pose.
                    if row.legacyFootSupport != nil && p.footAxes == .zero { row.movementRatio = 0 }
                }
                // Stock sync identifies a worn jetpack but has no nozzle or thrust state.
                // Use the ordinary equipped pose and keep the peer's transmitted motion.
                if vehicleID == nil, !p.serverReportedDeath, p.health > 0, p.action == 2 {
                    row.action = 60
                }
                if vehicleID == nil, !p.serverReportedDeath, p.action == 0,
                   let air = NativeSAMPProtocol.AirAnimation(rawValue: p.footAnimation.id) {
                    row.airborne = true
                    row.legacyAirClip = air.clip
                }
                if vehicleID == nil, !p.serverReportedDeath, p.health > 0, p.action == 0, swim == nil {
                    row.legacyJumpTransition = NativeSAMPProtocol.GroundAnimation(rawValue: p.footAnimation.id)?.transition
                }
                if vehicleID == nil, !p.serverReportedDeath, p.health > 0, p.action == 0, swim == nil, !row.airborne {
                    row.legacyFootMovementRequested = p.footAxes != .zero
                }
                if driving {
                    let siren = vehicle?.parameters.siren ?? (p.driverSignals & 2 != 0)
                    row.horn = (p.driverSignals & 1) | (siren ? 2 : 0)
                    row.legacySirenInstalled = vehicle?.sirenInstalled ?? false
                    row.legacyEngine = vehicle?.parameters.engine ?? (self.client.manualVehicleEngineAndLights ? false : nil)
                    row.legacyAlarm = vehicle?.parameters.alarm
                    row.legacySteering = p.driverSteering.map { ($0.start,$0.target,$0.changedAt) }
                }
                row.weaponSkills = p.weaponSkills
                row.legacyFightingStyle=p.fightingStyle
                row.legacyMeleeKeys=p.occupancy == .onFoot ? p.footKeys:0
                row.legacyStream = (p.receivedAt, p.holdingStreamFire)
                row.legacyDriveBy=passengerSeat != nil && p.passengerDriveBy
                row.legacyCuffed=passengerSeat != nil && p.passengerCuffed
                row.legacyVehicleKeys=driving ? p.driverKeys:passengerSeat != nil ? p.passengerKeys:0
                row.legacyCameraFront=passengerSeat != nil ? p.cameraFront:nil
                row.legacyCameraMode=passengerSeat != nil ? p.cameraMode:0
                row.legacyVehicleWeaponReady=passengerSeat != nil && (p.cameraWeaponState==1 || p.cameraWeaponState==2)
                row.legacyPassengerEpoch=passengerSeat != nil ? p.passengerEpoch:0
                row.legacyDriverEpoch=driving ? p.driverEpoch:0
                if swim == nil { row.aim = row.legacyDriveBy ? p.lookPitch : p.aimPitch }
                row.legacyAimYaw = p.aimYaw
                row.shotCount = p.shotCount
                if passengerSeat == nil { row.kit = vehicle?.flightKit }
                if let passengerSeat {
                    row.ridingVehicleID = vehicleID.map(String.init)
                    row.ridingSeat = passengerSeat
                }
                return row
            }
            self.footClipClocks = visibleFootClocks
            self.onPlayers?(rows)
            self.flushServerEnter()
        }
        client.onVehicleCondition = { [weak self] id, health, damage in
            var event: [String:Any] = ["t":"vehicleCondition","id":String(id)]
            if let health { event["health"] = health }
            if let damage { event["damage"] = damage }
            self?.onEvent?(event)
        }
        client.onVehicles = { [weak self] values in
            guard let self else{return}
            let remoteCabs = Set(self.client.players.values.compactMap(\.vehicle))
            let externallyTowed = Set(values.filter { remoteCabs.contains($0.id) }.compactMap(\.trailerID))
            let links = values.compactMap { cab in cab.trailerID.map {
                NativeCouplingLink(parent: String(cab.id), trailer: String($0), kind: cab.model == 525 ? "tow" : "trailer")
            } }
            self.onVehicles?(values.compactMap{v in
                guard let p=self.nativeVehiclePosition(v.position,model:v.model,heading:v.heading,pitch:v.pitch,roll:v.roll)else{return nil}
                var row = RemoteVehicle(row:[String(v.id),"Vehicle \(v.model)","\(v.model).\(v.colors[0]).\(v.colors[1]).0.",p.x,p.y,p.z,-v.heading,v.pitch,-v.roll,Int(max(0,min(1000,v.health)))])
                row?.damage = v.damage.nativeAppearance
                row?.legacyLights = v.parameters.lights ?? (self.client.manualVehicleEngineAndLights ? false : nil)
                row?.legacyAlarm = v.parameters.alarm
                row?.legacyEngine = v.parameters.engine ?? (self.client.manualVehicleEngineAndLights ? false : nil)
                row?.legacySiren = (v.parameters.siren ?? false, v.sirenRevision)
                row?.legacySirenInstalled = v.sirenInstalled
                row?.legacyLocked = v.parameters.locked
                row?.legacyDoors = v.parameters.nativeDoors
                row?.externallyTowed = externallyTowed.contains(v.id)
                row?.flightKit = v.flightKit
                row?.legacyRailSpawn = !v.hasDriverPose && [449,537,538,569,570,590].contains(v.model)
                row?.legacyUnoccupiedMotion = v.unoccupiedMotion.map{($0.velocity*50,$0.angularVelocity*50)}
                return row
            })
            if links != self.trailerLinks {
                self.trailerLinks = links
                self.trailerRevision += 1
                self.onEvent?(["t":"sampTrailers","links":links,"revision":self.trailerRevision,"generation":self.client.gameplayGeneration])
            }
        }
    }
    private func nativeVehiclePosition(_ root:SIMD3<Float>,model:Int,heading:Float,pitch:Float,roll:Float)->SIMD3<Float>? {
        guard let coordinates=vehicleCoordinates else {
            if !requiresVehicleCoordinates{return root}
            if unavailableVehicleModels.insert(model).inserted{onStatus?("WAITING FOR NATIVE VEHICLE \(model) ORIGIN METADATA")};return nil
        }
        guard let q=try?NativeSAMPVehicleCoordinates.rotation(heading:heading,pitch:pitch,roll:roll),
              let body=try?coordinates.body(root,model:model,rotation:q)else {
            if unavailableVehicleModels.insert(model).inserted{onStatus?("VEHICLE \(model) HAS NO VERIFIED NATIVE ORIGIN")};return nil
        }
        return body
    }
    private func networkVehiclePosition(_ body:SIMD3<Float>,id:UInt16,rotation:SIMD4<Float>)->SIMD3<Float>? {
        guard let coordinates=vehicleCoordinates else{return requiresVehicleCoordinates ? nil:body}
        guard let model=client.vehicles[id]?.model else{return nil}
        return try?coordinates.root(body,model:model,rotation:rotation)
    }
    @discardableResult func sendTrailerBody(_ body: NativeSAMPProtocol.Trailer, cab: UInt16) -> Bool {
        guard let root = networkVehiclePosition(body.position, id: body.id, rotation: body.rotation) else { return false }
        var frame = body
        frame.position = root
        return client.sendTrailer(frame, cab: cab)
    }

    func flushServerEnter(){
        guard let pending=pendingServerEnter else{return}
        guard pending.generation==client.gameplayGeneration else{pendingServerEnter=nil;return}
        guard let vehicle = client.vehicles[pending.id] else {
            if pending.streamed { pendingServerEnter = nil }
            return
        }
        pendingServerEnter?.streamed = true
        guard shouldWaitForVehiclePage?(vehicle.model) != true, nativeVehiclePosition(vehicle.position,model:vehicle.model,heading:vehicle.heading,pitch:vehicle.pitch,roll:vehicle.roll) != nil else{return}
        pendingServerEnter=nil;onEvent?(["t":"enter","id":String(pending.id),"seat":Int(pending.seat)])
    }
    /// A rendered driver hull is keyed by player ID, while a parked hull is
    /// keyed by vehicle ID. Resolve that ownership before reporting the impact.
    func ordinaryBullet(weapon: Int, origin: SIMD3<Float>, hit: SIMD3<Float>,
                        kind: Int, owner: UInt16?) -> NativeSAMPCombatSync.Bullet? {
        guard (22...34).contains(weapon) || weapon == 38, (0...4).contains(kind) else { return nil }
        var bullet = NativeSAMPCombatSync.Bullet(hitType: .none, hitID: .max, origin: origin,
            position: hit, offset: kind == 4 ? hit : .zero, weapon: UInt8(weapon))
        guard let owner, owner != .max else { return bullet }
        let vehicleID: UInt16?
        switch kind {
        case 1:
            guard owner != client.localID, let player = client.players[owner], !player.serverReportedDeath else { return bullet }
            let root:SIMD3<Float>
            switch player.occupancy {
            case .onFoot,.seated:root=player.position
            case .driving:
                guard let actual=remoteDriverRoot?(owner),actual.x.isFinite,actual.y.isFinite,actual.z.isFinite else{return bullet}
                root=actual
            case .awaitingPosition:return bullet
            }
            bullet.hitType = .player;bullet.hitID=owner;bullet.offset=hit-root
            return bullet
        case 2:
            guard case .driving(let id) = client.players[owner]?.occupancy else { return bullet }
            vehicleID = id
        case 3:
            vehicleID = owner
        default:
            return bullet
        }
        if let vehicleID, let vehicle = client.vehicles[vehicleID] {
            bullet.hitType = .vehicle
            bullet.hitID = vehicleID
            bullet.offset = hit - vehicle.position
        }
        return bullet
    }

    @discardableResult func send(_ message:[String:Any])->Bool {
        func number(_ key:String)->Float{(message[key]as?NSNumber)?.floatValue ?? 0}
        func byte(_ key:String)->UInt8{UInt8(max(0,min(255,number(key))))}
        func vector(_ key:String)->SIMD3<Float>?{guard let a=message[key]as?[NSNumber],a.count==3 else{return nil};let p=SIMD3(a[0].floatValue,a[1].floatValue,a[2].floatValue);return p.x.isFinite && p.y.isFinite && p.z.isFinite ? p:nil}
        func deathAfterSync(_ sent:Bool,health:UInt8){
            guard sent,health==0,!lastDeath else{return}
            let reason=UInt8(max(0,min(255,(message["deathReason"]as?Int) ?? 255)))
            let killer=UInt16(max(0,min(65535,(message["deathKiller"]as?Int) ?? 65535)))
            lastDeath=client.reportDeath(reason:reason,killer:killer)
        }
        switch message["t"]as?String {
        case "class": return client.requestClass((message["index"] as? Int) ?? 0)
        case "classStep":
            guard let delta = message["delta"] as? Int, delta == -1 || delta == 1 else { return false }
            return client.requestClass(client.classIndex + delta)
        case "spawn": return client.requestSpawn()
        case "chat":guard let line=message["text"]as?String else{return false};client.sendChat(line);return state == .ready || client.state == .selecting
        case "rpc":guard let data=message["data"]as?Data else{return false};return client.send(data)
        case "spectator":
            guard let point=vector("point")else{return false}
            let keys=UInt16(max(0,min(65535,number("keys"))))
            let axes=SIMD2<Int16>(Int16(max(-128,min(128,number("lr")))),Int16(max(-128,min(128,number("ud")))))
            return client.sendSpectatorPosition(point,keys:keys,axes:axes)
        case "vmove":
            // Only exact native solver state is accepted here. Browser-style
            // rounded Euler snapshots cannot supply missing momentum or basis.
            guard state == .ready,let text=message["v"]as?String,let id=UInt16(text),
                  let seat=client.eligibleUnoccupiedSeat(for:id),let body=vector("position"),
                  let velocity=vector("velocity"),let spin=vector("angularVelocity"),
                  let values=message["rotation"]as?[NSNumber],values.count==4,
                  let health=(message["hp"]as?NSNumber)?.floatValue,health.isFinite else{return false}
            let rotation=SIMD4(values[0].floatValue,values[1].floatValue,values[2].floatValue,values[3].floatValue)
            guard let root=networkVehiclePosition(body,id:id,rotation:rotation)else{return false}
            let physical=simd_quatf(ix:-rotation.y,iy:-rotation.z,iz:-rotation.w,r:rotation.x)
            let n=simd_length_squared(physical.vector)
            guard n.isFinite,n>0.000001 else{return false}
            let q=simd_quatf(vector:physical.vector/sqrt(n))
            var frame=NativeSAMPProtocol.Unoccupied(id:id,seat:seat,position:root)
            frame.right=q.act(SIMD3(1,0,0));frame.forward=q.act(SIMD3(0,1,0))
            frame.velocity=velocity/50;frame.angularVelocity=spin/50;frame.health=health
            return client.sendUnoccupied(frame)
        case "enter":
            guard let text=message["v"]as?String,let id=UInt16(text)else{return false}
            let seat = message["seat"] as? Int ?? 0
            guard (0...15).contains(seat) else { return false }
            if seat > 0 {
                let occupied = client.players.values.contains { player in
                    guard player.id != client.localID,
                          case .seated(let vehicle, let index) = player.occupancy else { return false }
                    return vehicle == id && index == seat
                }
                guard !occupied else {
                    onStatus?("PASSENGER SEAT UNAVAILABLE")
                    return false
                }
                return client.enterVehicle(id, passenger: true)
            }
            guard !client.players.values.contains(where:{$0.id != client.localID && $0.vehicle==id})else{
                onStatus?("VEHICLE OCCUPIED — NATIVE JACKING IS NOT AVAILABLE YET");return false
            }
            // Legacy EnterVehicle is a notification. NMP.requestEnter owns
            // exactly one local boarding callback after this send succeeds.
            return client.enterVehicle(id)
        case "beginExit":
            guard let text = message["v"] as? String, let id = UInt16(text) else { return false }
            return client.notifyVehicleExit(id)
        case "exit":
            guard let text=message["v"]as?String,let id=UInt16(text)else{return false}
            let generation=client.gameplayGeneration
            if let parked=message["parked"]as?[String:Any]{
                func field(_ name:String)->Float?{guard let value=(parked[name]as?NSNumber)?.floatValue,value.isFinite else{return nil};return value}
                guard let x=field("x"),let y=field("y"),let z=field("z"),let hp=field("health")else{return false}
                let previous=client.lastQueuedCar.flatMap{$0.id==id ? $0:nil}
                let explicit=(message["rotation"]as?[NSNumber]).flatMap{values->SIMD4<Float>? in
                    guard values.count==4 else{return nil};return SIMD4(values[0].floatValue,values[1].floatValue,values[2].floatValue,values[3].floatValue)
                }
                guard let rotation=explicit ?? previous?.quaternion else{onStatus?("FINAL VEHICLE SNAPSHOT NEEDS ITS ACTUAL ROTATION");return false}
                var final=previous ?? NativeSAMPProtocol.Car(id:id,position:SIMD3(x,y,z),quaternion:rotation)
                guard let position=networkVehiclePosition(SIMD3(x,y,z),id:id,rotation:rotation)else{return false}
                final.trailer=client.vehicles[id]?.trailerID ?? 0
                final.position=position;final.quaternion=rotation;final.health=hp
                final.playerHealth=byte("life");final.armour=byte("armour");final.keys=0;final.lr=0;final.ud=0;final.specialKeys=0
                guard client.sendCar(final),client.gameplayGeneration==generation,client.state == .spawned else{return false}
                // The last door change can occur in the exit animation after
                // the last driving update. Only the current driver can report it.
                if let appearance = parked["damage"] as? String {
                    _ = client.reportVehicleDamage(id, appearance: appearance)
                    guard client.gameplayGeneration == generation, client.state == .spawned else { return false }
                }
            }
            return client.exitVehicle(id, notify: message["notify"] as? Bool ?? true)
        case "respawn":client.requestRespawn();return true
        case "takingDamage":
            guard state == .ready,!client.spectating,let amount=(message["amount"]as?NSNumber)?.floatValue,
                  let weapon=message["weapon"]as?Int,let source=message["source"]as?Int,(0...65535).contains(source),
                  let body=message["body"]as?Int,
                  let packet=try?NativeSAMPProtocol.damage(taking:true,player:UInt16(source),amount:amount,weapon:weapon,body:body)else{return false}
            return client.send(packet)
        case "me":
            guard state == .ready else{return false}
            let position=SIMD3(number("x"),number("y"),number("z"))
            let keys=UInt16(max(0,min(65535,number("keys")))),lr=Int16(max(-128,min(128,number("lr")))),ud=Int16(max(-128,min(128,number("ud"))))
            let special=UInt8(max(0,min(3,number("specialKeys"))))
            if let riding = message["riding"] as? String {
                guard let id = UInt16(riding), let seat = message["seat"] as? Int else { return false }
                let root:SIMD3<Float>
                if message["sampPedRoot"] != nil {
                    guard let values=message["sampPedRoot"]as?[NSNumber],values.count==3,
                          values.allSatisfy({$0.floatValue.isFinite}) else{return false}
                    root=SIMD3(values[0].floatValue,values[1].floatValue,values[2].floatValue)
                }else{root=NativeSAMPPedCoordinates.root(position)}
                let health = byte("health")
                let sent = client.sendPassenger(vehicleID: id, seat: seat,
                                                position:root,
                                                health: health, armour: byte("armour"),weapon:Int(byte("weapon")),
                                                driveBy:message["driveby"]as?Bool ?? false,cuffed:message["cuffed"]as?Bool ?? false,
                                                keys:keys,lr:lr,ud:ud,specialKeys:special)
                deathAfterSync(sent, health: health)
                return sent
            }
            let velocity=SIMD3(number("vx"),number("vy"),number("vz"))/50
            if message["driving"]as?Bool==true {
                guard let text=message["vehicle"]as?String,let id=UInt16(text),let rotation=message["rotation"]as?[NSNumber],rotation.count==4 else{return false}
                var car=NativeSAMPProtocol.Car(id:id,position:position,quaternion:SIMD4(rotation[0].floatValue,rotation[1].floatValue,rotation[2].floatValue,rotation[3].floatValue))
                guard let root=networkVehiclePosition(position,id:id,rotation:car.quaternion)else{return false};car.position=root
                car.trailer=client.vehicles[id]?.trailerID ?? 0
                car.velocity=velocity;car.health=number("health");car.playerHealth=byte("life");car.armour=byte("armour");car.weapon=byte("weapon");car.siren=number("horn")>=2 ? 1:0
                if let model = client.vehicles[id]?.model {
                    car.applyFlightKit(message["kit"] as? [NSNumber], model: model)
                    // This union is a train's signed original speed, not the
                    // Hydra thrust value. Native movement is in metres/second.
                    switch model {
                    case 449,537,538,569,570,590: car.trainSpeed=number("speed")/50
                    default: break
                    }
                }
                car.keys=keys;car.lr=lr;car.ud=ud;car.specialKeys=special
                let sent=client.sendCar(car)
                if sent,let appearance=message["damage"] as? String { _ = client.reportVehicleDamage(id,appearance:appearance) }
                deathAfterSync(sent,health:car.playerHealth);return sent
            }
            var foot=NativeSAMPProtocol.Foot(position:NativeSAMPPedCoordinates.root(position),heading:-number("heading"));foot.velocity=velocity;foot.health=byte("health");foot.armour=byte("armour");foot.weapon=byte("weapon");foot.keys=keys;foot.lr=lr;foot.ud=ud;foot.specialKeys=special
            let action = (message["act"] as? Int ?? 0) & 63
            let swim = foot.health > 0 ? NativeSAMPProtocol.SwimAnimation(rawValue: action) : nil
            if let swim {
                foot.animation = swim.association.index
                foot.pitch = number("pitch")
            } else {
                if foot.health > 0, (60...62).contains(action) { foot.action = 2 }
                foot.setAutomaticAnimation(message["anim"] as? String, groundedJetpack: action == 60,
                                           previousEquipped: client.lastQueuedLocalSync?.lastEquippedAnimation)
            }
            if foot.health > 0, swim == nil, !(60...62).contains(action),
               let support = message["on"] as? [String: Any], let text = support["v"] as? String {
                if let id = UInt16(text), (1..<2000).contains(id), let vehicle = client.vehicles[id] {
                    foot.support = id
                    foot.supportOffset = foot.position - vehicle.position
                } else if text.hasPrefix("object:"), let id = UInt16(text.dropFirst("object:".count)),
                          let wireID = NativeSAMPProtocol.FootSupport.wireObjectID(id),
                          let root = supportedObjectRoot?(id) {
                    foot.support = wireID
                    foot.supportOffset = foot.position - root
                }
            }
            if swim == nil, foot.action != 2, message["crouch"]as?Bool==true{foot.action=1}
            let sent=client.sendFoot(foot)
            deathAfterSync(sent,health:foot.health)
            return sent
        case "shot":
            guard state == .ready,client.controllable,!client.spectating,let origin=vector("o"),let hit=vector("h"),let weapon=message["w"]as?Int else{return false}
            guard message["pellets"]==nil || message["pellets"] is Int,
                  message["body"]==nil || message["body"] is Int else{return false}
            let pellets=message["pellets"]as?Int ?? 1,body=message["body"]as?Int ?? 3
            guard (1...((25...27).contains(weapon) ? 15:1)).contains(pellets),(3...9).contains(body) else{return false}
            let target = (message["target"] as? String).flatMap(UInt16.init)
            let kind = message["kind"] as? Int ?? (target == nil ? 0 : 1)
            let generation = client.gameplayGeneration
            guard let bullet = ordinaryBullet(weapon: weapon, origin: origin, hit: hit, kind: kind, owner: target),
                  let packet = try? NativeSAMPCombatSync.bullet(bullet), client.send(packet, reliability: 7) else { return false }
            if kind == 1, bullet.hitType != .none, let target,client.canDamagePlayer(target),client.gameplayGeneration == generation,
               let intensity = weaponDamage?(weapon),let damage=Self.playerDamage(intensity:intensity,pellets:pellets),
               let report = try? NativeSAMPProtocol.damage(taking:false,player:target,amount:damage,weapon:weapon,body:body) {
                _ = client.send(report)
            }
            return true
        case "melee":
            guard state == .ready,client.controllable,!client.spectating,let text=message["to"]as?String,let target=UInt16(text),
                  client.canDamagePlayer(target),
                  let weapon=message["weapon"]as?Int,(0...15).contains(weapon),
                  let attack=message["attack"]as?Int,
                  message["aside"]==nil || message["aside"] is String,
                  (message["aside"]==nil && (1...3).contains(attack)) ||
                    (message["aside"]as?String=="run" && attack==0) ||
                    (message["aside"]as?String=="ground" && attack == -1),
                  let intensity=meleeIntensity?(weapon,attack,message["aside"]as?String),
                  let damage=Self.playerDamage(intensity:intensity),
                  let packet=try?NativeSAMPProtocol.damage(taking:false,player:target,amount:damage,weapon:weapon)else{return false}
            return client.send(packet)
        default:return false
        }
    }
}
