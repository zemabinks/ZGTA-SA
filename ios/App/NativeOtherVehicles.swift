import Foundation
import simd

/// Original19737 parked-body lifecycle. A visible parked car has a kinematic
/// chassis until nearby driving or a pedestrian press promotes its real solver.
final class NativeOtherVehicles {
    typealias V = SIMD3<Double>
    typealias Pose3 = NativeUnattendedVehicle.Pose
    struct Pose {
        let id:String
        let code:String
        let position:SIMD3<Float>
        let heading:Float
        let pitch:Float
        let roll:Float
        var health = 1000
        var damage = ""
        var work = 0
        var occupied = false
        var foreignAI = false
        var kept = false
        var railSpawn = false
        var offlineDamage = false
        var localSimulation = true
        var velocity:SIMD3<Float>?
        var angularVelocity:SIMD3<Float>?
    }
    struct Snapshot {
        let physicalPose:Pose3
        let position:SIMD3<Float>
        let heading:Float
        let pitch:Float
        let roll:Float
        let transform:simd_float4x4
        let health:Int
        let damage:String
        let work:Int
        let dynamic:Bool
        let frontSpin:Double
        let rearSpin:Double
        let offsets:[Double]
        let rotor:Double
        let gearUp:Bool
        /// Nil for kinematic replicas, which have no local damage/force owner.
        var burning:Bool?=nil
        var velocity=SIMD3<Float>.zero
        var angularVelocity=SIMD3<Float>.zero
        var railPosition:NativeTrainDynamics.RailPosition?=nil
        var followingRoad = false
        var collisionLightingSamples: [UInt8?] = []
    }
    enum OfflineTrafficTransition {
        case blast(velocity: SIMD3<Float>, yawRate: Double, centre: SIMD3<Float>, radius: Double,
                   owner: String? = nil,
                   visible: (SIMD3<Float>, Set<SwiftRapierWorld.ColliderID>) -> Bool)
        case collision(SwiftRapierWorld.BodyState)
        case gunfire(velocity: SIMD3<Float>, yawRate: Double, hull: Double, tyres: Set<Int>, owner: String)
        case driverHit(velocity: SIMD3<Float>, yawRate: Double)
        case parkedPatrol
        case stoppedForEntry
    }
    private final class Entry {
        let id:String,model:String
        let definition:NativeGroundVehicle.Definition
        var source:Pose
        var pose:Pose3
        var target:Pose3
        var lastRaw:Pose
        var floorAligned=false
        var body:SwiftRapierWorld.BodyID?
        var solids:Set<SwiftRapierWorld.ColliderID> = []
        var rig:NativeUnattendedVehicle?
        var rest=0.0,sentAt = -Double.infinity,shovedAt = -Double.infinity
        var health:Int,damage:String,work:Int
        var reference:Pose3?
        var press:(direction:SIMD2<Double>,point:V,speed:Double)?
        var fallen=false
        var hauled=false
        var support:SwiftRapierWorld.ColliderID?
        var supportBody:SwiftRapierWorld.BodyID?
        var supportPosition:SIMD3<Float>?
        var workingGeneration = -1,workingValue:Int?
        var workingBody:SwiftRapierWorld.BodyID?
        var rotor=0.0,gearUp=false
        var frontSpin=0.0,rearSpin=0.0
        var railPosition:NativeTrainDynamics.RailPosition?
        var roadDriver: NativeUnattendedVehicle.RoadDriver?
        var offlineIgnitionOwner: String?
        var linear=V.zero,angular=V.zero
        init(_ source:Pose,model:String,definition:NativeGroundVehicle.Definition,pose:Pose3){
            id=source.id;self.model=model;self.definition=definition;self.source=source;lastRaw=source
            self.pose=pose;target=pose;health=source.health;damage=source.damage;work=source.work
            linear=source.velocity.map{V(SwiftRapierWorld.gtaToRapier($0))} ?? .zero
            angular=source.angularVelocity.map{V(SwiftRapierWorld.gtaToRapier($0))} ?? .zero
        }
        var chassisColliderIDs:Set<SwiftRapierWorld.ColliderID>{rig?.colliders ?? solids}
        var colliderIDs:Set<SwiftRapierWorld.ColliderID>{
            var result=chassisColliderIDs
            if let support{result.insert(support)}
            return result
        }
        var bodyID:SwiftRapierWorld.BodyID?{rig?.body ?? body}
    }
    private let world:SwiftRapierWorld
    private var definitions:[String:NativeGroundVehicle.Definition] = [:]
    private var couplingDefinitions:[String:NativeGroundVehicle.CouplingDefinition] = [:]
    private var tracks:NativeTrainTracks?
    private var workingGeneration=0
    private var entries:[String:Entry] = [:]
    private var order:[String] = []
    private(set) var colliders:Set<SwiftRapierWorld.ColliderID> = []
    private(set) var rhinos:Set<SwiftRapierWorld.ColliderID> = []
    /// These entries correspond to the original parked/remote `others` owner.
    /// Vehicle material63 below supports damage queries; the browser did not
    /// register these vehicle handles in its separate `materials` map.
    var cameraExcludedColliderIDs:Set<SwiftRapierWorld.ColliderID> {
        var result=Set<SwiftRapierWorld.ColliderID>()
        for entry in entries.values {
            guard let body=entry.bodyID,
                  NativeCameraCollisionPolicy.excludes(otherMember:true,originalMaterialMember:false,
                    dynamicBody:world.bodyKind(body) == .dynamic) else{continue}
            result.formUnion(entry.colliderIDs.filter{world.colliderBelongs($0,to:body)})
        }
        return result
    }
    var onMove:((String,[String:Any])->Void)?
    var collisionLighting: ((SwiftRapierWorld.ColliderID, Int?) -> UInt8?)? {
        didSet { for entry in entries.values { entry.rig?.collisionLighting = collisionLighting } }
    }
    var onOfflineWreck: ((SIMD3<Float>, String?) -> Void)?
    var onCollidersChanged:(()->Void)?
    var waterLevel:((V)->Double?)?
    var waterWave:((V)->NativeVehicleBuoyancy.Wave)?
    var wetness=0.0
    var aircraftWind=V.zero
    var random:()->Double={Double.random(in:0..<1)}
    private var now=0.0
    init(world:SwiftRapierWorld){self.world=world}
    func load(_ definitions:[String:NativeGroundVehicle.Definition]){clear();self.definitions=definitions}
    func useTracks(_ tracks:NativeTrainTracks) {
        self.tracks=tracks
        for entry in entries.values {
            entry.railPosition=nil
            if entry.source.railSpawn {entry.floorAligned=false}
        }
    }
    /// The ISO map owns a separate renderer. Replacing one installed model keeps
    /// other cars and their existing contact bodies alive.
    func setInstalledDefinition(_ definition: NativeGroundVehicle.Definition?, model: String) {
        for id in order.filter({ entries[$0]?.model == model }) { remove(id) }
        definitions[model] = definition
    }
    func setCouplingDefinitions(_ profiles:[String:NativeGroundVehicle.CouplingDefinition]) {
        couplingDefinitions=profiles;workingGeneration &+= 1
        for entry in entries.values{applyWorkingCollisionPose(entry);updateTrailerSupport(entry)}
        rebuildColliders()
    }
    private func applyWorkingCollisionPose(_ entry:Entry) {
        guard let body=entry.bodyID else{entry.workingBody=nil;return}
        let changed=entry.workingBody != body || entry.workingGeneration != workingGeneration
        guard changed || entry.workingValue != entry.work else{return}
        let ids=entry.chassisColliderIDs.sorted()
        if changed {for (id,shape) in zip(ids,entry.definition.chassis){_ = world.setColliderTranslationWrtParent(id,position:shape.centre)}}
        if let profile=couplingDefinitions[entry.model],let working=profile.working {
            for shape in working.movingShapes where ids.indices.contains(shape.index) {
                let position=NativeGroundVehicle.workingPosition(shape.at,value:Double(entry.work),configuration:profile)
                _ = world.setColliderTranslationWrtParent(ids[shape.index],position:SIMD3<Float>(position))
            }
        }
        entry.workingBody=body;entry.workingGeneration=workingGeneration;entry.workingValue=entry.work
    }
    private func removeTrailerSupport(_ entry:Entry) {
        if let support=entry.support{_ = world.removeCollider(support)}
        entry.support=nil;entry.supportBody=nil;entry.supportPosition=nil
    }
    /// The parked manager's support is a separate, massless sphere. It is
    /// absent from kinematic/hauled bodies and must not enter chassis indexing.
    private func updateTrailerSupport(_ entry:Entry) {
        let wheels=entry.definition.configuration.wheels
        let position:SIMD3<Float>?
        if entry.rig != nil,!entry.hauled,entry.definition.configuration.kind=="trailer",
           !wheels.isEmpty,wheels.allSatisfy({$0.centre.z>=0}),
           let hook=couplingDefinitions[entry.model]?.trailerAnchor {
            position=SIMD3(0,0.3,Float(0.55*hook.z))
        }else{position=nil}
        if let position,let support=entry.support,entry.supportBody==entry.bodyID,
           entry.supportPosition==position,world.colliderInfo(support) != nil{return}
        removeTrailerSupport(entry)
        guard let position,let body=entry.rig?.body,
              let sphere=world.addSphere(radius:0.3,body:body,position:position,friction:1,restitution:0) else{return}
        _ = world.setColliderFrictionCombine(sphere,.average)
        _ = world.setColliderGroups(sphere,collision:8454127,solver:0xffffffff)
        entry.support=sphere;entry.supportBody=body;entry.supportPosition=position
    }
    func clear(){for id in Array(order){remove(id)};entries.removeAll();order.removeAll();rebuildColliders()}
    private func rawEqual(_ a:Pose,_ b:Pose)->Bool {
        a.position==b.position && a.heading==b.heading && a.pitch==b.pitch && a.roll==b.roll && a.health==b.health && a.damage==b.damage && a.work==b.work && a.occupied==b.occupied && a.foreignAI==b.foreignAI && a.kept==b.kept && a.railSpawn==b.railSpawn && a.offlineDamage==b.offlineDamage && a.localSimulation==b.localSimulation && a.velocity==b.velocity && a.angularVelocity==b.angularVelocity
    }
    func synchronize(_ poses:[Pose],excluding:String?,near viewer:SIMD3<Float>,promoteNear:SIMD3<Float>? = nil,delta:Double=0,now:Double=ProcessInfo.processInfo.systemUptime*1000){
        self.now=now
        // Local ownership revokes parked prediction even when that entry has
        // already been promoted. Distance streaming may retain a dynamic body;
        // excluding the driven vehicle must never retain its duplicate hull.
        if let excluding {remove(excluding)}
        var wanted:Set<String> = []
        for source in poses where source.id != excluding {
            let model=String(source.code.split(separator:".").first ?? "")
            guard let definition=definitions[model],source.position.x.isFinite,source.position.y.isFinite,source.position.z.isFinite,
                  source.heading.isFinite,source.pitch.isFinite,source.roll.isFinite else{continue}
            let installedRail = definition.trainConfiguration != nil && definition.configuration.wheels.isEmpty
            // A locally simulated body survives distance culling until the
            // source rest/fall demotion rules have run below.
            if entries[source.id]?.rig == nil && simd_distance(source.position,viewer)>=Float(Self.registrationDistance){continue}
            wanted.insert(source.id)
            if let old=entries[source.id],old.model != model{remove(source.id)}
            if let entry=entries[source.id]{
                let changed = !rawEqual(entry.lastRaw,source)
                let healthChanged = entry.lastRaw.health != source.health
                let damageChanged = entry.lastRaw.damage != source.damage
                let poseChanged=entry.lastRaw.position != source.position || entry.lastRaw.heading != source.heading || entry.lastRaw.pitch != source.pitch || entry.lastRaw.roll != source.roll
                let motionChanged=entry.lastRaw.velocity != source.velocity || entry.lastRaw.angularVelocity != source.angularVelocity
                let relinquished = entry.rig != nil && (source.occupied || source.kept || source.foreignAI ||
                    !source.localSimulation || (entry.source.offlineDamage && !source.offlineDamage))
                entry.source=source
                if source.occupied || source.kept || source.foreignAI || !source.offlineDamage {
                    entry.roadDriver = nil
                    entry.offlineIgnitionOwner = nil
                }
                // Release local simulation before applying the authoritative
                // occupied pose. Demoting afterwards overwrote that target
                // with the old parked position; a stationary remote driver
                // then never supplied another changed packet to correct it.
                if relinquished { entry.hauled=false;demote(entry) }
                if poseChanged || motionChanged || source.occupied {
                    entry.linear=source.velocity.map{V(SwiftRapierWorld.gtaToRapier($0))} ?? .zero
                    entry.angular=source.angularVelocity.map{V(SwiftRapierWorld.gtaToRapier($0))} ?? .zero
                }
                if changed {
                    entry.work=source.work
                    // A pose, working-part or ownership observation does not
                    // acknowledge local damage. Preserve its timers, doors
                    // and tyres until condition changes or authority transfers.
                    if healthChanged || relinquished { entry.health=source.health }
                    if damageChanged || relinquished { entry.damage=source.damage }
                    if let rig=entry.rig {
                        if healthChanged {
                            rig.damage.observeHealth(Double(source.health))
                            if !rig.damage.burning { entry.offlineIgnitionOwner = nil }
                        }
                        if damageChanged {
                            rig.damage.observeAppearance(source.damage)
                            rig.car?.setTyres(rig.damage.wheels);rig.bike?.setTyres(rig.damage.wheels)
                        }
                    } else {
                        let rail=railPose(source,definition:definition)
                        if let rail {
                            entry.railPosition=rail.position
                            if !entry.lastRaw.railSpawn {entry.pose=rail.pose}
                        } else if source.position != entry.lastRaw.position || source.heading != entry.lastRaw.heading ||
                            source.pitch != entry.lastRaw.pitch || source.roll != entry.lastRaw.roll ||
                            source.occupied || source.kept || source.foreignAI {
                            entry.railPosition=nil
                        }
                        if source.localSimulation == entry.lastRaw.localSimulation || poseChanged || motionChanged || source.occupied || source.kept || source.foreignAI {
                            entry.target=rail?.pose ?? Self.pose(source)
                        }
                        entry.floorAligned=rail != nil || installedRail && !source.railSpawn
                    }
                    entry.lastRaw=source
                }
            } else {
                let rail=railPose(source,definition:definition)
                let entry=Entry(source,model:model,definition:definition,pose:rail?.pose ?? Self.pose(source));entries[source.id]=entry;order.append(source.id)
                entry.railPosition=rail?.position
                entry.floorAligned = rail != nil || installedRail && !source.railSpawn
                if source.velocity == nil && !source.railSpawn && !installedRail && !source.kept && !source.occupied && source.pitch==0 && source.roll==0 {
                    // ej initially has no asynchronously loaded model: its
                    // exact fallback probe dimensions are1.6m and.8m.
                    entry.floorAligned=align(&entry.pose,heading:-Double(source.heading),definition:nil)
                    entry.target=entry.pose
                }
                makeKinematic(entry)
            }
        }
        for id in Array(order) where !wanted.contains(id) && entries[id]?.rig == nil{remove(id)}
        update(delta:max(0,delta),near:promoteNear.map{V(SwiftRapierWorld.gtaToRapier($0))},
               viewer:V(SwiftRapierWorld.gtaToRapier(viewer)),now:now)
    }
    private static func pose(_ p:Pose)->Pose3{.init(position:V(SwiftRapierWorld.gtaToRapier(p.position)),rotation:NativeUnattendedVehicle.rotation(heading:Double(p.heading),pitch:Double(p.pitch),roll:Double(p.roll)))}
    /// Original non-derailed trains reconstruct their pose from the rails even
    /// when stopped. Apply that to initial legacy streams only: remote drivers,
    /// browser physics and locally parked trains already supply a body pose.
    private func railPose(_ source:Pose,definition:NativeGroundVehicle.Definition)->(pose:Pose3,position:NativeTrainDynamics.RailPosition)? {
        guard source.railSpawn,!source.occupied,!source.foreignAI,!source.kept,
              let configuration=definition.trainConfiguration,let tracks else{return nil}
        let following=configuration.carriages.compactMap{definitions[String($0)]?.trainConfiguration}
        guard following.count==configuration.carriages.count,
              let rail=NativeTrainDynamics(configuration:configuration,tracks:tracks,
                position:V(SwiftRapierWorld.gtaToRapier(source.position)),heading:-Double(source.heading),following:following) else{return nil}
        return (.init(position:rail.initial.position,rotation:rail.initial.rotation),rail.railPosition)
    }
    private func below(_ at:V,_ distance:Double)->Double?{
        world.raycast(origin:SIMD3<Float>(at),direction:SIMD3(0,-1,0),distance:Float(distance),groups:0xffff0001).map{Double($0.distance)}
    }
    @discardableResult private func align(_ pose:inout Pose3,heading:Double,definition:NativeGroundVehicle.Definition?)->Bool{
        let length=definition.map{max(0.8,0.8*min(-$0.blastMinimum.y,$0.blastMaximum.y))} ?? 1.6
        let width=definition.map{max(0.5,0.8*min(-$0.blastMinimum.x,$0.blastMaximum.x))} ?? 0.8
        let forward=V(-sin(heading),0,-cos(heading)),right=V(cos(heading),0,-sin(heading)),height=pose.position.y+2
        func probe(_ front:Double,_ side:Double)->Double?{
            var point=pose.position+forward*front+right*side;point.y=height
            guard let distance=below(point,4),abs(height-distance-pose.position.y)<=1.5 else{return nil};return height-distance
        }
        guard let front=probe(length,0),let rear=probe(-length,0),let r=probe(0,width),let l=probe(0,-width) else{return false}
        pose.position.y=(front+rear+r+l)/4
        pose.rotation=NativeUnattendedVehicle.rotation(heading:-heading,pitch:atan2(front-rear,2*length),roll:-atan2(r-l,2*width));return true
    }
    private static let registrationDistance = 160.0
    private func update(delta:Double,near:V?,viewer:V,now:Double){
        self.now=now
        for id in order {guard let entry=entries[id] else{continue}
            if entry.rig == nil,entry.rotor>0 {
                entry.rotor=NativeFlightDynamics.stoppedTurning(kind:entry.definition.configuration.kind,amount:entry.rotor,ticks:50*delta)
            }
            if entry.rig == nil {
                if !entry.floorAligned,let rail=railPose(entry.source,definition:entry.definition) {
                    // Track/model pages can arrive after the initial stream.
                    entry.pose=rail.pose;entry.target=rail.pose;entry.railPosition=rail.position;entry.floorAligned=true
                }
                if !entry.floorAligned && entry.source.velocity == nil && !entry.source.railSpawn && !entry.source.kept && !entry.source.occupied && entry.source.pitch==0 && entry.source.roll==0 {
                    // Collision cells can arrive after the first native row.
                    // Retry the same four source probes once geometry exists.
                    entry.floorAligned=align(&entry.target,heading:-Double(entry.source.heading),definition:entry.definition)
                }
                let amount=1-exp(-delta/0.15)
                if simd_distance(entry.pose.position,entry.target.position)>8{entry.pose.position=entry.target.position}
                else{entry.pose.position += (entry.target.position-entry.pose.position)*amount}
                entry.pose.rotation=simd_slerp(entry.pose.rotation,entry.target.rotation,amount)
                if simd_distance(entry.pose.position,entry.target.position)<0.005{entry.pose=entry.target}
            }
            let radius=hypot(entry.definition.length,entry.definition.width)/2
            if entry.rig == nil && entry.health>0 && entry.source.localSimulation && !entry.source.occupied && !entry.source.foreignAI && !entry.source.kept,
               let near,simd_distance(entry.pose.position,near)<radius+6{promote(entry)}
            if let rig=entry.rig,let state=rig.state {
                let slow=simd_length(state.linearVelocity)<0.15
                let far=now-entry.shovedAt>=400 && (near.map{simd_distance(entry.pose.position,$0)>radius+11} ?? true)
                let wreck = entry.health <= 0
                let localBurn = entry.source.offlineDamage && rig.damage.burning
                entry.rest=slow && (far || (wreck && entry.source.offlineDamage)) ? entry.rest+delta:0
                // A nearby driver must still be able to use wheel and hull
                // contacts when the center ray starts at the road surface or
                // a loaded lane is briefly unavailable.
                let residentDriver = entry.roadDriver != nil && !wreck
                    && simd_distance_squared(entry.pose.position,viewer) < Self.registrationDistance * Self.registrationDistance
                let mayPark = !localBurn && !entry.hauled && !residentDriver
                // On foot there is no driven chassis to promote neighbours.
                // The observer and wheel contacts still exist. A single
                // missing centre ray must not park a moving car at the door.
                let outsideViewer = simd_distance(entry.pose.position, viewer) > radius + 11
                let supported = rig.output?.wheels.contains { $0.compression < 1 } == true
                let shouldPark = mayPark && ((!rig.followingRoad && entry.rest > 1.5)
                    || (far && outsideViewer && !supported && below(entry.pose.position,400) == nil))
                if (wreck && !entry.source.offlineDamage) || shouldPark {
                    demote(entry);onMove?(entry.id,packet(entry))
                }else if now-entry.sentAt>100 {
                    entry.sentAt=now;onMove?(entry.id,packet(entry))
                }
            }
        }
    }
    private func makeKinematic(_ entry:Entry){
        removeTrailerSupport(entry)
        guard let body=world.addBody(kind:.kinematicPosition,position:SIMD3<Float>(entry.pose.position),rotation:simd_quatf(vector:SIMD4<Float>(entry.pose.rotation.vector))) else{return}
        entry.body=body;entry.solids=[]
        for shape in entry.definition.chassis {
            let collider:SwiftRapierWorld.ColliderID?
            if shape.kind=="sphere"{collider=world.addSphere(radius:shape.radius,body:body,position:shape.centre,friction:shape.friction,restitution:shape.restitution)}
            else{collider=world.addBox(halfExtents:shape.halfExtents,body:body,position:shape.centre,friction:shape.friction,restitution:shape.restitution)}
            guard let collider else{continue}
            world.setColliderGroups(collider,collision:8454127,solver:entry.definition.configuration.kind=="train" ? 0xffffffff:33554944)
            world.setColliderPiece(collider,piece:Int32(shape.piece));world.setColliderSurface(collider,surface:2,material:63);entry.solids.insert(collider)
        }
        if entry.solids.count != entry.definition.chassis.count{world.removeBody(body);entry.body=nil;entry.solids=[]}
        applyWorkingCollisionPose(entry)
        rebuildColliders()
    }
    private func promote(_ entry:Entry){
        guard entry.rig == nil,entry.source.localSimulation,entry.definition.configuration.kind != "train" else{return}
        if let body=entry.body{world.removeBody(body);entry.body=nil;entry.solids=[]}
        if !beginUnattendedPhysics(entry,linear:entry.linear,angular:entry.angular) { makeKinematic(entry) }
        applyWorkingCollisionPose(entry)
        updateTrailerSupport(entry)
        rebuildColliders()
    }
    /// Success leaves a real body ready to step. The caller publishes the
    /// entry only after any previous simulation owner has released it.
    private func beginUnattendedPhysics(_ entry: Entry, linear: V? = nil, angular: V? = nil) -> Bool {
        guard let rig = NativeUnattendedVehicle(world:world,definition:entry.definition,pose:entry.pose,
            linear:linear,angular:angular,health:Double(entry.health),damage:entry.damage,fallen:entry.fallen,
            rotor:entry.rotor,gearUp:entry.gearUp,waterLevel:{[weak self] in self?.waterLevel?($0)},
            waterWave:{[weak self] in self?.waterWave?($0) ?? .init(height:0,normal:V(0,1,0))}) else { return false }
        rig.restoreWheelSpin(front: entry.frontSpin, rear: entry.rearSpin)
        rig.collisionLighting = { [weak self] collider, triangle in self?.collisionLighting?(collider, triangle) }
        rig.random = random
        entry.rig = rig
        entry.fallen = rig.fallen
        entry.rest = 0
        entry.sentAt = -.infinity
        return true
    }

    private func demote(_ entry:Entry){
        guard let rig=entry.rig else{return}
        removeTrailerSupport(entry)
        if let state=rig.state {
            entry.pose = .init(position:V(state.position),rotation:NativeUnattendedVehicle.quaternion(state.rotation));entry.target=entry.pose
            let retainMotion = !entry.source.localSimulation || entry.source.velocity != nil
            entry.linear=retainMotion ? V(state.linearVelocity):.zero
            entry.angular=retainMotion ? V(state.angularVelocity):.zero
        }
        entry.rotor=rig.rotor;entry.gearUp=rig.gearUp
        entry.frontSpin=rig.frontSpin;entry.rearSpin=rig.rearSpin
        rig.dispose();entry.rig=nil;entry.reference=nil;makeKinematic(entry)
    }
    func beforeStep(delta:Double){
        for id in order {guard let entry=entries[id] else{continue}
            applyWorkingCollisionPose(entry)
            if let rig=entry.rig {
                entry.reference=entry.pose
                rig.flightEnvironment = .init(wind:aircraftWind,missionVehicle:!entry.source.offlineDamage)
                rig.beforeStep(delta:delta,wetness:wetness,held:entry.hauled,roadDriver:entry.roadDriver)
                if let press=entry.press{rig.shove(direction:press.direction,point:press.point,speed:press.speed)}
            }else if let body=entry.body {
                world.setNextKinematicPose(body,position:SIMD3<Float>(entry.pose.position),rotation:simd_quatf(vector:SIMD4<Float>(entry.pose.rotation.vector)))
                world.setBrowserNextKinematicRotation(body,rotation:simd_quatf(vector:SIMD4<Float>(entry.pose.rotation.vector)))
            }
            entry.press=nil
        }
    }
    func afterStep(delta:Double){
        var newWrecks: [(SIMD3<Float>, String?)] = []
        for id in order {guard let entry=entries[id],let rig=entry.rig else{continue}
            let blewUp = rig.afterStep(delta:delta,reference:entry.reference ?? entry.pose,resolveTerminalDamage:entry.source.offlineDamage)
            if blewUp { entry.health = 0 }
            else if entry.health>0 { entry.health=max(1,min(entry.health,Int(floor(rig.damage.health+0.5)))) }
            entry.damage=rig.damage.text()
            if let state=rig.state{entry.pose = .init(position:V(state.position),rotation:NativeUnattendedVehicle.quaternion(state.rotation));entry.target=entry.pose}
            if blewUp {
                newWrecks.append((SwiftRapierWorld.rapierToGTA(SIMD3<Float>(entry.pose.position)), entry.offlineIgnitionOwner))
            }
            if !rig.damage.burning { entry.offlineIgnitionOwner = nil }
            if blewUp { onMove?(entry.id, packet(entry)) }
        }
        for (point, owner) in newWrecks { onOfflineWreck?(point, owner) }
    }

    private func offlineBlast(_ source: Pose, definition: NativeGroundVehicle.Definition, pose: Pose3,
                              centre: V, radius: Double, excluding: Set<SwiftRapierWorld.ColliderID>,
                              visible: (SIMD3<Float>, Set<SwiftRapierWorld.ColliderID>) -> Bool) -> NativeVehicleDamage.Explosion? {
        guard source.offlineDamage, !source.occupied, !source.foreignAI, !source.kept,
              definition.configuration.kind != "train", radius.isFinite, radius > 0 else { return nil }
        let up = pose.rotation.act(V(0, 1, 0))
        let point = pose.position + up * definition.configuration.origin
        let body = NativeVehicleDamage.Body(position: point, right: pose.rotation.act(V(1, 0, 0)),
            forward: pose.rotation.act(V(0, 0, -1)), up: up, move: .zero, turn: .zero)
        guard let effect = NativeVehicleDamage.explosion(body: body, minimum: definition.blastMinimum,
            maximum: definition.blastMaximum, mass: definition.configuration.table.mass,
            centre: centre, radius: min(radius, 9)),
            visible(SwiftRapierWorld.rapierToGTA(SIMD3<Float>(point)), excluding) else { return nil }
        return effect
    }

    func applyOfflineBlast(centre: SIMD3<Float>, radius: Double, owner: String? = nil,
                           visible: (SIMD3<Float>, Set<SwiftRapierWorld.ColliderID>) -> Bool) {
        let blast = V(SwiftRapierWorld.gtaToRapier(centre))
        for id in order {
            guard let entry = entries[id], entry.health > 0, entry.bodyID != nil,
                  let effect = offlineBlast(entry.source, definition: entry.definition, pose: entry.pose,
                    centre: blast, radius: radius, excluding: entry.colliderIDs, visible: visible) else { continue }
            if entry.rig == nil { promote(entry) }
            applyOfflineBlast(effect, to: entry, owner: owner)
        }
    }

    private func applyOfflineBlast(_ effect: NativeVehicleDamage.Explosion, to entry: Entry, owner: String?) {
        guard let rig = entry.rig else { return }
        let burning = rig.damage.burning
        rig.applyBlast(effect)
        // The hit that starts the current engine fire supplies its owner.
        // Further damage to an already burning hull cannot replace that cause.
        if !burning && rig.damage.burning { entry.offlineIgnitionOwner = owner }
        entry.shovedAt = now
        entry.rest = 0
    }

    @discardableResult
    func applyOfflineGunfire(id: String, hull: Double, tyres: Set<Int>, owner: String) -> Bool {
        guard let entry = entries[id], entry.health > 0, entry.bodyID != nil,
              entry.source.offlineDamage, !entry.source.occupied, !entry.source.foreignAI, !entry.source.kept,
              entry.definition.configuration.kind != "train", Self.validGunfire(hull: hull, tyres: tyres) else { return false }
        if entry.rig == nil { promote(entry) }
        guard applyOfflineGunfire(to: entry, hull: hull, tyres: tyres, owner: owner) else { return false }
        onMove?(id, packet(entry))
        return true
    }

    private static func validGunfire(hull: Double, tyres: Set<Int>) -> Bool {
        hull.isFinite && hull >= 0 && tyres.allSatisfy { (0...3).contains($0) } && (hull > 0 || !tyres.isEmpty)
    }

    private func applyOfflineGunfire(to entry: Entry, hull: Double, tyres: Set<Int>, owner: String) -> Bool {
        guard let damage = entry.rig?.damage else { return false }
        let burning = damage.burning
        let oldHealth = damage.health
        if hull > 0 { damage.inflictOfflineBullet(hull,kind:entry.definition.configuration.kind) }
        var punctured = false
        for tyre in tyres.sorted() {
            if damage.burst(tyre) { punctured = true }
        }
        guard damage.health != oldHealth || punctured else { return false }
        if !burning && damage.burning { entry.offlineIgnitionOwner = owner }
        // Boarding may take the snapshot before the next physics step.
        entry.health = max(1, min(entry.health, Int(damage.health.rounded())))
        entry.damage = damage.text()
        entry.shovedAt = now
        entry.rest = 0
        return true
    }

    /// Stage the new chassis and publish it only once the road owner releases its generation.
    func displaceOfflineTraffic(_ source: Pose, wheelPhase: Double, colliders: Set<SwiftRapierWorld.ColliderID>,
                                transition: OfflineTrafficTransition,
                                roadDriver: NativeUnattendedVehicle.RoadDriver? = nil,
                                releaseTraffic: () -> Bool) -> Bool {
        let model = String(source.code.prefix { $0 != "." })
        guard source.offlineDamage, !source.occupied, !source.foreignAI, !source.kept,
              entries[source.id] == nil, source.health > 0, !colliders.isEmpty, wheelPhase.isFinite,
              let definition = definitions[model] else { return false }
        let pose: Pose3, linear: V, angular: V
        let blast: (effect: NativeVehicleDamage.Explosion, owner: String?)?
        var gunfire: (hull: Double, tyres: Set<Int>, owner: String)? = nil
        switch transition {
        case let .blast(velocity, yawRate, centre, radius, owner, visible):
            pose = Self.pose(source)
            linear = V(SwiftRapierWorld.gtaToRapier(velocity))
            angular = V(0, yawRate, 0)
            guard let effect = offlineBlast(source, definition: definition, pose: pose,
                centre: V(SwiftRapierWorld.gtaToRapier(centre)), radius: radius,
                excluding: colliders, visible: visible) else { return false }
            blast = (effect, owner)
        case .collision(let state):
            pose = .init(position: V(state.position), rotation: NativeUnattendedVehicle.quaternion(state.rotation))
            linear = V(state.linearVelocity)
            angular = V(state.angularVelocity)
            blast = nil
        case let .gunfire(velocity, yawRate, hull, tyres, owner):
            guard definition.configuration.kind != "train", Self.validGunfire(hull: hull, tyres: tyres) else { return false }
            pose = Self.pose(source)
            linear = V(SwiftRapierWorld.gtaToRapier(velocity))
            angular = V(0, yawRate, 0)
            blast = nil
            gunfire = (hull, tyres, owner)
        case let .driverHit(velocity, yawRate):
            pose = Self.pose(source)
            linear = V(SwiftRapierWorld.gtaToRapier(velocity))
            angular = V(0, yawRate, 0)
            blast = nil
        case .parkedPatrol, .stoppedForEntry:
            pose = Self.pose(source)
            linear = .zero
            angular = .zero
            blast = nil
        }
        guard [pose.position.x, pose.position.y, pose.position.z, linear.x, linear.y, linear.z,
               angular.x, angular.y, angular.z, pose.rotation.real, pose.rotation.imag.x,
               pose.rotation.imag.y, pose.rotation.imag.z].allSatisfy(\.isFinite) else { return false }

        let entry = Entry(source, model: model, definition: definition, pose: pose)
        entry.roadDriver = roadDriver
        entry.floorAligned = true
        entry.frontSpin = wheelPhase * 0.36 / (definition.bikeConfiguration?.front.radius ?? 0.36)
        entry.rearSpin = wheelPhase * 0.36 / (definition.bikeConfiguration?.rear.radius ?? 0.36)
        guard beginUnattendedPhysics(entry, linear: linear, angular: angular) else { return false }
        if let gunfire, !applyOfflineGunfire(to: entry, hull: gunfire.hull, tyres: gunfire.tyres, owner: gunfire.owner) {
            entry.rig?.dispose()
            return false
        }
        guard releaseTraffic() else { entry.rig?.dispose(); return false }
        entries[source.id] = entry
        order.append(source.id)
        if let blast { applyOfflineBlast(blast.effect, to: entry, owner: blast.owner) }
        else { entry.shovedAt = now }
        applyWorkingCollisionPose(entry)
        updateTrailerSupport(entry)
        rebuildColliders()
        return true
    }

    func releaseDoor(_ id: String, part: Int, amount: Double) {
        guard let entry = entries[id], entry.source.offlineDamage, let damage = entry.rig?.damage,
              damage.doors.indices.contains(part) else { return }
        damage.letGo(part, angle: damage.doors[part].open * amount)
    }

    func claimOfflineDamage(id: String) { entries[id]?.source.offlineDamage = true }
    func releaseOfflineDriver(id: String) { entries[id]?.roadDriver = nil }
    func offlineDriverDiagnostics(id: String) -> (attached: Bool, wheels: Int)? {
        guard let entry = entries[id], entry.source.offlineDamage else { return nil }
        return (entry.roadDriver != nil, entry.rig?.output?.wheels.filter { $0.compression < 1 }.count ?? 0)
    }
    func shove(body:SwiftRapierWorld.BodyID,direction:SIMD2<Double>,point:V,speed:Double){
        guard let entry=order.compactMap({entries[$0]}).first(where:{$0.bodyID==body}),entry.health>0,
              entry.source.localSimulation,!entry.source.occupied,!entry.source.foreignAI,!entry.source.kept,entry.definition.configuration.kind != "train" else{return}
        if entry.rig == nil{promote(entry)}
        guard entry.rig != nil else{return}
        entry.press=(direction,point,speed);entry.shovedAt=now;entry.rest=0
    }
    func take(_ id:String)->Snapshot? {
        guard let entry=entries[id] else{return nil}
        let e=NativeUnattendedVehicle.euler(entry.pose.rotation)
        if entry.definition.configuration.kind=="bike" && (abs(e.pitch)>0.5 || abs(e.roll)>0.5) {
            entry.pose.rotation=NativeUnattendedVehicle.rotation(heading:-e.heading,pitch:0,roll:0);entry.pose.position.y += 0.3
        }
        let result=snapshot(id);remove(id);return result
    }
    func park(_ source:Pose,physicalPose:Pose3?=nil,linear:V = .zero,angular:V = .zero,rotor:Double=0,gearUp:Bool=false,wheelSpin:SIMD2<Double> = .zero,
              railPosition:NativeTrainDynamics.RailPosition?=nil) {
        remove(source.id)
        let model=String(source.code.split(separator:".").first ?? "")
        guard let definition=definitions[model] else{return}
        let entry=Entry(source,model:model,definition:definition,pose:physicalPose ?? Self.pose(source))
        entry.rotor=rotor;entry.gearUp=gearUp
        entry.railPosition=railPosition
        entry.frontSpin=wheelSpin.x.isFinite ? wheelSpin.x:0
        entry.rearSpin=wheelSpin.y.isFinite ? wheelSpin.y:0
        entry.floorAligned=true;entries[source.id]=entry;order.append(source.id)
        entry.linear=linear;entry.angular=angular
        if definition.configuration.kind=="train" || !source.localSimulation{makeKinematic(entry)}
        else {
            if !beginUnattendedPhysics(entry, linear: linear, angular: angular) { makeKinematic(entry) }
            applyWorkingCollisionPose(entry)
            updateTrailerSupport(entry)
            rebuildColliders()
        }
    }
    func bodyID(_ id:String)->SwiftRapierWorld.BodyID?{entries[id]?.bodyID}
    /// A solver replacement can retain an entity; despawn/recreate cannot.
    /// Weak exact-entry identity prevents a reused string ID inheriting tasks.
    func bodyResolver(for body:SwiftRapierWorld.BodyID)->(()->SwiftRapierWorld.BodyID?)? {
        guard let entry=order.compactMap({entries[$0]}).first(where:{$0.bodyID==body})else{return nil}
        return {[weak self,weak entry]in
            guard let self,let entry,self.entries[entry.id] === entry,
                  let current=entry.bodyID,self.world.bodyState(current) != nil else{return nil}
            return current
        }
    }
    func colliderIDs(_ id:String)->Set<SwiftRapierWorld.ColliderID>{entries[id]?.colliderIDs ?? []}
    func bodyState(_ id:String)->SwiftRapierWorld.BodyState?{entries[id]?.bodyID.flatMap{world.bodyState($0)}}
    func supportFrames(configurations:[String:NativeGroundVehicle.CouplingDefinition])->[NativeGroundVehicle.SupportFrame] {
        order.compactMap { id in
            guard let entry=entries[id],let body=entry.bodyID,world.bodyState(body) != nil else{return nil}
            // Body queries retain Rapier's Float state. The archived ride's
            // entry is the live visual pose, also used to draw the vehicle.
            return .init(id:id,model:entry.model,body:body,position:entry.pose.position,rotation:entry.pose.rotation,
                origin:entry.definition.configuration.origin,kind:entry.definition.configuration.kind,work:Double(entry.work),configuration:configurations[entry.model])
        }
    }
    /// Confirmed coupling pins the actual solver; distance/rest must not turn
    /// one end of a live joint into a replacement kinematic body.
    @discardableResult func haul(_ id:String,towingBody:SwiftRapierWorld.BodyID?=nil)->Bool {
        guard let entry=entries[id],entry.health>0,entry.source.localSimulation,!entry.source.occupied,!entry.source.foreignAI,!entry.source.kept,
              entry.definition.configuration.kind != "train" else{return false}
        // The archived haul transition creates a fresh solver at the current
        // parked pose, with zero initial velocities and no support sphere.
        // Releasing that held solver below preserves its acquired momentum.
        if let rig=entry.rig {
            if let state=rig.state{entry.pose = .init(position:V(state.position),rotation:NativeUnattendedVehicle.quaternion(state.rotation));entry.target=entry.pose}
            entry.rotor=rig.rotor;entry.gearUp=rig.gearUp
            removeTrailerSupport(entry);rig.dispose();entry.rig=nil;entry.reference=nil
        }
        entry.hauled=true;promote(entry)
        guard entry.rig != nil else{entry.hauled=false;return false}
        entry.rig?.towingBody=towingBody
        entry.rest=0;rebuildColliders();return true
    }
    func unhaul(_ id:String) {
        guard let entry=entries[id],entry.hauled else{return}
        entry.rig?.towingBody=nil
        entry.hauled=false;entry.rest=0
        updateTrailerSupport(entry);rebuildColliders()
        // Retain the current body/velocities; ordinary unattended rest rules
        // resume on subsequent steps. The release is sent without a stop pose.
        onMove?(id,packet(entry))
    }
    func couplingVehicle(_ id:String,definitions:[String:NativeGroundVehicle.CouplingDefinition])->NativeGroundVehicle.CouplingVehicle? {
        guard let entry=entries[id],let configuration=definitions[entry.model] else{return nil}
        let pose=entry.bodyID.flatMap{world.bodyState($0)}.map{Pose3(position:V($0.position),rotation:NativeUnattendedVehicle.quaternion($0.rotation))} ?? entry.pose
        return .init(id:id,body:entry.bodyID,configuration:configuration,pose:pose,health:entry.health,
            occupied:entry.source.occupied,claimed:entry.source.foreignAI || entry.source.kept,dynamic:entry.rig != nil,hauled:entry.hauled)
    }
    func couplingVehicles(definitions:[String:NativeGroundVehicle.CouplingDefinition])->[NativeGroundVehicle.CouplingVehicle] {
        order.compactMap{couplingVehicle($0,definitions:definitions)}
    }
    func snapshot(_ id:String)->Snapshot?{
        guard let entry=entries[id] else{return nil}
        let e=NativeUnattendedVehicle.euler(entry.pose.rotation),output=entry.rig?.output
        var offsets=[Double](repeating:0,count:4)
        for wheel in output?.wheels ?? [] where offsets.indices.contains(wheel.index){offsets[wheel.index]=wheel.offset}
        let bodyState=entry.bodyID.flatMap{world.bodyState($0)}
        let velocity:SIMD3<Float>=bodyState.map{SwiftRapierWorld.rapierToGTA($0.linearVelocity)} ?? .zero
        let angular:SIMD3<Float>=bodyState.map{SwiftRapierWorld.rapierToGTA($0.angularVelocity)} ?? .zero
        let lightSamples:[UInt8?]=output?.wheels.map{$0.lighting} ?? []
        return Snapshot(physicalPose:entry.pose,position:SwiftRapierWorld.rapierToGTA(SIMD3<Float>(entry.pose.position)),heading:Float(-e.heading),pitch:Float(e.pitch),roll:Float(-e.roll),
            transform:NativeGroundVehicle.transform(position:entry.pose.position,rotation:entry.pose.rotation,origin:entry.definition.configuration.origin),
            health:entry.health,damage:entry.damage,work:entry.work,dynamic:entry.rig != nil,frontSpin:entry.rig?.frontSpin ?? entry.frontSpin,rearSpin:entry.rig?.rearSpin ?? entry.rearSpin,offsets:offsets,
            rotor:entry.rig?.rotor ?? entry.rotor,gearUp:entry.rig?.gearUp ?? entry.gearUp,
            burning:entry.rig?.damage.burning,velocity:velocity,angularVelocity:angular,
            railPosition:entry.railPosition,followingRoad:entry.rig?.followingRoad == true,
            collisionLightingSamples:lightSamples)
    }
    func movePacket(_ id:String)->[String:Any]? {
        guard let entry=entries[id] else{return nil}
        let current=entry.bodyID.flatMap{world.bodyState($0)}.map{Pose3(position:V($0.position),rotation:NativeUnattendedVehicle.quaternion($0.rotation))}
        return packet(entry,pose:current)
    }
    private func packet(_ entry:Entry,pose:Pose3?=nil)->[String:Any]{
        func round(_ n:Double,_ scale:Double)->Double{floor(n*scale+0.5)/scale}
        let physical=pose ?? entry.pose,e=NativeUnattendedVehicle.euler(physical.rotation),p=physical.position
        return ["x":round(p.x,100),"y":round(-p.z,100),"z":round(p.y,100),"h":round(e.heading,1000),"p":round(e.pitch,1000),"r":round(e.roll,1000),"hp":entry.health,"d":entry.damage,"w":entry.work]
    }
    private func rebuildColliders(){
        colliders=[];rhinos=[]
        for entry in entries.values{colliders.formUnion(entry.colliderIDs);if entry.model=="432"{rhinos.formUnion(entry.colliderIDs)}}
        onCollidersChanged?()
    }
    @discardableResult func remove(_ id:String)->Bool {
        guard let entry=entries.removeValue(forKey:id) else{return false}
        removeTrailerSupport(entry)
        if let rig=entry.rig{rig.dispose()}else if let body=entry.body{world.removeBody(body)}
        order.removeAll{$0==id};rebuildColliders()
        return true
    }
}
