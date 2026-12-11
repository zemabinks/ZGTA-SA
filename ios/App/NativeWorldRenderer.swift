import Foundation
import MetalKit
import simd
import CryptoKit
import OSLog

enum NativeInstalledPlayerMode {
    case offline, classicMultiplayer, hostedMultiplayer

    init(offline: Bool, legacySAMP: Bool) {
        if offline { self = .offline }
        else { self = legacySAMP ? .classicMultiplayer : .hostedMultiplayer }
    }

    var usesClassicMovement: Bool { self != .hostedMultiplayer }
}

/// Renders the locally hosted WRL2 world directly with Metal. Game meshes and
/// texture atlases stay on the Mac; the app fetches only visible cells.
final class NativeWorldRenderer: NSObject, MTKViewDelegate {
    private struct Uniforms {
        var viewProjection: simd_float4x4
        var settings: SIMD4<Float>
        var fogColor = SIMD4<Float>(0.54, 0.70, 0.81, 1)
        var fogSettings = SIMD4<Float>(1000, 2500, 0, 0)
        var tintColor = SIMD4<Float>(1,1,1,1)
    }
    private struct AtmosphereUniforms {
        var matrix: simd_float4x4
        var atlas: SIMD4<Float>
    }
    private struct DomeUniforms {
        var inverseMatrix: simd_float4x4
        var eye: SIMD4<Float>
        var forward: SIMD4<Float>
        var high: SIMD4<Float>
        var low: SIMD4<Float>
        var below: SIMD4<Float>
        var settings: SIMD4<Float>
    }
    private struct WaterUniforms {
        var matrix: simd_float4x4
        var eye: SIMD4<Float>
        var tint: SIMD4<Float>
        var alphas: SIMD4<Float>
        var shifts: SIMD4<Float>
        var waves: SIMD4<Float>
        var fogColor: SIMD4<Float>
        var fog: SIMD4<Float>
        var net: SIMD4<Float>
        var alongX0: SIMD4<Float>
        var alongX1: SIMD4<Float>
        var alongY0: SIMD4<Float>
        var alongY1: SIMD4<Float>
    }

    private struct Mesh {
        let vertices: MTLBuffer
        let indices: MTLBuffer
        let indexCount: Int
        let atlas: MTLTexture
    }
    private struct TransparentVehicleDraw {
        let mesh:Mesh,part:NativeVehicleRig.Draw,uniforms:Uniforms
        let pipeline:MTLRenderPipelineState
        let painted:Bool,depth:Float
        var bindTextures:((MTLRenderCommandEncoder)->Bool)?=nil
    }
    private struct TransparentWorldDraw {
        let mesh:Mesh,range:NativeWorldDrawPlan.Range,uniforms:Uniforms
        let native:NativeWorldSharpTextures?,depth:Float
    }
    private var deferredWorldSurfaces:[TransparentWorldDraw]=[]
    // Nil keeps the standalone actor encoder's existing behavior. A scene
    // frame captures packets so world glass can participate in the same order.
    private var deferredVehicleSurfaces:[TransparentVehicleDraw]?
    private struct ActorPart: Decodable {
        let name: String
        let start: Int
        let count: Int
        let wheel: String?
        let pivot: [Float]
    }
    private struct ActorParts: Decodable {
        let parts: [ActorPart]
        let driverSeat: [Float]?
        let driverDoor: [Float]?
    }
    private struct CameraVehicleDefinition: Decodable {
        struct Bounds: Decodable {
            struct Box: Decodable { let min: [Float];let max: [Float] }
            let maxX: Float;let minY: Float;let maxZ: Float;let box: Box?
        }
        let kind: String;let origin: Float;let bounds: Bounds;let driverEye: [Float]?
    }
    private struct CameraVehicleDocument: Decodable { let models: [String:CameraVehicleDefinition] }

    private struct VehicleHandling {
        let maxVelocity: Float
        let acceleration: Float
        let brakes: Float
        let lock: Float
        let traction: Float
        let drag: Float
        let flags: Int

        init?(row: [Any]) {
            guard row.count > 23,
                  let maxVelocity = (row[0] as? NSNumber)?.floatValue,
                  let acceleration = (row[1] as? NSNumber)?.floatValue,
                  let brakes = (row[2] as? NSNumber)?.floatValue,
                  let lock = (row[3] as? NSNumber)?.floatValue,
                  let traction = (row[4] as? NSNumber)?.floatValue,
                  let drag = (row[8] as? NSNumber)?.floatValue,
                  let flags = (row[23] as? NSNumber)?.intValue else { return nil }
            self.maxVelocity = maxVelocity
            self.acceleration = acceleration
            self.brakes = brakes
            self.lock = lock
            self.traction = traction
            self.drag = drag
            self.flags = flags
        }

        // The archived client's 23895 module derives its wheel-speed limit
        // from these handling rows. Convert its normalized limit to m/s.
        var roadTopSpeed: Float {
            let drive = 0.00016 * acceleration
            let threshold = drive / 6
            var speed = maxVelocity * 0.00555556
            while speed > 0 {
                speed -= 0.01
                if drag >= 0.01 {
                    if speed * speed * (drag / 2) / 1000 <= threshold { break }
                } else if -(1 / (speed * speed * drag + 1) - 1) * speed <= threshold {
                    break
                }
            }
            let limit = max(0, speed)
            let normalized = flags & 0x1000000 != 0 ? limit : limit * 1.2
            return max(5, normalized * 50)
        }
    }

    let view: MTKView
    private let device: MTLDevice
    private let queue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState
    private let worldPipeline: MTLRenderPipelineState
    private let worldSharpPipeline: MTLRenderPipelineState?
    private let worldSurfacePipelines:[String:MTLRenderPipelineState]
    private let vehiclePipeline: MTLRenderPipelineState?
    private let vehiclePaintPipeline: MTLRenderPipelineState?
    private let vehicleNativePipeline: MTLRenderPipelineState?
    private let vehicleMaskPipeline:MTLRenderPipelineState?
    private let animatedPipeline: MTLRenderPipelineState
    private let skeletalPipeline: MTLRenderPipelineState?
    // Same ordinary vertex/appearance states; only the explicit atlas layout differs.
    private let pedAtlasPipeline:MTLRenderPipelineState?
    private let pedAtlasAnimatedPipeline:MTLRenderPipelineState?
    private let pedAtlasSkeletalPipeline:MTLRenderPipelineState?
    private let pedNativePipeline:MTLRenderPipelineState?
    private let pedNativeAnimatedPipeline:MTLRenderPipelineState?
    private let pedNativeSkeletalPipeline:MTLRenderPipelineState?
    private struct PedAtlasGPU {
        let family:String,source:String,layout:MTLBuffer,textureBytes:Int
        let native:NativePedTextureArrays?
        init(family:String,source:String,layout:MTLBuffer,textureBytes:Int,native:NativePedTextureArrays?=nil) {
            self.family=family;self.source=source;self.layout=layout;self.textureBytes=textureBytes;self.native=native
        }
    }
    private var pedAtlasFamilies:[String:String]=[:]
    private var pedAtlasV2Names=Set<String>()
    private var pedAtlasGPU:[String:PedAtlasGPU]=[:]
    private struct PedAtlasLoad {let token:UUID;var request:NativePedAtlasLoader.Request?}
    private var pedAtlasLoads:[String:PedAtlasLoad]=[:]
    private var pedAtlasAdmission:[String:UUID]=[:]
    private var pedAtlasDemand=Set<String>(),pedAtlasErrors=Set<String>()
    private let pedAtlasLoader=NativePedAtlasLoader()
    private var pedAtlasSource:String?

    private let skyPipeline: MTLRenderPipelineState?
    private let sceneColourRenderer: NativeSceneColourRenderer?
    private var sceneColourState=NativeWorldEnvironment.SceneColourState()
    private let atmospherePipelines: [String: MTLRenderPipelineState]
    private let waterPipeline: MTLRenderPipelineState?
    private let skyDepth: MTLDepthStencilState
    private let depth: MTLDepthStencilState
    private let markerDepth: MTLDepthStencilState
    private let weaponFlashPipeline:MTLRenderPipelineState?
    private let weaponFlashDepth:MTLDepthStencilState
    private let weaponFlashes=NativeWeaponFlash()
    private var weaponFlashMeshes:[String:Mesh]=[:]
    private struct WeaponFlashLoad {
        let token:UUID
        var completed=Set<String>(),data:[String:Data]=[:],tasks:[NativeResourceTask]=[]
    }
    private var weaponFlashLoads:[String:WeaponFlashLoad]=[:]
    private var weaponFlashSource:String?,weaponFlashMissing=Set<String>()
    private let textureLoader: MTKTextureLoader
    private var meshes: [String: Mesh] = [:]
    private struct WorldSharpBase {let layers:Int,mapping:[UInt16],source:String;let indices:Int,center:SIMD3<Float>}
    private var worldSharpBase:[String:WorldSharpBase]=[:]
    private var worldSharpManifest:NativeWorldSharpManifest?,worldSharpSource:String?
    private var worldSharpIndexTask:NativeResourceTask?,worldSharpTicket:NativeWorldSharpTicket?
    private var worldSharpName:String?,worldSharpGPU:NativeWorldSharpTextures?
    private var worldSharpRetry:[String:Date]=[:]
    private var worldSharpIndexReady=false,worldSharpIndexRetry=Date.distantPast
    private let worldSharpLoader=NativeWorldSharpLoader()
    let legacyObjects=NativeSAMPObjects.Store()
    private(set) var legacyCustomObjectsEncoded = Set<Int32>()
    private(set) var legacyStockObjectsEncoded = Set<Int32>()
    private(set) var legacyCustomSkinsEncoded = Set<Int>()
    private let recordIsolatedDrawing = ProcessInfo.processInfo.arguments.contains("--isolated-original-disc-test")
    var legacyVirtualWorld:Int32=0
    var legacyLocalPlayerID:UInt16? {
        didSet {
            guard legacyLocalPlayerID != oldValue else{return}
            // A new connection identity retires the previous fighting task;
            // ordinary in-session style RPCs still preserve an accepted hit.
            meleeStyles.reset();meleeInput.cancel();footAnimator?.cancelMeleeInput();footLocomotion.cancelFightingMovement()
        }
    }
    private var legacyModelPipelines:NativeRenderWareModel.Pipelines?
    private struct HostedSceneryDraw {
        let name: String
        let point: SIMD3<Float>
        let matrix: simd_float4x4
        let model: NativeRenderWareModel.Uploaded
    }
    private var hostedScenery: [HostedSceneryDraw] = []
    private(set) var submittedHostedScenery = Set<String>()
    private var legacyPedPipelines:NativeRenderWarePedModel.Pipelines?
    private var legacyModels:[Int32:NativeRenderWareModel.Uploaded]=[:]
    private var legacyPedModels:[String:NativeRenderWarePedModel.Uploaded]=[:]
    private var stockPedRuntime:NativeStockPedRuntime<NativeRenderWarePedModel.Uploaded>?
    private var stockPedIDs:[String:Int32]=[:]
    private var stockPedCatalogueSHA:String?
    private var stockPedErrors=Set<Int32>()
    private var stockPedDrawn=Set<Int32>()
    private let stockPedLogger=Logger(subsystem:"com.zema.zgtasa",category:"StockPed")
    #if DEBUG
    private var trafficVehicleDrawn=Set<String>()
    #endif
    private var fixedCJ:NativeCJRuntimeModel?
    private var fixedCJObserver:UUID?
    private var legacyPedStyles:[String:String]=[:]
    private var legacyModelDefinitions:[Int32:NativeSAMPArtwork.Model]=[:]
    private var legacyModelCosts:[Int32:Int]=[:]
    private var legacyModelBytes=0
    private var legacyAssetEpoch:UInt64=0
    private var legacyStockCatalog:NativeSAMPStockModels?
    private var legacyStockSource:String?
    private var legacyInstalledStockSection: ObjectIdentifier?
    private var legacyInstalledStockWork = Set<UUID>()
    private var legacyStockCollisionCatalog:NativeSAMPStockCollisionCatalog?
    private var legacyStockManifestSHA256:String?
    private var legacyStockLoader:NativeSAMPStockAssetLoader?
    private var legacyStockModels=Set<Int32>()
    private enum LegacyStockCollisionKind:String {case authored,authoredEmpty,inventoryAbsent}
    private var legacyStockCollisionKinds:[Int32:LegacyStockCollisionKind]=[:]
    private var legacyStockReferences=Set<Int32>()
    private var legacyStockLoads:[Int32:(token:UUID,request:UUID?)]=[:]
    private var legacyStockRetries:[Int32:Double]=[:]
    private var legacyStockUse:[Int32:Double]=[:]
    private var legacyStockPumping=false
    private var legacyStockMetadataEpoch:UInt64=0
    private var legacyStockMetadataPending=0
    private var legacyStockMetadataRetryAfter=0.0
    private var legacyStockMetadataTasks:[UUID:LegacyStockMetadataTransfer]=[:]
    private let legacyImportQueue=DispatchQueue(label:"ZGTA.RenderWare.import",qos:.userInitiated)
    private var legacyMissingObjects=Set<Int32>()
    private var legacyMaterialOwner:NativeSAMPObjectMaterials.Owner?
    private var legacyExactTextures:[NativeSAMPObjectMaterials.TextureRequest:NativeSAMPObjectMaterials.Texture]=[:]
    private var legacyTextureSources:[NativeSAMPObjectMaterials.TextureRequest:UInt32]=[:]
    private var legacyTextureConflicts=Set<NativeSAMPObjectMaterials.TextureRequest>()
    private var legacyTextureLoads=Set<NativeSAMPObjectMaterials.TextureRequest>()
    private var legacyTextureTokens:[NativeSAMPObjectMaterials.TextureRequest:UUID]=[:]
    private var legacyTextureTasks:[NativeSAMPObjectMaterials.TextureRequest:NativeResourceTask]=[:]
    private var legacyArtworkTextureBindings:[Int32:[NativeSAMPObjectMaterials.TextureRequest:(crc:UInt32,texture:NativeSAMPObjectMaterials.Texture)]]=[:]
    private var legacyTextureRetries:[NativeSAMPObjectMaterials.TextureRequest:Double]=[:]
    private var legacyExternalTextureBytes:[NativeSAMPObjectMaterials.TextureRequest:Int]=[:]
    private var legacyTextureUse:[NativeSAMPObjectMaterials.TextureRequest:Double]=[:]
    private var legacyMaterialErrors=Set<String>()
    private var legacyCollisionModels:[Int32:[NativeRenderWareCollision.Model]]=[:]
    private lazy var legacyCollisionWorld=groundVehicle.flatMap{try?NativeRenderWareCollisionWorld(world:$0.world)}
    private var legacyCollisionHandles:[UInt16:[NativeRenderWareCollisionWorld.Handle]]=[:]
    private var legacyCollisionKinds:[UInt16:Int32]=[:]
    private var legacyObjectCreatedAt: [UInt16: Double] = [:]
    private var legacyCollisionSerial:UInt64=1
    private var legacySpectatorAccumulator=0.0
    private var legacyObjectClock=NativeSAMPObjectSimulationClock()
    private enum LegacyImportPlan {
        case object(NativeRenderWareModel.Plan),pedestrian(NativeRenderWarePedModel.Plan)
        var resources:NativeRenderWareModel.Plan{switch self{case .object(let plan):return plan;case .pedestrian(let plan):return plan.model}}
    }
    private struct LegacyPreparedImport {
        let drawing:LegacyImportPlan
        let collision:[NativeRenderWareCollision.Model]
    }
    private var actorMeshes: [String: Mesh] = [:]
    private var actorParts: [String: [ActorPart]] = [:]
    private var vehicleRigs:[String:NativeVehicleRig] = [:]
    private var vehicleRigMeshes:[String:Mesh] = [:]
    private var vehicleTextures:[String:NativeVehicleTextures] = [:]
    private var vehicleWaterMasks:[String:[(Int,Mesh)]] = [:]
    private var vehicleRigStates:[String:NativeVehicleRig.State] = [:]
    private var vehicleRigTimes:[String:Double] = [:]
    private var vehicleThermalStates:[String:NativeVehicleThermalEffects.State] = [:]
    private var vehicleThermalHot:[String:(position:SIMD3<Double>,time:Double)] = [:]
    private var vehicleRigSpins:[String:SIMD2<Double>] = [:]
    private var vehicleSeats: [String: SIMD3<Float>] = [:]
    private var pedestrianAnchors: [String: [String: [Float]]] = [:]
    private var seating: NativeVehicleSeating?
    private lazy var character = groundVehicle.flatMap { NativeCharacterController(world: $0.world) }
    private lazy var supportScene=groundVehicle.map{NativeVehicleSupportScene(world:$0.world)}
    private lazy var movingSupport=supportScene.map{NativeMovingSupport(scene:$0)}
    private var characterActive = false
    private var pendingNativeJump: Double = 0
    private let swimController = NativeSwimController()
    private var selfhostBreathConnection: String?
    private let personalFlight=NativePersonalFlightController()
    private(set) var hasParachute=false
    var personalFlightDown=false
    var personalFlightBrake=false
    func updateJetpackSteering(gamepadActive: Bool, cameraActive: Bool, targeting: Bool) {
        personalFlight.updateJetpackSteering(gamepadActive: gamepadActive, cameraActive: cameraActive, targeting: targeting)
    }
    private var pendingParachuteOpen=false
    var wearingJetpack:Bool {personalFlight.worn}
    var canDropJetpack:Bool {
        personalFlight.worn && !personalFlight.on && !driving && climb==nil && health>0 &&
            (character?.state.grounded ?? (verticalSpeed==0))
    }
    var hasInstalledJetpack: Bool { installedOffline && installedSection?.hasJetpack == true }
    private struct DroppedJetpack {
        let point: SIMD3<Float>
        let area: Int
        let room: String?
        let expires: Double
        var awaitingSeparation: Bool
    }
    private var droppedJetpacks: [DroppedJetpack] = []
    private var canEquipInstalledJetpack: Bool {
        hasInstalledJetpack && health > 0 && !driving && !swimming && climb == nil && !personalFlight.chuting
    }
    func equipInstalledJetpack() -> Bool {
        guard canEquipInstalledJetpack else { return false }
        setFlightGear(parachute: hasParachute, jetpack: true)
        return true
    }
    var canDropInstalledJetpack: Bool {
        hasInstalledJetpack && canDropJetpack && installedWalkGrounded && !swimming && footLocomotion.requestedMovementRatio == 0
    }
    func dropInstalledJetpack() {
        guard canDropInstalledJetpack, let collision = installedSectionCollision, let character else { return }
        let origin = installedPickupPosition
        let excluded: Set<UInt64> = [character.queries.walker, character.queries.probe]
        var point = origin + SIMD3<Float>(0, 0, 0.4)
        // The original looks for nearby reachable ground; keep the pack at
        // the player if all of the surrounding positions are obstructed.
        for _ in 0..<32 {
            let angle = Float(Int.random(in: 0..<256)) * (.pi / 128)
            let probe = position + SIMD3<Float>(1.5 * sin(angle), 1.5 * cos(angle), 0)
            guard let floor = collision.support(near: probe, above: 1, below: 3, excluding: excluded) else { continue }
            let candidate = floor + SIMD3<Float>(0, 0, 0.5)
            guard hasClearShot(from: origin + SIMD3<Float>(0, 0, 0.3), to: candidate) else { continue }
            point = candidate
            break
        }
        let now = installedWeaponPickupTime
        droppedJetpacks.removeAll { now > $0.expires }
        if droppedJetpacks.count >= 620 { droppedJetpacks.removeFirst() }
        droppedJetpacks.append(.init(point: point, area: installedGameplayArea, room: installedSection?.activeRoom,
                                     expires: now + 120, awaitingSeparation: touchesInstalledPickup(point)))
        setFlightGear(parachute: hasParachute, jetpack: false)
    }
    func updateInstalledDroppedJetpacks() {
        guard installedOffline, !droppedJetpacks.isEmpty else { return }
        let now = installedWeaponPickupTime
        droppedJetpacks.removeAll { now > $0.expires }
        for index in droppedJetpacks.indices {
            let pack = droppedJetpacks[index]
            guard pack.area == installedGameplayArea, pack.room == installedSection?.activeRoom else { continue }
            if !touchesInstalledPickup(pack.point) {
                droppedJetpacks[index].awaitingSeparation = false
            } else if !pack.awaitingSeparation, !wearingJetpack, equipInstalledJetpack() {
                droppedJetpacks.remove(at: index)
                return
            }
        }
    }
    var isChuting:Bool {personalFlight.chuting}
    var canDeployParachute: Bool {
        hasParachute && health > 0 && (1...4).contains(personalFlight.state)
    }
    var personalFlightPitch:Float {Float(personalFlight.pitch)}
    var personalFlightRoll:Float {Float(personalFlight.roll)}
    private var personalFlightAnimationInput:NativeFlightAnimation.Input? {
        personalFlight.state>0 ? .init(state:personalFlight.state,pitch:personalFlight.pitch,roll:personalFlight.roll):nil
    }
    func setFlightGear(parachute:Bool,jetpack:Bool) {
        if jetpack,climb != nil {pendingClimbDrop=true}
        hasParachute=parachute;if personalFlight.worn != jetpack {personalFlight.wear(jetpack)}
    }
    func openParachute() { if canDeployParachute { pendingParachuteOpen = true } }
    private let sprintController = NativeSprintController()
    private var stamina = NativeStamina()
    private var sprintWasHeld = false
    private var pendingSprintTap = false
    private var pendingDive = false
    private var pendingSwimJump = false
    private var lastFootVelocity = SIMD3<Double>.zero
    private var swimAnimation = ""
    private var swimAnimationElapsed: Double = 0
    private var swimHeadingTarget: Float = 0
    private var entryStarted: Double = 0
    private var entryOrigin = SIMD3<Float>.zero
    private var entryFacing: Float = 0
    private var boardingCameraAnchor:NativeBoardingCameraAnchor?
    private var actorAnimations: [String: NativeActorAnimation] = [:]
    private var skeletalActors: [String: NativeSkeletalActor] = [:]
    private var skeletalLibrary: NativeSkeletalAnimationLibrary?
    private var footDefinitions: NativeFootAnimationDefinitions?
    private var footWeaponDefinitions: [Int: NativeFootWeaponAnimation] = [:]
    private var installedWeaponAnimations: [Int: [Int: NativeFootWeaponAnimation]] = [:]

    private var standardFootWeaponDefinitions: [Int: NativeFootWeaponAnimation] {
        var result = footWeaponDefinitions
        for (id, animations) in installedWeaponAnimations { result[id] = animations[1] }
        return result
    }
    private var meleeDefinitions:NativeMeleeDefinitions?
    private let meleeInput=NativeMeleeInput()
    private let meleeStyles=NativeMeleeStyleController()
    private var meleeClock:Double=0
    var meleeGuardHeld=false
    var meleeBlockHeld=false
    var onFootMeleeHit:((NativeMeleeEvent)->Bool)?
    var onMeleeSwing:((Int)->Void)?
    var onMeleeGroundTarget:((NativeMeleeProbe)->Bool)?
    private var footAnimator: NativeFootAnimation?
    private var minigunBarrel = NativeMinigunBarrel()
    private let footLocomotion = NativeFootLocomotion()
    private let headingContinuity = NativeHeadingContinuity()
    private var climb:NativeClimbController?
    private var climbPhase:NativeClimbController.Part?
    private var pendingClimbPull=false,pendingClimbDrop=false
    private var pendingClimbRelease:SIMD3<Double>?
    private var airGrabTicks=0
    var jumpHeld=false
    var walkHeld=false
    var isClimbing:Bool {climb != nil}
    private lazy var climbQueries=character.map {
        NativeRapierClimbQueries(world:$0.world,excluded:[$0.queries.walker,$0.queries.probe],
            resolverFactory:{[weak self]in self?.climbBodyResolver(for:$0)})
    }
    private var footAnimationFrame: NativeFootAnimation.Frame?
    private var footAnimationModel = ""
    private var footAirTime: Double = 0
    private var footAirFall: Double = 0
    private var footAirFell = false
    private var footJumped = false
    private var footJumpMinimum: Double = 0
    private var footAirVelocity = SIMD2<Double>.zero
    private let localHitReaction=NativeLocalHitReaction()
    private var footDeathKind:String?
    private var pendingFootHit:SIMD3<Double>?
    private var footSprintPace: Double = 0
    private var footLaunchRemaining: Double?
    private var footReloadWasActive = false
    private var footReloadRequested = false
    private var riderDefinitions: NativeRiderDefinitions?
    private var ownRiderAnimation: NativeRiderAnimation?
    private var ownRiderPlayback:NativeRiderPlayback?
    private var driverDriveByAnimation: (library: ObjectIdentifier, animation: NativeDriverDriveByAnimation)?
    private var driverDriveByTime = 0.0
    private var driverDriveBySamples: [NativeDriveByAnimation.Sample] = []
    private var ownRiderCapture:NativeSkeletalActor.Pose?
    private var ownRiderPrevious:NativeSkeletalActor.Pose?
    private var ownFootExitBlend:(actor:ObjectIdentifier,pose:NativeSkeletalActor.Pose,rootPose:(turn:simd_quatf,place:SIMD3<Float>)?,started:Double,serial:UInt64)?
    private var ownFootEntryCapture:(actor:ObjectIdentifier,library:ObjectIdentifier,pose:NativeSkeletalActor.Pose,model:simd_float4x4,started:Double,serial:UInt64)?
    private var ownRiderSide = -1
    private var pullingTrafficDriver = false
    private var ownRiderFeet:(position:SIMD3<Float>,heading:Float)?
    private var checkedDoorLanding: SIMD3<Float>?
    private var movingDriverExit: (side: Int, velocity: SIMD3<Float>)?
    private var pendingExitPlacement:(()->Void)?
    private var vehicleExitSerial:UInt64=0
    private var pendingVehicleExit:(()->Void)?
    private var riderDoorHolds:[String:[Int:Double]]=[:]
    private var remoteRiderPlayback:[String:(String,NativeRiderPlayback)]=[:]
    private var remoteRiderActions:[String:Int]=[:]
    private var remoteRiderCapture:[String:NativeSkeletalActor.Pose]=[:]
    private var remoteRiderPrevious:[String:NativeSkeletalActor.Pose]=[:]
    private let remoteRiderFootHandoff=NativeRemoteRiderFootHandoff()

    private var remoteRiderAnimations: [String: NativeRiderAnimation] = [:]
    private var remoteDriveByAnimations:[String:(ObjectIdentifier,NativeDriveByAnimation)]=[:]
    private var remoteDriverDriveByAnimations:[String:(ObjectIdentifier,NativeDriverDriveByAnimation)]=[:]
    private var remoteFootAnimations: [String:(String,NativeRemoteFootAnimation)] = [:]
    private var remoteBikeAnimations: [String:NativeRemoteBikeAnimation] = [:]
    private var remoteBikeSamples: [String:(NativeRemoteBikeAnimation.Sample,NativeRemoteBikeAnimation.Sample?)] = [:]
    private var remoteBikeFrames: [String:NativeRemoteBikeAnimation.Frame] = [:]
    private struct ActorPoseOverride {
        var pose: NativeSkeletalActor.Pose?
        var transform: simd_float4x4?
        var original: Bool
        var flight:NativeFlightAnimation.Frame?
        var identity:String?
        var ownFoot:Bool
        var weaponSkill: Int?
        var seatedDriver = false
        var seatedPassenger = false
        var remoteSeat: Int?
        var hostedNPC: UInt16?
        var actorFire:Bool = false
        var actorFireLowered:Bool = false
        var canopySamples:[NativeFlightAnimation.Canopy?] = []
        var trafficOccupant:(id:UInt16,generation:UInt64,seat:Int,skin:Int,dead:Bool)? = nil
        var trafficArrival:(serial:UInt64,id:UInt16,generation:UInt64)? = nil
        var shotSeat:(car:String,target:String)? = nil
        var offlineDriverVehicleID: String? = nil
    }
    /// A draw occurrence owns its source, even when another body has the same
    /// model and position. None of these render identities grants body control.
    private struct OwnVehicleDrawSnapshot {
        let input:NativeVehicleRig.Input
        let doors:[NativeVehicleDamage.Door]?
        let wheelOffsets:[Int:Double],wheelAngles:[Float]
        let speed:Float,steering:Double,rearSteering:Double,fallbackSteering:Float
        var wheelPhaseOwned=false
        var collisionLightingSamples: [UInt8?] = []
    }
    private struct ParkedVehicleDrawSnapshot {
        let work:Double,rotor:Double,gearUp:Bool,dynamic:Bool
        let frontSpin:Double,rearSpin:Double,offsets:[Double]
        var collisionLightingSamples: [UInt8?] = []
    }
    private struct VehicleDrawContext {
        enum Source {
            case own(OwnVehicleDrawSnapshot)
            case remote(RemotePlayer)
            case parked(RemoteVehicle,ParkedVehicleDrawSnapshot?)
            case traffic(NativeAmbientTrafficScene.Frame)
            case carriage(speed:Float)
        }
        let source:Source,token:String,appearanceCode:String
        let roll:Float,origin:Float,exactTransform:simd_float4x4?,heldDoorID:String?
        var own:OwnVehicleDrawSnapshot? {if case .own(let value)=source{return value};return nil}
        var player:RemotePlayer? {if case .remote(let value)=source{return value};return nil}
        var parked:RemoteVehicle? {if case .parked(let value,_)=source{return value};return nil}
        var parkedPhysical:ParkedVehicleDrawSnapshot? {if case .parked(_,let value)=source{return value};return nil}
        var traffic:NativeAmbientTrafficScene.Frame? {if case .traffic(let value)=source{return value};return nil}
        var isCarriage:Bool {if case .carriage=source{return true};return false}
        var carriageSpeed:Float {if case .carriage(let value)=source{return value};return 0}
        var collisionLightingSamples: [UInt8?] { own?.collisionLightingSamples ?? parkedPhysical?.collisionLightingSamples ?? [] }
        var scorched: Bool {
            if let own { return own.input.scorched }
            // Compact health controls its own effects; zero alone does not
            // request burnt materials. Registered vehicle appearance retains
            // its existing health ownership, independently of rig availability.
            return traffic == nil && (player?.vehicleHealth ?? parked?.health ?? 1000) <= 0
        }
    }
    private enum HeadlightOwner: Equatable {
        case localDriver
        case registered(String)
        case traffic(UInt16, UInt64)

        static func of(_ context: VehicleDrawContext) -> HeadlightOwner? {
            switch context.source {
            case .own: return .localDriver
            case .remote(let player): return player.vehicleID.map(Self.registered)
            case .parked(let vehicle, _): return .registered(vehicle.id)
            case .traffic(let vehicle): return .traffic(vehicle.identity.id, vehicle.generation)
            case .carriage: return nil
            }
        }
    }
    private struct InstalledHeadlight {
        let owner: HeadlightOwner
        let light: NativeRenderWareModel.Headlight
    }
    private var lastRiderDraw: Double = 0
    private var riderPoseClock=NativeRiderPoseClock()
    private var riderMonotonicNow:()->Double={ProcessInfo.processInfo.systemUptime}
    struct FlightAudioVoice {var id:String;var sound:String;var position:SIMD3<Float>;var thrust:Float}
    private(set) var flightAudioVoices:[FlightAudioVoice]=[]
    private var flightCanopyMesh:Mesh?
    private var flightCanopyActor:NativeSkeletalActor?
    private var flightJetMesh:Mesh?
    private var flightJetAssets:NativeFlightAssets?
    private var flightAssetLoading=false
    private var flightCanopyPoses:[String:NativeSkeletalActor.Pose]=[:]
    private var flightCanopyLanded:[String:simd_float4x4]=[:]
    private var actorAttachments: [String: NativeActorAttachment] = [:]
    private var actorLoading: Set<String> = []
    private var actorRetryAfter:[String:Date]=[:]
    private var objectiveMarker: Mesh?
    private var waterMesh: Mesh?
    private let weaponEffects = NativeWeaponEffects()
    private let installedWeaponExposure = NativeOriginalWorldEffects()
    private let ordinaryShotEffects=NativeOrdinaryShotEffects()
    private let localShots=NativeLocalShots()
    private let ownedVehicleShots=NativeOwnedVehicleShotScene()
    private var localShotKindsReported=Set<Int>()
    private var localShotMeshes:[String:NativeLocalShotMesh]=[:]
    private var localShotTyreDefinitions:[Int:[NativeLocalShots.Tyre]]=[:]
    private struct LocalShotOccupantFrame {
        enum Owner {
            case player(id:String,skin:Int,car:String?,seat:Int,driver:Bool)
            case traffic(id:UInt16,generation:UInt64,seat:Int,skin:Int)
            case offlineDriver(vehicle: String, skin: Int)
        }
        let owner:Owner,model:String,actor:NativeSkeletalActor,incarnation:UInt64,hit:NativeLocalShots.Occupant
    }
    private struct LocalShotPersonFrame {
        enum Owner {case player(id:String,skin:Int),ambient(id:UInt16,skin:UInt16)}
        let owner:Owner,model:String,actor:NativeSkeletalActor,incarnation:UInt64
        let spheres:[NativeLocalShots.BodySphere]
    }
    private enum LocalShotPersonKey:Hashable {case player(String),ambient(UInt16)}
    private struct LocalShotVehicleFrame {
        enum Owner {case player(String,String),registered(String,String),traffic(UInt16,UInt64)}
        enum Source { case prepared(ObjectIdentifier), installed(model: String, car: ObjectIdentifier) }
        let owner:Owner,key:String,target:NativeLocalShots.Target,mesh:NativeLocalShotMesh?
        let model:String,source:Source,incarnation:UInt64
        var body:simd_double4x4
        let matrices:[simd_double4x4],visible:[Bool],low:SIMD3<Double>,high:SIMD3<Double>
        var nominalTyres:[NativeLocalShots.Tyre]=[]
        var occupants:[LocalShotOccupantFrame]=[]
        var tyres:[NativeLocalShots.Tyre]=[]
    }
#if DEBUG
    private var footContactObservation:(key:String,at:Double,recorded:Bool)?
    private let footContactLogger=Logger(subsystem:"com.zema.zgtasa",category:"FootContact")
#endif
    private var localShotVehicles:[LocalShotVehicleFrame]=[]
    private var localShotPeople:[LocalShotPersonKey:LocalShotPersonFrame]=[:]
    private var localShotVehicleSource:String?
    private let localShotPlayerOwners=NativeShotOwners.Ledger<NativeShotOwners.Player>()
    private let localShotRegisteredOwners=NativeShotOwners.Ledger<NativeShotOwners.Vehicle>()
    private let humanShots=NativeHumanShots()
    private let remoteGunAudio=NativeRemoteGunAudio()
    var onRemoteGunAudio:((NativeRemoteGunAudio.Event)->Void)?
    private var humanShotPathsReported=Set<String>()
    private let bulletPass=NativeBulletPass()
    private lazy var shotTracerRenderer:NativeShotTracerRenderer? = {
        guard let library=device.makeDefaultLibrary()else{return nil}
        return NativeShotTracerRenderer(device:device,library:library,colorFormat:view.colorPixelFormat,depthFormat:view.depthStencilPixelFormat)
    }()
    private let ordinaryShotLogger=Logger(subsystem:"com.zema.zgtasa",category:"Shots")
    private var ordinaryShotKindsReported=Set<UInt8>()
    private var ordinaryShotDrawReported=false
    private var particleEffects:NativeParticleEffects?
    private var particleRenderer:NativeParticleRenderer?
    private var simpleShadowRenderer: NativeSimpleShadowRenderer?
    private var animatedShadowRenderer: NativeAnimatedShadowRenderer?
    private var simpleShadowCasters: [NativeSimpleShadows.Footprint] = []
    private(set) var installedGroundShadowTriangles = 0
    private(set) var installedAnimatedShadowEncoded = false
    private var particleLoading=false
    private var particleAssetEpoch: UInt64 = 0
    private var particleDrawDelta:Double=0
    private var effectAtlas: MTLTexture?
    private var effectSprites: [String: Int] = [:]
    private var blasts: [(SIMD3<Float>, Int, Double)] = []
    private var worldWater: NativeWorldWater?
    private var environment: NativeWorldEnvironment?
    private let atmosphere = NativeAtmosphere()
    private let regionalWeather = NativeRegionalWeather()
    private var originalWeatherClock: NativeOriginalWeatherClock?
    private let weatherParticles = NativeWeatherParticles()
    var weatherAudio: NativeWeatherAudio? {
        get { weatherParticles.audio }
        set { weatherParticles.audio = newValue }
    }
    private let waterWaves = NativeWaterWaves()
    private let gameCamera = NativeGameCamera()
    private let legacyFollowCamera = NativeGameCamera(persistViews:false)
    private var legacyGameCamera = NativeSAMPGameCamera()
    private var legacyCameraSample:NativeSAMPGameCamera.Sample?
    private var legacyNetworkCamera: (mode: UInt8, pose: NativeSAMPGameCamera.Pose, pitch: Float, fov: Float, aspect: Double)?
    private var legacyCameraSubject:NativeSAMPGameCamera.Subject?
    private var legacyCameraDiagnostics=Set<NativeSAMPGameCamera.Diagnostic>()
    var legacySpectating:Bool{legacyGameCamera.spectating}
    var legacySpectatorPosition:SIMD3<Float>?{legacyCameraSample?.spectating == true ? legacyCameraSample?.pose.eye:nil}
    private var scenePosition:SIMD3<Float>{legacyCameraSample?.active == true ? legacyCameraSample!.pose.eye:camera}
    /// Normal foot rendering follows the motor's display history. Gameplay and
    /// network publication keep using the committed `camera` feet boundary.
    private var footPresentationPosition: SIMD3<Float> {
        guard !driving, !legacySpectating, climb == nil, swimController.hauled == nil,
              characterActive, let character, character.movementAvailable else { return camera }
        return character.supportFeet ?? character.presentationFeet
    }

    private var appPreferences = NativeAppSettings.defaults
    private var ownCameraVisibility=NativeCameraVisibility()
    private var gameCameraFrame: NativeGameCamera.Frame?
    private var passiveCameraTrace:NativePassiveCameraTrace?
    private var passiveCameraTraceClosing=false
    private var passiveCameraRay:NativePassiveCameraTrace.Ray?
    /// Explicit diagnostic seam; no settings migration, upload or gameplay
    /// input is attached to it. Files stay in this app's own bounded cache.
    @discardableResult func beginPassiveCameraTrace(maximumRecords:Int=1800,maximumBytes:Int=2*1024*1024)->Bool {
        guard Thread.isMainThread,passiveCameraTrace==nil,!passiveCameraTraceClosing,
              let cache=FileManager.default.urls(for:.cachesDirectory,in:.userDomainMask).first else{return false}
        passiveCameraTrace=NativePassiveCameraTrace(directory:cache.appendingPathComponent("CameraAudit",isDirectory:true),
            limits:.init(records:maximumRecords,bytes:maximumBytes,pending:32))
        passiveCameraRay=nil
        gameCamera.onVehicleObservation = {[weak self] observation in
            guard let self else{return}
            self.passiveCameraTrace?.submit(.init(camera:observation,ray:self.passiveCameraRay,draw:nil))
            self.passiveCameraRay=nil
        }
        return true
    }
    func endPassiveCameraTrace(completion:@escaping(NativePassiveCameraTrace.Summary?)->Void) {
        guard Thread.isMainThread else{
            DispatchQueue.main.async{[weak self] in
                guard let self else{completion(nil);return}
                self.endPassiveCameraTrace(completion:completion)
            }
            return
        }
        guard let recorder=passiveCameraTrace else{completion(nil);return}
        passiveCameraTrace=nil;passiveCameraTraceClosing=true;passiveCameraRay=nil
        gameCamera.onVehicleObservation=nil
        recorder.stop{[weak self] summary in self?.passiveCameraTraceClosing=false;completion(summary)}
    }
    private var cameraVehicleDefinitions: [String:CameraVehicleDefinition] = [:]
    private var cameraWasDriving = false
    private var waterTexture: MTLTexture?
    private(set) var installedWaterEncoded = false
    private(set) var installedWaterWeather = ""
    var installedOriginalWind:SIMD3<Float> {SIMD3<Float>(weatherParticles.originalWindDirection)}
    var installedOriginalWindReady:Bool {weatherParticles.isLoaded}
    private(set) var installedLastSwimStroke = ""
    private(set) var installedUnderwaterWeights: (glide: Double, stroke: Double)?
    private var nearWaterMesh: Mesh?
    private var nearWaterIndices: MTLBuffer?
    private var nearWaterOrigin: SIMD2<Float>?
    private var renderClock=NativeGameFrameClock()
    private var atmosphereMilliseconds: Double = 0
    private var pointLightFrame: NativeOriginalPointLights.Frame?
    private var pointLightFrameCounter: UInt32 = 0
    private var pointLightRandomState: UInt32 = 1
    var installedPointLightTrace: String {
        let frame=pointLightFrame
        let lights=frame?.lighting(at:camera+SIMD3(0,0,1),interior:isInterior)
        return "\(frame?.sources.count ?? 0):\(lights?.directions.count ?? 0)"
    }
    private var atmosphereAir: Float = 0
    private var roadWetness: Float = 0
    private var atmosphereSnapshot: NativeAtmosphere.Snapshot?
    private var weatherSnapshot: NativeWeatherParticles.Snapshot?
    private var conditions: NativeWorldEnvironment.Conditions?
    private var night: Float = 0
    private var weatherFrom = 10
    private var weatherTo = 10
    private var weatherChanged: Double = 0
    private var legacyWeatherOverride: Int?
    private var legacyPlayerPedAnimations: Bool?
    private var manualWeatherSelection = 10
    private var returningToRegionalWeather = false
    private var automaticWeather = UserDefaults.standard.bool(forKey: "world.weather.auto") {
        didSet { UserDefaults.standard.set(automaticWeather,forKey: "world.weather.auto") }
    }
    /// A synchronized site clock can supply its offset; game dayShift is separate.
    var weatherClockShiftMilliseconds: Double = 0
    var weatherAuto: Bool {
        get { automaticWeather }
        set { setWeatherOverride(newValue ? nil : manualWeatherSelection) }
    }
    func setWeatherOverride(_ id: Int?) {
        if let id {
            guard (0..<23).contains(id) else { return }
            manualWeatherSelection = id
            if automaticWeather && !returningToRegionalWeather {
                weatherFrom = id;weatherTo = id;weatherChanged = 0
            } else if returningToRegionalWeather {
                weatherFrom = weatherTo;weatherTo = id;weatherChanged = ProcessInfo.processInfo.systemUptime
            } else { setWeather(id) }
            returningToRegionalWeather = false;automaticWeather = false
        } else {
            guard !automaticWeather else { return }
            if let target = regionalWeather.at(epochMilliseconds: Date().timeIntervalSince1970*1000+weatherClockShiftMilliseconds,
                                               position: SIMD2(camera.x,camera.y)) {
                weatherFrom = weatherTo;weatherTo = target.to
                weatherChanged = ProcessInfo.processInfo.systemUptime;returningToRegionalWeather = true
            }
            automaticWeather = true
        }
    }
    /// Legacy server weather owns the current session, not the user's saved
    /// manual/automatic weather preference or the offline regional clock.
    func setLegacyWeather(_ id: Int?) {
        if let id { guard (0..<23).contains(id) else { return } }
        legacyWeatherOverride = id
    }
    var dayShift: Double = 0
    var dayHold: Double?
    private var offlineWorldClock: NativeInstalledWalkResume.WorldClock?
    private var installedPopulationSeconds: Double = 0
    private var offlinePresentationActive = false

    /// Keep drawing while loading or paused, without advancing render-time effects.
    /// Network worlds retain their independent live presentation ownership.
    func setOfflinePresentationActive(_ active: Bool) {
        offlinePresentationActive = active
    }
    var offlineClockMilliseconds: Double? { offlineWorldClock?.milliseconds }
    private var gameClockMilliseconds: Double {
        offlineClockMilliseconds ?? dayHold ?? (Date().timeIntervalSince1970 * 1000 + dayShift)
    }
    var gameHour: Float { NativeWorldEnvironment.gameHour(epochMilliseconds: gameClockMilliseconds) }
    private var gameWeekend: Bool {
        let day = floor(gameClockMilliseconds / NativeInstalledWalkResume.WorldClock.millisecondsPerDay)
            .truncatingRemainder(dividingBy: 7)
        return day == 0 || day == 6
    }
    func advanceOfflineClock(by seconds: Double) {
        guard seconds > 0, seconds <= 0.5 else { return }
        offlineWorldClock?.advance(by: seconds)
        installedPopulationSeconds += seconds
    }
    func setWeather(_ id: Int) {
        guard (0..<23).contains(id) else { return }
        manualWeatherSelection = id
        guard !automaticWeather,id != weatherTo else { return }
        weatherFrom = weatherTo; weatherTo = id; weatherChanged = ProcessInfo.processInfo.systemUptime
    }
    private var vehicleModels: [String: String] = [:]
    private var pedModels: [String: String] = [:]
    private(set) var localSkin = 7
    private(set) var localLegacySkin: Int?
    private let actorSelection = NativeActorSelection()
    var usesInstalledBrowserSkins = false

    // Both browser IDs address OG Loc. The PC/SA-MP ID 149 addresses Smoke.
    // Keep wire IDs on actors and translate only when looking up disc pages.
    private func installedPageID(for skin: Int) -> Int {
        usesInstalledBrowserSkins && skin == 149 ? 293 : skin
    }

    private func setInstalledPedestrianName(_ name: String?, for pageID: Int) {
        if usesInstalledBrowserSkins {
            if pageID == 149 { return }
            if pageID == 293 { pedModels["149"] = name == "ogloc" ? name : nil }
        }
        pedModels[String(pageID)] = name
    }
    var actorSelectionState: NativeActorSelection.State? {
        guard let state=actorSelection.state,state.request.sourceIdentity==fixedCJSourceIdentity() else{return nil}
        return state
    }
    var onActorSelectionChanged: ((NativeActorSelection.State)->Void)? {
        didSet { actorSelection.onChange = onActorSelectionChanged }
    }
    private var pendingActorSelection: NativeActorSelection.Request? {
        guard let state = actorSelection.state, state.phase == .pending else { return nil }
        return state.request
    }
    private var pendingLocalSkin: Int? {
        guard let request = pendingActorSelection, request.domain == .native else { return nil }
        return request.skin
    }
    private var pendingLegacySkin: Int? {
        guard let request = pendingActorSelection, request.domain == .legacy else { return nil }
        return request.skin
    }
    func cancelActorSelection() { actorSelection.cancel() }
    /// The normal SA-MP class picker resolves server IDs against this verified
    /// scene's real GPU actors through its existing setLegacySkin path.
    func useInstalledLegacySkinCatalog(_ catalog: NativeSAMPSkinCatalog) throws {
        guard catalog.mappings.values.allSatisfy({
            installedActors[$0.model]?.source.modelID == $0.legacyID ||
                installedSection?.pedestrianPage($0.legacyID)?.entry.model == $0.model
        })
        else { throw NativeRenderWareModel.Failure.malformed("The original ISO character catalog differs from the installed scene.") }
        sampSkinCatalog = catalog
    }

    @discardableResult
    func selectInstalledLegacySkin(_ id: Int, catalog: NativeSAMPSkinCatalog) -> Bool {
        guard let name = catalog.model(forLegacy: id), installedActors[name]?.source.modelID == id else { return false }
        sampSkinCatalog = catalog
        return setLegacySkin(id)
    }

    private var sampSkinCatalog: NativeSAMPSkinCatalog?
    @discardableResult func loadLegacySkinCatalog(_ data: Data) -> Bool {
        guard let catalog = try? NativeSAMPSkinCatalog(data: data,sourceIdentity:fixedCJSourceIdentity()) else { return false }
        sampSkinCatalog = catalog
        resumeActorSelection()
        return true
    }
    /// SA-MP IDs refer to retail peds.ide, not the browser's compact array.
    @discardableResult func setLegacySkin(_ skin: Int) -> Bool {
        let request=actorSelection.begin(domain: .legacy, skin: skin, sourceIdentity: fixedCJSourceIdentity())
        return resolveActorSelection(request,forceCJ:skin==0)
    }
    /// Requests received before the model catalogue are applied once it arrives.
    /// Unsupported/custom IDs remain explicit gaps rather than another skin
    /// being advertised as the requested model.
    @discardableResult func setLocalSkin(_ skin: Int) -> Bool {
        let request=actorSelection.begin(domain: .native, skin: skin, sourceIdentity: fixedCJSourceIdentity())
        return resolveActorSelection(request,forceCJ:skin==0)
    }
    /// Async resource arrivals resume one current intent, never a new request.
    /// Resource admission does not change the server's canonical wire identity.
    private func resumeActorSelection() {
        guard let request = pendingActorSelection else { return }
        _ = resolveActorSelection(request)
    }
    @discardableResult private func resolveActorSelection(_ request: NativeActorSelection.Request,forceCJ:Bool=false) -> Bool {
        let source = fixedCJSourceIdentity()
        _ = actorSelection.invalidateSource(source)
        guard actorSelection.owns(request, sourceIdentity: source) else { return false }
        func unavailable(_ message: String) -> Bool {
            if actorSelection.unavailable(request, sourceIdentity: fixedCJSourceIdentity(), message: message) { onStatus?(message) }
            return false
        }
        let skin: Int
        if request.skin == 0 {
            if let existing=pedModels["0"],existing != "null" {
                return unavailable("FIXED NORMAL CJ CONFLICTS WITH THE EXISTING SKIN0 CATALOGUE")
            }
            // Only a new explicit selection bypasses the failed-owner retry
            // delay. Resource arrivals and remote demand retain normal backoff.
            let playerReady = installedActors["null"]?.source.modelID == 0 || fixedCJ?.isReady == true
            guard playerReady, pedModels["0"] == "null" else {
                if usesInstalledGameplay { return unavailable("THE ORIGINAL PLAYER OUTFIT IS NOT INSTALLED") }
                ensureFixedCJ(force: forceCJ)
                return false
            }
            skin = 0
        } else if request.domain == .legacy {
            if (20001...30000).contains(request.skin) {
                guard legacyPedModels["samp-dl-\(request.skin)"] != nil else { return false }
                skin = request.skin
            } else {
                guard let catalog = sampSkinCatalog, !pedModels.isEmpty else { return false }
                guard let native = catalog.nativeSkin(forLegacy: request.skin),
                      let expected = catalog.model(forLegacy: request.skin) else {
                    return unavailable("NO CONVERTED NATIVE MODEL FOR SA-MP SKIN \(request.skin)")
                }
                if pedModels[String(native)] != expected {
                    if usesInstalledGameplay, !failedInstalledPedestrians.contains(native),
                       installedSection?.pedestrianPage(native)?.entry.model == expected {
                        streamInstalledPedestrians(time: ProcessInfo.processInfo.systemUptime, force: true)
                        return false
                    }
                    return unavailable("NO CONVERTED NATIVE MODEL FOR SA-MP SKIN \(request.skin)")
                }
                skin = native
            }
        } else { skin = request.skin }
        guard !pedModels.isEmpty else { return false }
        guard let model = pedModels[String(skin)] else {
            let id = installedPageID(for: skin)
            if request.domain == .native, usesInstalledGameplay, !failedInstalledPedestrians.contains(id),
               let page = installedSection?.pedestrianPage(id), id == skin || page.entry.model == "ogloc" {
                streamInstalledPedestrians(time: ProcessInfo.processInfo.systemUptime, force: true)
                return false
            }
            return unavailable("NO CONVERTED NATIVE MODEL FOR SKIN \(skin)")
        }
        // A ready-resource callback may have been superseded or invalidated.
        guard actorSelection.owns(request, sourceIdentity: fixedCJSourceIdentity()) else { return false }
        let changed = skin != localSkin
        localSkin = skin; localLegacySkin = request.domain == .legacy ? request.skin : nil
        loadActor(model)
        if changed {
            prepareFootAnimation()
            // Pose captures belong to the previous skeleton.
            ownRiderCapture = nil; ownRiderPrevious = nil; ownRiderFeet = nil
            ownCameraVisibility.reset()
        }
        return actorSelection.applied(request, nativeSkin: skin, sourceIdentity: fixedCJSourceIdentity())
    }
    private var weaponModels: [String: String] = [:]
    private var weaponMuzzleCatalog:NativeWeaponMuzzle.Catalog?
    private var loading: Set<String> = []
    private var retryAfter: [String: Date] = [:]
    private var activeDetail = "c59"
    private var activeDetails: Set<String> = ["c59"]
    private var collisionRequests=NativeCollisionRequests()
    private var desiredPhysicsCells=Set<String>()
    private let worldCellLoader=NativeWorldCellLoader()
    private var worldCellTokens:[String:UUID]=[:],worldCellTaskIDs:[String:UUID]=[:]
    private var collisionLoading=Set<String>()
    private var collisionRetryAfter:[String:Date]=[:]
    private var collisionResourceSource:String?
    private var collisionLoadTokens:[String:UUID]=[:]
    private var collisionLoadTasks:[String:UUID]=[:]
    private let collisionCellLoader=NativeCollisionCellLoader()
    private var collisionScene:Bool?
    private var insideCells: Set<Int> = []
    private var activeFar: Set<String> = []
    private var worldLOD: NativeWorldLOD?
    private var camera = SIMD3<Float>(1480, -1738, 13)
    /// Legacy servers own interior identity independently of altitude. Nil
    /// retains the original browser/self-hosted scene convention.
    var networkInterior: Int? = nil {
        didSet { if oldValue != networkInterior { loadNearby() } }
    }
    private var isInterior: Bool {
        if usesInstalledGameplay { return installedGameplayArea != 0 }
        return networkInterior.map { $0 != 0 } ?? (camera.z > 700)
    }
    private var heading: Float = 0
    private var actorHeading: Float = 0
    var installedFootHeadings: (actor: Float, camera: Float, pitch: Float) { (actorHeading, heading, cameraPitch) }
    private var cameraPitch: Float = -0.15
    private var collisions: [String: WorldCollision] = [:]
    private var collision: WorldCollision? { collisions[activeDetail] }
    private(set) var drivingSpeed: Float = 0
    private var fallbackRadarSpeed: Float = 0
    private(set) var vehicleHealth = 1000
    private var activeVehicleDamage = ""
    var vehicleDamage: String { groundVehicle?.damageController?.state.text() ?? activeVehicleDamage }
    private var vehicleLightOverride: Bool?
    var vehicleLights: Bool {
        get {
            guard driving, !isPassenger, vehicleHealth > 0 else { return false }
            return vehicleLightOverride ?? (usesInstalledGameplay && NativeWorldEnvironment.automaticVehicleLights(
                hour: gameHour, roadWetness: roadWetness, outdoors: !isInterior, engineRunning: vehicleEngineRunning))
        }
        set { vehicleLightOverride = newValue }
    }
    var vehicleEngineRunning = true
    var vehicleHorn = false
    var vehicleSiren=false
    private var verticalSpeed: Float = 0
    private var vehicleHandling: [String: VehicleHandling] = [:]
    private var remoteSuspensionConfigurations = [Int: NativeRemoteSuspension.Configuration]()
    private var remoteSuspensionRayBudget = 0
    private var vehicleLightingRayBudget = 0
    private var pedestrianLightingRayBudget = 0
    private let vehicleLightingContacts = NativeVehicleLightingContacts()
    private var pedestrianLightingContacts = NativeWorldEnvironment.PedestrianLightingContacts()
    private(set) var installedVehicleLightingTrace = ""
    private var vehicleInfo: [String: [String: String]] = [:]
    private var activeVehicleModel = "" {
        didSet { controllingRCVehicle = Int(activeVehicleModel).map(NativeOriginalCarPhysics.isRemoteControlled) == true }
    }
    private var controllingRCVehicle = false
    private var ownedVehicleAppearance:(id:String,code:String)?
    private var ownVehicleAppearanceCode:String {
        if let id=currentVehicleID,let row=remoteVehicles.first(where:{$0.id==id}){return row.code}
        if let value=ownedVehicleAppearance,value.id==currentVehicleID{return value.code}
        return activeVehicleModel.isEmpty ? "420":activeVehicleModel
    }
    private var activeHandling: VehicleHandling?
    private var activeModelOrigin: Float = 0
    private var entryFlightKit: [Float]?
    private var pendingVehicleSnapshot:NativeOtherVehicles.Snapshot?
    private var pendingLegacyVehicleMotion:(id:String,linear:SIMD3<Float>?,angular:SIMD3<Float>?)?
    private var vehicleFallbackRoll: Float = 0
    private let groundVehicle = NativeGroundVehicle()
    private var couplingConnection:String?
    private struct CouplingSnapshot {let links:[NativeCouplingLink],revision:Int,connection:String}
    private var couplingSnapshot:CouplingSnapshot?
    private lazy var vehicleCoupling:NativeVehicleCoupling? = {
        guard let ground=groundVehicle else{return nil}
        let coupling=NativeVehicleCoupling(ground:ground)
        coupling.onRequest = {[weak self] request in self?.onCouplingRequest?(request) ?? false}
        return coupling
    }()
    var onCouplingRequest:((NativeVehicleCoupling.Request)->Bool)?
    var vehicleWorkingControl:Float=0
    var hasVehicleWorkingControls:Bool {
        guard driving, groundVehicle?.hasWorkingControls == true else { return false }
        let rig: NativeVehicleRig?
        if let section = installedSection { rig = section.roadCars[activeVehicleModel]?.rig?.rig }
        else { rig = vehicleModels[activeVehicleModel].flatMap { vehicleRigs[$0] } }
        return rig?.document.joints.working?.parts.isEmpty == false
    }
    var vehicleWorkingIsTow:Bool {groundVehicle?.workingFrame?.localTowAnchor != nil}
    var vehicleWorkingValue:Int? {driving ? groundVehicle?.workingValue:nil}
    var canUnhitchVehicle:Bool {driving && vehicleCoupling?.towing != nil}
    func setVehicleCouplingConnection(_ value:String?) {
        guard value != couplingConnection else{return}
        couplingConnection=value;couplingSnapshot=nil
        vehicleCoupling?.reset(connection:value);groundVehicle?.workingTowed=false
    }
    func applyVehicleCouplings(_ links:[NativeCouplingLink],revision:Int,connection:String) {
        guard connection==couplingConnection,links.allSatisfy({NativeVehicleCoupling.Kind(rawValue:$0.kind) != nil}) else{return}
        couplingSnapshot = .init(links:links,revision:revision,connection:connection)
        let rows=links.map{NativeVehicleCoupling.Link(parent:$0.parent,trailer:$0.trailer,kind:NativeVehicleCoupling.Kind(rawValue:$0.kind)!)}
        _ = vehicleCoupling?.applyTopology(rows,revision:revision,connection:connection,nowMilliseconds:ProcessInfo.processInfo.systemUptime*1000)
        groundVehicle?.workingTowed=vehicleCoupling?.towedCar != nil
    }
    func rejectVehicleCoupling(_ request:NativeVehicleCoupling.Request) {vehicleCoupling?.rejectRequest(request)}
    func releaseVehicleCoupling(secondOnly:Bool=false) {vehicleCoupling?.requestRelease(nowMilliseconds:ProcessInfo.processInfo.systemUptime*1000,secondOnly:secondOnly)}
    var legacyTrailerBody: NativeSAMPProtocol.Trailer? {
        guard let ground = groundVehicle, let target = vehicleCoupling?.towing, let id = UInt16(target),
              let entry = ground.otherCouplingVehicle(id: target), entry.hauled, let body = entry.body,
              let state = ground.world.bodyState(body) else { return nil }
        let q = state.rotation
        return .init(id: id, position: SwiftRapierWorld.rapierToGTA(state.position),
                     rotation: SIMD4(q.real, -q.imag.x, q.imag.z, -q.imag.y),
                     velocity: SwiftRapierWorld.rapierToGTA(state.linearVelocity) / 50,
                     angularVelocity: SwiftRapierWorld.rapierToGTA(state.angularVelocity) / 50)
    }
    func vehicleCouplingMovePacket(_ id:String)->[String:Any]? {groundVehicle?.otherVehicleMovePacket(id)}
    private func updateVehicleCoupling() {
        guard let ground=groundVehicle else{return}
        vehicleCoupling?.setOwnedVehicle(driving && health>0 && ground.active ? currentVehicleID:nil)
        if ground.consumeWorkingDrop() {releaseVehicleCoupling()}
        let frame=ground.workingFrame
        vehicleCoupling?.update(nowMilliseconds:ProcessInfo.processInfo.systemUptime*1000,
            towAnchor:hasVehicleWorkingControls ? frame?.localTowAnchor:nil,
            canAcquireTow:hasVehicleWorkingControls && (frame?.canAcquireTow ?? false))
        ground.workingTowed=vehicleCoupling?.towedCar != nil
    }
    var vehicleHandbrake = false
    var vehicleHop = false
    var exitFootIntent = false
    var vehicleControllerInput = (steering: false, pitch: false)
    var vehicleJetControl: Float = 0
    var nativeVehicleTransform: simd_float4x4? { isPassenger ? passengerFrame?.transform:groundVehicle?.active == true ? groundVehicle?.modelTransform : nil }
    var nativeVehicleOrientation: simd_quatf? { groundVehicle?.active == true ? groundVehicle?.orientation : nil }
    /// Read the live owned Rapier body, including pitch/roll and immediate
    /// server changes. Convert Y-up to GTA Z-up, then conjugate for GTA's
    /// inverse wire quaternion (w,x,y,z). Never reconstruct from yaw.
    var legacyVehicleQuaternion: SIMD4<Float>? {
        guard driving, let ground = groundVehicle, ground.active,
              let collider = ground.chassisColliders.first,
              let body = ground.world.colliderInfo(collider)?.body,
              let state = ground.world.bodyState(body) else { return nil }
        let q = state.rotation
        let value = SIMD4(q.real, -q.imag.x, q.imag.z, -q.imag.y)
        let length = simd_length_squared(value)
        guard value.x.isFinite, value.y.isFinite, value.z.isFinite, value.w.isFinite,
              length.isFinite, length > 0.000001 else { return nil }
        return value
    }
    /// Original messages target the currently occupied vehicle. Actor health
    /// remains with the pedestrian owner; model immunity precedes both health
    /// damage and the optional geometry-eligible tyre burst.
    @discardableResult func receiveOriginalVehicleHit(_ message: [String: Any],
        random: () -> Double = { Double.random(in: 0..<1) }) -> Bool {
        guard let ground = groundVehicle, ground.active, let damage = ground.damageController,
              let model = Int(activeVehicleModel),
              let hit = NativeOriginalWorldCommands.vehicleDamage(message, driving: driving, model: model) else { return false }
        damage.state.inflict(hit.damage)
        if let wheel = hit.wheel { _ = burstOriginalVehicleWheel(wheel, random: random) }
        vehicleHealth = Int(min(1000, max(0, damage.state.health.rounded())))
        activeVehicleDamage = damage.state.text()
        return true
    }
    private func burstOriginalVehicleWheel(_ wheel: Int, random: () -> Double) -> Bool {
        guard let ground = groundVehicle, ground.active, let damage = ground.damageController,
              let model = vehicleModels[activeVehicleModel], let rig = vehicleRigs[model] else { return false }
        let document = rig.document
        let eligible: Bool
        if document.kind == "bike", let bike = document.joints.bike {
            eligible = !bike.pedalled && (wheel == 0 ? bike.hubs["front"] != nil : wheel == 1 && bike.hubs["rear"] != nil)
        } else {
            eligible = document.kind == "car" && document.id != 432 && document.joints.wheels.contains {
                2 * ($0.left ? 0 : 1) + ($0.front ? 0 : 1) == wheel
            }
        }
        guard eligible, damage.state.burst(wheel) else { return false }
        guard let collider = ground.chassisColliders.first, let body = ground.world.colliderInfo(collider)?.body,
              let state = ground.world.bodyState(body) else { return true }
        let amount = document.kind == "bike" ? 0.02 : 0.03
        let right = state.rotation.act(SIMD3<Float>(1,0,0)), forward = state.rotation.act(SIMD3<Float>(0,0,-1))
        let move = right * Float(50 * ((2 * random() - 1) * amount))
        let turn = simd_cross(forward, right) * Float(50 * ((2 * random() - 1) * amount))
        _ = ground.world.setVelocities(body, linear: state.linearVelocity + move, angular: state.angularVelocity + turn)
        return true
    }
    var vehicleWirePosition: SIMD3<Float> { isPassenger ? passengerFrame?.vehicle.position ?? camera:groundVehicle?.active == true ? groundVehicle!.bodyPosition : camera }
    private(set) var passengerSeat:Int?
    var isPassenger:Bool{passengerSeat != nil}
    private struct SharedVehicleFrame {let vehicle:RemoteVehicle;let transform:simd_float4x4;let speed:Float;let velocity:SIMD3<Float>;var angularVelocity=SIMD3<Float>.zero}
    private var passengerFrame:SharedVehicleFrame?
    private var passengerAccumulator=0.0
    private var seatPlacedByServer = false
    var boardingFacing: Float { ownRiderFeet?.heading ?? entryFacing }
    var passengerBoardingFeet: SIMD3<Float>? {
        guard isPassenger, !seatPlacedByServer, boardingInProgress else { return nil }
        return ownRiderFeet?.position ?? entryOrigin
    }
    var driverBoardingFeet: SIMD3<Float>? {
        guard driving, !isPassenger, !controllingRCVehicle, !seatPlacedByServer else { return nil }
        return boardingInProgress ? ownRiderFeet?.position ?? entryOrigin : nil
    }
    private var boardingInProgress: Bool {
        ownRiderPlayback.map { $0.state == .entering } ?? (riderMonotonicNow() - entryStarted < 1)
    }
    private var boardingCameraModel:simd_float4x4? {
        if let model=nativeVehicleTransform{return model}
        guard !isPassenger else{return nil}
        return Self.translation(camera)*Self.rotationZ(-heading)*Self.rotationX(vehiclePitch)*Self.rotationY(vehicleFallbackRoll)
    }
    private func captureBoardingCameraOrigin() {
        boardingCameraAnchor=nil
        guard usesInstalledGameplay,driving,!seatPlacedByServer,let id=currentVehicleID,
              let model=boardingCameraModel else{return}
        boardingCameraAnchor=NativeBoardingCameraAnchor(feet:entryOrigin,vehicle:model,
            vehicleID:id,serial:vehicleExitSerial)
    }
    private var boardingCameraFeet:SIMD3<Float> {
        guard driving,let id=currentVehicleID,let model=boardingCameraModel else{return entryOrigin}
        return boardingCameraAnchor?.position(vehicle:model,vehicleID:id,serial:vehicleExitSerial) ?? entryOrigin
    }
    /// Read-only QA telemetry for the actual rendered boarding view. Normal
    /// installations never expose this; it does not change camera or input.
    var isolatedBoardingCamera:String? {
        guard recordIsolatedDrawing,driving,boardingInProgress,let frame=gameCameraFrame else{return nil}
        func point(_ v:SIMD3<Float>)->String{String(format:"%.4f,%.4f,%.4f",v.x,v.y,v.z)}
        let origin=boardingCameraFeet
        let rider=ownRiderFeet.map{point($0.position)} ?? "none"
        let body=nativeVehicleTransform.map{point(SIMD3($0.columns.3.x,$0.columns.3.y,$0.columns.3.z))} ?? "none"
        let hit=passiveCameraRay.map{String(format:"%@,%.4f,%.4f,%llu",$0.result,$0.requestedDistance,$0.resultDistance ?? -1,$0.collider ?? 0)} ?? "none"
        let owner=passiveCameraRay?.collider.map{groundVehicle?.chassisColliders.contains($0)==true ? "ownHull":groundVehicle?.otherColliders.contains($0)==true ? "otherVehicle":"world"} ?? "none"
        return ["anchor:"+point(origin),"rider:"+rider,"eye:"+point(frame.source),"target:"+point(frame.target),
            "body:"+body,"ray:"+hit,"hitOwner:"+owner,
            String(format:"fov:%.4f;eyeFromAnchor:%.4f",frame.verticalFov,simd_distance(frame.source,origin)),
            "override:"+String(legacyCameraSample?.active == true)].joined(separator:";")
    }
    private var vehicleFollowCameraActive:Bool {
        driving && (seatPlacedByServer || controllingRCVehicle || !boardingInProgress ||
            ownRiderPlayback?.cabinEntered == true || (1...3).contains(gameCamera.vehicleView))
    }
    var passengerWirePosition:SIMD3<Float>{
        if let feet=ownRiderFeet{return feet.position}
        guard let frame=passengerFrame,let seat=passengerSeat,
              let definition=riderDefinitions?.models[activeVehicleModel],definition.seats.indices.contains(seat),let point=definition.seats[seat].position else{return camera}
        let at=frame.transform*SIMD4(point,1);return SIMD3(at.x,at.y,at.z)
    }
    var passengerVelocity:SIMD3<Float>{passengerFrame?.velocity ?? .zero}
    func finishServerSeatPlacement(vehicle: String, seat: Int) -> Bool {
        guard driving, currentVehicleID == vehicle, (passengerSeat ?? 0) == seat else { return false }
        seatPlacedByServer = true
        guard ownRiderPlayback?.inside != true || pendingVehicleExit != nil || pendingExitPlacement != nil else { return true }
        pendingVehicleExit = nil
        pendingExitPlacement = nil
        vehicleExitSerial &+= 1
        ownRiderPlayback?.sit(at: riderMonotonicNow())
        if usesInstalledGameplay {
            if seat == 0 { advanceDriverBoarding(delta: 0) }
            else { advancePassengerBoarding(delta: 0) }
        }
        ownRiderCapture = nil
        ownRiderPrevious = nil
        ownRiderFeet = nil
        return true
    }
    var nativeWorldGravity:Double?{groundVehicle?.world.verticalGravityAcceleration}
    var vehicleRoll: Float { groundVehicle?.active == true ? groundVehicle!.roll : vehicleFallbackRoll }
    func vehicleModelOrigin(_ code: String) -> Float {
        let model = String(code.split(separator: ".").first ?? "")
        if let origin = installedSection?.installedVehicleOrigin(model) { return origin }
        return groundVehicle?.modelOrigin(model) ?? 0
    }
    var nativeVehicleWheels: [NativeVehicleDynamics.WheelSnapshot] { groundVehicle?.output?.wheels ?? [] }
    private var ownVehicleWheelClocks:[Double] {
        if groundVehicle?.active == true{return groundVehicle?.wheelAnglesDouble ?? []}
        if let snapshot=pendingVehicleSnapshot{return [snapshot.frontSpin,snapshot.rearSpin,snapshot.frontSpin,snapshot.rearSpin]}
        return groundVehicle?.wheelAnglesDouble ?? []
    }
    var nativeVehicleWheelAngles: [Float] {ownVehicleWheelClocks.map(Float.init)}
    var nativeBikeLean: Float { groundVehicle?.bikeLean ?? 0 }
    var nativeBikeDrop: [Float] { groundVehicle?.bikeDrop ?? [] }
    var nativeBicyclePedal: Int { groundVehicle?.bicyclePedal ?? 0 }
    var nativeBicycleCrank: Float { groundVehicle?.bicycleCrank ?? 0 }
    var nativeBicycleHop: Float { groundVehicle?.bicycleHop ?? 0 }
    var nativeBikeFullLean: Float { groundVehicle?.bikeFullLean ?? 0 }
    var nativeRotorTurning: Float { groundVehicle?.rotorTurning ?? 0 }
    var nativeVehicleAudioSnapshot:NativeGroundVehicle.AudioSnapshot? {groundVehicle?.audioSnapshot()}
    func takeVehicleHullAudio()->NativeGroundVehicle.HullAudio? {groundVehicle?.takeHullAudio()}
    var audioEar:SIMD3<Float> {legacyCameraSample?.active == true ? legacyCameraSample!.pose.eye:gameCameraFrame?.source ?? camera}
    var trafficVehicleAudioSources:[NativeVehicleAudioSpatial.Source] {
        NativeVehicleAudioSpatial.trafficSources(presentedAmbientTraffic.map{
            .init(id:$0.identity.id,model:$0.identity.model,gtaPosition:SIMD3<Float>($0.body.position),
                heading:$0.body.heading,pitch:$0.body.pitch,speed:$0.speed,flags:$0.flags,built:true,shown:true)
        },listener:audioEar) + displacedPoliceVehicleAudioSources
    }

    private var displacedPoliceVehicleAudioSources: [NativeVehicleAudioSpatial.Source] {
        guard let pursuit = installedRoadPursuit else { return [] }
        return installedTrafficDrivers.keys.sorted().compactMap { id in
            guard let driver = installedTrafficDrivers[id], let trafficID = driver.policeTrafficID,
                  !driver.dead, driver.exitSide == nil, let model = UInt16(driver.vehicleModel), pursuit.admits(model: model),
                  let frame = sharedVehicleFrame(id: id), let body = groundVehicle?.otherVehicle(id),
                  body.health > 0, body.burning != true else { return nil }
            return .init(identity: .traffic(trafficID), model: Int(model), gtaPosition: body.position,
                         heading: Double(frame.vehicle.heading), pitch: Double(frame.vehicle.pitch),
                         roll: Double(frame.vehicle.roll), speed: Double(frame.speed), health: Double(body.health),
                         horn: false, siren: true)
        }
    }
    var audioForward:SIMD3<Float> {legacyCameraSample?.active == true ? simd_normalize(legacyCameraSample!.pose.target-legacyCameraSample!.pose.eye):gameCameraFrame.map{simd_normalize($0.target-$0.source)} ?? aimDirection}
    func remoteVehicleAudioTop(_ model:String)->Double? {groundVehicle?.remoteAudioTop(model:model)}
    var nativeAircraftNozzle: Float? {
        if activeVehicleModel == "520", let kit = entryFlightKit, kit.indices.contains(5) { return kit[5] * 5000 }
        return groundVehicle?.aircraftNozzle
    }
    var nativeLandingGearUp: Bool {
        if let kit = entryFlightKit, kit.indices.contains(6) { return kit[6] == 1 }
        return groundVehicle?.landingGearUp ?? false
    }
    var hasLandingGear: Bool { [476,519,577,520,553,592].contains(Int(activeVehicleModel) ?? 0) }
    var hasJetNozzle: Bool { activeVehicleModel == "520" }
    var hasVehicleHorn: Bool { driving && !isPassenger && !["plane","helicopter","bicycle"].contains(vehicleKind) }
    func toggleLandingGear() { groundVehicle?.setLandingGear(!(groundVehicle?.landingGearUp ?? false)) }
    private(set) var vehicleKind = "car"
    private var vehiclePitch: Float = 0
    private var flightVerticalSpeed: Float = 0
    private var flightStartHeight: Float = 0
    private var waterHeight: Float = 0
    private(set) var steeringInput: Float = 0
    private var vehicleLeanInput: Float = 0
    private var ownClip = "idle_stance"
    private var ownClipTime: Double = 0
    private var locomotionClip = "idle_stance"
    private var locomotionTime: Double = 0
    private var manualAnimation = false
    private var manualAnimationSerial = 0
    private var pedestrian = NativePedestrianMotion()
    var health = 100 {
        didSet {
            if health<=0 {personalFlight.stop();personalFlight.wear(false);hasParachute=false}
            if health > 0 && oldValue <= 0 {
                swimController.revive();stamina.reset();sprintController.reset()
            }
        }
    }
    var crouching = false
    private(set) var swimming = false
    private(set) var underwater = false
    var onCollision: ((Float) -> Void)?
    var onLand: (() -> Void)?
    var onSplash: (() -> Void)?
    var onVehicleLostInWater:(()->Void)?
    var onVehicleWrecked:(()->Void)?
    var onBikeEjection:((NativeBikeEjection.Event)->Void)?
    var onVehicleExplosion: ((SIMD3<Float>) -> Void)?
    var onVehicleMove: ((String,[String:Any]) -> Void)?
    var canSimulateUnoccupiedVehicle:((String)->Bool)?
    /// Exact solver body coordinates; the legacy boundary applies the DFF
    /// model-origin offset and converts per-second momentum to 50Hz units.
    func unoccupiedVehicleState(_ id:String)->[String:Any]? {
        guard let state=groundVehicle?.otherVehicle(id),
              let q=try?NativeSAMPVehicleCoordinates.rotation(native:state.physicalPose.rotation)else{return nil}
        func array(_ p:SIMD3<Float>)->[Float]{[p.x,p.y,p.z]}
        return ["position":array(state.position),"rotation":[q.x,q.y,q.z,q.w],
                "velocity":array(state.velocity),"angularVelocity":array(state.angularVelocity),"hp":state.health]
    }
    var onContactAudio: (([NativeVehicleDamageController.Collision],NativeVehicleDamage.Body) -> Void)?
    var onLocalImpact:((Int)->Void)?
    var onLocalHealth: ((Int) -> Void)?
    /// Explicit native fatal cause; an untyped zero-health update cannot
    /// distinguish a wreck explosion from a fall or another scripted death.
    var onLocalFatal:((Int)->Void)?
    /// Original-world fractional damage bypasses the integral self-host ACK
    /// adapter. Weapon53 is drowning and54 is falling; both bypass armour.
    var onLocalDamage: ((Double,Int) -> Void)?
    var onInstalledBlast: ((Int, SIMD3<Float>) -> Void)?
    var onInstalledTrafficDisplaced: ((RemoteVehicle) -> Void)?
    var onParachuteUsed: (() -> Void)?
    private var actionTimeRemaining: Float = 0
    private var actionClip = ""
    var equippedWeapon = 0 {didSet{
        if oldValue != equippedWeapon {meleeStyles.resetSelection();meleeInput.cancel();footLocomotion.cancelFightingMovement()}
        weaponFlashes.select(identity:"own",weapon:equippedWeapon)
    }}
    /// Native utility-gear policy auto-selects the granted bag during a fall.
    /// The visual model and wire must agree. The full browser utility slot and
    /// mid-chute selection are still separate from the server's ammo inventory.
    var effectiveWireWeapon:Int {
        let carried=personalFlight.chuting ? 46:equippedWeapon
        return NativeWeaponAttachment.selectedWeapon(carried,swimming:swimming,
            jetpackFlying:personalFlight.flying,armWeapon:footWeaponDefinitions[carried]?.arm == true)
    }
    var weaponTriggerHeld = false
    var weaponReloading = false
    var weaponReady = true
    var onFootstep: ((String) -> Void)?
    /// Fixed-step animation events own firing time; the inventory/network
    /// consumer can synchronously update weaponReady before the next substep.
    var onFootWeaponShot: ((Int,Bool) -> Bool)?
    var onSpatialWeaponShot:((Int,SIMD3<Double>)->Void)?
    var onBulletPass:((NativeBulletPass.Event)->Void)?
    /// A successfully admitted task replaced an active reload animation.
    var onReloadTaskCancelled: (() -> Void)?
    /// A movement task took ownership of an active aim latch. The input/HUD
    /// owner must retire it before another internal fixed step can return foot.
    var onFootAimCancelled: (() -> Void)?
    private var acceptedStreamShot=false
    private var acceptedStreamRay:(weapon:Int,origin:SIMD3<Float>,direction:SIMD3<Float>)?
    var aiming = false
    var driving = false
    var remoteServerTimeOffsetMilliseconds: Double?
    private let ambientPedestrians=NativeAmbientPedestrians()
    private var ambientPathTask:NativeResourceTask?
    var hostedPopulationConnection: (origin: ServerAddress, request: NativeResourceTransport.BoundedFactory)?
    private var ambientPathPreparing = false
    private var ambientPathToken=UUID()
    private var ambientPathSource:String?
    private var ambientPathRetryAfter:Double=0
    private var ambientAnimations:[UInt16:(identity:String,animation:NativeAmbientPedestrianAnimation)]=[:]
    private var ambientGround:[UInt16:(identity:String,z:Double,time:Double)]=[:]
    private var ambientBodies:NativeAmbientPedestrianBodies?
    private(set) var presentedAmbientPedestrians:[NativeAmbientPedestrians.Frame]=[]
    private let ambientTraffic=NativeAmbientTrafficScene()
    private var ambientTrafficBodies:NativeAmbientTrafficBodies?
    private var ambientRoadTask:NativeResourceTask?
    private var ambientRoadPreparing = false
    private var nearbyHostedCars: [(UInt16, SIMD3<Float>)] = []
    private var ambientRoadToken=UUID()
    private var ambientRoadRetryAfter:Double=0
    private(set) var presentedAmbientTraffic:[NativeAmbientTrafficScene.Frame]=[]
    private var trafficOccupantCatalog:(source:String,value:NativeTrafficOccupants.Catalog)?
    private var trafficOccupantTask:NativeResourceTask?
    private var trafficOccupantToken=UUID()
    private var trafficOccupantSource:String?
    private var trafficOccupantRetryAfter:Double=0
    private var trafficGangs:[NativeTrafficOccupants.Gang]=[]
    private var trafficOccupantSeats:[NativeTrafficOccupants.Seat]=[]
    private var trafficRiderOwners:[String:NativeTrafficRiderActor]=[:]
    private let trafficRiderRetention=NativeTrafficRiderRetention<NativeTrafficRiderActor>()
    private struct AmbientFootBlend {
        let actor:NativeSkeletalActor,pose:NativeSkeletalActor.Pose
        let root:(turn:simd_quatf,place:SIMD3<Float>)
        let feet:SIMD3<Double>,start:Double
    }
    private struct TrafficPedestrianArrival {
        let serial:UInt64,destination:NativeTrafficRiderHandoff.Destination
        let actor:NativeSkeletalActor,pose:NativeSkeletalActor.Pose,model:simd_float4x4
        let feet:SIMD3<Double>,heading:Double
        var acceptedAt:Double?,shown=false
        var blend:AmbientFootBlend?
    }
    private var trafficPedestrianArrivals:[NativeTrafficRiderHandoff.Destination:TrafficPedestrianArrival]=[:]
    private var trafficRiderDestinations:[UInt64:NativeTrafficRiderHandoff.Destination]=[:]
    private var trafficRiderClaimed:Set<NativeTrafficRiderHandoff.Destination>=[]

    private var trafficOccupantDrawn:[String:String]=[:]
    var remotePlayers: [RemotePlayer] = [] { didSet {
        recordLocalShotPlayerOwners()
        weaponFlashes.retain(Set(remotePlayers.map(\.id)).union(["own"]))
        for player in remotePlayers {
            weaponFlashes.select(identity:player.id,weapon:Self.remoteAppearanceIsFoot(code:player.code,ridingVehicleID:player.ridingVehicleID) ? player.weapon:0)
        }
        humanShots.retain(Set(remotePlayers.map(\.id)))
        recordRemoteAnimationPackets()
        recordRemoteFootPackets()
        if remotePlayers.contains(where:{$0.skin==0}){ensureFixedCJ()}
    } }
    private var remoteFootMotions: [String:(identity:String,serial:Double,motion:NativeRemoteFootMotion<RemotePlayer>)] = [:]
    private var remoteFootPresentation: [String:RemotePlayer] = [:]
    private var remoteFootPresentationTime: Double?
    /// One presentation snapshot supplies drawing, targeting and effects.
    /// Authoritative network rows and vehicle physics remain independent.
    var presentedRemotePlayers: [RemotePlayer] {
        remotePlayers.map { player in
            guard Self.remoteAppearanceIsFoot(code:player.code,ridingVehicleID:player.ridingVehicleID) else{return player}
            if let support=remoteSupportPosition(player) {
                var attached=player;attached.position=support;return attached
            }
            var presented=remoteFootPresentation[player.id] ?? player
            // Protection is current metadata, independent of buffered motion
            // and the sender clock used to suppress duplicate pose samples.
            presented.passive=player.passive
            if let yaw = player.legacyAimYaw, player.weapon == presented.weapon {
                presented.legacyAimYaw = yaw
                presented.aim = player.aim
                presented.shotCount = player.shotCount
            }
            presented.weaponSkills = player.weaponSkills
            presented.legacyFightingStyle=player.legacyFightingStyle
            presented.legacyMeleeKeys=player.legacyMeleeKeys
            if let stream = player.legacyStream {
                presented.legacyStream = (stream.receivedAt, stream.firing && player.weapon == presented.weapon)
            }
            return presented
        }
    }
    /// Living-target owners share current passive admission. Rendering, radar,
    /// visible effects and fallen-body melee keep the full presented roster.
    /// Each consumer still applies its role, life, range and resource checks.
    var nonPassiveRemotePlayers:[RemotePlayer] {
        presentedRemotePlayers.filter{!$0.passive}
    }
    /// A buffered living pose is not targetable after the newest row is dead;
    /// a new living row also waits for its displayed pose to recover. Vehicle
    /// occupants have their separate body/seat queries.
    var livingRemotePlayers:[RemotePlayer] {
        let latestLiving=Set(remotePlayers.filter{$0.life>0}.map(\.id))
        return nonPassiveRemotePlayers.filter {
            $0.life>0 && latestLiving.contains($0.id) && $0.code.hasPrefix("s") && $0.ridingVehicleID==nil
        }
    }
    private var remoteDrawDistance:Float {
        guard equippedWeapon==34,let frame=gameCameraFrame,frame.hidesPlayer,
              let range=NativeLocalShots.scopedRange(camera:SIMD3<Double>(frame.aimSource ?? frame.source),feet:SIMD3<Double>(shotFeet))else{return 130}
        // Include the classic body bounds around the root at the ray's end.
        return Float(max(130,range+2))
    }
    private struct RegisteredTrafficDriver {
        let car:String,skin:Int
        var action:Int,wasDead:Bool,finished=false
        var pullTime:Double?,finishedAt:Double?,doorOpen=false,frozen:simd_float4x4?
    }
    private var registeredTrafficDrivers:[String:RegisteredTrafficDriver]=[:]
    private var releasedTrafficDrivers:[UInt16:(car:String,skin:UInt16,seed:UInt8,time:Double)]=[:]
    private var releasedTrafficBlends:[NativeTrafficRiderHandoff.Destination:AmbientFootBlend]=[:]

    func receiveReleasedTrafficDriver(car:String,id:UInt16,skin:UInt16,seed:UInt8) {
        let now=riderMonotonicNow()
        releasedTrafficDrivers=releasedTrafficDrivers.filter{now-$0.value.time<5}
        guard releasedTrafficDrivers.count<64 else{return}
        releasedTrafficDrivers[id]=(car,skin,seed,now)
    }
    private(set) var installedLastTrafficPull:String?
    private var observedReleasedDriver:(destination:NativeTrafficRiderHandoff.Destination,car:String,skin:UInt16)?
    private(set) var installedLastDriverRecovery:String?
    private final class InstalledTrafficDriver {
        struct Pullout {
            let animation: NativeRiderDefinitions.DriverEjection
            let time: Double
            let transform: simd_float4x4
            let landing: SIMD3<Float>
            let landingAdjustment: SIMD3<Float>
            let heading: Float
            let danger: SIMD3<Double>
        }

        let generation: UInt64
        let skin: Int
        let vehicleModel: String
        let leavesAfterBlast: Bool
        let policeTrafficID: UInt16?
        var police: Bool { policeTrafficID != nil }
        var playback: NativeRiderPlayback?
        var previousPose: NativeSkeletalActor.Pose?
        var capturedPose: NativeSkeletalActor.Pose?
        var presented: (name: String, pose: NativeSkeletalActor.Pose, transform: simd_float4x4, frame: NativeRiderPlayback.Frame)?
        var lastUpdate: Double?
        var nextClearanceCheck = 0.0
        var exitSide: Int?
        var pullout: Pullout?
        var exitingForPursuit = false
        var health = 100.0
        var gunfireDanger: SIMD3<Double>?
        var dead: Bool { health <= 0 }

        init(generation: UInt64, skin: Int, vehicleModel: String, leavesAfterBlast: Bool, policeTrafficID: UInt16?) {
            self.generation = generation
            self.skin = skin
            self.vehicleModel = vehicleModel
            self.leavesAfterBlast = leavesAfterBlast
            self.policeTrafficID = policeTrafficID
        }
    }
    private var installedTrafficDrivers: [String: InstalledTrafficDriver] = [:]
    private var nextPatrolStopCheck = 0.0
    var remoteVehicles: [RemoteVehicle] = [] {didSet{recordLocalShotRegisteredOwners();receiveRegisteredTrafficDrivers()}}
    var currentVehicleID: String?
    var objective: SIMD2<Float>?
    var onStatus: ((String) -> Void)?
    private(set) var installedVehicleGeneration = 0
    private var nextInstalledVehicleStream: TimeInterval = 0
    var onFrame: (() -> Void)?
    private var installedSection: NativeInstalledWorldSection? {
        didSet { if oldValue !== installedSection { synchronizeLegacyStockSource() } }
    }
    private var installedCivilianPopulation: NativeInstalledCivilianPopulation?
    private var installedCivilianExitBlends:[UInt64:(actor:ObjectIdentifier,pose:NativeSkeletalActor.Pose,
        root:(turn:simd_quatf,place:SIMD3<Float>)?,feet:SIMD3<Double>,started:Double)]=[:]
    private var installedPedestrianVehicleContact: NativePedestrianVehicleContact?
    private var installedTrafficPopulation: NativeInstalledTrafficPopulation?
    private var installedWeaponPickups: [NativeInstalledWorldSection.WeaponPickup] = []
    private var installedGoodiePickups: [NativeOriginalZoneInitialization.GoodiePickup] = []
    private var collectedWeaponPickups: [Int: TimeInterval] = [:]
    private(set) var installedPickupModel: Int?
    private(set) var installedBlastTrace = "none"
    private(set) var installedThrowTrace = "none"
    private let installedPedestrianLoader = DispatchQueue(label: "zgtasa.installed-pedestrians", qos: .userInitiated)
    private var nextInstalledPedestrianStream: TimeInterval = 0
    private var streamedPedestrians = Set<Int>()
    private var failedInstalledPedestrians = Set<Int>()
    private var desiredInstalledPedestrians: [Int] = []
    private var installedPedestrianLoad: UUID?
    private var installedWalkAvatar: NativeInstalledWalkAvatar?
    private var installedActors: [String: NativeInstalledWalkAvatar] = [:]
    private(set) var installedAvatarEncoded = false
    private(set) var installedSeatedDriverEncoded = false
    private(set) var installedSeatedPassengerEncoded = false
    private(set) var installedRemoteAvatarsEncoded = 0
    private(set) var installedRemoteSeatDraws = Set<String>()
    private(set) var installedRemoteDriveByDraws = Set<String>()
    private(set) var installedHostedNPCDraws = Set<String>()
    private(set) var installedHostedTrafficDraws = Set<String>()
    private(set) var installedHostedSeatDraws = Set<String>()
    private(set) var installedCiviliansEncoded = 0
    private(set) var installedFleeingCiviliansEncoded = 0
    private(set) var isolatedCivilianHazards: [String] = []
    private(set) var isolatedPoliceDraws: [String] = []
    private(set) var isolatedPoliceHandoff = ""
    private(set) var isolatedPatrolStop = ""
    private(set) var installedVehiclePedestrianImpactTrace = ""
    private(set) var installedLocalTrafficImpactTrace = ""
    var installedCivilianTrace: String {
        guard let walker = installedCivilianPopulation?.walkers.first(where: { $0.walkBlend > 0.5 }) else { return "" }
        return String(format: "%llu,%d,%.3f,%.3f", walker.id, walker.model, walker.feet.x, walker.feet.y)
    }
    var isolatedCivilianPositions: String {
        installedCivilianPopulation?.walkers.filter { $0.health > 0 && !$0.isDown }.map { walker in
            String(format: "%llu,%.3f,%.3f,%.3f", walker.id, walker.feet.x, walker.feet.y, walker.feet.z)
        }.joined(separator: "|") ?? ""
    }
    var isolatedParkedConditions: String {
        guard recordIsolatedDrawing, installedOffline, let groundVehicle else { return "" }
        return remoteVehicles.lazy.compactMap { [self] vehicle -> String? in
            guard let snapshot = groundVehicle.otherVehicle(vehicle.id),
                  simd_distance_squared(snapshot.position, position) < 225 else { return nil }
            let point = snapshot.position
            return String(format: "%@,%.3f,%.3f,%.3f,%d,%d,%d", vehicle.id, point.x, point.y, point.z,
                          snapshot.health, snapshot.dynamic ? 1 : 0, snapshot.burning == true ? 1 : 0)
        }.prefix(12).joined(separator: "|")
    }

    var isolatedTrafficRoadDrivers: String {
        guard recordIsolatedDrawing, installedOffline, let groundVehicle else { return "" }
        return installedTrafficDrivers.keys.sorted().compactMap { id -> String? in
            guard let car = groundVehicle.otherVehicle(id), car.followingRoad else { return nil }
            return String(format: "%@,%.3f,%.3f,%.3f,%.3f,%d",
                          id, car.position.x, car.position.y, car.position.z, simd_length(car.velocity), car.health)
        }.joined(separator: "|")
    }

    var isolatedTrafficRoadStates: String {
        guard recordIsolatedDrawing, installedOffline, let groundVehicle else { return "" }
        return installedTrafficDrivers.keys.sorted().compactMap { id -> String? in
            guard let car = groundVehicle.otherVehicle(id),
                  let driver = groundVehicle.others.offlineDriverDiagnostics(id: id) else { return nil }
            return String(format: "%@,%.3f,%.3f,%.3f,%.3f,%.3f,%.3f,%d,%d,%d,%d",
                          id, car.position.x, car.position.y, car.position.z, car.heading, car.pitch, car.roll,
                          car.health, driver.attached ? 1 : 0, driver.wheels, car.dynamic ? 1 : 0)
        }.joined(separator: "|")
    }
    var isolatedTearGasPositions: String {
        guard recordIsolatedDrawing, installedOffline else { return "" }
        return weaponEffects.projectiles.lazy.filter { $0.weapon == 17 }.prefix(8).map { projectile in
            String(format: "%llu,%.3f,%.3f,%.3f,%d", projectile.id, projectile.position.x,
                   projectile.position.y, projectile.position.z, projectile.lying ? 1 : 0)
        }.joined(separator: "|")
    }
    private(set) var installedRoadVehiclesEncoded = 0
    private(set) var installedTrafficTrace = ""
    private(set) var isolatedMovingTraffic: [String] = []
    private(set) var isolatedRoadPursuit: [String] = []
    private(set) var isolatedTrafficBlast = ""
    private(set) var isolatedTrafficCollision = ""
    private(set) var isolatedOfflineTrafficDriverDraws: Set<String> = []
    private(set) var isolatedEscapedTrafficDriver = ""
    private(set) var isolatedTrafficDriverShot = ""
    private(set) var installedHeldWeaponsEncoded: Set<Int> = []
    private var installedSectionCollision: NativeInstalledSectionCollision?
    private var installedExteriorCollision: NativeInstalledSectionCollision?
    private var installedPlayerMode: NativeInstalledPlayerMode? {
        didSet {
            swimController.usesOriginalStrokeControl = usesClassicPlayerMovement
            _ = groundVehicle?.world.setOriginalGravityProfile(usesClassicPlayerMovement)
            configureInstalledStamina()
            configureInstalledBreath()
        }
    }
    private func configureInstalledStamina() {
        // Original Stats.Init starts at100. The qualified original SA-MP
        // reference initializes999; body-stat progression remains separate.
        let stat: Double? = installedPlayerMode == .classicMultiplayer ? 999 : usesClassicPlayerMovement ? 100 : nil
        if stamina.selectOriginalProfile(staminaStat: stat) { sprintController.reset() }
    }
    private func configureInstalledBreath() {
        // Qualified PC defaults: Stats.Init100/0; stock SA-MP999/999.
        // The independent/browser destination retains its own1150 policy.
        let stat: Double? = installedPlayerMode == .classicMultiplayer ? 999 : usesClassicPlayerMovement ? 100 : nil
        let lung = installedPlayerMode == .classicMultiplayer ? 999 : 0
        swimController.selectOriginalBreathProfile(staminaStat: stat, lungCapacity: lung)
    }
    private var installedOffline: Bool { installedPlayerMode == .offline }
    private var usesClassicPlayerMovement: Bool { installedPlayerMode?.usesClassicMovement == true }
    var installedNetworkView: (() -> (playerPlaced: Bool, sceneVisible: Bool))?
    private var installedSceneryFocus: SIMD3<Float>? {
        if let view = installedNetworkView?(), !view.playerPlaced {
            if let sample = legacyCameraSample, sample.active { return sample.pose.eye }
            // Before the server places us, the provisional foot position only
            // matters if the class or server UI actually exposes that view.
            if !view.sceneVisible { return nil }
        }
        return driving ? vehicleWirePosition : camera
    }
    private var waitsForInteriorDoorDeparture = false
    private var installedSectionCompletion: ((Result<Void,Error>) -> Void)?
    private var installedGameplayFrameRequest = UUID()
    private var installedRecovery: NativeInstalledSectionCollision.FootRecovery?
    private(set) var restoredInstalledWalkResume = false
    private var installedWalkSafeFeet: SIMD3<Float>? { installedRecovery?.point }
    private(set) var usesInstalledGameplay = false
    private var usesInstalledRailParking = false
    private(set) var installedGameplayFrameCompleted = false
    private var lastInstalledStreamIssue: String?
    var installedSpawnIssue: String? { installedGameplayFrameCompleted ? nil : installedSection?.streamIssue }
    var submittedPersonalScenery: Set<Int> { installedSection?.submittedPersonalModelIDs ?? [] }

    var installedResidency: (models: Int, placements: Int, bodies: Int) {
        (installedSection?.residentModelCount ?? 0, installedSection?.residentPlacementCount ?? 0,
         installedSectionCollision?.owner.instanceCount ?? 0)
    }
    var onInstalledWalkTick: ((Float) -> Void)?
    var canWalkInstalledSection: Bool { installedSectionCollision != nil }
    var installedWalkGrounded: Bool { installedRecovery?.grounded == true && character?.state.grounded == true }
    var installedShoulderCamera: Bool {
        guard usesInstalledGameplay, let frame = gameCameraFrame, frame.aimSource != nil,
              !frame.hidesPlayer, ownCameraVisibility.opacity > 0.9,
              simd_distance(frame.source, footPresentationPosition + SIMD3(0, 0, 1.5)) > 1 else { return false }
        let right = SIMD3<Float>(cos(frame.heading), -sin(frame.heading), 0)
        return simd_dot(frame.source - footPresentationPosition, right) > 0.15
    }
    var installedRoadCameraView: String? {
        guard usesInstalledGameplay, driving, gameCameraFrame != nil else { return nil }
        return gameCamera.vehicleViewName
    }

    var installedWalkResume: NativeInstalledWalkResume? {
        guard case .ground(let feet) = installedRecovery else { return nil }
        let area = installedGameplayArea
        let interior = area == 0 ? nil : UInt8(exactly: area)
        let exteriorDoor = installedSection.flatMap { $0.activeExteriorDoor > 0 ? UInt8(exactly: $0.activeExteriorDoor) : nil }
        return .init(feet: feet, facing: actorHeading, cameraHeading: heading, cameraPitch: cameraPitch,
                     interior: interior, exteriorDoor: exteriorDoor, interiorRoom: installedSection?.activeRoom)
    }

    func beginInstalledWalk(resuming saved: NativeInstalledWalkResume? = nil, serverFeet: SIMD3<Float>? = nil, serverHeading: Float? = nil, ground: Bool = false) throws -> SIMD3<Float> {
        guard let collision = installedSectionCollision, let character else {
            throw NativeRenderWareCollisionWorld.Failure.invalid("install a map section with original collision first")
        }
        let excluded: Set<UInt64> = [character.queries.walker, character.queries.probe]
        if let destination = serverFeet ?? saved?.feet, collision.containsMappedPosition(destination) {
            try collision.stream(near: destination, retaining: installedSection?.startingPoint, force: true)
        }
        let restoredFeet = saved.flatMap { collision.restoredFeet(near: $0.feet, excluding: excluded) }
        let placement: NativeInstalledSectionCollision.NetworkPlacement
        if let serverFeet {
            let water = !ground && installedSection?.activeRoom == nil
                ? installedSection?.exteriorSurface(at: serverFeet, collision: collision)?.height : nil
            guard let resolved = collision.networkPlacement(at: serverFeet, excluding: excluded, ground: ground, waterLevel: water) else {
                throw NativeRenderWareCollisionWorld.Failure.invalid("the server placed you outside the supported area in your installed streets")
            }
            placement = resolved
        } else {
            let feet = try restoredFeet ?? collision.walkingSpawn(excluding: excluded)
            placement = .init(feet: feet, recovery: .ground(feet), grounded: true)
        }
        let spawn = placement.feet
        let restored = serverFeet == nil && restoredFeet != nil ? saved : nil
        restoredInstalledWalkResume = restored != nil
        teleport(x: spawn.x, y: spawn.y, z: spawn.z, direction: serverHeading ?? restored?.facing ?? 0)
        if let restored {
            gameCamera.resetFoot(heading: restored.cameraHeading, pitch: restored.cameraPitch)
            heading = gameCamera.heading
            cameraPitch = gameCamera.pitch
        }
        character.reset(feet: spawn, grounded: placement.grounded)
        characterActive = true
        installedRecovery = placement.recovery
        view.enableSetNeedsDisplay = false
        view.isPaused = false
        return spawn
    }

    /// The full game controller owns input and runs move() on its display link.
    /// All positions and headings use the same GTA world coordinates as multiplayer.
    @discardableResult
    func beginInstalledGameplay(section: NativeInstalledWorldSection, avatar: NativeInstalledWalkAvatar?,
                                resuming saved: NativeInstalledWalkResume? = nil,
                                playerMode: NativeInstalledPlayerMode) throws -> SIMD3<Float> {
        guard server == nil, meshes.isEmpty, installedSection == nil else {
            throw NativeRenderWareCollisionWorld.Failure.invalid("another map source is already attached to this renderer")
        }
        guard let avatar else {
            throw NativeRenderWareCollisionWorld.Failure.invalid("this installation has no playable original pedestrian")
        }
        guard let collision = try section.registerCollision(in: groundVehicle?.world, streaming: true), character != nil else {
            throw NativeRenderWareCollisionWorld.Failure.invalid("this map has no installed walkable collision")
        }
        installedPlayerMode = playerMode
        bindInstalledSection(section, avatar: avatar, collision: collision)
        usesInstalledGameplay = true
        let offline = installedOffline
        character?.queries.usesInstalledGroundMaterials = offline
        offlinePresentationActive = false
        if offline {
            offlineWorldClock = .init(restored: saved?.worldClockMilliseconds, epochMilliseconds: Date().timeIntervalSince1970 * 1000)
        }
        usesInstalledRailParking = offline
        gameCamera.setInstalledWorldProfile(true)
        requestInstalledGameplayFrame(section)
        do {
            let feet: SIMD3<Float>
            if offline, let saved, let area = saved.interior, area != 0 {
                feet = try beginInstalledWalk()
                if let restored = try? placeInstalledPlayer(at: saved.feet, heading: saved.facing, interior: Int(area),
                    arrival: .restoring(room: saved.interiorRoom, exteriorDoor: Int(saved.exteriorDoor ?? 0))) {
                    gameCamera.resetFoot(heading: saved.cameraHeading, pitch: saved.cameraPitch)
                    heading = gameCamera.heading
                    cameraPitch = gameCamera.pitch
                    waitsForInteriorDoorDeparture = true
                    restoredInstalledWalkResume = true
                    return restored
                }
            } else {
                feet = try beginInstalledWalk(resuming: saved)
            }
            if offline { section.stream(near: feet) }
            return feet
        } catch {
            endInstalledGameplay()
            throw error
        }
    }

    private func requestInstalledGameplayFrame(_ section: NativeInstalledWorldSection) {
        let request = UUID()
        installedGameplayFrameRequest = request
        installedGameplayFrameCompleted = false
        installedSectionCompletion = { [weak self, weak section] result in
            guard let self, let section, self.usesInstalledGameplay, self.installedSection === section,
                  self.installedGameplayFrameRequest == request else { return }
            switch result {
            case .success: self.installedGameplayFrameCompleted = true
            case .failure(let error): self.onStatus?("Original map rendering failed. " + error.localizedDescription)
            }
        }
    }

    /// Admission happens before touching the current foot state or an owned car.
    func supportsInstalledInterior(_ area: Int) -> Bool { installedSection?.supportsInterior(area) == true }
    func containsInstalledRoom(_ area: Int, at point: SIMD3<Float>) -> Bool {
        installedSection?.interiorRoom(in: area, near: point, preferred: nil) != nil
    }
    var installedGameplayArea: Int { installedSection?.activeInterior ?? 0 }

    @discardableResult
    func placeInstalledNetworkPlayer(at point: SIMD3<Float>, heading: Float?, interior: Int = 0, ground: Bool = false) throws -> SIMD3<Float> {
        try placeInstalledPlayer(at: point, heading: heading, interior: interior, arrival: .network(ground: ground))
    }

    private enum InstalledArrival {
        case network(ground: Bool)
        case doorway(room: String?, exteriorDoor: Int)
        case restoring(room: String?, exteriorDoor: Int)
    }

    @discardableResult
    private func placeInstalledPlayer(at point: SIMD3<Float>, heading: Float?, interior: Int, arrival: InstalledArrival) throws -> SIMD3<Float> {
        guard usesInstalledGameplay, point.x.isFinite, point.y.isFinite, point.z.isFinite, heading?.isFinite != false,
              let section = installedSection, let character else {
            throw NativeRenderWareCollisionWorld.Failure.invalid("the requested multiplayer area is unavailable in this installation")
        }
        let preferredRoom: String?
        let exteriorDoor: Int
        switch arrival {
        case .network:
            preferredRoom = nil
            exteriorDoor = 0
        case .doorway(let room, let entrance), .restoring(let room, let entrance):
            preferredRoom = room
            exteriorDoor = entrance
        }
        let room = interior == 0 ? nil : section.interiorRoom(in: interior, near: point, preferred: preferredRoom)
        guard interior == 0 || room != nil else {
            throw NativeRenderWareCollisionWorld.Failure.invalid("the requested room is unavailable in this installation")
        }
        let candidate: NativeInstalledSectionCollision?
        if room == nil { candidate = installedExteriorCollision }
        else if section.activeRoom == room { candidate = installedSectionCollision }
        else { candidate = try section.registerCollision(in: groundVehicle?.world, streaming: true, room: room) }
        guard let collision = candidate else { throw NativeRenderWareCollisionWorld.Failure.invalid("the requested multiplayer area has no verified collision") }
        var excluded: Set<UInt64> = [character.queries.walker, character.queries.probe]
        if installedOffline, room != nil, let groundVehicle {
            excluded.formUnion(groundVehicle.otherColliders)
            excluded.formUnion(ambientTrafficBodies?.colliders ?? [])
        }
        if let previousRoom = section.activeRoom, previousRoom != room,
           let previousCollision = installedSectionCollision {
            // The current room remains registered until the destination is accepted.
            // Its geometry must not block clearance in the new area.
            excluded.formUnion(previousCollision.activeColliderIDs)
        }
        let waterLevel: Float?
        if room == nil, case .network(ground: false) = arrival {
            waterLevel = section.exteriorSurface(at: point, collision: collision)?.height
        } else { waterLevel = nil }
        guard collision.containsMappedPosition(point) || waterLevel != nil else {
            let requiresGround: Bool
            if case .network(ground: true) = arrival { requiresGround = true } else { requiresGround = false }
            throw NativeRenderWareCollisionWorld.Failure.invalid(section.unavailableNetworkPosition(point, requiresGround: requiresGround))
        }
        try collision.stream(near: point, retaining: camera, force: true)
        let resolved: NativeInstalledSectionCollision.NetworkPlacement?
        switch arrival {
        case .network(let ground):
            resolved = collision.networkPlacement(at: point, excluding: excluded, ground: ground, waterLevel: waterLevel)
        case .restoring:
            resolved = collision.networkPlacement(at: point, excluding: excluded, ground: true)
                ?? collision.doorwayPlacement(at: point, excluding: excluded)
        case .doorway:
            resolved = collision.doorwayPlacement(at: point, excluding: excluded)
        }
        guard let placement = resolved else {
            if collision === installedSectionCollision { try collision.stream(near: camera, force: true) }
            throw NativeRenderWareCollisionWorld.Failure.invalid("the multiplayer placement has no clear original ground in this installation")
        }
        if driving { revokeVehicleForServerPlacement() }
        section.activateInterior(room, via: exteriorDoor, warmStreet: installedOffline)
        if installedOffline, room != nil { retireInstalledStreetTraffic() }
        if installedCivilianPopulation != nil { ambientBodies?.removeAll() }
        installedCivilianPopulation?.enterArea(section.activeInterior, at: installedPopulationSeconds)
        installedSectionCollision = collision
        let feet = placement.feet
        teleport(x: feet.x, y: feet.y, z: feet.z, direction: heading)
        character.reset(feet: feet, grounded: placement.grounded)
        characterActive = true
        installedRecovery = placement.recovery
        requestInstalledGameplayFrame(section)
        return feet
    }

    func advanceInstalledInteriorDoor() throws -> Bool {
        guard installedOffline, health > 0, installedWalkGrounded, !driving, !swimming, !isClimbing, !personalFlight.on,
              let doorway = installedSection?.interiorDoorway(near: position) else { return false }
        let door = doorway.door, destination = doorway.arrival
        let offset = position - door.entrance
        let angle = door.entranceAngle * Float.pi / 180
        let horizontal = SIMD2(offset.x * cos(angle) - offset.y * sin(angle), offset.x * sin(angle) + offset.y * cos(angle))
        let withinDoor = abs(offset.z) < 1 && abs(horizontal.x) <= door.entranceSize.x / 2 && abs(horizontal.y) <= door.entranceSize.y / 2
        guard withinDoor else { waitsForInteriorDoorDeparture = false; return false }
        guard !waitsForInteriorDoorDeparture,
              NativeISORegionInstallation.Hours(on: Int(door.opensAt), off: Int(door.closesAt)).contains(gameHour) else { return false }
        waitsForInteriorDoorDeparture = true
        // A linked ENEX enters at its partner's arrival coordinates.
        try placeInstalledPlayer(at: destination.exit, heading: destination.exitHeadingDegrees * Float.pi / 180,
                                 interior: Int(destination.destinationArea), arrival: .doorway(room: doorway.room, exteriorDoor: doorway.exteriorDoor))
        return true
    }

    func hideInstalledExteriorParking() -> [RemoteVehicle] {
        guard installedOffline, installedGameplayArea != 0 else { return [] }
        let moving = remoteVehicles.compactMap { vehicle -> RemoteVehicle? in
            guard let snapshot = groundVehicle?.otherVehicle(vehicle.id), snapshot.dynamic else { return nil }
            return applying(snapshot, to: vehicle)
        }
        remoteVehicles = []
        // Omitting a rolling parked car from a stream intentionally keeps its body alive.
        groundVehicle?.clearOtherVehicles()
        return moving
    }

    func installedParkedState(for id: String) -> RemoteVehicle? {
        guard installedOffline, let original = remoteVehicles.first(where: { $0.id == id }),
              let snapshot = groundVehicle?.otherVehicle(id) else { return nil }
        return applying(snapshot, to: original)
    }

    /// The independent free-roam session parks vehicles inside installed exterior coverage.
    func makeInstalledParkedVehicles(near feet: SIMD3<Float>, heading: Float, preserving vehicles: [RemoteVehicle]) -> [RemoteVehicle] {
        guard installedOffline, installedGameplayArea == 0 else { return [] }
        let existing = Set(vehicles.map(\.id))
        var added: [RemoteVehicle] = []
        if !existing.contains("zgta-offline-car") || !existing.contains("zgta-offline-bmx") {
            // All proposed footprints start within 8 m. Only vehicles within 12 m
            // can violate their 4 m spacing, including an authored parked generator.
            var occupied = vehicles.map { vehicle in
                driving && currentVehicleID == vehicle.id ? vehicleWirePosition : predictedVehicle(vehicle).position
            }.filter { simd_distance_squared($0, feet) <= 12 * 12 }
            if !existing.contains("zgta-offline-car"),
               let car = makeInstalledParkedCar(near: feet, heading: heading, avoiding: occupied) {
                added.append(car)
                occupied.append(car.position)
            }
            if !existing.contains("zgta-offline-bmx"),
               let bicycle = makeInstalledParkedCar(near: feet, heading: heading, preferredModel: "481", avoiding: occupied) {
                added.append(bicycle)
            }
        }
        if !existing.contains("zgta-offline-dinghy"), installedSection?.hasCompleteExteriorWater != true,
           let boat = makeInstalledDinghy() { added.append(boat) }
        if !existing.contains("zgta-offline-dodo"), let plane = makeInstalledDodo() { added.append(plane) }
        return added
    }

    func installedParkedVehicles(near focus: SIMD3<Float>) -> [RemoteVehicle] {
        guard installedOffline, installedGameplayArea == 0, let section = installedSection, let collision = installedSectionCollision else { return [] }
        let originalDodo = section.parkedGenerators.first { $0.car.modelID == NativeISOVehicleInstallation.Vehicle.dodo.rawValue }?.source
        var candidates: [NativeOriginalPopulationTables.ParkingCandidate]?
        var inUse: [Int: Int] = [:]
        var visibleModels: [String: Int] = [:]
        for vehicle in remoteVehicles {
            if let model = vehicle.code.split(separator: ".").first.flatMap({ Int($0) }), visibleModels[vehicle.id] == nil {
                visibleModels[vehicle.id] = model
                inUse[model, default: 0] += 1
            }
        }
        for car in installedTrafficPopulation?.cars ?? [] { inUse[Int(car.model), default: 0] += 1 }
        let parkedVehicles: [RemoteVehicle] = section.parkedGenerators.compactMap { generator in
            let car = generator.car
            let distance = car.position - focus
            guard generator.source != originalDodo, distance.x * distance.x + distance.y * distance.y <= 115 * 115,
                  abs(distance.z) < 25 else { return nil }
            let model: Int
            var appearance: String?
            if car.modelID == -1 {
                guard collision.containsMappedPosition(car.position) else { return nil }
                let ready: (String) -> Bool = { [self] in riderDefinitions?.models[$0] != nil }
                guard let choice = section.parkedVehicleChoice(for: generator.source, inUse: inUse, riderReady: ready, candidates: {
                    if let candidates { return candidates }
                    let pool = section.randomParkingCandidates(near: focus, hour: Double(gameHour), weekend: gameWeekend, riderReady: ready)
                    candidates = pool
                    return pool
                }) else { return nil }
                model = choice.model
                appearance = choice.appearance
            } else {
                model = car.modelID
            }
            let code = String(model)
            guard let asset = section.roadCars[code], let physics = asset.physics,
                  riderDefinitions?.models[code] != nil else { return nil }
            if physics.configuration.kind == "boat" {
                guard waterSurface(at: car.position) != nil else { return nil }
            } else if car.modelID != -1 {
                guard collision.containsMappedPosition(car.position) else { return nil }
            }
            let id = "zgta-original-parked/" + generator.source.sourcePath + "/" + String(generator.source.originalSlot)
            if visibleModels[id] != model {
                if let previous = visibleModels[id] { inUse[previous, default: 0] -= 1 }
                visibleModels[id] = model
                inUse[model, default: 0] += 1
            }
            let paint = appearance ?? asset.source.paint?.parkedCode(model: model, primary: car.primaryColor,
                                                                    secondary: car.secondaryColor) ?? code
            return RemoteVehicle(row: [id, asset.source.modelName, paint, car.position.x, car.position.y, car.position.z, car.headingRadians])
        }
        if candidates?.isEmpty != true { section.clearParkingWarmup() }
        guard let tracks = section.originalTrainTracks, let rail = section.roadCars["538"],
              let configuration = rail.physics?.trainConfiguration, riderDefinitions?.models["538"] != nil else { return parkedVehicles }
        let stoppedTrains = installedRailStops(near: focus, tracks: tracks).compactMap { stop -> RemoteVehicle? in
            guard let motor = NativeTrainDynamics(configuration: configuration, tracks: tracks,
                                                   position: stop.position, heading: stop.heading) else { return nil }
            let pose = motor.initial
            let body = SIMD3(Float(pose.position.x), Float(-pose.position.z), Float(pose.position.y))
            guard collision.containsMappedPosition(body) else { return nil }
            let transform = NativeGroundVehicle.transform(position: pose.position, rotation: pose.rotation, origin: configuration.origin)
            let forward = transform.columns.1
            let heading = atan2(forward.x, forward.y)
            let pitch = asin(max(-1, min(1, forward.z)))
            let roll = atan2(-transform.columns.0.z, transform.columns.2.z)
            return RemoteVehicle(row: ["zgta-original-parked/rail/\(stop.index)", rail.source.modelName, "538",
                                       body.x, body.y, body.z, -heading, pitch, -roll])
        }
        return parkedVehicles + stoppedTrains
    }

    private func installedRailStops(near focus: SIMD3<Float>, tracks: NativeTrainTracks)
        -> [(index: Int, position: SIMD3<Double>, heading: Double)] {
        guard let route = tracks.lines.first else { return [] }
        let viewer = SIMD3(Double(focus.x), Double(focus.z), Double(-focus.y))
        return route.stations.sorted().compactMap { index in
            let point = route.points[index]
            guard simd_distance_squared(viewer, point) < 130 * 130 else { return nil }
            let next = route.points[(index + 1) % route.points.count] - point
            return (index, point, atan2(-next.x, -next.z))
        }
    }

    private func streamInstalledVehicles(near focus: SIMD3<Float>, time: TimeInterval) {
        guard let section = installedSection, section.hasAdditionalVehicles,
              usesInstalledGameplay, time >= nextInstalledVehicleStream else { return }
        nextInstalledVehicleStream = time + 0.25
        var candidates: [(String, Float)] = []
        func include(_ code: String, at position: SIMD3<Float>, range: Float) {
            let distance = simd_distance_squared(position, focus)
            guard distance <= range * range else { return }
            candidates.append((String(code.split(separator: ".").first ?? ""), distance))
        }
        for vehicle in remoteVehicles { include(vehicle.code, at: vehicle.position, range: 165) }
        for pending in section.unplacedLegacyVehicleRoots {
            include(String(pending.model), at: pending.root, range: 165)
        }
        for player in remotePlayers where player.vehicleID != nil {
            include(player.code, at: player.position, range: 165)
        }
        if !installedOffline || installedGameplayArea == 0 {
            for generator in section.parkedGenerators {
                if let model = section.parkedModelForStreaming(generator) { include(String(model), at: generator.car.position, range: 115) }
            }
        }
        for car in installedTrafficPopulation?.cars ?? [] {
            include(String(car.model), at: SIMD3<Float>(car.position), range: 100)
        }
        for (model, point) in nearbyHostedCars { include(String(model), at: point, range: 130) }
        if usesInstalledRailParking, installedGameplayArea == 0, let tracks = section.originalTrainTracks {
            for stop in installedRailStops(near: focus, tracks: tracks) {
                let point = stop.position
                include("538", at: SIMD3(Float(point.x), Float(-point.z), Float(point.y)), range: 130)
            }
        }
        candidates.sort { lhs, rhs in lhs.1 == rhs.1 ? lhs.0 < rhs.0 : lhs.1 < rhs.1 }
        var ordered = candidates.map(\.0)
        if installedOffline, installedGameplayArea == 0, let demand = section.parkingPageDemand { ordered.append(demand) }
        section.streamVehicles(activeVehicleModel.isEmpty ? ordered : [activeVehicleModel] + ordered)
    }

    private func streamInstalledPedestrians(time: TimeInterval, force: Bool = false) {
        guard usesInstalledGameplay, let section = installedSection, section.hasAdditionalPedestrians,
              let avatar = installedWalkAvatar,
              force || time >= nextInstalledPedestrianStream else { return }
        nextInstalledPedestrianStream = time + 0.25
        let limit = remoteDrawDistance * remoteDrawDistance
        let nearest = presentedRemotePlayers.compactMap { player -> (Int, Float)? in
            guard let point = visibleCharacterPosition(player) else { return nil }
            let distance = simd_distance_squared(point, position)
            return distance <= limit ? (player.skin, distance) : nil
        }.sorted { lhs, rhs in lhs.1 == rhs.1 ? lhs.0 < rhs.0 : lhs.1 < rhs.1 }
        var candidates = [localSkin]
        if let requested = pendingLocalSkin { candidates.append(requested) }
        if let requested = pendingLegacySkin.flatMap({ sampSkinCatalog?.nativeSkin(forLegacy: $0) }) { candidates.append(requested) }
        candidates.append(contentsOf: nearest.map(\.0))
        // A hosted NPC can arrive before its model has ever been visible as a player.
        // These frames are already distance-sorted by the shared population scene.
        candidates.append(contentsOf: presentedAmbientPedestrians.map { Int($0.skin) })
        let civilianDemand = installedCivilianPopulation?.pedestrianPageDemand(near: SIMD3<Double>(position))
        if let civilianDemand { candidates += civilianDemand.escaping }
        candidates.append(contentsOf: trafficOccupantSeats.map(\.skin))
        for vehicle in remoteVehicles where simd_distance_squared(vehicle.position,position)<=limit {
            if let occupant=registeredTrafficDrivers[vehicle.id],!occupant.finished{candidates.append(occupant.skin)}
        }
        if installedOffline {
            candidates += (installedTrafficPopulation?.cars ?? []).compactMap { $0.police ? $0.driverSkin : nil }
            candidates += installedTrafficDrivers.keys.sorted().compactMap { installedTrafficDrivers[$0]?.skin }
        }
        if let civilianDemand { candidates += civilianDemand.nearby }
        var seen = Set<Int>()
        desiredInstalledPedestrians = []
        for skin in candidates {
            let id = installedPageID(for: skin)
            guard let page = section.pedestrianPage(id),
                  sampSkinCatalog == nil || sampSkinCatalog?.model(forLegacy: id) == page.entry.model,
                  !failedInstalledPedestrians.contains(id), seen.insert(id).inserted,
                  installedActors[page.entry.model] == nil || streamedPedestrians.contains(id) else { continue }
            desiredInstalledPedestrians.append(id)
            if desiredInstalledPedestrians.count == 8 { break }
        }
        for id in streamedPedestrians.subtracting(seen) {
            guard let name = section.pedestrianPage(id)?.entry.model else { continue }
            setInstalledPedestrianName(nil, for: id)
            installedActors[name] = nil
            skeletalActors[name] = nil
            streamedPedestrians.remove(id)
        }
        guard installedPedestrianLoad == nil,
              let id = desiredInstalledPedestrians.first(where: { !streamedPedestrians.contains($0) }),
              let page = section.pedestrianPage(id) else { return }
        let request = UUID(), device = self.device
        let replacement = section.personalPedestrian(named: page.entry.model)
        installedPedestrianLoad = request
        installedPedestrianLoader.async { [weak self, weak section] in
            guard self != nil else { return }
            let prepared = autoreleasepool { () -> (NativeRenderWarePedModel.Plan, NativeRenderWarePedModel.Uploaded)? in
                if let pair = NativeInstalledWalkAvatar.replacement(replacement, modelID: id, gait: page.entry.gait,
                                                                     library: avatar.source.library, device: device) {
                    return pair
                }
                do {
                    let plan = try page.load()
                    let cost = (plan.model.meshByteCount + plan.model.textureByteCount) * 2
                    guard (1...(6 << 20)).contains(cost) else { return nil }
                    return (plan, try NativeRenderWarePedModel.Uploaded(plan: plan, device: device))
                } catch { return nil }
            }
            DispatchQueue.main.async { [weak self, weak section] in
                guard let self, let section, self.installedSection === section, self.installedPedestrianLoad == request else { return }
                self.installedPedestrianLoad = nil
                guard self.desiredInstalledPedestrians.contains(id) else { return }
                let entry = page.entry
                let gait = entry.gait
                let library = avatar.source.library
                if let (plan, gpu) = prepared,
                   gait.clips.allSatisfy({ (library.duration(of: gait.qualified($0)) ?? 0) > 0 }),
                   [gait.idle, gait.walk, gait.run, gait.sprint].allSatisfy({ library.hasRoot(gait.qualified($0)) }) {
                    let source = NativeISOAvatarInstallation.Avatar(modelID: id, modelName: entry.model, plan: plan,
                                                                     library: library, locomotion: gait)
                    self.installedActors[entry.model] = .init(source: source, gpu: gpu, pipelines: avatar.pipelines)
                    self.setInstalledPedestrianName(entry.model, for: id)
                    self.skeletalActors[entry.model] = gpu.actor
                    self.streamedPedestrians.insert(id)
                } else {
                    self.failedInstalledPedestrians.insert(id)
                }
                self.resumeActorSelection()
            }
        }
    }

    private func resetInstalledPedestrianStreaming() {
        nextInstalledPedestrianStream = 0
        streamedPedestrians.removeAll()
        failedInstalledPedestrians.removeAll()
        desiredInstalledPedestrians.removeAll()
        installedPedestrianLoad = nil
        sampSkinCatalog = nil
        if installedCivilianPopulation != nil { ambientBodies?.removeAll() }
        installedCivilianPopulation = nil
        installedCivilianExitBlends.removeAll()
        installedPoliceShots.removeAll()
        installedPedestrianVehicleContact = nil
        installedVehiclePedestrianImpactTrace = ""
        installedLocalTrafficImpactTrace = ""
        installedTrafficPopulation = nil
        installedTrafficDrivers.removeAll()
        nextPatrolStopCheck = 0
        isolatedPoliceHandoff = ""
        isolatedPatrolStop = ""
        isolatedTrafficCollision = ""
        isolatedEscapedTrafficDriver = ""
        isolatedTrafficDriverShot = ""
    }

    func enableInstalledCivilianPopulation() {
        installedCivilianExitBlends.removeAll()
        installedCivilianPopulation = installedSection?.makeCivilianPopulation()
        installedTrafficPopulation = installedSection?.makeTrafficPopulation()
    }

    private var installedWeaponPickupTime: TimeInterval {
        installedOffline ? installedPopulationSeconds : ProcessInfo.processInfo.systemUptime
    }

    /// Native gameplay commits feet; original pickup volumes use the pedestrian
    /// origin one unit above them. Live destinations retain their existing anchor.
    private var installedPickupPosition: SIMD3<Float> {
        installedOffline ? position + SIMD3<Float>(0, 0, 1) : position
    }

    func enableInstalledWeaponPickups(resuming saved: [NativeInstalledWalkResume.Inventory.PickupCooldown]) {
        installedWeaponPickups = installedSection?.weaponPickups().filter { hasInstalledFirearmAnimation($0.weapon) || hasInstalledMeleeAnimation($0.weapon) } ?? []
        installedGoodiePickups = installedOffline ? installedSection?.goodiePickups() ?? [] : []
        let admitted = Set(installedWeaponPickups.map { $0.source.id } + installedGoodiePickups.map(\.id))
        let now = installedWeaponPickupTime
        collectedWeaponPickups = Dictionary(uniqueKeysWithValues: saved.filter { admitted.contains($0.id) }.map {
            ($0.id, now + $0.remaining)
        })
    }

    var installedPickupCooldowns: [NativeInstalledWalkResume.Inventory.PickupCooldown] {
        let now = installedWeaponPickupTime
        return collectedWeaponPickups.sorted { $0.key < $1.key }.map {
            .init(id: $0.key, remaining: min(36, max(0, $0.value - now)))
        }
    }

    private var installedPickupCooldownPosition: SIMD3<Float> {
        installedOffline && driving ? vehicleWirePosition : installedPickupPosition
    }

    private func touchesInstalledPickup(_ point: SIMD3<Float>) -> Bool {
        let offset = point - installedPickupPosition
        return offset.x * offset.x + offset.y * offset.y < 1.8 && abs(offset.z) < 2
    }

    func collectInstalledWeaponPickup(at time: TimeInterval, matching id: Int? = nil,
                                      ownsWeapon: (Int) -> Bool, accept: (Int, Int) -> Bool) {
        guard time.isFinite, !installedWeaponPickups.isEmpty, !installedOffline || installedGameplayArea == 0 else { return }
        let now = installedOffline ? installedWeaponPickupTime : time
        for pickup in installedWeaponPickups {
            let source = pickup.source
            let offset = source.position - installedPickupCooldownPosition
            if let ready = collectedWeaponPickups[source.id], (installedOffline ? now > ready : now >= ready), simd_length_squared(offset) > 100 {
                collectedWeaponPickups[source.id] = nil
            }
        }
        for pickup in nearbyInstalledWeaponPickups(ownsWeapon: ownsWeapon) where id == nil || pickup.source.id == id {
            let source = pickup.source
            guard accept(pickup.weapon, source.ammunition) else { continue }
            collectedWeaponPickups[source.id] = now + 36
            return
        }
    }

    func nearbyInstalledWeaponPickups(ownsWeapon: (Int) -> Bool) -> [NativeInstalledWorldSection.WeaponPickup] {
        guard health > 0, !driving else { return [] }
        if installedOffline {
            guard installedGameplayArea == 0 else { return [] }
        } else {
            guard installedWalkGrounded, !swimming, !isClimbing, !personalFlight.on else { return [] }
        }
        return installedWeaponPickups.filter { pickup in
            let source = pickup.source
            guard collectedWeaponPickups[source.id] == nil, touchesInstalledPickup(source.position) else { return false }
            if installedOffline {
                // The original jetpack task restricts acquiring a new weapon,
                // including while grounded. An already occupied weapon can refill.
                return !personalFlight.worn || ownsWeapon(pickup.weapon) || installedWeaponAnimations[pickup.weapon]?[1]?.arm == true
            }
            return hasClearShot(from: position + SIMD3(0, 0, 0.5), to: source.position)
        }
    }

    func collectInstalledGoodiePickup(at time: TimeInterval, accept: (NativeOriginalZoneInitialization.Goodie) -> Bool) {
        // Interior pickup area ownership is not yet established by the literal catalogue.
        guard installedOffline, installedGameplayArea == 0, time.isFinite, !installedGoodiePickups.isEmpty else { return }
        let now = installedWeaponPickupTime
        for pickup in installedGoodiePickups {
            if let ready = collectedWeaponPickups[pickup.id], now > ready,
               simd_length_squared(pickup.position - installedPickupCooldownPosition) > 100 {
                collectedWeaponPickups[pickup.id] = nil
            }
        }
        guard !driving, health > 0 else { return }
        for pickup in installedGoodiePickups where collectedWeaponPickups[pickup.id] == nil {
            guard touchesInstalledPickup(pickup.position), accept(pickup.kind) else { continue }
            collectedWeaponPickups[pickup.id] = now + 36
            return
        }
    }
    func strikeInstalledCivilian(_ event: NativeMeleeEvent) -> Bool {
        guard let library = skeletalLibrary,
              let blow = activeMeleeDefinition?.blow(swing: event.attack - 1, aside: event.aside) else { return false }
        return installedCivilianPopulation?.strike(event, damage: blow.damage, at: installedPopulationSeconds,
            loaded: installedCivilianModelLoaded, visible: hasClearShot, reportOffence: installedOffline && offlinePresentationActive,
            duration: library.duration(of:)) == true
    }

    private func installedCivilianModelLoaded(_ id: Int) -> Bool {
        pedModels[String(id)].flatMap { installedActors[$0] } != nil
    }

    var offlineWantedLevel: Int { installedOffline ? installedCivilianPopulation?.wantedLevel ?? 0 : 0 }

    private var installedRoadPursuit: NativeInstalledTrafficPopulation.Pursuit? {
        guard installedOffline, installedGameplayArea == 0, health > 0,
              let civilians = installedCivilianPopulation, let target = civilians.roadPursuitObservation else { return nil }
        let current = SIMD3<Double>(position)
        let onFoot = !driving && installedWalkGrounded && !swimming && !isClimbing && !personalFlight.on
        let stoppedCar = driving && !isPassenger && vehicleKind == "car"
            && groundVehicle.map { $0.active && !$0.lostInWater
                && Double($0.speedMagnitude) <= NativeInstalledTrafficPopulation.dismountSpeed } == true
            && (nativeVehicleTransform?.columns.2.z ?? 0) > 0.7
        let canStop = (onFoot || stoppedCar) && !offlineVehicleCapturePending && !offlineArrestIsActive
        let stopNear = canStop && simd_distance_squared(current, target) < 3 * 3 ? target : nil
        return .init(lastSeen: target, level: civilians.wantedLevel, stopNear: stopNear)
    }

    private func recordPatrolStop(_ stage: String, generation: UInt64) {
        if recordIsolatedDrawing { isolatedPatrolStop = "\(generation),\(stage)" }
    }

    private func patrolCanExit(generation: UInt64, from point: SIMD3<Float>, speed: Double,
                               stoppingNear target: SIMD3<Double>, excluding hull: Set<UInt64>) -> Bool {
        guard !hull.isEmpty && NativeInstalledTrafficPopulation.isReadyToDismount(from: SIMD3<Double>(point),
            speed: speed, near: target) else {
            recordPatrolStop("approaching", generation: generation)
            return false
        }
        guard hasClearShot(from: point + SIMD3(0, 0, 1.15), to: SIMD3<Float>(target) + SIMD3(0, 0, 1),
                           excluding: hull) else {
            recordPatrolStop("sight-blocked", generation: generation)
            return false
        }
        return true
    }

    private func registerStoppedPatrols() {
        guard let pursuit = installedRoadPursuit, let stop = pursuit.stopNear, let body = ambientTrafficBodies,
              installedPopulationSeconds >= nextPatrolStopCheck else { return }
        nextPatrolStopCheck = installedPopulationSeconds + 0.2
        for frame in presentedAmbientTraffic where frame.police && !frame.roadblock && frame.flags & 2 != 0
            && frame.health > 0 && pursuit.admits(model: frame.identity.model) {
            let hull = body.colliderIDs(id: frame.identity.id, generation: frame.generation)
            guard patrolCanExit(generation: frame.generation, from: SIMD3<Float>(frame.body.position), speed: frame.speed,
                                stoppingNear: stop, excluding: hull) else { continue }
            recordPatrolStop("registering", generation: frame.generation)
            displaceInstalledTraffic(frame, transition: .parkedPatrol)
        }
    }

    private func roadPoliceContact(at suspect: SIMD3<Double>) -> NativeInstalledCivilianPopulation.RoadPoliceContact {
        let pursuit = installedRoadPursuit
        var contact = NativeInstalledCivilianPopulation.RoadPoliceContact()
        func check(_ point: SIMD3<Double>, following: Bool, hull: () -> Set<UInt64>) {
            let distance = simd_distance_squared(point, suspect)
            if distance <= 18 * 18 { contact.nearby = true }
            guard !contact.seesPlayer, following, distance <= 52 * 52, abs(point.z - suspect.z) < 8 else { return }
            contact.seesPlayer = hasClearShot(from: SIMD3<Float>(point) + SIMD3(0, 0, 1.15),
                                             to: SIMD3<Float>(suspect) + SIMD3(0, 0, 1), excluding: hull())
        }
        for frame in presentedAmbientTraffic where frame.police && frame.health > 0 {
            check(frame.body.position, following: frame.flags & 2 != 0 && pursuit?.admits(model: frame.identity.model) == true) {
                ambientTrafficBodies?.colliderIDs(id: frame.identity.id, generation: frame.generation) ?? []
            }
        }
        if let groundVehicle {
            for (id, driver) in installedTrafficDrivers where driver.police && !driver.dead && driver.exitSide == nil {
                guard let model = UInt16(driver.vehicleModel), let body = groundVehicle.otherVehicle(id),
                      body.health > 0, body.burning != true else { continue }
                check(SIMD3<Double>(body.position), following: pursuit?.admits(model: model) == true) {
                    groundVehicle.shotVehicleColliders(id: id)
                }
            }
        }
        return contact
    }

    private var arrestStation: NativeOriginalZoneInitialization.RestartPoint?
    private var attemptedArrestDuringKnockdown = false

    private struct OfflineVehicleCapture {
        let vehicle: String
        let startPosition: SIMD3<Float>
        let startedAt: Double
        let ejection: NativeRiderDefinitions.DriverEjection
        let pullClip: String
        let landing: SIMD3<Double>
        var pulling = false
    }

    private var offlineVehicleCapture: OfflineVehicleCapture?
    var offlineVehicleCapturePending: Bool { offlineVehicleCapture != nil }
    private(set) var isolatedOfflineVehicleArrestGate = ""
    var isolatedOfflineVehicleArrestTarget: String? {
        guard let access = offlineVehicleArrestAccess else { return nil }
        return String(format: "%d,%.3f,%.3f,%.3f", access.side, access.feet.x, access.feet.y, access.feet.z)
    }

    private var offlineVehicleArrestAccess: (feet: SIMD3<Float>, side: Int)? {
        guard installedOffline, installedGameplayArea == 0, offlineWantedLevel > 0, driving, !isPassenger,
              vehicleKind == "car", let vehicle = groundVehicle, vehicle.active,
              vehicle.speedMagnitude <= 0.6, vehicleHealth > 0, vehicle.lostInWater == false,
              let transform = nativeVehicleTransform, transform.columns.2.z > 0.7 else { return nil }
        return ownRiderPlayback?.driverArrestAccess(model: transform)
    }

    private func officerAnimationDuration(_ model: Int, _ clip: String) -> Double? {
        guard let name = pedModels[String(model)] else { return nil }
        return installedActors[name]?.source.library.duration(of: clip)
    }

    private func recordVehicleArrestGate(_ state: String) {
        if recordIsolatedDrawing { isolatedOfflineVehicleArrestGate = state }
    }

    func advanceOfflineVehicleCapture(onStart: () -> Void, onReady: @escaping () -> Void) {
        guard installedOffline, driving, let civilians = installedCivilianPopulation else { return }
        if var capture = offlineVehicleCapture {
            guard health > 0, capture.vehicle == currentVehicleID, civilians.hasActiveArrest else {
                cancelOfflineVehicleCapture()
                return
            }
            guard !capture.pulling else { return }
            guard offlineVehicleArrestAccess != nil, simd_distance(position, capture.startPosition) <= 0.65 else {
                cancelOfflineVehicleCapture()
                return
            }
            guard installedPopulationSeconds - capture.startedAt >= capture.ejection.opening else { return }
            guard let playback = ownRiderPlayback, playback.inside,
                  civilians.continueVehicleCapture(at: installedPopulationSeconds, clip: capture.pullClip,
                                                  clipDuration: officerAnimationDuration),
                  playback.beginDriverPullout(capture.ejection, landing: capture.landing) else {
                cancelOfflineVehicleCapture()
                return
            }
            capture.pulling = true
            offlineVehicleCapture = capture
            let serial = vehicleExitSerial
            pendingVehicleExit = { [weak self, weak playback] in
                guard let self, let playback, self.vehicleExitSerial == serial,
                      self.driving, self.ownRiderPlayback === playback else { return }
                onReady()
            }
            return
        }
        guard let id = currentVehicleID, let approach = offlineVehicleArrestAccess, health > 0,
              pendingVehicleExit == nil, pendingExitPlacement == nil,
              let transform = nativeVehicleTransform, let definition = riderDefinitions?.models[activeVehicleModel],
              let seat = definition.seats.first, let group = definition.group, let library = skeletalLibrary,
              let station = installedSection?.policeStationForFreeRoam(near: position),
              installedExteriorCollision?.containsMappedPosition(station.position) == true else {
            recordVehicleArrestGate("vehicle-or-station")
            return
        }
        let (access, side) = approach
        let clipIndex = side < 0 ? 0 : 1
        func clip(_ paths: [String]) -> String? {
            guard paths.indices.contains(clipIndex), !paths[clipIndex].isEmpty else { return nil }
            return paths[clipIndex].replacingOccurrences(of: ":", with: "/")
        }
        let open = seat.door.map { groundVehicle?.damageController?.state.isOpen($0) ?? false } ?? false
        guard let pull = clip(group.pullOut),
              let ejection = NativeRiderDefinitions.DriverEjection(definition: definition, side: side, doorOpen: open,
                    duration: library.duration(of:), root: library.rootPosition(_:at:)),
              let sample = ejection.sample(at: ejection.opening + ejection.length) else {
            recordVehicleArrestGate("driver-clip")
            return
        }
        let end = sample.anchor + SIMD3<Float>(library.rootPosition(ejection.clip, at: sample.time))
        let projected = transform * SIMD4(end, 1)
        let target = SIMD3(projected.x, projected.y, projected.z)
        guard case .ready(let feet?) = resolveVehicleExit(wanted: target, requireClearance: true, side: side) else {
            recordVehicleArrestGate("exit-clearance")
            return
        }
        guard let grounded = supportedCrawlLanding(feet) else {
            recordVehicleArrestGate("exit-support")
            return
        }
        let local = transform.inverse * SIMD4(grounded, 1)
        guard local.x * Float(side) > 0, simd_distance(grounded, access) <= 2.5,
              crawlExitPathClear(from: access, to: grounded, excluding: groundVehicle?.chassisColliders ?? []) else {
            recordVehicleArrestGate("exit-route")
            return
        }
        let initialClip = ejection.opening == 0 ? pull : clip(group.open)
        guard let initialClip else {
            recordVehicleArrestGate("officer-door-clip")
            return
        }
        guard civilians.beginVehicleCapture(near: SIMD3<Double>(access), facing: SIMD3<Double>(position),
                    landing: SIMD3<Double>(grounded), at: installedPopulationSeconds,
                    clip: initialClip, pullClip: pull, clipDuration: officerAnimationDuration,
                    visible: hasClearShot) else {
            recordVehicleArrestGate("officer-approach-or-clip")
            return
        }
        if let frame = ownRiderPlayback?.simulationFrame(in: .inside) { captureInstalledExitPose(frame) }
        ownRiderSide = side
        offlineVehicleCapture = .init(vehicle: id, startPosition: position, startedAt: installedPopulationSeconds,
            ejection: ejection, pullClip: pull, landing: SIMD3(Double(local.x), Double(local.y), ejection.ground))
        recordVehicleArrestGate("capture")
        onStart()
    }

    func cancelOfflineVehicleCapture() {
        guard offlineVehicleCapture != nil else { return }
        offlineVehicleCapture = nil
        installedCivilianPopulation?.releaseArrest()
    }

    @discardableResult func finishOfflineVehicleCapture() -> Bool {
        guard offlineVehicleCapture != nil else { return false }
        let officerReady = installedCivilianPopulation?.hasActiveArrest == true
        cancelOfflineVehicleCapture()
        guard officerReady, !driving, health > 0 else { return false }
        prepareFootAnimation()
        return footAnimator?.knock("koSkidBack") == true
    }

    func beginOfflineArrest() -> Bool {
        guard footAnimator?.knockedDown == true else {
            attemptedArrestDuringKnockdown = false
            return false
        }
        guard installedOffline, health > 0, installedWalkGrounded, !driving, !swimming,
              !isClimbing, !personalFlight.on, !attemptedArrestDuringKnockdown,
              let civilians = installedCivilianPopulation, civilians.wantedLevel > 0,
              let station = installedSection?.policeStationForFreeRoam(near: position),
              installedExteriorCollision?.containsMappedPosition(station.position) == true else { return false }
        guard civilians.beginArrest(near: SIMD3<Double>(position), at: installedPopulationSeconds, visible: hasClearShot,
                                    clipDuration: { [self] model, clip in
            guard let name = pedModels[String(model)] else { return nil }
            return installedActors[name]?.source.library.duration(of: clip)
        }) else { return false }
        arrestStation = station
        attemptedArrestDuringKnockdown = true
        return true
    }

    var offlineArrestIsActive: Bool {
        arrestStation != nil && installedOffline && health > 0 && !driving && !swimming &&
            installedWalkGrounded && footAnimator?.knockedDown == true && installedCivilianPopulation?.hasActiveArrest == true
    }

    func cancelOfflineArrest() {
        arrestStation = nil
        installedCivilianPopulation?.releaseArrest()
    }

    func finishOfflineArrest() throws {
        guard offlineArrestIsActive, let station = arrestStation else {
            throw NativeRenderWareCollisionWorld.Failure.invalid("police custody ended before station placement")
        }
        try completeInstalledRestart(at: station.position, facing: -station.headingDegrees * .pi / 180)
    }

    private var armedForPoliceResponse: Bool {
        guard let use = footWeaponDefinitions[equippedWeapon]?.use else { return false }
        return use == "gun" || use == "launch" || use == "throw"
    }

    private func advanceOfflineNightsticks(_ civilians: NativeInstalledCivilianPopulation) {
        let target: NativeMeleeTargeting.Candidate?
        if !armedForPoliceResponse, installedWalkGrounded, let pedestrian = localTrafficPedestrian() {
            target = .init(id: "offline-player", feet: SIMD3<Float>(pedestrian.feet), heading: actorHeading, crouching: crouching)
        } else {
            target = nil
        }
        let impacts = civilians.advancePoliceNightsticks(at: installedPopulationSeconds, target: target,
                                                        strike: { [self] model, index in
            guard installedSection?.heldWeapons[3] != nil,
                  let definition = meleeDefinitions?[3], let blow = definition.blow(swing: index, aside: nil),
                  let swings = footWeaponDefinitions[3]?.swings, swings.indices.contains(index),
                  let name = pedModels[String(model)], let library = installedActors[name]?.source.library,
                  let length = library.duration(of: swings[index].clip) else { return nil }
            let swing = swings[index], finish = min(length, swing.loop.interval)
            guard finish.isFinite, finish > 0, swing.loop.fire <= finish else { return nil }
            return .init(clip: swing.clip, contact: swing.loop.fire, finish: finish, reach: definition.range,
                         radius: blow.radius, damage: blow.damage, finishesCombo: index == swings.count - 1)
        }, visible: hasClearShot)
        for impact in impacts {
            guard health > 0, let animator = footAnimator, !animator.floored else { break }
            if canParryOriginalHit(.init(damage: impact.damage, weapon: 3, point: impact.origin)) { continue }
            let offset = SIMD3<Double>(position) - impact.origin
            let side = NativeFootLocomotion.supportKnockSide(velocity: SIMD3(offset.x, 0, -offset.y), heading: Double(actorHeading))
            let kind = ["koSkidBack", "koSpinR", "koSkidFront", "koSpinL"][side]
            let damage = NativeInstalledCivilianPopulation.damageToPlayer(impact.damage)
            if let onLocalDamage { onLocalDamage(damage, 3) }
            else {
                health = max(0, health - Int(damage.rounded(.up)))
                onLocalHealth?(health)
            }
            cancelWeaponInput()
            if health <= 0 {
                footDeathKind = kind
                animator.die(kind, correctExisting: true)
            } else if impact.knockdown {
                crouching = false
                _ = animator.knock(kind)
            } else {
                animator.flinch(["hitFront", "hitR", "hitBack", "hitL"][side], stun: true)
            }
        }
    }

    private var installedPoliceShots: [UInt64: NativeLocalShots] = [:]

    /// Vehicle-contact eligibility excludes fallen/swimming/traversing actors;
    /// it is not the eligibility rule for a hostile pedestrian's bullet.
    private var installedPoliceFootTarget: NativeMeleeTargeting.Candidate? {
        guard installedOffline, !driving, health > 0, footAnimationFrame != nil,
              installedSection == nil || installedWalkSafeFeet != nil else { return nil }
        return .init(id: "offline-player", feet: footPresentationPosition, heading: actorHeading, crouching: crouching)
    }

    /// Sample the already committed animation frame without advancing any
    /// animation/task clock. Camera visibility must not change hit eligibility.
    private func installedOwnFootShotPerson() -> NativeLocalShots.Person? {
        guard installedPoliceFootTarget != nil else{return nil}
        return ownFootShotPerson(id:"offline-player")
    }
    private func ownFootShotPerson(id:String) -> NativeLocalShots.Person? {
        guard usesInstalledGameplay,!driving,!legacySpectating,health>0,
              installedSection == nil || installedWalkSafeFeet != nil,
              let name = pedModels[String(localSkin)], let actor = skeletalActors[name],
              let library = skeletalLibrary, let frame = footAnimationFrame else { return nil }
        let pose = localFootPose(actor:actor,library:library,frame:frame,at:riderMonotonicNow())
        let transform = Self.translation(footPresentationPosition) * Self.rotationZ(-actorHeading)
        let spheres = shotSpheres(actor: actor, pose: pose, transform: transform)
        guard !spheres.isEmpty, let spine = actor.transform(bone: 3, in: pose) else { return nil }
        let at = transform * spine.columns.3
        let aim = SIMD3<Double>(Double(at.x), Double(at.y), Double(at.z))
        guard aim.x.isFinite, aim.y.isFinite, aim.z.isFinite else { return nil }
        return .init(id:id,feet:SIMD3<Double>(footPresentationPosition),heading:Double(actorHeading),
                     crouched:crouching,posed:spheres,aimPoint:aim)
    }

    func resolveLegacyBullet(_ remote:NativeSAMPCombatSync.Remote<NativeSAMPCombatSync.Bullet>)->NativeSAMPBulletReplay.Hit? {
        guard let localID=legacyLocalPlayerID,!legacySpectating,
              let shooter=remotePlayers.first(where:{$0.id==String(remote.player) && $0.life>0}),
              let row=installedPlayerFirearm(Int(remote.value.weapon),levels:shooter.weaponSkills) else{return nil}
        if driving {
            guard let scene=currentOwnedVehicleShotScene(),let root=legacySeatedPedRoot else{return nil}
            let excluded=isPassenger ? groundVehicle?.others.colliderIDs(scene.owner.vehicle) ?? []:groundVehicle?.chassisColliders ?? []
            return NativeSAMPBulletReplay.player(remote,localID:localID,root:root,person:scene.person,
                intensity:Float(row.damage),contacts:scene.hits,world:{[self] ray in
                    let result:NativeLocalShots.World
                    switch worldRay(from:SIMD3<Float>(ray.origin),direction:SIMD3<Float>(ray.direction),distance:Float(ray.range),
                                    groups:0xffff0083,excluding:excluded) {
                    case .clear:result = .clear
                    case .hit(let at):result = .hit(Double(at.distance))
                    case .unavailable(let at):result = .unavailable(Double(at))
                    }
                    return NativeLocalShots.cover(world:result,unresolved:scene.pendingCover(ray))
                })
        }
        guard let person=ownFootShotPerson(id:String(localID)) else{return nil}
        return NativeSAMPBulletReplay.player(remote,localID:localID,
            root:NativeSAMPPedCoordinates.root(footPresentationPosition),person:person,intensity:Float(row.damage),world:{[self] ray in
                switch worldRay(from:SIMD3<Float>(ray.origin),direction:SIMD3<Float>(ray.direction),distance:Float(ray.range),groups:0xffff0083) {
                case .clear:return .clear
                case .hit(let hit):return .hit(Double(hit.distance))
                case .unavailable(let at):return .unavailable(Double(at))
                }
            })
    }

    private func originalInsideCarRoot(model:String,seat:Int,vehicle:simd_float4x4)->SIMD3<Float>? {
        guard let original=installedSection?.roadCars[model],original.physics?.configuration.kind=="car",
              let definition=riderDefinitions?.models[model],!definition.astride,original.seats.indices.contains(seat),
              definition.seats.indices.contains(seat),let position=definition.seats[seat].position else{return nil}
        return NativeSAMPBulletReplay.seatedRoot(vehicle:vehicle,seat:position)
    }
    var legacySeatedPedRoot:SIMD3<Float>? {
        guard legacyLocalPlayerID != nil,driving,!legacySpectating,ownRiderPlayback?.inside==true,
              pendingVehicleExit==nil,let vehicle=nativeVehicleTransform else{return nil}
        return originalInsideCarRoot(model:activeVehicleModel,seat:passengerSeat ?? 0,vehicle:vehicle)
    }
    func legacyRemoteDriverRoot(_ id:UInt16)->SIMD3<Float>? {
        guard localShotVehicleSource==fixedCJSourceIdentity(),
              let frame=localShotVehicles.first(where:{if case .player(let player,_)=$0.owner{return player==String(id)};return false}),
              frame.incarnation==localShotVehicleIncarnation(frame.owner),
              case .installed(let model,let identity)=frame.source,
              let original=installedSection?.roadCars[model],ObjectIdentifier(original)==identity,
              let body=currentLocalShotVehicleBody(frame) else{return nil}
        let vehicle=simd_float4x4(columns:(SIMD4<Float>(body.columns.0),SIMD4<Float>(body.columns.1),
            SIMD4<Float>(body.columns.2),SIMD4<Float>(body.columns.3)))
        return originalInsideCarRoot(model:model,seat:0,vehicle:vehicle)
    }

    private func ownedVehicleShotOwner()->NativeOwnedVehicleShotScene.Owner? {
        guard usesInstalledGameplay,((installedOffline && !isPassenger) || legacyLocalPlayerID != nil),driving,health>0,let id=currentVehicleID,
              let body=isPassenger ? groundVehicle?.others.bodyID(id):groundVehicle?.collisionDriverBody?.id,let model=Int(activeVehicleModel),
              let car=installedSection?.roadCars[String(model)],let name=pedModels[String(localSkin)],
              let actor=skeletalActors[name] else{return nil}
        return .init(source:fixedCJSourceIdentity(),vehicle:id,body:body,model:model,skin:localSkin,
                     actor:ObjectIdentifier(actor),car:ObjectIdentifier(car),seat:passengerSeat ?? 0)
    }
    private func currentOwnedVehicleShotScene()->NativeOwnedVehicleShotScene.Snapshot? {
        guard let owner=ownedVehicleShotOwner(),let body=nativeVehicleTransform else{return nil}
        return ownedVehicleShots.snapshot(owner:owner,currentBody:Self.shotMatrix(body))
    }
    private func legacyVehicleShotOwner()->NativeSAMPBulletReplay.VehicleOwner? {
        guard legacyLocalPlayerID != nil,!legacySpectating,!isPassenger,let own=ownedVehicleShotOwner(),let id=UInt16(own.vehicle) else{return nil}
        return .init(id:id,body:own.body,model:own.model,installation:own.source)
    }
    func resolveLegacyVehicleBullet(_ remote:NativeSAMPCombatSync.Remote<NativeSAMPCombatSync.Bullet>)->NativeSAMPBulletReplay.VehicleHit? {
        guard let localID=legacyLocalPlayerID,let owner=legacyVehicleShotOwner(),let scene=currentOwnedVehicleShotScene(),
              let shooter=remotePlayers.first(where:{$0.id==String(remote.player) && $0.life>0}),
              let row=installedPlayerFirearm(Int(remote.value.weapon),levels:shooter.weaponSkills) else{return nil}
        // Legacy entity offsets address the original model origin. The native
        // physical body is lower by the converted DFF origin, in its rotation.
        let at=scene.body.columns.3,root=SIMD3<Float>(SIMD3(at.x,at.y,at.z))
        return NativeSAMPBulletReplay.vehicle(remote,localID:localID,owner:owner,root:root,
            intensity:Float(row.damage),contacts:scene.hits,world:{[self] ray in
                switch worldRay(from:SIMD3<Float>(ray.origin),direction:SIMD3<Float>(ray.direction),distance:Float(ray.range),
                                groups:0xffff0083,excluding:groundVehicle?.chassisColliders ?? []) {
                case .clear:return .clear
                case .hit(let at):return .hit(Double(at.distance))
                case .unavailable(let at):return .unavailable(Double(at))
                }
            })
    }
    func receiveLegacyVehicleHit(_ hit:NativeSAMPBulletReplay.VehicleHit) {
        guard legacyVehicleShotOwner()==hit.owner,let state=groundVehicle?.damageController?.state,
              let definition=installedSection?.roadCars[String(hit.owner.model)]?.physics,
              NativeOriginalWorldCommands.permitsVehicleDamage(weapon:hit.weapon,model:hit.owner.model) else{return}
        if let wheel=hit.wheel {_=burstOriginalVehicleWheel(wheel,random:{Double.random(in:0..<1)})}
        else {state.inflictOfflineBullet(hit.intensity,kind:definition.configuration.kind)}
        vehicleHealth=Int(min(1000,max(0,state.health.rounded())))
        activeVehicleDamage=state.text()
    }
    private func captureOwnedRiderShot(actor:NativeSkeletalActor,pose:NativeSkeletalActor.Pose,
                                     transform:simd_float4x4,body:simd_float4x4) {
        guard let owner=ownedVehicleShotOwner(),owner.actor==ObjectIdentifier(actor),
              let spine=actor.transform(bone:3,in:pose) else{return}
        let at=transform*spine.columns.3
        let point=SIMD3<Double>(Double(at.x),Double(at.y),Double(at.z))
        let person=NativeLocalShots.Person(id:legacyLocalPlayerID.map(String.init) ?? "offline-player",feet:SIMD3<Double>(ownRiderFeet?.position ?? camera),
            heading:Double(actorHeading),crouched:false,posed:shotSpheres(actor:actor,pose:pose,transform:transform),aimPoint:point)
        ownedVehicleShots.recordRider(person,body:Self.shotMatrix(body),owner:owner)
    }

    private func policeSidearmProfile(_ row: NativeISOWeaponModels.Firearm, model: Int)
        -> NativeInstalledCivilianPopulation.PoliceSidearm? {
        guard row.targetRange > 0, row.damage > 0,
              let name = pedModels[String(model)], let library = installedActors[name]?.source.library,
              let clips = row.animationClips(duration: library.duration(of:)),
              let fire = clips["fire"], let reload = clips["reload"],
              let reloadDuration = library.duration(of: reload), reloadDuration > 0 else { return nil }
        let times = SIMD3<Double>(row.loopFrames) / 30
        return .init(fireClip: fire, loopStart: times.x, fireTime: times.z, loopEnd: times.y,
                     reloadClip: reload, reloadDuration: max(reloadDuration, row.originalReloadDelay),
                     capacity: row.capacity, targetRange: min(row.range, row.targetRange))
    }

    private func advanceOfflineSidearms(_ civilians: NativeInstalledCivilianPopulation, delta: Double) {
        let weapon = 22
        let row = installedSection?.installedFirearms[weapon]?.first { $0.skill == 3 && $0.animationGroup == "colt_cop" }
        let seated=driving ? currentOwnedVehicleShotScene():nil
        let playerBody: NativeLocalShots.Person?
        if civilians.wantedLevel > 0, civilians.wantedLevel >= 2 || armedForPoliceResponse,
           row != nil, heldWeaponMeshReady(weapon) {
            playerBody = driving ? seated?.person:installedOwnFootShotPerson()
        } else { playerBody = nil }
        let target: NativeMeleeTargeting.Candidate?
        if let playerBody {
            target = .init(id: playerBody.id, feet: SIMD3<Float>(playerBody.feet),
                           heading: Float(playerBody.heading), crouching: playerBody.crouched)
        } else { target = nil }
        let shots = civilians.advancePoliceSidearms(at: installedPopulationSeconds, target: target, profile: { [self] model in
            guard let row else { return nil }
            return policeSidearmProfile(row, model: model)
        }, visible: { [self] from, to in
            hasClearShot(from: from, to: playerBody.flatMap { $0.aimPoint }.map { SIMD3<Float>($0) } ?? to)
        })
        if !installedPoliceShots.isEmpty {
            let armed = Set(civilians.walkers.filter(\.hasSidearmVisible).map(\.id))
            for id in Array(installedPoliceShots.keys) where !armed.contains(id) { installedPoliceShots.removeValue(forKey: id) }
            for shots in installedPoliceShots.values { shots.advance(seconds: delta, aimState: true) }
        }
        guard let row, let playerBody, !shots.isEmpty else { return }
        // All markers in this step share the same frozen pose snapshot. Do
        // not rebuild every civilian hierarchy once per firing officer.
        var civilianBodies: [UInt64: NativeLocalShots.Person] = [:]
        for walker in civilians.walkers {
            if let body = installedCivilianShotPerson(walker) { civilianBodies[walker.id] = body }
        }
        for shot in shots where health > 0 {
            guard let officer = civilians.walkers.first(where: { $0.id == shot.officer }),
                  let name = pedModels[String(officer.model)], let avatar = installedActors[name],
                  let clip = row.animationClips(duration: avatar.source.library.duration(of:))?["fire"] else { continue }
            let actor = avatar.gpu.actor
            let blend = NativeSkeletalBlend(clip: clip, time: Double(row.loopFrames.z) / 30, weight: 1, zeroSide: true)
            let pose = actor.originalPose(blends: [blend], library: avatar.source.library)
            let feet = SIMD3<Float>(shot.feet)
            let heldPose = NativeWeaponMuzzle.Pose(weapon: weapon, feet: feet,
                actorToWorld: Self.translation(feet) * Self.rotationZ(-Float(shot.heading)),
                rightHand: actor.transform(bone: NativeWeaponAttachment.rightHandBone, in: pose), leftHand: nil)
            let definition = NativeWeaponMuzzle.Definition(weapon: weapon, skill: row.skill, offset: row.offset,
                                                          twin: false, kind: row.fireKind, range: row.range)
            guard let muzzle = NativeWeaponMuzzle.sample(weapon: weapon, left: false, feet: feet, definition: definition, pose: heldPose),
                  muzzle.posed, hasClearShot(from: muzzle.safetyOrigin, to: muzzle.origin) else { continue }
            resolveOfflinePoliceShot(shot, row: row, muzzle: muzzle, shooter: name, civilians: civilians,
                                     player: playerBody, civilianBodies: civilianBodies,seated:seated)
        }
    }

    private func resolveOfflinePoliceShot(_ shot: NativeInstalledCivilianPopulation.SidearmShot,
                                         row: NativeISOWeaponModels.Firearm, muzzle: NativeWeaponMuzzle.Sample,
                                         shooter: String, civilians: NativeInstalledCivilianPopulation,
                                         player: NativeLocalShots.Person, civilianBodies: [UInt64: NativeLocalShots.Person],
                                         seated:NativeOwnedVehicleShotScene.Snapshot?) {
        let origin = SIMD3<Double>(muzzle.origin)
        // The PC use-gun task aims at BONE_SPINE1, including a fallen pose.
        guard let target = player.aimPoint else { return }
        let aim = target - origin
        guard simd_length_squared(aim) > 0.0001 else { return }
        let direction = simd_normalize(aim)
        let input = NativeLocalShots.Input(weapon: row.id, range: Double(row.range), pellets: 1,
            accuracy: row.accuracy, damage: Double(row.damage), feet: shot.feet, heading: shot.heading,
            crouched: false, camera: origin, forward: direction, up: SIMD3(0, 0, 1), verticalFov: 0, aspect: 1,
            muzzle: origin, hipOrigin: nil, scoped: false, hip: false, milliseconds: installedPopulationSeconds * 1000)
        var excluded = ambientBodies?.colliders ?? []
        if let queries = character?.queries { excluded.formUnion([queries.walker, queries.probe]) }
        if seated != nil {excluded.formUnion(groundVehicle?.chassisColliders ?? [])}
        var people: [NativeLocalShots.Person] = seated == nil ? [player]:[]
        people += civilians.walkers.filter { $0.id != shot.officer && $0.health > 0 }.compactMap { civilianBodies[$0.id] }
        let resolver = installedPoliceShots[shot.officer] ?? NativeLocalShots()
        installedPoliceShots[shot.officer] = resolver
        guard let bullet = resolver.fire(input, people: people, world: { [self] ray in
            let world:NativeLocalShots.World
            switch worldRay(from: SIMD3<Float>(ray.origin), direction: SIMD3<Float>(ray.direction), distance: Float(ray.range),
                            groups: 0xffff0083, excluding: excluded) {
            case .clear: world = .clear
            case .hit(let contact): world = .hit(Double(contact.distance))
            case .unavailable(let distance): world = .unavailable(Double(distance))
            }
            return NativeLocalShots.cover(world:world,unresolved:seated?.pendingCover(ray))
        },vehicles:{ray in seated?.hits(ray) ?? []})?.pellets.first else { return }
        let identity = "offline-civilian/" + String(shot.officer)
        weaponFlashes.fire(identity: identity, weapon: row.id, left: false, twin: false,
                           at: weaponFlashTime, model: shooter, ready: weaponFlashReady(row.id))
        ordinaryShotEffects.particles = particleEffects
        ordinaryShotEffects.eye = SIMD3<Double>(audioEar)
        ordinaryShotEffects.shot(bullet.event, gunsmoke: true)
        ordinaryShotEffects.casing(weapon: row.id, at: origin, direction: direction)
        onSpatialWeaponShot?(row.id, origin)
        guard let hit = bullet.target else { return }
        let damage = Double(row.damage)
        if let seated,hit.kind==3,hit.id==seated.owner.vehicle,
           ownedVehicleShotOwner()==seated.owner,let state=groundVehicle?.damageController?.state,
           let definition=installedSection?.roadCars[String(seated.owner.model)]?.physics,
           NativeOriginalWorldCommands.permitsVehicleDamage(weapon:row.id,model:seated.owner.model) {
            if let wheel=hit.wheel,seated.vehicle.tyres.contains(where:{$0.index==wheel}) {_ = state.burst(wheel)}
            else {state.inflictOfflineBullet(damage,kind:definition.configuration.kind)}
            vehicleHealth=Int(min(1000,max(0,state.health.rounded())))
            activeVehicleDamage=state.text()
            return
        }
        if hit.id != shot.target.id {
            let prefix = "offline-civilian/"
            guard hit.id.hasPrefix(prefix), let id = UInt64(hit.id.dropFirst(prefix.count)),
                  let walker = civilians.walkers.first(where: { $0.id == id }),
                  let model = pedModels[String(walker.model)], let avatar = installedActors[model] else { return }
            _ = civilians.receiveDamage(id: id, from: shot.feet, damage: damage, at: installedPopulationSeconds,
                                         duration: avatar.source.library.duration(of:))
            return
        }
        let playerDamage = NativeInstalledCivilianPopulation.damageToPlayer(damage)
        if let onLocalDamage { onLocalDamage(playerDamage, row.id) }
        else { health = max(0, health - Int(playerDamage.rounded(.up))); onLocalHealth?(health) }
        let impact = NativeOriginalWorldVitals.Hit(damage: playerDamage, weapon: row.id, point: origin, piece: hit.piece)
        if !driving {receiveHit(.init(original: impact, result: .init(), health: health, wasAlive: true))}
    }

    func enableInstalledUnarmedMelee() {
        guard let melee = installedSection?.installedUnarmedMelee, let library = skeletalLibrary,
              let profile = melee.animation(duration: { library.duration(of: $0) }) else { return }
        let candidates = installedSection?.installedMeleeWeapons ?? [:]
        let admitted = candidates.filter { id, weapon in
            guard id == 0 || installedSection?.heldWeapons[id] != nil,
                  let animation = weapon.animation(duration: { library.duration(of: $0) }),
                  weapon.definition.compatible(animation, duration: { library.duration(of: $0) }) else { return false }
            footWeaponDefinitions[id] = animation
            return true
        }
        meleeDefinitions = admitted[0] == nil ? .init(unarmed: melee) : .init(original: admitted)
        footWeaponDefinitions[0] = profile
        meleeStyles.install(installedSection?.installedFightingStyles,duration:library.duration(of:))
    }

    func hasInstalledMeleeAnimation(_ id: Int) -> Bool {
        usesInstalledGameplay && meleeDefinitions?[id] != nil && footWeaponDefinitions[id]?.use == "melee"
    }

    func legacyMeleeIntensity(weapon:Int,attack:Int,aside:String?) -> Float? {
        guard usesInstalledGameplay,hasNativeFootMeleeTiming,canEmitFootCombatMarker,
              equippedWeapon==weapon,let definition=activeMeleeDefinition,definition.id==weapon else{return nil}
        return definition.intensity(attack:attack,aside:aside)
    }

    private func makeInstalledDinghy() -> RemoteVehicle? {
        let point = SIMD3<Float>(876, -1904, 0)
        let model = NativeISOVehicleInstallation.Vehicle.dinghy
        let code = String(model.rawValue)
        guard installedSection?.roadCars[code]?.physics?.configuration.kind == "boat",
              riderDefinitions?.models[code] != nil, let surface = waterSurface(at: point) else { return nil }
        return RemoteVehicle(row: ["zgta-offline-dinghy", model.displayName, code, point.x, point.y, surface.height, Float.pi])
    }

    private func makeInstalledDodo() -> RemoteVehicle? {
        let model = NativeISOVehicleInstallation.Vehicle.dodo
        let code = String(model.rawValue)
        guard let section = installedSection, section.roadCars[code]?.physics?.flightParameters != nil,
              riderDefinitions?.models[code] != nil,
              let parked = section.parkedGenerators.first(where: { $0.car.modelID == model.rawValue }),
              installedSectionCollision?.containsMappedPosition(parked.car.position) == true else { return nil }
        let point = parked.car.position
        return RemoteVehicle(row: ["zgta-offline-dodo", model.displayName, code, point.x, point.y, point.z, parked.car.headingRadians])
    }

    private func makeInstalledParkedCar(near feet: SIMD3<Float>, heading: Float,
                                        preferredModel: String? = nil, avoiding: [SIMD3<Float>]) -> RemoteVehicle? {
        guard usesInstalledGameplay, heading.isFinite, feet.x.isFinite, feet.y.isFinite, feet.z.isFinite,
              let section = installedSection, let collision = installedSectionCollision, let character else { return nil }
        // The Infernus remains available in older, single-car receipts.
        let models = section.roadCars.keys.sorted { a, b in
            if a == "411" || b == "411" { return a == "411" && b != "411" }
            return (Int(a) ?? .max) < (Int(b) ?? .max)
        }
        let defaultModel = models.first { key in
            section.roadCars[key]?.physics?.configuration.kind == "car" && riderDefinitions?.models[key] != nil
        }
        guard let model = preferredModel ?? defaultModel, let car = section.roadCars[model],
              let definition = car.physics, riderDefinitions?.models[model] != nil else { return nil }
        let road = section.roadPaths?.localRoad(near: feet, facing: SIMD2(sin(heading), cos(heading)))
        let excluded: Set<UInt64> = [character.queries.walker, character.queries.probe]
        guard let pose = collision.parkedCarPlacement(near: feet, heading: heading,
                road: road.map { ($0.point, $0.forward, $0.permitsReverse) },
                width: Float(definition.width), length: Float(definition.length), height: Float(definition.height),
                excluding: excluded, avoiding: avoiding, wheelOffsets: { angle in
            let rotation = NativeGroundVehicle.rotation(heading: angle)
            if let bike = definition.bikeConfiguration {
                return [bike.front, bike.rear].flatMap { hub in
                    [-0.5, 0.5].map { offset in
                        let contact = SIMD3<Float>(0, Float(bike.origin + hub.at.z), Float(-hub.at.y - offset * hub.radius))
                        return SwiftRapierWorld.rapierToGTA(rotation.act(contact))
                    }
                }
            }
            return definition.configuration.wheels.map { SwiftRapierWorld.rapierToGTA(rotation.act(SIMD3<Float>($0.centre))) }
        }) else { return nil }
        let floor = pose.floor
        let id = preferredModel == nil ? "zgta-offline-car" : "zgta-offline-bmx"
        return RemoteVehicle(row: [id,car.source.modelName,model,floor.x,floor.y,floor.z+0.05,-pose.heading])
    }

    func respawnInInstalledWorld() throws -> Bool {
        guard installedOffline, usesInstalledGameplay, let section = installedSection, let center = section.startingPoint,
              let exterior = installedExteriorCollision, let active = installedSectionCollision,
              let character else {
            throw NativeRenderWareCollisionWorld.Failure.invalid("the installed streets are unavailable")
        }
        let deathAt = driving ? vehicleWirePosition : position + SIMD3(0, 0, 1)
        let hospital = section.hospitalForFreeRoam(deathAt: deathAt)
        let spawn: SIMD3<Float>
        let facing: Float
        let atHospital: Bool
        if let hospital, exterior.containsMappedPosition(hospital.position) {
            spawn = hospital.position
            facing = -hospital.headingDegrees * .pi / 180
            atHospital = true
        } else {
            // Early installations may contain just the starting neighborhood.
            try exterior.stream(near: center, force: true)
            var excluded: Set<UInt64> = [character.queries.walker, character.queries.probe]
            if section.activeRoom != nil { excluded.formUnion(active.activeColliderIDs) }
            spawn = try exterior.walkingSpawn(excluding: excluded)
            facing = 0
            atHospital = false
        }
        try completeInstalledRestart(at: spawn, facing: facing)
        return atHospital
    }

    private func completeInstalledRestart(at spawn: SIMD3<Float>, facing: Float) throws {
        let feet = try placeInstalledPlayer(at: spawn, heading: facing, interior: 0, arrival: .restoring(room: nil, exteriorDoor: 0))
        cancelOfflineArrest()
        attemptedArrestDuringKnockdown = false
        installedCivilianPopulation?.clearWantedLevel()
        waitsForInteriorDoorDeparture = false
        offlineWorldClock?.advanceForRestart()
        // The PC clock passes one second of pickup time per skipped game minute.
        // Keep the entries so the normal distance check still governs revival.
        collectedWeaponPickups = collectedWeaponPickups.mapValues { $0 - Double(NativeInstalledWalkResume.WorldClock.restartSkipMinutes) }
        droppedJetpacks.removeAll()
        installedWeaponExposure.reset()
        setOriginalActorEffects(burning: false, coughing: false)
        installedSection?.stream(near: feet)
    }

    func endInstalledGameplay() {
        cancelOfflineArrest()
        attemptedArrestDuringKnockdown = false
        droppedJetpacks.removeAll()
        installedWeaponPickups.removeAll()
        installedGoodiePickups.removeAll()
        collectedWeaponPickups.removeAll()
        installedPickupModel = nil
        guard usesInstalledGameplay else { return }
        usesInstalledGameplay = false
        usesInstalledRailParking = false
        gameCamera.setInstalledWorldProfile(false)
        installedGameplayFrameCompleted = false
        lastInstalledStreamIssue = nil
        if driving { revokeVehicleForServerPlacement() }
        cancelGameplayInput()
        character?.setActive(false)
        characterActive = false
        installedRecovery = nil
        onInstalledWalkTick = nil
        installedSectionCompletion = nil
        groundVehicle?.clearOtherVehicles()
        groundVehicle?.installedDrivingCoverage = nil
        groundVehicle?.setInstalledRoadVehicles([:])
        installedSectionCollision = nil
        installedExteriorCollision = nil
        if installedOffline {
            retireInstalledStreetTraffic()
            weaponEffects.clear()
            installedWeaponExposure.reset()
            installedBlastTrace = "none"
            installedThrowTrace = "none"
            setOriginalActorEffects(burning: false, coughing: false)
        }
        installedPlayerMode = nil
        character?.queries.usesInstalledGroundMaterials = false
        offlinePresentationActive = false
        offlineWorldClock = nil
        installedPopulationSeconds = 0
        waitsForInteriorDoorDeparture = false
        for actor in installedActors.values {
            setInstalledPedestrianName(nil, for: actor.source.modelID)
            skeletalActors.removeValue(forKey: actor.source.modelName)
        }
        for name in installedSection?.roadCars.keys.map({ $0 }) ?? [] { vehicleModels.removeValue(forKey: name) }
        installedActors.removeAll()
        resetInstalledPedestrianStreaming()
        installedWalkAvatar = nil
        particleAssetEpoch &+= 1
        particleLoading = false; particleEffects = nil; particleRenderer = nil
        simpleShadowRenderer = nil; animatedShadowRenderer = nil
        simpleShadowCasters.removeAll(); installedGroundShadowTriangles = 0; installedAnimatedShadowEncoded = false
        installedSection = nil
        weaponMuzzleCatalog = nil
        installedWeaponAnimations.removeAll()
        footWeaponDefinitions.removeAll()
        minigunBarrel = NativeMinigunBarrel()
        riderDefinitions = nil
        skeletalLibrary = nil
        footAnimator = nil
        worldWater = nil
        waterMesh = nil
        waterWaves.useOriginalSurface(false)
        originalWeatherClock = nil
        regionalWeather.replaceSequences([:])
        waterTexture = nil
        installedWaterEncoded = false
        installedWaterWeather = ""
        installedLastSwimStroke = ""
        nearWaterOrigin = nil
        nearWaterMesh = nil
        environment = nil
        view.isPaused = true
    }

    /// Server revocation/despawn must not park a driver-owned body. Resume
    /// from the last verified foot support if the host provides no replacement.
    var installedRideHasCoverage: Bool {
        installedRideHasCoverage(at: vehicleWirePosition, kind: vehicleKind)
    }

    private func installedRideHasCoverage(at point: SIMD3<Float>, kind: String) -> Bool {
        guard let collision = installedSectionCollision, let car = groundVehicle else { return false }
        // An installed boat can be boarded and ridden above original water
        // even where the island has no mapped terrain or seabed.
        guard collision.containsMappedPosition(point) || (kind == "boat" && waterSurface(at: point) != nil) else { return false }
        return car.drivingGeometryReady(at: point, currentCell: activeDetail)
    }

    func recoverInstalledFootPosition() {
        guard let recovery = installedRecovery, let character else { return }
        if driving { revokeVehicleForServerPlacement() }
        camera = recovery.point
        character.reset(feet: recovery.point, grounded: recovery.grounded)
        swimController.stop()
        particleEffects?.endTreading()
        swimming = false
        underwater = false
        characterActive = true
        verticalSpeed = 0
    }

    func endInstalledWalk() {
        guard installedWalkSafeFeet != nil else { return }
        installedRecovery = nil
        cancelGameplayInput()
        character?.setActive(false)
        characterActive = false
        view.isPaused = true
        view.enableSetNeedsDisplay = true
        view.setNeedsDisplay()
    }

    func advanceInstalledWalk(movement: SIMD2<Float>, look: SIMD2<Float>, delta: Float, running: Bool = false) {
        guard installedWalkSafeFeet != nil, !usesInstalledGameplay else { return }
        if look != .zero { lookCamera(x: look.x, y: look.y, delta: delta) }
        if driving {
            move(forward: isPassenger ? 0 : movement.y, sideways: 0, turn: isPassenger ? 0 : movement.x, delta: delta)
            return
        }
        move(forward: movement.y, sideways: movement.x, turn: 0, delta: delta, running: running)
    }

    private func updateInstalledFootSupport() {
        guard !driving, !legacySpectating, installedRecovery != nil, let collision = installedSectionCollision, let character else { return }
        let excluded: Set<UInt64> = [character.queries.walker, character.queries.probe]
        if let floor = collision.floorBelow(camera, excluding: excluded) {
            if character.state.grounded, floor.walkable, abs(camera.z - floor.point.z) <= 0.45 {
                installedRecovery = .ground(floor.point)
            }
        } else if waterSurface(at: camera) == nil {
            // Keep a fall into an authored body of water live even if this
            // section includes no seabed. Only dry gaps return to solid ground.
            recoverInstalledFootPosition()
        }
    }

    func lookInstalledWalk(delta: CGPoint) {
        guard installedWalkSafeFeet != nil else { return }
        gameCamera.lookTouch(x: Float(delta.x), y: Float(delta.y), driving: vehicleFollowCameraActive,
                             sensitivity: Float(appPreferences.cameraSensitivity), inverted: appPreferences.invertY)
        if !driving { heading = gameCamera.heading;cameraPitch = gameCamera.pitch }
    }

    /// Game Files creates its own renderer for the locally installed map section.
    /// No server or resource origin is attached to that renderer.
    func showInstalledSection(_ section: NativeInstalledWorldSection, avatar: NativeInstalledWalkAvatar?,
                              completion: @escaping (Result<Void,Error>) -> Void) {
        do {
            let collision = try section.registerCollision(in: groundVehicle?.world)
            bindInstalledSection(section, avatar: avatar, collision: collision)
            installedSectionCompletion = completion
            view.setNeedsDisplay()
        } catch {
            completion(.failure(error))
        }
    }

    private func bindInstalledSection(_ section: NativeInstalledWorldSection, avatar: NativeInstalledWalkAvatar?,
                                      collision: NativeInstalledSectionCollision?) {
        weaponFlashes.clear()
        installedSectionCollision = collision
        installedExteriorCollision = collision
        for old in installedActors.values {
            setInstalledPedestrianName(nil, for: old.source.modelID)
            skeletalActors.removeValue(forKey:old.source.modelName)
        }
        resetInstalledPedestrianStreaming()
        installedWalkAvatar = avatar
        installedActors = avatar?.peers ?? [:]
        installedAvatarEncoded = false
        if let avatar {
            localSkin = avatar.source.modelID
            installedActors[avatar.source.modelName] = avatar
            for actor in installedActors.values {
                setInstalledPedestrianName(actor.source.modelName, for: actor.source.modelID)
                skeletalActors[actor.source.modelName] = actor.gpu.actor
            }
        }
        skeletalLibrary = avatar?.source.library
        let seats = section.roadCars.compactMapValues { $0.rider(library: skeletalLibrary) }
        riderDefinitions = seats.isEmpty ? nil : NativeRiderDefinitions(models: seats)
        footAnimator = nil
        for key in installedSection?.roadCars.keys.map({ $0 }) ?? [] { vehicleModels.removeValue(forKey: key) }
        installedSection = section
        installOriginalParticles(section.originalParticles)
        nextInstalledVehicleStream = 0
        installedVehicleGeneration &+= 1
        section.onVehicleChange = { [weak self, weak section] model, car in
            guard let self, let section, self.installedSection === section else { return }
            self.vehicleModels[model] = car?.source.modelName
            let rider = car?.rider(library: self.skeletalLibrary)
            if self.riderDefinitions == nil, let rider {
                self.riderDefinitions = NativeRiderDefinitions(models: [model: rider])
            } else {
                self.riderDefinitions?.models[model] = rider
            }
            self.groundVehicle?.updateInstalledRoadVehicle(car?.physics, model: model)
            self.installedVehicleGeneration &+= 1
        }
        let firearmDefinitions = section.installedFirearms.values.flatMap { variants in
            variants.map { row in
                NativeWeaponMuzzle.Definition(weapon: row.id, skill: row.skill, offset: row.offset,
                                              twin: row.twin, kind: row.fireKind, range: row.range)
            }
        }
        if !firearmDefinitions.isEmpty {
            weaponMuzzleCatalog = .init(standard: firearmDefinitions.filter { $0.skill == 1 }, variants: firearmDefinitions)
        }
        installOriginalFirearmAnimations(section.installedFirearms)
        remoteFootAnimations.removeAll()
        if let tracks = section.originalTrainTracks { groundVehicle?.useInstalledTracks(tracks) }
        groundVehicle?.setInstalledRoadVehicles(section.roadCars.compactMapValues(\.physics))
        groundVehicle?.installedDrivingCoverage = { [weak self] point in
            guard let self, let collision = self.installedSectionCollision else { return false }
            var excluded = self.groundVehicle?.chassisColliders ?? []
            if let car = self.groundVehicle { excluded.formUnion(car.otherColliders) }
            if let character = self.character { excluded.formUnion([character.queries.walker, character.queries.probe]) }
            return collision.floorBelow(point, excluding: excluded) != nil || self.waterSurface(at: point) != nil
        }
        for (key, car) in section.roadCars { vehicleModels[key] = car.source.modelName }
        environment = section.environment
        worldWater = section.water
        let weather = section.originalWeather
        weatherParticles.useOriginalWind(wind:weather?.wind ?? [],gusts:weather?.gusts,directions:weather?.directions)
        regionalWeather.replaceSequences(weather?.sequences ?? [:])
        originalWeatherClock = weather.flatMap { NativeOriginalWeatherClock(tables: $0) }
        waterWaves.useOriginalSurface(section.water?.hasOriginalSurface == true,
            weather: weather.map { (wind: $0.wind, xFactors: $0.xFactors, yFactors: $0.yFactors) })
        waterTexture = section.waterTexture
        waterMesh = section.water.flatMap(makeWater)
        nearWaterOrigin = nil
        nearWaterMesh = nil
    }

    func orbitInstalledSection(horizontal: Float, vertical: Float) {
        installedSection?.orbit(horizontal: horizontal, vertical: vertical)
        view.setNeedsDisplay()
    }

    func zoomInstalledSection(by scale: Float) {
        installedSection?.magnify(by: scale)
        view.setNeedsDisplay()
    }

    init?(preferredDevice: MTLDevice? = MTLCreateSystemDefaultDevice()) {
        guard let device = preferredDevice,
              let queue = device.makeCommandQueue(),
              let library = device.makeDefaultLibrary(),
              let vertex = library.makeFunction(name: "worldVertex"),
              let animatedVertex = library.makeFunction(name: "animatedActorVertex"),
              let fragment = library.makeFunction(name: "ordinaryModelFragment"),
              let worldFragment = library.makeFunction(name: "worldFragment") else { return nil }
        let view = MTKView(frame: .zero, device: device)
        view.colorPixelFormat = .bgra8Unorm
        view.depthStencilPixelFormat = .depth32Float
        view.clearColor = MTLClearColor(red: 0.54, green: 0.70, blue: 0.81, alpha: 1)
        view.preferredFramesPerSecond = 60
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = vertex
        descriptor.fragmentFunction = fragment
        descriptor.colorAttachments[0].pixelFormat = view.colorPixelFormat
        descriptor.depthAttachmentPixelFormat = view.depthStencilPixelFormat
        descriptor.colorAttachments[0].isBlendingEnabled = true
        descriptor.colorAttachments[0].rgbBlendOperation = .add
        descriptor.colorAttachments[0].alphaBlendOperation = .add
        descriptor.colorAttachments[0].sourceRGBBlendFactor = .sourceAlpha
        descriptor.colorAttachments[0].destinationRGBBlendFactor = .oneMinusSourceAlpha
        descriptor.colorAttachments[0].sourceAlphaBlendFactor = .one
        descriptor.colorAttachments[0].destinationAlphaBlendFactor = .oneMinusSourceAlpha
        guard let pipeline = try? device.makeRenderPipelineState(descriptor: descriptor) else { return nil }
        descriptor.fragmentFunction = worldFragment
        guard let worldPipeline = try? device.makeRenderPipelineState(descriptor: descriptor) else { return nil }
        descriptor.fragmentFunction = library.makeFunction(name:"worldSharpFragment")
        let worldSharpPipeline=descriptor.fragmentFunction.flatMap{_ in try? device.makeRenderPipelineState(descriptor:descriptor)}
        var worldSurfacePipelines:[String:MTLRenderPipelineState]=[:]
        for (kind,function) in [("base","worldSurfaceFragment"),("sharp","worldSharpSurfaceFragment")] {
            descriptor.fragmentFunction=library.makeFunction(name:function)
            for (phase,blended) in [("solid",false),("clear",true)] {
                descriptor.colorAttachments[0].isBlendingEnabled=blended
                if descriptor.fragmentFunction != nil,let state=try? device.makeRenderPipelineState(descriptor:descriptor) {
                    worldSurfacePipelines[kind+"."+phase]=state
                }
            }
        }
        descriptor.colorAttachments[0].isBlendingEnabled=true
        descriptor.fragmentFunction = fragment
        descriptor.colorAttachments[0].writeMask = []
        let vehicleMaskPipeline=try? device.makeRenderPipelineState(descriptor:descriptor)
        descriptor.colorAttachments[0].writeMask = .all
        descriptor.fragmentFunction = library.makeFunction(name:"vehicleFragment")
        let vehiclePipeline = descriptor.fragmentFunction.flatMap {_ in try? device.makeRenderPipelineState(descriptor:descriptor)}
        descriptor.fragmentFunction = library.makeFunction(name:"vehiclePaintFragment")
        let vehiclePaintPipeline = descriptor.fragmentFunction.flatMap {_ in try? device.makeRenderPipelineState(descriptor:descriptor)}
        descriptor.fragmentFunction = library.makeFunction(name:"vehicleNativeFragment")
        let vehicleNativePipeline = descriptor.fragmentFunction.flatMap {_ in try? device.makeRenderPipelineState(descriptor:descriptor)}
        descriptor.fragmentFunction = fragment
        descriptor.vertexFunction = animatedVertex
        guard let animatedPipeline = try? device.makeRenderPipelineState(descriptor: descriptor) else { return nil }
        descriptor.vertexFunction = library.makeFunction(name: "skeletalActorVertex")
        let skeletalPipeline = descriptor.vertexFunction.flatMap { _ in try? device.makeRenderPipelineState(descriptor: descriptor) }
        descriptor.fragmentFunction=library.makeFunction(name:"ordinaryPedAtlasFragment")
        descriptor.vertexFunction=vertex
        let pedAtlasPipeline=descriptor.fragmentFunction.flatMap{_ in try? device.makeRenderPipelineState(descriptor:descriptor)}
        descriptor.vertexFunction=animatedVertex
        let pedAtlasAnimatedPipeline=descriptor.fragmentFunction.flatMap{_ in try? device.makeRenderPipelineState(descriptor:descriptor)}
        descriptor.vertexFunction=library.makeFunction(name:"skeletalActorVertex")
        let pedAtlasSkeletalPipeline=descriptor.vertexFunction.flatMap{_ in
            descriptor.fragmentFunction.flatMap{_ in try? device.makeRenderPipelineState(descriptor:descriptor)}
        }
        descriptor.fragmentFunction=library.makeFunction(name:"ordinaryPedNativeFragment")
        descriptor.vertexFunction=vertex
        let pedNativePipeline=descriptor.fragmentFunction.flatMap{_ in try? device.makeRenderPipelineState(descriptor:descriptor)}
        descriptor.vertexFunction=animatedVertex
        let pedNativeAnimatedPipeline=descriptor.fragmentFunction.flatMap{_ in try? device.makeRenderPipelineState(descriptor:descriptor)}
        descriptor.vertexFunction=library.makeFunction(name:"skeletalActorVertex")
        let pedNativeSkeletalPipeline=descriptor.vertexFunction.flatMap{_ in
            descriptor.fragmentFunction.flatMap{_ in try? device.makeRenderPipelineState(descriptor:descriptor)}
        }

        descriptor.vertexFunction = library.makeFunction(name: "nativeDomeVertex")
        descriptor.fragmentFunction = library.makeFunction(name: "nativeDomeFragment")
        let skyPipeline = descriptor.vertexFunction.flatMap { _ in try? device.makeRenderPipelineState(descriptor: descriptor) }
        var atmospherePipelines: [String: MTLRenderPipelineState] = [:]
        for (key,fragment,source,destination) in [
            ("sky","nativeSkySpriteFragment",MTLBlendFactor.one,MTLBlendFactor.one),
            ("cloud","nativeCloudSpriteFragment",.sourceAlpha,.oneMinusSourceAlpha),
            ("particle","nativeWeatherSpriteFragment",.sourceAlpha,.oneMinusSourceAlpha),
            ("splash","nativeWeatherSpriteFragment",.sourceAlpha,.one),
            ("signal","nativeTrafficSignalFragment",.sourceAlpha,.oneMinusSourceAlpha),
            ("color","nativeAtmosphereColorFragment",.sourceAlpha,.oneMinusSourceAlpha),
            ("rainbow","nativeRainbowFragment",.one,.one)] {
            descriptor.vertexFunction = library.makeFunction(name: "nativeAtmosphereVertex")
            descriptor.fragmentFunction = library.makeFunction(name: fragment)
            descriptor.colorAttachments[0].sourceRGBBlendFactor = source
            descriptor.colorAttachments[0].destinationRGBBlendFactor = destination
            if descriptor.vertexFunction != nil,descriptor.fragmentFunction != nil {
                atmospherePipelines[key] = try? device.makeRenderPipelineState(descriptor: descriptor)
            }
        }
        descriptor.vertexFunction = library.makeFunction(name: "nativeWaterVertex")
        descriptor.fragmentFunction = library.makeFunction(name: "nativeWaterFragment")
        descriptor.colorAttachments[0].sourceRGBBlendFactor = .sourceAlpha
        descriptor.colorAttachments[0].destinationRGBBlendFactor = .oneMinusSourceAlpha
        let waterPipeline = descriptor.vertexFunction.flatMap { _ in try? device.makeRenderPipelineState(descriptor: descriptor) }
        let depthDescriptor = MTLDepthStencilDescriptor()
        depthDescriptor.depthCompareFunction = .less
        depthDescriptor.isDepthWriteEnabled = true
        guard let depth = device.makeDepthStencilState(descriptor: depthDescriptor) else { return nil }
        depthDescriptor.isDepthWriteEnabled = false
        guard let markerDepth = device.makeDepthStencilState(descriptor: depthDescriptor) else { return nil }
        depthDescriptor.depthCompareFunction = .always
        guard let skyDepth = device.makeDepthStencilState(descriptor: depthDescriptor) else { return nil }
        let flash=MTLRenderPipelineDescriptor()
        flash.vertexFunction=vertex;flash.fragmentFunction=library.makeFunction(name:"nativeWeaponFlashFragment")
        flash.colorAttachments[0].pixelFormat=view.colorPixelFormat;flash.depthAttachmentPixelFormat=view.depthStencilPixelFormat
        flash.colorAttachments[0].isBlendingEnabled=true
        flash.colorAttachments[0].sourceRGBBlendFactor = .sourceAlpha;flash.colorAttachments[0].destinationRGBBlendFactor = .one
        flash.colorAttachments[0].sourceAlphaBlendFactor = .sourceAlpha;flash.colorAttachments[0].destinationAlphaBlendFactor = .one
        weaponFlashPipeline=flash.fragmentFunction.flatMap{_ in try? device.makeRenderPipelineState(descriptor:flash)}
        depthDescriptor.depthCompareFunction = .lessEqual
        guard let flashDepth=device.makeDepthStencilState(descriptor:depthDescriptor)else{return nil}
        weaponFlashDepth=flashDepth
        self.view = view
        self.device = device
        self.queue = queue
        self.pipeline = pipeline
        self.worldPipeline = worldPipeline
        self.worldSharpPipeline = worldSharpPipeline
        self.worldSurfacePipelines=worldSurfacePipelines
        self.vehiclePipeline = vehiclePipeline
        self.vehiclePaintPipeline = vehiclePaintPipeline
        self.vehicleNativePipeline = vehicleNativePipeline
        self.vehicleMaskPipeline = vehicleMaskPipeline
        self.animatedPipeline = animatedPipeline
        self.skeletalPipeline = skeletalPipeline
        self.pedAtlasPipeline=pedAtlasPipeline;self.pedAtlasAnimatedPipeline=pedAtlasAnimatedPipeline;self.pedAtlasSkeletalPipeline=pedAtlasSkeletalPipeline
        self.pedNativePipeline=pedNativePipeline;self.pedNativeAnimatedPipeline=pedNativeAnimatedPipeline;self.pedNativeSkeletalPipeline=pedNativeSkeletalPipeline
        self.skyPipeline = skyPipeline
        sceneColourRenderer=NativeSceneColourRenderer(device:device,library:library,format:view.colorPixelFormat)
        self.atmospherePipelines = atmospherePipelines
        self.waterPipeline = waterPipeline
        self.skyDepth = skyDepth
        self.depth = depth
        self.markerDepth = markerDepth
        textureLoader = MTKTextureLoader(device: device)
        super.init()
        fixedCJObserver=NativeResourceStore.shared.observe {[weak self] _ in
            guard let self else{return}
            self.synchronizeLegacyStockSource()
            self.invalidatePedAtlasSourceIfChanged()
            self.reloadAmbientPedestrianSourceIfChanged()
            self.reloadAmbientTrafficSourceIfChanged()
            self.loadNearby()
            _ = self.actorSelection.invalidateSource(self.fixedCJSourceIdentity())
            if self.fixedCJ?.invalidateIfSourceChanged()==true,self.needsFixedCJ{self.ensureFixedCJ()}
        }
        configureMovingSupport()
        groundVehicle?.onOtherMove = {[weak self] id,state in self?.onVehicleMove?(id,state)}
        groundVehicle?.others.onOfflineWreck = { [weak self] point, owner in
            guard let self, self.installedOffline, self.offlinePresentationActive else { return }
            let event = NativeWeaponEffects.blast(weapon: 16, position: point, owner: owner)
            self.applyInstalledDetonation(event, large: true)
        }
        groundVehicle?.onCouplingStep = {[weak self] _ in self?.updateVehicleCoupling()}
        groundVehicle?.onOtherCollidersChanged = {[weak self] in
            guard let self else{return}
            self.character?.otherColliders=(self.groundVehicle?.otherColliders ?? []).union(self.ambientBodies?.colliders ?? []).union(self.ambientTrafficBodies?.colliders ?? [])
        }
        character?.onPress = {[weak self] presses in
            for press in presses {
                self?.groundVehicle?.shoveOtherVehicle(body:press.body,direction:press.direction,point:press.point,speed:press.speed)
            }
        }

        groundVehicle?.onCollisions = { [weak self] collisions,body in self?.onContactAudio?(collisions,body) }
        groundVehicle?.collisionLighting = { [weak self] collider, triangle in
            self?.installedSectionCollision?.owner.metadata(collider: collider, triangle: triangle)?.surface?.lighting
        }
        groundVehicle?.onDamageEvents = { [weak self] events,body in
            guard let self else { return }
            for event in events {
                if event.type == "blow" {
                    let point = SwiftRapierWorld.rapierToGTA(SIMD3<Float>(body.position))
                    self.showBlast(weapon:16,position:point,large:true)
                    self.onVehicleExplosion?(point)
                }
            }
        }
        groundVehicle?.waterLevel = { [weak self] point in
            let gta = SIMD3<Float>(Float(point.x),Float(-point.z),Float(point.y))
            guard let height=self?.worldWater?.height(x:gta.x,y:gta.y,z:gta.z) else { return nil }
            return Double(height)
        }
        groundVehicle?.staminaLeft = { [weak self] in self?.stamina.left ?? 0 }
        groundVehicle?.takeStamina = { [weak self] amount in
            guard let self else{return false};return self.stamina.take(amount)
        }
        groundVehicle?.restStamina = { [weak self] amount in self?.stamina.rest(amount) }
        groundVehicle?.waterWave = { [weak self] point in
            let gta = SIMD3<Float>(Float(point.x),Float(-point.z),Float(point.y))
            guard let self, let base = self.worldWater?.height(x:gta.x,y:gta.y,z:gta.z),
                  let surface = self.waterSurface(at:gta) else { return .init(height:0,normal:SIMD3(0,1,0)) }
            return .init(height:Double(surface.height-base),normal:SIMD3(Double(surface.normal.x),Double(surface.normal.z),Double(-surface.normal.y)))
        }
        objectiveMarker = makeObjectiveMarker()
        groundVehicle?.onKinematicStep = {[weak self] delta in
            guard let self else { return }
            self.ambientTrafficBodies?.advanceInstalled(by: delta)
            self.displaceClosingInstalledTraffic(delta: delta)
            guard let at=self.legacyObjectClock.advance(delta:delta,now:ProcessInfo.processInfo.systemUptime)else{return}
            self.synchronizeLegacyObjectPhysics(at:at)
        }
        groundVehicle?.onContactForces = { [weak self] _, vehicle, _ in
            guard let self, self.installedOffline, self.driving, !self.isPassenger, self.health > 0,
                  let groundVehicle = self.groundVehicle else { return }
            var chassis = self.ambientTrafficBodies?.installedChassisByBody ?? [:]
            chassis[vehicle] = groundVehicle.chassisColliders
            self.applyInstalledPedestrianVehicleImpacts(chassis: chassis)
        }
        groundVehicle?.onPhysicsStep = { [weak self] in
            guard let self, self.installedOffline, !self.driving, self.installedGameplayArea == 0,
                  let traffic = self.ambientTrafficBodies else { return }
            self.applyInstalledPedestrianVehicleImpacts(chassis: traffic.installedChassisByBody)
        }
        gameCamera.trace = { [weak self] origin,direction,distance in
            guard let self else{return nil}
            return self.cameraRay(from:origin,direction:direction,distance:distance,
                originalVehiclePolicy:self.vehicleFollowCameraActive && !self.isPassenger,
                nativeFootPolicy:!self.vehicleFollowCameraActive)
        }
        gameCamera.volumeTrace = { [weak self] origin,direction,distance,radius in
            guard let self else{return 0}
            return self.cameraRay(from:origin,direction:direction,distance:distance,
                originalVehiclePolicy:self.vehicleFollowCameraActive && !self.isPassenger,
                nativeFootPolicy:!self.vehicleFollowCameraActive,radius:radius)
        }
        gameCamera.unavailableDistance = { [weak self] origin,direction,distance in
            guard let self,let vehicle=self.groundVehicle else {return 0}
            if let installed = self.installedSectionCollision {
                let covered = installed.residentCoveredDistance(from: origin, direction: direction, distance: distance)
                return covered < distance ? covered : nil
            }
            return NativeWorldRay.coverage(from:origin,to:origin+direction*distance,interior:self.isInterior,
                loaded:vehicle.isCellLoaded)?.firstUnavailable
        }
        // SA-MP camera ownership is a native adapter, not the archived driven
        // vehicle callback. Preserve its previous solid-body collision policy.
        legacyFollowCamera.trace = {[weak self] origin,direction,distance in
            self?.cameraRay(from:origin,direction:direction,distance:distance,originalVehiclePolicy:false)
        }
        legacyFollowCamera.unavailableDistance=gameCamera.unavailableDistance
        weaponEffects.trace = { [weak self] origin, direction, distance in
            guard let self else{return nil}
            if case .hit(let hit) = self.projectileWorldRay(from: origin, direction: direction, distance: distance) {
                return NativeWeaponEffects.Contact(distance:hit.distance,normal:hit.normal)
            }
            return nil
        }
        weaponEffects.geometryAvailable = { [weak self] origin,direction,distance in
            guard let self else{return false}
            if case .unavailable = self.projectileWorldRay(from: origin, direction: direction, distance: distance) { return false }
            return true
        }
        weaponEffects.onGas={[weak self] point,delta in self?.particleEffects?.burst("teargas",at:SIMD3<Double>(point),delta:Double(delta))}
        weaponEffects.onFlames={[weak self] point,delta in self?.particleEffects?.burst("fire",at:SIMD3<Double>(point),delta:Double(delta))}
        weaponEffects.onTrail={[weak self] point,delta,flaming in
            guard let effects=self?.particleEffects else{return}
            if flaming{effects.burst("molotov_flame",at:SIMD3<Double>(point),delta:Double(delta))}
            else {effects.spawn("prt_smokeii_3_expand",at:SIMD3<Double>(point),velocity:SIMD3(0,0,0.3),count:Int(floor(40*Double(delta)+Double.random(in:0..<1))),options:.init(jitter:0.4,mult:.init(size:0.35,life:0.5,alpha:0.6)))}
        }
        weaponEffects.groundHeight = { [weak self] x,y,z in
            guard let self else { return nil }
            if self.installedOffline {
                if case .hit(let hit) = self.projectileWorldRay(from: SIMD3(x, y, z), direction: SIMD3(0, 0, -1), distance: 4) {
                    return z - hit.distance
                }
                return nil
            }
            return self.collisionFor(SIMD3(x, y, z))?.height(x: x, y: y, near: z, maxDrop: 4)
        }
        weaponEffects.onDetonation = { [weak self] event in
            guard let self else { return }
            if self.installedOffline {
                guard event.owner == Self.installedProjectileOwner else { return }
                self.applyInstalledDetonation(event)
            } else {
                self.showBlast(weapon: event.weapon, position: event.position)
            }
        }
        ordinaryShotEffects.waterLevel = {[weak self] point in
            guard let height=self?.worldWater?.height(x:Float(point.x),y:Float(point.y),z:Float(point.z))else{return nil}
            return Double(height)
        }
        ordinaryShotEffects.struck = {[weak self] origin,direction,distance in
            self?.ordinaryShotWorldHit(origin:origin,direction:direction,distance:distance)?.1
        }
        ordinaryShotEffects.shellFloor = {[weak self] point,drop in
            let point=SIMD3<Float>(point)
            return self?.collisionFor(point)?.height(x:point.x,y:point.y,near:point.z,maxDrop:Float(drop)).map(Double.init)
        }
        view.delegate = self
    }

    private func collisionFor(_ point: SIMD3<Float>) -> WorldCollision? {
        let x = max(0,min(15,Int(floor((point.x+3000)/375))))
        let y = max(0,min(15,Int(floor((point.y+3000)/375))))
        return collisions["\(isInterior ? "i" : "c")\(y*16+x)"]
    }
    func synchronizeProjectiles(_ rows: [[String: Any]]) {
        guard !installedOffline else { return }
        weaponEffects.synchronizeServer(rows)
    }
    func showBlast(weapon: Int, position: SIMD3<Float>,large:Bool=false, deduplicate: Bool = true) {
        let now = ProcessInfo.processInfo.systemUptime
        if deduplicate && blasts.contains(where: { $0.1 == weapon && now-$0.2 < 0.3 && simd_distance($0.0,position)<1.5 }) { return }
        blasts.append((position,weapon,now))
        weaponEffects.receiveBlast(weapon:weapon,position:position)
        if weapon != 17 {particleEffects?.play(large ? "explosion_large":weapon==18 ? "explosion_molotov":"explosion_small",at:SIMD3<Double>(position))}
        if driving { gameCamera.shake(at: position,strength: 0.6,nowMilliseconds: now*1000) }
    }

    private static let installedProjectileOwner = NativeInstalledCivilianPopulation.playerAttackOwner
    private(set) var isolatedBlastWanted = ""

    private func projectileWorldRay(from origin: SIMD3<Float>, direction: SIMD3<Float>,
                                    distance: Float) -> NativeWorldRay.Result {
        let excluded = installedOffline ? ambientBodies?.colliders ?? [] : []
        return worldRay(from: origin, direction: direction, distance: distance, groups: 0xffff0083, excluding: excluded)
    }

    func fireInstalledProjectile(weapon: Int, ray: NativeShotTargeting.Ray) {
        guard installedOffline, offlinePresentationActive else { return }
        if (35...36).contains(weapon) {
            weaponEffects.launch(weapon: weapon, from: ray.origin, direction: ray.direction,
                                 owner: Self.installedProjectileOwner)
        } else {
            let charge = footAnimationFrame?.throwCharge
            if weaponEffects.lob(weapon: weapon, from: ray.origin, direction: ray.direction,
                                 owner: Self.installedProjectileOwner, charge: charge) != nil,
               recordIsolatedDrawing, let projectile = weaponEffects.projectiles.last {
                installedThrowTrace = String(format: "%d,%.3f,%.3f", weapon, charge ?? -1, projectile.speed)
            }
        }
    }

    func detonateInstalledSatchels() {
        guard installedOffline, offlinePresentationActive else { return }
        weaponEffects.detonateSatchels(owner: Self.installedProjectileOwner)
    }

    private func applyInstalledDetonation(_ event: NativeWeaponEffects.Detonation, large: Bool = false) {
        showBlast(weapon: event.weapon, position: event.position, large: large, deduplicate: false)
        onInstalledBlast?(large ? 51 : event.weapon, event.position)
        let playerFeet = driving ? position : character?.state.feet ?? position
        let playerDamage = event.damage(atFeet: playerFeet, visible: hasClearShot)
        if recordIsolatedDrawing, !large {
            installedBlastTrace = String(format: "%d,%.3f,%.3f,%.3f,%.3f", event.weapon,
                                         event.position.x, event.position.y, event.position.z, playerDamage)
        }
        if driving, playerDamage > 0 { groundVehicle?.applyBlast(centre: event.position) }
        if health > 0 && playerDamage > 0 { onLocalDamage?(Double(playerDamage), 51) }
        if event.weapon != 18, let groundVehicle {
            func visible(_ target: SIMD3<Float>, _ chassis: Set<UInt64>) -> Bool {
                let offset = target - event.position
                let distance = simd_length(offset)
                if distance < 0.0001 { return true }
                var excluded = chassis.union(ambientBodies?.colliders ?? [])
                if let queries = character?.queries { excluded.formUnion([queries.walker, queries.probe]) }
                switch worldRay(from: event.position, direction: offset / distance, distance: distance,
                                groups: 0xffff0083, excluding: excluded) {
                case .clear: return true
                case .hit(let hit): return hit.distance >= distance
                case .unavailable: return false
                }
            }
            // Process existing physical vehicles first. A just-displaced car
            // already receives this same blast during the ownership transfer.
            let radius = Double(event.radius)
            groundVehicle.others.applyOfflineBlast(centre: event.position, radius: radius, owner: event.owner, visible: visible)
            displaceInstalledTraffic(near: event.position, radius: radius, owner: event.owner, visible: visible)
        }
        guard let civilians = installedCivilianPopulation, let library = skeletalLibrary else { return }
        let player = event.owner == Self.installedProjectileOwner && health > 0 ? SIMD3<Double>(playerFeet) : nil
        let wantedBefore = civilians.wantedScore
        civilians.applyExplosion(at: event.position, player: player, time: installedPopulationSeconds,
            damage: { event.damage(atFeet: $0, visible: hasClearShot) }, loaded: installedCivilianModelLoaded,
            visible: hasClearShot, duration: library.duration(of:))
        if recordIsolatedDrawing {
            isolatedBlastWanted = "\(event.weapon),\(player == nil ? 0 : 1),\(wantedBefore),\(civilians.wantedScore)"
        }
    }

    private func displaceInstalledTraffic(near centre: SIMD3<Float>, radius: Double, owner: String?,
                                          visible: @escaping (SIMD3<Float>, Set<UInt64>) -> Bool) {
        for frame in presentedAmbientTraffic {
            displaceInstalledTraffic(frame, transition: .blast(velocity: SIMD3<Float>(frame.velocity),
                yawRate: frame.body.spin, centre: centre, radius: radius, owner: owner, visible: visible))
        }
    }

    private func displaceClosingInstalledTraffic(delta: Double) {
        guard installedOffline, installedGameplayArea == 0, driving, !isPassenger, health > 0,
              let groundVehicle, let player = groundVehicle.collisionDriverBody, let traffic = ambientTrafficBodies else { return }
        for contact in traffic.closingContacts(with: player.id, chassis: groundVehicle.chassisColliders,
                                              radius: player.radius, delta: delta) {
            guard let frame = presentedAmbientTraffic.first(where: { $0.identity.id == contact.id && $0.generation == contact.generation }) else { continue }
            displaceInstalledTraffic(frame, transition: .collision(contact.body))
        }
    }

    private func collisionRoadDriver(population: NativeInstalledTrafficPopulation,
                                     frame: NativeAmbientTrafficScene.Frame, length: Double, vehicleID: String)
        -> NativeUnattendedVehicle.RoadDriver? {
        guard var route = population.collisionRoute(id: frame.identity.id, generation: frame.generation) else { return nil }
        return { [weak self, weak population] state, body, stable, delta in
            guard let self, let population, self.installedOffline, self.offlinePresentationActive,
                  self.installedGameplayArea == 0, self.installedTrafficPopulation === population,
                  let ground = self.installedSectionCollision, let playerVehicle = self.groundVehicle else { return nil }
            let point = SwiftRapierWorld.rapierToGTA(state.position)
            guard simd_distance_squared(point, self.position) < 90 * 90 else { return nil }
            if let driver = self.installedTrafficDrivers[vehicleID], !driver.police, driver.gunfireDanger != nil {
                return .init(pedals: SIMD2(0, 0.65))
            }
            let forward = state.rotation.act(SIMD3<Float>(0, 0, -1))
            let facing = SwiftRapierWorld.rapierToGTA(forward)
            let horizontal = SIMD2<Double>(Double(facing.x), Double(facing.y))
            let heading = simd_length_squared(horizontal) > 0.001 ? simd_normalize(horizontal) : .zero
            let speed = Double(simd_dot(state.linearVelocity, forward))
            var excluded = playerVehicle.otherColliders.union(playerVehicle.chassisColliders)
            excluded.formUnion(self.ambientTrafficBodies?.colliders ?? [])
            if let queries = self.character?.queries { excluded.formUnion([queries.walker, queries.probe]) }
            let controls = population.collisionControls(route: &route, position: SIMD3<Double>(point),
                forward: heading, speed: speed, stable: stable, time: self.installedPopulationSeconds,
                delta: delta, length: length, pursuit: self.installedRoadPursuit, ground: { part in
                    ground.support(near: SIMD3<Float>(part), above: 0.9, below: 1.6, excluding: excluded,
                                   requiresDrivingSurface: true).map { SIMD3<Double>($0) }
                }, clearance: { direction, length in
                    let cast = SIMD3<Float>(Float(direction.x), 0, Float(-direction.y))
                    let range = Float(max(length + 4, min(32, speed * speed / 7 + length + 4)))
                    let origin = state.position + SIMD3(0, 0.4, 0)
                    let obstacle = playerVehicle.world.queryRay(origin: origin, direction: cast, distance: range,
                        groups: 0xffff0083, flags: 8, excludingBodies: [body])
                    let solid = obstacle.map { max(0, Double($0.distance) - length * 0.5 - 0.6) } ?? .infinity
                    var pedestrians = self.installedCivilianPopulation?.walkers.compactMap {
                        $0.health > 0 && !$0.isDown ? $0.feet : nil
                    } ?? []
                    if !self.driving, self.characterActive, self.health > 0, let foot = self.character?.state.feet {
                        pedestrians.append(SIMD3<Double>(foot))
                    }
                    return min(solid, NativeInstalledTrafficPopulation.clearance(aheadOf: SIMD3<Double>(point),
                        along: direction, points: pedestrians, gap: length * 0.5 + 0.85))
                })
            guard let controls else { return nil }
            return .init(throttle: controls.pedals.x, steer: controls.steer, handbrake: false, pedals: controls.pedals)
        }
    }

    @discardableResult
    private func displaceInstalledTraffic(_ frame: NativeAmbientTrafficScene.Frame,
                                          transition: NativeOtherVehicles.OfflineTrafficTransition) -> String? {
        guard installedOffline, installedGameplayArea == 0, let population = installedTrafficPopulation,
              let colliders = ambientTrafficBodies, let groundVehicle, let section = installedSection,
              let car = section.roadCars[String(frame.identity.model)] else { return nil }
        let generation = frame.generation, trafficID = frame.identity.id
        let oldChassis = colliders.colliderIDs(id: trafficID, generation: generation)
        guard !oldChassis.isEmpty else { return nil }
        let point: SIMD3<Float>, angles: (pitch: Double, heading: Double, roll: Double)
        let leavesAfterBlast: Bool
        switch transition {
        case .blast:
            point = SIMD3<Float>(frame.body.position)
            angles = (frame.body.pitch, -frame.body.heading, 0)
            leavesAfterBlast = true
        case .collision(let state):
            point = SwiftRapierWorld.rapierToGTA(state.position)
            angles = NativeUnattendedVehicle.euler(NativeUnattendedVehicle.quaternion(state.rotation))
            leavesAfterBlast = false
        case .parkedPatrol, .stoppedForEntry, .gunfire, .driverHit:
            point = SIMD3<Float>(frame.body.position)
            angles = (frame.body.pitch, -frame.body.heading, 0)
            leavesAfterBlast = false
        }
        let id = NativeInstalledTrafficPopulation.displacedVehiclePrefix + "\(generation)/\(UUID().uuidString)"
        guard let vehicle = RemoteVehicle(row: [id, car.source.modelName, frame.code,
                   point.x, point.y, point.z, angles.heading, angles.pitch, angles.roll, Int(frame.health)]) else { return nil }
        let source = NativeOtherVehicles.Pose(id: id, code: vehicle.code, position: vehicle.position,
            heading: vehicle.heading, pitch: vehicle.pitch, roll: vehicle.roll, health: vehicle.health, offlineDamage: true)
        let roadDriver = leavesAfterBlast ? nil : car.physics.flatMap {
            collisionRoadDriver(population: population, frame: frame, length: $0.length, vehicleID: id)
        }
        let accepted = groundVehicle.others.displaceOfflineTraffic(source, wheelPhase: frame.body.wheelPhase,
            colliders: oldChassis, transition: transition, roadDriver: roadDriver) {
            guard population.removeForPhysics(id: trafficID, generation: generation) else { return false }
            let retired = colliders.remove(id: trafficID, generation: generation)
            character?.motor.installedTrafficColliders.subtract(retired)
            character?.otherColliders.subtract(retired)
            return true
        }
        guard accepted else { return nil }
        presentedAmbientTraffic.removeAll { $0.identity.id == trafficID && $0.generation == generation }
        trafficOccupantSeats.removeAll { $0.id == trafficID && $0.generation == generation }
        if let skin = frame.driverSkin {
            let rider = InstalledTrafficDriver(generation: generation, skin: skin, vehicleModel: String(frame.identity.model),
                                               leavesAfterBlast: leavesAfterBlast,
                                               policeTrafficID: frame.police ? trafficID : nil)
            rider.previousPose = trafficRiderOwners["c\(trafficID).0"]?.heldOutput?.pose
            installedTrafficDrivers[id] = rider
        }
        let replacement = applying(groundVehicle.otherVehicle(id), to: vehicle)
        remoteVehicles.append(replacement)
        onInstalledTrafficDisplaced?(replacement)
        if recordIsolatedDrawing {
            switch transition {
            case .blast:
                isolatedTrafficBlast = String(format: "%@,%llu,%u,%.3f,%.3f", id, generation, frame.identity.model,
                    simd_length(frame.velocity), groundVehicle.otherVehicle(id).map { Double(simd_length($0.velocity)) } ?? -1)
            case .collision(let state):
                isolatedTrafficCollision = String(format: "%@,%llu,%u,%.3f,%.3f", id, generation, frame.identity.model,
                    simd_length(state.linearVelocity), groundVehicle.otherVehicle(id).map { simd_length($0.velocity) } ?? -1)
            case .parkedPatrol, .stoppedForEntry, .gunfire, .driverHit:
                break
            }
        }
        return id
    }

    private func advanceInstalledWeaponExposure(delta: Double) {
        guard installedOffline, offlinePresentationActive else { return }
        guard health > 0 else {
            installedWeaponExposure.reset()
            setOriginalActorEffects(burning: false, coughing: false)
            return
        }
        let feet = character?.state.feet ?? position
        let exposed = !driving && !swimming
        let touchesFlame = exposed && weaponEffects.flameTouches(atFeet: feet, visible: hasClearShot)
        let inhalesGas = exposed && weaponEffects.gassed(atFeet: feet, visible: hasClearShot)
        for damage in installedWeaponExposure.stepInstalledExposure(delta: delta, touchesFlame: touchesFlame,
                                                                     inhalesGas: inhalesGas, swimming: swimming) {
            onLocalDamage?(damage.amount, damage.weapon)
        }
        setOriginalActorEffects(burning: installedWeaponExposure.burning && health > 0,
                               coughing: installedWeaponExposure.coughing)
    }

    func streamWeapon(_ weapon: Int?, delta: Float) {
        if let weapon {
            guard let ray=acceptedStreamRay,ray.weapon==weapon else{weaponEffects.endStream();return}
            guard let stream = weaponEffects.stream(weapon: weapon, from: ray.origin, direction: ray.direction, delta: delta) else { return }
            if installedOffline && offlinePresentationActive {
                installedCivilianPopulation?.applyFireStream(weapon: weapon, elapsed: Double(delta),
                                                              source: Self.installedProjectileOwner) { walker in
                    guard let model = pedModels[String(walker.model)], installedActors[model] != nil else { return false }
                    return weaponEffects.streamReaches(atFeet: SIMD3<Float>(walker.feet), stream: stream)
                }
            }
            let name = weapon == 37 ? "flamethrower" : weapon == 41 ? "spraycan" : "extinguisher"
            let rotation = simd_quatd(from: SIMD3<Double>(0, 1, 0), to: SIMD3<Double>(stream.direction))
            particleEffects?.burst(name, at: SIMD3<Double>(stream.position), delta: Double(min(delta, 0.1)),
                options: .init(clock: Double(min(1, stream.held)), turn: rotation))
        } else { weaponEffects.endStream() }
    }

    var position: SIMD3<Float> { camera }
    var cameraHeading:Float { heading }
    private var weaponEventFeet:SIMD3<Float>?
    /// Animation markers can run inside several fixed steps before the display
    /// pose is published. A shot must use that event's current physics feet.
    var shotFeet:SIMD3<Float> {weaponEventFeet ?? camera}
    func weaponMuzzle(weapon:Int,left:Bool)->NativeWeaponMuzzle.Sample? {
        guard weapon==equippedWeapon,health>0,!driving else{return nil}
        var source:NativeWeaponMuzzle.Pose?
        if let name=pedModels[String(localSkin)],let actor=skeletalActors[name],let library=skeletalLibrary,let frame=footAnimationFrame {
            let pose=localFootPose(actor:actor,library:library,frame:frame,at:riderMonotonicNow())
            source = .init(weapon:weapon,feet:shotFeet,actorToWorld:Self.translation(shotFeet)*Self.rotationZ(-actorHeading),
                rightHand:actor.transform(bone:24,in:pose),leftHand:actor.transform(bone:34,in:pose),visible:frame.handWeaponVisible)
        }
        return NativeWeaponMuzzle.sample(weapon:weapon,left:left,feet:shotFeet,
            definition:weaponMuzzleCatalog?.definition(weapon:weapon,skill:footWeaponDefinitions[weapon]?.skill),pose:source)
    }
    /// Capture before inventory consumption can change the selected weapon or
    /// readiness. The accepted marker later resolves this immutable snapshot.
    func captureLocalShot(weapon:Int,left:Bool,range:Float,pellets:Int,accuracy:Double,damage:Double,
                          muzzle:NativeWeaponMuzzle.Sample,barrelClear:Bool)->NativeLocalShots.Input? {
        guard NativeLocalShots.weapons.contains(weapon),!driving,let frame=gameCameraFrame,let definition=weaponMuzzleCatalog?.definition(weapon:weapon,skill:footWeaponDefinitions[weapon]?.skill),
              footWeaponDefinitions[weapon]?.use=="gun" else{return nil}
        let forward=frame.target-frame.source
        guard simd_length_squared(forward)>0 else{return nil}
        let gunReady=heldWeaponMeshReady(weapon)
        let actualMuzzle=gunReady && muzzle.posed ? SIMD3<Double>(barrelClear ? muzzle.origin:muzzle.safetyOrigin):nil
        var input=NativeLocalShots.Input(weapon:weapon,range:Double(range),pellets:pellets,accuracy:accuracy,damage:damage,
            feet:SIMD3<Double>(shotFeet),heading:Double(actorHeading),crouched:crouching,
            camera:SIMD3<Double>(frame.aimSource ?? frame.source),forward:SIMD3<Double>(simd_normalize(forward)),
            up:SIMD3(0,0,1),verticalFov:Double(frame.verticalFov),aspect:Double(view.drawableSize.width/max(1,view.drawableSize.height)),
            muzzle:actualMuzzle,hipOrigin:muzzle.handOrigin.map{SIMD3<Double>($0)+SIMD3(0,0,Double(definition.offset.z)+0.15)},
            scoped:frame.hidesPlayer,hip:!aiming,milliseconds:riderMonotonicNow()*1000)
        input.crouchOffset=gameCamera.footShotCrouchDrop
        if !barrelClear{input.coverOrigin=SIMD3<Double>(muzzle.safetyOrigin)}
        return input
    }
    private func beginInstalledCivilianExitBlend(walker:NativeInstalledCivilianPopulation.Walker,
        actor:NativeSkeletalActor,pose:NativeSkeletalActor.Pose,model:simd_float4x4,
        library:NativeSkeletalAnimationLibrary,at time:Double) {
        guard time.isFinite,walker.health>0,walker.reaction==nil else{return}
        let root=actor.footRootPose(fromRider:pose,model:model,feet:SIMD3<Float>(walker.feet),
            heading:Float(walker.heading),library:library)
        installedCivilianExitBlends[walker.id]=(ObjectIdentifier(actor),pose,root,walker.feet,time)
    }

    private func installedCivilianExitPose(walker:NativeInstalledCivilianPopulation.Walker,
        actor:NativeSkeletalActor,blends:[NativeSkeletalBlend],library:NativeSkeletalAnimationLibrary,
        at time:Double)->NativeSkeletalActor.Pose {
        var previous:NativeSkeletalActor.Pose?,root:(turn:simd_quatf,place:SIMD3<Float>)?,transition:Float=1
        if let blend=installedCivilianExitBlends[walker.id] {
            let age=time-blend.started
            if blend.actor==ObjectIdentifier(actor),walker.health>0,walker.reaction==nil,
               age.isFinite,age>=0,age<0.25,simd_distance(walker.feet,blend.feet)<2 {
                previous=blend.pose;root=blend.root;transition=Float(age/0.25)
            } else {installedCivilianExitBlends[walker.id]=nil}
        }
        return actor.originalPose(blends:blends,library:library,previous:previous,
            transition:transition,previousRoot:root)
    }

    /// Rebase once at local adoption, then let the existing pedestrian motor
    /// own subsequent movement. The captured car root must not be interpreted
    /// as an on-foot root or recalculated against each moving foot frame.
    private func ambientRiderFootBlend(actor:NativeSkeletalActor,pose:NativeSkeletalActor.Pose,
        model:simd_float4x4,feet:SIMD3<Double>,heading:Double,
        library:NativeSkeletalAnimationLibrary,at time:Double)->AmbientFootBlend? {
        guard time.isFinite,heading.isFinite,(0..<3).allSatisfy({feet[$0].isFinite}),
              let root=actor.footRootPose(fromRider:pose,model:model,feet:SIMD3<Float>(feet),
                  heading:Float(heading),library:library),
              (0..<3).allSatisfy({root.place[$0].isFinite}),
              (0..<4).allSatisfy({root.turn.vector[$0].isFinite}) else{return nil}
        return .init(actor:actor,pose:pose,root:root,feet:feet,start:time)
    }

    private func ambientRiderFootPose(actor:NativeSkeletalActor,library:NativeSkeletalAnimationLibrary,
        frame:NativeFootAnimation.Frame,feet:SIMD3<Double>,blend:AmbientFootBlend?,at time:Double)->NativeSkeletalActor.Pose {
        var previous:NativeSkeletalActor.Pose?,root:(turn:simd_quatf,place:SIMD3<Float>)?,transition:Float=1
        if let blend {
            let age=time-blend.start
            if (blend.actor === actor || blend.actor.matchesRig(actor)),age.isFinite,age>=0,age<0.25,
               simd_distance(feet,blend.feet)<2 {
                previous=blend.pose;root=blend.root;transition=Float(age/0.25)
            }
        }
        return actor.originalPose(blends:frame.blends,library:library,aim:frame.aim,hiddenBones:frame.hiddenBones,
            previous:previous,transition:transition,previousRoot:root,
            figurePitch:frame.figurePitch,figureRoll:frame.figureRoll,legBend:frame.legBend)
    }

    private func installedCivilianPose(for walker: NativeInstalledCivilianPopulation.Walker,
                                       avatar actor: NativeInstalledWalkAvatar, time: Double)
        -> (walk: String, pose: NativeSkeletalActor.Pose, fleeing: Bool, sampledClip: String?)? {
        let gait = actor.source.locomotion, library = actor.source.library
        let walk = gait.qualified(gait.walk), idle = gait.qualified(gait.idle)
        guard let walkDuration = library.duration(of: walk), let idleDuration = library.duration(of: idle),
              walkDuration > 0, idleDuration > 0 else { return nil }
        let run = walker.runBlend > 0.001 ? gait.runningPath(in: library) : nil
        let runWeight = run == nil ? 0 : min(walker.walkBlend, walker.runBlend)
        var locomotion: [NativeSkeletalBlend] = [
            .init(clip: idle, time: time.truncatingRemainder(dividingBy: idleDuration), weight: 1 - walker.walkBlend),
            .init(clip: walk, time: walker.animationTime.truncatingRemainder(dividingBy: walkDuration),
                  weight: walker.walkBlend - runWeight, zeroSide: true)
        ]
        if let run, let duration = library.duration(of: run.clip) {
            locomotion.append(.init(clip: run.clip, time: walker.animationTime.truncatingRemainder(dividingBy: duration),
                                    weight: runWeight, zeroSide: true))
        }
        let lookTime = walker.health > 0 ? walker.crossingLookTime : nil
        let look = lookTime.map {
            [NativeSkeletalBlend(clip: gait.crossingClip, time: $0, weight: 1, zeroSide: true)]
        }
        let blends = walker.reaction.map { reaction -> [NativeSkeletalBlend] in
            let fadeIn = min(1, reaction.elapsed / 0.08)
            let holdsPose = reaction.holdsPose || (reaction.isDown && reaction.priorPose == nil)
            let fadeOut = walker.health > 0 && !holdsPose ? min(1, (reaction.duration - reaction.elapsed) / 0.10) : 1
            let weight = max(0, min(fadeIn, fadeOut))
            let base = reaction.priorPose.flatMap { prior -> [NativeSkeletalBlend]? in
                guard fadeIn < 1 else { return nil }
                return [.init(clip: prior.clip, time: prior.duration, weight: 1, zeroSide: true)]
            } ?? locomotion
            return base.map {
                .init(clip: $0.clip, time: $0.time, weight: $0.weight * (1 - weight), zeroSide: $0.zeroSide)
            } + [.init(clip: reaction.clip, time: min(reaction.elapsed, reaction.duration), weight: weight, zeroSide: true)]
        } ?? look ?? locomotion
        let pose = installedCivilianExitPose(walker:walker,actor:actor.gpu.actor,blends:blends,library:library,at:time)
        let sampled = recordIsolatedDrawing ? blends.max(by: { $0.weight < $1.weight })?.clip : nil
        return (walk, pose, runWeight > 0.5 && walker.reaction == nil, sampled)
    }

    private func installedCivilianShotPerson(_ walker: NativeInstalledCivilianPopulation.Walker) -> NativeLocalShots.Person? {
        guard walker.health > 0, let name = pedModels[String(walker.model)], let avatar = installedActors[name],
              let frame = installedCivilianPose(for: walker, avatar: avatar, time: installedPopulationSeconds) else { return nil }
        let transform = Self.translation(SIMD3<Float>(walker.feet)) * Self.rotationZ(-Float(walker.heading))
        let spheres = shotSpheres(actor: avatar.gpu.actor, pose: frame.pose, transform: transform)
        guard !spheres.isEmpty else { return nil }
        return .init(id: "offline-civilian/\(walker.id)", feet: walker.feet, heading: walker.heading,
                     crouched: false, posed: spheres)
    }

    func resolveLocalShot(_ input:NativeLocalShots.Input)->NativeLocalShots.Frame? {
        let targetDistance=input.weapon==34 && input.scoped ? (NativeLocalShots.scopedRange(camera:input.camera,feet:input.feet).map{$0+2} ?? 130):130
        if let source = input.firingVehicle {
            guard installedOffline, driving, !isPassenger, source == currentVehicleID else { return nil }
        }
        let ownChassis = input.firingVehicle == nil ? [] : groundVehicle?.chassisColliders ?? []
        let submittedVehicles = currentLocalShotVehicleFrames().filter { frame in
            guard let source = input.firingVehicle else { return true }
            return frame.key != "vehicle:\(source)"
        }
        let vehicleFrames = submittedVehicles.filter { $0.mesh != nil }
        let pendingVehicles = submittedVehicles.filter { $0.mesh == nil }
        var excluded=(ambientBodies?.colliders ?? []).union(ownChassis)
        for frame in vehicleFrames {
            switch frame.owner {
            case .player(let id,_):
                if let vehicle=presentedRemotePlayers.first(where:{$0.id==id})?.vehicleID {excluded.formUnion(groundVehicle?.shotVehicleColliders(id:vehicle) ?? [])}
            case .registered(let id,_):excluded.formUnion(groundVehicle?.shotVehicleColliders(id:id) ?? [])
            case .traffic(let id,let generation):excluded.formUnion(ambientTrafficBodies?.colliderIDs(id:id,generation:generation) ?? [])
            }
        }
        let physical=(groundVehicle?.otherColliders ?? []).union(groundVehicle?.chassisColliders ?? []).union(ambientTrafficBodies?.colliders ?? [])
        // The installed vehicle proxy also participates in the world mask.
        // Let the exact shot mesh determine the hit, with unready vehicles
        // admitted only as unresolved cover through the second query.
        let worldExcluded = installedOffline ? physical : ownChassis
        let hasUnresolvedVehicleCover = !physical.subtracting(excluded).isEmpty
        var people=livingRemotePlayers.filter {
            Self.remoteAppearanceIsFoot(code:$0.code,ridingVehicleID:$0.ridingVehicleID) && $0.life>0 &&
                simd_distance(SIMD3<Double>($0.position),input.feet)<targetDistance && actorName(code:$0.code).flatMap{skeletalActors[$0]} != nil
        }.map { player in
            var person=NativeLocalShots.Person(id:player.id,feet:SIMD3<Double>(remoteSupportPosition(player) ?? player.position),
                heading:Double(player.heading),crouched:player.crouching)
            person.posed=currentLocalShotPersonBody(.player(player.id)) ?? []
            return person
        } + presentedAmbientPedestrians.filter{!$0.dead}.map {
            var person=NativeLocalShots.Person(id:$0.targetID,feet:$0.position,heading:$0.heading,crouched:$0.state?.mood==1)
            person.posed=currentLocalShotPersonBody(.ambient($0.id)) ?? []
            return person
        }
        if let civilians = installedCivilianPopulation {
            people += civilians.walkers.compactMap { installedCivilianShotPerson($0) }
        }
        return localShots.fire(input,people:people,world:{[weak self] ray in
            guard let self else{return .unavailable(0)}
            func trace(_ groups:UInt32,excluding:Set<UInt64>=[])->NativeLocalShots.World {
                switch self.worldRay(from:SIMD3<Float>(ray.origin),direction:SIMD3<Float>(ray.direction),distance:Float(ray.range),groups:groups,excluding:excluding) {
                case .clear:return .clear
                case .hit(let hit):return .hit(Double(hit.distance))
                case .unavailable(let at):return .unavailable(Double(at))
                }
            }
            let world=trace(0xffff0001,excluding:worldExcluded)
            let physicalCover = NativeLocalShots.cover(world:world,unresolved:hasUnresolvedVehicleCover ? trace(0xffff0082,excluding:excluded):nil)
            let pendingCover = pendingVehicles.lazy.compactMap {
                NativeLocalShots.pendingVehicleCover(ray: ray, body: $0.body, low: $0.low, high: $0.high)
            }.min()
            return NativeLocalShots.cover(world: physicalCover, unresolved: pendingCover.map { .unavailable($0) })
        },vehicles:{[weak self] ray in self?.localVehicleShotHits(ray,frames:vehicleFrames) ?? []})
    }
    func applyInstalledShots(_ frame: NativeLocalShots.Frame, input: NativeLocalShots.Input) {
        guard installedOffline, offlinePresentationActive else { return }
        let owner = Self.installedProjectileOwner
        for impact in frame.offlineVehicleDamage(perPellet: input.damage) {
            switch impact.vehicle {
            case .driven:
                // This namespace belongs to offline NPC queries only. A local
                // player's ordinary shot must never acquire its own vehicle.
                continue
            case let .parked(id, incarnation):
                guard currentVehicleID != id, localShotRegisteredOwners.generation(id) == incarnation else { continue }
                if impact.struckChassis {
                    groundVehicle?.others.applyOfflineGunfire(id: id, hull: impact.hull, tyres: impact.tyres, owner: owner)
                }
                if impact.driver > 0, let driver = installedTrafficDrivers[id], driver.playback?.inside == true {
                    damageInstalledTrafficDriver(driver, id: id, damage: impact.driver, from: input.feet)
                }
            case let .traffic(id, generation):
                guard let traffic = presentedAmbientTraffic.first(where: { $0.identity.id == id && $0.generation == generation }) else { continue }
                let velocity = SIMD3<Float>(traffic.velocity)
                let transition: NativeOtherVehicles.OfflineTrafficTransition
                if impact.struckChassis {
                    transition = .gunfire(velocity: velocity, yawRate: traffic.body.spin, hull: impact.hull,
                                          tyres: impact.tyres, owner: owner)
                } else {
                    guard traffic.driverSkin != nil else { continue }
                    transition = .driverHit(velocity: velocity, yawRate: traffic.body.spin)
                }
                if let replacement = displaceInstalledTraffic(traffic, transition: transition),
                   impact.driver > 0, let driver = installedTrafficDrivers[replacement] {
                    damageInstalledTrafficDriver(driver, id: replacement, damage: impact.driver, from: input.feet)
                }
            }
        }
        guard let civilians = installedCivilianPopulation, let library = skeletalLibrary else { return }
        let prefix = "offline-civilian/"
        for claim in frame.claims {
            guard claim.kind == 1, let target = claim.target?.id, target.hasPrefix(prefix),
                  let id = UInt64(target.dropFirst(prefix.count)) else { continue }
            if civilians.receiveDamage(id: id, from: input.feet, damage: input.damage * Double(claim.pellets),
                                       at: installedPopulationSeconds, duration: library.duration(of:)) {
                civilians.reportPlayerAttack(.weapon(input.weapon), victim: id, from: input.feet,
                                              at: installedPopulationSeconds,
                                              loaded: installedCivilianModelLoaded, visible: hasClearShot)
            }
        }
    }
    private func damageInstalledTrafficDriver(_ driver: InstalledTrafficDriver, id: String,
                                               damage: Double, from attacker: SIMD3<Double>) {
        guard !driver.dead, driver.exitSide == nil, damage.isFinite, damage > 0 else { return }
        let previousHealth = driver.health
        driver.health = max(0, driver.health - damage)
        driver.gunfireDanger = attacker
        if driver.dead { groundVehicle?.others.releaseOfflineDriver(id: id) }
        installedCivilianPopulation?.reportSeatedDriverShot(generation: driver.generation, officer: driver.police,
            from: attacker, at: installedPopulationSeconds, loaded: installedCivilianModelLoaded, visible: hasClearShot)
        if recordIsolatedDrawing, let body = groundVehicle?.otherVehicle(id) {
            isolatedTrafficDriverShot = String(format: "%@,%llu,%.1f,%.1f,%d,%d,%.3f",
                id, driver.generation, previousHealth, driver.health, body.health, driver.police ? 1 : 0, simd_length(body.velocity))
        }
    }
    func alertInstalledCivilians(from muzzle: SIMD3<Float>) {
        guard installedOffline, offlinePresentationActive else { return }
        installedCivilianPopulation?.hearGunfire(from: SIMD3<Double>(muzzle), at: installedPopulationSeconds)
        installedCivilianPopulation?.reportPlayerGunfire(SIMD3<Double>(shotFeet), at: installedPopulationSeconds,
                                                        loaded: installedCivilianModelLoaded, visible: hasClearShot)
    }
    private func localTrafficPedestrian() -> NativePedestrianVehicleContact.Pedestrian? {
        guard installedOffline, !driving, characterActive, health > 0, !swimController.on,
              !personalFlight.on, climb == nil, let character, let animator = footAnimator, !animator.floored else { return nil }
        let velocity = character.stepVelocity
        // Offline civilian IDs start at one. Use zero for the local player.
        return .init(id: 0, feet: SIMD3<Double>(character.state.feet), velocity: SIMD3(velocity.x, -velocity.z, velocity.y))
    }

    private func applyLocalTrafficImpact(_ hit: NativePedestrianVehicleContact.Impact, damage: Double) {
        guard let animator = footAnimator, health > 0 else { return }
        let direction = simd_normalize(SIMD3(hit.direction.x, 0, -hit.direction.y))
        let impulse = direction * min(12, 0.6 * hit.speed)
        let side = NativeFootLocomotion.supportKnockSide(velocity: impulse, heading: Double(actorHeading))
        let kind = ["koSkidBack", "koSpinR", "koSkidFront", "koSpinL"][side]
        if let onLocalDamage { onLocalDamage(damage, 49) }
        else {
            health = max(0, health - Int(damage.rounded(.up)))
            onLocalHealth?(health)
        }
        crouching = false
        cancelWeaponInput()
        footLocomotion.setKnockMomentum(impulse)
        if health > 0 { _ = animator.knock(kind) }
        else {
            footDeathKind = kind
            animator.die(kind, correctExisting: true)
        }
    }

    private func applyInstalledPedestrianVehicleImpacts(chassis: [UInt64: Set<UInt64>]) {
        guard installedOffline, offlinePresentationActive,
              let groundVehicle, !chassis.isEmpty || installedPedestrianVehicleContact != nil else { return }
        if installedPedestrianVehicleContact == nil {
            installedPedestrianVehicleContact = NativePedestrianVehicleContact(world: groundVehicle.world)
        }
        let population = installedCivilianPopulation
        var pedestrians = population?.walkers.compactMap { walker -> NativePedestrianVehicleContact.Pedestrian? in
            guard walker.health > 0, !walker.isDown,
                  let model = pedModels[String(walker.model)], installedActors[model] != nil else { return nil }
            return .init(id: walker.id, feet: walker.feet, velocity: walker.walkingVelocity)
        } ?? []
        if let player = localTrafficPedestrian() { pedestrians.append(player) }
        let hits = installedPedestrianVehicleContact?.impacts(chassisByBody: chassis, pedestrians: pedestrians) ?? []
        for hit in hits {
            let damage = min(100, (hit.speed - 2) * 8)
            if hit.id == 0 {
                applyLocalTrafficImpact(hit, damage: damage)
                if recordIsolatedDrawing {
                    installedLocalTrafficImpactTrace = String(format: "%.3f,%d", hit.speed, health)
                }
                continue
            }
            guard let population, let library = skeletalLibrary else { continue }
            let impact = NativeInstalledCivilianPopulation.VehicleImpact(body: hit.body, speed: hit.speed, direction: hit.direction)
            let applied = population.receiveDamage(id: hit.id, from: hit.approach, damage: damage, at: installedPopulationSeconds,
                                                   vehicleImpact: impact, duration: library.duration(of:))
            if applied {
                let playerOwned = chassis[hit.body] == groundVehicle.chassisColliders
                if playerOwned {
                    population.reportPlayerAttack(.vehicle, victim: hit.id, from: SIMD3<Double>(position),
                                                   at: installedPopulationSeconds,
                                                   loaded: installedCivilianModelLoaded, visible: hasClearShot)
                }
                if recordIsolatedDrawing {
                    installedVehiclePedestrianImpactTrace = String(format: "%llu,%d,%.3f,%d", hit.id,
                                                                   playerOwned ? 1 : 0, hit.speed, hit.betweenSteps ? 1 : 0)
                }
            }
        }
    }
    func presentLocalShot(_ frame:NativeLocalShots.Frame,input:NativeLocalShots.Input,left:Bool,beforePellets:()->Void) {
        let kinds=Set(frame.pellets.map(\.kind))
        let fresh=kinds.reduce(false){fresh,kind in localShotKindsReported.insert(input.weapon*10+kind).inserted || fresh}
        if fresh {
            let description=kinds.sorted().map(String.init).joined(separator:",")
            ordinaryShotLogger.info("Resolved own ordinary shot weapon \(input.weapon,privacy:.public) pellets \(frame.pellets.count,privacy:.public) claims \(frame.claims.count,privacy:.public) kinds \(description,privacy:.public) collision complete \(frame.collisionComplete,privacy:.public)")
        }
        ordinaryShotEffects.particles=particleEffects;ordinaryShotEffects.eye=SIMD3<Double>(audioEar)
        weaponFlashes.fire(identity:"own",weapon:input.weapon,left:left,
            twin:input.firingVehicle == nil && weaponMuzzleCatalog?.definition(weapon:input.weapon,skill:footWeaponDefinitions[input.weapon]?.skill)?.twin == true,
            at:weaponFlashTime,model:pedModels[String(localSkin)],ready:weaponFlashReady(input.weapon))
        beforePellets()
        for (index,pellet)in frame.pellets.prefix(5).enumerated() {
            ordinaryShotEffects.shot(pellet.event,gunsmoke:false)
            if index==0,!input.scoped,pellet.visualOrigin != pellet.end {
                particleEffects?.play("gunsmoke",at:pellet.visualOrigin)
                ordinaryShotEffects.casing(weapon:input.weapon,at:pellet.visualOrigin,direction:pellet.ray.direction)
            }
        }
    }
    private static func shotMatrix(_ value:simd_float4x4)->simd_double4x4 {
        .init(columns:(SIMD4<Double>(value.columns.0),SIMD4<Double>(value.columns.1),SIMD4<Double>(value.columns.2),SIMD4<Double>(value.columns.3)))
    }
    private func shotSpheres(actor:NativeSkeletalActor,pose:NativeSkeletalActor.Pose,transform:simd_float4x4)->[NativeLocalShots.BodySphere] {
        NativeLocalShots.posedBody(transform:transform){actor.transform(bone:$0,in:pose)}
    }
    /// Completed presentation geometry belongs to one admitted actor. A wire
    /// ID reused after a skin, life or vehicle transition cannot inherit it.
    private func currentLocalShotPersonBody(_ key:LocalShotPersonKey)->[NativeLocalShots.BodySphere]? {
        guard localShotVehicleSource==fixedCJSourceIdentity(),let frame=localShotPeople[key],
              skeletalActors[frame.model] === frame.actor else{return nil}
        switch (key,frame.owner) {
        case (.player(let id),.player(let target,let skin)):
            guard target==id,localShotPlayerOwners.generation(id)==frame.incarnation,
                  let player=presentedRemotePlayers.first(where:{$0.id==id}),player.life>0,
                  player.skin==skin,actorName(code:player.code)==frame.model,
                  Self.remoteAppearanceIsFoot(code:player.code,ridingVehicleID:player.ridingVehicleID) else{return nil}
        case (.ambient(let id),.ambient(let target,let skin)):
            guard target==id,ambientPedestrians.isBodyCurrent(id:id,skin:skin,generation:frame.incarnation) else{return nil}
            guard let actor=presentedAmbientPedestrians.first(where:{$0.id==target}),!actor.dead,
                  actor.skin==skin,actor.bodyGeneration==frame.incarnation,
                  pedModels[String(skin)]==frame.model else{return nil}
        default:return nil
        }
        return frame.spheres
    }
    /// Recheck mutable owner/seat eligibility at the emission. A completed
    /// pose is not permission to hit an actor that has since died, left or
    /// changed its model. This query never advances an animation clock.
    private func currentLocalShotOccupant(_ frame:LocalShotOccupantFrame)->Bool {
        guard skeletalActors[frame.model] === frame.actor,
              localShotOccupantIncarnation(frame.owner)==frame.incarnation else{return false}
        switch frame.owner {
        case .player(let id,let skin,let car,let seat,let driver):
            guard let player=presentedRemotePlayers.first(where:{$0.id==id}),player.life>0,
                  player.skin==skin,pedModels[String(skin)]==frame.model else{return false}
            if let state=remoteRiderPlayback[id]?.1.state,state == .out || state == .stood{return false}
            if driver {
                return Self.remoteAppearanceIsDriver(code:player.code,ridingVehicleID:player.ridingVehicleID) && player.vehicleID==car
            }
            return player.ridingVehicleID==car && player.ridingSeat==seat
        case .traffic(let id,let generation,let seat,let skin):
            if installedOffline {
                return seat == 0 && pedModels[String(skin)] == frame.model &&
                    presentedAmbientTraffic.contains { $0.identity.id == id && $0.generation == generation && $0.driverSkin == skin } &&
                    trafficOccupantSeats.contains { $0.id == id && $0.generation == generation && $0.index == 0 && $0.skin == skin && !$0.dead } &&
                    trafficRiderOwners[frame.hit.id]?.falling == false &&
                    !trafficRiderRetention.isThrown(id: id, generation: generation)
            }
            guard let current=ambientTraffic.traffic.actors[id],current.generation==generation,
                  current.flags&32==0,(0...2).contains(seat),current.deadSeats & UInt8(1<<seat)==0,
                  seat==0 || (current.crewCount.map({Int($0)>seat}) ?? true),
                  trafficOccupantSeats.contains(where:{$0.id==id && $0.generation==generation && $0.index==seat && $0.skin==skin && !$0.dead}),
                  let rider=trafficRiderOwners[frame.hit.id],!rider.falling,
                  !trafficRiderRetention.isThrown(id:id,generation:generation),pedModels[String(skin)]==frame.model else{return false}
            return true
        case let .offlineDriver(vehicle, skin):
            guard installedOffline, currentVehicleID != vehicle,
                  let driver = installedTrafficDrivers[vehicle], driver.skin == skin, !driver.dead,
                  driver.playback?.inside == true, driver.exitSide == nil else { return false }
            return pedModels[String(skin)] == frame.model
        }
    }
    private func recordLocalShotPlayerOwners() {
        var states:[String:NativeShotOwners.Player]=[:]
        for player in remotePlayers {
            states[player.id] = .init(code:player.code,vehicle:player.vehicleID,riding:player.ridingVehicleID,
                seat:player.ridingSeat,skin:player.skin,alive:player.life>0,vehicleAlive:player.vehicleHealth>0)
        }
        localShotPlayerOwners.receive(states)
    }
    private func recordLocalShotRegisteredOwners() {
        var states:[String:NativeShotOwners.Vehicle]=[:]
        for vehicle in remoteVehicles {
            states[vehicle.id] = .init(code:vehicle.code,driver:vehicle.driverID,traffic:vehicle.trafficSourceID,alive:vehicle.health>0)
        }
        localShotRegisteredOwners.receive(states)
    }
    private func localShotVehicleIncarnation(_ owner:LocalShotVehicleFrame.Owner)->UInt64? {
        switch owner {
        case .player(let id,_):return localShotPlayerOwners.generation(id)
        case .registered(let id,_):return localShotRegisteredOwners.generation(id)
        case .traffic(let id,let generation):
            let current = installedOffline
                ? presentedAmbientTraffic.contains { $0.identity.id == id && $0.generation == generation }
                : ambientTraffic.traffic.actors[id]?.generation == generation
            return current ? generation : nil
        }
    }
    private func localShotVehicleTarget(_ context: VehicleDrawContext)
        -> (owner: LocalShotVehicleFrame.Owner, key: String, target: NativeLocalShots.Target)? {
        switch context.source {
        case .remote(let player):
            guard player.vehicleHealth > 0 else { return nil }
            return (.player(player.id,player.code), player.vehicleID.map { "vehicle:\($0)" } ?? "player:\(player.id)",
                    .init(id: player.id, kind: 2))
        case .parked(let vehicle,_):
            return (.registered(vehicle.id,vehicle.code), "vehicle:\(vehicle.id)", .init(id: vehicle.id, kind: 3))
        case .traffic(let traffic):
            return (.traffic(traffic.identity.id,traffic.generation), "traffic:\(traffic.identity.id):\(traffic.generation)",
                    .init(id: "t\(traffic.identity.id)", kind: 3))
        case .own, .carriage: return nil
        }
    }
    private func localShotOccupantIncarnation(_ owner:LocalShotOccupantFrame.Owner)->UInt64? {
        switch owner {
        case .player(let id,_,_,_,_):return localShotPlayerOwners.generation(id)
        case .traffic(let id,let generation,_,_):return localShotVehicleIncarnation(.traffic(id, generation))
        case .offlineDriver(let id, _):return localShotRegisteredOwners.generation(id)
        }
    }
    /// Refresh the body from already admitted presentation/physical snapshots.
    /// Context and transform producers are read-only: do not sample/step a rig,
    /// interpolate traffic again or consume suspension/animation time here.
    private func currentLocalShotVehicleBody(_ frame:LocalShotVehicleFrame)->simd_double4x4? {
        let position:SIMD3<Float>,heading:Float,pitch:Float,context:VehicleDrawContext
        switch frame.owner {
        case .player(let id,let code):
            guard let player=presentedRemotePlayers.first(where:{$0.id==id && $0.code==code})else{return nil}
            position=player.position;heading=player.heading;pitch=player.pitch
            context=remoteVehicleDrawContext(name:frame.model,player:player)
        case .registered(let id,let code):
            guard let source=remoteVehicles.first(where:{$0.id==id && $0.code==code})else{return nil}
            let vehicle=predictedVehicle(source)
            position=vehicle.position;heading=vehicle.heading;pitch=vehicle.pitch
            context=parkedVehicleDrawContext(name:frame.model,vehicle:vehicle)
        case .traffic(let id,let generation):
            guard let traffic=presentedAmbientTraffic.first(where:{$0.identity.id==id && $0.generation==generation})else{return nil}
            position=SIMD3<Float>(traffic.body.position);heading=Float(traffic.body.heading);pitch=Float(traffic.body.pitch)
            context=ambientTrafficDrawContext(name:frame.model,frame:traffic)
        }
        let base=Self.translation(position)*Self.rotationZ(-heading)*Self.rotationX(pitch)
        // A registered physical snapshot already includes roll/model origin.
        let body=Self.vehicleDrawTransform(base,context:context)
        guard (0..<4).allSatisfy({column in (0..<4).allSatisfy{body[column][$0].isFinite}}),
              abs(simd_determinant(body))>0.000001 else{return nil}
        return Self.shotMatrix(body)
    }
    private func currentLocalShotVehicleFrames()->[LocalShotVehicleFrame] {
        guard localShotVehicleSource==fixedCJSourceIdentity()else{return []}
        return localShotVehicles.compactMap { frame in
            guard localShotVehicleIncarnation(frame.owner) == frame.incarnation else { return nil }
            switch frame.source {
            case .prepared(let rig):
                guard let mesh = frame.mesh, localShotMeshes[frame.model] === mesh, vehicleRigMeshes[frame.model] != nil,
                      vehicleRigs[frame.model].map({ ObjectIdentifier($0) }) == rig else { return nil }
            case .installed(let model, let identity):
                guard let car = installedSection?.roadCars[model], ObjectIdentifier(car) == identity else { return nil }
                if let mesh = frame.mesh, car.shotMesh !== mesh { return nil }
            }
            let current:Bool
            switch frame.owner {
            case .player(let id,let code):current=presentedRemotePlayers.contains {
                $0.id==id && $0.code==code && $0.vehicleHealth>0 &&
                Self.remoteAppearanceIsDriver(code:$0.code,ridingVehicleID:$0.ridingVehicleID) &&
                ($0.vehicleID.map{"vehicle:\($0)"} ?? "player:\($0.id)")==frame.key
            }
            case .registered(let id,let code):current=remoteVehicles.contains{$0.id==id && $0.code==code} && !presentedRemotePlayers.contains{$0.vehicleID==id}
            case .traffic(let id,_):current = !remoteVehicles.contains { $0.trafficSourceID == id }
            }
            guard current,let body=currentLocalShotVehicleBody(frame),
                  (0..<4).allSatisfy({column in (0..<4).allSatisfy{frame.body[column][$0].isFinite}}),
                  abs(simd_determinant(frame.body))>0.000001 else{return nil}
            var live=frame;live.body=body
            live.tyres=frame.nominalTyres.map{tyre in
                let point=body*SIMD4(tyre.center,1)
                return .init(index:tyre.index,center:SIMD3(point.x,point.y,point.z),radius:tyre.radius)
            }
            let bodyChange=body*frame.body.inverse
            live.occupants=frame.occupants.filter(currentLocalShotOccupant).map{occupant in
                // Only ordinary, live, nonthrown compact seats reach this
                // branch. Retained/fallen compact riders remain excluded by
                // currentLocalShotOccupant. Human controllers keep their last
                // completed manual/exit matrix, matching their separate phase.
                if case .player = occupant.owner { return occupant }
                let spheres=occupant.hit.spheres.map{sphere in
                    let point=bodyChange*SIMD4(sphere.center,1)
                    return NativeLocalShots.BodySphere(center:SIMD3(point.x,point.y,point.z),radius:sphere.radius,piece:sphere.piece,bone:sphere.bone)
                }
                return .init(owner:occupant.owner,model:occupant.model,actor:occupant.actor,incarnation:occupant.incarnation,
                    hit:.init(id:occupant.hit.id,spheres:spheres,offlineVehicle:occupant.hit.offlineVehicle))
            }
            return live
        }
    }
#if DEBUG
    /// One passive sample after a stance settles. This consumes the exact
    /// submitted palette/model matrix; it never samples or advances an actor.
    /// CPU mesh minimum and bone points are measurements, not contact fixes.
    private func recordOwnFootContact(model:String,actor:NativeSkeletalActor,pose:NativeSkeletalActor.Pose,
                                      transform:simd_float4x4,at now:Double) {
        guard now.isFinite,let state=character?.state,state.grounded,!driving,!swimming,
              climb==nil,!personalFlight.on,let frame=footAnimationFrame else{return}
        let key="\(ObjectIdentifier(actor)):\(model):\(localSkin):\(crouching):\(equippedWeapon)"
        guard let previous=footContactObservation,previous.key==key,now>=previous.at else {
            footContactObservation=(key,now,false);return
        }
        guard !previous.recorded,now-previous.at>=0.75 else{return}
        let points=actor.positions(pose:pose)
        var minimum:SIMD3<Float>?
        for point in points {
            let p=transform*SIMD4(point,1),world=SIMD3(p.x,p.y,p.z)
            guard world.x.isFinite,world.y.isFinite,world.z.isFinite else{return}
            if minimum==nil || world.z<minimum!.z {minimum=world}
        }
        guard let minimum else{return}
        func xyz(_ p:SIMD3<Float>)->[Double]{[Double(p.x),Double(p.y),Double(p.z)]}
        let bones=[0,1,41,42,43,44,51,52,53,54].compactMap{bone->[String:Any]? in
            guard let local=actor.transform(bone:bone,in:pose)else{return nil}
            let world=transform*local.columns.3
            var point:[String:Any] = ["bone":bone,"local":xyz(SIMD3(local.columns.3.x,local.columns.3.y,local.columns.3.z)),
                    "world":xyz(SIMD3(world.x,world.y,world.z))]
            if let height=collision?.ground(x:world.x,y:world.y,near:state.feet.z,maxDrop:3)?.height {point["staticGround"]=Double(height)}
            return point
        }
        let palette=pose.palette.withUnsafeBytes{Data($0)}
        var row:[String:Any]=["model":model,"skin":localSkin,"crouched":crouching,"weapon":equippedWeapon,
            "at":now,"feet":xyz(state.feet),"renderRoot":xyz(SIMD3(transform.columns.3.x,transform.columns.3.y,transform.columns.3.z)),"motorEasing":state.eased,"rising":state.rising,"propped":state.propped,
            "grounded":state.grounded,"meshVertices":points.count,"meshMinimum":xyz(minimum),"bones":bones,
            "actorSkeletonSHA256":actor.sourceSHA256,"stockCatalogueSHA256":legacyStockManifestSHA256 ?? "",
            "paletteSHA256":SHA256.hash(data:palette).map{String(format:"%02x",$0)}.joined(),
            "modelMatrix":(0..<4).flatMap{column in (0..<4).map{Double(transform[column][$0])}},
            "crouchShare":frame.crouchShare,"presentationAlpha":character?.presentationAlpha ?? 1,
            "figurePitch":frame.figurePitch,"figureRoll":frame.figureRoll,"legBend":[frame.legBend.x,frame.legBend.y],"blends":frame.blends.map{blend->[String:Any] in
                ["clip":blend.clip,"time":blend.time,"weight":blend.weight,"operation":String(describing:blend.operation),
                 "rooted":blend.rooted,"zeroSide":blend.zeroSide,"skipArms":blend.skipArms,"skipLegs":blend.skipLegs]},
            "scope":"CPU palette/model at successful draw submission; not GPU completion, mesh-sole contact or retail acceptance"]
        if let height=collision?.ground(x:state.feet.x,y:state.feet.y,near:state.feet.z,maxDrop:3)?.height {row["staticGroundAtFeet"]=Double(height)}
        if let height=collision?.ground(x:minimum.x,y:minimum.y,near:state.feet.z,maxDrop:3)?.height {row["staticGroundAtMeshMinimum"]=Double(height)}
        if let support=character?.supportFeet {row["dynamicSupportFeet"]=xyz(support)}
        guard let data=try? JSONSerialization.data(withJSONObject:row,options:[.sortedKeys]),
              let lines=try? NativeDiagnosticChunks.encode(data)else{return}
        footContactObservation=(key,previous.at,true)
        for line in lines {footContactLogger.info("FootContactRecord \(line,privacy:.public)")}
    }
#endif
    private func localVehicleShotHits(_ ray:NativeLocalShots.Ray,frames:[LocalShotVehicleFrame])->[NativeLocalShots.Hit] {
        frames.compactMap { frame in
            guard let mesh = frame.mesh else { return nil }
            let bounds=NativeLocalShots.bounds(ray:ray,body:frame.body,low:frame.low,high:frame.high)
            guard let hit=NativeLocalShots.vehicle(ray:ray,bounds:bounds,target:frame.target,occupants:frame.occupants.map(\.hit),hull:{
                mesh.hit(ray:ray,body:frame.body,matrices:frame.matrices,visible:frame.visible).map {
                    .init(distance:$0.distance,transparent:$0.transparent)
                }
            })else{return nil}
            guard hit.target.kind != 1 else{return hit}
            var tagged=hit.target
            tagged.wheel=NativeLocalShots.tyre(ray:ray,hullDistance:hit.distance,tyres:frame.tyres)
            if installedOffline {
                switch frame.owner {
                case .registered(let id, _): tagged.offlineVehicle = .parked(id: id, incarnation: frame.incarnation)
                case .traffic(let id, let generation): tagged.offlineVehicle = .traffic(id: id, generation: generation)
                case .player: break
                }
            }
            return .init(distance:hit.distance,target:tagged)
        }
    }
    var direction: Float { driving ? heading : actorHeading }
    var cameraDirection: Float { gameCameraFrame?.heading ?? heading }
    func gameplayRadarSpan(onFoot width: CGFloat) -> CGFloat {
        guard driving, !legacySpectating, isPassenger || !controllingRCVehicle else { return width }
        if vehicleKind == "plane", activeVehicleModel != "539" {
            return NativeRadarRange.planeWidth(onFoot: width, worldZ: vehicleWirePosition.z)
        }
        let speed: Float
        if isPassenger {
            speed = simd_length(passengerVelocity)
        } else if let ground = groundVehicle, ground.active {
            speed = ground.speedMagnitude
        } else {
            speed = fallbackRadarSpeed
        }
        return NativeRadarRange.vehicleWidth(onFoot: width, metresPerSecond: speed)
    }

    var radarDirection: Float {
        if let sample = legacyCameraSample, sample.active {
            let forward = sample.pose.target - sample.pose.eye
            if hypot(forward.x, forward.y) > 0.0001 { return atan2(forward.x, forward.y) }
        }
        return gameCameraFrame == nil ? heading : gameCamera.radarHeading
    }
    var hasNearbyFire: Bool {
        let now=ProcessInfo.processInfo.systemUptime
        return originalActorBurning || weaponEffects.fires.contains { simd_distance($0.position,camera)<40 } ||
            vehicleThermalHot.values.contains { now-$0.time<0.2 && simd_distance($0.position,SIMD3<Double>(camera))<40 }
    }
    private var originalActorBurning=false
    private(set) var originalCoughing=false
    var hasOriginalWorldFire:Bool {
        if weaponEffects.burning(atFeet:camera){return true}
        let now=ProcessInfo.processInfo.systemUptime
        return vehicleThermalHot.values.contains {
            NativeOriginalWorldEffects.vehicleFireTouches(atFeet:camera,point:$0.position,sampledAt:$0.time,now:now)
        }
    }
    var hasOriginalWorldGas:Bool{weaponEffects.gassed(atFeet:camera)}
    func setOriginalActorEffects(burning:Bool,coughing:Bool){
        originalActorBurning=burning
        let active=coughing && health>0 && !driving && !swimming && climb==nil
        guard originalCoughing != active else{return};originalCoughing=active
        prepareFootAnimation()
        if active{cancelWeaponInput();_=footAnimator?.act("ped/gas_cwr",loop:true)}else{footAnimator?.rest()}
    }
    func canParryOriginalHit(_ hit:NativeOriginalWorldVitals.Hit)->Bool{
        guard canNativeFootMeleeGuard,meleeGuardHeld,meleeBlockHeld,!weaponTriggerHeld,
              footAnimator?.firing != true,footAnimator?.busy != true,footAnimator?.stunned != true,
              footAnimator?.rolling != true,let point=hit.point else{return false}
        let target=SIMD3<Double>(SwiftRapierWorld.gtaToRapier(camera)),source=SIMD3(point.x,point.z,-point.y)
        return NativeFootLocomotion.supportKnockSide(velocity:target-source,heading:Double(actorHeading))==0
    }
    func observeNetworkVehicleCondition(id:String,health:Float?,appearance:String?) {
        guard driving, currentVehicleID == id else { return }
        if let appearance, NativeVehicleDamage.decode(appearance) != nil {
            activeVehicleDamage = appearance
            groundVehicle?.damageController?.state.observeAppearance(appearance)
        }
        if let health, health.isFinite {
            vehicleHealth = Int(min(1000,max(0,health)))
            groundVehicle?.damageController?.state.observeHealth(Double(health))
        }
    }

    @discardableResult func repairOriginalVehicle()->Bool{
        guard driving,let damage=groundVehicle?.damageController else{return false}
        damage.state.fix();vehicleHealth=1000;activeVehicleDamage=damage.state.text();return true
    }
    @discardableResult func flipOriginalVehicle()->Bool{
        guard driving,let ground=groundVehicle,ground.active,ground.damageController?.state.wrecked != true,
              let collider=ground.chassisColliders.first,let body=ground.world.colliderInfo(collider)?.body,
              let state=ground.world.bodyState(body)else{return false}
        let forward=state.rotation.act(SIMD3<Float>(0,0,-1))
        let facing=hypot(forward.x,forward.z)>0.1 ? atan2(forward.x,-forward.z):heading
        let transform=NativeGroundVehicle.transform(position:SIMD3<Double>(state.position),rotation:simd_quatd(vector:SIMD4<Double>(state.rotation.vector)),origin:Double(activeModelOrigin))
        camera=SIMD3(transform.columns.3.x,transform.columns.3.y,transform.columns.3.z+1)
        ground.teleport(modelPosition:camera,heading:facing);heading=facing;actorHeading=facing
        vehiclePitch=0;vehicleFallbackRoll=0;drivingSpeed=0;verticalSpeed=0;gameCamera.beginVehicle();return true
    }
    func liftOriginalPlayer(_ amount:Double){
        guard amount.isFinite,amount>0,health>0 else{return}
        if driving{
            guard let ground=groundVehicle,ground.active,let collider=ground.chassisColliders.first,
                  let body=ground.world.colliderInfo(collider)?.body,let state=ground.world.bodyState(body)else{return}
            let position=state.position+SIMD3(0,Float(min(100,amount)),0),q=state.rotation
            let transform=NativeGroundVehicle.transform(position:SIMD3<Double>(position),rotation:simd_quatd(vector:SIMD4<Double>(q.vector)),origin:Double(activeModelOrigin))
            camera=SIMD3(transform.columns.3.x,transform.columns.3.y,transform.columns.3.z)
            ground.teleport(modelPosition:camera,heading:heading,bodyPose:.init(position:SIMD3<Double>(position),rotation:simd_quatd(vector:SIMD4<Double>(q.vector))))
            drivingSpeed=0;verticalSpeed=0
        }else{teleport(x:camera.x,y:camera.y,z:camera.z+Float(min(100,amount)),direction:actorHeading)}
    }
    func leaveVehicleForOriginalTeleport(){if driving{discardOwnedVehicle()}}
    /// Authoritative placement revokes ownership without a parked exit or offset.
    func revokeVehicleForServerPlacement(){discardOwnedVehicle()}
    private var groundAudioContact:(material:Int,surface:Int)? {
        if let hit=groundVehicle?.world.raycast(origin:SwiftRapierWorld.gtaToRapier(camera+SIMD3(0,0,0.5)),direction:SIMD3(0,-1,0),distance:1.5,
            excludingColliders:driving ? groundVehicle?.chassisColliders ?? []:[],groups:0xffff0081) {
            return (hit.coarseMaterial,hit.coarseSurface)
        }
        return collision?.ground(x:camera.x,y:camera.y,near:camera.z,maxDrop:1.5).map {($0.material,$0.surface)}
    }
    var groundMaterial: Int? {groundAudioContact?.material}
    var groundSurface: Int? {groundAudioContact?.surface}
    var isWading: Bool {worldWater?.height(x:camera.x,y:camera.y,z:camera.z).map {$0>camera.z} ?? false}
    var hasOriginalFootAnimation: Bool {footAnimator != nil && footAnimationFrame != nil && !driving}
    var footWireMovementRatio:Double {
        guard health>0,!personalFlight.on,climb==nil else{return 0}
        let ratio=footSprintPace>=1 && footLocomotion.requestedMovementRatio>0.5 ? 3:footLocomotion.reportedRatio
        return floor(ratio*100+0.5)/100
    }
    var footWireAction:Int {(health>0 ? originalCoughing ? 31:climb?.part.rawValue ?? (personalFlight.state>0 ? 50+personalFlight.state-1:footAnimator?.reportedAction ?? 0):0) | (originalActorBurning ? 64:0)}
    var footWireAnimation:String? {
        guard health>0,!swimController.on,footWireAction == 0,footAnimator?.floored != true else{return nil}
        if let tagged=footAnimator?.tagged{return tagged}
        guard footWireAirborne else{return nil}
        if footJumped && footAnimator?.climbJumpActive == true{return NativeFootAnimation.obstacleJumpWireAnimation}
        return footAirFell ? NativeFootAnimation.fallingWireAnimation:nil
    }
    var legacyFootWireAnimation: String? {
        if health > 0, (60...62).contains(footWireAction & 63) {
            return nativeFootPoseClip
        }
        if let clip = footWireAnimation { return clip }
        if health > 0, !swimming, footWireAction == 0, let recovery = footAnimator?.legacyRecoveryAssociation { return recovery }
        guard health > 0, !swimming, footWireAction == 0, footAnimator?.floored != true else { return nil }
        // Takeoff is already committed by the fixed motor. Do not send a
        // ground gait during the browser field's first50ms air debounce.
        if footWireAirborne || (footJumped && footAirTime > 0) {
            return footJumped ? NativeSAMPProtocol.AirAnimation.jump.clip : NativeSAMPProtocol.AirAnimation.glide.clip
        }
        if let clip = footAnimator?.jumpTransitionClip { return clip + "/h/0" }
        // A real ground association retires the peer's preceding air pose.
        // Use the rendered canonical gait; unsupported styles keep their
        // existing path rather than inventing another model's animation.
        return footAnimationFrame?.blends.filter {
            $0.weight > 0 && NativeSAMPProtocol.GroundAnimation(clip: $0.clip + "/l/1") != nil
        }.max(by: { $0.weight < $1.weight }).map { $0.clip + "/l/1" }
    }
    var footWireAirborne:Bool {climb==nil && !personalFlight.on && footAirTime>0.05}
    var footWireDown:Int {driving ? 0:footAnimator?.reportedDown ?? 0}
    var footWireAim:Double? {
        guard health>0,climb==nil,!personalFlight.chuting,footWeaponDefinitions[equippedWeapon]?.aims == true,
              aiming || weaponTriggerHeld || footAnimator?.gunUp == true else{return nil}
        return aiming ? Double(cameraPitch):0
    }
    private var currentFootVelocity:SIMD3<Double> {character?.currentVelocity ?? lastFootVelocity}
    func legacyAimSample(clip: Int, reloading: Bool) -> NativeSAMPCombatSync.Aim? {
        guard !legacySpectating, let camera = legacyNetworkCamera else { return nil }
        return NativeSAMPCombatSync.captureAim(mode: camera.mode, eye: camera.pose.eye, target: camera.pose.target,
            lookPitch: camera.pitch, verticalFOV: camera.fov, aspect: camera.aspect, clip: clip, reloading: reloading)
    }

    private func legacyNetworkCameraMode() -> UInt8 {
        if legacyCameraSample?.active == true { return 15 }
        if driving {
            switch gameCamera.vehicleViewName {
            case "eye", "bumper": return 16
            case "cinematic": return 15
            default: return vehicleKind == "boat" ? 22 : vehicleKind == "train" ? 3 : 18
            }
        }
        if aiming && canMaintainFootAim {
            if gameCameraFrame?.hidesPlayer == true {
                switch equippedWeapon {
                case 34: return 7
                case 35: return 8
                case 36: return 51
                case 43: return 46
                default: break
                }
            }
            return 53
        }
        return 4
    }

    var currentWireVelocity:SIMD3<Float> {
        driving ? groundVehicle?.nativeLinearVelocity ?? .zero:SwiftRapierWorld.rapierToGTA(SIMD3<Float>(currentFootVelocity))
    }
    var currentWireAngularVelocity:SIMD3<Float> {driving ? groundVehicle?.nativeAngularVelocity ?? .zero:.zero}
    var footWireSupport:(id:String,offset:SIMD3<Float>)? {
        guard !driving,health>0,!swimController.on,!personalFlight.on,climb==nil,
              let attachment=movingSupport?.attachment,let id=attachment.id else{return nil}
        return (id,SIMD3<Float>(attachment.at))
    }
    func vehicleWireKit(tuck: Double, preciseAircraftNozzle: Bool = false) -> [Double]? {
        guard driving else { return nil }
        if let entryFlightKit { return entryFlightKit.map(Double.init) }
        return groundVehicle?.wireKit(tuck: tuck, preciseAircraftNozzle: preciseAircraftNozzle)
    }
    var isAirborne: Bool { verticalSpeed != 0 }
    var animationName: String { ownClip }
    var swimmingState: Int { swimController.on ? swimController.state.rawValue : 0 }
    var swimmingPitch: Float { Float(swimController.pitch) }
    var swimmingRatio: Float { Float(swimController.ratio) }
    var swimmingBreath: Int? { swimController.displayBreath }
    /// A fresh independent-server Peer starts a fresh oxygen pool. Keep that
    /// lifecycle separate from health, locomotion and external server profiles.
    func setSelfhostBreathConnection(_ nonce: String?) {
        guard let nonce else { selfhostBreathConnection = nil; return }
        guard selfhostBreathConnection != nonce else { return }
        selfhostBreathConnection = nonce
        swimController.revive()
    }
    var aimDirection: SIMD3<Float> {
        if driving,let frame = gameCameraFrame { return simd_normalize(frame.target-frame.source) }
        return SIMD3(sin(heading)*cos(cameraPitch),cos(heading)*cos(cameraPitch),sin(cameraPitch))
    }
    var cameraLookDirection: String?
    func cancelCameraInput() { gameCamera.cancelLookInput();cameraLookDirection=nil }
    func cancelWeaponInput() {
        weaponTriggerHeld=false;acceptedStreamRay=nil;footAnimator?.cancelInput()
        meleeGuardHeld=false;meleeBlockHeld=false;meleeInput.cancel();footAnimator?.cancelMeleeInput();footLocomotion.cancelFightingMovement()
    }
    func cancelReloadAnimation() {footAnimator?.cancelReload();footReloadRequested=false;footReloadWasActive=false}
    func receiveHit(_ hit:NativeIncomingHit) {
        guard hit.wasAlive,health>0 || hit.authoritativeHealth==0 else{return}
        prepareFootAnimation()
        if hit.parried {
            if !driving,health>0 {footAnimator?.parry()}
            return
        }
        let target=SIMD3<Double>(SwiftRapierWorld.gtaToRapier(camera))
        let source=hit.source.map{SIMD3<Double>(SwiftRapierWorld.gtaToRapier($0))}
        let actor=footAnimator != nil
        let side=actor ? source.map{NativeFootLocomotion.supportKnockSide(velocity:target-$0,heading:Double(actorHeading))} ?? 0:0
        var input=NativeLocalHitReaction.Input(weapon:hit.weapon,damage:hit.damage,healthAfter:hit.authoritativeHealth ?? health,
            now:ProcessInfo.processInfo.systemUptime*1000)
        input.side=side;input.piece=hit.piece;input.quiet=hit.quiet;input.wasAlive=hit.wasAlive
        input.still=footLocomotion.requestedMovementRatio==0 && footAirTime==0;input.crouched=crouching
        input.swimming=swimController.on;input.climbing=climb != nil
        input.source=source;input.target=target;input.hasActor=actor
        let response=localHitReaction.receive(input)
        if let kind=response.death {
            let correction=footDeathKind==nil && hit.authoritativeHealth==0
            footDeathKind=kind;pendingFootHit=response.impulse
            crouching=false;personalFlight.stop();cancelWeaponInput()
            footAnimator?.die(kind,correctExisting:correction)
            if response.loseHead {footAnimator?.loseHead()}
        } else if !driving,let kind=response.flinch {
            footAnimator?.flinch(kind,stun:response.stun)
            if response.stun,footAnimator?.stunned==true {cancelWeaponInput()}
        }
    }
    func cancelGameplayInput() {
        cancelWeaponInput();cancelCameraInput()
        acceptedStreamShot=false
        pendingNativeJump=0;pendingSwimJump=false;pendingDive=false;pendingSprintTap=false
        character?.cancelPendingInput()
        if footLaunchRemaining != nil {
            footAnimator?.cancelQueuedLaunch()
            footLaunchRemaining = nil
        }
        pendingClimbPull=false;pendingClimbDrop=false;jumpHeld=false;walkHeld=false
        pendingParachuteOpen=false;sprintWasHeld=false
        vehicleHop=false;groundVehicle?.cancelPendingInput()
        vehicleWorkingControl=0
        personalFlightDown=false;personalFlightBrake=false;personalFlight.cancelInput()
    }
    func recordWeaponShot(weapon:Int,origin:SIMD3<Float>,direction:SIMD3<Float>) {
        guard [37,41,42].contains(weapon),origin.x.isFinite,origin.y.isFinite,origin.z.isFinite,
              direction.x.isFinite,direction.y.isFinite,direction.z.isFinite else{return}
        acceptedStreamRay=(weapon,origin,direction)
    }
    func beginGameplayFrame() {
        acceptedStreamShot=false
        if health<=0 || driving || swimming || climb != nil || personalFlight.on {
            meleeInput.cancel();footAnimator?.cancelMeleeInput();footLocomotion.cancelFightingMovement()
        }
        if acceptedStreamRay?.weapon != equippedWeapon || !weaponTriggerHeld || !weaponReady || weaponReloading ||
            health<=0 || driving || swimming || climb != nil {acceptedStreamRay=nil}
    }
    func resetDisplayClock() {
        legacyNetworkCamera = nil
        for event in remoteGunAudio.clear(){onRemoteGunAudio?(event)}
        weaponFlashes.clear()
        localShotVehicles.removeAll();localShotPeople.removeAll();localShotVehicleSource=nil
        renderClock.reset();riderPoseClock.reset(at:riderMonotonicNow())
        remoteRiderFootHandoff.reset()
        for (_,cached) in remoteFootAnimations { cached.1.resetDisplayClock() }
        resetRemoteFootPresentation()
    }
    var hasNativeFootWeaponTiming:Bool {
        guard footAnimator != nil,let definition=footWeaponDefinitions[equippedWeapon],
              ["gun","stream","launch","throw"].contains(definition.use ?? ""),climb==nil,!driving,!swimming,!personalFlight.chuting else{return false}
        return !personalFlight.flying || definition.arm
    }
    private func combatEligibility(grounded:Bool?=nil)->NativeCombatEligibility.Context {
        let definition=footWeaponDefinitions[equippedWeapon]
        var context=NativeCombatEligibility.Context()
        context.alive=health>0
        context.blocked=driving || swimming || climb != nil || personalFlight.chuting || originalCoughing
        context.airborne = !(grounded ?? character?.state.grounded ?? (verticalSpeed==0))
        context.busy=footAnimator?.busy ?? false;context.stunned=footAnimator?.stunned ?? false
        context.rolling=footAnimator?.rolling ?? false;context.flying=personalFlight.flying
        context.arm=definition?.arm ?? false;context.requiresAim=definition?.requiresAim ?? false
        context.aimHeld=aiming;context.ready=weaponReady;context.reloading=weaponReloading
        return context
    }
    var canRequestFootWeaponFire:Bool {combatEligibility().canRequestFire}
    var supportsFootWeaponAim:Bool {footWeaponDefinitions[equippedWeapon]?.aims == true}
    func hasInstalledFirearmAnimation(_ id: Int) -> Bool {
        guard usesInstalledGameplay, let use = footWeaponDefinitions[id]?.use else { return false }
        if use == "gun" || use == "stream" { return true }
        guard installedOffline, use == "launch" || use == "throw" else { return false }
        return use != "launch" || installedSection?.heldWeapons[19] != nil
    }

    private func advanceMinigunBarrel(delta: Double) {
        minigunBarrel.step(delta: delta, equipped: equippedWeapon == 38,
            associationTime: footAnimator?.gunAssociationTime, loopEnd: footAnimator?.gunLoop?.end)
    }

    private func installOriginalFirearmAnimations(_ firearms: [Int: [NativeISOWeaponModels.Firearm]]) {
        guard let library = skeletalLibrary else { return }
        func loop(_ frames: SIMD3<Int32>) -> NativeFootWeaponAnimation.Loop {
            .init(start: Double(frames.x) / 30, end: Double(frames.y) / 30, fire: Double(frames.z) / 30)
        }
        installedWeaponAnimations.removeAll()
        for (id, variants) in firearms {
            for row in variants where row.skill < 3 {
                guard var clips = row.animationClips(duration: library.duration(of:)) else { continue }
                if !installedOffline { clips.removeValue(forKey: "throwStart") }
                var standing = loop(row.loopFrames)
                if row.use == "throw", let clip = clips["fire"], let duration = library.duration(of: clip) {
                    if clips["throwStart"] != nil {
                        standing = .init(start: 0, end: duration, fire: Double(row.crouchFrames.z) / 30)
                    } else { standing.end = min(standing.end, duration) }
                }
                installedWeaponAnimations[id, default: [:]][row.skill] = .init(
                    id: id, skill: row.skill, loop: standing, crouched: row.fireKind == "PROJECTILE" ? nil : loop(row.crouchFrames),
                    twin: row.twin, arm: row.flags & 2 != 0, reloads: row.flags & 0x1000 != 0, through: false,
                    moveSpeed: row.moveSpeed, breakout: Double(row.breakoutFrame) / 30, continuous: row.continuous,
                    clips: clips.mapValues(Optional.some), flags: ["firstPerson": row.firstPerson,
                        "arm": row.flags & 0x0002 != 0, "heavy": row.flags & 0x0200 != 0,
                        "crouchFire": row.flags & 0x2000 != 0,
                        "moveAim": row.flags & 0x0010 != 0, "moveFire": row.flags & 0x0020 != 0],
                    use: row.use, aims: row.supportsAim)
            }
            footWeaponDefinitions[id] = installedWeaponAnimations[id]?[1]
        }
    }

    private func installedPlayerFirearm(_ id: Int, levels: [UInt16]) -> NativeISOWeaponModels.Firearm? {
        guard let rows = installedSection?.installedFirearms[id],
              let profile = NativeISOWeaponModels.Firearm.playerProfile(in: rows, levels: levels),
              let animations = installedWeaponAnimations[id] else { return nil }
        return animations[profile.skill] != nil ? profile : rows.first { $0.skill == 1 && animations[1] != nil }
    }

    func applyInstalledWeaponSkills(_ levels: [UInt16]) -> [NativeISOWeaponModels.Firearm] {
        var changes: [NativeISOWeaponModels.Firearm] = []
        for id in installedWeaponAnimations.keys {
            guard let row = installedPlayerFirearm(id, levels: levels),
                  row.skill != footWeaponDefinitions[id]?.skill,
                  let animation = installedWeaponAnimations[id]?[row.skill] else { continue }
            footWeaponDefinitions[id] = animation
            changes.append(row)
        }
        return changes
    }

    func playInstalledReload() -> Bool {
        guard hasInstalledFirearmAnimation(equippedWeapon),
              let clip = footWeaponDefinitions[equippedWeapon]?.clip(crouching ? "crouchReload" : "reload"),
              let length = skeletalLibrary?.duration(of: clip), length > 0 else { return false }
        fireWeapon(clip: clip, duration: Float(length))
        return true
    }
    func installedReloadDuration(_ id: Int) -> Double? {
        footWeaponDefinitions[id]?.clip("reload").flatMap { skeletalLibrary?.duration(of: $0) }
    }
    var canMaintainFootAim:Bool {
        health>0 && supportsFootWeaponAim && !driving && !swimming && climb==nil && !personalFlight.chuting &&
            (!personalFlight.flying || footWeaponDefinitions[equippedWeapon]?.arm == true)
    }
    private func cancelFootAimForTask() {
        let wasAiming=aiming
        aiming=false
        if wasAiming {onFootAimCancelled?()}
    }
    var canUseFootUtility:Bool {
        // The detonator's source action is an eligibility/stun check, not an
        // ammunition event. Inventory synchronization belongs to the caller.
        let context=combatEligibility()
        return context.canAim && !context.stunned
    }
    var canEmitFootCombatMarker:Bool {combatEligibility().canEmitShot}
    var canEmitFootWeaponShot:Bool {hasNativeFootWeaponTiming && canEmitFootCombatMarker}
    private var activeFootWeaponProfile:NativeFootWeaponAnimation? {
        meleeStyles.profile(footWeaponDefinitions[equippedWeapon])
    }
    private var activeMeleeDefinition:NativeMeleeDefinitions.Definition? {
        guard let value=meleeStyles.definition(meleeDefinitions?[equippedWeapon]),let profile=activeFootWeaponProfile,let library=skeletalLibrary,
              value.compatible(profile,duration:{library.duration(of:$0)}) else{return nil}
        return value
    }
    func setNativeFightingStyle(_ style:UInt8) {meleeStyles.setStyle(style)}
    var nativeMeleeVariant:Int? {activeFootWeaponProfile?.meleeStyle}
    var nativeFootPoseClip:String? {
        guard let sample=footAnimationFrame?.blends.last(where:{$0.weight>0.5 && !$0.clip.isEmpty}) else{return nil}
        return sample.clip+"/l/1"
    }
    var hasNativeFootMeleeTiming:Bool {
        footAnimator != nil && activeMeleeDefinition != nil && health>0 && !driving && !swimming && climb==nil && !personalFlight.on
    }
    var canNativeFootMeleeTarget:Bool {hasNativeFootMeleeTiming}
    var canNativeFootMeleeGuard:Bool {
        guard hasNativeFootMeleeTiming,activeMeleeDefinition?.blocks==true,
              let clip=activeFootWeaponProfile?.clip("guardIdle") else{return false}
        return skeletalLibrary?.contains(clip)==true
    }
    var canNativeFootMeleeAlternate:Bool {
        guard hasNativeFootMeleeTiming,let definition=meleeDefinitions?[equippedWeapon],let profile=footWeaponDefinitions[equippedWeapon]else{return false}
        return meleeStyles.candidate(definition:definition,profile:profile,alternate:true) != nil
    }
    @discardableResult func requestFootMeleeAttack(alternate:Bool=false)->Bool {
        prepareFootAnimation()
        guard hasNativeFootMeleeTiming,weaponReady,!weaponReloading,(!alternate || canNativeFootMeleeAlternate) else{return false}
        meleeInput.press(weapon:equippedWeapon,alternate:alternate);return true
    }
    private func meleeControls(delta:Double,grounded:Bool)->NativeMeleeInput.Frame {
        guard activeMeleeDefinition != nil,let animator=footAnimator else{meleeInput.cancel();return .init()}
        return meleeInput.update(delta:delta,weapon:equippedWeapon,held:weaponTriggerHeld,
            ready:weaponReady && !weaponReloading,canAct:grounded && health>0 && !animator.busy && !animator.stunned && !animator.rolling,
            guardHeld:meleeGuardHeld,blockHeld:meleeBlockHeld,canGuard:canNativeFootMeleeGuard,firing:animator.firing)
    }
    private func advanceMelee(_ frame:NativeMeleeInput.Frame,feet:SIMD3<Float>,ratio:Double,delta:Double) {
        meleeClock += delta
        guard frame.attack,let animator=footAnimator,!animator.firing,
              let ordinary=meleeDefinitions?[equippedWeapon],let profile=footWeaponDefinitions[equippedWeapon],
              let choice=meleeStyles.candidate(definition:ordinary,profile:profile,alternate:frame.alternate) else{return}
        let melee=choice.definition
        var aside:String?
        if footLocomotion.requestedMovementRatio>1 && ratio>1 {aside="run"}
        else if let ground=melee.ground,footLocomotion.requestedMovementRatio<=1 {
            let probe=NativeMeleeProbe(weapon:equippedWeapon,feet:feet,heading:actorHeading,range:melee.range,radius:ground.radius)
            if onMeleeGroundTarget?(probe)==true {aside="ground"}
        }
        animator.arm(choice.animation)
        if animator.fire(held:true,aside:aside) {
            meleeStyles.accept(choice)
            meleeInput.accepted();manualAnimation=false;onMeleeSwing?(equippedWeapon)
            if footLaunchRemaining != nil {animator.cancelQueuedLaunch();footLaunchRemaining=nil}
        }
    }
    var nativeMinigunAudioMode: NativeMinigunAudioTask.Mode {
        guard equippedWeapon == 38 else { return .inactive }
        let firing = nativeWeaponStreamActive
        guard combatEligibility().canAim || firing,
              let animator = footAnimator, let time = animator.gunAssociationTime,
              let loop = animator.gunLoop, time - 0.02 < loop.end else { return .inactive }
        return firing ? .firing : .spinning
    }
    var nativeWeaponStreamActive:Bool {
        // An accepted last round still owns this frame's presentation after
        // atomic inventory delivery makes the next round unavailable.
        var context=combatEligibility();context.ready=weaponReady || acceptedStreamShot
        return hasNativeFootWeaponTiming && [37,38,41,42].contains(equippedWeapon) &&
            context.canEmitShot && (acceptedStreamShot ||
                (weaponReady && weaponTriggerHeld && footAnimator?.gunShooting == true && footAnimator?.fired == true))
    }
    @discardableResult func requestFootWeaponFire()->Bool {
        prepareFootAnimation()
        guard hasNativeFootWeaponTiming,canRequestFootWeaponFire,
              let animator=footAnimator else{return false}
        animator.arm(activeFootWeaponProfile)
        return animator.fire(held:true)
    }
    var canZoomCameraSight:Bool {
        aiming && supportsCameraSightZoom && gameCamera.canZoomSight(weapon:equippedWeapon)
    }
    var supportsCameraSightZoom:Bool {acceptsFootMouseLook && canMaintainFootAim && gameCamera.supportsSightZoom(weapon:equippedWeapon)}
    func zoomCameraSight(_ delta: Float) {
        guard canZoomCameraSight else{return};gameCamera.zoomSight(delta)
    }
    func advanceCameraSightZoom(direction:Float,delta:Float) {
        guard canZoomCameraSight else{return};gameCamera.advanceSightZoom(direction:direction,delta:delta)
    }
    var scopedCameraHidesPlayer: Bool { gameCameraFrame?.hidesPlayer ?? false }
    var cameraViewName: String { driving ? gameCamera.vehicleViewName : ["near","middle","far"][gameCamera.footZoom-1] }
    var footCameraView: Int { gameCamera.footZoom }
    var vehicleCameraView: Int { gameCamera.vehicleView }
    func cycleCameraView() { if driving { gameCamera.cycleVehicleView() } else { gameCamera.cycleFootZoom() } }
    /// Presentation preferences only. Physics cell coverage, movement input,
    /// world time and server authority are deliberately outside this boundary.
    func applySettings(_ snapshot: NativeAppSettings.Snapshot, maximumFPS: Int) {
        appPreferences = snapshot.validated()
        gameCamera.setFootZoom(appPreferences.footView)
        gameCamera.setVehicleView(appPreferences.vehicleView)
        gameCamera.setLookSensitivity(aim: Float(appPreferences.aimSensitivity), scoped: Float(appPreferences.scopedSensitivity))
        if weatherAuto != appPreferences.regionalWeather { weatherAuto = appPreferences.regionalWeather }
        view.preferredFramesPerSecond = appPreferences.effectiveFrameRate(maximum: maximumFPS)
        updateSettingsViewport()
    }
    func updateSettingsViewport() {
        // Always start at the unscaled point bounds. autoResizeDrawable would
        // otherwise overwrite a manually selected resolution on the next layout.
        view.autoResizeDrawable = false
        let scale = view.window?.screen.scale ?? view.contentScaleFactor
        if let size = appPreferences.drawableSize(bounds: view.bounds.size, displayScale: scale),
           view.drawableSize != size { view.drawableSize = size }
    }
    var acceptsMouseLook: Bool {
        !legacySpectating && legacyCameraSample?.active != true && gameCamera.hasFootProfile && (driving || !isPassenger)
    }
    var acceptsFootMouseLook: Bool { !driving && !isPassenger && acceptsMouseLook }

    func lookMouse(deltaX: Float, deltaY: Float) {
        guard acceptsMouseLook, deltaX.isFinite, deltaY.isFinite else { return }
        let gain = Float(appPreferences.cameraSensitivity) * (vehicleFollowCameraActive ? 1 : gameCamera.footTurning * gameCamera.footLookSensitivity)
        // GCMouse is +Y up. The camera's relative pixel owner is +Y down.
        gameCamera.lookPixels(x: deltaX * gain, y: deltaY * gain * (appPreferences.invertY ? 1 : -1), driving: vehicleFollowCameraActive)
        if !driving { heading = gameCamera.heading;cameraPitch = gameCamera.pitch }
    }

    func dragFootLook(_ travel: CGPoint, viewportHeight: CGFloat) {
        guard acceptsFootMouseLook, viewportHeight.isFinite, viewportHeight > 0 else { return }
        let delta = SIMD2(Float(travel.x / viewportHeight), Float(travel.y / viewportHeight))
        gameCamera.dragFootLook(viewportHeights: delta, sensitivity: Float(appPreferences.cameraSensitivity),
                                inverted: appPreferences.invertY)
        heading = gameCamera.heading
        cameraPitch = gameCamera.pitch
    }

    func lookCamera(x: Float,y: Float,delta: Float) {
        gameCamera.lookAnalog(x: x,y: -y,delta: delta,driving: vehicleFollowCameraActive,
                              sensitivity: Float(appPreferences.cameraSensitivity), inverted: appPreferences.invertY)
        if !driving { heading = gameCamera.heading;cameraPitch = gameCamera.pitch }
    }
    var vehicleNose: Float { driving ? vehiclePitch : 0 }
    func vehicleName(model: String) -> String? {
        if let local = installedSection?.roadCars[model] {
            return local.source.displayName ?? NativeISOVehicleInstallation.Vehicle(rawValue: local.source.modelID)?.displayName ?? local.source.modelName.capitalized
        }
        return vehicleInfo[model]?["name"]
    }
    func vehicleType(model: String) -> String? {
        if let vehicle = installedSection?.roadCars[model]?.physics {
            if let bike = vehicle.bikeConfiguration { return bike.pedalled ? "bicycle" : "bike" }
            if vehicle.configuration.kind == "heli" { return "helicopter" }
            return vehicle.configuration.kind
        }
        return vehicleInfo[model]?["type"]
    }
    var isFiring: Bool { actionTimeRemaining > 0 && actionClip == "colt45_fire" }

    func move(forward: Float, sideways: Float, turn: Float, delta: Float,
              running: Bool = false, lookVertical: Float = 0, lift: Float = 0, roadPedals: SIMD2<UInt8>? = nil,
              surfaceSwimStick: Bool = false) {
        groundVehicle?.flightEnvironment = .originalGTA(weatherParticles.originalWindDirection,missionVehicle:!installedOffline)
        swimController.usesSurfaceStickRelease = usesClassicPlayerMovement && surfaceSwimStick
        if usesInstalledGameplay, let collision = installedSectionCollision {
            let focus = driving ? vehicleWirePosition : camera
            if let scenery = installedSceneryFocus { installedSection?.stream(near: scenery) }
            if installedSection?.streamIssue != lastInstalledStreamIssue {
                lastInstalledStreamIssue = installedSection?.streamIssue
                if let issue = lastInstalledStreamIssue { onStatus?("Could not load nearby original scenery. " + issue) }
            }
            do { try collision.stream(near: focus) }
            catch { onStatus?(String(describing: error)); return }
        }
        defer { if installedWalkSafeFeet != nil { updateInstalledFootSupport() } }
        let gun=footWeaponDefinitions[equippedWeapon],shotContext=combatEligibility()
        let gunAim=health>0 && !driving && !swimming && climb==nil && !personalFlight.chuting && !legacySpectating &&
            (!personalFlight.flying || gun?.arm==true) && gun?.use=="gun" && gun?.aims==true &&
            (footAnimator?.gunUp==true || (aiming && shotContext.canAim) || (weaponTriggerHeld && shotContext.canRequestFire))
        localShots.advance(seconds:Double(delta),aimState:gunAim)
        vehicleLeanInput = driving ? lookVertical : 0
        synchronizeOtherVehiclePhysics(delta:Double(delta))
        if legacySpectating {
            // The server owns the observer's camera. Do not keep falling,
            // drowning or advancing a hidden local pedestrian in this mode.
            legacySpectatorAccumulator += Double(delta)
            while legacySpectatorAccumulator+1e-10>=1.0/60 {
                groundVehicle?.world.step();legacySpectatorAccumulator=max(0,legacySpectatorAccumulator-1.0/60)
            }
            return
        }
        if isPassenger {
            passengerAccumulator+=min(0.25,max(0,Double(delta)))
            while passengerAccumulator+1e-10>=1.0/60{groundVehicle?.world.step();passengerAccumulator=max(0,passengerAccumulator-1.0/60)}
            if let id=currentVehicleID,let frame=sharedVehicleFrame(id:id){
                passengerFrame=frame;camera=SIMD3(frame.transform.columns.3.x,frame.transform.columns.3.y,frame.transform.columns.3.z)
                heading=frame.vehicle.heading;actorHeading=heading;vehiclePitch=frame.vehicle.pitch;vehicleFallbackRoll=frame.vehicle.roll
                drivingSpeed=frame.speed;vehicleHealth=frame.vehicle.health;activeVehicleDamage=frame.vehicle.damage
            }
            advancePassengerBoarding(delta: Double(delta))
            dispatchOwnedVehicleExit();loadNearby();return
        }
        if !driving && gameCamera.hasFootProfile {
            gameCamera.lookAnalog(x: turn,y: -lookVertical,delta: delta,
                                  sensitivity: Float(appPreferences.cameraSensitivity), inverted: appPreferences.invertY)
            heading = gameCamera.heading;cameraPitch = gameCamera.pitch
        } else if !driving || (vehicleKind != "plane" && vehicleKind != "helicopter") {
            cameraPitch = max(-0.4, min(0.5, cameraPitch + lookVertical * delta * 0.45))
        }
        actionTimeRemaining = max(0, actionTimeRemaining - delta)
        let inputLength = min(1, hypot(forward, sideways))
        // Surface swimming uses the same camera-relative movement intent as
        // walking even when the original skeletal animator is loaded.
        if inputLength>=0.05 {
            swimHeadingTarget=Float(NativeHeadingContinuity.inputFacing(camera:Double(heading),sideways:Double(sideways),forward:Double(forward)))
        }
        if running && !sprintWasHeld { pendingSprintTap = true }
        sprintWasHeld = running
        if manualAnimation && inputLength > 0.05 { clearAction() }
        pedestrian.health = health
        pedestrian.crouching = crouching
        pedestrian.swimming = swimming
        pedestrian.underwater = underwater
        pedestrian.update(delta: Double(delta), moving: inputLength >= 0.05,
                          running: running, airborne: verticalSpeed != 0,
                          verticalSpeed: verticalSpeed, weapon: equippedWeapon,
                          driving: driving, backwards: forward < -0.05)
        ownClip = pedestrian.clip
        ownClipTime = pedestrian.elapsed
        let nextLocomotion = inputLength < 0.05 ? (equippedWeapon > 0 ? "gun_stand" : "idle_stance") :
            crouching ? (forward < 0 ? "guncrouchbwd" : "guncrouchfwd") : running ? "run_player" : "walk_player"
        if nextLocomotion != locomotionClip { locomotionClip = nextLocomotion; locomotionTime = 0 }
        else { locomotionTime += Double(delta) }
        let start = camera
        let startHeading = heading
        var next = camera
        if driving {
            steeringInput = max(-1, min(1, turn))
            advanceDriverBoarding(delta: Double(delta))
            let controlsEnabled=vehicleHealth>0 && health>0 && (controllingRCVehicle || (ownRiderPlayback?.inside ?? (ProcessInfo.processInfo.systemUptime-entryStarted>=1)))
            let throttle = controlsEnabled ? forward:0
            let table = activeHandling
            let speedLimit = table?.roadTopSpeed ?? 32
            let acceleration = max(1.5, (table?.acceleration ?? 20) * 0.24)
            let braking = max(3, (table?.brakes ?? 7) * 1.2)
            let lock = max(10, min(50, table?.lock ?? 35)) * .pi / 180
            let grip = max(0.35, min(1.8, table?.traction ?? 0.8))
            if let groundVehicle, !groundVehicle.active, groundVehicle.supports(activeVehicleModel),
               groundVehicle.drivingGeometryReady(at: camera, currentCell: activeDetail) {
                let origin = groundVehicle.modelOrigin(activeVehicleModel) ?? 0
                if let pose=pendingVehicleSnapshot?.physicalPose {
                    let transform=NativeGroundVehicle.transform(position:pose.position,rotation:pose.rotation,origin:Double(origin))
                    camera=SIMD3(transform.columns.3.x,transform.columns.3.y,transform.columns.3.z)
                }else{camera += NativeGroundVehicle.modelOffset(origin:origin-activeModelOrigin,heading:heading,pitch:vehiclePitch,roll:vehicleFallbackRoll)}
                activeModelOrigin = origin
                if groundVehicle.enter(model:activeVehicleModel,modelPosition:camera,heading:heading,pitch:vehiclePitch,roll:vehicleFallbackRoll,
                                       bodyPose:pendingVehicleSnapshot?.physicalPose,railPosition:pendingVehicleSnapshot?.railPosition){
                    groundVehicle.restoreStreamedFlightKit(entryFlightKit)
                    if let snapshot=pendingVehicleSnapshot{groundVehicle.restoreWheelSpin(front:snapshot.frontSpin,rear:snapshot.rearSpin)}
                    applyLegacyVehicleMotion()
                    pendingVehicleSnapshot=nil;entryFlightKit=nil;pendingLegacyVehicleMotion=nil
                    groundVehicle.setWorkingValue(remoteVehicles.first{$0.id==currentVehicleID}?.work ?? 0)
                }
                groundVehicle.damageController?.state.load(health:Double(vehicleHealth),text:activeVehicleDamage)
                if let name=vehicleModels[activeVehicleModel],let rig=vehicleRigs[name] {groundVehicle.setDamageHinges(rig.damageHinges)}
            }
            if let groundVehicle, groundVehicle.active {
                if vehicleKind == "bicycle" {
                    let hopClip=riderDefinitions?.models[activeVehicleModel]?.clips["bunnyhop"]?.replacingOccurrences(of:":",with:"/")
                    groundVehicle.configureBicycleHopAnimation(duration:hopClip.flatMap{skeletalLibrary?.duration(of:$0)})
                }
                var input = NativeVehicleDynamics.Input()
                input.engineRunning = vehicleEngineRunning
                input.throttle = Double(throttle); input.steer = Double(steeringInput)
                if let roadPedals, vehicleKind == "car" {
                    input.accelerate = Double(roadPedals.x) / 255
                    input.brake = Double(roadPedals.y) / 255
                }
                input.lean = Double(lookVertical); input.handbrake = vehicleHandbrake || offlineVehicleCapturePending
                input.controllerAxes = vehicleControllerInput; input.wetness = Double(roadWetness)
                input.hop = vehicleHop && vehicleKind == "bicycle"
                // UI axes are up-positive; PC aircraft pitch is pull-back-positive.
                input.pitch = (vehicleKind == "plane" || vehicleKind == "helicopter") ? -Double(lookVertical) : Double(lookVertical); input.roll = Double(turn)
                input.yaw = Double(sideways); input.nobody = health <= 0
                input.jets = Double(vehicleJetControl)
                if vehicleKind == "helicopter" { input.throttle = controlsEnabled ? Double(lift):0 }
                if vehicleKind=="helicopter" {input.drive = .init(throttle:0,steer:0,handbrake:true)}
                else if vehicleKind=="plane" {
                    input.drive = .init(throttle:groundVehicle.forwardSpeed>0.5 ? min(0,input.throttle):0,
                        steer:max(-1,min(1,input.yaw+(groundVehicle.aloft ? 0:input.steer))),handbrake:input.handbrake)
                }
                if !controlsEnabled {groundVehicle.cancelPendingInput()}
                vehicleCoupling?.setOwnedVehicle(health>0 ? currentVehicleID:nil)
                groundVehicle.workingTowed=vehicleCoupling?.towedCar != nil
                groundVehicle.workingControl=controlsEnabled && hasVehicleWorkingControls ? Double(vehicleWorkingControl):0
                let ownedInput=NativeVehicleInputOwnership.gated(input,enabled:controlsEnabled)
                groundVehicle.update(delta: Double(delta), input: ownedInput, currentCell: activeDetail)
                if let damage = groundVehicle.damageController?.state {
                    vehicleHealth = max(0,min(1000,Int(damage.health.rounded())))
                    activeVehicleDamage = damage.text()
                }
                next = groundVehicle.modelPosition; heading = groundVehicle.heading
                drivingSpeed = groundVehicle.speed; vehiclePitch = groundVehicle.pitch
                if let angle = groundVehicle.output?.steering { steeringInput = Float(angle) }
            } else if vehicleKind == "helicopter" {
                heading += steeringInput * delta * 0.95
                drivingSpeed += (throttle * 24 - drivingSpeed) * min(1, delta * 1.6)
                next.x += (sin(heading) * drivingSpeed + cos(heading) * sideways * 15) * delta
                next.y += (cos(heading) * drivingSpeed - sin(heading) * sideways * 15) * delta
                flightVerticalSpeed += ((vehicleHealth > 0 ? lift : 0) * 8 -
                    flightVerticalSpeed) * min(1, delta * 1.8)
                next.z += flightVerticalSpeed * delta
                vehiclePitch += (throttle * 0.16 - vehiclePitch) * min(1, delta * 2)
            } else if vehicleKind == "plane" && activeVehicleModel != "539" {
                let top = max(35, min(95, (table?.maxVelocity ?? 200) / 3.6))
                let target = max(0, min(top, throttle > 0 ? top * throttle : 0))
                let rate = throttle < 0 ? max(3, braking) : throttle > 0 ? max(3, acceleration) : 1.2
                drivingSpeed += max(-rate * delta, min(rate * delta, target - drivingSpeed))
                // Keep a touch-only takeoff climbing above the airport's
                // terminal and container roofs. A right-stick input overrides
                // the assist, so a pilot can level or descend at any time.
                let autoRotate = drivingSpeed > 15 && throttle > 0.05 &&
                    camera.z < flightStartHeight + 120
                let requestedPitch = abs(lookVertical) > 0.05 ? lookVertical * 0.35 :
                    autoRotate ? 0.22 : 0
                let desiredPitch = max(-0.35, min(0.35, requestedPitch))
                vehiclePitch += (desiredPitch - vehiclePitch) * min(1, delta * 1.5)
                heading += steeringInput * delta * (0.2 + min(0.6, drivingSpeed / 90))
                next.x += sin(heading) * drivingSpeed * delta
                next.y += cos(heading) * drivingSpeed * delta
                let liftSpeed = drivingSpeed > 18 ? drivingSpeed * sin(vehiclePitch) : -3.5
                flightVerticalSpeed += (liftSpeed - flightVerticalSpeed) * min(1, delta * 2.5)
                next.z += flightVerticalSpeed * delta
            } else {
                let reverseLimit: Float = vehicleKind == "bicycle" ? 0 :
                    vehicleKind == "bike" ? 3 : vehicleKind == "train" ? 8 : 9
                let top = vehicleKind == "boat" ? min(speedLimit, 35) :
                    vehicleKind == "bicycle" ? min(speedLimit, 15) : speedLimit
                let input = max(-1, min(1, throttle))
                if input > 0.05 {
                    drivingSpeed = min(top, drivingSpeed +
                        (drivingSpeed < 0 ? braking : acceleration) * input * delta)
                } else if input < -0.05 {
                    drivingSpeed = max(-reverseLimit, drivingSpeed -
                        (drivingSpeed > 0 ? braking : acceleration * 0.6) * -input * delta)
                } else {
                    let coast = max(0.8, min(3, (table?.drag ?? 2) * 0.7)) * delta
                    drivingSpeed = abs(drivingSpeed) <= coast ? 0 :
                        drivingSpeed - (drivingSpeed > 0 ? coast : -coast)
                }
                let wheelbase: Float = vehicleKind == "bike" || vehicleKind == "bicycle" ? 1.5 : 2.6
                let steeringAngle = steeringInput * lock / (1 + abs(drivingSpeed) * 0.08)
                let yawRate = drivingSpeed * tan(steeringAngle) / wheelbase
                let yawLimit: Float = vehicleKind == "train" || vehicleKind == "trailer" ? 0 :
                    vehicleKind == "bike" || vehicleKind == "bicycle" ? 2.2 : 1.5
                heading += max(-yawLimit, min(yawLimit, yawRate * grip)) * delta
                next.x += sin(heading) * drivingSpeed * delta
                next.y += cos(heading) * drivingSpeed * delta
                if vehicleKind == "boat" || activeVehicleModel == "539" { next.z = waterHeight }
            }
        } else {
            if !gameCamera.hasFootProfile { heading += turn * delta * 1.8 }
            if footAnimator == nil { prepareFootAnimation() }
            if footAnimator == nil && aiming { actorHeading = heading }
            if footAnimator == nil && inputLength >= 0.05 && health > 0 {
                let worldX = sin(heading) * forward + cos(heading) * sideways
                let worldY = cos(heading) * forward - sin(heading) * sideways
                let desired = atan2(worldX, worldY)
                swimHeadingTarget = desired
                if actionTimeRemaining == 0 && !aiming {
                    let difference = atan2(sin(desired - actorHeading),
                                           cos(desired - actorHeading))
                    actorHeading += max(-delta * 8, min(delta * 8, difference))
                }
                // The archived clips sweep a foot roughly 1.1 m in 1.2 s
                // walking and 1.5 m in 0.73 s running. Match world travel to
                // those cycles so the feet do not slide across the pavement.
                let distance = delta * (swimming ? (running ? 2.8 : 1.3) : crouching ? 0.9 : running ? 4.1 : aiming ? 1.1 : 1.6) * inputLength
                let length = max(0.0001, hypot(worldX, worldY))
                next.x += worldX / length * distance
                next.y += worldY / length * distance
            }
        }
        var characterOutput: NativeCharacterController.Output?
        if !driving, let character {
            if !characterActive { character.reset(feet: start); characterActive = true }
            character.motor.usesClassicJumpCollision = usesClassicPlayerMovement
            let hasGeometry = installedWalkSafeFeet != nil || (groundVehicle?.isCellLoaded(activeDetail) == true && meshes[activeDetail] != nil)
            let result = character.update(delta: Double(delta),displacement: next-start,
                jump: pendingNativeJump,geometryReady: hasGeometry,
                motion: { [self] step,state,intended in
                    defer { advanceMinigunBarrel(delta: step) }
                    // Water/parachute handoffs inherit the preceding physical
                    // tick, including when this display frame contains none.
                    lastFootVelocity = character.stepVelocity
                    if let held=climbingMotion(delta:step,state:state,intended:intended) {return held}
                    let water = swimmingMotion(delta:step,state:state,intended:intended,push:Double(inputLength),running:running)
                    if swimController.on { return water }
                    if let flight=personalFlightMotion(delta:step,state:state,intended:water,forward:forward,sideways:sideways,running:running) {return flight}
                    return footMotion(delta:step,state:state,intended:water,forward:forward,sideways:sideways,running:running)
                })
            pendingNativeJump = 0; characterOutput = result; next = character.supportFeet ?? result.feet
        } else if characterActive {
            character?.setActive(false); characterActive = false; pendingNativeJump = 0
        }
        if !driving && character == nil,footAnimator != nil {
            let grounded = verticalSpeed == 0
            let state = NativeCharacterController.Output(feet:start,grounded:grounded,rising:Double(verticalSpeed),eased:0,propped:false,pressed:[])
            let motion = footMotion(delta:Double(delta),state:state,intended:.init(displacement:.zero),forward:forward,sideways:sideways,running:running)
            advanceMinigunBarrel(delta: Double(delta))
            next = start + motion.displacement
            if motion.jump > 0 { verticalSpeed = Float(motion.jump) }
        }
        let radius: Float = driving ? (vehicleKind == "bike" || vehicleKind == "bicycle" ? 0.48 : 0.9) : 0.32
        let height: Float = driving ? (vehicleKind == "plane" ? 2.5 : 1.4) : crouching ? 1.0 : 1.8
        let bodyBlocked = characterOutput == nil && groundVehicle?.active != true && collision?.canMove(from: start, to: next,
                                             radius: radius, bodyHeight: height) == false
        let length: Float = vehicleKind == "plane" || vehicleKind == "helicopter" ? 4.5 :
            vehicleKind == "bike" || vehicleKind == "bicycle" ? 0.9 :
            vehicleKind == "boat" ? 2.8 : 2.1
        let lead = drivingSpeed >= 0 ? length : -length
        let oldBumper = start + SIMD3<Float>(sin(startHeading) * lead,
                                             cos(startHeading) * lead, 0)
        let newBumper = next + SIMD3<Float>(sin(heading) * lead,
                                            cos(heading) * lead, 0)
        let bumperBlocked = characterOutput == nil && groundVehicle?.active != true && driving && abs(drivingSpeed) > 0.05 &&
            collision?.canMove(from: oldBumper, to: newBumper,
                               radius: radius, bodyHeight: height) == false
        if bodyBlocked || bumperBlocked {
            if driving {
                if abs(drivingSpeed) > 8 {
                    onCollision?(abs(drivingSpeed))
                    let damage = Int(min(300, max(12, (abs(drivingSpeed) - 7) * 3)))
                    vehicleHealth = max(0, vehicleHealth - damage)
                    onStatus?(vehicleHealth == 0 ? "VEHICLE DISABLED · REPAIR IT AT A WORKSHOP" :
                        "COLLISION · VEHICLE HEALTH \(vehicleHealth) / 1000")
                }
                drivingSpeed = 0
                flightVerticalSpeed = 0
            }
            next = start
        }
        if driving, groundVehicle?.active != true, delta > 0 {
            fallbackRadarSpeed = simd_distance(start, next) / delta
        }
        camera = next
        dispatchOwnedVehicleExit()
        let surface = waterSurface(at: camera)?.height
        swimming = !driving && swimController.on
        if !swimming { particleEffects?.endTreading() }
        underwater = swimming && swimController.under
        if !driving, let character {
            lastFootVelocity = character.stepVelocity
        } else if !driving && delta > 0 {
            lastFootVelocity = SIMD3<Double>(SwiftRapierWorld.gtaToRapier((camera-start)/delta))
        }
        if let characterOutput {
            if characterOutput.grounded && verticalSpeed < 0 && !swimController.on { onLand?() }
            verticalSpeed = characterOutput.grounded ? 0 : Float(characterOutput.rising)
        } else if groundVehicle?.active == true {
            // Rapier owns chassis position and suspension. A pedestrian floor
            // correction here would discard jumps, banking and rollovers.
            verticalSpeed = 0
        } else if swimming, let surface {
            camera.z += ((surface - (underwater ? 2.2 : 0.65)) - camera.z) * min(1, delta * 3)
            verticalSpeed = 0
        } else if driving && (vehicleKind == "plane" || vehicleKind == "helicopter") &&
            activeVehicleModel != "539" {
            if let floor = collision?.height(x: camera.x, y: camera.y,
                                             near: camera.z - 1.1, maxDrop: 20),
               camera.z < floor + 1.1 {
                camera.z = floor + 1.1
                flightVerticalSpeed = max(0, flightVerticalSpeed)
            }
        } else if driving && (vehicleKind == "boat" || activeVehicleModel == "539") {
            camera.z = surface.map { $0 + 0.4 } ?? waterHeight
        } else if !driving && (verticalSpeed != 0 || (legacyGravity ?? 0)<0) {
            verticalSpeed -= (legacyGravity.map{$0*2500} ?? 9.8) * delta
            camera.z += verticalSpeed * delta
            if let floor = collision?.height(x: camera.x, y: camera.y,
                                             near: camera.z, maxDrop: 8),
               camera.z <= floor {
                camera.z = floor
                verticalSpeed = 0
                onLand?()
            }
        } else if let z = collision?.height(x: camera.x, y: camera.y,
                                            near: camera.z - (driving ? 1.1 : 0)) {
            camera.z = z + (driving ? 1.1 : 0)
        } else if !driving, collision != nil, health > 0 {
            verticalSpeed = -0.01
        }
        if swimController.on {
            let names = ["swim_tread","swim_breast","swim_crawl","swim_dive_under","swim_under","swim_glide","swim_jumpout"]
            let once = swimController.state == .dive || swimController.state == .out
            let clip = "swim/"+names[swimController.state.rawValue-1]+(once ? "/n/1" : "/l/1")
            if clip != swimAnimation { swimAnimation = clip;swimAnimationElapsed = 0 }
            let speed = swimController.state == .breast ? max(0.3,min(1,swimController.ratio)) :
                swimController.state == .crawl || swimController.state == .under ? swimController.pace : 1
            swimAnimationElapsed += Double(delta)*speed;ownClip = clip;ownClipTime = swimAnimationElapsed
        } else { swimAnimation = "";swimAnimationElapsed = 0 }
        loadNearby()
        var projectilePeople = livingRemotePlayers.map { NativeWeaponEffects.Target(id: $0.id, position: $0.position) }
        var projectileVehicles = remoteVehicles.map { NativeWeaponEffects.Target(id: $0.id, position: $0.position) }
        if installedOffline, !weaponEffects.projectiles.isEmpty {
            projectilePeople += installedCivilianPopulation?.walkers.compactMap { walker in
                guard walker.health > 0, let model = pedModels[String(walker.model)], installedActors[model] != nil else { return nil }
                return .init(id: "offline-civilian/\(walker.id)", position: SIMD3<Float>(walker.feet))
            } ?? []
            projectileVehicles += presentedAmbientTraffic.map {
                .init(id: "offline-traffic/\($0.generation)", position: SIMD3<Float>($0.body.position))
            }
        }
        weaponEffects.advance(delta: Double(delta), people: projectilePeople, vehicles: projectileVehicles)
        advanceInstalledWeaponExposure(delta: Double(delta))
    }

    private func synchronizeOtherVehiclePhysics(delta:Double) {
        guard let groundVehicle else {return}
        var poses:[String:NativeOtherVehicles.Pose] = [:]
        var order:[String] = []
        for vehicle in remoteVehicles {
            order.append(vehicle.id)
            poses[vehicle.id] = .init(id:vehicle.id,code:vehicle.code,position:vehicle.position,
                heading:vehicle.heading,pitch:vehicle.pitch,roll:vehicle.roll,health:vehicle.health,damage:vehicle.damage,work:vehicle.work,kept:vehicle.externallyTowed,railSpawn:vehicle.legacyRailSpawn,offlineDamage:installedOffline,
                localSimulation:canSimulateUnoccupiedVehicle?(vehicle.id) ?? true,
                velocity:vehicle.legacyUnoccupiedMotion?.velocity,angularVelocity:vehicle.legacyUnoccupiedMotion?.spin)
        }
        for player in remotePlayers {
            guard let id=player.vehicleID else {continue}
            if poses[id] == nil{order.append(id)}
            poses[id] = .init(id:id,code:player.code,position:player.position,
                heading:player.heading,pitch:player.pitch,roll:player.roll,health:player.vehicleHealth,damage:player.vehicleDamage,occupied:true,
                velocity:player.velocity,angularVelocity:player.angularVelocity)
        }
        groundVehicle.synchronizeOtherVehicles(order.compactMap{poses[$0]},excluding:isPassenger ? nil:currentVehicleID,near:camera,
            promoteNear:driving && groundVehicle.active ? vehicleWirePosition:nil,delta:delta,wetness:Double(roadWetness))
        character?.otherColliders = groundVehicle.otherColliders.union(ambientBodies?.colliders ?? []).union(ambientTrafficBodies?.colliders ?? [])
    }

    private func synchronizeMovingSupport() {
        guard let groundVehicle,let supportScene else{return}
        var drivers:[String:NativeVehicleSupportScene.Driver]=[:]
        for player in remotePlayers {
            guard let id=player.vehicleID else{continue}
            drivers[id] = .init(id:player.id,velocity:SIMD3<Double>(SwiftRapierWorld.gtaToRapier(player.velocity)),
                spin:SIMD3<Double>(SwiftRapierWorld.gtaToRapier(player.angularVelocity)))
        }
        supportScene.otherColliders=groundVehicle.otherColliders
        let objects=legacyCollisionHandles.sorted(by:{$0.key<$1.key}).compactMap { id,handles -> NativeVehicleSupportScene.ObjectFrame? in
            guard let legacyCollisionWorld,let handle=handles.first,
                  let motion=legacyCollisionWorld.motion(entityID:handle.entityID) else{return nil}
            let q=motion.transform.rotation
            let additionalBodies=Set(handles.dropFirst().compactMap { legacyCollisionWorld.bodyID(for:$0.entityID) })
            return .init(id:"object:\(id)",body:motion.bodyID,position:SIMD3<Double>(SwiftRapierWorld.gtaToRapier(motion.transform.position)),
                rotation:simd_quatd(ix:Double(q.imag.x),iy:Double(q.imag.z),iz:Double(-q.imag.y),r:Double(q.real)),
                velocity:SIMD3<Double>(SwiftRapierWorld.gtaToRapier(motion.linearVelocity)),spin:SIMD3<Double>(SwiftRapierWorld.gtaToRapier(motion.angularVelocity)),
                additionalBodies:additionalBodies)
        }
        supportScene.synchronize(groundVehicle.supportFrames(),drivers:drivers,objects:objects)
    }
    private func configureMovingSupport() {
        guard let character else{return}
        func actor(_ motor:NativeCharacterMotor)->NativeMovingSupport.Actor {
            .init(grounded:motor.grounded,rising:motor.rising,
                fits:{motor.fits($0,excludingBody:$1)},stand:{motor.stand()})
        }
        character.resetSupport = {[weak self] in self?.movingSupport?.drop()}
        character.takeSupportVelocity = {[weak self] jumping in
            self?.movingSupport?.takeAirVelocity(jumping:jumping).map{SIMD2($0.x,-$0.z)}
        }
        character.carrySupport = {[weak self] delta,motor,head in
            guard let self,let support=self.movingSupport,self.health>0,!self.driving,self.climb==nil,
                  !self.swimController.on,!self.personalFlight.on else {
                self?.movingSupport?.drop();return .init()
            }
            self.synchronizeMovingSupport()
            let value=support.carry(delta:delta,actor:actor(motor),head:&head)
            self.character?.supportAfloat=support.afloat
            return .init(displacement:value.move,body:support.excludedFromMotor,yaw:value.yaw,thrown:value.thrown)
        }
        character.onSupportMotion = {[weak self] yaw,thrown in
            guard let self else{return}
            self.footLocomotion.turn(by:-yaw)
            self.actorHeading=Float(NativeHeadingContinuity.canonical(Double(self.actorHeading)-yaw))
            if let thrown,self.health>0,let animator=self.footAnimator,!animator.floored {
                let side=NativeFootLocomotion.supportKnockSide(velocity:thrown,heading:Double(self.actorHeading))
                self.footLocomotion.setKnockMomentum(thrown);self.crouching=false
                _ = animator.knock(["koSkidBack","koSpinR","koSkidFront","koSpinL"][side])
            }
        }
        character.settleSupport = {[weak self] _,motor,head,input in
            guard let self,let support=self.movingSupport,self.health>0,!self.driving,self.climb==nil,
                  !self.swimController.on,!self.personalFlight.on,input.heldFeet==nil else {
                self?.movingSupport?.drop();return
            }
            support.settle(actor:actor(motor),head:&head,jumping:input.jump>0 || (input.verticalOverride ?? 0)>0,
                moving:simd_length_squared(input.displacement)>0,groundContactBody:motor.groundContactBody)
        }
        character.afterSupportUpdate = {[weak self] in
            guard let self else{return}
            self.synchronizeMovingSupport()
            self.character?.supportAfloat=self.movingSupport?.afloat ?? false
            self.character?.supportFeet=self.movingSupport?.drawnAt.map{SwiftRapierWorld.rapierToGTA(SIMD3<Float>($0))}
        }
    }

    func jump() {
        guard !driving, health > 0 else { return }
        if climb != nil {pendingClimbPull=true;return}
        if personalFlight.worn || personalFlight.chuting {return}
        if swimming { pendingSwimJump = true; return }
        guard verticalSpeed == 0 else { return }
        if let footAnimator {
            guard !footAnimator.busy,!footAnimator.stunned,!footAnimator.swinging,footLaunchRemaining == nil else { return }
            if crouching { crouching = false; return }
        }
        // The PC foot task forbids starting a jump with a heavy weapon.
        // Jump still stands up from crouch, and existing climb/water/flight
        // tasks above keep their own controls. Browser mode retains its rule.
        guard !usesClassicPlayerMovement || footWeaponDefinitions[equippedWeapon]?.flags?["heavy"] != true else { return }
        if let footAnimator {
            footLaunchRemaining = footAnimator.launch(originalBodyModifier:
                usesClassicPlayerMovement ? NativeOriginalJumpProfile.initial.modifier : 1)
            return
        }
        crouching = false
        if characterActive {
            if let character, !character.hasJumpClearance(feet: character.state.feet) { return }
            pendingNativeJump = 6.07; verticalSpeed = 6.07
        }
        else { verticalSpeed = 5.5 }
    }

    func toggleCrouch() {
        if climb != nil {return}
        if personalFlight.worn || personalFlight.chuting {return}
        if swimController.on { pendingDive = true }
        else if !usesClassicPlayerMovement || crouching || footWeaponDefinitions[equippedWeapon]?.forbidsOriginalCrouch != true { crouching.toggle() }
    }

    func waterSurface(at point: SIMD3<Float>) -> (height: Float,normal: SIMD3<Float>)? {
        guard let water = worldWater else { return nil }
        let level: Float?
        var sourceWaves: SIMD2<Float>?
        if let section = installedSectionCollision {
            guard installedSection?.activeRoom == nil else { return nil }
            let sample = water.exteriorSurface(at: point, fullWorld: installedSection?.hasCompleteExteriorWater == true,
                                               within: section.containsMappedPosition)
            level = sample?.height
            sourceWaves = sample?.waves
        } else {
            level = water.height(x: point.x, y: point.y, z: point.z)
        }
        guard let base = level else { return nil }
        let wave = waterWaves.rise(x: point.x, y: point.y, source: sourceWaves)
        return (base+wave.height,wave.normal)
    }

    private func swimmingMotion(delta: Double,state: NativeCharacterController.Output,
                                intended: NativeCharacterController.Motion,push: Double,running: Bool) -> NativeCharacterController.Motion {
        let depth = character?.supportAfloat == true ? nil:waterSurface(at:state.feet).map { Double($0.height-state.feet.z) }
        if !swimController.on && swimController.enters(depth) {
            pendingClimbRelease=nil
            let velocity=personalFlight.on ? personalFlight.linearVelocity:lastFootVelocity
            let rising=personalFlight.on ? velocity.y:state.rising
            if personalFlight.chuting && personalFlight.state>=5 {hasParachute=false;onParachuteUsed?()}
            personalFlight.stop()
            swimController.enter(velocity:velocity,rising:rising,depth:depth!)
            cancelFootAimForTask()
            crouching = false;clearAction()
            footAirTime = 0;footAirFall = 0;footAirFell = false;footJumped = false;footLaunchRemaining = nil
        }
        guard swimController.on else { swimController.ashore(delta);return intended }
        if swimController.completeIfWaterMissing(delta:delta,depth:depth) {
            // Water-only pulses expire here. The succeeding foot task still
            // receives the current stick and its unspent sprint tap this tick.
            pendingDive = false;pendingSwimJump = false
            return intended
        }
        if let character {
            for surface in character.collisionSurfaces {swimController.resolveCollision(normal:surface.normal,surfaceVelocity:surface.velocity)}
        }
        headingContinuity.external(.swimming)
        let pace:Double
        if health>0 {
            if swimController.under {stamina.prepareUnderwater()}
            let profile = NativeSprintController.Profile.forMode(swimController.under ? .underwater : .water,originalPlayer:usesClassicPlayerMovement)
            pace = sprintController.control(profile,ticks:50*delta,tapped:pendingSprintTap,held:running,
                staminaLeft:stamina.left,take:{ [self] in stamina.take($0) })
        } else {pace=0}
        pendingSprintTap = false
        let previousStrokeEffort: Double
        if swimController.usesOriginalStrokeControl, swimController.under,
           let stroke = footAnimationFrame?.blends.first(where: { $0.clip == "swim/swim_under" }) {
            previousStrokeEffort = stroke.weight * (footAnimator?.originalSwimStrokeRate ?? 1)
        } else {
            previousStrokeEffort = 0
        }
        let previousSwimRootVelocity = usesClassicPlayerMovement && footAnimationFrame != nil
            ? footAnimator?.originalSwimRootVelocity : nil
        swimController.steer(push:push,sprint:pace >= 1 ? pace : 0,dive:pendingDive,pitch:Double(cameraPitch))
        pendingDive = false
        if swimController.turns && (push > 0 || swimController.under) {
            let target = swimController.under ? heading : swimHeadingTarget
            let difference = atan2(sin(target-actorHeading),cos(target-actorHeading))
            actorHeading += max(-Float(4*delta),min(Float(4*delta),difference))
        }
        // Recovery belongs to the input/steering phase. The following step
        // may switch breast/dive states or hand this tick back to the shore.
        if health>0 && (pace < 1 || swimController.under) {
            stamina.rest(50*delta*(swimController.state == .breast ? 0.25 : 0.5))
        }
        let feet = SIMD3<Double>(SwiftRapierWorld.gtaToRapier(state.feet))
        let jumping = pendingSwimJump;pendingSwimJump = false
        swimController.sampleCrawlSurface(feet: state.feet, heading: actorHeading) { waterSurface(at: $0)?.height }
        let surfaceSubmergence = usesClassicPlayerMovement && !swimController.under
            ? NativeSwimAnimation.surfaceSubmergence(footAnimationFrame?.blends ?? []) : 0.55
        let result = swimController.step(delta:delta,depth:depth,grounded:state.grounded,heading:-Double(actorHeading),
            feet:feet,jump:jumping,ledge:{ [weak self] in self?.swimmingLedge(feet:feet,heading:-Double(self?.actorHeading ?? 0),surface:feet.y+(depth ?? 0)) },dead:health <= 0,strokeEffort:previousStrokeEffort,surfaceSubmergence:surfaceSubmergence,
            originalMoveVelocity:previousSwimRootVelocity)
        if swimController.consumeSplash() { onSplash?() }
        guard let result else { return intended }
        if usesClassicPlayerMovement, health > 0, let depth,
           swimController.state == .tread || swimController.state == .breast || swimController.state == .crawl {
            let facing = Double(actorHeading)
            let surface = SIMD3<Double>(state.feet) + SIMD3(0.4 * sin(facing), 0.4 * cos(facing), depth)
            particleEffects?.swimSurface(at: surface, heading: facing, treading: swimController.state == .tread, delta: delta)
        } else {
            particleEffects?.endTreading()
        }
        if usesClassicPlayerMovement, result.beganDive, let depth,
           let splash = result.diveSplash(feet: SIMD3<Double>(state.feet), heading: Double(actorHeading),
                                          waterLevel: Double(state.feet.z) + depth, camera: SIMD3<Double>(audioEar)) {
            particleEffects?.play("water_splash_big", at: splash)
        }
        if result.hurt>0{onLocalDamage?(result.hurt,53)}
        // The outgoing swim task advances animation only when it owns this
        // tick. A nil result hands the same tick to foot/flight animation.
        if let animator = footAnimator {
            let cancelledReload=animator.reloading
            animator.arm(nil)
            if cancelledReload && !animator.reloading {onReloadTaskCancelled?()}
            if health <= 0 && !animator.dead { animator.die(footDeathKind ?? "drown") }
            else if health > 0 && animator.dead { animator.revive() }
            var animation = NativeFootAnimation.Input()
            animation.swimming = true
            animation.swim = .init(state:swimController.on ? swimController.state.rawValue : 0,rate:swimController.ratio,pace:swimController.pace,pitch:swimController.pitch,
                                   originalSurfacePitch:swimController.surfacePitch)
            footAnimationFrame = animator.update(delta:delta,input:animation)
        }
        if delta>0 {footAirVelocity=SIMD2(result.move.x/delta,-result.move.z/delta)}
        var input = intended
        input.displacement = SwiftRapierWorld.rapierToGTA(SIMD3<Float>(result.move))
        input.verticalOverride = result.rise;input.jump = 0
        if let held = swimController.hauled { input.heldFeet = SwiftRapierWorld.rapierToGTA(SIMD3<Float>(held)) }
        return input
    }

    private func personalFlightMotion(delta:Double,state:NativeCharacterController.Output,intended:NativeCharacterController.Motion,
                                      forward:Float,sideways:Float,running:Bool)->NativeCharacterController.Motion? {
        guard health>0 else {personalFlight.stop();return nil}
        if personalFlight.on,!state.grounded,let character {
            for surface in character.collisionSurfaces {personalFlight.resolveCollision(normal:surface.normal,surfaceVelocity:surface.velocity)}
        }
        // Most on-foot ticks never need the flight controller's ground clearance.
        lazy var height: Double? = {
            let origin = SwiftRapierWorld.gtaToRapier(state.feet + SIMD3(0, 0, 0.1))
            return self.character?.world.queryRay(origin: origin, direction: SIMD3(0, -1, 0),
                                                  distance: 400, groups: 0xffff0001).map { Double($0.distance) }
        }()
        personalFlight.steer(x:Double(sideways),y:Double(forward),open:pendingParachuteOpen,up:running,down:personalFlightDown,stop:personalFlightBrake)
        pendingParachuteOpen=false
        if !personalFlight.on,hasParachute,!state.grounded,personalFlight.dives(rising:state.rising,height:height) {
            personalFlight.dive(velocity:lastFootVelocity,rising:state.rising,heading:-Double(actorHeading))
            cancelFootAimForTask()
            crouching=false;clearAction();footLaunchRemaining=nil
        }
        if personalFlight.canTakeOff(grounded: state.grounded, original: usesClassicPlayerMovement), footAnimator?.busy != true {
            personalFlight.takeOff(heading:-Double(actorHeading),velocity:SIMD3(lastFootVelocity.x,state.rising,lastFootVelocity.z))
            crouching=false
        }
        if personalFlight.flying && footWeaponDefinitions[equippedWeapon]?.arm != true {
            cancelFootAimForTask()
        }
        guard personalFlight.on || personalFlight.state==10 else{return nil}
        pendingClimbRelease=nil
        let ownedFacing=personalFlight.on
        if ownedFacing {headingContinuity.external(personalFlight.chuting ? .parachute:.jetpack)}
        if personalFlight.chuting {stamina.restForLocomotion(ticks:50*delta,ratio:0)}
        let stepped=personalFlight.step(delta:delta,grounded:state.grounded,heading:-Double(heading),height:personalFlight.flying ? height:nil,
                                       gravityAcceleration:character?.world.legacyGravityAcceleration ?? 20,
                                       originalJetpack:usesClassicPlayerMovement)
        // Touchdown can finish the flight task without returning displacement.
        // Publish its final facing before the foot task resumes in this tick.
        if ownedFacing {actorHeading = -Float(personalFlight.heading)}
        guard let result=stepped else{return nil}
        if delta>0 {footAirVelocity=SIMD2(result.move.x/delta,-result.move.z/delta)}
        var land:String?
        if let landing=result.landed {
            if landing.canopy {hasParachute=false;onParachuteUsed?()}
            if landing.dead {
                health = 0
                if let onLocalFatal { onLocalFatal(54) }
                else { onLocalHealth?(0) }
            }
            else {land=landing.canopy ? landing.speed>4 ? "fallFront":nil:"collapse"}
        }
        if let animator=footAnimator {
            var animation=NativeFootAnimation.Input()
            animation.land=land;animation.fly=personalFlightAnimationInput
            animation.position=SIMD3<Double>(state.feet);animation.heading=Double(actorHeading)
            let definition=footWeaponDefinitions[equippedWeapon]
            let canAim=personalFlight.flying && definition?.arm == true && definition?.use == "gun"
            let cancelledReload=personalFlight.flying && animator.reloading
            animator.arm(canAim ? definition:nil)
            if cancelledReload && !animator.reloading {onReloadTaskCancelled?()}
            if canAim {
                let context=combatEligibility(grounded:state.grounded)
                animation.gun = .init(pitch:Double(cameraPitch),yaw:min(1.4,max(-1.4,NativeHeadingContinuity.difference(Double(actorHeading),from:Double(heading)))))
                animator.control(.init(fire:weaponTriggerHeld && context.canRequestFire,aim:aiming && context.canAim,
                    held:context.heldTrigger(weaponTriggerHeld),ready:weaponReady && !weaponReloading,throwEligible:false))
            }
            if health<=0 && !animator.dead {animator.die(footDeathKind ?? "koFront")}
            let frame=animator.update(delta:delta,input:animation)
            footAnimationFrame=frame;emitFootWeaponEvents(frame,feet:state.feet)
        }
        footAirTime=0;footAirFall=0;footAirFell=false;footJumped=false;footLaunchRemaining=nil
        var motion=intended;motion.jump=0
        motion.displacement=SwiftRapierWorld.rapierToGTA(SIMD3<Float>(result.move));motion.verticalOverride=result.rise
        return motion
    }

    private func footStyle(for model: String, library: NativeSkeletalAnimationLibrary) -> NativeFootAnimationStyle? {
        let base = legacyPedStyles[model] ?? model
        guard let avatar = installedActors[base] else {
            return footDefinitions?.style(model: base, library: library)
        }
        return avatar.source.locomotion.animationStyle(turningRate: installedSection?.pedestrianTurningRate(model: base))
    }

    private func playerFootStyle(for model:String,library:NativeSkeletalAnimationLibrary)->NativeFootAnimationStyle? {
        footStyle(for:model,library:library)?.usingPlayerAnimations(legacyPlayerPedAnimations == true)
            .usingOriginalPlayerTiming(usesClassicPlayerMovement)
    }

    private func setLegacyPlayerPedAnimations(_ enabled:Bool?) {
        guard legacyPlayerPedAnimations != enabled else{return}
        legacyPlayerPedAnimations=enabled
        footAnimator=nil;footAnimationModel="";footAnimationFrame=nil
        remoteFootAnimations.removeAll()
    }

    private func prepareFootAnimation() {
        guard let library = skeletalLibrary else { return }
        let model = pedModels[String(localSkin)] ?? "bmori"
        guard footAnimator == nil || footAnimationModel != model,
              let style = playerFootStyle(for: model, library: library) else { return }
        if let animator = footAnimator {
            animator.setModelStyle(style); footAnimationModel = model
            return
        }
        func swimSpeed(_ name: String) -> Double? {
            let clip = "swim/"+name
            guard let duration = library.duration(of:clip),duration > 0 else { return nil }
            return library.cycleTravel(clip).y/duration
        }
        swimController.setSpeeds(breast:swimSpeed("swim_breast"),crawl:swimSpeed("swim_crawl"),under:swimSpeed("swim_under"),
                                 diveDuration:library.duration(of:"swim/swim_dive_under"))
        let animator = NativeFootAnimation(library:library,style:style)
        animator.onStep = { [weak self] kind in self?.onFootstep?(kind) }
        footAnimator = animator;footAnimationModel = model
        ownCameraVisibility.reset()
        headingContinuity.reset(facing:Double(actorHeading),locomotion:footLocomotion);footAnimationFrame = nil
        footAirTime = 0;footAirFall = 0;footAirFell = false;footJumped = false;footJumpMinimum = 0
        footLaunchRemaining = nil;footAirVelocity = .zero
    }

    /// Fixed alongside the actual public collision motor. Animation root
    /// distance and collision therefore consume exactly the same time slices.
    private func footMotion(delta: Double,state: NativeCharacterController.Output,
                            intended: NativeCharacterController.Motion,forward: Float,sideways: Float,running: Bool) -> NativeCharacterController.Motion {
        prepareFootAnimation()
        guard let animator = footAnimator else { pendingSprintTap = false;return intended }
        if health>0 {footDeathKind=nil;pendingFootHit=nil}
        headingContinuity.resumeFoot(facing:Double(actorHeading),locomotion:footLocomotion)
        let definition = activeFootWeaponProfile
        // The original duck task exits on the Sprint request, including when
        // weapon or stamina restrictions prevent an actual sprint. Resolve
        // this before locomotion/animation consume the shared crouch state.
        if usesClassicPlayerMovement && (definition?.forbidsOriginalCrouch == true || (health>0 && running)) {crouching=false}
        animator.arm(definition)
        if health <= 0 && !animator.dead { animator.die(footDeathKind ?? "koFront") }
        else if health > 0 && animator.dead { animator.revive() }
        if weaponReloading && !footReloadWasActive && !footReloadRequested { _ = animator.beginReload() }
        footReloadWasActive = weaponReloading;footReloadRequested = false
        let aimContext=combatEligibility(grounded:state.grounded)
        let effectiveAim = definition?.aims == true && (animator.gunUp ||
            (aiming && aimContext.canAim) || (weaponTriggerHeld && aimContext.canRequestFire))
        let meleeFrame=meleeControls(delta:delta,grounded:state.grounded)
        var control = NativeFootLocomotion.Input()
        control.stick = SIMD2(Double(sideways),Double(forward));control.cameraHeading = Double(heading)
        control.walking = walkHeld
        control.guardStance=meleeFrame.guarding
        control.originalFightingMovement=usesClassicPlayerMovement
        control.originalPlayerMovement = usesClassicPlayerMovement
        control.aiming = effectiveAim;control.crouching = crouching;control.gunUp = animator.gunUp
        control.armAim = definition?.arm ?? false;control.hipFire = effectiveAim && !aiming
        control.movingAim = definition?.flags?["moveAim"] ?? true
        control.movingFire = definition?.flags?["moveFire"] ?? true
        control.isGun = definition?.use == "gun";control.gunShooting = animator.gunShooting
        control.attackHeld = weaponTriggerHeld;control.busy = animator.busy || health <= 0
        control.stunned = animator.stunned;control.rolling = animator.rolling;control.swinging = animator.swinging
        control.air = !state.grounded;control.turningRate = animator.style.turn
        control.throwing = definition?.use == "throw" && (weaponTriggerHeld || animator.firing)
        let locomotion = footLocomotion.update(delta:delta,input:control)
        actorHeading = Float(locomotion.heading)
        advanceMelee(meleeFrame,feet:state.feet,ratio:locomotion.ratio,delta:delta)
        var motion = intended
        // The completion tick still publishes the held root. Consume its
        // exit velocity only when this ordinary foot task next owns a fixed
        // tick, never on a display-only frame or by replaying it after gravity.
        let climbRelease=pendingClimbRelease;pendingClimbRelease=nil
        if let climbRelease {motion.jump=0;motion.verticalOverride=climbRelease.y}
        let impact=pendingFootHit;pendingFootHit=nil
        if let impact {
            footLaunchRemaining=nil;footJumped=false
            footAirVelocity=SIMD2(impact.x,-impact.z);motion.jump=0;motion.verticalOverride=impact.y
        }
        // Death and replacement whole-body tasks retire the delayed launch.
        // A timer surviving its animation must not make a dead, knocked-down
        // or rolling pedestrian jump. Partial flinches retain the launch.
        if footLaunchRemaining != nil && (health<=0 || animator.busy || animator.rolling) {
            footLaunchRemaining=nil;animator.cancelQueuedLaunch()
        }
        var jumping = false, obstacleJump = false
        if let remaining = footLaunchRemaining {
            if remaining-delta < 0 {
                footLaunchRemaining = nil
                if state.grounded {
                    if beginClimb(state:state,extended:true) {
                        return climbingMotion(delta:delta,state:state,intended:motion,advance:false) ?? motion
                    }
                    if character?.hasJumpClearance(feet: state.feet) != false {
                        motion.jump = usesClassicPlayerMovement ? NativeOriginalJumpProfile.initial.verticalVelocity : 6.07;jumping = true
                        motion.applyGravityOnLaunch = usesClassicPlayerMovement
                        obstacleJump = character?.hasForwardJumpObstacle(feet:state.feet,heading:Double(actorHeading)) == true
                    }
                }
            } else { footLaunchRemaining = remaining-delta;motion.jump = 0 }
        }
        let airborne = !state.grounded || jumping || impact != nil || climbRelease != nil
        let climbJump = health>0 && (obstacleJump || (footJumped && animator.climbJumpActive))
        if airborne,footAirTime>0,footJumped,!footAirFell,state.rising > -10,simd_length(footAirVelocity)>2.5 {
            airGrabTicks += 1
            if airGrabTicks%2==0,beginClimb(state:state,extended:false) {
                return climbingMotion(delta:delta,state:state,intended:motion,advance:false) ?? motion
            }
        } else {airGrabTicks=0}
        let wholeBodyAim = animator.gunUp && !(definition?.arm ?? false) && !crouching
        if !airborne && health>0 {
            let restricted = wholeBodyAim || crouching || definition?.flags?["heavy"] == true || !animator.sprints
            footSprintPace = restricted ? 0 : sprintController.control(.forMode(.foot,originalPlayer:usesClassicPlayerMovement),ticks:50*delta,tapped:pendingSprintTap,held:running,
                staminaLeft:stamina.left,take:{ [self] in stamina.take($0) })
        } else if health<=0 {footSprintPace=0}
        if health>0 && footSprintPace < 1 {stamina.restForLocomotion(ticks:50*delta,ratio:locomotion.ratio)}
        pendingSprintTap = false
        var animation = NativeFootAnimation.Input()
        animation.originalMovementRequested = usesClassicPlayerMovement && !airborne ? locomotion.pushing : nil
        animation.alignKnockRecoveryToPose = usesClassicPlayerMovement
        if usesClassicPlayerMovement, animator.awaitingKnockRecovery {
            animation.canStartKnockRecovery = !airborne && character?.hasStandingClearance(feet: state.feet) != false
        }
        if offlineArrestIsActive { animation.canStartKnockRecovery = false }
        animation.fly=personalFlightAnimationInput;animation.position=SIMD3<Double>(state.feet);animation.heading=Double(actorHeading)
        animation.ratio = locomotion.ratio;animation.sprint = footSprintPace >= 1 && locomotion.pushing && !wholeBodyAim
        animation.pace = animation.sprint ? footSprintPace : 1
        animation.crouch = crouching;animation.strafe = locomotion.strafe
        animation.guarding=meleeFrame.guarding;animation.block=meleeFrame.blocking
        animation.gun = effectiveAim ? .init(pitch:aiming ? Double(cameraPitch) : 0,yaw:min(1.4,max(-1.4,NativeHeadingContinuity.difference(Double(actorHeading),from:Double(heading))))) : nil
        let fireContext=combatEligibility(grounded:!airborne)
        animator.control(.init(fire:weaponTriggerHeld && fireContext.canRequestFire,aim:aiming && fireContext.canAim,
            held:fireContext.heldTrigger(weaponTriggerHeld),pushed:locomotion.pushing,ready:weaponReady && !weaponReloading,
            throwEligible:fireContext.canAim))
        if airborne {
            footAirTime += delta;footJumped = footJumped || jumping;footAirFall = max(footAirFall,-state.rising)
            if !climbJump && state.rising < -5 {
                let feet = state.feet
                // The classic four-unit falling probe starts at the CPed
                // root, one unit above this controller's feet anchor.
                let hit = character?.world.queryRay(origin:SwiftRapierWorld.gtaToRapier(feet+SIMD3(0,0,1)),direction:SIMD3(0,-1,0),distance:4,groups:0xffff0001)
                if hit == nil { footAirFell = true }
            }
            animation.air = footAirFell ? "fall" : climbJump ? "climbJump" : footJumped ? "jump" : footAirTime > 0.35 ? "glide" : nil
            // The original obstacle-jump association supplies .35 of the
            // normal gravity force upward until its actual clip completes.
            if climbJump && !state.grounded {
                motion.upwardAcceleration = 0.35*(character?.world.legacyGravityAcceleration ?? 20)
            }
        } else {
            if footAirTime > 0 && (footJumped || footAirTime > 0.35) {
                animation.land = footAirFell ? (footAirFall > 20 ? "koSkidBack" : "collapse") : locomotion.ratio > 1.5 && locomotion.pushing ? "land" : "fallLand"
                if usesClassicPlayerMovement {
                    animation.originalLandingSprintHeld = running
                    animation.originalLandingBodyModifier = NativeOriginalJumpProfile.initial.modifier
                }
                // The prior task's requested horizontal speed matches the
                // archived landing input; committed speed is already stopped
                // by this tick's grounded collision and is not that input.
                let damage=NativeFallDamage.amount(fastest:footAirFall,horizontal:simd_length(footAirVelocity))
                if damage>0,let onLocalDamage{onLocalDamage(damage,54);if health<=0{animator.die()}}
                else{
                    let nextHealth=NativeFallDamage.health(after:damage,current:health)
                    if nextHealth<health {
                        health=nextHealth;onLocalHealth?(health)
                        if health<=0 {animator.die()}
                    }
                }
            }
            footAirTime = 0;footAirFall = 0;footAirFell = false;footJumped = false;footJumpMinimum = 0
        }
        let originalLaunchSpeed = jumping && usesClassicPlayerMovement ? NativeOriginalJumpProfile.initial.horizontalVelocity(unmodified:animator.originalJumpHorizontalSpeed) : nil
        let frame = animator.update(delta:delta,input:animation);footAnimationFrame = frame
        // The classic landing task emits its contact sound for a moving
        // jump too. The animation owner already emits stationary/collapse
        // events; fill only the successfully started jump-land transition.
        if animation.land == "land",frame.blends.contains(where:{$0.clip=="ped/jump_land" && $0.weight>0}) {
            animator.onStep?("land")
        }
        emitFootWeaponEvents(frame,feet:state.feet)
        var travel = NativeFootLocomotion.worldTravel(frame.travel,heading:locomotion.heading)
        if airborne {
            if jumping {
                let inherited=character?.takeSupportVelocity?(true)
                motion.supportVelocityTransferred=inherited != nil
                let velocity = character?.currentVelocity ?? .zero
                let horizontal = SIMD2(velocity.x, -velocity.z)
                if obstacleJump {
                    footAirVelocity = .zero
                } else if let speed = originalLaunchSpeed, inherited == nil, simd_length_squared(horizontal) >= speed * speed {
                    // The original task squares both speeds. Keep existing
                    // takeoff momentum above the target, including both axes.
                    footAirVelocity = horizontal
                } else {
                    let speed = originalLaunchSpeed ?? (frame.sprintShare > 0 ? 8.5+2.5*frame.sprintShare : 5+3.5*min(1,max(0,locomotion.ratio-1)))
                    footAirVelocity = SIMD2(sin(locomotion.heading),cos(locomotion.heading))*speed+(inherited ?? .zero)
                }
            }else if !state.grounded,let inherited=character?.takeSupportVelocity?(false) {
                motion.supportVelocityTransferred=true
                footAirVelocity += inherited
            }
            if footJumped && !climbJump && state.rising > 0 && footJumpMinimum < 1 {
                let forward = SIMD2(sin(locomotion.heading),cos(locomotion.heading)),along = simd_dot(footAirVelocity,forward)
                if along < 2.5 { footAirVelocity += forward*(2.5-along) }
                if !usesClassicPlayerMovement || along < 2.5 {
                    // Original assistance counts only corrected ticks, in
                    // truncated milliseconds, rather than total jump time.
                    footJumpMinimum += usesClassicPlayerMovement ? floor(delta*1000)/1000:delta
                }
            }
            if !jumping,!state.grounded,let character {
                // The motor resolves vertical motion. Retire the horizontal
                // speed into its surfaces rather than storing it behind a wall.
                for surface in character.collisionSurfaces {
                    let normal=surface.normal
                    let wall=SIMD2(normal.x,-normal.z),size=simd_length_squared(wall)
                    guard size.isFinite,size>1e-12 else{continue}
                    let relative=footAirVelocity-SIMD2(surface.velocity.x,-surface.velocity.z)
                    let inward=simd_dot(relative,wall)
                    if inward<0 {footAirVelocity -= wall*(inward/size)}
                }
            }
            if state.propped { footAirVelocity = .zero }
            motion.airResistanceHorizontalSpeed = nil
            if usesClassicPlayerMovement && motion.verticalOverride == nil && !motion.held {
                // Gravity precedes uniform vector drag in the original.
                // Give both axes the same undamped horizontal speed.
                let speed=simd_length(footAirVelocity)
                let acceleration=(character?.world.legacyGravityAcceleration ?? 20)-motion.upwardAcceleration
                let vertical=(jumping ? motion.jump:state.rising)-acceleration*delta
                motion.airResistanceHorizontalSpeed=speed
                footAirVelocity *= NativeCharacterMotor.airResistance(horizontalSpeed:speed,verticalSpeed:vertical,delta:delta)
            } else {
                let magnitude=sqrt(simd_length_squared(footAirVelocity)+state.rising*state.rising)
                footAirVelocity *= pow(max(0,1-magnitude/8750),50*delta)
            }
            travel = SIMD3(Float(footAirVelocity.x*delta),Float(footAirVelocity.y*delta),0)
        } else if delta > 0 {
            travel += footLocomotion.groundMomentum(delta:delta)
            footAirVelocity = SIMD2(Double(travel.x)/delta,Double(travel.y)/delta)
        }
        motion.displacement = travel
        if let prominent = frame.blends.last(where: { $0.weight > 0.5 && !$0.clip.isEmpty }) {
            ownClip = prominent.clip + "/l/1";ownClipTime = prominent.time
        }
        return motion
    }

    private func emitFootWeaponEvents(_ frame:NativeFootAnimation.Frame,feet:SIMD3<Float>) {
        let weapon=equippedWeapon
        if hasNativeFootMeleeTiming,let melee=activeMeleeDefinition,let animator=footAnimator {
            guard canEmitFootCombatMarker,
                  let blow=melee.blow(swing:animator.swing,aside:animator.aside) else{return}
            let attack=animator.aside=="ground" ? -1:animator.aside=="run" ? 0:animator.swing+1
            for _ in frame.shots {
                guard equippedWeapon==weapon,canEmitFootCombatMarker else{break}
                let event=NativeMeleeEvent(weapon:weapon,attack:attack,aside:animator.aside,feet:feet,heading:actorHeading,
                    range:melee.range,radius:blow.radius,simulationTime:meleeClock)
                _ = onFootMeleeHit?(event)
            }
            return
        }
        guard canEmitFootWeaponShot else{return}
        weaponEventFeet=feet
        defer {weaponEventFeet=nil}
        for left in frame.shots {
            guard equippedWeapon==weapon,combatEligibility().canEmitShot else{break}
            let accepted=onFootWeaponShot?(weapon,left) == true
            if accepted,[37,38,41,42].contains(weapon) {acceptedStreamShot=true}
        }
    }

    func letGoOfLedge() {if climb != nil {pendingClimbDrop=true}}

    private func climbBodyResolver(for body:UInt64)->(()->UInt64?)? {
        if let resolve=groundVehicle?.bodyResolver(for:body){return resolve}
        guard let scene=legacyCollisionWorld,let entity=scene.entityID(forBody:body)else{return nil}
        for (id,handles) in legacyCollisionHandles {
            guard let handle=handles.first(where:{$0.entityID==entity})else{continue}
            return {[weak self,weak scene]in
                guard let self,let scene,self.legacyCollisionWorld === scene,
                      self.legacyCollisionHandles[id]?.contains(handle)==true,
                      scene.colliderIDs(for:handle) != nil else{return nil}
                return scene.bodyID(for:handle.entityID)
            }
        }
        return nil
    }

    private func beginClimb(state:NativeCharacterController.Output,extended:Bool)->Bool {
        guard health>0,climb==nil,!driving,!swimController.on,!personalFlight.on,!personalFlight.worn,
              let library=skeletalLibrary,let animator=footAnimator,let queries=climbQueries,
              let jump=library.duration(of:"ped/climb_jump"),let pull=library.duration(of:"ped/climb_pull"),
              let stand=library.duration(of:"ped/climb_stand"),let vault=library.duration(of:"ped/climb_jump_b"),
              min(jump,pull,stand,vault)>0 else{return false}
        let feet=SIMD3<Double>(SwiftRapierWorld.gtaToRapier(state.feet))
        guard var ledge=queries.find(feet:feet,heading:-Double(actorHeading),extended:extended) else{return false}
        if !extended {ledge.high=ledge.hold.y-feet.y-1>=1.1}
        climb=NativeClimbController(ledge:ledge,feet:feet,durations:.init(jump:jump,pull:pull,stand:stand,vault:vault))
        cancelFootAimForTask()
        climbPhase=nil;pendingClimbPull=false;pendingClimbDrop=false;airGrabTicks=0
        pendingClimbRelease=nil
        let cancelledReload=animator.reloading
        cancelWeaponInput();crouching=false;manualAnimation=false;animator.resetMovementTask()
        if cancelledReload {onReloadTaskCancelled?()}
        footAirTime=0;footAirFall=0;footAirFell=false;footJumped=false;footLaunchRemaining=nil;footAirVelocity = .zero
        return true
    }

    /// The held root is published on both the first and completion tick. Root
    /// animation is visual here and must not be added to heldFeet a second time.
    private func climbingMotion(delta:Double,state:NativeCharacterController.Output,intended:NativeCharacterController.Motion,
                                advance:Bool=true)->NativeCharacterController.Motion? {
        guard let task=climb else{return nil}
        // Equipment ownership survives focus/input cancellation. A granted
        // jetpack must retire the climb even if its queued input pulse cleared.
        let end=advance ? task.step(delta:delta,pull:jumpHeld || pendingClimbPull,drop:pendingClimbDrop || health<=0 || personalFlight.worn):nil
        pendingClimbPull=false;pendingClimbDrop=false
        actorHeading = -Float(task.heading);headingContinuity.external(.climbing)
        if let animator=footAnimator {
            animator.arm(nil)
            if task.part != climbPhase {
                climbPhase=task.part
                switch task.part {
                case .jump:_=animator.act("ped/climb_jump",rooted:true,blend:8)
                case .hang:_=animator.act("ped/climb_idle",loop:true,rooted:true,blend:4)
                case .pull:_=animator.act("ped/climb_pull",rooted:true,cut:true)
                case .edge:_=animator.act("ped/climb_stand",rooted:true,paused:true,blend:4)
                case .stand:_=animator.act("ped/climb_stand",rooted:true,cut:true)
                case .vault:_=animator.act("ped/climb_jump_b",rooted:true,cut:true)
                }
            }
            if let end {
                if end == .top {_=animator.act("ped/climb_stand_finish",cut:true,once:true)}
                else if end == .over {_=animator.act("ped/climb_jump2fall",rooted:true,cut:true,once:true)}
                else {animator.rest()}
            }
            if health<=0,!animator.dead {animator.die()}
            var animation=NativeFootAnimation.Input()
            animation.position=SIMD3<Double>(state.feet);animation.heading=Double(actorHeading)
            footAnimationFrame=animator.update(delta:delta,input:animation)
        }
        var motion=intended;motion.displacement = .zero;motion.jump=0;motion.verticalOverride=nil
        motion.heldFeet=SwiftRapierWorld.rapierToGTA(SIMD3<Float>(task.feet))
        if let end {
            climb=nil;climbPhase=nil
            pendingClimbRelease=task.releaseVelocity
            footAirTime=end == .over ? 0.35:0;footAirFall=0;footAirFell=false;footJumped=false;footJumpMinimum=0;footLaunchRemaining=nil
            footAirVelocity=task.releaseVelocity.map{SIMD2($0.x,-$0.z)} ?? .zero
        }
        return motion
    }

    private func swimmingLedge(feet: SIMD3<Double>,heading: Double,surface: Double) -> SIMD3<Double>? {
        guard let character else { return nil }
        let forward = SIMD3<Float>(Float(-sin(heading)),0,Float(-cos(heading)))
        var wall: Float?
        for offset in [0.15,0.7,-0.4] {
            wall = character.world.queryRay(origin:SIMD3(Float(feet.x),Float(surface+offset),Float(feet.z)),
                direction:forward,distance:1.3,groups:0xffff0001)?.distance
            if wall != nil { break }
        }
        guard let wall else { return nil }
        var top = SIMD3<Float>(Float(feet.x),Float(surface+2),Float(feet.z))+forward*(wall+0.55)
        guard let down = character.world.queryRay(origin:top,direction:SIMD3(0,-1,0),distance:2.5,groups:0xffff0001),
              down.distance >= 0.05 else { return nil }
        top.y -= down.distance
        let value = SIMD3<Double>(top)
        return character.motor.fits(value) ? value : nil
    }

    func performFistAttack() {
        _ = requestFootMeleeAttack()
    }

    func firePistol() {
        fireWeapon(clip: "colt45_fire", duration: 0.73)
    }

    func fireWeapon(clip: String, duration: Float) {
        guard climb==nil else{return}
        manualAnimation = false
        // Native reloads retain the locomotion-owned facing; legacy fallback
        // fire still explicitly adopts its requested facing in both caches.
        if !clip.lowercased().contains("load") {
            actorHeading = heading
            headingContinuity.reset(facing:Double(actorHeading),locomotion:footLocomotion)
        }
        actionClip = clip
        actionTimeRemaining = duration
        pedestrian.perform(clip, duration: Double(duration))
        if let animator = footAnimator {
            animator.arm(activeFootWeaponProfile)
            if clip.lowercased().contains("load") { _ = animator.beginReload();footReloadRequested = true }
            else { _ = animator.fire(held:false) }
        }
    }

    func clearLegacyActorTasks() {
        guard health > 0, !driving else { return }
        let hadReload = footReloadRequested || footReloadWasActive || footAnimator?.reloading == true
        cancelGameplayInput()
        cancelReloadAnimation()
        if hadReload { onReloadTaskCancelled?() }
        clearAction(cut: true)
    }

    func clearAction(cut: Bool = false) {
        guard climb==nil else{return}
        actionTimeRemaining = 0; pedestrian.clearAction();footAnimator?.rest(cut: cut);manualAnimation = false
    }
    var animationClips: [String] { skeletalLibrary?.clipNames ?? [] }
    func playAnimation(_ name: String, looping: Bool) {
        guard !driving,climb==nil, health > 0, let library = skeletalLibrary, library.contains(name) else { return }
        manualAnimation = true
        manualAnimationSerial = (manualAnimationSerial+1)%10
        let wire = name + (looping ? "/l/" : "/o/") + String(manualAnimationSerial)
        pedestrian.perform(wire, duration: looping ? 600 : (library.duration(of: name) ?? 1))
        _ = footAnimator?.act(name,loop:looping,once:!looping,tag:wire)
    }

    func hasClearShot(from start: SIMD3<Float>, to finish: SIMD3<Float>) -> Bool {
        hasClearShot(from: start, to: finish, excluding: [])
    }

    private func hasClearShot(from start: SIMD3<Float>, to finish: SIMD3<Float>, excluding hull: Set<UInt64>) -> Bool {
        guard let vehicle=groundVehicle else { return false }
        var excluded=driving ? vehicle.chassisColliders:Set<UInt64>()
        excluded.formUnion(hull)
        // Candidate geometry owns actor hits; this query checks intervening
        // world/vehicle cover. An NPC must not occlude its own torso endpoint.
        excluded.formUnion(ambientBodies?.colliders ?? [])
        if let queries=character?.queries { excluded.formUnion([queries.walker,queries.probe]) }
        let offset=finish-start,distance=simd_length(offset)
        guard distance.isFinite,distance>0.0001 else{return false}
        switch worldRay(from:start,direction:offset/distance,distance:distance,groups:0xffff0083,excluding:excluded) {
        case .clear:return true
        case .hit(let hit):return hit.distance>=distance
        case .unavailable:return false
        }
    }

    private func cameraRay(from origin:SIMD3<Float>,direction:SIMD3<Float>,distance:Float,originalVehiclePolicy:Bool,
                           nativeFootPolicy:Bool=false,radius:Float=0)->Float? {
        // Physics owns the car before the rider reaches its seat. The camera
        // still follows that rider, so the newly owned hull must remain solid.
        // Normal foot views include parked/ambient membership0x80 and the
        // original owned chassis membership0x04, which replaces it on boarding.
        // The explicit legacy adapter keeps its existing policy by default.
        let groups: UInt32 = nativeFootPolicy ? 0xffff0085 : self.driving && !self.isPassenger ? 0xffff0083 : 0xffff0001
        var excluded = self.driving && !nativeFootPolicy ? self.groundVehicle?.chassisColliders ?? [] : Set<UInt64>()
        if self.isPassenger,!nativeFootPolicy,let id=self.currentVehicleID{excluded.formUnion(self.groundVehicle?.otherVehicleColliders(id:id) ?? [])}
        let ownExcludedCount=excluded.count
        let dynamicOthers=originalVehiclePolicy ? self.groundVehicle?.cameraExcludedOtherColliders ?? []:[]
        excluded.formUnion(dynamicOthers)
        if let queries=self.character?.queries {excluded.formUnion([queries.walker,queries.probe])}
        let legacyExcluded=self.legacyCollisionWorld?.cameraExcludedColliderIDs ?? []
        excluded.formUnion(legacyExcluded)
        var exactHit:SwiftRapierWorld.Hit?
        let observing=self.passiveCameraTrace != nil || (self.recordIsolatedDrawing && self.driving && self.boardingInProgress)
        let observer:((SwiftRapierWorld.Hit)->Void)?=observing ? {exactHit=$0}:nil
        let result=self.worldRay(from:origin,direction:direction,distance:distance,groups:groups,excluding:excluded,radius:radius,onHit:observer)
        if observing {
            func array(_ v:SIMD3<Float>)->[Float]{[v.x,v.y,v.z]}
            var record=NativePassiveCameraTrace.Ray(origin:array(origin),direction:array(direction),requestedDistance:distance,
                groups:groups,vehiclePolicyApplied:originalVehiclePolicy,result:"clear",excludedDynamicOtherCount:dynamicOthers.count,excludedLegacyCount:legacyExcluded.count,
                excludedOwnCount:ownExcludedCount,excludedDynamicOtherSample:Array(dynamicOthers.sorted().prefix(32)))
            record.radius=radius>0 ? radius:nil
            switch result {
            case .hit(let hit):record.result="hit";record.resultDistance=hit.distance
            case .unavailable(let distance):record.result="unavailable";record.resultDistance=distance
            case .clear:break
            }
            if let hit=exactHit {
                record.collider=hit.collider;record.body=hit.body;record.nativeMaterial=hit.material
                record.point=array(SwiftRapierWorld.rapierToGTA(hit.point));record.normal=array(SwiftRapierWorld.rapierToGTA(hit.normal))
                let other=self.groundVehicle?.otherColliders.contains(hit.collider) ?? false
                record.originalOtherMember=other
                // The proven native-other owner is vehicles only. Its
                // material63 assignment is not original S-map membership.
                record.originalMaterialMember=other ? false:nil
                record.legacyObject=self.legacyCollisionWorld?.metadata(collider:hit.collider) != nil
                if let body=hit.body {
                    switch self.groundVehicle?.world.bodyKind(body) {
                    case .fixed?:record.bodyKind="fixed"
                    case .dynamic?:record.bodyKind="dynamic"
                    case .kinematicPosition?:record.bodyKind="kinematic-position"
                    case .kinematicVelocity?:record.bodyKind="kinematic-velocity"
                    case nil:record.bodyKind="unknown"
                    }
                }else{record.bodyKind="unparented"}
            }
            self.passiveCameraRay=record
        }
        switch result {
        case .hit(let hit):return hit.distance
        case .unavailable(let at):return at
        case .clear:return nil
        }
    }

    /// Warm the existing bounded physics-cell owner while the scope is up.
    /// Fire still checks actual coverage; requesting a cell never makes it solid.
    private func prefetchScopedShotCoverage() {
        guard !usesInstalledGameplay,!driving,legacyCameraSample?.active != true,equippedWeapon==34,
              let frame=gameCameraFrame,frame.hidesPlayer,
              let length=NativeLocalShots.scopedRange(camera:SIMD3<Double>(frame.aimSource ?? frame.source),feet:SIMD3<Double>(shotFeet))else{return}
        let forward=frame.target-frame.source,magnitude=simd_length(forward),distance=Float(length)
        guard magnitude.isFinite,magnitude>0.0001,distance.isFinite,distance>0 else{return}
        let origin=frame.aimSource ?? frame.source
        guard let coverage=NativeWorldRay.coverage(from:origin,to:origin+forward/magnitude*distance,
                                                  interior:isInterior,loaded:{_ in true})else{return}
        let now=ProcessInfo.processInfo.systemUptime
        collisionRequests.request(coverage.cells,now:now,visible:activeDetails)
        desiredPhysicsCells=collisionRequests.retained(now:now,visible:activeDetails)
        for name in desiredPhysicsCells {loadCollision(name:name)}
        loadWorldSharpIfNeeded()
    }

    private func worldRay(from origin:SIMD3<Float>,direction:SIMD3<Float>,distance:Float,
                          groups:UInt32,excluding:Set<UInt64>=[],radius:Float=0,onHit:((SwiftRapierWorld.Hit)->Void)?=nil) -> NativeWorldRay.Result {
        guard let vehicle=groundVehicle else{return .unavailable(0)}
        let magnitude=simd_length(direction)
        guard magnitude.isFinite,magnitude>0.0001,distance.isFinite,distance>0,radius.isFinite,radius>=0 else{return .unavailable(0)}
        let unit=direction/magnitude
        if let section = installedSectionCollision {
            let available = section.residentCoveredDistance(from: origin, direction: unit, distance: distance, radius:radius)
            var ignored = excluding
            if let queries = character?.queries { ignored.formUnion([queries.walker,queries.probe]) }
            if available>0,radius>0,let hit=vehicle.world.castBall(origin:SwiftRapierWorld.gtaToRapier(origin),
                direction:SwiftRapierWorld.gtaToRapier(unit),radius:radius,distance:available,groups:groups,excludingColliders:ignored) {
                return .hit(.init(distance:hit.distance,normal:SwiftRapierWorld.rapierToGTA(hit.normal)))
            }
            if available > 0,radius==0,let hit = vehicle.world.raycast(origin: SwiftRapierWorld.gtaToRapier(origin),
                direction: SwiftRapierWorld.gtaToRapier(unit), distance: available, excludingColliders: ignored, groups: groups) {
                onHit?(hit)
                return .hit(.init(distance: hit.distance, normal: SwiftRapierWorld.rapierToGTA(hit.normal)))
            }
            return available < distance ? .unavailable(available) : .clear
        }
        if let coverage=NativeWorldRay.coverage(from:origin,to:origin+unit*distance,interior:isInterior,radius:radius,loaded:{_ in true}) {
            collisionRequests.request(coverage.cells,now:ProcessInfo.processInfo.systemUptime,visible:activeDetails)
            desiredPhysicsCells=collisionRequests.retained(now:ProcessInfo.processInfo.systemUptime,visible:activeDetails)
            for name in desiredPhysicsCells {loadCollision(name:name)}
        loadWorldSharpIfNeeded()
        }
        var excluded=excluding
        if let queries=character?.queries {excluded.formUnion([queries.walker,queries.probe])}
        return NativeWorldRay.query(from:origin,direction:unit,distance:distance,interior:isInterior,radius:radius,loaded:vehicle.isCellLoaded) { start,way,limit in
            if radius>0 {
                return vehicle.world.castBall(origin:SwiftRapierWorld.gtaToRapier(start),direction:SwiftRapierWorld.gtaToRapier(way),
                    radius:radius,distance:limit,groups:groups,excludingColliders:excluded).map {
                        .init(distance:$0.distance,normal:SwiftRapierWorld.rapierToGTA($0.normal))
                    }
            }
            return vehicle.world.raycast(origin:SwiftRapierWorld.gtaToRapier(start),direction:SwiftRapierWorld.gtaToRapier(way),
                distance:limit,excludingColliders:excluded,groups:groups).map {
                    onHit?($0)
                    return .init(distance:$0.distance,normal:SwiftRapierWorld.rapierToGTA($0.normal))
                }
        }
    }

    func predictedVehicle(_ vehicle:RemoteVehicle)->RemoteVehicle {
        applying(groundVehicle?.otherVehicle(vehicle.id),to:vehicle)
    }
    private func applying(_ snapshot:NativeOtherVehicles.Snapshot?,to original:RemoteVehicle)->RemoteVehicle {
        guard let snapshot else{return original}
        var vehicle=original
        vehicle.position=snapshot.position;vehicle.heading=snapshot.heading;vehicle.pitch=snapshot.pitch;vehicle.roll=snapshot.roll
        vehicle.health=snapshot.health;vehicle.damage=snapshot.damage;vehicle.work=snapshot.work
        return vehicle
    }
    private func ownVehicleDrawContext(name:String,code:String)->VehicleDrawContext {
        var input=NativeVehicleRig.Input()
        input.work=groundVehicle?.workingRenderValue ?? 0
        input.steering = -(groundVehicle?.output?.steering ?? 0)
        input.rearSteering = -(groundVehicle?.output?.rearSteering ?? 0)
        let angles=ownVehicleWheelClocks
        input.frontSpin=angles.first ?? 0
        input.rearSpin=angles.count>1 ? angles[1]:0
        input.offsets=[Double](repeating:0,count:4)
        var wheelOffsets:[Int:Double]=[:]
        for wheel in nativeVehicleWheels {
            if input.offsets.indices.contains(wheel.index){input.offsets[wheel.index]=wheel.offset}
            if wheelOffsets[wheel.index]==nil{wheelOffsets[wheel.index]=wheel.offset}
        }
        input.drop=nativeBikeDrop.map(Double.init);input.lean=Double(nativeBikeLean);input.crank=Double(nativeBicycleCrank)
        input.rotor=Double(nativeRotorTurning);input.gearUp=nativeLandingGearUp;input.nozzle=Double(nativeAircraftNozzle ?? 5000)
        let damage=groundVehicle?.damageController?.state
        if let damage {
            input.looks=damage.looks;input.tyres=damage.wheels;input.brokenLights=damage.lights
            input.doorAngles=damage.doors.map(\.angle);input.doorAxes=damage.doors.map(\.axis)
            input.scorched=damage.wrecked;input.lights=vehicleLights && !damage.wrecked
        }else{input.lights=vehicleLights}
        input.braking=(groundVehicle?.output?.brake ?? 0)>0
        let own=OwnVehicleDrawSnapshot(input:input,doors:damage?.doors,wheelOffsets:wheelOffsets,wheelAngles:nativeVehicleWheelAngles,
            speed:drivingSpeed,steering:groundVehicle?.output?.steering ?? 0,rearSteering:groundVehicle?.output?.rearSteering ?? 0,
            fallbackSteering:steeringInput,wheelPhaseOwned:groundVehicle?.active == true || pendingVehicleSnapshot != nil,
            collisionLightingSamples:groundVehicle?.collisionLightingSamples ?? [])
        // The existing own fallback uses the base model matrix; the physical
        // transform, when available, already includes its roll and origin.
        let identity=Self.remoteDriverRenderKey(playerID:name,vehicleID:currentVehicleID)
        return .init(source:.own(own),token:"own:\(identity):\(name)",appearanceCode:code,
            roll:0,origin:0,exactTransform:nativeVehicleTransform,heldDoorID:currentVehicleID ?? "own")
    }
    private func remoteVehicleDrawContext(name:String,player:RemotePlayer)->VehicleDrawContext {
        .init(source:.remote(player),token:"remote:\(Self.remoteDriverRenderKey(playerID:player.id,vehicleID:player.vehicleID)):\(name)",
            appearanceCode:player.code,roll:player.roll,origin:vehicleModelOrigin(player.code),exactTransform:nil,heldDoorID:player.vehicleID)
    }
    private func parkedVehicleDrawContext(name:String,vehicle:RemoteVehicle)->VehicleDrawContext {
        let frame=groundVehicle?.otherVehicle(vehicle.id)
        let physical=frame.map{ParkedVehicleDrawSnapshot(work:Double($0.work),rotor:$0.rotor,gearUp:$0.gearUp,dynamic:$0.dynamic,
            frontSpin:$0.frontSpin,rearSpin:$0.rearSpin,offsets:$0.offsets,collisionLightingSamples:$0.collisionLightingSamples)}
        let identity=Self.remoteDriverRenderKey(playerID:name,vehicleID:vehicle.id)
        return .init(source:.parked(vehicle,physical),token:"remote:\(identity):\(name)",appearanceCode:vehicle.code,
            roll:vehicle.roll,origin:vehicleModelOrigin(vehicle.code),exactTransform:frame?.transform,heldDoorID:vehicle.id)
    }
    private func carriageVehicleDrawContext(name:String,model:String,transform:simd_float4x4,identity:String?,own:Bool,index:Int)->VehicleDrawContext {
        let parent=Self.remoteDriverRenderKey(playerID:name,vehicleID:identity)
        let token="carriage:\(own ? "own":"remote"):\(parent):\(index):\(name)"
        // Preserve the existing carriage spin timing while isolating each
        // layout's identity and exact transform. This is not a train retune.
        return .init(source:.carriage(speed:drivingSpeed),token:token,appearanceCode:model,
            roll:0,origin:0,exactTransform:transform,heldDoorID:nil)
    }
    private static func vehicleDrawTransform(_ base:simd_float4x4,context:VehicleDrawContext?)->simd_float4x4 {
        guard let context else{return base}
        if let exact=context.exactTransform{return exact}
        if context.roll==0 && context.origin==0{return base}
        return base*Self.rotationY(context.roll)*Self.translation(SIMD3(0,0,context.origin))
    }
    private static func legacyVehicleWheel(index:Int,front:Bool,context:VehicleDrawContext?,time:Float)->(offset:Float,spin:Float,turn:Float) {
        guard let context,let own=context.own else{return (0,0,0)}
        if context.exactTransform != nil {
            let spin=own.wheelAngles.indices.contains(index) ? own.wheelAngles[index]:0
            return (Float(own.wheelOffsets[index] ?? 0),spin,Float(front ? own.steering:own.rearSteering))
        }
        let spin=own.wheelPhaseOwned && own.wheelAngles.indices.contains(index) ? own.wheelAngles[index]:time*own.speed/0.35
        return (0,spin,front && own.speed != 0 ? own.fallbackSteering*0.45:0)
    }
    /// The same frame is used by the shared vehicle and every attached rider.
    /// Passenger walking reports never become a second vehicle transform.
    private func sharedVehicleFrame(id:String)->SharedVehicleFrame? {
        if driving,!isPassenger,currentVehicleID==id,let vehicle=remoteVehicles.first(where:{$0.id==id}) {
            var value=vehicle;value.position=vehicleWirePosition;value.heading=heading;value.pitch=vehiclePitch;value.roll=vehicleRoll
            let matrix=nativeVehicleTransform ?? (Self.translation(camera)*Self.rotationZ(-heading)*Self.rotationX(vehiclePitch)*Self.rotationY(vehicleRoll))
            return .init(vehicle:value,transform:matrix,speed:drivingSpeed,velocity:currentWireVelocity,angularVelocity:currentWireAngularVelocity)
        }
        if let driver=remotePlayers.first(where:{$0.vehicleID==id}),
           let vehicle=RemoteVehicle(row:[id,driver.name,driver.code,driver.position.x,driver.position.y,driver.position.z,-driver.heading,driver.pitch,-driver.roll,driver.vehicleHealth,driver.vehicleDamage]) {
            let matrix=Self.translation(driver.position)*Self.rotationZ(-driver.heading)*Self.rotationX(driver.pitch)*Self.rotationY(driver.roll)*Self.translation(SIMD3(0,0,vehicleModelOrigin(driver.code)))
            return .init(vehicle:vehicle,transform:matrix,speed:driver.speed,velocity:driver.velocity,angularVelocity:driver.angularVelocity)
        }
        guard let source=remoteVehicles.first(where:{$0.id==id})else{return nil}
        let vehicle=predictedVehicle(source),matrix=groundVehicle?.otherVehicle(id)?.transform ??
            (Self.translation(vehicle.position)*Self.rotationZ(-vehicle.heading)*Self.rotationX(vehicle.pitch)*Self.rotationY(vehicle.roll)*Self.translation(SIMD3(0,0,vehicleModelOrigin(vehicle.code))))
        var velocity=SIMD3<Float>.zero,spin=SIMD3<Float>.zero
        if let ground=groundVehicle,let collider=ground.otherVehicleColliders(id:id).sorted().first,
           let body=ground.world.colliderInfo(collider)?.body,let state=ground.world.bodyState(body) {
            velocity=SwiftRapierWorld.rapierToGTA(state.linearVelocity)
            spin=SwiftRapierWorld.rapierToGTA(state.angularVelocity)
        }
        let forward=SIMD3(matrix.columns.1.x,matrix.columns.1.y,matrix.columns.1.z)
        return .init(vehicle:vehicle,transform:matrix,speed:simd_dot(velocity,forward),velocity:velocity,angularVelocity:spin)
    }

    private func receiveRegisteredTrafficDrivers() {
        let now=riderMonotonicNow()
        var visible=Set<String>()
        for car in remoteVehicles {
            guard car.trafficSourceID != nil else{continue}
            visible.insert(car.id)
            if let prior=registeredTrafficDrivers[car.id],prior.car != car.code {
                registeredTrafficDrivers.removeValue(forKey:car.id)
            }
            guard let seat=car.trafficDriver else{
                if let prior=registeredTrafficDrivers[car.id],prior.pullTime==nil || prior.finishedAt.map({now-$0>5})==true {
                    registeredTrafficDrivers.removeValue(forKey:car.id)
                }
                continue
            }
            var driver=registeredTrafficDrivers[car.id]
            if driver?.skin != seat.skin || seat.action==0 || seat.action==50 {
                driver = .init(car:car.code,skin:seat.skin,action:seat.action,wasDead:seat.action==50)
            }
            guard var driver else{continue}
            if seat.action==40 || seat.action==41,driver.pullTime==nil {
                driver.pullTime=now
                let model=String(car.code.split(separator:".").first ?? "")
                driver.doorOpen=Self.sharedDoorOpen(riderDefinitions?.models[model]?.seats.first?.door,damage:car.damage)
                driver.frozen=sharedVehicleFrame(id:car.id)?.transform
            }
            driver.action=seat.action
            registeredTrafficDrivers[car.id]=driver
        }
        registeredTrafficDrivers=registeredTrafficDrivers.filter{visible.contains($0.key)}
    }

    private func registeredTrafficPose(id:String,driver:RegisteredTrafficDriver,time:Double,atEnd:Bool=false)
        ->(name:String,transform:simd_float4x4,pose:NativeSkeletalActor.Pose,clip:String)? {
        guard let body=driver.frozen ?? sharedVehicleFrame(id:id)?.transform,
              simd_distance(SIMD3(body.columns.3.x,body.columns.3.y,body.columns.3.z),camera)<remoteDrawDistance,
              let name=pedModels[String(driver.skin)],let library=skeletalLibrary,
              let definition=riderDefinitions?.models[String(driver.car.split(separator:".").first ?? "")],
              let seat=definition.seats.first,let at=seat.position else{return nil}
        let right=seat.side>0
        guard let sitting=definition.clips[driver.wasDead ? (right ? "deadRight":"deadLeft"):"sit"]?.replacingOccurrences(of:":",with:"/"),
              let duration=library.duration(of:sitting) else{return nil}
        loadActor(name)
        guard let actor=skeletalActors[name] else{return nil}
        let seated=actor.riderPose(frame:.init(base:sitting,time:driver.wasDead ? duration:0),library:library,
            figurePosition:at,figureTurn:Float(seat.turn ?? 0))
        guard let start=driver.pullTime else{return (name,body,seated,sitting)}
        guard let ejection=NativeRiderDefinitions.DriverEjection(definition:definition,side:driver.action==41 ? 1:-1,
            doorOpen:driver.doorOpen,duration:library.duration(of:),root:{library.rootPosition($0,at:$1)}) else{return nil}
        let elapsed=atEnd ? ejection.opening+ejection.length:max(0,time-start)
        guard elapsed<=ejection.opening+ejection.length else{
            registeredTrafficDrivers[id]?.finished=true
            registeredTrafficDrivers[id]?.finishedAt=time
            return nil
        }
        guard let sample=ejection.sample(at:elapsed) else{return (name,body,seated,sitting)}
        let pulled=actor.riderPose(frame:.init(base:ejection.clip,time:sample.time),library:library,
            figurePosition:sample.anchor,previous:sample.blend<1 ? seated:nil,transition:sample.blend)
        return (name,body,pulled,ejection.clip)
    }
    /// Seated passengers draw at their vehicle, even when the latest personal
    /// position is still at the boarding point. Demand the same skin there.
    private func visibleCharacterPosition(_ presented: RemotePlayer) -> SIMD3<Float>? {
        guard let vehicle = presented.ridingVehicleID else { return presented.position }
        return sharedVehicleFrame(id: vehicle)?.vehicle.position
    }

    private func stoppedTrafficDriver(_ id: String, _ driver: InstalledTrafficDriver) -> NativeOtherVehicles.Snapshot? {
        guard driver.exitSide == nil, driver.playback?.inside == true,
              vehicleType(model: driver.vehicleModel) == "car",
              let hull = groundVehicle?.otherVehicle(id),
              hull.health >= 250, hull.burning != true,
              hull.transform.columns.2.z > 0.75, simd_length(hull.velocity) < 1 else { return nil }
        return hull
    }

    private func ambientTrafficModel(_ frame: NativeAmbientTrafficScene.Frame) -> simd_float4x4 {
        Self.translation(SIMD3<Float>(frame.body.position)) * Self.rotationZ(Float(-frame.body.heading)) *
            Self.rotationX(Float(frame.body.pitch)) * Self.translation(SIMD3(0, 0, vehicleModelOrigin(frame.code)))
    }

    var stoppedAmbientTrafficForEntry: NativeAmbientTrafficScene.Frame? {
        guard installedOffline, installedGameplayArea == 0, !driving, character?.state.grounded == true,
              let ambientTrafficBodies else { return nil }
        return presentedAmbientTraffic.filter { frame in
            let model = String(frame.identity.model)
            return frame.driverSkin != nil && (frame.crewCount ?? 1) == 1 && frame.deadSeats == 0 &&
                frame.health >= 250 && simd_length(frame.velocity) < 0.35 &&
                abs(frame.body.pitch) < 0.5 && simd_distance_squared(SIMD3<Float>(frame.body.position), position) < 16 &&
                vehicleType(model: model) == "car" &&
                !ambientTrafficBodies.colliderIDs(id: frame.identity.id, generation: frame.generation).isEmpty
        }.min {
            simd_distance_squared(SIMD3<Float>($0.body.position), position) <
                simd_distance_squared(SIMD3<Float>($1.body.position), position)
        }
    }

    func promoteStoppedTrafficForEntry(_ frame: NativeAmbientTrafficScene.Frame) -> RemoteVehicle? {
        guard let current = stoppedAmbientTrafficForEntry, current.identity.id == frame.identity.id,
              current.generation == frame.generation, let model = riderDefinitions?.models[String(current.identity.model)],
              let library = skeletalLibrary, let playback = NativeRiderPlayback(definition: model, library: library),
              let skin = current.driverSkin, let name = pedModels[String(skin)], installedActors[name] != nil else { return nil }
        let transform = ambientTrafficModel(current)
        playback.sit()
        guard let access = playback.driverArrestAccess(model: transform),
              playerCanReachDriverDoor(access, transform: transform, colliders: ambientTrafficBodies?.colliderIDs(
                  id: current.identity.id, generation: current.generation) ?? []) else { return nil }
        // A stopped car can acquire a physics owner without damage. If its
        // landing is blocked, the original driver keeps the existing road route.
        guard let id = displaceInstalledTraffic(current, transition: .stoppedForEntry),
              let driver = installedTrafficDrivers[id] else { return nil }
        driver.playback = playback
        return remoteVehicles.first { $0.id == id }
    }

    private func playerCanReachDriverDoor(_ access: (feet: SIMD3<Float>, side: Int),
                                          transform: simd_float4x4, colliders: Set<UInt64>) -> Bool {
        let approach = transform.inverse * SIMD4(position, 1)
        return approach.x * Float(access.side) > 0 && simd_distance(position, access.feet) < 1.8 &&
            crawlExitPathClear(from: position, to: access.feet, excluding: colliders)
    }

    func prepareOfflineDriverEntry(_ source: RemoteVehicle) -> Bool {
        guard installedOffline, let driver = installedTrafficDrivers[source.id] else { return true }
        guard character?.state.grounded == true,
              let hull = stoppedTrafficDriver(source.id, driver),
              let playback = driver.playback, let access = playback.driverArrestAccess(model: hull.transform),
              let definition = riderDefinitions?.models[driver.vehicleModel], let seat = definition.seats.first,
              let seatPosition = seat.position, let library = skeletalLibrary,
              let name = pedModels[String(driver.skin)], let civilianLibrary = installedActors[name]?.source.library,
              let civilians = installedCivilianPopulation, let section = installedSectionCollision else { return false }
        let colliders = groundVehicle?.shotVehicleColliders(id: source.id) ?? []
        guard playerCanReachDriverDoor(access, transform: hull.transform, colliders: colliders),
              let ejection = NativeRiderDefinitions.DriverEjection(definition: definition, side: access.side,
                  doorOpen: Self.sharedDoorOpen(seat.door, damage: hull.damage), duration: library.duration(of:), root: library.rootPosition(_:at:)),
              civilianLibrary.duration(of: ejection.clip) != nil,
              let sample = ejection.sample(at: ejection.opening + ejection.length) else { return false }
        let end = sample.anchor + SIMD3<Float>(library.rootPosition(ejection.clip, at: sample.time))
        let target = hull.transform * SIMD4(end, 1)
        let traffic = (id: source.id, model: driver.vehicleModel, seat: SIMD3<Double>(seatPosition), side: access.side)
        guard case .ready(let feet?) = resolveVehicleExit(wanted: SIMD3(target.x, target.y, target.z),
                  requireClearance: true, occupiedDoorOnly: true, traffic: traffic),
              let landing = supportedCrawlLanding(feet),
              simd_distance(landing, access.feet) < 2.5,
              crawlExitPathClear(from: access.feet, to: landing, excluding: colliders) else { return false }
        let height = (hull.transform * SIMD4(sample.anchor.x, sample.anchor.y, -Float(definition.origin), 1)).z
        let adjustment = landing - SIMD3(target.x, target.y, height)
        var excluded = (groundVehicle?.otherColliders ?? []).union(ambientTrafficBodies?.colliders ?? [])
        if let queries = character?.queries { excluded.formUnion([queries.walker, queries.probe]) }
        guard civilians.canAdoptPulledDriver(model: driver.skin, feet: SIMD3<Double>(landing),
                    heading: Double(hull.heading), at: installedPopulationSeconds, ground: {
                        section.support(near: SIMD3<Float>($0), above: 1, below: 1.5, excluding: excluded).map { SIMD3<Double>($0) }
                    }) else { return false }
        driver.exitSide = access.side
        driver.pullout = .init(animation: ejection, time: installedPopulationSeconds, transform: hull.transform,
                               landing: landing, landingAdjustment: adjustment, heading: hull.heading, danger: SIMD3<Double>(position))
        groundVehicle?.others.releaseOfflineDriver(id: source.id)
        return true
    }

    func registeredVehicleReadyForEntry(_ vehicle:RemoteVehicle, serverDriver: Bool = false)->Bool {
        if installedOffline, let driver = installedTrafficDrivers[vehicle.id],
           stoppedTrafficDriver(vehicle.id, driver) == nil { return false }
        let model=String(vehicle.code.split(separator:".").first ?? "")
        if let section = installedSection {
            guard let definition = section.roadCars[model]?.physics,
                  groundVehicle?.supports(model) == true else { return false }
            let remoteControlled = Int(model).map(NativeOriginalCarPhysics.isRemoteControlled) == true
            guard remoteControlled ? serverDriver : riderDefinitions?.models[model] != nil else { return false }
            return installedRideHasCoverage(at: vehicle.position, kind: definition.configuration.kind)
        }
        guard let name=vehicleModels[model]else{return false}
        loadActor(name)
        guard vehicleRigs[name] != nil,vehicleRigMeshes[name] != nil,
              let rider=riderDefinitions?.models[model],rider.seats.first?.position != nil else{return false}
        return groundVehicle?.supports(model)==true
    }
    func availablePassengerSeat(vehicle:RemoteVehicle)->Int? {
        let model=String(vehicle.code.split(separator:".").first ?? "")
        guard let definition=riderDefinitions?.models[model],definition.seats.count>1 else{return nil}
        let taken=Set(remotePlayers.filter{$0.ridingVehicleID==vehicle.id}.map(\.ridingSeat))
        return (1..<min(16,definition.seats.count)).first{definition.seats[$0].position != nil && !taken.contains($0)}
    }
    /// The original entry-root endpoint locates the door, independently of
    /// seat acquisition. Keep the player in the normal walking motor until
    /// it reaches this supported point; moving the car root is not walking.
    func vehicleEntryDoor(_ vehicle:RemoteVehicle,seat:Int,side preferredSide:Int? = nil)->NativeVehicleDoorApproach.Door? {
        let model=String(vehicle.code.split(separator:".").first ?? "")
        guard usesInstalledGameplay,!driving,installedWalkGrounded,!swimming,!wearingJetpack,!isClimbing,
              let definition=riderDefinitions?.models[model],definition.afloat != true,
              definition.seats.indices.contains(seat),let library=skeletalLibrary,
              let configuration=NativeRiderPlayback.configuration(definition,seat:seat),
              let collision=installedSectionCollision,let physics=installedSection?.roadCars[model]?.physics,
              let character else{return nil}
        let car=sharedVehicleFrame(id:vehicle.id)?.transform ??
            (Self.translation(vehicle.position)*Self.rotationZ(-vehicle.heading)*Self.rotationX(vehicle.pitch)*Self.rotationY(vehicle.roll)*Self.translation(SIMD3(0,0,Float(definition.origin))))
        let from=car.inverse*SIMD4(camera,1)
        let occupied=installedTrafficDrivers[vehicle.id] != nil || vehicle.trafficDriver != nil
        let side=preferredSide ?? (seat==0 && !occupied ? (from.x<0 ? -1:1):configuration.seats[seat].side)
        let selectedSide=side==0 ? (from.x<0 ? -1:1):side
        let planner=NativeBoardingAnimation(duration:library.duration(of:),root:library.rootPosition(_:at:))
        guard [-1,1].contains(selectedSide),let local=planner.beside(configuration,side:selectedSide),car.columns.2.z>0.75 else{return nil}
        let point=car*SIMD4(SIMD3<Float>(local),1)
        guard let feet=collision.support(near:SIMD3(point.x,point.y,point.z),above:0.5,below:1,
            excluding:[character.queries.walker,character.queries.probe]) else{return nil}
        let low=SIMD2(physics.bounds.minimum.x,physics.bounds.minimum.y),high=SIMD2(physics.bounds.maximum.x,physics.bounds.maximum.y)
        let stage=NativeVehicleDoorRoute.staging(door:SIMD2(Float(local.x),Float(local.y)),side:selectedSide,minimum:low,maximum:high)
        guard let waypoint=NativeVehicleDoorRoute.waypoint(from:SIMD2(from.x,from.y),to:stage,minimum:low,maximum:high) else{return nil}
        func support(_ local:SIMD2<Float>)->SIMD3<Float>? {
            let point=car*SIMD4(local.x,local.y,-Float(definition.origin),1)
            return collision.support(near:SIMD3(point.x,point.y,point.z),above:0.75,below:1.5,
                excluding:[character.queries.walker,character.queries.probe])
        }
        guard let staged=support(stage),let next=support(waypoint) else{return nil}
        return .init(feet:feet,side:selectedSide,staging:staged,waypoint:next)
    }
    private static func sharedDoorOpen(_ part:Int?,damage:String)->Bool {
        guard let part,let state=NativeVehicleDamage.decode(damage),state.open.indices.contains(part)else{return false}
        return state.open[part]
    }
    @discardableResult func enterPassenger(_ source:RemoteVehicle,seat:Int,kind:String,serverPlacement:Bool=false)->Bool {
        let model=String(source.code.split(separator:".").first ?? "")
        guard seat>0,let definition=riderDefinitions?.models[model],definition.seats.indices.contains(seat),definition.seats[seat].position != nil else{return false}
        guard !driving else{return false}
        rememberFootEntryPose(allow:!serverPlacement)
        pullingTrafficDriver=false
        pendingVehicleSnapshot=nil;entryFlightKit=nil;pendingLegacyVehicleMotion=nil
        ownCameraVisibility.reset();personalFlight.stop();swimController.stop();swimming=false;underwater=false
        particleEffects?.endTreading()
        climb=nil;climbPhase=nil;pendingClimbPull=false;pendingClimbDrop=false;airGrabTicks=0;pendingClimbRelease=nil
        footAnimator?.rest(cut:true);footAnimationFrame=nil;footLaunchRemaining=nil
        character?.setActive(false);characterActive=false;pendingNativeJump=0
        entryOrigin=camera;entryFacing=actorHeading;entryStarted=riderMonotonicNow()
        seatPlacedByServer = serverPlacement
        passengerSeat=seat;passengerFrame=nil;passengerAccumulator=0;currentVehicleID=source.id
        activeVehicleModel=model;activeModelOrigin=Float(definition.origin);vehicleKind=kind;driving=true
        ownRiderPlayback=nil;ownRiderCapture=nil;ownRiderPrevious=nil;ownRiderFeet=nil;pendingVehicleExit=nil;pendingExitPlacement=nil;vehicleExitSerial &+= 1
        ownRiderAnimation=nil;vehicleHorn=false;vehicleSiren=false;steeringInput=0
        if let frame=sharedVehicleFrame(id:source.id){passengerFrame=frame;camera=SIMD3(frame.transform.columns.3.x,frame.transform.columns.3.y,frame.transform.columns.3.z);heading=frame.vehicle.heading}
        advancePassengerBoarding(delta: 0)
        captureBoardingCameraOrigin()
        loadNearby();return true
    }
    /// A server revocation/despawn is not a driver's park operation. Retain
    /// the last attached feet until the server's following foot correction.
    func revokePassenger(at point:SIMD3<Float>?=nil) {
        guard isPassenger else{return}
        let feet=point ?? passengerWirePosition
        discardOwnedVehicle();teleport(x:feet.x,y:feet.y,z:feet.z)
    }
    func enter(_ source: RemoteVehicle, kind: String, serverPlacement: Bool = false) {
        rememberFootEntryPose(allow:!serverPlacement)
        seatPlacedByServer = serverPlacement
        pendingLegacyVehicleMotion=nil
        fallbackRadarSpeed = 0
        pullingTrafficDriver = (installedOffline && installedTrafficDrivers[source.id]?.pullout != nil) ||
            (source.driverID == nil && (source.trafficDriver?.action == 0 || source.trafficDriver?.action == 50))
        passengerSeat=nil;passengerFrame=nil;passengerAccumulator=0
        let snapshot=groundVehicle?.takeOtherVehicle(source.id)
        entryFlightKit = source.flightKit
        pendingVehicleSnapshot=snapshot
        let vehicle=applying(snapshot,to:source)
        ownCameraVisibility.reset()
        climb=nil;climbPhase=nil;pendingClimbPull=false;pendingClimbDrop=false;airGrabTicks=0;pendingClimbRelease=nil
        personalFlight.stop()
        swimController.stop();swimming = false;underwater = false
        particleEffects?.endTreading()
        footAnimator?.rest(cut:true);footAnimationFrame = nil;footLaunchRemaining = nil
        ownRiderAnimation = nil;ownRiderPlayback=nil;ownRiderCapture=nil;ownRiderPrevious=nil;ownRiderFeet=nil;pendingVehicleExit=nil;pendingExitPlacement=nil;vehicleExitSerial &+= 1
        character?.setActive(false); characterActive = false; pendingNativeJump = 0
        groundVehicle?.exit()
        entryOrigin = camera
        entryFacing = actorHeading
        entryStarted = riderMonotonicNow()
        camera = vehicle.position
        heading = vehicle.heading
        actorHeading = heading
        drivingSpeed = 0
        vehicleHealth = vehicle.health
        activeVehicleDamage = vehicle.damage
        vehicleHorn = false;vehicleSiren=false;vehicleLightOverride = nil;vehicleJetControl = 0
        verticalSpeed = 0
        flightVerticalSpeed = 0
        flightStartHeight = vehicle.position.z
        vehiclePitch = vehicle.pitch
        vehicleFallbackRoll = vehicle.roll
        steeringInput = 0
        activeVehicleModel = String(vehicle.code.split(separator: ".").first ?? "")
        ownedVehicleAppearance=(vehicle.id,vehicle.code)
        // Browser vehicle packets carry the rigid-body/root position; its
        // visible model is a child translated up by this original DFF offset.
        activeModelOrigin = groundVehicle?.modelOrigin(activeVehicleModel) ?? 0
        if let transform=snapshot?.transform {camera=SIMD3(transform.columns.3.x,transform.columns.3.y,transform.columns.3.z)}
        else{camera += NativeGroundVehicle.modelOffset(origin:activeModelOrigin,heading:heading,pitch:vehiclePitch,roll:vehicleFallbackRoll)}
        activeHandling = vehicleHandling[activeVehicleModel]
        vehicleKind = kind
        waterHeight = vehicle.position.z
        driving = true
        if !controllingRCVehicle, !serverPlacement { pedestrian.perform("car_getin_lhs", duration: 1.0) }
        crouching = false
        currentVehicleID = vehicle.id
        advanceDriverBoarding(delta: 0)
        captureBoardingCameraOrigin()
        loadNearby()
    }

    /// The PC player outside-close task also skips closing an already burning
    /// vehicle. Reuse the damage owner used by thermal presentation. A physical
    /// false observation (for example drowning) overrides shared health inference.
    private var localExitSkipsOutsideClose: Bool {
        if exitFootIntent { return true }
        if isPassenger {
            guard let vehicle = passengerFrame?.vehicle else { return false }
            let physical = groundVehicle?.otherVehicle(vehicle.id)
            let health = physical?.health ?? vehicle.health
            return physical?.burning ?? (health > 0 && health < 250)
        }
        return groundVehicle?.damageController?.state.burning ?? false
    }

    private var driverRiderInput: NativeRiderAnimation.Input {
        .init(speed: Double(drivingSpeed), steer: -(groundVehicle?.output?.steering ?? Double(steeringInput)*0.61),
              lean: Double(groundVehicle?.bikeLean ?? 0), tuck: Double(vehicleLeanInput),
              pedal: groundVehicle?.bicyclePedal, crank: groundVehicle.map { Double($0.bicycleCrank) },
              hop: Double(groundVehicle?.bicycleHop ?? 0), dead: health <= 0,
              hopClipTime: groundVehicle?.bicycleHopClipTime, hopClipWeight: groundVehicle?.bicycleHopClipWeight,
              skipOutsideClose: localExitSkipsOutsideClose)
    }

    private func startPassengerBoarding(at time: Double, definition: NativeRiderDefinitions.Definition,
                                       seat: Int, library: NativeSkeletalAnimationLibrary, damage: String) {
        guard ownRiderPlayback == nil, definition.seats.indices.contains(seat),
              let playback = NativeRiderPlayback(definition: definition, seat: seat, library: library) else { return }
        let source = definition.seats[seat]
        ownRiderSide = source.side == 0 ? 1 : source.side
        if seatPlacedByServer || (usesInstalledGameplay && time - entryStarted >= 1) {
            playback.sit(at: time)
        } else {
            playback.enter(at: time, side: ownRiderSide, doorOpen: Self.sharedDoorOpen(playback.entryDoorPart(side: ownRiderSide), damage: damage) ? 1 : 0)
        }
        ownRiderPlayback = playback
    }

    private func advancePassengerBoarding(delta: Double) {
        guard usesInstalledGameplay, let seat = passengerSeat, let definition = riderDefinitions?.models[activeVehicleModel],
              let library = skeletalLibrary else { return }
        startPassengerBoarding(at: riderMonotonicNow(), definition: definition, seat: seat,
                               library: library, damage: passengerFrame?.vehicle.damage ?? "")
        if let release = ownRiderPlayback?.advanceSimulation(delta: delta, input: .init(dead: health <= 0, skipOutsideClose: localExitSkipsOutsideClose)), let id = currentVehicleID {
            groundVehicle?.others.releaseDoor(id, part: release.0, amount: release.1)
        }
    }

    // Input gating owns the local boarding phase in installed gameplay.
    // Metal draws consume its last pose and can skip frames without blocking the car.
    private func advanceDriverBoarding(delta: Double) {
        guard usesInstalledGameplay, let definition = riderDefinitions?.models[activeVehicleModel],
              let seat = definition.seats.first, let library = skeletalLibrary else { return }
        if ownRiderPlayback == nil, let playback = NativeRiderPlayback(definition: definition, library: library) {
            let car = nativeVehicleTransform ?? (Self.translation(camera) * Self.rotationZ(-heading) * Self.rotationX(vehiclePitch))
            ownRiderSide = (car.inverse * SIMD4(entryOrigin, 1)).x < 0 ? -1 : 1
            if pullingTrafficDriver,seat.side != 0 { ownRiderSide=seat.side }
            let doorOpen = Self.sharedDoorOpen(playback.entryDoorPart(side: ownRiderSide, jack: pullingTrafficDriver), damage: activeVehicleDamage)
            if seatPlacedByServer { playback.sit() }
            else { playback.enter(side: ownRiderSide, jack: pullingTrafficDriver, doorOpen: doorOpen ? 1 : 0) }
            ownRiderPlayback = playback
        }
        if let release = ownRiderPlayback?.advanceSimulation(delta: delta, input: driverRiderInput),
           let damage = groundVehicle?.damageController?.state, damage.doors.indices.contains(release.0) {
            damage.letGo(release.0, angle: damage.doors[release.0].open * release.1)
        }
    }

    var riderWireAction:Int {
        guard driving,let playback=ownRiderPlayback else{return 0}
        if playback.state == .entering{
            if pullingTrafficDriver{return ownRiderSide<0 ? 5:6}
            return ownRiderSide<0 ? 1:3
        }
        // Keep the exit action until placement releases the seat. Publishing
        // idle from the standing endpoint makes peers sit back down.
        if playback.state == .leaving || playback.state == .stood { return ownRiderSide < 0 ? 2 : 4 }
        return 0
    }

    private var ownRiderExitSide: Int {
        // The approach can be on the opposite side of the occupied seat.
        // Keep a selected exit side only once its animation has started.
        if let state = ownRiderPlayback?.state, state == .leaving || state == .stood {
            return ownRiderSide
        }
        let seat = passengerSeat ?? 0
        guard let seats = riderDefinitions?.models[activeVehicleModel]?.seats,
              seats.indices.contains(seat), seats[seat].side != 0 else { return ownRiderSide }
        return seats[seat].side
    }

    /// Keep ownership while the public get-out/door-close queue plays. Forced
    /// exits may still call exitVehicle directly (death/teleport/disconnect).
    @discardableResult func beginVehicleExit(onStart:(()->Void)?=nil,onBlocked:(()->Void)?=nil,allowDoorFallback:Bool=false,onReady:@escaping()->Void)->Bool {
        if driving, let state = ownRiderPlayback?.state, state == .leaving || state == .stood { return true }
        guard driving,pendingVehicleExit==nil,pendingExitPlacement==nil,let playback=ownRiderPlayback,playback.inside else{return pendingVehicleExit != nil || pendingExitPlacement != nil}
        let seats=riderDefinitions?.models[activeVehicleModel]?.seats
        let part=seats.flatMap{$0.indices.contains(passengerSeat ?? 0) ? $0[passengerSeat ?? 0].door:nil}
        let leaveOpen=isPassenger ? Self.sharedDoorOpen(part,damage:passengerFrame?.vehicle.damage ?? "") : part.map{groundVehicle?.damageController?.state.isOpen($0) ?? false} ?? false
        let side = ownRiderExitSide
        let vehicle = nativeVehicleTransform
        if !allowDoorFallback, beginMovingDriverExit(playback, vehicle: vehicle, door: part, side: side,
                                                     onStart: onStart, onBlocked: onBlocked, onReady: onReady) { return true }
        let checksDoor = usesInstalledGameplay && !allowDoorFallback && vehicleKind == "car" &&
            (vehicle?.columns.2.z ?? 0) > 0.75 &&
            (isPassenger || abs(drivingSpeed) < 1 || nativeVehicleWheels.contains(where: { $0.compression < 1 }))
        let doorTarget = checksDoor ? vehicle.flatMap { playback.doorExitFeet(side: side, model: $0) } : nil
        if checksDoor {
            guard case .ready(.some) = resolveVehicleExit(wanted: doorTarget, side: side, occupiedDoorOnly: true) else {
                onBlocked?()
                return true
            }
        }
        if usesInstalledGameplay, let seated = playback.simulationFrame(in: .inside) { captureInstalledExitPose(seated) }
        var doorOpen:Double = leaveOpen ? 1:0
        if !isPassenger,let part,let doors=groundVehicle?.damageController?.state.doors,doors.indices.contains(part) {
            let door=doors[part],span=door.open-door.closed
            if span.isFinite,abs(span)>1e-12,door.angle.isFinite {
                doorOpen=min(1,max(0,(door.angle-door.closed)/span))
            }
        }
        guard startLocalExitPlayback(playback, leaveOpen: leaveOpen, doorOpen: doorOpen) else { return true }
        let serial=vehicleExitSerial
        pendingVehicleExit = { [weak self,weak playback] in
            guard let self,let playback,self.vehicleExitSerial==serial,self.driving,self.ownRiderPlayback === playback else{return}
            if checksDoor {
                // Without a clip, the planner derives the occupied door from
                // the chassis and seat. The final pose can still be in the cabin.
                let wanted = doorTarget.map { original in
                    self.ownRiderFeet?.position ?? self.nativeVehicleTransform.flatMap {
                        playback.doorExitFeet(side: side, model: $0)
                    } ?? original
                }
                guard case .ready(let feet?) = self.resolveVehicleExit(
                    wanted: wanted, side: side, occupiedDoorOnly: true
                ) else {
                    playback.sit()
                    if self.isPassenger { self.advancePassengerBoarding(delta: 0) }
                    else { self.advanceDriverBoarding(delta: 0) }
                    self.ownRiderFeet = nil
                    onBlocked?()
                    return
                }
                self.ownRiderFeet = (feet, self.ownRiderFeet?.heading ?? self.actorHeading)
                self.checkedDoorLanding = feet
            }
            // The synchronous release consumes this checked point while the
            // chassis is still in the same frame used by the clearance query.
            defer { self.checkedDoorLanding = nil }
            onReady()
        }
        ownRiderFeet=nil
        // A checked exit can be cancelled if the door becomes blocked while
        // the clip plays. Publish the legacy exit only when the seat releases.
        if !checksDoor { onStart?() }
        return true
    }

    private func beginMovingDriverExit(_ playback: NativeRiderPlayback, vehicle: simd_float4x4?, door: Int?,
                                       side: Int, onStart: (() -> Void)?, onBlocked: (() -> Void)?, onReady: () -> Void) -> Bool {
        guard usesClassicPlayerMovement, !isPassenger, vehicleKind == "car", health > 0,
              let door, let vehicle, vehicle.columns.2.z > 0.75, let groundVehicle, groundVehicle.active,
              nativeVehicleWheels.contains(where: { $0.compression < 1 }) else { return false }
        let velocity = groundVehicle.nativeLinearVelocity
        guard NativeVehicleExitInput.canRollOut(velocity: velocity) else { return false }
        prepareFootAnimation()
        guard footAnimator?.canRollOut(side) == true else { return false }
        let target = playback.doorExitFeet(side: side, model: vehicle)
        guard case .ready(let feet?) = resolveVehicleExit(wanted: target, requireClearance: true,
                                                          side: side, occupiedDoorOnly: true) else {
            onBlocked?()
            return true
        }
        // Capture the door and momentum before the seat-release callback hands
        // the body to unattended physics and publishes its damage/door state.
        if let damage = groundVehicle.damageController?.state, damage.doors.indices.contains(door) {
            damage.letGo(door, angle: damage.doors[door].open)
        }
        checkedDoorLanding = feet
        movingDriverExit = (side, velocity)
        defer { checkedDoorLanding = nil; movingDriverExit = nil }
        // The stock client announces the exit while it still owns the driver
        // seat. Let the remote client start its exit task before our first
        // on-foot snapshot replaces the in-car state. The caller suppresses
        // the later duplicate notification when this send succeeds.
        onStart?()
        onReady()
        return true
    }

    private func startLocalExitPlayback(_ playback: NativeRiderPlayback, leaveOpen: Bool, doorOpen: Double) -> Bool {
        let vehicle = isPassenger ? passengerFrame?.transform : nativeVehicleTransform
        let preferredSide = ownRiderExitSide
        if installedOffline, vehicleKind == "car", let vehicle,
           playback.needsGroundedCrawl(vehicle: vehicle, side: preferredSide) {
            guard case .ready(let feet?) = resolveVehicleExit(wanted: nil, requireClearance: true, side: preferredSide),
                  let landing = supportedCrawlLanding(feet) else { return false }
            let side = (vehicle.inverse * SIMD4(landing, 1)).x < 0 ? -1 : 1
            if playback.needsGroundedCrawl(vehicle: vehicle, side: side) {
                guard let groundVehicle else { return false }
                let hull = isPassenger ? currentVehicleID.map(groundVehicle.shotVehicleColliders) ?? [] : groundVehicle.chassisColliders
                let started = playback.crawlOut(vehicle: vehicle, side: side, landing: landing) {
                    crawlExitPathClear(from: $0, to: $1, excluding: hull)
                }
                if started { ownRiderSide = side }
                return started
            }
        }
        ownRiderSide = preferredSide
        playback.leave(at: riderMonotonicNow(), side: preferredSide, leaveOpen: leaveOpen, doorOpen: doorOpen)
        return true
    }

    /// A normal server removal uses the local rider's exit clip. The forced
    /// command can still interrupt it and remote clients receive ordinary seat sync.
    func requestServerVehicleExit(_ release: @escaping () -> Void) -> Bool {
        guard driving else { return false }
        if controllingRCVehicle { return true }
        guard let playback = ownRiderPlayback else { return false }
        if playback.inside {
            guard pendingExitPlacement == nil && pendingVehicleExit == nil else { return false }
            return beginVehicleExit(allowDoorFallback: true, onReady: release)
        }
        guard playback.state == .leaving else { return false }
        // Take over a voluntary or repeated request without restarting its clip.
        vehicleExitSerial &+= 1
        let serial = vehicleExitSerial
        pendingVehicleExit = { [weak self, weak playback] in
            guard let self, let playback, self.vehicleExitSerial == serial, self.ownRiderPlayback === playback else { return }
            release()
        }
        return true
    }

    /// Preserve identity across an asynchronous geometry load. An old exit
    /// cannot release a replacement/re-entered vehicle, even with the same ID.
    func deferVehicleExit(_ retry:@escaping()->Void) {
        let serial=vehicleExitSerial
        pendingExitPlacement = { [weak self] in
            guard let self,self.driving,self.vehicleExitSerial==serial else{return}
            retry()
        }
    }
    private func resolveVehicleExit(wanted:SIMD3<Float>?,requireClearance:Bool=false,side:Int?=nil,animatedExit:Bool=false,occupiedDoorOnly:Bool=false,
                                    traffic: (id: String, model: String, seat: SIMD3<Double>, side: Int)? = nil)->NativeVehicleExitPlanner.Placement {
        guard let groundVehicle,(traffic != nil || groundVehicle.active || isPassenger),let character else {
            return traffic == nil ? .ready(wanted) : .unavailable
        }
        let seats=riderDefinitions?.models[activeVehicleModel]?.seats
        let seat=seats.flatMap{$0.indices.contains(passengerSeat ?? 0) ? $0[passengerSeat ?? 0].position:nil}.map{SIMD3<Double>($0)}
        func ray(_ p:SIMD3<Double>,_ way:SIMD3<Double>,_ distance:Double)throws->Double? {
            switch worldRay(from:SwiftRapierWorld.rapierToGTA(SIMD3<Float>(p)),
                            direction:SwiftRapierWorld.rapierToGTA(SIMD3<Float>(way)),distance:Float(distance),groups:0xffff0001) {
            case .clear:return nil
            case .hit(let hit):return Double(hit.distance)
            case .unavailable:throw NativeVehicleExitPlanner.QueryError.unavailable
            }
        }
        do {
            func fits(_ p:SIMD3<Double>,_ widening:Double,_ body:UInt64)throws->Bool {
                let radius=0.35+widening
                for x in [-radius,radius]{for z in [-radius,radius]{_=try ray(p+SIMD3(x,0,z),SIMD3(0,1,0),0.001)}}
                return character.motor.fits(p,widening:widening,excludingBody:body)
            }
            let feet:SIMD3<Float>?
            if let traffic {
                feet=try groundVehicle.passengerExitPosition(id:traffic.id,model:traffic.model,wanted:wanted,seat:traffic.seat,side:traffic.side,
                    requireClearance:requireClearance,occupiedDoorOnly:occupiedDoorOnly,below:{try ray($0,SIMD3(0,-1,0),$1)},along:ray,fits:fits)
            } else if isPassenger,let id=currentVehicleID {
                feet=try groundVehicle.passengerExitPosition(id:id,model:activeVehicleModel,wanted:wanted,seat:seat,side:side ?? ownRiderExitSide,
                    requireClearance:requireClearance,animatedExit:animatedExit,occupiedDoorOnly:occupiedDoorOnly,below:{try ray($0,SIMD3(0,-1,0),$1)},along:ray,fits:fits)
            } else {
                feet=try groundVehicle.exitPosition(wanted:wanted,seat:seat,side:side ?? ownRiderExitSide,
                    requireClearance:requireClearance,animatedExit:animatedExit,occupiedDoorOnly:occupiedDoorOnly,below:{try ray($0,SIMD3(0,-1,0),$1)},along:ray,fits:fits)
            }
            guard let feet else{return .unavailable}
            return .ready(feet)
        }catch{return .unavailable}
    }

    private func crawlExitPathClear(from start: SIMD3<Float>, to finish: SIMD3<Float>, excluding hull: Set<UInt64>) -> Bool {
        let travel = finish - start
        let distance = simd_length(travel)
        guard distance.isFinite else { return false }
        if distance < 0.001 { return true }
        let origin = start + SIMD3(0, 0, 0.4)
        switch worldRay(from: origin, direction: travel / distance, distance: distance, groups: 0xffff0081, excluding: hull) {
        case .clear: return true
        case .hit, .unavailable: return false
        }
    }

    private func supportedCrawlLanding(_ feet: SIMD3<Float>) -> SIMD3<Float>? {
        guard let section = installedSectionCollision, let groundVehicle, let character else { return nil }
        let blockers = groundVehicle.otherColliders.union(groundVehicle.chassisColliders)
            .union(ambientTrafficBodies?.colliders ?? [])
        var excluded = blockers
        excluded.formUnion([character.queries.walker, character.queries.probe])
        guard let grounded = section.support(near: feet, above: 0.25, below: 0.4, excluding: excluded) else { return nil }
        let at = SwiftRapierWorld.gtaToRapier(grounded)
        guard character.motor.fits(SIMD3<Double>(at)),
              !groundVehicle.world.intersections(center: at + SIMD3(0, 1.05, 0), halfHeight: 0.55,
                                                 radius: 0.35).contains(where: { blockers.contains($0.id) }) else { return nil }
        return grounded
    }

    /// Capture before clearing foot tasks or adopting the car's position.
    /// Its identity belongs to the new seat lifetime, never a later re-entry.
    private func rememberFootEntryPose(allow:Bool) {
        ownFootEntryCapture=nil
        guard allow,usesInstalledGameplay,!driving,health>0,!swimming,climb==nil,
              let name=pedModels[String(localSkin)],let actor=skeletalActors[name],
              let library=skeletalLibrary,let frame=footAnimationFrame,frame.flight==nil else{return}
        let now=riderMonotonicNow()
        let pose=localFootPose(actor:actor,library:library,frame:frame,at:now)
        let model=Self.translation(footPresentationPosition)*Self.rotationZ(-actorHeading)
        ownFootEntryCapture=(ObjectIdentifier(actor),ObjectIdentifier(library),pose,model,now,vehicleExitSerial &+ 1)
    }

    private func takeFootEntryPose(_ frame:NativeRiderPlayback.Frame,actor:NativeSkeletalActor,
                                   library:NativeSkeletalAnimationLibrary)->NativeSkeletalActor.Pose? {
        guard let entry=ownFootEntryCapture else{return nil}
        ownFootEntryCapture=nil
        let age=riderMonotonicNow()-entry.started
        guard driving,!seatPlacedByServer,health>0,frame.state == .entering,frame.captureSerial==1,
              frame.transitioning,frame.transition<1,
              entry.serial==vehicleExitSerial,entry.actor==ObjectIdentifier(actor),entry.library==ObjectIdentifier(library),
              age.isFinite,age>=0 else{return nil}
        let car=isPassenger ? passengerFrame?.transform:nativeVehicleTransform ??
            (Self.translation(camera)*Self.rotationZ(-heading)*Self.rotationX(vehiclePitch))
        guard let car else{return nil}
        return actor.riderEntryCapture(fromFoot:entry.pose,footModel:entry.model,carModel:car,library:library)
    }

    private func localRiderPose(_ frame: NativeRiderPlayback.Frame, actor: NativeSkeletalActor,
                                library: NativeSkeletalAnimationLibrary,
                                driveBy: [NativeDriveByAnimation.Sample] = []) -> NativeSkeletalActor.Pose {
        if let capture = frame.capture {
            let entry=takeFootEntryPose(frame,actor:actor,library:library)
            switch capture {
            case .current: ownRiderCapture = ownRiderPrevious
            case .sample(let sample): ownRiderCapture = entry ?? actor.riderPose(frame: sample.pose, library: library, figurePosition: SIMD3<Float>(sample.anchor))
            }
        }
        var pose = frame.sample.pose
        pose.mixes.append(contentsOf: driveBy.map { .init(clip: $0.clip, time: $0.time, weight: $0.weight) })
        return actor.riderPose(frame: pose, library: library, figurePosition: SIMD3<Float>(frame.sample.anchor),
                               figureTurn: Float(frame.turn), previous: frame.transitioning ? ownRiderCapture : nil, transition: frame.transition)
    }

    var canDriverDriveBy: Bool {
        guard installedOffline, offlinePresentationActive, vehicleKind == "car", driving, !isPassenger,
              !controllingRCVehicle, health > 0, vehicleHealth > 0, currentVehicleID != nil,
              !offlineVehicleCapturePending, ownRiderPlayback?.inside == true,
              pendingVehicleExit == nil, pendingExitPlacement == nil,
              let vehicle = nativeVehicleTransform, vehicle.columns.2.z > 0.3,
              NativeDriveByResources.permitsDriverWeapon(equippedWeapon), heldWeaponMeshReady(equippedWeapon),
              let definition = riderDefinitions?.models[activeVehicleModel], !definition.astride,
              let seat = definition.seats.first, seat.side != 0,
              NativeDriveByResources.permitsLeanOut(kind: vehicleKind, animationGroup: definition.originalVehicleAnimationGroup, seat: 0),
              let library = skeletalLibrary else { return false }
        return [NativeDriveByResources.Side.left, .right].allSatisfy { side in
            guard let clip = definition.clips[side == .left ? "driverDriveByLeft":"driverDriveByRight"],
                  let duration = library.duration(of: clip) else { return false }
            return duration.isFinite && duration > 0
        }
    }

    var driverDriveByClip: String? { driverDriveBySamples.last?.clip }

    func cancelDriverDriveBy() {
        driverDriveByAnimation = nil
        driverDriveByTime = 0
        driverDriveBySamples.removeAll(keepingCapacity: true)
    }

    /// Gameplay advances the seated firing association after moving the car.
    /// The draw path consumes its last pose and never emits a shot.
    func advanceDriverDriveBy(delta: Double, side: NativeDriveByResources.Side?, firing: Bool,
                              weapon: NativeWeaponState.Weapon, ready: Bool,
                              emit: (NativeLocalShots.Input, NativeShotTargeting.Ray) -> Bool) {
        guard canDriverDriveBy, delta.isFinite, delta >= 0, weapon.id == equippedWeapon, weapon.fireKind == "INSTANT_HIT",
              let library = skeletalLibrary, let playback = ownRiderPlayback,
              let frame = playback.simulationFrame(in: .inside), !frame.transitioning,
              let model = nativeVehicleTransform, let vehicle = currentVehicleID,
              let definition = riderDefinitions?.models[activeVehicleModel] else {
            cancelDriverDriveBy()
            return
        }
        guard side != nil || driverDriveByAnimation != nil else { return }
        let libraryID = ObjectIdentifier(library)
        if driverDriveByAnimation?.library != libraryID {
            driverDriveByAnimation = (libraryID, NativeDriverDriveByAnimation(duration: library.duration(of:)))
        }
        let forward = side?.forward(vehicleHeading: Double(heading))
        let clip = side.flatMap {
            definition.clips[$0 == .left ? "driverDriveByLeft":"driverDriveByRight"]
        }
        driverDriveByTime += delta
        let result = driverDriveByAnimation?.animation.update(at: driverDriveByTime, presentationActive: true,
            identity: "\(vehicleExitSerial):\(weapon.id)", clip: clip, allowed: true, aiming: clip != nil, firing: firing, ready: ready) { clip, time in
            guard firing, let forward,
                  let name = pedModels[String(localSkin)], let actor = skeletalActors[name],
                  let input = captureDriverShot(weapon: weapon, clip: clip, time: time, frame: frame, actor: actor, library: library,
                                                model: model, vehicle: vehicle, forward: forward),
                  let muzzle = input.muzzle,
                  let ray = NativeShotTargeting.Ray(origin: SIMD3<Float>(muzzle), direction: SIMD3<Float>(forward),
                                                    range: weapon.range) else { return false }
            return emit(input, ray)
        }
        driverDriveBySamples = result?.samples ?? []
        if side == nil, driverDriveBySamples.isEmpty { cancelDriverDriveBy() }
    }

    private func captureDriverShot(weapon: NativeWeaponState.Weapon, clip: String, time: Double, frame: NativeRiderPlayback.Frame,
                                   actor: NativeSkeletalActor, library: NativeSkeletalAnimationLibrary,
                                   model: simd_float4x4, vehicle: String, forward: SIMD3<Double>) -> NativeLocalShots.Input? {
        let marker = NativeDriveByAnimation.Sample(clip: clip, time: time, weight: 1)
        let pose = localRiderPose(frame, actor: actor, library: library, driveBy: [marker])
        let root = SIMD3(model.columns.3.x, model.columns.3.y, model.columns.3.z)
        let source = NativeWeaponMuzzle.Pose(weapon: weapon.id, feet: root, actorToWorld: model,
            rightHand: actor.transform(bone: NativeWeaponAttachment.rightHandBone, in: pose), leftHand: nil)
        let definition = weaponMuzzleCatalog?.definition(weapon: weapon.id, skill: footWeaponDefinitions[weapon.id]?.skill)
        guard let muzzle = NativeWeaponMuzzle.sample(weapon: weapon.id, left: false, feet: root,
                                                     definition: definition, pose: source),
              muzzle.posed, let hand = muzzle.handOrigin else { return nil }
        let barrel = muzzle.origin - hand
        let length = simd_length(barrel)
        if length > 0.0001 {
            guard case .clear = worldRay(from: hand, direction: barrel / length, distance: length, groups: 0xffff0083,
                                         excluding: groundVehicle?.chassisColliders ?? []) else { return nil }
        }
        let point = SIMD3<Double>(muzzle.origin)
        var input = NativeLocalShots.Input(weapon: weapon.id, range: Double(weapon.range), pellets: weapon.pellets,
            accuracy: weapon.accuracy, damage: Double(weapon.damage ?? 0), feet: SIMD3<Double>(root),
            heading: atan2(forward.x, forward.y), crouched: false, camera: point, forward: forward, up: SIMD3(0, 0, 1),
            verticalFov: 50, aspect: 1, muzzle: point, hipOrigin: point, scoped: false, hip: true,
            milliseconds: riderMonotonicNow() * 1000)
        input.firingVehicle = vehicle
        return input
    }

    private func captureInstalledExitPose(_ frame: NativeRiderPlayback.Frame) {
        guard let ped = pedModels[String(localSkin)], let actor = skeletalActors[ped], let library = skeletalLibrary else { return }
        ownRiderPrevious = localRiderPose(frame, actor: actor, library: library)
    }

    /// Only a completed voluntary seat release can seed on-foot animation.
    /// Keep the root/feet selected by the exit planner; carry the limb pose
    /// through the existing original poser instead of snapping to idle.
    private func footExitRiderModel()->simd_float4x4? {
        guard let car=isPassenger ? passengerFrame?.transform:nativeVehicleTransform else{return nil}
        guard let playback=ownRiderPlayback,let frame=playback.simulationFrame(in:.stood) else{return car}
        return playback.riderModel(car,frame:frame)
    }

    private func beginFootExitBlend(allow:Bool,riderModel:simd_float4x4?=nil,pose:NativeSkeletalActor.Pose?=nil) {
        ownFootExitBlend=nil
        guard allow,health>0,let name=pedModels[String(localSkin)],let actor=skeletalActors[name],
              let pose=pose ?? ownRiderPrevious else{return}
        let root=riderModel.flatMap{model in skeletalLibrary.flatMap{actor.footRootPose(fromRider:pose,model:model,feet:camera,heading:actorHeading,library:$0)}}
        ownFootExitBlend=(ObjectIdentifier(actor),pose,root,riderMonotonicNow(),vehicleExitSerial)
    }

    private func primeFootExitAnimation() {
        prepareFootAnimation()
        // A draw can precede the next movement step after the async seat
        // release. Supply its real foot frame now, without replaying get-out
        // from the beginning or advancing movement/weapon markers.
        footAnimationFrame=footAnimator?.update(delta:0,input:.init(position:SIMD3<Double>(camera),heading:Double(actorHeading)))
    }

    private func localFootPose(actor:NativeSkeletalActor,library:NativeSkeletalAnimationLibrary,
                               frame:NativeFootAnimation.Frame,at time:Double)->NativeSkeletalActor.Pose {
        var previous:NativeSkeletalActor.Pose?,root:(turn:simd_quatf,place:SIMD3<Float>)?,transition:Float=1
        if let blend=ownFootExitBlend {
            let age=time-blend.started
            if blend.actor==ObjectIdentifier(actor),blend.serial==vehicleExitSerial,
               !driving,health>0,!swimming,climb==nil,frame.flight==nil,
               age.isFinite,age>=0,age<0.25 {
                previous=blend.pose;root=blend.rootPose;transition=Float(age/0.25)
            } else {ownFootExitBlend=nil}
        }
        return actor.originalPose(blends:frame.blends,library:library,aim:frame.aim,hiddenBones:frame.hiddenBones,
            previous:previous,transition:transition,previousRoot:root,figurePitch:frame.figurePitch,figureRoll:frame.figureRoll,legBend:frame.legBend)
    }

    private func installedExitFeet(_ frame: NativeRiderPlayback.Frame) -> (position: SIMD3<Float>, heading: Float)? {
        guard let ped = pedModels[String(localSkin)], let actor = skeletalActors[ped],
              let library = skeletalLibrary, let definition = riderDefinitions?.models[activeVehicleModel] else { return nil }
        let car: simd_float4x4
        if isPassenger {
            guard let shared = passengerFrame else { return nil }
            car = shared.transform
        } else {
            car = nativeVehicleTransform ?? (Self.translation(camera) * Self.rotationZ(-heading) * Self.rotationX(vehiclePitch))
        }
        let pose = localRiderPose(frame, actor: actor, library: library)
        ownRiderPrevious=pose
        let model = ownRiderPlayback?.riderModel(car, frame: frame) ?? car
        return localRiderFeet(pose, actor: actor, model: model, origin: Float(definition.origin))
    }

    private func localRiderFeet(_ pose: NativeSkeletalActor.Pose, actor: NativeSkeletalActor,
                                model: simd_float4x4, origin: Float) -> (position: SIMD3<Float>, heading: Float)? {
        guard let placement = actor.riderFeet(pose: pose, model: model, origin: origin) else { return nil }
        let facing=skeletalLibrary.map{actor.footHeading(fromRider:placement.heading,library:$0)} ?? placement.heading
        return (ownRiderPlayback?.crawlLanding ?? placement.position, facing)
    }

    private func finishInstalledVehicleExit() -> Bool {
        guard usesInstalledGameplay, let ready = pendingVehicleExit, let playback = ownRiderPlayback,
              let frame = playback.simulationFrame(in: .stood) else { return false }
        let serial = vehicleExitSerial
        pendingVehicleExit = nil
        DispatchQueue.main.async { [weak self, weak playback] in
            guard let self, let playback, self.driving, self.vehicleExitSerial == serial,
                  self.ownRiderPlayback === playback, playback.state == .stood else { return }
            // Project the final pose onto the chassis used by the clearance
            // check and seat release. The car can move while this is queued.
            self.ownRiderFeet = self.installedExitFeet(frame)
            ready()
        }
        return true
    }

    private func dispatchOwnedVehicleExit() {
        guard driving else{return}
        if groundVehicle?.damageController?.state.wrecked == true {
            onVehicleWrecked?();return
        }
        if groundVehicle?.lostInWater == true {
            onVehicleLostInWater?();return
        }
        if let retry=pendingExitPlacement {
            pendingExitPlacement=nil;DispatchQueue.main.async(execute:retry);return
        }
        if finishInstalledVehicleExit() { return }
        if health>0,ownRiderPlayback?.inside != false,(vehicleKind=="bike" || vehicleKind=="bicycle"),
           let event=groundVehicle?.takeBikeEjection(),let onBikeEjection {onBikeEjection(event)}
    }

    @discardableResult
    func exitVehicle(ejection:NativeBikeEjection.Event?=nil,wrecked:Bool=false,water:Bool=false)->Bool {
        guard driving else{return true}
        let wrecked=wrecked || groundVehicle?.damageController?.state.wrecked == true
        let water=water || groundVehicle?.lostInWater == true
        let forced=ejection != nil || wrecked || water
        let rollout = forced ? nil : movingDriverExit
        if forced { cancelOfflineVehicleCapture() }
        let exitCameraBike=vehicleKind=="bike" || vehicleKind=="bicycle"
        let exactFeet=ownRiderPlayback?.state == .stood ? ownRiderFeet:nil
        let blendModel = !forced && exactFeet != nil ? footExitRiderModel():nil
        let wanted:SIMD3<Float>? = forced ? { () -> SIMD3<Float> in
            if let transform=groundVehicle?.modelTransform,
               let beside=ownRiderPlayback?.beside(side:ownRiderExitSide,model:transform){return beside}
            return ownRiderFeet?.position ?? camera
        }():exactFeet?.position
        let placedFeet:SIMD3<Float>?
        if let checkedDoorLanding, !forced {
            placedFeet = checkedDoorLanding
        } else if let landing = ownRiderPlayback?.crawlLanding, !forced {
            guard let grounded = supportedCrawlLanding(landing) else { return false }
            placedFeet = grounded
        } else {
            switch resolveVehicleExit(wanted:wanted, animatedExit: !forced && exactFeet != nil) {
            case .unavailable:return false
            case .ready(let feet):placedFeet=feet
            }
        }
        let forcedFeet=forced ? placedFeet:nil
        pendingVehicleExit=nil;pendingExitPlacement=nil;vehicleExitSerial &+= 1
        vehicleCoupling?.setOwnedVehicle(nil)
        ownCameraVisibility.reset()
        let floor = collision?.height(x: camera.x, y: camera.y,
                                      near: camera.z, maxDrop: 1000)
        let falling = floor.map { camera.z > $0 + 3 } ?? false
        if !isPassenger,let id=currentVehicleID,groundVehicle?.active == true {
            let code=remoteVehicles.first{$0.id==id}?.code ?? "\(activeVehicleModel).6.1.0."
            let work=groundVehicle?.workingValue ?? remoteVehicles.first{$0.id==id}?.work ?? 0
            activeVehicleDamage=vehicleDamage
            groundVehicle?.parkCurrentVehicle(id:id,code:code,health:vehicleHealth,damage:activeVehicleDamage,work:work)
            if installedOffline { groundVehicle?.others.claimOfflineDamage(id: id) }
        } else if !isPassenger{groundVehicle?.exit()}
        passengerSeat=nil;passengerFrame=nil;passengerAccumulator=0
        driving = false
        currentVehicleID = nil
        drivingSpeed = 0
        flightVerticalSpeed = 0
        vehiclePitch = 0
        vehicleFallbackRoll = 0
        activeModelOrigin = 0
        pendingVehicleSnapshot=nil;entryFlightKit=nil;pendingLegacyVehicleMotion=nil
        climb=nil;climbPhase=nil;pendingClimbPull=false;pendingClimbDrop=false;airGrabTicks=0;pendingClimbRelease=nil
        activeVehicleModel = ""
        activeHandling = nil
        vehicleKind = "car"
        if let placedFeet {
            camera=placedFeet
            if let exactFeet {heading=exactFeet.heading;actorHeading=exactFeet.heading}
            else {actorHeading=heading}
            verticalSpeed=0
            character?.reset(feet:camera,active:true,grounded:rollout != nil);characterActive=true
            if !forced {footAnimator?.resetMovementTask()}
        } else {
            camera.x += cos(heading) * 2.5
            camera.y -= sin(heading) * 2.5
            if falling { verticalSpeed = -1 }
            else { camera.z = collision?.height(x: camera.x, y: camera.y,near: camera.z - 1.1) ?? camera.z - 1.1 }
            actorHeading = heading
        }
        beginFootExitBlend(allow:!forced && exactFeet != nil && placedFeet != nil,riderModel:blendModel)
        ownRiderPlayback=nil;ownRiderPrevious=nil;ownRiderCapture=nil;ownRiderFeet=nil
        headingContinuity.reset(facing:Double(actorHeading),locomotion:footLocomotion);footAnimationFrame = nil
        if let rollout {
            _ = footAnimator?.rollOut(Double(rollout.side))
            primeFootExitAnimation()
        } else if !forced,exactFeet != nil {primeFootExitAnimation()}
        if footAnimationFrame==nil {pedestrian.perform("car_getout_lhs", duration: 1.0)}
        footAirTime = 0;footAirFall = 0;footAirFell=false;footJumped = false;footJumpMinimum=0;footLaunchRemaining=nil;footAirVelocity = .zero
        if let rollout {
            footLocomotion.setKnockMomentum(SIMD3<Double>(SwiftRapierWorld.gtaToRapier(rollout.velocity)))
            footAirVelocity = SIMD2(Double(rollout.velocity.x), Double(rollout.velocity.y))
        }
        let resumed=gameCamera.resumeFoot(from:gameCameraFrame,fallbackHeading:heading,fallbackPitch:cameraPitch,transition:!forced && exactFeet != nil,bike:exitCameraBike)
        heading=resumed.x;cameraPitch=resumed.y
        cameraWasDriving=false
        if let forcedFeet {
            camera=forcedFeet;verticalSpeed=0
            character?.reset(feet:camera,active:true,grounded:false);characterActive=true
            prepareFootAnimation();cancelGameplayInput();personalFlight.stop()
            crouching=false
            if wrecked {
                if health>0 {
                    footDeathKind="koFront";pendingFootHit=nil;health=0
                    if let onLocalFatal{onLocalFatal(51)}else{onLocalHealth?(0)}
                    footAnimator?.die("koFront")
                } else if footAnimator?.dead != true {footAnimator?.die(footDeathKind ?? "koFront")}
                return true
            }
            if water {footAnimator?.resetMovementTask();return true}
            guard let ejection else{return true}
            footLocomotion.setKnockMomentum(ejection.velocity)
            let damage=Int(min(200,max(0,ceil(ejection.force*0.05))))
            if damage>0 {
                if let onLocalDamage{onLocalDamage(min(200,max(0,ejection.force*0.05)),0)}
                else if let onLocalImpact {onLocalImpact(damage)}
                else {health=max(0,health-damage);onLocalHealth?(health)}
            }
            if health>0 {
                let side=NativeFootLocomotion.supportKnockSide(velocity:ejection.velocity,heading:Double(actorHeading))
                _ = footAnimator?.knock(["koSkidBack","koSpinR","koSkidFront","koSpinL"][side])
            } else {footAnimator?.die("koFront")}
        }
        return true
    }

    /// Despawning/losing ownership must not manufacture a parked body or play
    /// a queued exit after the old vehicle has already ceased to exist.
    private func discardOwnedVehicle() {
        ownFootEntryCapture=nil;boardingCameraAnchor=nil
        cancelOfflineVehicleCapture()
        vehicleCoupling?.setOwnedVehicle(nil)
        groundVehicle?.exit()
        passengerSeat=nil;passengerFrame=nil;passengerAccumulator=0
        driving=false;currentVehicleID=nil;drivingSpeed=0;flightVerticalSpeed=0
        vehiclePitch=0;vehicleFallbackRoll=0;activeModelOrigin=0;pendingVehicleSnapshot=nil;entryFlightKit=nil;pendingLegacyVehicleMotion=nil
        activeVehicleModel="";activeHandling=nil;vehicleKind="car"
        pendingVehicleExit=nil;pendingExitPlacement=nil;vehicleExitSerial &+= 1
        ownRiderPlayback=nil;ownRiderPrevious=nil;ownRiderCapture=nil;ownRiderFeet=nil
        ownRiderAnimation=nil;vehicleHorn=false;vehicleSiren=false;steeringInput=0
        vehicleWorkingControl=0;vehicleHop=false
        riderDoorHolds.removeAll()
    }

    @discardableResult func removeVehicle(id:String)->Bool {
        vehicleCoupling?.removeVehicle(id)
        groundVehicle?.removeOtherVehicle(id:id)
        remoteVehicles.removeAll{$0.id==id}
        guard currentVehicleID==id else{return false}
        releaseServerSeat(at: camera)
        return true
    }

    func releaseServerVehicle(useStandingPose: Bool = false) {
        guard driving else { return }
        // Resolve the exit before relinquishing the occupied hull to the server.
        let recovery = installedWalkSafeFeet ?? entryOrigin
        let standing = useStandingPose && ownRiderPlayback?.state == .stood ? ownRiderFeet : nil
        if case .ready(let feet?) = resolveVehicleExit(wanted: standing?.position, requireClearance: true, animatedExit: standing != nil) {
            let pose = standing != nil ? ownRiderPrevious:nil
            let model = standing != nil ? footExitRiderModel():nil
            releaseServerSeat(at: feet, facing: standing?.heading, transition:standing != nil)
            if standing != nil {
                beginFootExitBlend(allow:true,riderModel:model,pose:pose)
                primeFootExitAnimation()
            }
        } else {
            releaseServerSeat(at: recovery)
        }
    }

    private func releaseServerSeat(at feet: SIMD3<Float>, facing: Float? = nil, transition:Bool=false) {
        let previousView=gameCameraFrame,exitCameraBike=vehicleKind=="bike" || vehicleKind=="bicycle"
        discardOwnedVehicle()
        actorHeading = facing ?? heading
        // Teleport clears obsolete foot anchors; seed the mode handoff AFTER
        // that reset, otherwise the server seat release destroys it again.
        teleport(x:feet.x,y:feet.y,z:feet.z)
        let resumed=gameCamera.resumeFoot(from:previousView,fallbackHeading:heading,fallbackPitch:cameraPitch,
            transition:transition,bike:exitCameraBike)
        heading=resumed.x;cameraPitch=resumed.y;cameraWasDriving=false
    }

    private func clearMultiplayerPresentation() {
        vehicleRigStates.removeAll();vehicleRigTimes.removeAll();vehicleRigSpins.removeAll()
        vehicleThermalStates.removeAll();vehicleThermalHot.removeAll()
        remoteRiderPlayback.removeAll();remoteRiderActions.removeAll()
        remoteRiderCapture.removeAll();remoteRiderPrevious.removeAll();remoteRiderFootHandoff.reset();remoteRiderAnimations.removeAll()
        remoteDriveByAnimations.removeAll()
        remoteDriverDriveByAnimations.removeAll()
        remoteFootAnimations.removeAll();remoteBikeAnimations.removeAll()
        remoteBikeSamples.removeAll();remoteBikeFrames.removeAll()
        flightCanopyPoses.removeAll();flightCanopyLanded.removeAll();flightAudioVoices.removeAll()
        lastRiderDraw=0;riderPoseClock.reset();remoteServerTimeOffsetMilliseconds=nil
        weaponEffects.clear();particleEffects?.clear();blasts.removeAll();gameCamera.cancelShake()
        ordinaryShotEffects.clear();ordinaryShotKindsReported=[];ordinaryShotDrawReported=false
        localShots.clear();localShotKindsReported=[];localShotVehicles.removeAll();localShotPeople.removeAll();localShotVehicleSource=nil
        humanShots.clear();humanShotPathsReported=[]
        for event in remoteGunAudio.clear(){onRemoteGunAudio?(event)}
        weaponFlashes.clear()
    }

    /// A new server peer owns a new world baseline. Discard the previous
    /// owned vehicle without an exit animation, parking packet or side offset.
    /// The subsequent hello applies the self-hosted server's spawn policy.
    func resetMultiplayerSession() {
        legacyNetworkCamera = nil
        localHitReaction.reset();footDeathKind=nil;pendingFootHit=nil
        setVehicleCouplingConnection(nil)
        discardOwnedVehicle()
        groundVehicle?.clearOtherVehicles()
        remotePlayers=[];remoteVehicles=[]
        resetAmbientTrafficSession()
        synchronizeProjectiles([])
        clearMultiplayerPresentation()
        personalFlight.wear(false);hasParachute=false
        cancelReloadAnimation()
        teleport(x:camera.x,y:camera.y,z:camera.z)
    }

    /// SetPlayerFacingAngle changes pedestrian yaw. The vehicle and ledge own
    /// their constrained transforms; an angle RPC cannot move either support.
    func setLegacyPlayerFacing(_ angle: Float) {
        guard angle.isFinite, !driving, climb == nil else { return }
        let facing = NativeHeadingContinuity.canonical(Double(angle))
        footLocomotion.turn(by: NativeHeadingContinuity.difference(facing, from: footLocomotion.heading))
        actorHeading = Float(facing)
        personalFlight.setFacing(-facing)
    }

    func teleport(x: Float, y: Float, z: Float, direction: Float? = nil) {
        ownFootEntryCapture=nil;boardingCameraAnchor=nil
        guard x.isFinite,y.isFinite,z.isFinite,direction?.isFinite != false else{return}
        ownFootExitBlend=nil
        pendingFootHit=nil
        ownCameraVisibility.reset()
        pendingVehicleSnapshot=nil;entryFlightKit=nil;pendingLegacyVehicleMotion=nil
        climb=nil;climbPhase=nil;pendingClimbPull=false;pendingClimbDrop=false;airGrabTicks=0;pendingClimbRelease=nil
        swimController.stop();swimming = false;underwater = false;lastFootVelocity = .zero
        particleEffects?.endTreading()
        personalFlight.stop();pendingParachuteOpen=false;pendingDive=false;pendingSwimJump=false
        cancelGameplayInput();clearAction();footAnimator?.resetMovementTask()
        characterActive = false; pendingNativeJump = 0
        camera = SIMD3(x, y, z)
        character?.reset(feet:camera,active:false)
        if let direction { heading = direction; actorHeading = direction }
        headingContinuity.reset(facing:Double(actorHeading),locomotion:footLocomotion)
        footAnimationFrame=nil;footAirTime=0;footAirFall=0;footAirFell=false;footJumped=false
        footJumpMinimum=0;footLaunchRemaining=nil;footAirVelocity = .zero;footSprintPace=0
        gameCamera.resetFoot(heading:heading,pitch:cameraPitch);gameCameraFrame=nil
        groundVehicle?.teleport(modelPosition: camera, heading: heading)
        verticalSpeed = 0
        loadNearby()
    }

    func loadNearby() {
        if installedSection != nil { return }
        refreshWorldSharpSource()
        // The far mesh is divided into sixteen 4×4 blocks. Detailed cells are
        // 375 m squares with a 16-column grid and origin (-3000, -3000).
        let anchor=scenePosition
        let gx = max(0, min(15, Int(floor((anchor.x + 3000) / 375))))
        let gy = max(0, min(15, Int(floor((anchor.y + 3000) / 375))))
        let detail = gy * 16 + gx
        let indoors = isInterior
        let prefix = indoors ? "i" : "c"
        activeDetail = "\(prefix)\(detail)"
        var detailNames: Set<String> = []
        // Preload and draw the adjacent cells before crossing their edges.
        // A late collision response must not leave the player without a floor.
        for dx in [Float(-90), 0, 90] { for dy in [Float(-90), 0, 90] {
            let x = max(0, min(15, Int(floor((anchor.x + 3000 + dx) / 375))))
            let y = max(0, min(15, Int(floor((anchor.y + 3000 + dy) / 375))))
            let number = y * 16 + x
            if !indoors || insideCells.contains(number) { detailNames.insert("\(prefix)\(number)") }
        } }
        activeDetails = detailNames
        if collisionScene != indoors {collisionScene=indoors;collisionRequests.reset()}
        var physicalNames=detailNames
        if legacyCameraSample?.active == true && !legacySpectating {
            // A remote scripted camera must not unload the floor beneath a
            // still-live local actor or vehicle.
            for dx in [Float(-90),0,90]{for dy in [Float(-90),0,90]{
                let x=max(0,min(15,Int(floor((camera.x+3000+dx)/375))))
                let y=max(0,min(15,Int(floor((camera.y+3000+dy)/375))))
                let number=y*16+x
                if !indoors || insideCells.contains(number){physicalNames.insert("\(prefix)\(number)")}
            }}
        }
        desiredPhysicsCells=collisionRequests.retained(now:ProcessInfo.processInfo.systemUptime,visible:physicalNames)
        // The camera sits behind the player; draw the adjacent 1.5 km blocks
        // as well so a block edge never cuts across the horizon.
        var far: Set<String> = []
        for dx in [Float(-750), 0, 750] {
            for dy in [Float(-750), 0, 750] {
                let tx = max(0, min(3, Int(floor((anchor.x + 3000 + dx) / 1500))))
                let ty = max(0, min(3, Int(floor((anchor.y + 3000 + dy) / 1500))))
                far.insert("t\(ty * 4 + tx)")
            }
        }
        if indoors { far = [] }
        activeFar = far
        meshes = meshes.filter { detailNames.contains($0.key) || far.contains($0.key) }
        worldSharpBase=worldSharpBase.filter{detailNames.contains($0.key)}
        collisions = collisions.filter { desiredPhysicsCells.contains($0.key) }
        groundVehicle?.retainCells(desiredPhysicsCells)
        retireUnretainedCollisionLoads();synchronizeWorldCellIntents()
        for name in far { load(name: name) }
        for name in detailNames { load(name: name) }
        for name in desiredPhysicsCells {loadCollision(name:name)}
    }

    private func synchronizeCollisionResourceSource() {
        let source=fixedCJSourceIdentity()
        guard collisionResourceSource != source else{return}
        let retired=collisionResourceSource != nil
        collisionResourceSource=source
        collisionLoadTokens.removeAll();collisionLoadTasks.removeAll()
        collisionLoading.removeAll();collisionRetryAfter.removeAll()
        if retired {
            collisions.removeAll();groundVehicle?.retainCells([])
            collisionRequests.reset()
        }
        // Revoke tickets before cancel(), which may immediately complete a
        // transport. Body/vehicle/object ownership stays with its own owner.
        collisionCellLoader.reset()
    }
    private func loadCollision(name:String) {
        synchronizeCollisionResourceSource()
        guard collisions[name]==nil,!collisionLoading.contains(name),
              Date()>=(collisionRetryAfter[name] ?? .distantPast),let server else{return}
        let source=fixedCJSourceIdentity(),token=UUID()
        collisionLoading.insert(name);collisionLoadTokens[name]=token
        let configuration=groundVehicle?.cellConfiguration(name)
        let task=collisionCellLoader.load(url:server.path("game/world/\(name).col.bin"),configuration:configuration) { [weak self] result in
            guard let self,self.fixedCJSourceIdentity()==source,self.collisionResourceSource==source,
                  self.collisionLoadTokens[name]==token else{return}
            self.collisionLoadTokens.removeValue(forKey:name);self.collisionLoadTasks.removeValue(forKey:name)
            self.collisionLoading.remove(name)
            guard self.desiredPhysicsCells.contains(name) else{return}
            // A physics-material update during preparation requires a fresh
            // snapshot, not installation using the old grouping policy.
            guard self.groundVehicle?.cellConfiguration(name)==configuration else{return}
            do {
                let prepared=try result.get()
                if let ground=prepared.ground {
                    guard self.groundVehicle?.installCell(name,data:prepared.data,prepared:ground)==true else {
                        self.collisionRetryAfter[name]=Date().addingTimeInterval(5);return
                    }
                }else{self.groundVehicle?.deferCellData(name,data:prepared.data)}
                self.collisions[name]=prepared.collision
            }catch{self.collisionRetryAfter[name]=Date().addingTimeInterval(5)}
        }
        collisionLoadTasks[name]=task
    }

    private func retireWorldCellRequests() {
        worldCellTokens.removeAll();worldCellTaskIDs.removeAll();loading.removeAll();retryAfter.removeAll()
        worldCellLoader.reset()
    }
    private func synchronizeWorldCellIntents() {
        var wanted=Dictionary(uniqueKeysWithValues:activeFar.map{($0,0)})
        for name in activeDetails{wanted[name]=name==activeDetail ? 2:1}
        for name in Array(worldCellTokens.keys)where wanted[name]==nil {
            worldCellTokens.removeValue(forKey:name);worldCellTaskIDs.removeValue(forKey:name);loading.remove(name)
        }
        worldCellLoader.updateWanted(wanted)
    }
    private func retireUnretainedCollisionLoads() {
        var retired:[UUID]=[]
        for name in Array(collisionLoadTasks.keys)where !desiredPhysicsCells.contains(name) {
            collisionLoadTokens.removeValue(forKey:name);collisionLoading.remove(name)
            if let id=collisionLoadTasks.removeValue(forKey:name){retired.append(id)}
        }
        for id in retired{collisionCellLoader.cancel(id)}
    }
    private func load(name:String) {
        guard meshes[name]==nil,!loading.contains(name),Date()>=(retryAfter[name] ?? .distantPast),let server else{return}
        let source=fixedCJSourceIdentity(),token=UUID()
        guard worldSharpSource==source else{return}
        loading.insert(name);worldCellTokens[name]=token
        onStatus?("LOADING CITY: \(name.uppercased())")
        let id=worldCellLoader.load(name:name,bin:server.path("game/world/\(name).bin"),png:server.path("game/world/\(name).png"),
            cellSize:name.hasPrefix("t") ? 64:128,device:device,priority:name==activeDetail ? 2:name.hasPrefix("t") ? 0:1){[weak self]result in
            guard let self,self.fixedCJSourceIdentity()==source,self.worldSharpSource==source,self.worldCellTokens[name]==token else{return}
            self.worldCellTokens.removeValue(forKey:name);self.worldCellTaskIDs.removeValue(forKey:name);self.loading.remove(name)
            guard name.hasPrefix("t") ? self.activeFar.contains(name):self.activeDetails.contains(name)else{return}
            do {
                let value=try result.get()
                self.meshes[name]=Mesh(vertices:value.vertices,indices:value.indices,indexCount:value.indexCount,atlas:value.atlas)
                if let center=value.center {
                    self.worldSharpBase[name]=WorldSharpBase(layers:value.layers,mapping:value.sharpLayers,source:source,indices:value.indexCount,center:center)
                    self.loadWorldSharpIfNeeded()
                }
                self.onStatus?("CITY READY: \(name.uppercased())")
            }catch {
                self.retryAfter[name]=Date().addingTimeInterval(5)
                self.onStatus?("CITY DATA ERROR: \(error.localizedDescription)")
            }
        }
        worldCellTaskIDs[name]=id
    }

    /// All state here belongs to the renderer's main-thread scene. Only the
    /// bounded decoder and GPU upload run off-main; no stale result may publish.
    private func refreshWorldSharpSource() {
        synchronizeCollisionResourceSource()
        let source=fixedCJSourceIdentity()
        if worldSharpSource != source {
            retireWorldCellRequests()
            worldSharpIndexTask?.cancel();worldSharpIndexTask=nil
            worldSharpTicket?.cancel();worldSharpTicket=nil;worldSharpGPU=nil;worldSharpName=nil
            worldSharpManifest=nil;worldSharpBase.removeAll();worldSharpRetry.removeAll();worldLOD=nil
            worldSharpIndexReady=false;worldSharpIndexRetry = .distantPast
            if worldSharpSource != nil{meshes.removeAll()}
            worldSharpSource=source
        }
        guard !worldSharpIndexReady,worldSharpIndexTask==nil,Date()>=worldSharpIndexRetry,let server else{return}
        let task=NativeResourceTransport.boundedDataTask(with:server.path("game/world/index.json"),maximumBytes:2*1024*1024){[weak self] data,response,_ in
            guard let data,(response as?HTTPURLResponse)?.statusCode==200,
                  let document=try? JSONSerialization.jsonObject(with:data) as? [String:Any],
                  let rows=document["water"] as? [[NSNumber]] else {
                DispatchQueue.main.async {
                    guard let self,self.worldSharpSource==source,self.fixedCJSourceIdentity()==source else{return}
                    self.worldSharpIndexTask=nil;self.worldSharpIndexRetry=Date().addingTimeInterval(5)
                };return
            }
            let water=NativeWorldWater(rows:rows.map{$0.map(\.floatValue)})
            let cells=(document["inside"] as? [String:Any])?["cells"] as? [[String:Any]] ?? []
            let inside=Set(cells.compactMap{$0["cell"] as? Int})
            let sharp=try? NativeWorldSharpManifest(data:data)
            let lod=try? NativeWorldLOD(data:data)
            DispatchQueue.main.async {
                guard let self,self.worldSharpSource==source,self.fixedCJSourceIdentity()==source else{return}
                self.worldSharpIndexTask=nil;self.worldSharpIndexReady=true;self.worldSharpManifest=sharp
                self.worldLOD=lod
                self.worldWater=water;self.waterMesh=self.makeWater(water);self.insideCells=inside
                self.loadNearby()
            }
        }
        worldSharpIndexTask=task;task.resume()
    }
    private func loadWorldSharpIfNeeded() {
        let name=activeDetail,source=fixedCJSourceIdentity()
        if worldSharpName != name {
            worldSharpTicket?.cancel();worldSharpTicket=nil;worldSharpGPU=nil;worldSharpName=name
        }
        guard worldSharpPipeline != nil,worldSharpSource==source,worldSharpGPU==nil,worldSharpTicket==nil,
              Date()>=(worldSharpRetry[name] ?? .distantPast),let server,
              let entry=worldSharpManifest?.entries[name],entry.sharpLayers>0,
              let base=worldSharpBase[name],base.source==source,base.layers==entry.layers,
              let layout=try? NativeWorldSharpLayout(baseLayers:base.layers,mapping:base.mapping,
                sharpLayers:entry.sharpLayers,width:2048,height:((entry.sharpLayers+7)/8)*256) else{return}
        let ticket=NativeWorldSharpTicket();worldSharpTicket=ticket
        worldSharpLoader.load(url:server.path("game/world/\(name).hd.png"),layout:layout,device:device,queue:queue,ticket:ticket){[weak self] result in
            guard let self,!ticket.isCancelled,self.worldSharpTicket === ticket,self.worldSharpName==name,
                  self.activeDetail==name,self.worldSharpSource==source,self.fixedCJSourceIdentity()==source else{return}
            self.worldSharpTicket=nil
            switch result {
            case .success(let textures):self.worldSharpGPU=textures
            case .failure:self.worldSharpRetry[name]=Date().addingTimeInterval(30)
            }
        }
    }

    var server: ServerAddress? {didSet{
        if oldValue != server {synchronizeCollisionResourceSource();synchronizeLegacyStockSource();invalidatePedAtlasSourceIfChanged();reloadAmbientPedestrianSourceIfChanged();reloadAmbientTrafficSourceIfChanged();actorSelection.cancel();fixedCJ?.reset();fixedCJ=nil;if needsFixedCJ{ensureFixedCJ()}}
    }}

    deinit {ambientRoadTask?.cancel();ambientPathTask?.cancel();for task in legacyStockMetadataTasks.values{task.cancel()};for task in legacyTextureTasks.values{task.cancel()};worldSharpIndexTask?.cancel();worldSharpTicket?.cancel();pedAtlasLoader.cancelAll();if let fixedCJObserver{NativeResourceStore.shared.removeObserver(fixedCJObserver)}}
    private var needsFixedCJ:Bool {
        localSkin==0 || pendingLocalSkin==0 || pendingLegacySkin==0 || remotePlayers.contains(where:{$0.skin==0})
    }
    private func fixedCJSourceIdentity()->String {
        let binding=NativeResourceStore.shared.runtimeBinding
        return [hostedPopulationConnection?.origin.display ?? server?.display ?? "",binding.generation.uuidString,binding.mode.rawValue,
            binding.contentID ?? "",binding.developmentOrigin ?? "",binding.playable ? "ready":"unverified"].joined(separator:"|")
    }
    private func reloadAmbientPedestrianSourceIfChanged() {
        guard ambientPathSource != nil,ambientPathSource != fixedCJSourceIdentity()else{return}
        let level=ambientPedestrians.level,hash=ambientPedestrians.pathsHash
        ambientPedestrians.reset();configureAmbientPedestrians(level:level,paths:hash)
    }
    func configureAmbientPedestrians(level:Double,paths:String?) {
        let previousHash=ambientPedestrians.pathsHash
        let needed=ambientPedestrians.configure(level:level,paths:paths)
        guard ambientPedestrians.level>0,let hash=ambientPedestrians.pathsHash else {
            ambientPathPreparing=false;ambientPathToken=UUID();ambientPathTask?.cancel();ambientPathTask=nil;ambientPathSource=nil
            ambientPathRetryAfter=0
            presentedAmbientPedestrians=[];ambientAnimations.removeAll();ambientGround.removeAll();releasedTrafficDrivers.removeAll();releasedTrafficBlends.removeAll();ambientBodies?.removeAll();return
        }
        let source=fixedCJSourceIdentity()
        guard needed || source != ambientPathSource else{return}
        // Repeated hello does not replace a live load for the same resource.
        if ambientPathTask != nil || ambientPathPreparing,ambientPathSource==source,previousHash==hash{return}
        let now=ProcessInfo.processInfo.systemUptime
        if ambientPathSource==source,previousHash==hash,now<ambientPathRetryAfter{return}
        ambientPathToken=UUID();let token=ambientPathToken
        ambientPathPreparing=false;ambientPathTask?.cancel();ambientPathTask=nil;ambientPathSource=source
        ambientPathRetryAfter=now+5
        presentedAmbientPedestrians=[];ambientAnimations.removeAll();ambientGround.removeAll();releasedTrafficDrivers.removeAll();releasedTrafficBlends.removeAll()
        ambientBodies?.removeAll()
        if usesInstalledGameplay, let section = installedSection {
            ambientPathPreparing = true
            section.matchingHostedPaths(hash) { [weak self, weak section] paths in
                guard let self, self.ambientPathToken == token else { return }
                self.ambientPathPreparing = false
                guard let section, self.installedSection === section, self.fixedCJSourceIdentity() == source,
                      self.ambientPedestrians.pathsHash == hash, self.ambientPedestrians.level > 0 else {
                    self.ambientPathRetryAfter = 0
                    return
                }
                if let paths, self.ambientPedestrians.install(paths) {
                    self.ambientPathRetryAfter = 0
                } else {
                    self.requestHostedPaths(hash: hash, source: source, token: token)
                }
            }
            return
        }
        requestHostedPaths(hash: hash, source: source, token: token)
    }

    private func requestHostedPaths(hash: String, source: String, token: UUID) {
        guard let origin = hostedPopulationConnection?.origin ?? server else { return }
        var pathURL=URLComponents(url:origin.path("game/world/paths.bin"),resolvingAgainstBaseURL:false)
        pathURL?.queryItems=[URLQueryItem(name:"v",value:hash)]
        guard let url=pathURL?.url else{return}
        let complete: NativeResourceTransport.Completion = { [weak self] data, response, error in
            let graph:NativeAmbientPedestrianPaths?
            if error==nil,(response as? HTTPURLResponse)?.statusCode==200,let data {
                graph=try? NativeAmbientPedestrianPaths(data:data,expectedCRC:hash)
            }else{graph=nil}
            DispatchQueue.main.async{[weak self]in
                guard let self,self.ambientPathToken==token,self.fixedCJSourceIdentity()==source,
                      self.ambientPedestrians.pathsHash==hash else{return}
                self.ambientPathTask=nil
                if let graph,self.ambientPedestrians.install(graph){self.ambientPathRetryAfter=0}
                else{
                    self.ambientPathRetryAfter=ProcessInfo.processInfo.systemUptime+5
                    self.onStatus?("PEDESTRIAN PATHS UNAVAILABLE OR DIFFERENT FROM SERVER")
                }
            }
        }
        let limit = NativeAmbientPedestrianPaths.maximumBytes
        let request = hostedPopulationConnection?.request(URLRequest(url: url), limit, complete)
            ?? NativeResourceTransport.boundedDataTask(with: url, maximumBytes: limit, completionHandler: complete)
        ambientPathTask=request;request.resume()
    }
    func receiveAmbientPedestrians(_ event:NativeAmbientPedestrianProtocol.Event,serverNow:Double,received:Double) {
        ambientPedestrians.receive(event,serverNow:serverNow,received:received)
    }
    func advanceAmbientPedestrians(at time: Double, active: Bool, offlineDelta: Double = 0) {
        if let civilians = installedCivilianPopulation, let collision = installedSectionCollision {
            if installedOffline && !active { return }
            if installedOffline && health <= 0 { civilians.clearWantedLevel() }
            let suspect = installedOffline && health > 0 ? SIMD3<Double>(position) : nil
            if installedOffline, installedPedestrianVehicleContact == nil, let world = groundVehicle?.world {
                installedPedestrianVehicleContact = NativePedestrianVehicleContact(world: world)
            }
            let vehicles = (groundVehicle?.otherColliders ?? []).union(groundVehicle?.chassisColliders ?? [])
                .union(ambientTrafficBodies?.colliders ?? [])
            var excluded = vehicles
            if let character { excluded.formUnion([character.queries.walker, character.queries.probe]) }
            let hazardContact: ((SIMD3<Double>) -> NativeInstalledCivilianPopulation.HazardContact)? = installedOffline ? { [self] point in
                let feet = SIMD3<Float>(point)
                let water = worldWater?.height(x: feet.x, y: feet.y, z: feet.z)
                let submerged = water.map { $0 > feet.z + 1 } ?? false
                let flame = submerged ? nil : weaponEffects.flameContact(atFeet: feet, visible: hasClearShot)
                return .init(flame: flame != nil,
                             gas: !submerged && weaponEffects.gassed(atFeet: feet, visible: hasClearShot),
                             submerged: submerged, flameSource: flame?.owner)
            } : nil
            civilians.step(time: installedOffline ? installedPopulationSeconds : time,
                            focus: SIMD3<Double>(position), hour: Double(gameHour), weekend: gameWeekend, area: installedGameplayArea,
                            active: active, ground: { point in
                guard let floor = collision.support(near: SIMD3<Float>(point), above: 0.5, below: 1.4,
                                                    excluding: excluded) else { return nil }
                if installedOffline, !vehicles.isEmpty, let world = groundVehicle?.world {
                    let center = SwiftRapierWorld.gtaToRapier(floor + SIMD3(0, 0, 0.86))
                    let overlaps = world.intersections(center: center, halfHeight: 0.53, radius: 0.24)
                    if overlaps.contains(where: { vehicles.contains($0.id) }) { return nil }
                }
                return SIMD3<Double>(floor)
            }, displaced: installedPedestrianVehicleContact.map { contacts -> NativeInstalledCivilianPopulation.Displacement in
                let observers = (ambientBodies?.colliders ?? [])
                    .union(character.map { [$0.queries.walker, $0.queries.probe] } ?? [])
                return { feet, motion, stance in
                    let source: UInt64?
                    let falling: Bool
                    switch stance {
                    case .down(let body, let inAir): source = body; falling = inAir
                    case .standing: source = nil; falling = false
                    }
                    let start = SIMD3<Float>(feet)
                    return contacts.displacedFeet(from: start, by: SIMD3<Float>(motion),
                                                   awayFrom: source, excluding: observers) { point in
                        let movement = SIMD3(point.x - start.x, point.y - start.y, 0)
                        let distance = simd_length(movement)
                        let direction = distance > 0.0001 ? movement / distance : SIMD3(0, 0, -1)
                        let required = distance > 0.0001 ? distance : 1
                        let covered = collision.residentCoveredDistance(from: start, direction: direction, distance: required)
                        guard covered >= required - 0.0001 else { return nil }
                        if let floor = collision.support(near: point, above: falling ? 0.08 : 0.3,
                                                         below: falling ? 0.025 : 0.45, excluding: excluded) {
                            return .init(feet: floor)
                        }
                        guard source != nil, let lower = collision.floorBelow(point, excluding: excluded), lower.walkable,
                              lower.point.z < point.z - 0.025 else { return nil }
                        return .init(feet: point, supported: false)
                    }.map { .init(feet: SIMD3<Double>($0.feet), supported: $0.supported) }
                }
            }, policeSuspect: suspect, policeVehicleDoor: offlineVehicleArrestAccess.map { SIMD3<Double>($0.feet) },
               roadPolice: suspect.map { roadPoliceContact(at: $0) } ?? .init(),
               policeModelLoaded: installedCivilianModelLoaded, policeSight: hasClearShot,
               gravity: groundVehicle?.world.verticalGravityAcceleration ?? 20, walkSpeed: { [self] id in
                guard let name = pedModels[String(id)], let actor = installedActors[name]?.source else { return nil }
                return actor.locomotion.pathSpeed(in: actor.library)
            }, runSpeed: { [self] id in
                guard let name = pedModels[String(id)], let actor = installedActors[name]?.source else { return nil }
                return actor.locomotion.runningPath(in: actor.library)?.speed
            }, turningRate: { [self] id in
                guard let name = pedModels[String(id)] else { return nil }
                return installedSection?.pedestrianTurningRate(model: name)
            }, lookDuration: { [self] id in
                guard let name = pedModels[String(id)], let actor = installedActors[name]?.source else { return nil }
                return actor.library.duration(of: actor.locomotion.crossingClip)
            }, hazardContact: hazardContact, reactionDuration: { [self] id, clip in
                guard let name = pedModels[String(id)] else { return nil }
                return installedActors[name]?.source.library.duration(of: clip)
            })
            if installedOffline, active {
                advanceOfflineSidearms(civilians, delta: offlineDelta)
                advanceOfflineNightsticks(civilians)
            }
            if ambientBodies == nil, let world = groundVehicle?.world {
                ambientBodies = NativeAmbientPedestrianBodies(world: world)
            }
            let actors = civilians.walkers.compactMap { walker -> (id: UInt64, feet: SIMD3<Double>)? in
                guard walker.health > 0, !walker.isDown,
                      let name = pedModels[String(walker.model)], installedActors[name] != nil else { return nil }
                return (walker.id, walker.feet)
            }
            ambientBodies?.synchronizeInstalled(actors, near: position, enabled: active && !driving)
            character?.otherColliders = (groundVehicle?.otherColliders ?? []).union(ambientBodies?.colliders ?? [])
                .union(ambientTrafficBodies?.colliders ?? [])
            return
        }
        // A transient graph transfer/verification failure must not disable
        // population for the remainder of this connection. Retry only while
        // active, with one request and a monotonic backoff. Source changes and
        // disable still cancel their old callback through the existing token.
        if active,server != nil || hostedPopulationConnection != nil,ambientPedestrians.level>0,ambientPedestrians.graph==nil,
           ambientPathTask==nil,time>=ambientPathRetryAfter {
            configureAmbientPedestrians(level:ambientPedestrians.level,paths:nil)
        }
        var rates:[UInt16:Double]=[:]
        let frames=ambientPedestrians.frames(at:time,near:SIMD3<Double>(camera),active:active,turningRate:{skin in
            if let value=rates[skin]{return value}
            guard let name=self.pedModels[String(skin)],let library=self.skeletalLibrary,
                  let style=self.footStyle(for:name,library:library) else{return 6.5}
            let value=style.turn
            rates[skin]=value;return value
        })
        let live=Set(frames.map(\.id))
        ambientAnimations=ambientAnimations.filter{live.contains($0.key)}
        ambientGround=ambientGround.filter{live.contains($0.key)}
        presentedAmbientPedestrians=frames.map{frame in
            let identity="\(frame.skin):\(frame.seed):\(frame.generation)",point=frame.position
            var z=point.z
            if let floor=collision?.height(x:Float(point.x),y:Float(point.y),near:Float(point.z+2),maxDrop:5) {
                if let before=ambientGround[frame.id],before.identity==identity,time>=before.time,time-before.time<=0.5 {
                    z=before.z+(Double(floor)-before.z)*(1-exp(-12*(time-before.time)))
                }else{z=Double(floor)}
            }
            ambientGround[frame.id]=(identity,z,time)
            return .init(id:frame.id,skin:frame.skin,seed:frame.seed,flags:frame.flags,position:SIMD3(point.x,point.y,z),
                velocity:frame.velocity,heading:frame.heading,state:frame.state,
                generation:frame.generation,admittedAt:frame.admittedAt,waitingLinkKind:frame.waitingLinkKind)
        }
        if ambientBodies==nil,let world=groundVehicle?.world{ambientBodies=NativeAmbientPedestrianBodies(world:world)}
        ambientBodies?.synchronize(presentedAmbientPedestrians,near:camera,enabled:active && !driving)
        character?.otherColliders=(groundVehicle?.otherColliders ?? []).union(ambientBodies?.colliders ?? []).union(ambientTrafficBodies?.colliders ?? [])
    }
    private func resetAmbientTrafficSession() {
        #if DEBUG
        trafficVehicleDrawn.removeAll()
        #endif
        ambientRoadPreparing=false;nearbyHostedCars.removeAll();ambientRoadToken=UUID();ambientRoadTask?.cancel();ambientRoadTask=nil
        ambientRoadRetryAfter=0;ambientTraffic.reset();presentedAmbientTraffic=[]
        ambientTrafficBodies?.removeAll()
        cancelTrafficOccupantLoad()
        trafficGangs=[];trafficOccupantSeats=[];resetTrafficRiderOwners();trafficOccupantDrawn=[:]
    }
    private func resetTrafficRiderOwners() {
        trafficRiderOwners.removeAll();trafficRiderRetention.reset()
        trafficPedestrianArrivals.removeAll();trafficRiderDestinations.removeAll();trafficRiderClaimed.removeAll()
    }
    private func cancelTrafficOccupantLoad() {
        trafficOccupantToken=UUID();trafficOccupantTask?.cancel();trafficOccupantTask=nil
        trafficOccupantSource=nil;trafficOccupantRetryAfter=0
    }
    private func loadTrafficOccupantsIfNeeded() {
        guard ambientTraffic.traffic.level>0,let origin=hostedPopulationConnection?.origin ?? server else{return}
        let source=fixedCJSourceIdentity(),now=ProcessInfo.processInfo.systemUptime
        if let pendingSource=trafficOccupantSource,pendingSource != source{cancelTrafficOccupantLoad()}
        guard trafficOccupantCatalog?.source != source else{return}
        if trafficOccupantSource==source {
            if trafficOccupantTask != nil || now<trafficOccupantRetryAfter{return}
        }
        cancelTrafficOccupantLoad();trafficOccupantSource=source
        let token=trafficOccupantToken;trafficOccupantRetryAfter=now+5
        let url = origin.path("game/native/traffic-occupants.json")
        let complete: NativeResourceTransport.Completion = { [weak self] data,response,error in
            let catalog=error == nil && (response as?HTTPURLResponse)?.statusCode==200 ? data.flatMap{try? NativeTrafficOccupants.Catalog(data:$0)}:nil
            DispatchQueue.main.async { [weak self] in
                guard let self,self.trafficOccupantToken==token,self.fixedCJSourceIdentity()==source else{return}
                self.trafficOccupantTask=nil
                if let catalog{self.trafficOccupantCatalog=(source,catalog);self.trafficOccupantRetryAfter=0}
                else{self.trafficOccupantRetryAfter=ProcessInfo.processInfo.systemUptime+5}
            }
        }
        let task = hostedPopulationConnection?.request(URLRequest(url: url), 65536, complete)
            ?? NativeResourceTransport.boundedDataTask(with: url, maximumBytes: 65536, completionHandler: complete)
        trafficOccupantTask=task;task.resume()
    }
    func receiveTrafficCrews(_ packet:[String:Any]) {
        guard packet["t"]as?String=="gangs"else{return}
        trafficGangs=NativeTrafficOccupants.gangs(rows:packet["g"]) ?? []
    }
    /// Passive submission receipt only. Typed draw provenance prevents a human
    /// ID resembling an occupant target from producing an occupant receipt.
    /// Current-seat pruning bounds storage; unchanged draws do not log again.
    private func recordTrafficOccupantDraw(_ seat:(id:UInt16,generation:UInt64,seat:Int,skin:Int,dead:Bool),model:String,kind:String,asset:ObjectIdentifier) {
        let key="c\(seat.id).\(seat.seat)",token="\(seat.generation):\(seat.skin):\(seat.dead):\(model):\(kind):\(asset)"
        guard trafficOccupantDrawn[key] != token else{return};trafficOccupantDrawn[key]=token
        stockPedLogger.info("Submitted traffic occupant id \(seat.id,privacy:.public) seat \(seat.seat,privacy:.public) skin \(seat.skin,privacy:.public) generation \(seat.generation,privacy:.public) dead \(seat.dead ? 1:0,privacy:.public) model \(model,privacy:.public) resource \(kind,privacy:.public)")
    }
    private func reloadAmbientTrafficSourceIfChanged() {
        guard let source=ambientTraffic.source,source != fixedCJSourceIdentity()else{return}
        let level=ambientTraffic.traffic.level,hash=ambientTraffic.traffic.roadsHash
        ambientTraffic.reset();configureAmbientTraffic(level:level,roads:hash)
    }
    func configureAmbientTraffic(level:Double,roads:String?) {
        let previousHash=ambientTraffic.traffic.roadsHash,previousSource=ambientTraffic.source
        let source=fixedCJSourceIdentity()
        let needed=ambientTraffic.configure(level:level,roads:roads,source:source)
        if previousSource != source || previousHash != ambientTraffic.traffic.roadsHash{resetTrafficRiderOwners()}
        guard ambientTraffic.traffic.level>0,let hash=ambientTraffic.traffic.roadsHash else {
            ambientRoadPreparing=false;nearbyHostedCars.removeAll()
            ambientRoadToken=UUID();ambientRoadTask?.cancel();ambientRoadTask=nil
            ambientRoadRetryAfter=0;presentedAmbientTraffic=[];ambientTrafficBodies?.removeAll()
            cancelTrafficOccupantLoad();trafficOccupantSeats=[];resetTrafficRiderOwners();return
        }
        guard needed else{return}
        let same=previousHash==hash && previousSource==source
        if same,ambientRoadTask != nil || ambientRoadPreparing{return}
        if same,ProcessInfo.processInfo.systemUptime<ambientRoadRetryAfter{return}
        ambientRoadToken=UUID();let token=ambientRoadToken
        ambientRoadPreparing=false;nearbyHostedCars.removeAll()
        ambientRoadTask?.cancel();ambientRoadTask=nil;ambientRoadRetryAfter=ProcessInfo.processInfo.systemUptime+5
        presentedAmbientTraffic=[];ambientTrafficBodies?.removeAll()
        if usesInstalledGameplay, let section = installedSection {
            ambientRoadPreparing = true
            section.matchingHostedRoads(hash) { [weak self, weak section] roads in
                guard let self, self.ambientRoadToken == token else { return }
                self.ambientRoadPreparing = false
                guard let section, self.installedSection === section, self.fixedCJSourceIdentity() == source,
                      self.ambientTraffic.traffic.roadsHash == hash, self.ambientTraffic.traffic.level > 0 else {
                    self.ambientRoadRetryAfter = 0
                    return
                }
                if let roads, self.ambientTraffic.install(roads) {
                    self.ambientRoadRetryAfter = 0
                } else {
                    self.requestHostedRoads(hash: hash, source: source, token: token)
                }
            }
            return
        }
        requestHostedRoads(hash: hash, source: source, token: token)
    }
    private func requestHostedRoads(hash: String, source: String, token: UUID) {
        guard let origin = hostedPopulationConnection?.origin ?? server else { return }
        var parts=URLComponents(url:origin.path("game/world/roads.bin"),resolvingAgainstBaseURL:false)
        parts?.queryItems=[URLQueryItem(name:"v",value:hash)]
        guard let url=parts?.url else{return}
        let complete: NativeResourceTransport.Completion = { [weak self] data,response,error in
            let graph:NativeAmbientTrafficRoads?
            if error==nil,(response as? HTTPURLResponse)?.statusCode==200,let data{graph=try? NativeAmbientTrafficRoads(data:data,expectedCRC:hash)}
            else{graph=nil}
            DispatchQueue.main.async{[weak self]in
                guard let self,self.ambientRoadToken==token,self.fixedCJSourceIdentity()==source,
                      self.ambientTraffic.traffic.roadsHash==hash else{return}
                self.ambientRoadTask=nil
                if let graph,self.ambientTraffic.install(graph){self.ambientRoadRetryAfter=0}
                else{self.ambientRoadRetryAfter=ProcessInfo.processInfo.systemUptime+5;self.onStatus?("TRAFFIC ROADS UNAVAILABLE OR DIFFERENT FROM SERVER")}
            }
        }
        let limit = NativeAmbientTrafficRoads.maximumBytes
        let task = hostedPopulationConnection?.request(URLRequest(url: url), limit, complete)
            ?? NativeResourceTransport.boundedDataTask(with: url, maximumBytes: limit, completionHandler: complete)
        ambientRoadTask=task;task.resume()
    }
    func receiveAmbientTraffic(_ event:NativeAmbientTrafficProtocol.Event,serverNow:Double,received:Double) {
        let shots=ambientTraffic.receive(event,serverNow:serverNow,received:received)
        guard UIApplication.shared.applicationState == .active,view.window != nil else{return}
        for shot in shots {
            guard let actor=ambientTraffic.traffic.actors[shot.id],
                  !remoteVehicles.contains(where:{$0.trafficSourceID==shot.id}),
                  let car=presentedAmbientTraffic.first(where:{$0.identity.id==shot.id && $0.generation==actor.generation})else{continue}
            let rear=trafficOccupantSeats.contains{$0.id==shot.id && $0.generation==actor.generation && $0.index==2} ||
                trafficRiderRetention.passengers.contains{$0.key.id==shot.id && $0.key.generation==actor.generation && $0.seat==2}
            let yaw=simd_quatd(angle:-car.body.heading,axis:SIMD3(0,0,1)),pitch=simd_quatd(angle:car.body.pitch,axis:SIMD3(1,0,0))
            let body=NativeTrafficShotSource.Car(position:car.body.position,rotation:yaw*pitch,
                distance:simd_distance(car.body.position,SIMD3<Double>(camera)),visible:true,hasRearPassenger:rear)
            // Current compact riders have no held-gun controller. The exact
            // car-group fallback is valid until that separate posture/holder
            // path is ready; packet weapon offsets must not invent a muzzle.
            guard let source=NativeTrafficShotSource.sample(target:shot.target,car:body,muzzle:{_ in nil}),
                  let observation=NativeOrdinaryShot.traffic(shot,origin:source.origin,along:{[weak self] origin,direction,distance in
                      self?.ordinaryShotWorldHit(origin:origin,direction:direction,distance:distance)?.0
                  })else{continue}
            ordinaryShotEffects.particles=particleEffects;ordinaryShotEffects.eye=SIMD3<Double>(audioEar)
            ordinaryShotEffects.shot(observation)
            if let pass=bulletPass.pass(from:observation.origin,to:observation.end,audioAvailable:onBulletPass != nil){onBulletPass?(pass)}
            onSpatialWeaponShot?(observation.weapon,observation.origin)
            if ordinaryShotKindsReported.insert(shot.kind).inserted {
                ordinaryShotLogger.info("Observed compact traffic shot id \(shot.id,privacy:.public) generation \(actor.generation,privacy:.public) kind \(shot.kind,privacy:.public) weapon \(shot.weapon,privacy:.public) car-frame fallback")
            }
        }
    }
    /// This server receipt explains a later authoritative target-life change.
    /// It cannot damage the actor or replay the local shot's sound/effects.
    func receiveAcceptedStrike(_ row:[String:Any]) {
        guard let packet=NativeHumanShots.Packet(row),packet.kind == .person,
              let id=packet.target,let target=remotePlayers.first(where:{$0.id==id}),
              target.code.hasPrefix("s"),let owner=remoteFootAnimations[id],
              owner.0==actorName(code:target.code)else{return}
        humanShots.observeStrike(packet,targetReady:true,at:riderMonotonicNow())
    }

    func receiveOriginalShot(_ row:[String:Any]) {
        guard let packet = NativeHumanShots.Packet(row) else { return }
        receiveObservedShot(packet)
    }

    func receiveLegacyShot(_ remote: NativeSAMPCombatSync.Remote<NativeSAMPCombatSync.Bullet>, usesFootMarker: Bool) {
        let shot = remote.value
        let impact: NativeOrdinaryShot.Impact?
        switch shot.hitType {
        case .none: impact = nil
        case .player: impact = .person
        case .vehicle: impact = .car
        case .object, .playerObject: impact = .world
        }
        let event = NativeOrdinaryShot.Event(weapon: Int(shot.weapon), origin: SIMD3<Double>(shot.origin),
                                             end: SIMD3<Double>(shot.position), impact: impact)
        let packet = NativeHumanShots.Packet(shooter: String(remote.player), observed: event,
                                             target: shot.hitType == .player ? String(shot.hitID) : nil)
        receiveObservedShot(packet, usesFootMarker: usesFootMarker)
    }

    private func receiveObservedShot(_ packet: NativeHumanShots.Packet, usesFootMarker: Bool = true) {
        guard let player = remotePlayers.first(where: { $0.id == packet.shooter }) else { return }
        let now=riderMonotonicNow()
        let targetReady=packet.target.map{id in
            guard let target=remotePlayers.first(where:{$0.id==id}),target.code.hasPrefix("s"),
                  let owner=remoteFootAnimations[id]else{return false}
            return owner.0==actorName(code:target.code)
        } ?? false
        humanShots.observeStrike(packet,targetReady:targetReady,at:now)
        guard let immediate=humanShots.receive(packet,footAppearance:usesFootMarker && player.code.hasPrefix("s"),at:now),
              UIApplication.shared.applicationState == .active,view.window != nil else{return}
        ordinaryShotEffects.particles=particleEffects;ordinaryShotEffects.eye=SIMD3<Double>(audioEar)
        ordinaryShotEffects.shot(immediate.event,gunsmoke:false)
        let direction=immediate.event.end-immediate.event.origin,length=simd_length(direction)
        if immediate.event.weapon != 38,length>0 {
            ordinaryShotEffects.casing(weapon:immediate.event.weapon,at:immediate.event.origin,direction:direction/length)
        }
        if let pass=bulletPass.pass(from:immediate.event.origin,to:immediate.event.end,audioAvailable:onBulletPass != nil){onBulletPass?(pass)}
        onSpatialWeaponShot?(immediate.soundWeapon,immediate.event.origin)
        if humanShotPathsReported.insert("vehicle").inserted {
            ordinaryShotLogger.info("Observed registered vehicle shot with positioned audio")
        }
    }

    private func emitRemoteFootShots(_ frame:NativeFootAnimation.Frame,player:RemotePlayer,
                                     actor:NativeSkeletalActor,pose:NativeSkeletalActor.Pose?,feet:SIMD3<Float>,skill:Int?) {
        let weapon=player.weapon
        guard footWeaponDefinitions[weapon]?.use == "gun",!frame.shots.isEmpty,
              let definition=weaponMuzzleCatalog?.definition(weapon:weapon,skill:skill)else{return}
        let body=Self.translation(feet)*Self.rotationZ(-player.heading)
        let ready=heldWeaponMeshReady(weapon)
        let source=pose.map{NativeWeaponMuzzle.Pose(weapon:weapon,feet:feet,actorToWorld:body,
            rightHand:actor.transform(bone:24,in:$0),leftHand:actor.transform(bone:34,in:$0),visible:frame.handWeaponVisible)}
        ordinaryShotEffects.particles=particleEffects;ordinaryShotEffects.eye=SIMD3<Double>(audioEar)
        for left in frame.shots {
            let posed=ready ? NativeWeaponMuzzle.sample(weapon:weapon,left:left,feet:feet,definition:definition,pose:source):nil
            let muzzle=posed?.posed == true ? SIMD3<Double>(posed!.origin):SIMD3<Double>(feet)+SIMD3(0,0,1.3)
            guard let marker=humanShots.marker(shooter:player.id,weapon:weapon,left:left,
                at:riderMonotonicNow(),muzzle:muzzle,heading:Double(player.heading),
                pitch:Double(player.aim ?? 0),range:Double(definition.range),along:{[weak self]origin,direction,distance in
                    self?.ordinaryShotWorldHit(origin:origin,direction:direction,distance:distance)?.0
                })else{continue}
            // The firing marker owns smoke and sound. A queued distant
            // packet can independently own the tracer's starting point.
            weaponFlashes.fire(identity:player.id,weapon:weapon,left:left,twin:definition.twin,at:riderMonotonicNow(),
                model:actorName(code:player.code),ready:weaponFlashReady(weapon))
            particleEffects?.play("gunsmoke",at:marker.muzzle)
            ordinaryShotEffects.casing(weapon:weapon,at:marker.muzzle,direction:marker.direction)
            ordinaryShotEffects.shot(marker.event,gunsmoke:false)
            if let pass=bulletPass.pass(from:marker.muzzle,to:marker.event.end,audioAvailable:onBulletPass != nil){onBulletPass?(pass)}
            if let hold=remoteGunAudio.hold(identity:player.id,weapon:weapon,at:marker.muzzle){onRemoteGunAudio?(hold)}
            else{onSpatialWeaponShot?(weapon,marker.muzzle)}
            if humanShotPathsReported.insert(marker.usedPacket ? "foot-queued":"foot-predicted").inserted {
                ordinaryShotLogger.info("Observed remote foot firing marker with queued packet \(marker.usedPacket,privacy:.public)")
            }
        }
    }

    private func emitRemoteFootStream(_ stream: NativeRemoteFootAnimation.StreamPresentation,
                                      frame: NativeFootAnimation.Frame, player: RemotePlayer,
                                      actor: NativeSkeletalActor, pose: NativeSkeletalActor.Pose?,
                                      feet: SIMD3<Float>, skill: Int?) {
        let weapon = player.weapon
        let body = Self.translation(feet) * Self.rotationZ(-player.heading)
        let source = pose.map {
            NativeWeaponMuzzle.Pose(weapon: weapon, feet: feet, actorToWorld: body,
                rightHand: actor.transform(bone: 24, in: $0), leftHand: actor.transform(bone: 34, in: $0),
                visible: frame.handWeaponVisible)
        }
        let definition = weaponMuzzleCatalog?.definition(weapon: weapon, skill: skill)
        let muzzle = heldWeaponMeshReady(weapon) ? NativeWeaponMuzzle.sample(weapon: weapon,
            left: frame.shotLeft, feet: feet, definition: definition, pose: source) : nil
        let origin = muzzle.flatMap { $0.posed ? SIMD3<Double>($0.origin) : nil } ?? SIMD3<Double>(feet) + SIMD3(0, 0, 1.3)
        guard NativeOrdinaryShot.finite(origin) else { return }
        let turn = simd_quatd(from: SIMD3<Double>(0, 1, 0), to: stream.direction)
        particleEffects?.burst(stream.effect, at: origin, delta: stream.delta, options: .init(clock: stream.clock, turn: turn))
        if let voice = remoteGunAudio.hold(identity: player.id, weapon: weapon, at: origin) {
            onRemoteGunAudio?(voice)
        }
    }

    private func ordinaryShotWorldHit(origin:SIMD3<Double>,direction:SIMD3<Double>,distance:Double)->(Double,NativeOrdinaryShotEffects.Contact)? {
        var contact:NativeOrdinaryShotEffects.Contact?
        let result=worldRay(from:SIMD3<Float>(origin),direction:SIMD3<Float>(direction),distance:Float(distance),groups:0xffff0001,onHit:{hit in
            contact = .init(normal:SIMD3<Double>(SwiftRapierWorld.rapierToGTA(hit.normal)),material:hit.material,surface:hit.surface)
        })
        guard case .hit(let hit)=result,let contact else{return nil}
        return(Double(hit.distance),contact)
    }

    private func heldWeaponMeshReady(_ weapon: Int) -> Bool {
        installedSection?.heldWeapons[weapon] != nil || weaponModels[String(weapon)].flatMap { actorMeshes[$0] } != nil
    }

    private var weaponFlashTime: Double { installedOffline ? installedPopulationSeconds : riderMonotonicNow() }
    private func weaponFlashReady(_ weapon:Int)->Bool {
        if let section = installedSection { return section.heldWeaponFlashes[weapon] != nil }
        guard weaponFlashSource==fixedCJSourceIdentity(),let name=weaponModels[String(weapon)]else{return false}
        return actorMeshes[name] != nil && weaponFlashMeshes[name] != nil && weaponFlashPipeline != nil
    }
    private func loadWeaponFlash(_ name:String) {
        guard let server,weaponModels.values.contains(name)else{return}
        let source=fixedCJSourceIdentity()
        if weaponFlashSource != source {
            for load in weaponFlashLoads.values {for task in load.tasks{task.cancel()}}
            weaponFlashLoads.removeAll();weaponFlashMeshes.removeAll();weaponFlashMissing.removeAll()
            weaponFlashes.clear();weaponFlashSource=source
        }
        guard weaponFlashMeshes[name]==nil,weaponFlashLoads[name]==nil,!weaponFlashMissing.contains(name)else{return}
        let token=UUID();weaponFlashLoads[name]=WeaponFlashLoad(token:token)
        for kind in ["bin","png"] {
            let task=NativeResourceTransport.dataTask(with:server.path("game/native/models/\(name).flash.\(kind)")) {[weak self]data,response,_ in
                DispatchQueue.main.async {
                    guard let self,self.fixedCJSourceIdentity()==source,self.weaponFlashLoads[name]?.token==token else{return}
                    self.weaponFlashLoads[name]?.completed.insert(kind)
                    if let data,data.count<=4*1024*1024,(response as? HTTPURLResponse)?.statusCode==200 {
                        self.weaponFlashLoads[name]?.data[kind]=data
                    }
                    guard let load=self.weaponFlashLoads[name],load.completed.count==2 else{return}
                    self.weaponFlashLoads[name]=nil
                    guard let binary=load.data["bin"],let image=load.data["png"],
                          let world=try? WorldBinary(data:binary),world.vertices.count<=4096,world.indices.count<=12288,
                          let atlas=try? self.textureLoader.newTexture(data:image,options:[.SRGB:false]),
                          atlas.width<=1024,atlas.height<=1024,
                          let vertices=self.device.makeBuffer(bytes:world.vertices,length:world.vertices.count*MemoryLayout<NativeVertex>.stride),
                          let indices=self.device.makeBuffer(bytes:world.indices,length:world.indices.count*MemoryLayout<UInt32>.stride)else{
                        self.weaponFlashMissing.insert(name);return
                    }
                    self.weaponFlashMeshes[name]=Mesh(vertices:vertices,indices:indices,indexCount:world.indices.count,atlas:atlas)
                }
            }
            weaponFlashLoads[name]?.tasks.append(task);task.resume()
        }
    }
    private func drawWeaponFlash(name:String,identity:String?,weapon:Int,left:Bool,
                                 transform:simd_float4x4,matrix:simd_float4x4,encoder:MTLRenderCommandEncoder) {
        loadWeaponFlash(name)
        guard let identity,weaponFlashes.visible(identity:identity,weapon:weapon,left:left,at:weaponFlashTime),
              let mesh=weaponFlashMeshes[name],let pipeline=weaponFlashPipeline else{return}
        encoder.setRenderPipelineState(pipeline);encoder.setDepthStencilState(weaponFlashDepth)
        draw(mesh:mesh,cellSize:128,matrix:matrix*transform,encoder:encoder)
        if humanShotPathsReported.insert("flash").inserted {
            ordinaryShotLogger.info("Submitted embedded weapon flash weapon \(weapon,privacy:.public) left \(left,privacy:.public)")
        }
        encoder.setRenderPipelineState(self.pipeline);encoder.setDepthStencilState(depth)
    }
    private func retireInstalledStreetTraffic() {
        let retired = ambientTrafficBodies?.colliders ?? []
        ambientTrafficBodies?.removeAll()
        character?.otherColliders.subtract(retired)
        character?.motor.installedTrafficColliders.removeAll()
        presentedAmbientTraffic.removeAll()
        if installedOffline {
            trafficOccupantSeats.removeAll()
            for id in installedTrafficDrivers.keys { groundVehicle?.others.releaseOfflineDriver(id: id) }
            installedTrafficDrivers.removeAll()
        }
    }

    var isolatedRoadblock: String? {
        guard recordIsolatedDrawing, let block = presentedAmbientTraffic.first(where: \.roadblock),
              ambientTrafficBodies?.colliderIDs(id: block.identity.id, generation: block.generation).isEmpty == false else { return nil }
        let point = block.body.position
        return String(format: "%llu,%u,%.3f,%.3f,%.3f,%.3f", block.generation, block.identity.model,
                      point.x, point.y, point.z, block.speed)
    }

    private func roadblockApproach(for pursuit: NativeInstalledTrafficPopulation.Pursuit)
        -> NativeInstalledTrafficPopulation.RoadblockApproach? {
        guard pursuit.level >= 3, driving, !isPassenger, vehicleKind == "car",
              let groundVehicle, groundVehicle.active, !groundVehicle.lostInWater,
              groundVehicle.speed > 5, groundVehicle.modelTransform.columns.2.z > 0.75,
              simd_distance_squared(SIMD3<Double>(position), pursuit.lastSeen) < 4 * 4 else { return nil }
        let linear = groundVehicle.nativeLinearVelocity
        let velocity = SIMD2(Double(linear.x), Double(linear.y))
        let magnitude = simd_length(velocity)
        guard magnitude.isFinite, magnitude > 5 else { return nil }
        return .init(heading: velocity / magnitude, speed: magnitude)
    }

    private func roadblockLaneClear(from start: SIMD3<Double>, to end: SIMD3<Double>) -> Bool {
        let horizontal = SIMD2<Double>(end.x - start.x, end.y - start.y)
        let distance = simd_length(horizontal)
        guard distance > 1, distance.isFinite else { return false }
        let side = SIMD3<Double>(horizontal.y, -horizontal.x, 0) / distance
        for lateral in [-1.25, 0, 1.25] {
            for height in [0.55, 1.2] {
                let offset = side * lateral + SIMD3(0, 0, height)
                guard hasClearShot(from: SIMD3<Float>(start + offset), to: SIMD3<Float>(end + offset)) else { return false }
            }
        }
        return true
    }

    func advanceAmbientTraffic(at time:Double,active:Bool) {
        if installedOffline && installedGameplayArea != 0 { return }
        if let population = installedTrafficPopulation, let section = installedSection,
           let ground = installedSectionCollision {
            if installedOffline && !active { return }
            var excluded = groundVehicle?.otherColliders ?? []
            excluded.formUnion(groundVehicle?.chassisColliders ?? [])
            excluded.formUnion(ambientTrafficBodies?.colliders ?? [])
            if let queries = character?.queries { excluded.formUnion([queries.walker, queries.probe]) }
            var obstacles = remoteVehicles.map { SIMD3<Double>($0.position) }
            var pedestrians: [SIMD3<Double>] = []
            if installedOffline && !driving {
                if characterActive, health > 0, !swimController.on, !personalFlight.on, climb == nil, let character {
                    pedestrians.append(SIMD3<Double>(character.state.feet))
                }
            } else {
                obstacles.append(SIMD3<Double>(position))
            }
            let civilians = installedOffline ? installedCivilianPopulation : nil
            if let civilians {
                pedestrians += civilians.walkers.compactMap { walker in
                    guard walker.health > 0, !walker.isDown,
                          let model = pedModels[String(walker.model)], installedActors[model] != nil else { return nil }
                    return walker.feet
                }
            }
            let respondingUnits = installedTrafficDrivers.values.compactMap { driver in
                driver.police && !driver.dead && driver.pullout == nil ? driver.skin : nil
            } + (civilians?.dismountedPatrolSkins ?? [])
            var pursuit = installedRoadPursuit
            if let current = pursuit { pursuit?.roadblockApproach = roadblockApproach(for: current) }
            presentedAmbientTraffic = population.advance(at: installedOffline ? installedPopulationSeconds : time,
                near: SIMD3<Double>(position),
                hour: Double(gameHour), weekend: gameWeekend, active: active, obstacles: obstacles,
                pedestrians: pedestrians, pursuit: pursuit,
                otherPatrols: respondingUnits,
                policeReady: { model, skin in
                    riderDefinitions?.models[String(model)] != nil && installedCivilianModelLoaded(skin)
                }, length: { model in
                    section.roadCars[String(model)]?.physics?.length
                }, ground: { point in
                    ground.support(near: SIMD3<Float>(point), above: 0.9, below: 1.6, excluding: excluded,
                                   requiresDrivingSurface: true).map { SIMD3<Double>($0) }
                }, roadblockClear: roadblockLaneClear(from:to:), ray: { point, maximum in
                    let probe = SIMD3<Float>(point - SIMD3(0,0,2.2))
                    return ground.support(near: probe, above: 1, below: Float(maximum - 2.2), excluding: excluded).map {
                        point.z - Double($0.z)
                    }
                })
            synchronizeAmbientTrafficContacts(active: active)
            if installedOffline {
                registerStoppedPatrols()
                trafficOccupantSeats = presentedAmbientTraffic.compactMap { frame in
                    frame.driverSkin.map { skin in
                        NativeTrafficOccupants.Seat(id: frame.identity.id, generation: frame.generation, model: frame.identity.model,
                                                   index: 0, skin: skin, dead: false)
                    }
                }
                advanceInstalledTrafficDrivers()
            }
            return
        }
        if active{loadTrafficOccupantsIfNeeded()}
        if active,server != nil || hostedPopulationConnection != nil,ambientTraffic.traffic.level>0,ambientTraffic.traffic.graph==nil,
           ambientRoadTask==nil,time>=ambientRoadRetryAfter{configureAmbientTraffic(level:ambientTraffic.traffic.level,roads:nil)}
        nearbyHostedCars.removeAll(keepingCapacity: true)
        let demand: ((UInt16, SIMD3<Double>) -> Void)? = installedSection == nil ? nil : { [weak self] model, point in
            self?.nearbyHostedCars.append((model, SIMD3<Float>(point)))
        }
        let downRay: NativeAmbientTrafficPresentation.DownRay?
        if let ground = installedSectionCollision {
            var excluded = groundVehicle?.otherColliders ?? []
            excluded.formUnion(groundVehicle?.chassisColliders ?? [])
            excluded.formUnion(ambientTrafficBodies?.colliders ?? [])
            if let queries = character?.queries { excluded.formUnion([queries.walker, queries.probe]) }
            downRay = { point, distance in
                ground.support(near: SIMD3<Float>(point), above: 0, below: Float(distance), excluding: excluded)
                    .map { point.z - Double($0.z) }
            }
        } else {
            downRay = collision.map { collision in { point, distance in
                collision.raycast(from: SIMD3<Float>(point), direction: SIMD3(0,0,-1), distance: Float(distance))
                    .map { Double($0.distance) }
            } }
        }
        presentedAmbientTraffic=ambientTraffic.frames(at:time,near:SIMD3<Double>(camera),active:active,
            promoted:Set(remoteVehicles.compactMap(\.trafficSourceID)),nearbyModel:demand,length:{[weak self]model in
                if let section = self?.installedSection { return section.roadCars[String(model)]?.physics?.length }
                guard let self,let name=self.vehicleModels[String(model)]else{return nil}
                self.loadActor(name)
                guard self.vehicleRigs[name] != nil,self.vehicleRigMeshes[name] != nil else{return nil}
                return self.groundVehicle?.modelLength(String(model))
            },ray:downRay)
        synchronizeAmbientTrafficContacts(active:active)
        trafficRiderRetention.synchronize(generations:ambientTraffic.traffic.actors.mapValues(\.generation),
            promoted:Set(remoteVehicles.compactMap(\.trafficSourceID)),
            admitted:active ? Set(presentedAmbientTraffic.map{$0.identity.id}):nil)
        updateTrafficOccupantSeats()
    }
    private func presentInstalledTrafficRider(_ driver: InstalledTrafficDriver, frame: NativeRiderPlayback.Frame,
                                               name: String, actor: NativeSkeletalActor, library: NativeSkeletalAnimationLibrary,
                                               transform: simd_float4x4) -> NativeSkeletalActor.Pose {
        if let capture = frame.capture {
            switch capture {
            case .current: driver.capturedPose = driver.previousPose
            case .sample(let sample):
                driver.capturedPose = actor.riderPose(frame: sample.pose, library: library, figurePosition: SIMD3<Float>(sample.anchor))
            }
        }
        let pose = actor.riderPose(frame: frame.sample.pose, library: library, figurePosition: SIMD3<Float>(frame.sample.anchor),
            figureTurn: Float(frame.turn), previous: frame.transitioning ? driver.capturedPose : nil, transition: frame.transition)
        driver.previousPose = pose
        driver.presented = (name, pose, transform, frame)
        return pose
    }

    private func advancePlayerTrafficPullout(id: String, driver: InstalledTrafficDriver, pullout: InstalledTrafficDriver.Pullout,
                                             section: NativeInstalledSectionCollision, civilians: NativeInstalledCivilianPopulation,
                                             library: NativeSkeletalAnimationLibrary, now: Double, delta: Double) {
        if simd_distance_squared(position, pullout.landing) > 85 * 85 {
            installedTrafficDrivers[id] = nil
            return
        }
        let elapsed = now - pullout.time - pullout.animation.opening
        guard elapsed >= 0, let playback = driver.playback, let name = pedModels[String(driver.skin)],
              let avatar = installedActors[name] else { return }
        if playback.inside {
            let point = pullout.transform.inverse * SIMD4(pullout.landing, 1)
            guard playback.beginDriverPullout(pullout.animation, landing: SIMD3(Double(point.x), Double(point.y), Double(point.z + 1))) else { return }
        }
        playback.advanceSimulation(delta: min(delta, elapsed), input: .init(dead: driver.dead))
        guard let frame = playback.consumeSimulationPose() else { return }
        if frame.state == .leaving {
            let progress = Float(min(1, max(0, frame.sample.pose.time / pullout.animation.length * 2 - 1)))
            var transform = pullout.transform
            transform.columns.3 += SIMD4(pullout.landingAdjustment * (progress * progress * (3 - 2 * progress)), 0)
            _ = presentInstalledTrafficRider(driver, frame: frame, name: name, actor: avatar.gpu.actor,
                                             library: library, transform: transform)
        } else if frame.state == .stood, now >= driver.nextClearanceCheck {
            driver.nextClearanceCheck = now + 0.2
            guard let landing = supportedCrawlLanding(pullout.landing) else { return }
            var excluded = (groundVehicle?.otherColliders ?? []).union(groundVehicle?.chassisColliders ?? [])
                .union(ambientTrafficBodies?.colliders ?? [])
            if let queries = character?.queries { excluded.formUnion([queries.walker, queries.probe]) }
            guard let pedestrian = civilians.adoptPulledDriver(model: driver.skin, feet: SIMD3<Double>(landing),
                heading: Double(pullout.heading), danger: pullout.danger, health: driver.health,
                clip: pullout.animation.clip, length: pullout.animation.length, at: now,
                ground: { section.support(near: SIMD3<Float>($0), above: 1, below: 1.5, excluding: excluded).map { SIMD3<Double>($0) } },
                duration: avatar.source.library.duration(of:)) else { return }
            installedTrafficDrivers[id] = nil
            if recordIsolatedDrawing {
                installedLastTrafficPull = String(format: "%@,%llu,%llu,%.1f,%.3f,%.3f,%.3f",
                    id, driver.generation, pedestrian, driver.health, landing.x, landing.y, landing.z)
            }
        }
    }

    private func advanceInstalledTrafficDrivers() {
        guard let groundVehicle, let section = installedSectionCollision, let civilians = installedCivilianPopulation,
              let library = skeletalLibrary else { return }
        let now = installedPopulationSeconds
        installedCivilianExitBlends=installedCivilianExitBlends.filter{
            let age=now-$0.value.started
            return age.isFinite && age>=0 && age<0.25
        }
        let pursuit = installedRoadPursuit
        for (id, driver) in installedTrafficDrivers {
            let delta = min(0.5, max(0, now - (driver.lastUpdate ?? now)))
            driver.lastUpdate = now
            if let pullout = driver.pullout {
                advancePlayerTrafficPullout(id: id, driver: driver, pullout: pullout, section: section,
                                            civilians: civilians, library: library, now: now, delta: delta)
                continue
            }
            guard let car = sharedVehicleFrame(id: id), currentVehicleID != id else {
                installedTrafficDrivers[id] = nil
                continue
            }
            guard let definition = riderDefinitions?.models[driver.vehicleModel], let seat = definition.seats.first,
                  let seatPosition = seat.position, let name = pedModels[String(driver.skin)],
                  let actor = installedActors[name]?.gpu.actor, let hull = groundVehicle.otherVehicle(id) else { continue }
            if driver.playback == nil, let playback = NativeRiderPlayback(definition: definition, library: library) {
                playback.sit()
                driver.playback = playback
            }
            guard let playback = driver.playback else { continue }
            let traffic = (id: id, model: driver.vehicleModel, seat: SIMD3<Double>(seatPosition), side: seat.side)
            let requiredLevel = UInt16(driver.vehicleModel).map(NativeInstalledTrafficPopulation.wantedLevelRequired(for:)) ?? 2
            let footResponseLevel = requiredLevel == 2 ? 1 : requiredLevel
            var excluded = groundVehicle.otherColliders.union(groundVehicle.chassisColliders)
            excluded.formUnion(ambientTrafficBodies?.colliders ?? [])
            if let queries = character?.queries { excluded.formUnion([queries.walker, queries.probe]) }
            func supported(_ feet: SIMD3<Float>) -> SIMD3<Float>? {
                section.support(near: feet, above: 0.25, below: 0.4, excluding: excluded)
            }
            func ground(_ point: SIMD3<Double>) -> SIMD3<Double>? {
                section.support(near: SIMD3<Float>(point), above: 1, below: 1.5, excluding: excluded).map { SIMD3<Double>($0) }
            }
            if playback.inside, hull.health <= 0, !driver.dead {
                driver.health = 0
                groundVehicle.others.releaseOfflineDriver(id: id)
            }
            if playback.inside, !driver.dead, now >= driver.nextClearanceCheck {
                driver.nextClearanceCheck = now + 0.2
                let speed = Double(simd_length(car.velocity))
                let escapingGunfire = !driver.police && driver.gunfireDanger != nil
                let escapingDamage = ((driver.leavesAfterBlast ? hull.health < 1000 : hull.burning == true) || escapingGunfire) && speed < 3
                let bodyColliders = groundVehicle.shotVehicleColliders(id: id)
                let patrolExit: Bool
                if driver.police, !escapingDamage, let pursuit, pursuit.level >= requiredLevel,
                   let stop = pursuit.stopNear, car.transform.columns.2.z > 0.7,
                   hull.burning != true, (groundVehicle.others.offlineDriverDiagnostics(id: id)?.wheels ?? 0) >= 3 {
                    patrolExit = patrolCanExit(generation: driver.generation, from: hull.position, speed: speed,
                                              stoppingNear: stop, excluding: bodyColliders)
                } else {
                    patrolExit = false
                }
                if patrolExit { recordPatrolStop("door-clearance", generation: driver.generation) }
                let keepOccupiedDoor = patrolExit || escapingGunfire
                let target = keepOccupiedDoor ? playback.doorExitFeet(side: traffic.side, model: car.transform) : nil
                if escapingDamage || patrolExit,
                   case .ready(let exit?) = resolveVehicleExit(wanted: target, requireClearance: true,
                                                               occupiedDoorOnly: keepOccupiedDoor, traffic: traffic),
                   let landing = supported(exit) {
                    let local = car.transform.inverse * SIMD4(landing, 1)
                    let side = local.x < 0 ? -1 : 1
                    if keepOccupiedDoor {
                        guard let door = playback.driverArrestAccess(model: car.transform), side == door.side,
                              crawlExitPathClear(from: door.feet, to: landing, excluding: bodyColliders) else { continue }
                    }
                    if patrolExit && !civilians.canAdoptPatrolDriver(generation: driver.generation, model: driver.skin,
                        feet: SIMD3<Double>(landing), heading: Double(car.vehicle.heading), at: now,
                        minimumWantedLevel: footResponseLevel, ground: ground) {
                        continue
                    }
                    if playback.needsGroundedCrawl(vehicle: car.transform, side: side) {
                        guard let crawlLanding = supportedCrawlLanding(landing) else { continue }
                        let hull = groundVehicle.shotVehicleColliders(id: id)
                        let started = playback.crawlOut(vehicle: car.transform, side: side, landing: crawlLanding) {
                            crawlExitPathClear(from: $0, to: $1, excluding: hull)
                        }
                        guard started else { continue }
                    } else {
                        playback.leave(side: side, leaveOpen: true, doorOpen: Self.sharedDoorOpen(
                            riderDefinitions?.models[driver.vehicleModel]?.seats.first?.door, damage: car.vehicle.damage) ? 1:0)
                        if (patrolExit || escapingGunfire) && playback.state != .leaving {
                            playback.sit()
                            continue
                        }
                    }
                    driver.exitSide = side
                    driver.exitingForPursuit = patrolExit
                    if patrolExit { recordPatrolStop("leaving", generation: driver.generation) }
                    groundVehicle.others.releaseOfflineDriver(id: id)
                }
            }
            let release = playback.advanceSimulation(delta: delta, input: .init(speed: Double(car.speed), dead: driver.dead))
            if let release { groundVehicle.others.releaseDoor(id, part: release.0, amount: release.1) }
            guard let frame = playback.consumeSimulationPose() else { continue }
            let riderModel = playback.riderModel(car.transform, frame: frame)
            let pose = presentInstalledTrafficRider(driver, frame: frame, name: name, actor: actor, library: library, transform: riderModel)
            guard frame.state == .stood, let side = driver.exitSide, now >= driver.nextClearanceCheck else { continue }
            driver.nextClearanceCheck = now + 0.2
            if driver.exitingForPursuit && simd_length(car.velocity) > 2 { continue }
            let landed = actor.riderFeet(pose: pose, model: riderModel, origin: Float(definition.origin))
            let feet: SIMD3<Float>
            if let crawlLanding = playback.crawlLanding {
                guard let ground = supportedCrawlLanding(crawlLanding) else { continue }
                feet = ground
            } else {
                let destination = (id: id, model: driver.vehicleModel, seat: SIMD3<Double>(seatPosition), side: side)
                let keepOccupiedDoor = driver.exitingForPursuit || (!driver.police && driver.gunfireDanger != nil)
                guard case .ready(let exit?) = resolveVehicleExit(wanted: landed?.position, requireClearance: true,
                                                                  occupiedDoorOnly: keepOccupiedDoor, traffic: destination),
                      let ground = supported(exit) else { continue }
                feet = ground
            }
            let heading = landed.map{actor.footHeading(fromRider:$0.heading,library:library)}
                ?? car.vehicle.heading + Float(side) * .pi / 2
            let pedestrianID: UInt64?
            if driver.exitingForPursuit || (!driver.police && driver.gunfireDanger != nil) {
                let local = car.transform.inverse * SIMD4(feet, 1)
                guard local.x * Float(side) > 0 else { continue }
            }
            if driver.exitingForPursuit {
                pedestrianID = civilians.adoptPatrolDriver(generation: driver.generation, model: driver.skin,
                    feet: SIMD3<Double>(feet), heading: Double(heading), health: driver.health, at: now,
                    minimumWantedLevel: footResponseLevel, ground: ground)
            } else {
                pedestrianID = civilians.adoptEscapedDriver(model: driver.skin, feet: SIMD3<Double>(feet),
                    heading: Double(heading), danger: driver.gunfireDanger ?? SIMD3<Double>(hull.position),
                    health: driver.health, at: now, ground: ground)
            }
            guard let pedestrianID else { continue }
            if let walker=civilians.walkers.first(where:{$0.id==pedestrianID}) {
                beginInstalledCivilianExitBlend(walker:walker,actor:actor,pose:pose,model:riderModel,library:library,at:now)
            }
            installedTrafficDrivers[id] = nil
            if recordIsolatedDrawing {
                let receipt = String(format: "%llu,%d,%llu,%.3f,%.3f,%.3f",
                    driver.generation, driver.skin, pedestrianID, feet.x, feet.y, feet.z)
                if driver.exitingForPursuit {
                    isolatedPoliceHandoff = receipt
                    recordPatrolStop("on-foot", generation: driver.generation)
                }
                else { isolatedEscapedTrafficDriver = receipt }
            }
        }
    }

    private func updateTrafficOccupantSeats() {
        guard let catalog=trafficOccupantCatalog,catalog.source==fixedCJSourceIdentity()else{trafficOccupantSeats=[];return}
        let vehicles=presentedAmbientTraffic.map{frame -> NativeTrafficOccupants.Vehicle in
            let definition=riderDefinitions?.models[String(frame.identity.model)]
            return .init(id:frame.identity.id,generation:frame.generation,model:frame.identity.model,
                flags:frame.flags,count:frame.crewCount,deadSeats:frame.deadSeats,
                // Scene frames have already passed actual vehicle-rig/mesh
                // readiness. Missing rider metadata must still consume rank.
                distance:simd_distance(frame.body.position,SIMD3<Double>(camera)),built:true,
                thrown:trafficRiderRetention.isThrown(id:frame.identity.id,generation:frame.generation),
                seatSides:definition?.seats.map(\.side) ?? [])
        }
        trafficOccupantSeats=NativeTrafficOccupants.seats(vehicles:vehicles,catalog:catalog.value,gangs:trafficGangs)
    }
    private func synchronizeAmbientTrafficContacts(active:Bool) {
        if ambientTrafficBodies==nil,let world=groundVehicle?.world{ambientTrafficBodies=NativeAmbientTrafficBodies(world:world)}
        let snapshots=presentedAmbientTraffic.map{NativeAmbientTrafficBodies.Snapshot(id:$0.identity.id,generation:$0.generation,model:$0.identity.model,
            position:$0.body.position,heading:$0.body.heading,pitch:$0.body.pitch)}
        let offlineExterior = installedOffline && installedGameplayArea == 0
        ambientTrafficBodies?.synchronize(snapshots,near:camera,enabled:active,installedTime:offlineExterior ? installedPopulationSeconds : nil,shapes:{[weak self]model in
            self?.groundVehicle?.chassisShapes(model)?.map{.init(kind:$0.kind,centre:$0.centre,halfExtents:$0.halfExtents,radius:$0.radius,
                friction:$0.friction,restitution:$0.restitution,piece:$0.piece)}
        })
        let traffic = ambientTrafficBodies?.colliders ?? []
        character?.motor.installedTrafficColliders = offlineExterior && !driving ? traffic : []
        character?.otherColliders=(groundVehicle?.otherColliders ?? []).union(ambientBodies?.colliders ?? []).union(traffic)
    }
    private func ambientTrafficDrawContext(name:String,frame:NativeAmbientTrafficScene.Frame)->VehicleDrawContext {
        .init(source:.traffic(frame),token:"traffic:\(frame.identity.id):\(frame.generation):\(name)",appearanceCode:frame.code,
            roll:0,origin:vehicleModelOrigin(frame.code),exactTransform:nil,heldDoorID:nil)
    }
    private func ensureFixedCJ(force:Bool=false) {
        guard let server else{return}
        if fixedCJ==nil {
            do {
                let owner=try NativeCJRuntimeModel(assetBaseURL:server.url,
                    sourceIdentity:{[weak self]in self?.fixedCJSourceIdentity() ?? ""},
                    accessProvider:{[weak self]in self?.legacyStockAccess()},upload:{[weak self] plan in
                        guard let self,let library=self.device.makeDefaultLibrary() else{throw NativeRenderWarePedModel.Failure.gpu("player shader library missing")}
                        let pipelines=try NativeRenderWarePedModel.Pipelines(device:self.device,library:library,
                            color:self.view.colorPixelFormat,depth:self.view.depthStencilPixelFormat)
                        return .init(uploaded:try NativeRenderWarePedModel.Uploaded(plan:plan,device:self.device),pipelines:pipelines)
                    })
                owner.onInvalidated={[weak self]in
                    guard let self else{return}
                    if self.pedModels["0"]=="null"{self.pedModels.removeValue(forKey:"0")}
                    self.skeletalActors.removeValue(forKey:"null")
                    self.ownRiderCapture=nil;self.ownRiderPrevious=nil
                    self.remoteRiderCapture.removeAll();self.remoteRiderPrevious.removeAll();self.remoteRiderFootHandoff.reset()
                }
                owner.onReady={[weak self,weak owner] ready in
                    guard let self,let owner,self.fixedCJ === owner,owner.isReady,
                          ready.sourceIdentity==self.fixedCJSourceIdentity() else{return}
                    guard self.pedModels["0"]==nil || self.pedModels["0"]=="null" else {
                        if let request=self.pendingActorSelection,request.skin==0 {
                            _=self.actorSelection.unavailable(request,sourceIdentity:self.fixedCJSourceIdentity(),message:"FIXED NORMAL CJ CONFLICTS WITH THE EXISTING SKIN0 CATALOGUE")
                        }
                        self.onStatus?("FIXED NORMAL CJ CONFLICTS WITH THE EXISTING SKIN0 CATALOGUE");return
                    }
                    // All maps become visible together, after the final GPU/
                    // source fence. `null` preserves the real PLAYER1 gait.
                    self.pedModels["0"]="null";self.skeletalActors["null"]=ready.gpu.uploaded.actor
                    self.ownRiderCapture=nil;self.ownRiderPrevious=nil;self.remoteRiderCapture.removeAll();self.remoteRiderPrevious.removeAll();self.remoteRiderFootHandoff.reset()
                    self.resumeActorSelection()
                    if self.localSkin==0{self.footAnimationModel="";self.prepareFootAnimation()}
                    self.onStatus?("FIXED NORMAL CJ READY — VEST / DENIM PROFILE")
                }
                owner.onUnavailable={[weak self]error in
                    guard let self else{return}
                    let message="FIXED NORMAL CJ PROFILE UNAVAILABLE: \(error)"
                    if let request=self.pendingActorSelection,request.skin==0 {
                        _=self.actorSelection.unavailable(request,sourceIdentity:self.fixedCJSourceIdentity(),message:message)
                    }
                    self.onStatus?(message)
                }
                fixedCJ=owner
            }catch{
                let message="FIXED NORMAL CJ PROFILE UNAVAILABLE: \(error)"
                if let request=pendingActorSelection,request.skin==0 {
                    _=actorSelection.unavailable(request,sourceIdentity:fixedCJSourceIdentity(),message:message)
                }
                onStatus?(message);return
            }
        }
        _=fixedCJ?.ensure(force:force)
    }

    // Requests at the same origin can finish out of order. These tickets are
    // independent of connection identity and fence scene-owned metadata only.
    private var modelIndexToken=UUID()
    private var vehicleCouplingMetadataToken=UUID()
    private var vehicleTreadsMetadataToken=UUID()
    func loadModelIndex() {
        loadFlightAssets();loadParticleEffects()
        guard let server else { return }
        let modelSource=fixedCJSourceIdentity()
        let modelToken=UUID();modelIndexToken=modelToken
        // Supersede child publications before this generation's physics reply
        // can schedule replacement coupling/support metadata.
        vehicleCouplingMetadataToken=UUID();vehicleTreadsMetadataToken=UUID()
        loadLegacyStockCatalogs()
        loadTrafficOccupantsIfNeeded()
        NativeResourceTransport.dataTask(with:server.path("game/native/weapons.json")) { [weak self] data,response,_ in
            guard (response as? HTTPURLResponse)?.statusCode==200,let data,
                  let catalog=try? NativeWeaponMuzzle.Catalog(data:data) else{return}
            DispatchQueue.main.async { [weak self] in
                guard let self,self.fixedCJSourceIdentity()==modelSource,self.modelIndexToken==modelToken,self.installedSection == nil else{return}
                self.weaponMuzzleCatalog=catalog
            }
        }.resume()
        NativeResourceTransport.dataTask(with:server.path("game/native/riders.json")) { [weak self] data,response,_ in
            guard let data,(response as? HTTPURLResponse)?.statusCode == 200,
                  let definitions = try? JSONDecoder().decode(NativeRiderDefinitions.self,from:data) else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self,self.fixedCJSourceIdentity()==modelSource,self.modelIndexToken==modelToken else{return}
                self.riderDefinitions = definitions
            }
        }.resume()
        NativeResourceTransport.dataTask(with:server.path("game/world/peds.json")) { [weak self] data,response,_ in
            guard let data,(response as? HTTPURLResponse)?.statusCode == 200,
                  let definitions = try? NativeFootAnimationDefinitions(data:data) else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self,self.fixedCJSourceIdentity()==modelSource,self.modelIndexToken==modelToken else{return}
                self.footDefinitions = definitions;self.prepareFootAnimation()
            }
        }.resume()
        NativeResourceTransport.dataTask(with:server.path("game/native/foot-animation.json")) { [weak self] data,response,_ in
            guard let data,(response as? HTTPURLResponse)?.statusCode == 200,
                  let definitions = try? NativeFootWeaponAnimation.load(data:data) else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self,self.fixedCJSourceIdentity()==modelSource,self.modelIndexToken==modelToken,self.installedSection == nil else{return}
                self.footWeaponDefinitions = definitions
                self.remoteFootAnimations.removeAll()
            }
        }.resume()
        NativeResourceTransport.dataTask(with:server.path("game/native/melee.json")) { [weak self] data,response,_ in
            guard let data,(response as? HTTPURLResponse)?.statusCode==200,
                  let definitions=try? NativeMeleeDefinitions(data:data) else{return}
            DispatchQueue.main.async { [weak self] in
                guard let self,self.fixedCJSourceIdentity()==modelSource,self.modelIndexToken==modelToken else{return}
                self.meleeDefinitions=definitions
            }
        }.resume()
        NativeResourceTransport.dataTask(with: server.path("game/native/seating.json")) { [weak self] data,response,_ in
            guard let data,(response as? HTTPURLResponse)?.statusCode == 200,
                  let seating = try? JSONDecoder().decode(NativeVehicleSeating.self,from:data) else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self,self.fixedCJSourceIdentity()==modelSource,self.modelIndexToken==modelToken else{return}
                self.seating = seating
            }
        }.resume()
        environment = NativeWorldEnvironment()
        environment?.load(server: server)
        gameCamera.load(server: server) { [weak self] in
            guard let self,self.fixedCJSourceIdentity()==modelSource,self.modelIndexToken==modelToken else { return };self.gameCamera.setDirection(heading: self.heading,pitch: self.cameraPitch)
        }
        legacyFollowCamera.load(server:server)
        atmosphere.load(server: server)
        regionalWeather.load(server: server)
        weatherParticles.load(server: server)
        waterWaves.load(server: server) { [weak self] in
            guard let self,self.fixedCJSourceIdentity()==modelSource,self.modelIndexToken==modelToken,let water = self.worldWater else { return }
            self.waterMesh = self.makeWater(water); self.nearWaterOrigin = nil
        }
        NativeResourceTransport.dataTask(with: server.path("game/native/effects/waterclear256.png")) { [weak self] data,response,_ in
            guard let data,(response as? HTTPURLResponse)?.statusCode == 200 else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self,self.fixedCJSourceIdentity()==modelSource,self.modelIndexToken==modelToken else{return}
                self.waterTexture = try? self.textureLoader.newTexture(data: data,options: [.SRGB:false,.generateMipmaps:true])
            }
        }.resume()
        let effectsGroup = DispatchGroup(), effectsLock = NSLock()
        var spriteData: Data?, spriteImage: Data?
        for name in ["index.json","atlas.png"] {
            effectsGroup.enter()
            NativeResourceTransport.dataTask(with: server.path("game/native/effects/\(name)")) { data,response,_ in
                effectsLock.lock()
                if (response as? HTTPURLResponse)?.statusCode == 200 {
                    if name == "index.json" { spriteData=data } else { spriteImage=data }
                }
                effectsLock.unlock();effectsGroup.leave()
            }.resume()
        }
        effectsGroup.notify(queue:.main) { [weak self] in
            guard let self,self.fixedCJSourceIdentity()==modelSource,self.modelIndexToken==modelToken, let spriteImage, let spriteData,
                  let document = try? JSONSerialization.jsonObject(with:spriteData) as? [String:Any] else { return }
            self.effectSprites = document["sprites"] as? [String:Int] ?? [:]
            self.effectAtlas = try? self.textureLoader.newTexture(data:spriteImage,options:[.SRGB:false])
        }
        NativeResourceTransport.dataTask(with: server.path("game/native/models/animations.clips.bin")) { [weak self] data, response, _ in
            guard let data, (response as? HTTPURLResponse)?.statusCode == 200 else { return }
            let library = NativeSkeletalAnimationLibrary(data: data)
            DispatchQueue.main.async { [weak self] in
                guard let self,self.fixedCJSourceIdentity()==modelSource,self.modelIndexToken==modelToken else{return}
                self.skeletalLibrary = library;self.prepareFootAnimation()
            }
        }.resume()
        NativeResourceTransport.dataTask(with: server.path("game/native/models/pedestrians.json")) { [weak self] data, _, _ in
            guard let data, let document = try? JSONSerialization.jsonObject(with: data) as? [String: [String: Any]] else { return }
            let anchors = document.mapValues { $0.compactMapValues { ($0 as? [NSNumber])?.map(\.floatValue) } }
            DispatchQueue.main.async { [weak self] in
                guard let self,self.fixedCJSourceIdentity()==modelSource,self.modelIndexToken==modelToken else{return}
                self.pedestrianAnchors = anchors
            }
        }.resume()
        refreshWorldSharpSource()
        NativeResourceTransport.dataTask(with: server.path("game/native/models/index.json")) { [weak self] data, _, _ in
            guard let self, let data,
                  let index = try? JSONSerialization.jsonObject(with: data) as? [String: [String: String]] else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self,self.fixedCJSourceIdentity()==modelSource,self.modelIndexToken==modelToken else{return}
                self.vehicleModels = index["vehicles"] ?? [:]
                self.pedModels = index["peds"] ?? [:]
                self.weaponModels = index["weapons"] ?? [:]
                self.bindPedAtlasFamilies(index["pedAtlasV1"] ?? [:],v2:index["pedAtlasV2"] ?? [:],source:modelSource)
                if self.fixedCJ?.isReady==true,self.pedModels["0"]==nil{self.pedModels["0"]="null"}
                for key in self.legacyModelDefinitions.keys where (20001...30000).contains(key){self.pedModels[String(key)]="samp-dl-\(key)"}
                self.resumeActorSelection()
                self.loadActor(self.pedModels[String(self.localSkin)] ?? "bmori")
                self.loadActor("colt45")
            }
        }.resume()
        NativeResourceTransport.dataTask(with: server.path("game/native/samp-skins.json")) { [weak self] data, response, _ in
            guard (response as? HTTPURLResponse)?.statusCode == 200, let data else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self,self.fixedCJSourceIdentity()==modelSource,self.modelIndexToken==modelToken else{return}
                _=self.loadLegacySkinCatalog(data)
            }
        }.resume()
        NativeResourceTransport.dataTask(with: server.path("game/native/handling.json")) { [weak self] data, _, _ in
            guard let self, let data,
                  let document = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let rows = document["rows"] as? [String: [Any]] else { return }
            let handling = rows.compactMapValues { VehicleHandling(row: $0) }
            let info = document["vehicles"] as? [String: [String: String]] ?? [:]
            DispatchQueue.main.async { [weak self] in
                guard let self,self.fixedCJSourceIdentity()==modelSource,self.modelIndexToken==modelToken else{return}
                self.vehicleHandling = handling
                self.vehicleInfo = info
                self.activeHandling = handling[self.activeVehicleModel]
            }
        }.resume()
        NativeResourceTransport.dataTask(with: server.path("game/native/vehicles.physics.json")) { [weak self] data,response,_ in
            guard let data, (response as? HTTPURLResponse)?.statusCode == 200 else { return }
            let cameraDefinitions = (try? JSONDecoder().decode(CameraVehicleDocument.self,from: data))?.models ?? [:]
            let suspensionRows = ((try? JSONSerialization.jsonObject(with:data)) as? [String:Any])?["models"] as? [String:[String:Any]] ?? [:]
            var suspension = [Int:NativeRemoteSuspension.Configuration]()
            if suspensionRows.count<=1024 {for(key,row)in suspensionRows {
                if let value=NativeRemoteSuspension.Configuration(row),String(value.model)==key{suspension[value.model]=value}
            }}
            DispatchQueue.main.async { [weak self] in
                guard let self,self.fixedCJSourceIdentity()==modelSource,self.modelIndexToken==modelToken else{return}
                self.vehicleCoupling?.reset(connection:self.couplingConnection)
                self.groundVehicle?.loadDefinitions(data);self.cameraVehicleDefinitions = cameraDefinitions
                self.remoteSuspensionConfigurations = suspension
                self.localShotTyreDefinitions=NativeLocalShots.carTyreCatalog(suspensionRows)
                self.supportScene?.clear()
                if let snapshot=self.couplingSnapshot {self.applyVehicleCouplings(snapshot.links,revision:snapshot.revision,connection:snapshot.connection)}
                self.loadVehicleCouplingDefinitions()
                self.loadVehicleTreads()
            }
        }.resume()
        NativeResourceTransport.dataTask(with:server.path("game/native/trains.json")) { [weak self] data,response,_ in
            guard let data,(response as? HTTPURLResponse)?.statusCode==200 else{return}
            DispatchQueue.main.async { [weak self] in
                guard let self, self.fixedCJSourceIdentity() == modelSource, self.modelIndexToken == modelToken,
                      self.installedSection?.originalTrainTracks == nil else { return }
                self.groundVehicle?.loadTracks(data)
            }
        }.resume()
    }

    private func loadVehicleCouplingDefinitions() {
        guard let server else{return}
        let source=fixedCJSourceIdentity(),token=UUID();vehicleCouplingMetadataToken=token
        NativeResourceTransport.dataTask(with:server.path("game/native/vehicle-coupling.json")) { [weak self] data,response,_ in
            guard let data,(response as? HTTPURLResponse)?.statusCode==200 else{return}
            DispatchQueue.main.async {
                guard let self,self.fixedCJSourceIdentity()==source,self.vehicleCouplingMetadataToken==token else{return}
                self.groundVehicle?.loadCouplingDefinitions(data)
                self.supportScene?.invalidatePoses()
                if self.driving {self.groundVehicle?.setWorkingValue(self.remoteVehicles.first{$0.id==self.currentVehicleID}?.work ?? 0)}
            }
        }.resume()
    }

    private func loadVehicleTreads() {
        guard let server else{return}
        let source=fixedCJSourceIdentity(),token=UUID();vehicleTreadsMetadataToken=token
        NativeResourceTransport.dataTask(with:server.path("game/native/vehicle-treads.json")) { [weak self] data,response,_ in
            guard let data,(response as? HTTPURLResponse)?.statusCode==200 else{return}
            DispatchQueue.main.async {
                guard let self,self.fixedCJSourceIdentity()==source,self.vehicleTreadsMetadataToken==token else{return}
                _ = self.supportScene?.load(data)
            }
        }.resume()
    }

    func legacySupportedObjectRoot(_ id: UInt16, receivedAt: Double = .infinity) -> SIMD3<Float>? {
        guard let createdAt = legacyObjectCreatedAt[id], receivedAt >= createdAt,
              let handle = legacyCollisionHandles[id]?.first,
              let motion = legacyCollisionWorld?.motion(entityID: handle.entityID) else { return nil }
        return motion.transform.position
    }

    private func remoteSupportTransform(_ id: String) -> simd_float4x4? {
        // The visible roof follows its driver's presented pose. The
        // independently predicted collision body can be ahead of that pose.
        let isLocalSupport = driving && currentVehicleID == id && groundVehicle?.active == true
        return sharedVehicleFrame(id: id)?.transform ??
            (isLocalSupport ? groundVehicle?.modelTransform : groundVehicle?.otherVehicle(id)?.transform)
    }

    private func remoteSupportPosition(_ player:RemotePlayer)->SIMD3<Float>? {
        guard player.vehicleID==nil,player.ridingVehicleID==nil else{return nil}
        let legacy = player.legacyFootSupport.map { NativeSAMPProtocol.FootSupport(id: $0.id, offset: $0.offset) }
        if let legacy, let object = legacy.objectID {
            guard let root = legacySupportedObjectRoot(object, receivedAt: player.packetReceivedAt) else { return nil }
            return legacy.root(supportRoot: root).map(NativeSAMPPedCoordinates.feet)
        }
        guard let id = player.supportVehicleID, let transform = remoteSupportTransform(id) else { return nil }
        if let legacy {
            return legacy.root(supportRoot: SIMD3(transform.columns.3.x, transform.columns.3.y, transform.columns.3.z))
                .map(NativeSAMPPedCoordinates.feet)
        }
        let at=transform*SIMD4(player.supportOffset,1)
        return SIMD3(at.x,at.y,at.z)
    }

    private func actorName(code: String) -> String? {
        if code.hasPrefix("s") { return pedModels[String(code.dropFirst())] }
        return vehicleModels[String(code.split(separator: ".").first ?? "")]
    }

    private func loadActor(_ name: String) {
        if let actor = installedActors[name] {
            skeletalActors[name] = actor.gpu.actor
            return
        }
        invalidatePedAtlasSourceIfChanged()
        if name == "null" {
            if let ready=fixedCJ?.ready{skeletalActors[name]=ready.gpu.uploaded.actor}else{ensureFixedCJ()}
            return
        }
        if let custom=legacyPedModels[name]{skeletalActors[name]=custom.actor;return}
        if let original=stockPedResource(name){skeletalActors[name]=original.actor;return}
        let isPed=pedModels.values.contains(name),isVehicle=vehicleModels.values.contains(name)
        if isPed,let family=pedAtlasFamilies[name] {pedAtlasDemand.insert(name);loadPedAtlasActor(name,family:family);return}
        let complete=actorMeshes[name] != nil && (!isPed || skeletalActors[name] != nil) &&
            (!isVehicle || (vehicleRigs[name] != nil && vehicleRigMeshes[name] != nil))
        guard !name.isEmpty,!complete,!actorLoading.contains(name),
              Date()>=(actorRetryAfter[name] ?? .distantPast),
              let server else { return }
        actorLoading.insert(name)
        let actorSource=fixedCJSourceIdentity()
        let group = DispatchGroup()
        let lock = NSLock()
        var binary: Data?
        var image: Data?
        var animation: Data?
        var skeleton: Data?
        var attachment: Data?
        var parts: Data?
        var rigBinary:Data?,rigImage:Data?,rigMetadata:Data?
        if isVehicle {
            for suffix in ["bin","png","json"] {
                group.enter()
                // Rig hierarchy export can change draw traversal, indices and
                // texture layers together. Never combine a fresh hierarchy
                // with an older cached binary/atlas from the same URL.
                let request=URLRequest(url:server.path("game/native/models/\(name).rig.\(suffix)"),cachePolicy:.reloadIgnoringLocalCacheData)
                NativeResourceTransport.dataTask(with:request) { data,response,_ in
                    lock.lock()
                    if (response as? HTTPURLResponse)?.statusCode==200 {
                        if suffix=="bin" {rigBinary=data} else if suffix=="png" {rigImage=data} else {rigMetadata=data}
                    }
                    lock.unlock();group.leave()
                }.resume()
            }
        }
        group.enter()
        NativeResourceTransport.dataTask(with: server.path("game/native/models/\(name).parts.json")) { data, response, _ in
            lock.lock()
            if (response as? HTTPURLResponse)?.statusCode == 200 { parts = data }
            lock.unlock()
            group.leave()
        }.resume()
        group.enter()
        NativeResourceTransport.dataTask(with: server.path("game/native/models/\(name).bin")) { data, response, _ in
            lock.lock()
            if (response as? HTTPURLResponse)?.statusCode == 200 { binary = data }
            lock.unlock()
            group.leave()
        }.resume()
        group.enter()
        NativeResourceTransport.dataTask(with: server.path("game/native/models/\(name).png")) { data, response, _ in
            lock.lock()
            if (response as? HTTPURLResponse)?.statusCode == 200 { image = data }
            lock.unlock()
            group.leave()
        }.resume()
        if isPed {
            group.enter()
            NativeResourceTransport.dataTask(with: server.path("game/native/models/\(name).skel.bin")) { data, response, _ in
                lock.lock()
                let usable = (response as? HTTPURLResponse)?.statusCode == 200
                if usable { skeleton = data }
                lock.unlock()
                if usable { group.leave() }
                else {
                    NativeResourceTransport.dataTask(with: server.path("game/native/models/\(name).anim.bin")) { data, response, _ in
                        lock.lock()
                        if (response as? HTTPURLResponse)?.statusCode == 200 { animation = data }
                        lock.unlock(); group.leave()
                    }.resume()
                }
            }.resume()
            group.enter()
            NativeResourceTransport.dataTask(with: server.path("game/native/models/\(name).hand.bin")) { data, response, _ in
                lock.lock()
                if (response as? HTTPURLResponse)?.statusCode == 200 { attachment = data }
                lock.unlock()
                group.leave()
            }.resume()
        }
        group.notify(queue: .main) { [weak self] in
            guard let self else { return }
            self.actorLoading.remove(name)
            // A newly advertised family may not be replaced by an older generic request.
            guard self.fixedCJSourceIdentity()==actorSource,self.pedAtlasFamilies[name]==nil else{return}
            // A partial mesh must not permanently suppress skeleton/rig retry.
            // Publish the required family together only after all stages pass.
            self.actorRetryAfter[name]=Date().addingTimeInterval(2)
            guard let binary, let image,
                  let world = try? WorldBinary(data: binary),
                  let atlas = try? self.textureLoader.newTexture(data: image, options: [.SRGB: false]),
                  let vertices = self.device.makeBuffer(bytes: world.vertices,
                                                       length: world.vertices.count * MemoryLayout<NativeVertex>.stride),
                  let indices = self.device.makeBuffer(bytes: world.indices,
                                                      length: world.indices.count * MemoryLayout<UInt32>.stride) else { return }
            let stagedMesh=Mesh(vertices:vertices,indices:indices,indexCount:world.indices.count,atlas:atlas)
            let stagedActor=skeleton.flatMap{NativeSkeletalActor(data:$0,vertexCount:world.vertices.count,device:self.device)}
            guard !isPed || stagedActor != nil else{return}
            var stagedRig:NativeVehicleRig?,stagedRigMesh:Mesh?,stagedMasks:[(Int,Mesh)]=[]
            var stagedShotMesh:NativeLocalShotMesh?
            var stagedVehicleTextures:NativeVehicleTextures?
            if let rigBinary,let rigImage,let rigMetadata,let rig=NativeVehicleRig(data:rigMetadata),
               rig.validatesAssetFamily(binary:rigBinary,atlas:rigImage),
               let meshData=rig.meshData(rigBinary),let geometry=try? WorldBinary(data:meshData),rig.document.draws.allSatisfy({$0.start<=geometry.indices.count && $0.count<=geometry.indices.count-$0.start}),
               let atlas=try? self.textureLoader.newTexture(data:rigImage,options:[.SRGB:false]),
               let vertices=self.device.makeBuffer(bytes:geometry.vertices,length:geometry.vertices.count*MemoryLayout<NativeVertex>.stride),
               let indices=self.device.makeBuffer(bytes:geometry.indices,length:geometry.indices.count*4) {
                if rig.document.version==3 {
                    guard self.vehicleNativePipeline != nil,
                          let textures=try? NativeVehicleTextures(device:self.device,queue:self.queue,atlas:atlas,rig:rig,world:geometry) else{return}
                    stagedVehicleTextures=textures
                }
                rig.installSortCenters(positions:geometry.vertices.map{SIMD3($0.position.x,$0.position.y,$0.position.z)},indices:geometry.indices)
                stagedShotMesh=NativeLocalShotMesh(positions:geometry.vertices.map{SIMD3($0.position.x,$0.position.y,$0.position.z)},indices:geometry.indices,
                    surfaces:rig.document.draws.map{part in
                        // Older base-vehicle exports share the proven original
                        // DoubleSide/NormalBlending factory defaults. New exports
                        // retain raw material values for additional materials.
                        .init(node:part.node,start:part.start,count:part.count,side:part.materialSide ?? 2,
                              transparent:part.materialTransparent ?? ((part.opacity ?? 1)<1 || part.alphaTest>0),
                              opacity:part.opacity ?? 1,additive:part.meshAdditive == true || part.materialBlending==2)
                    })
                stagedRig=rig
                stagedRigMesh=Mesh(vertices:vertices,indices:indices,indexCount:geometry.indices.count,atlas:atlas)
                stagedMasks=(rig.document.waterMasks ?? []).compactMap { mask -> (Int,Mesh)? in
                    let vertices=stride(from:0,to:mask.positions.count,by:3).map { index in
                        NativeVertex(position:SIMD4(mask.positions[index],mask.positions[index+1],mask.positions[index+2],1),uvLayer:.zero,tint:SIMD4(repeating:1),dusk:SIMD4(repeating:1))
                    }
                    guard !vertices.isEmpty,!mask.indices.isEmpty,
                          let vertexBuffer=self.device.makeBuffer(bytes:vertices,length:vertices.count*MemoryLayout<NativeVertex>.stride),
                          let indexBuffer=self.device.makeBuffer(bytes:mask.indices,length:mask.indices.count*4) else{return nil}
                    return (mask.node,Mesh(vertices:vertexBuffer,indices:indexBuffer,indexCount:mask.indices.count,atlas:atlas))
                }
            }
            guard !isVehicle || (stagedRig != nil && stagedRigMesh != nil) else{return}
            self.actorMeshes[name]=stagedMesh
            if let stagedActor{self.skeletalActors[name]=stagedActor}
            if let rig=stagedRig,let mesh=stagedRigMesh{
                self.vehicleRigs[name]=rig;self.vehicleRigMeshes[name]=mesh;self.vehicleWaterMasks[name]=stagedMasks
                self.localShotMeshes[name]=stagedShotMesh
                self.vehicleTextures[name]=stagedVehicleTextures
                if self.activeVehicleModel==String(rig.document.id){self.groundVehicle?.setDamageHinges(rig.damageHinges)}
            }
            self.actorRetryAfter.removeValue(forKey:name)
            if let parts, let decoded = try? JSONDecoder().decode(ActorParts.self, from: parts) {
                if let seat = decoded.driverSeat, seat.count == 3 { self.vehicleSeats[name] = SIMD3(seat[0],seat[1],seat[2]) }
                self.actorParts[name] = decoded.parts.filter {
                    $0.start >= 0 && $0.count > 0 && $0.start + $0.count <= world.indices.count && $0.pivot.count == 3
                }
            }
            if let animation,
               let frames = NativeActorAnimation(data: animation, vertexCount: world.vertices.count,
                                                 device: self.device) {
                self.actorAnimations[name] = frames
            }
            if let attachment, let hand = NativeActorAttachment(data: attachment) {
                self.actorAttachments[name] = hand
            }
        }
    }

    private func pedAtlasError(_ name:String,_ message:String) {
        if pedAtlasErrors.insert(name).inserted{onStatus?(message)}
    }
    private func clearPedAtlas(_ name:String) {
        pedAtlasLoads.removeValue(forKey:name)?.request?.cancel()
        pedAtlasAdmission.removeValue(forKey:name)
        actorMeshes.removeValue(forKey:name);skeletalActors.removeValue(forKey:name)
        actorAnimations.removeValue(forKey:name);actorParts.removeValue(forKey:name);actorAttachments.removeValue(forKey:name)
        pedAtlasGPU.removeValue(forKey:name);actorRetryAfter.removeValue(forKey:name);pedAtlasErrors.remove(name)
    }
    private func invalidatePedAtlasSourceIfChanged() {
        guard let source=pedAtlasSource,source != fixedCJSourceIdentity() else{return}
        for name in Set(pedAtlasGPU.keys).union(pedAtlasLoads.keys).union(pedAtlasAdmission.keys){clearPedAtlas(name)}
        pedAtlasLoader.cancelAll()
        // Keep the old advertised catalogue fenced. A source change cannot
        // silently downgrade these names to legacy PNGs before a real rebind.
    }
    private func bindPedAtlasFamilies(_ v1:[String:String],v2:[String:String]=[:],source:String) {
        let families=v1.merging(v2){_,new in new}
        let allowed=Set(pedModels.values).subtracting(["null"]).subtracting(vehicleModels.values).subtracting(weaponModels.values)
        let admitted=families.filter{allowed.contains($0.key) && !$0.key.hasPrefix("samp-dl-")}
        let changed=Set(pedAtlasFamilies.keys).union(admitted.keys).filter{
            pedAtlasSource != source || pedAtlasFamilies[$0] != admitted[$0] || pedAtlasV2Names.contains($0) != (v2[$0] != nil)
        }
        for name in changed{clearPedAtlas(name)}
        pedAtlasFamilies=admitted;pedAtlasV2Names=Set(v2.keys).intersection(admitted.keys);pedAtlasSource=source
        if admitted.count != families.count{onStatus?("PED ATLAS CATALOGUE HAS UNKNOWN MODEL ENTRIES")}
    }
    private func loadPedAtlasActor(_ name:String,family:String) {
        let source=fixedCJSourceIdentity()
        if let bound=pedAtlasGPU[name],bound.family==family,bound.source==source,
           actorMeshes[name] != nil,skeletalActors[name] != nil{return}
        let native=pedAtlasV2Names.contains(name)
        let shadersReady=native ? (pedNativePipeline != nil && pedNativeAnimatedPipeline != nil && pedNativeSkeletalPipeline != nil):
            (pedAtlasPipeline != nil && pedAtlasAnimatedPipeline != nil && pedAtlasSkeletalPipeline != nil)
        guard pedAtlasSource==source,NativePedAtlasFamily.version(in:family,model:name)==(native ? 2:1),shadersReady,
              let server else{
            pedAtlasError(name,"PED ATLAS FAMILY/SHADER IS UNAVAILABLE: \(name)");return
        }
        guard pedAtlasLoads[name]==nil,Date()>=(actorRetryAfter[name] ?? .distantPast) else{return}
        let token=UUID()
        // Own the admission before calling the asynchronous factory.
        pedAtlasAdmission[name]=token;pedAtlasLoads[name]=PedAtlasLoad(token:token,request:nil)
        let request=pedAtlasLoader.load(model:name,path:family,source:source,server:server,
            priority:name==pedModels[String(localSkin)] ? 1:0){[weak self] result in
            guard let self,self.pedAtlasAdmission[name]==token,self.pedAtlasLoads[name]?.token==token else{
                if case .success(let payload)=result{payload.close()};return
            }
            let owned=self.pedAtlasLoads.removeValue(forKey:name)?.request
            guard self.fixedCJSourceIdentity()==source,self.pedAtlasSource==source,self.pedAtlasFamilies[name]==family,
                  owned?.isCancelled != true else{if case .success(let payload)=result{payload.close()};return}
            self.actorRetryAfter[name]=Date().addingTimeInterval(2)
            switch result {
            case .failure(let error):
                if (error as? NativePedAtlasLoader.Failure) != .cancelled {
                    self.pedAtlasError(name,"PED ATLAS LOAD FAILED: \(name): \(error.localizedDescription)")
                }
            case .success(let payload):
                let installed=payload.consume{_,files -> Bool in
                    let world=payload.world,validated=payload.layout
                    guard let image=files["atlas"],let skin=files["skeleton"],
                          let atlas=try? self.textureLoader.newTexture(data:image,options:[.SRGB:false,.generateMipmaps:false]),
                          atlas.width==validated.width,atlas.height==validated.height,
                          let vertices=self.device.makeBuffer(bytes:world.vertices,length:world.vertices.count*MemoryLayout<NativeVertex>.stride),
                          let indices=self.device.makeBuffer(bytes:world.indices,length:world.indices.count*4),
                          let rectangles=self.device.makeBuffer(bytes:validated.vectors,length:validated.vectors.count*MemoryLayout<SIMD4<Float>>.stride),
                          let actor=NativeSkeletalActor(data:skin,vertexCount:world.vertices.count,device:self.device) else{return false}
                    let hand=files["hand"].flatMap(NativeActorAttachment.init(data:))
                    let parts=files["parts"].flatMap{try? JSONDecoder().decode(ActorParts.self,from:$0)}
                    guard files["hand"]==nil || hand != nil,files["parts"]==nil || parts != nil,
                          owned?.isCancelled != true,self.fixedCJSourceIdentity()==source,
                          self.pedAtlasSource==source,self.pedAtlasFamilies[name]==family,self.pedAtlasAdmission[name]==token else{return false}
                    guard (validated.hardware != nil)==native else{return false}
                    if native,let parts {
                        guard parts.parts.allSatisfy({$0.start>=0 && $0.count>0 && $0.count<=world.indices.count &&
                            $0.start<=world.indices.count-$0.count && $0.start%3==0 && $0.count%3==0 &&
                            $0.pivot.count==3 && $0.pivot.allSatisfy(\.isFinite)}) else{return false}
                    }
                    let images:NativePedTextureArrays?
                    if let plan=validated.hardware {
                        guard let uploaded=try? NativePedTextureArrays(device:self.device,queue:self.queue,atlas:atlas,plan:plan) else{return false}
                        images=uploaded
                    }else{images=nil}
                    guard owned?.isCancelled != true,self.fixedCJSourceIdentity()==source,self.pedAtlasSource==source,
                          self.pedAtlasFamilies[name]==family,self.pedAtlasAdmission[name]==token else{return false}
                    self.actorMeshes[name]=Mesh(vertices:vertices,indices:indices,indexCount:world.indices.count,atlas:atlas)
                    self.skeletalActors[name]=actor
                    self.pedAtlasGPU[name]=PedAtlasGPU(family:family,source:source,layout:rectangles,
                        textureBytes:validated.textureBytes+(images?.allocatedBytes ?? 0),native:images)
                    self.actorAnimations.removeValue(forKey:name)
                    if let hand{self.actorAttachments[name]=hand}else{self.actorAttachments.removeValue(forKey:name)}
                    if let parts {
                        self.actorParts[name]=parts.parts.filter{$0.start>=0 && $0.count>0 && $0.count<=world.indices.count && $0.start<=world.indices.count-$0.count && $0.pivot.count==3}
                    }else{self.actorParts.removeValue(forKey:name)}
                    self.actorRetryAfter.removeValue(forKey:name);self.pedAtlasErrors.remove(name)
                    return true
                } ?? false
                if !installed,self.pedAtlasAdmission[name]==token {
                    self.pedAtlasError(name,"PED ATLAS GPU ADMISSION FAILED: \(name)")
                }
            }
        }
        if pedAtlasLoads[name]?.token==token{pedAtlasLoads[name]?.request=request}else{request.cancel()}
    }

    private func nativeCameraVehicle() -> NativeGameCamera.Vehicle? {
        if isPassenger {
            guard let id=currentVehicleID,let frame=passengerFrame,frame.vehicle.id==id else{return nil}
            // Shared transform is already the GTA model-root frame. Its
            // translation includes the rotated origin exactly once.
            let matrix=frame.transform
            func column(_ index:Int)->SIMD3<Float>{let c=matrix[index];return SIMD3(c.x,c.y,c.z)}
            func vector(_ row:[Float]?)->SIMD3<Float>?{guard let row,row.count==3 else{return nil};return SIMD3(row[0],row[1],row[2])}
            let seats=riderDefinitions?.models[activeVehicleModel]?.seats
            let eye=passengerSeat.flatMap{index in seats.flatMap{$0.indices.contains(index) ? $0[index].position:nil}}
            let kind: String, bounds: NativeGameCamera.Bounds, heightAboveRoad: Float
            if let definition = installedSection?.roadCars[activeVehicleModel]?.physics {
                let box = definition.bounds
                let installedKind = definition.configuration.kind
                kind = installedKind == "bike" || NativeGameCamera.isAirOrWater(installedKind) ? installedKind : "car"
                bounds = .init(maxX: box.maxX, minY: box.minY, maxZ: box.maxZ, min: box.minimum, max: box.maximum)
                heightAboveRoad = Float(definition.configuration.origin)
            } else if let definition = cameraVehicleDefinitions[activeVehicleModel] {
                let box = definition.bounds
                kind = definition.kind
                bounds = .init(maxX: box.maxX, minY: box.minY, maxZ: box.maxZ, min: vector(box.box?.min), max: vector(box.box?.max))
                heightAboveRoad = definition.origin
            } else { return nil }
            // Shared poses carry no suspension contacts. Four invented contacts
            // would engage the parked pitch constraint on bikes and airborne planes.
            let wheels = installedSection != nil && (kind == "plane" || kind == "bike") ? 0 : 4
            return .init(kind:kind,position:column(3),forward:column(1),right:column(0),up:column(2),
                moveSpeed:frame.velocity/50,turnSpeed:frame.angularVelocity/50,wheels:wheels,
                bounds:bounds,heightAboveRoad:heightAboveRoad,eye:eye,passenger:true)
        }
        if let value = groundVehicle?.cameraFrame {
            return NativeGameCamera.Vehicle(kind: vehicleKind == "helicopter" ? "heli" : vehicleKind == "bicycle" ? "bike" : vehicleKind,
                position: value.position,forward: value.forward,right: value.right,up: value.up,
                moveSpeed: value.moveSpeed,turnSpeed: value.turnSpeed,wheels: value.wheels,
                bounds: .init(maxX: value.maxX,minY: value.minY,maxZ: value.maxZ,min: value.minimum,max: value.maximum),
                heightAboveRoad: value.heightAboveRoad,eye: value.eye)
        }
        guard let definition = cameraVehicleDefinitions[activeVehicleModel] else { return nil }
        let forward = SIMD3<Float>(sin(heading)*cos(vehiclePitch),cos(heading)*cos(vehiclePitch),sin(vehiclePitch))
        let right = SIMD3<Float>(cos(heading),-sin(heading),0),up = simd_normalize(simd_cross(right,forward))
        func vector(_ row: [Float]?) -> SIMD3<Float>? { guard let row,row.count == 3 else { return nil };return SIMD3(row[0],row[1],row[2]) }
        let eye = vector(definition.driverEye)
        let bounds = definition.bounds
        return NativeGameCamera.Vehicle(kind: definition.kind,position: camera,forward: forward,right: right,up: up,
            moveSpeed: forward*(drivingSpeed/50)+SIMD3(0,0,flightVerticalSpeed/50),turnSpeed: .zero,wheels: flightVerticalSpeed == 0 ? 4 : 0,
            bounds: .init(maxX: bounds.maxX,minY: bounds.minY,maxZ: bounds.maxZ,min: vector(bounds.box?.min),max: vector(bounds.box?.max)),
            heightAboveRoad: definition.origin,eye: eye)
    }

    private var legacyGravity:Float?
    private func receiveLegacyVehicleVelocity(_ value:SIMD3<Float>,angular:Bool) {
        guard driving,!isPassenger,let id=currentVehicleID else{return}
        if pendingLegacyVehicleMotion?.id != id {pendingLegacyVehicleMotion=(id,nil,nil)}
        if angular {pendingLegacyVehicleMotion?.angular=value}
        else {pendingLegacyVehicleMotion?.linear=value}
        applyLegacyVehicleMotion()
    }
    private func applyLegacyVehicleMotion() {
        guard let motion=pendingLegacyVehicleMotion else{return}
        guard driving,!isPassenger,currentVehicleID==motion.id else {pendingLegacyVehicleMotion=nil;return}
        guard let ground=groundVehicle,ground.active else{return}
        pendingLegacyVehicleMotion=nil
        if let linear=motion.linear {_=ground.setServerVelocity(linear,angular:false)}
        if let angular=motion.angular {_=ground.setServerVelocity(angular,angular:true)}
        drivingSpeed=ground.speed
    }
    private func receiveLegacyVehiclePosition(_ id:UInt16,root:SIMD3<Float>) {
        let identity=String(id)
        _=groundVehicle?.removeOtherVehicle(id:identity)
        guard driving,currentVehicleID==identity,!isPassenger else {
            if isPassenger,currentVehicleID==identity {passengerFrame=sharedVehicleFrame(id:identity)}
            return
        }
        pendingVehicleSnapshot=nil;pendingLegacyVehicleMotion=nil
        camera=root
        _=groundVehicle?.setServerPosition(root)
        if groundVehicle?.active==true {camera=groundVehicle!.modelPosition}
        drivingSpeed=0;verticalSpeed=0;gameCamera.beginVehicle();loadNearby()
    }
    private func receiveLegacyVehicleHeading(_ id:UInt16,heading facing:Float) {
        let identity=String(id)
        _=groundVehicle?.removeOtherVehicle(id:identity)
        guard driving,currentVehicleID==identity,!isPassenger else {
            if isPassenger,currentVehicleID==identity {passengerFrame=sharedVehicleFrame(id:identity)}
            return
        }
        pendingVehicleSnapshot=nil
        heading=facing;actorHeading=facing;vehiclePitch=0;vehicleFallbackRoll=0
        _=groundVehicle?.setServerHeading(facing)
        if groundVehicle?.active==true {camera=groundVehicle!.modelPosition}
    }
    func receiveLegacyGameplay(_ event:NativeSAMPGameplayCommands.Event) {
        let now=ProcessInfo.processInfo.systemUptime
        let seed=legacyCameraSample?.pose ?? gameCameraFrame.map{NativeSAMPGameCamera.Pose(eye:$0.source,target:$0.target,up:$0.up)}
        let revision=legacyGameCamera.followRevision
        do {
            guard try legacyGameCamera.apply(event,at:now,seed:seed) else{return}
            switch event.command {
            case .reset:legacyGravity=nil;pendingLegacyVehicleMotion=nil;_ = groundVehicle?.world.setLegacyGravity(nil);legacyWeatherOverride=nil;setLegacyPlayerPedAnimations(nil)
            case .playerPedAnimations(let enabled):setLegacyPlayerPedAnimations(enabled)
            case .gravity(let value):
                if groundVehicle?.world.setLegacyGravity(value) != false{legacyGravity=value}
                else{onStatus?("SERVER GRAVITY COULD NOT BE APPLIED")}
            case .vehiclePosition(let id,let root):receiveLegacyVehiclePosition(id,root:root)
            case .vehicleHeading(let id,let facing):receiveLegacyVehicleHeading(id,heading:facing)
            case .vehicleVelocity(let angular,let value):receiveLegacyVehicleVelocity(value,angular:angular)
            default:break
            }
            if revision != legacyGameCamera.followRevision {
                gameCamera.resetFoot(heading:actorHeading,pitch:cameraPitch)
                gameCamera.beginVehicle();legacyCameraSubject=nil
            }
            if !legacyGameCamera.spectating{legacySpectatorAccumulator=0}
        }catch{onStatus?("SERVER CAMERA COMMAND REJECTED: \(error)")}
    }
    func legacySpawned(generation:UInt64?) {
        legacyNetworkCamera = nil
        _=try?legacyGameCamera.spawned(at:ProcessInfo.processInfo.systemUptime,generation:generation)
        legacyCameraSample=nil;legacyCameraSubject=nil;legacyCameraDiagnostics.removeAll();legacySpectatorAccumulator=0
    }
    func rebaseLegacyObjectClock(){legacyObjectClock.reset()}
    private func legacySubjectFrame(_ subject:NativeSAMPGameCamera.Subject,mode:NativeSAMPGameplayCommands.SpectateMode,delta:Float,now:Double)->NativeSAMPGameCamera.SubjectFrame? {
        if legacyCameraSubject != subject {
            legacyCameraSubject=subject;legacyFollowCamera.resetFoot(heading:heading,pitch:cameraPitch);legacyFollowCamera.beginVehicle()
            legacyFollowCamera.setFootZoom(gameCamera.footZoom);legacyFollowCamera.setVehicleView(gameCamera.vehicleView)
        }
        var focus:SIMD3<Float>,frame:NativeGameCamera.Frame?
        switch subject {
        case .player(let id):
            guard let player=remotePlayers.first(where:{$0.id==String(id)})else{return nil}
            focus=player.position+SIMD3(0,0,1)
            if mode == .normal {
                frame=legacyFollowCamera.followFoot(.init(position:player.position,actorHeading:player.heading,weapon:player.weapon,
                    aiming:player.aim != nil,crouching:player.crouching,planarSpeed:hypot(player.velocity.x,player.velocity.y)),delta:delta)
            }
        case .vehicle(let id):
            let driver=remotePlayers.first(where:{$0.vehicleID==String(id)})
            let vehicle=remoteVehicles.first(where:{$0.id==String(id)}).map{predictedVehicle($0)}
            guard let bodyPosition=driver?.position ?? vehicle?.position else{return nil}
            let code=driver?.code ?? vehicle?.code ?? "",model=String(code.split(separator:".").first ?? "")
            guard let definition=cameraVehicleDefinitions[model]else{return nil}
            let yaw=driver?.heading ?? vehicle?.heading ?? 0,pitch=driver?.pitch ?? vehicle?.pitch ?? 0,roll=driver?.roll ?? vehicle?.roll ?? 0
            let position=bodyPosition+NativeGroundVehicle.modelOffset(origin:definition.origin,heading:yaw,pitch:pitch,roll:roll)
            focus=position
            if mode == .normal {
                let transform=Self.rotationZ(-yaw)*Self.rotationX(pitch)*Self.rotationY(roll)
                let forward=SIMD3(transform.columns.1.x,transform.columns.1.y,transform.columns.1.z)
                let right=SIMD3(transform.columns.0.x,transform.columns.0.y,transform.columns.0.z)
                let up=SIMD3(transform.columns.2.x,transform.columns.2.y,transform.columns.2.z)
                func vector(_ row:[Float]?)->SIMD3<Float>?{guard let row,row.count==3 else{return nil};return SIMD3(row[0],row[1],row[2])}
                let bounds=definition.bounds
                let input=NativeGameCamera.Vehicle(kind:definition.kind,position:position,forward:forward,right:right,up:up,
                    moveSpeed:(driver?.velocity ?? .zero)/50,turnSpeed:(driver?.angularVelocity ?? .zero)/50,wheels:4,
                    bounds:.init(maxX:bounds.maxX,minY:bounds.minY,maxZ:bounds.maxZ,min:vector(bounds.box?.min),max:vector(bounds.box?.max)),
                    heightAboveRoad:definition.origin,eye:vector(definition.driverEye))
                frame=legacyFollowCamera.followVehicle(input,delta:delta,nowMilliseconds:now*1000)
            }
        }
        // Normal mode uses the existing native game-camera algorithms. Side
        // mode has no verified adapter yet; the owner holds its last safe view.
        return .init(focus:focus,normal:frame.map{.init(eye:$0.source,target:$0.target)},normalProvenance:.nativeGameCameraAdapter)
    }
    func receiveLegacyObject(_ event:NativeSAMPObjects.Event) throws {
        let now = ProcessInfo.processInfo.systemUptime
        try legacyObjects.apply(event, at: now)
        switch event {
        case .create(let value):
            removeLegacyObjectCollision(value.id)
            legacyObjectCreatedAt[value.id] = now
        case .destroy(let id):
            removeLegacyObjectCollision(id)
            legacyObjectCreatedAt.removeValue(forKey: id)
        default: break
        }
        refreshLegacyStockReferences()
    }
    private enum LegacyStockMetadata {
        case models(NativeSAMPStockModels,String),collision(NativeSAMPStockCollisionCatalog)
    }
    /// Only our configured asset origin's LAN access token is eligible. The
    /// policy discards local identity, original-site and Discord cookies.
    private func legacyStockAccess()->NativeStockAssetAccess? {
        guard let server else{return nil}
        return NativeStockAssetAccess(assetOrigin:server.url,sessionCookies:HTTPCookieStorage.shared.cookies(for:server.url) ?? [])
    }
    /// An origin change or same-content installation repair starts a new stock
    /// resource lifetime. Keep server object state and separately downloaded DL
    /// artwork, but revoke the old bootstrap, work, render and physical owners.
    private func synchronizeLegacyStockSource() {
        let source=fixedCJSourceIdentity()
        let sectionIdentity=installedSection.map(ObjectIdentifier.init)
        guard legacyStockSource != source || legacyInstalledStockSection != sectionIdentity else{return}
        legacyStockSource=source
        legacyInstalledStockSection=sectionIdentity
        legacyStockMetadataEpoch &+= 1
        for task in legacyStockMetadataTasks.values{task.cancel()}
        legacyStockMetadataTasks.removeAll();legacyStockMetadataPending=0;legacyStockMetadataRetryAfter=0
        legacyStockCatalog=nil;legacyStockCollisionCatalog=nil;legacyStockManifestSHA256=nil
        invalidateStockPedResources()
        _=legacyStockLoader?.reset();legacyStockLoader=nil
        legacyStockLoads.removeAll();legacyStockRetries.removeAll()
        for task in legacyTextureTasks.values{task.cancel()}
        legacyTextureTasks.removeAll();legacyTextureTokens.removeAll();legacyTextureLoads.removeAll();legacyTextureRetries.removeAll()
        let retired=legacyStockModels
        for id in legacyCollisionKinds.keys.filter({retired.contains(legacyCollisionKinds[$0]!)}){removeLegacyObjectCollision(id)}
        for id in retired {
            legacyModels.removeValue(forKey:id);legacyCollisionModels.removeValue(forKey:id)
            legacyModelBytes-=legacyModelCosts.removeValue(forKey:id) ?? 0
            legacyMissingObjects.remove(id)
        }
        legacyStockModels.removeAll();legacyStockUse.removeAll();legacyStockCollisionKinds.removeAll();legacyStockReferences.removeAll()
        retireLegacyStockTextures(retired,includeExternal:true)
    }

    private func stockPedSourceIdentity()->String {
        fixedCJSourceIdentity()+"|stock-peds:"+(legacyStockManifestSHA256 ?? "unavailable")
    }
    private func invalidateStockPedResources() {
        let retired=stockPedRuntime;stockPedRuntime=nil
        stockPedIDs.removeAll();stockPedCatalogueSHA=nil;stockPedErrors.removeAll();stockPedDrawn.removeAll()
        retired?.reset()
    }
    private func stockPedResource(_ name:String)->NativeRenderWarePedModel.Uploaded? {
        guard name != "null",!name.hasPrefix("samp-dl-"),let id=stockPedIDs[name] else{return nil}
        return stockPedRuntime?.ready(id,at:ProcessInfo.processInfo.systemUptime)?.resource
    }
    /// Original resources replace only their exact existing model family. The
    /// converted family still supplies validated hand/parts metadata and a
    /// same-model fallback; neither native nor legacy wire IDs are remapped.
    private func synchronizeStockPedDemand() {
        loadLegacyStockCatalogs()
        guard let catalog=legacyStockCatalog,let digest=legacyStockManifestSHA256,
              let files=legacyStockLoader,let server else{return}
        if stockPedCatalogueSHA != digest {
            stockPedRuntime?.synchronizeSource()
            let models=catalog.modelIDs.compactMap{catalog.model($0)}.filter{$0.kind == .ped && $0.id != 0}
            let groups=Dictionary(grouping:models,by:{$0.model})
            // An ambiguous name is not permission to guess a canonical ID.
            stockPedIDs=groups.compactMapValues{$0.count==1 ? $0[0].id:nil}
            stockPedCatalogueSHA=digest
        }
        if stockPedRuntime==nil {
            do {
                let cpu=try NativeStockPedLoader(fileLoader:files,sourceIdentity:{[weak self]in self?.stockPedSourceIdentity() ?? ""})
                let owner=try NativeStockPedRuntime<NativeRenderWarePedModel.Uploaded>(loader:cpu,
                    sourceIdentity:{[weak self]in self?.stockPedSourceIdentity() ?? ""},estimate:{[weak self] value in
                        guard let self else{throw NativeStockPedAllocation.Failure.budget}
                        return try NativeStockPedAllocation.reservation(value,device:self.device)
                    },upload:{[weak self] value,allowance in
                        guard let self else{throw NativeStockPedAllocation.Failure.budget}
                        if self.legacyPedPipelines==nil {
                            guard let library=self.device.makeDefaultLibrary()else{throw NativeRenderWarePedModel.Failure.gpu("stock character shader library")}
                            self.legacyPedPipelines=try .init(device:self.device,library:library,color:self.view.colorPixelFormat,depth:self.view.depthStencilPixelFormat)
                        }
                        guard let expected=self.skeletalActors[value.model.model]else{throw NativeRenderWarePedModel.Failure.incompatible("stock actor family retired")}
                        return try NativeStockPedAllocation.upload(value,device:self.device,allowance:allowance,validateActor:{actor in
                            guard actor.matchesRig(expected)else{throw NativeRenderWarePedModel.Failure.incompatible("stock rig/skin order differs from its prepared actor family")}
                        })
                    })
                owner.onRetired={[weak self] value in
                    guard let self else{return};let name=value.model.model
                    if self.skeletalActors[name] === value.resource.actor{self.skeletalActors.removeValue(forKey:name)}
                    self.stockPedDrawn.remove(value.model.id)
                    if value.sourceIdentity != self.stockPedSourceIdentity() {
                        self.ownRiderCapture=nil;self.ownRiderPrevious=nil
                        self.remoteRiderCapture.removeAll();self.remoteRiderPrevious.removeAll();self.remoteRiderFootHandoff.reset()
                    }
                }
                owner.onReady={[weak self,weak owner] value in
                    guard let self,let owner,self.stockPedRuntime === owner,
                          value.sourceIdentity==self.stockPedSourceIdentity(),self.stockPedIDs[value.model.model]==value.model.id else{return}
                    self.skeletalActors[value.model.model]=value.resource.actor;self.stockPedErrors.remove(value.model.id)
                    // Rig equivalence was checked before upload. Preserve
                    // ongoing foot/seat phases and unrelated rider captures.
                }
                owner.onUnavailable={[weak self] id,error in
                    if self?.stockPedErrors.insert(id).inserted==true{self?.onStatus?("ORIGINAL PEDESTRIAN RESOURCE UNAVAILABLE (\(id)): \(error)")}
                }
                stockPedRuntime=owner
            }catch{onStatus?("ORIGINAL PEDESTRIAN OWNER UNAVAILABLE: \(error)");return}
        }
        var names=Set<String>()
        if let own=pedModels[String(localSkin)]{names.insert(own)}
        for player in presentedRemotePlayers {
            guard let point = visibleCharacterPosition(player), simd_distance(point,camera)<max(140,remoteDrawDistance+10) else { continue }
            if let name=pedModels[String(player.skin)]{names.insert(name)}
        }
        for actor in presentedAmbientPedestrians {
            if let name=pedModels[String(actor.skin)]{names.insert(name)}
        }
        for seat in trafficOccupantSeats {
            if let name=pedModels[String(seat.skin)]{names.insert(name)}
        }
        for entry in trafficRiderRetention.detached {names.insert(entry.owner.name)}
        for entry in trafficRiderRetention.passengers {names.insert(entry.owner.name)}
        let ids=Set(names.compactMap{stockPedIDs[$0]})
        stockPedRuntime?.setDemand(ids)
        let now=ProcessInfo.processInfo.systemUptime
        for name in names.sorted() {
            guard let id=stockPedIDs[name] else{continue}
            if let ready=stockPedRuntime?.ready(id,at:now){skeletalActors[name]=ready.resource.actor;continue}
            guard actorMeshes[name] != nil,skeletalActors[name] != nil,
                  let resolution=try? catalog.resolve(id:id,assetBaseURL:server.url),resolution.allFilesAvailable else{continue}
            stockPedRuntime?.ensure(resolution,at:now)
        }
    }
    /// A shared base-model texture key can also belong to verified custom
    /// artwork. Retiring stock bytes must reveal that surviving binding rather
    /// than erase it, or retain a conflict caused solely by the retired source.
    private func retireLegacyStockTextures(_ models:Set<Int32>,includeExternal:Bool=false) {
        let keys=Set(legacyExactTextures.keys).union(legacyTextureSources.keys).union(legacyTextureConflicts)
            .union(legacyExternalTextureBytes.keys).filter{models.contains($0.model) || (includeExternal && legacyExternalTextureBytes[$0] != nil)}
        for key in keys {
            legacyExactTextures.removeValue(forKey:key);legacyTextureSources.removeValue(forKey:key);legacyTextureConflicts.remove(key)
            legacyExternalTextureBytes.removeValue(forKey:key);legacyTextureUse.removeValue(forKey:key)
        }
        restoreLegacyArtworkTextures(Set(keys))
        legacyMaterialOwner?.reset()
    }
    private func restoreLegacyArtworkTextures(_ keys:Set<NativeSAMPObjectMaterials.TextureRequest>) {
        for bindings in legacyArtworkTextureBindings.values {for (key,binding) in bindings where keys.contains(key) {
            if let previous=legacyTextureSources[key],previous != binding.crc {
                legacyTextureConflicts.insert(key);legacyExactTextures.removeValue(forKey:key)
            }else if !legacyTextureConflicts.contains(key) {
                legacyTextureSources[key]=binding.crc;legacyExactTextures[key]=binding.texture
            }
        }}
    }
    /// Metadata has no pre-advertised digest. Its dedicated HTTP sink bounds
    /// received bytes before append, rejects redirects, and never uses cookies.
    private func loadLegacyStockCatalogs() {
        synchronizeLegacyStockSource()
        guard let server,legacyStockMetadataTasks.isEmpty,legacyStockMetadataPending==0,
              ProcessInfo.processInfo.systemUptime>=legacyStockMetadataRetryAfter,
              legacyStockCatalog == nil || legacyStockCollisionCatalog == nil else{return}
        legacyStockMetadataEpoch &+= 1;let epoch=legacyStockMetadataEpoch,source=fixedCJSourceIdentity()
        legacyStockMetadataPending=2
        for (path,collision) in [("game/native/stock-models.json",false),("game/native/stock-collision/catalog.json",true)] {
            let id=UUID()
            let request=LegacyStockMetadataTransfer(url:server.path(path),maximumBytes:16*1024*1024,access:legacyStockAccess()) {[weak self] result in
                guard let self,self.legacyStockMetadataEpoch==epoch,self.fixedCJSourceIdentity()==source else{return}
                self.legacyStockMetadataTasks.removeValue(forKey:id)
                self.legacyImportQueue.async {[weak self] in
                    let parsed:Result<LegacyStockMetadata,Error>=Result {
                        let data=try result.get()
                        return collision ? .collision(try NativeSAMPStockCollisionCatalog.decode(data)):
                            .models(try NativeSAMPStockModels.decode(data),SHA256.hash(data:data).map{String(format:"%02x",$0)}.joined())
                    }
                    DispatchQueue.main.async {
                        guard let self,self.legacyStockMetadataEpoch==epoch,self.server==server,self.fixedCJSourceIdentity()==source else{return}
                        self.legacyStockMetadataPending-=1
                        do {
                            switch try parsed.get(){case .models(let value,let digest):self.legacyStockCatalog=value;self.legacyStockManifestSHA256=digest;case .collision(let value):self.legacyStockCollisionCatalog=value}
                            // Pedestrian files need the verified model index;
                            // static object publication still requires its
                            // separate collision index in the object pump.
                            if self.legacyStockLoader==nil,self.legacyStockCatalog != nil {
                                var limits=NativeSAMPStockAssetLoader.Limits();limits.concurrentLoads=2;limits.pendingLoads=8
                                self.legacyStockLoader=try .init(assetBaseURL:server.url,limits:limits,accessProvider:{[weak self]in self?.legacyStockAccess()})
                            }
                            self.refreshLegacyStockReferences()
                        }catch{self.legacyStockMetadataRetryAfter=ProcessInfo.processInfo.systemUptime+30;self.onStatus?("STOCK ASSET CATALOG UNAVAILABLE: \(error)")}
                    }
                }
            }
            legacyStockMetadataTasks[id]=request;request.start()
        }
    }
    private func refreshLegacyStockReferences() {
        synchronizeLegacyStockSource()
        guard let objects=try?legacyObjects.sampledInstances(at:ProcessInfo.processInfo.systemUptime)else{return}
        var references=Set(objects.map(\.model).filter{(1...19999).contains($0)})
        for object in objects {for material in object.materials.values {
            if case .texture(let model,_,_,_)=material,(1...19999).contains(model){references.insert(Int32(model))}
        }}
        legacyStockReferences=references
        if !references.isEmpty{loadLegacyStockCatalogs()}
        for id in legacyStockLoads.keys.filter({!references.contains($0)}) {
            if let request=legacyStockLoads.removeValue(forKey:id)?.request{legacyStockLoader?.cancel(request)}
        }
        let now=ProcessInfo.processInfo.systemUptime
        for id in references where legacyStockModels.contains(id){legacyStockUse[id]=now}
        pumpLegacyStockObjects()
    }
    private func pumpLegacyStockObjects() {
        let source=fixedCJSourceIdentity()
        if let section = installedSection {
            pumpInstalledLegacyStockObjects(section, source: source)
            return
        }
        guard !legacyStockPumping,let catalog=legacyStockCatalog,let collisionCatalog=legacyStockCollisionCatalog,
              let loader=legacyStockLoader,let server,legacyStockSource==source else{return}
        legacyStockPumping=true;defer{legacyStockPumping=false}
        let now=ProcessInfo.processInfo.systemUptime
        for id in legacyStockReferences.sorted() {
            guard legacyStockSource==source,fixedCJSourceIdentity()==source,legacyStockLoader === loader,self.server==server else{break}
            guard legacyStockLoads.count<2 else{break}
            guard !legacyStockModels.contains(id),legacyStockLoads[id]==nil,(legacyStockRetries[id] ?? 0)<=now else{continue}
            let token=UUID(),epoch=legacyAssetEpoch
            legacyStockLoads[id]=(token,nil)
            do {
                let resolution=try catalog.resolve(id:id,assetBaseURL:server.url)
                guard resolution.model.kind == .object || resolution.model.kind == .weapon else {
                    throw NativeRenderWareModel.Failure.unsupported("stock \(resolution.model.kind.rawValue) requires its verified activity/time adapter")
                }
                let request=loader.load(resolution){[weak self] result in
                    guard let self,self.legacyAssetEpoch==epoch,self.legacyStockSource==source,self.fixedCJSourceIdentity()==source,self.legacyStockLoads[id]?.token==token else{return}
                    do {
                        let prepared=try result.get()
                        let collision=try collisionCatalog.resolve(modelID:id,modelName:prepared.model.model,
                            source:prepared.model.source,line:prepared.model.line,stockManifestSHA256:self.legacyStockManifestSHA256,assetBaseURL:server.url)
                        switch collision {
                        case .missing:
                            throw NativeRenderWareModel.Failure.unsupported("authored collision inventory incomplete for \(prepared.model.model)")
                        case .noAuthoredCollision:
                            guard prepared.embeddedCollision.allSatisfy({$0.name == nil || $0.name?.lowercased()==prepared.model.model})else {
                                throw NativeRenderWareModel.Failure.malformed("embedded collision name differs from exact DFF")
                            }
                            self.installLegacyStockObject(prepared,collision:prepared.embeddedCollision,id:id,token:token,epoch:epoch,inventoryAbsent:prepared.embeddedCollision.isEmpty)
                        case .ambiguous:
                            throw NativeRenderWareModel.Failure.unsupported("ambiguous authored collision for \(prepared.model.model)")
                        case .unique(let file):
                            let metadata=file.metadata
                            let asset=NativeSAMPStockModels.Asset(path:metadata.path,bytes:metadata.bytes,crc32:metadata.crc32,sha256:metadata.sha256)
                            let request=loader.loadFile(.init(metadata:asset,url:file.url)){[weak self] result in
                                guard let self,self.legacyAssetEpoch==epoch,self.legacyStockSource==source,self.fixedCJSourceIdentity()==source,self.legacyStockLoads[id]?.token==token else{return}
                                self.legacyImportQueue.async {
                                    let decoded:Result<NativeRenderWareCollision.Model,Error>=Result {try collisionCatalog.prepare(try result.get().data,for:file)}
                                    DispatchQueue.main.async {
                                        guard self.legacyAssetEpoch==epoch,self.legacyStockSource==source,self.fixedCJSourceIdentity()==source,self.legacyStockLoads[id]?.token==token else{return}
                                        do {self.installLegacyStockObject(prepared,collision:[try decoded.get()],id:id,token:token,epoch:epoch)}
                                        catch{self.failLegacyStockObject(id,token:token,error:error)}
                                    }
                                }
                            }
                            self.legacyStockLoads[id]?.request=request
                        }
                    }catch{self.failLegacyStockObject(id,token:token,error:error)}
                }
                legacyStockLoads[id]?.request=request
            }catch{failLegacyStockObject(id,token:token,error:error)}
        }
    }

    private func pumpInstalledLegacyStockObjects(_ section: NativeInstalledWorldSection, source: String) {
        guard legacyStockSource == source else { return }
        let now = ProcessInfo.processInfo.systemUptime
        for id in legacyStockReferences.sorted() {
            guard legacyInstalledStockWork.count < 2 else { break }
            guard !legacyStockModels.contains(id), legacyStockLoads[id] == nil,
                  (legacyStockRetries[id] ?? 0) <= now else { continue }
            let token = UUID(), epoch = legacyAssetEpoch
            legacyStockLoads[id] = (token, nil)
            legacyInstalledStockWork.insert(token)
            legacyImportQueue.async { [weak self, weak section] in
                let result = Result { try section?.prepareLegacyStockObject(Int(id)) }
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    self.legacyInstalledStockWork.remove(token)
                    guard let section, self.installedSection === section, self.legacyAssetEpoch == epoch,
                          self.fixedCJSourceIdentity() == source, self.legacyStockLoads[id]?.token == token,
                          self.legacyStockReferences.contains(id) else { return }
                    do {
                        guard let asset = try result.get() else {
                            throw NativeRenderWareModel.Failure.unsupported("model is absent from the installed disc and SA-MP add-on")
                        }
                        try self.registerLegacyStockObject(asset.plan, collision: asset.collisions, id: id, inventoryAbsent: asset.inventoryAbsent)
                        self.finishLegacyStockObject(id)
                    } catch { self.failLegacyStockObject(id, token: token, error: error) }
                }
            }
        }
    }
    private func failLegacyStockObject(_ id:Int32,token:UUID,error:Error) {
        guard legacyStockSource==fixedCJSourceIdentity(),legacyStockLoads[id]?.token==token else{return}
        legacyStockLoads.removeValue(forKey:id);legacyStockRetries[id]=ProcessInfo.processInfo.systemUptime+30
        if legacyMissingObjects.insert(id).inserted{onStatus?("STOCK OBJECT \(id) UNAVAILABLE: \(error)")}
        pumpLegacyStockObjects()
    }
    private func legacyCollisionResourceBytes(_ models:[NativeRenderWareCollision.Model])throws->Int {
        var total=0
        func add(_ count:Int,_ stride:Int)throws {
            let product=count.multipliedReportingOverflow(by:stride),sum=total.addingReportingOverflow(product.partialValue)
            guard !product.overflow,!sum.overflow,sum.partialValue<=192*1024*1024 else{throw NativeRenderWareModel.Failure.limit("authored collision resources")}
            total=sum.partialValue
        }
        try add(models.count,MemoryLayout<NativeRenderWareCollision.Model>.stride)
        for model in models {
            try add(model.spheres.count,MemoryLayout<NativeRenderWareCollision.Sphere>.stride)
            try add(model.boxes.count,MemoryLayout<NativeRenderWareCollision.Box>.stride)
            try add(model.mesh.vertices.count,MemoryLayout<SIMD3<Float>>.stride)
            try add(model.mesh.faces.count,MemoryLayout<NativeRenderWareCollision.Face>.stride)
            try add(model.faceGroups.count,MemoryLayout<NativeRenderWareCollision.FaceGroup>.stride)
            if let shadow=model.shadowMesh {
                try add(shadow.vertices.count,MemoryLayout<SIMD3<Float>>.stride)
                try add(shadow.faces.count,MemoryLayout<NativeRenderWareCollision.Face>.stride)
            }
        }
        return total
    }
    /// Only unreferenced stock entries may be evicted. Custom DL resources keep
    /// their existing download/registration barrier and share the same total.
    private func reserveLegacyModelBytes(_ bytes:Int,replacing id:Int32)throws {
        let maximum=192*1024*1024,old=legacyModelCosts[id] ?? 0
        guard bytes>=0,bytes<=maximum else{throw NativeRenderWareModel.Failure.limit("192MiB shared model resources")}
        while bytes>maximum-legacyModelBytes+old || ((1...19999).contains(id) && !legacyStockModels.contains(id) &&
              legacyStockModels.count>=128 && !legacyStockModels.isSubset(of:legacyStockReferences)) {
            guard let unused=legacyStockModels.filter({$0 != id && !legacyStockReferences.contains($0)}).min(by:{(legacyStockUse[$0] ?? 0)<(legacyStockUse[$1] ?? 0)})else {
                throw NativeRenderWareModel.Failure.limit("192MiB shared model resources; active references retained")
            }
            legacyModels.removeValue(forKey:unused);legacyStockModels.remove(unused);legacyStockUse.removeValue(forKey:unused)
            legacyStockCollisionKinds.removeValue(forKey:unused)
            legacyModelBytes-=legacyModelCosts.removeValue(forKey:unused) ?? 0;legacyCollisionModels.removeValue(forKey:unused)
            retireLegacyStockTextures([unused])
        }
    }
    private func installLegacyStockObject(_ prepared:NativeSAMPStockAssetLoader.Prepared,collision:[NativeRenderWareCollision.Model],
                                          id:Int32,token:UUID,epoch:UInt64,inventoryAbsent:Bool=false) {
        guard legacyAssetEpoch==epoch,legacyStockSource==fixedCJSourceIdentity(),legacyStockLoads[id]?.token==token else{return}
        do {
            guard legacyStockReferences.contains(id)else{legacyStockLoads.removeValue(forKey:id);pumpLegacyStockObjects();return}
            guard let catalog=legacyStockCatalog,let server,
                  let dictionary=try catalog.dictionary(named:prepared.model.txd,assetBaseURL:server.url).file else {
                throw NativeRenderWareModel.Failure.malformed("stock dictionary provenance unavailable")
            }
            let dictionaryCRC=dictionary.metadata.crc32
            let uploaded = try registerLegacyStockObject(prepared.plan, collision: collision, id: id, inventoryAbsent: inventoryAbsent)
            for (index,texture) in uploaded.plan.textures.enumerated() {
                let key=NativeSAMPObjectMaterials.TextureRequest(model:id,dictionary:prepared.model.txd,texture:texture.lookupName)
                if let previous=legacyTextureSources[key],previous != dictionaryCRC {
                    legacyTextureConflicts.insert(key);legacyExactTextures.removeValue(forKey:key)
                }else if !legacyTextureConflicts.contains(key) {
                    legacyExactTextures[key] = .init(image:uploaded.textures[index],sampler:nil,containsTransparency:texture.containsTransparentPixels)
                    legacyTextureSources[key]=dictionaryCRC
                }
            }
            finishLegacyStockObject(id)
            // Physical publication belongs to the existing fixed-step callback.
            // drawLegacyObjects waits for that callback's actual native handles.
        }catch{failLegacyStockObject(id,token:token,error:error)}
    }
    @discardableResult
    private func registerLegacyStockObject(_ plan: NativeRenderWareModel.Plan, collision: [NativeRenderWareCollision.Model],
                                           id: Int32, inventoryAbsent: Bool = false) throws -> NativeRenderWareModel.Uploaded {
        let bytes = plan.meshByteCount + plan.textureByteCount + (try legacyCollisionResourceBytes(collision))
        try reserveLegacyModelBytes(bytes, replacing: id)
        if legacyModelPipelines == nil {
            guard let library = device.makeDefaultLibrary() else {
                throw NativeRenderWareModel.Failure.gpu("native shader library missing")
            }
            legacyModelPipelines = try .init(device: device, library: library, color: view.colorPixelFormat, depth: view.depthStencilPixelFormat)
        }
        let uploaded = try NativeRenderWareModel.Uploaded(plan: plan, device: device)
        let old = legacyModelCosts[id] ?? 0
        let physical = collision.filter(\.hasCollisionVolumes)
        legacyModels[id] = uploaded
        legacyCollisionModels[id] = physical
        legacyStockCollisionKinds[id] = inventoryAbsent ? .inventoryAbsent : (physical.isEmpty ? .authoredEmpty : .authored)
        legacyStockModels.insert(id)
        legacyStockUse[id] = ProcessInfo.processInfo.systemUptime
        legacyModelCosts[id] = bytes
        legacyModelBytes += bytes - old
        return uploaded
    }

    private func finishLegacyStockObject(_ id: Int32) {
        legacyMaterialOwner?.reset()
        legacyMissingObjects.remove(id)
        legacyStockRetries.removeValue(forKey: id)
        legacyStockLoads.removeValue(forKey: id)
        pumpLegacyStockObjects()
    }
    private func legacyModelApplies(_ id:Int32)->Bool {
        legacyStockModels.contains(id) || legacyModelDefinitions[id]?.applies(to:legacyVirtualWorld)==true
    }
    private func legacyStockObjectReady(_ object:NativeSAMPObjects.Instance)->Bool {
        guard legacyStockModels.contains(object.model),legacyStockCollisionKinds[object.model] != nil,
              let models=legacyCollisionModels[object.model]else{return false}
        if models.isEmpty{return true} // Explicit empty COL or verified complete-inventory absence.
        guard legacyCollisionKinds[object.id]==object.model,let handles=legacyCollisionHandles[object.id],
              handles.count==models.count,let world=legacyCollisionWorld else{return false}
        return handles.allSatisfy{world.colliderIDs(for:$0)?.isEmpty==false}
    }
    func legacyStockCollisionProvenance(for model:Int32)->String?{legacyStockCollisionKinds[model]?.rawValue}
    private func legacyObjectSnapshot(at now:Double)->NativeSAMPObjectScene.Snapshot? {
        guard let values=try?legacyObjects.sampledInstances(at:now)else{return nil}
        return NativeSAMPObjectScene.resolve(values) { [self] parent in
            switch parent {
            case .vehicle(let id):
                if driving,currentVehicleID==String(id),let exact=nativeVehicleTransform{return exact}
                guard let vehicle=remoteVehicles.first(where:{$0.id==String(id)})else{return nil}
                let value=predictedVehicle(vehicle)
                return Self.translation(value.position)*Self.rotationZ(-value.heading)*Self.rotationX(value.pitch)*Self.rotationY(value.roll)*Self.translation(SIMD3(0,0,vehicleModelOrigin(value.code)))
            case .player(let id):
                if id==legacyLocalPlayerID{return Self.translation(camera)*Self.rotationZ(-actorHeading)}
                guard let player=remotePlayers.first(where:{$0.id==String(id)})else{return nil}
                return Self.translation(player.position)*Self.rotationZ(-player.heading)
            case .object:return nil
            }
        }
    }
    private func removeLegacyObjectCollision(_ id:UInt16) {
        for handle in legacyCollisionHandles.removeValue(forKey:id) ?? []{_=legacyCollisionWorld?.remove(handle)}
        legacyCollisionKinds.removeValue(forKey:id)
    }
    private func synchronizeLegacyObjectPhysics(at timestamp:Double) {
        synchronizeLegacyStockSource()
        guard let world=legacyCollisionWorld,let snapshot=legacyObjectSnapshot(at:timestamp)else{return}
        var live=Set<UInt16>()
        for draw in snapshot.draws {
            guard let models=legacyCollisionModels[draw.object.model],!models.isEmpty,
                  legacyModelApplies(draw.object.model) else{continue}
            let id=draw.object.id;live.insert(id)
            let matrix=draw.transform,rotation=simd_float3x3(SIMD3(matrix.columns.0.x,matrix.columns.0.y,matrix.columns.0.z),SIMD3(matrix.columns.1.x,matrix.columns.1.y,matrix.columns.1.z),SIMD3(matrix.columns.2.x,matrix.columns.2.y,matrix.columns.2.z))
            let pose=NativeRenderWareCollisionWorld.Transform(position:SIMD3(matrix.columns.3.x,matrix.columns.3.y,matrix.columns.3.z),rotation:simd_quatf(rotation))
            do {
                if legacyCollisionKinds[id] != draw.object.model{removeLegacyObjectCollision(id)}
                if let handles=legacyCollisionHandles[id]{for handle in handles{try world.move(handle,to:pose);try world.setCameraCollision(handle,enabled:draw.object.cameraCollision)}}
                else {
                    var made:[NativeRenderWareCollisionWorld.Handle]=[]
                    do {for model in models {
                        guard legacyCollisionSerial<UInt64.max else{throw NativeRenderWareCollisionWorld.Failure.limit("entity generation")}
                        let serial=legacyCollisionSerial;legacyCollisionSerial+=1
                        made.append(try world.insert(.init(id:serial,model:model,transform:pose,cameraCollision:draw.object.cameraCollision)))
                    }}catch{for handle in made{_=world.remove(handle)};throw error}
                    legacyCollisionHandles[id]=made;legacyCollisionKinds[id]=draw.object.model
                }
            }catch{removeLegacyObjectCollision(id);if legacyMissingObjects.insert(draw.object.model).inserted{onStatus?("OBJECT COLLISION UNAVAILABLE: \(error)")}}
        }
        for id in legacyCollisionHandles.keys.filter({!live.contains($0)}){removeLegacyObjectCollision(id)}
    }
    func hasImportedLegacyPedestrian(_ skin: Int) -> Bool {
        (20001...30000).contains(skin) && legacyPedModels["samp-dl-\(skin)"] != nil
    }
    func invalidateLegacyImports(){
        legacyAssetEpoch &+= 1
        _=legacyStockLoader?.reset();legacyStockLoads.removeAll();legacyStockRetries.removeAll()
        for task in legacyTextureTasks.values{task.cancel()}
        legacyTextureTasks.removeAll();legacyTextureTokens.removeAll();legacyTextureLoads.removeAll();legacyTextureRetries.removeAll()
    }
    func clearLegacyModels() {
        invalidateLegacyImports();legacyStockUse.removeAll()
        legacyStockReferences.removeAll();legacyStockModels.removeAll()
        legacyStockCollisionKinds.removeAll()
        for name in legacyPedModels.keys{skeletalActors.removeValue(forKey:name)}
        for key in legacyModelDefinitions.keys where (20001...30000).contains(key){pedModels.removeValue(forKey:String(key))}
        let refreshSkin: Int? = {
            guard let current=localLegacySkin,(20001...30000).contains(current),
                  let selection=actorSelection.state,selection.phase == .applied,
                  selection.request.domain == .legacy,selection.request.skin == current else{return nil}
            return current
        }()
        legacyModels.removeAll();legacyPedModels.removeAll();legacyPedStyles.removeAll();legacyModelDefinitions.removeAll();legacyModelCosts.removeAll()
        legacyArtworkTextureBindings.removeAll()
        legacyMaterialOwner?.reset();legacyExactTextures.removeAll();legacyTextureSources.removeAll();legacyTextureConflicts.removeAll();legacyTextureLoads.removeAll();legacyTextureRetries.removeAll();legacyMaterialErrors.removeAll();legacyExternalTextureBytes.removeAll();legacyTextureUse.removeAll()
        legacyModelBytes=0;legacyMissingObjects.removeAll()
        legacyCollisionWorld?.removeAll();legacyCollisionHandles.removeAll();legacyCollisionKinds.removeAll();legacyCollisionModels.removeAll()
        if let refreshSkin{_=setLegacySkin(refreshSkin)}
    }
    func clearLegacyWorld() {
        legacyNetworkCamera = nil
        legacyObjectCreatedAt.removeAll()
        clearLegacyModels();legacyObjects.reset();legacyVirtualWorld=0;legacyLocalPlayerID=nil
    }
    /// Called only with protocol-verified cache receipts. Parsing remains off
    /// the input/render thread; a stale reconnect cannot publish an old model.
    func importLegacyModel(_ model:NativeSAMPArtwork.Model,dff:URL,txd:URL,dictionary:String?=nil,completion:@escaping(Result<Void,Error>)->Void) {
        let epoch=legacyAssetEpoch
        legacyImportQueue.async { [weak self] in
            let result:Result<LegacyPreparedImport,Error>=Result {
                let data=try Data(contentsOf:dff,options:.mappedIfSafe)
                let geometry=try NativeRenderWareDFF.decode(data)
                let textures=try NativeRenderWareTXD.decode(Data(contentsOf:txd,options:.mappedIfSafe))
                let plan:LegacyImportPlan=model.type==1 ? .pedestrian(try NativeRenderWarePedModel.prepare(dff:geometry,txd:textures)):.object(try NativeRenderWareModel.prepare(dff:geometry,txd:textures))
                for diagnostic in plan.resources.diagnostics {
                    switch diagnostic {
                    case .omittedMipTail:break // Preserve the actual available levels.
                    default:throw NativeRenderWareModel.Failure.unsupported("incomplete model resources: \(diagnostic)")
                    }
                }
                let collision=model.type==1 ? []:try NativeRenderWareCollision.embedded(inDFF:data).flatMap(\.models).filter(\.hasCollisionVolumes)
                return LegacyPreparedImport(drawing:plan,collision:collision)
            }
            DispatchQueue.main.async {
                guard let self,self.legacyAssetEpoch==epoch else{completion(.failure(NativeSAMPArtwork.Failure.cancelled));return}
                do {
                    let prepared=try result.get(),plan=prepared.drawing,bytes=plan.resources.meshByteCount+plan.resources.textureByteCount+(try self.legacyCollisionResourceBytes(prepared.collision))
                    let old=self.legacyModelCosts[model.customID] ?? 0
                    try self.reserveLegacyModelBytes(bytes,replacing:model.customID)
                    if self.legacyModelPipelines==nil {
                        guard let library=self.device.makeDefaultLibrary()else{throw NativeRenderWareModel.Failure.gpu("native shader library missing")}
                        self.legacyModelPipelines=try .init(device:self.device,library:library,color:self.view.colorPixelFormat,depth:self.view.depthStencilPixelFormat)
                    }
                    let resources:NativeRenderWareModel.Uploaded
                    switch plan {
                    case .object(let plan):
                        let uploaded=try NativeRenderWareModel.Uploaded(plan:plan,device:self.device)
                        self.legacyModels[model.customID]=uploaded;resources=uploaded
                    case .pedestrian(let plan):
                        if self.legacyPedPipelines==nil {
                            guard let library=self.device.makeDefaultLibrary()else{throw NativeRenderWareModel.Failure.gpu("native shader library missing")}
                            self.legacyPedPipelines=try .init(device:self.device,library:library,color:self.view.colorPixelFormat,depth:self.view.depthStencilPixelFormat)
                        }
                        let uploaded=try NativeRenderWarePedModel.Uploaded(plan:plan,device:self.device),name="samp-dl-\(model.customID)"
                        resources=uploaded.resources
                        self.legacyPedModels[name]=uploaded;self.pedModels[String(model.customID)]=name;self.skeletalActors[name]=uploaded.actor
                        if let style=self.sampSkinCatalog?.model(forLegacy:Int(model.baseID)){self.legacyPedStyles[name]=style}
                        self.ownRiderCapture=nil;self.ownRiderPrevious=nil;self.remoteRiderCapture.removeAll();self.remoteRiderPrevious.removeAll();self.remoteRiderFootHandoff.reset()
                        if self.pendingLegacySkin==Int(model.customID){self.resumeActorSelection()}
                    }
                    self.legacyModelDefinitions[model.customID]=model;self.legacyModelCosts[model.customID]=bytes
                    self.legacyCollisionModels[model.customID]=prepared.collision
                    for id in self.legacyCollisionKinds.keys.filter({self.legacyCollisionKinds[$0]==model.customID}){self.removeLegacyObjectCollision(id)}
                    self.legacyArtworkTextureBindings.removeValue(forKey:model.customID)
                    if let dictionary,!dictionary.isEmpty {
                        self.legacyArtworkTextureBindings[model.customID]=[:]
                        for (index,texture) in resources.plan.textures.enumerated() {
                            for id in Set([model.customID,model.baseID]) {
                                let key=NativeSAMPObjectMaterials.TextureRequest(model:id,dictionary:dictionary.lowercased(),texture:texture.name.lowercased())
                                let binding=NativeSAMPObjectMaterials.Texture(image:resources.textures[index],sampler:nil,containsTransparency:texture.containsTransparentPixels)
                                self.legacyArtworkTextureBindings[model.customID]?[key]=(model.txd.checksum,binding)
                                if let previous=self.legacyTextureSources[key],previous != model.txd.checksum {
                                    self.legacyTextureConflicts.insert(key);self.legacyExactTextures.removeValue(forKey:key)
                                }else if !self.legacyTextureConflicts.contains(key) {
                                    self.legacyTextureSources[key]=model.txd.checksum
                                    self.legacyExactTextures[key] = .init(image:resources.textures[index],sampler:nil,containsTransparency:texture.containsTransparentPixels)
                                }
                            }
                        }
                        self.legacyMaterialOwner?.reset()
                    }
                    self.legacyModelBytes=self.legacyModelBytes-old+bytes
                    completion(.success(()))
                }catch{completion(.failure(error))}
            }
        }
    }
    private func resolvedLegacyMaterial(_ material:NativeSAMPObjects.Material)throws->NativeSAMPObjectMaterials.Resolved {
        if legacyMaterialOwner==nil {
            var limits=NativeSAMPObjectMaterials.Limits();limits.cacheBytes=32*1024*1024
            legacyMaterialOwner=try .init(device:device,limits:limits,textureResolver:{[weak self] request in
                guard let self else{return nil}
                let key=NativeSAMPObjectMaterials.TextureRequest(model:request.model,dictionary:request.dictionary.lowercased(),texture:request.texture.lowercased())
                if self.legacyTextureConflicts.contains(key){throw NativeSAMPObjectMaterials.Failure.unresolvedTexture(request.dictionary,request.texture)}
                if let texture=self.legacyExactTextures[key]{self.legacyTextureUse[key]=ProcessInfo.processInfo.systemUptime;return texture}
                self.loadLegacyDictionary(key);return nil
            })
        }
        return try legacyMaterialOwner!.resolve(material)
    }
    private func loadLegacyDictionary(_ request:NativeSAMPObjectMaterials.TextureRequest) {
        synchronizeLegacyStockSource()
        let now=ProcessInfo.processInfo.systemUptime
        guard legacyTextureLoads.count<2,!legacyTextureLoads.contains(request),(legacyTextureRetries[request] ?? 0)<=now,
              request.dictionary.utf8.count<=128,!request.dictionary.isEmpty,
              request.dictionary.utf8.allSatisfy({(48...57).contains($0)||(65...90).contains($0)||(97...122).contains($0)||$0==45||$0==95}),
              let server else{return}
        legacyTextureLoads.insert(request);let epoch=legacyAssetEpoch,source=fixedCJSourceIdentity(),token=UUID()
        legacyTextureTokens[request]=token
        // Only the owner's exact raw dictionary path is considered. Server
        // strings cannot supply paths, hosts or a similarly named dictionary.
        let task=NativeResourceTransport.boundedDataTask(with:server.path("game/\(request.dictionary).txd"),maximumBytes:64*1024*1024){[weak self]data,response,_ in
            let result:Result<NativeRenderWareTXD.Texture,Error>=Result {
                guard (response as?HTTPURLResponse)?.statusCode==200,let data,data.count<=64*1024*1024 else{throw NativeSAMPObjectMaterials.Failure.unresolvedTexture(request.dictionary,request.texture)}
                let dictionary=try NativeRenderWareTXD.decode(data)
                guard let texture=dictionary.textures.first(where:{$0.lookupName==request.texture.lowercased()})else{throw NativeSAMPObjectMaterials.Failure.unresolvedTexture(request.dictionary,request.texture)}
                return texture
            }
            DispatchQueue.main.async {
                guard let self,self.legacyAssetEpoch==epoch,self.fixedCJSourceIdentity()==source,
                      self.legacyTextureTokens[request]==token else{return}
                self.legacyTextureLoads.remove(request)
                self.legacyTextureTasks.removeValue(forKey:request);self.legacyTextureTokens.removeValue(forKey:request)
                do {
                    let source=try result.get()
                    let bytes=source.mipLevels.compactMap(\.rgba8).reduce(0){$0+$1.count}
                    guard bytes<=32*1024*1024 else{throw NativeSAMPObjectMaterials.Failure.limit}
                    while self.legacyExternalTextureBytes.count>=128 || self.legacyExternalTextureBytes.values.reduce(0,+)+bytes>32*1024*1024 {
                        guard let oldest=self.legacyExternalTextureBytes.keys.min(by:{(self.legacyTextureUse[$0] ?? 0)<(self.legacyTextureUse[$1] ?? 0)})else{throw NativeSAMPObjectMaterials.Failure.limit}
                        self.legacyExternalTextureBytes.removeValue(forKey:oldest);self.legacyExactTextures.removeValue(forKey:oldest);self.legacyTextureUse.removeValue(forKey:oldest)
                    }
                    let plan=NativeRenderWareModel.Plan(geometries:[],textures:[source],instances:[],draws:[],diagnostics:[],meshByteCount:0,textureByteCount:bytes)
                    let resource=try NativeRenderWareModel.Uploaded(plan:plan,device:self.device)
                    self.legacyExactTextures[request] = .init(image:resource.textures[0],sampler:nil,containsTransparency:source.containsTransparentPixels)
                    self.legacyExternalTextureBytes[request]=bytes;self.legacyTextureUse[request]=now
                    self.legacyMaterialOwner?.reset()
                }catch{self.legacyTextureRetries[request]=now+30}
            }
        }
        legacyTextureTasks[request]=task;task.resume()
    }
    func clearHostedScenery() {
        hostedScenery.removeAll()
        submittedHostedScenery.removeAll()
    }
    func installHostedScenery(_ prepared: NativeServerScenery.Prepared) throws {
        if legacyModelPipelines == nil {
            guard let library = device.makeDefaultLibrary() else { throw NativeServerScenery.Failure.unavailable }
            legacyModelPipelines = try .init(device: device, library: library, color: view.colorPixelFormat, depth: view.depthStencilPixelFormat)
        }
        let models = try prepared.models.mapValues { try NativeRenderWareModel.Uploaded(plan: $0, device: device) }
        hostedScenery = try prepared.placements.map {
            guard let model = models[$0.model] else { throw NativeServerScenery.Failure.catalogue }
            return HostedSceneryDraw(name: $0.model, point: $0.coordinates,
                matrix: NativeSAMPObjectScene.transform(position: $0.coordinates, degrees: SIMD3(0, 0, $0.heading)), model: model)
        }
    }
    private func drawHostedScenery(encoder: MTLRenderCommandEncoder, matrix: simd_float4x4, eye: SIMD3<Float>) {
        submittedHostedScenery.removeAll(keepingCapacity: true)
        guard !hostedScenery.isEmpty, !isInterior, let pipelines = legacyModelPipelines else { return }
        for item in hostedScenery where simd_distance(eye, item.point) <= 300 {
            do {
                for index in item.model.plan.draws.indices {
                    try item.model.encode(drawIndex: index, encoder: encoder, pipelines: pipelines,
                                          viewProjection: matrix, modelTransform: item.matrix)
                }
                if recordIsolatedDrawing { submittedHostedScenery.insert(item.name) }
            } catch {
                onStatus?("SERVER SCENERY COULD NOT BE DRAWN")
                clearHostedScenery()
                break
            }
        }
        encoder.setRenderPipelineState(pipeline)
        encoder.setDepthStencilState(depth)
    }
    private func drawLegacyObjects(encoder:MTLRenderCommandEncoder,matrix:simd_float4x4,eye:SIMD3<Float>) {
        legacyCustomObjectsEncoded.removeAll(keepingCapacity: true)
        legacyStockObjectsEncoded.removeAll(keepingCapacity: true)
        refreshLegacyStockReferences()
        guard let snapshot=legacyObjectSnapshot(at:ProcessInfo.processInfo.systemUptime)else{return}
        for draw in snapshot.draws {
            guard let model=legacyModels[draw.object.model],legacyModelApplies(draw.object.model) else {
                if (1...19999).contains(draw.object.model){continue}
                if legacyMissingObjects.insert(draw.object.model).inserted{onStatus?("OBJECT MODEL \(draw.object.model) NEEDS ITS ORIGINAL RENDERWARE ASSETS")};continue
            }
            if (1...19999).contains(draw.object.model),!legacyStockObjectReady(draw.object){continue}
            guard let pipelines=legacyModelPipelines else{continue}
            if let definition=legacyModelDefinitions[draw.object.model] {
                let hour=Int(gameHour)%24,on=Int(definition.timeOn),off=Int(definition.timeOff)
                if on != off && !(on<off ? hour>=on && hour<off:hour>=on || hour<off){continue}
            }
            let position=SIMD3(draw.transform.columns.3.x,draw.transform.columns.3.y,draw.transform.columns.3.z)
            if draw.object.drawDistance>0,simd_distance(eye,position)>draw.object.drawDistance{continue}
            do {
                for index in model.plan.draws.indices {
                    let packet=model.plan.draws[index],instance=model.plan.instances[packet.instance]
                    let geometry=model.plan.geometries[instance.geometry],slot=geometry.parts[packet.part].material
                    var overrides=NativeRenderWareModel.DrawOverrides()
                    if let slot=UInt8(exactly:slot),let material=draw.object.materials[slot] {
                        do{try resolvedLegacyMaterial(material).apply(to:&overrides)}catch{
                            let key="\(draw.object.id):\(slot):\(material.hashValue)"
                            if legacyMaterialErrors.insert(key).inserted{onStatus?("SERVER OBJECT MATERIAL UNAVAILABLE: \(error)")}
                        }
                    }
                    try model.encode(drawIndex:index,encoder:encoder,pipelines:pipelines,viewProjection:matrix,modelTransform:draw.transform,overrides:overrides)
                }
                if recordIsolatedDrawing, !model.plan.draws.isEmpty {
                    if draw.object.model < 0 { legacyCustomObjectsEncoded.insert(draw.object.model) }
                    if legacyStockModels.contains(draw.object.model) { legacyStockObjectsEncoded.insert(draw.object.model) }
                }
            }catch{if legacyMissingObjects.insert(draw.object.model).inserted{onStatus?("OBJECT RENDER FAILED: \(error)")}}
        }
        encoder.setRenderPipelineState(pipeline);encoder.setDepthStencilState(depth)
    }
    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        if installedSection != nil { view.setNeedsDisplay() }
    }

    func draw(in view: MTKView) {
        let now = ProcessInfo.processInfo.systemUptime
        streamInstalledVehicles(near: driving ? vehicleWirePosition : position, time: now)
        streamInstalledPedestrians(time: now)
        let timing=renderClock.advance(timestamp:now,active:!installedOffline || offlinePresentationActive)
        let delta=Float(timing.delta)
        if !usesInstalledGameplay, installedWalkSafeFeet != nil { onInstalledWalkTick?(delta) }
        if timing.discontinuity {
            cancelCameraInput()
            if vehicleFollowCameraActive {gameCamera.beginVehicle()}
            else if driving {gameCamera.resetFoot(heading:gameCamera.heading,pitch:gameCamera.pitch)}
            else {gameCamera.resetFoot(heading:heading,pitch:cameraPitch)}
        }
        atmosphereMilliseconds += Double(delta)*1000
        let hour = gameHour
        let manualBlend = Float(min(1,max(0,(now-weatherChanged)/4)))
        if returningToRegionalWeather && manualBlend >= 1 { returningToRegionalWeather = false }
        let aspect = max(0.1,Float(view.drawableSize.width/max(1,view.drawableSize.height)))
        gameCamera.viewportAspect=aspect
        if cameraWasDriving != vehicleFollowCameraActive {
            cameraWasDriving = vehicleFollowCameraActive
            if vehicleFollowCameraActive {gameCamera.beginVehicle(from:seatPlacedByServer || controllingRCVehicle ? nil:gameCameraFrame)}
            else if !driving {
                let resumed=gameCamera.resumeFoot(from:gameCameraFrame,fallbackHeading:heading,fallbackPitch:cameraPitch)
                heading=resumed.x;cameraPitch=resumed.y
            }
        }
        // Advance camera lag in bounded slices, consuming queued analog look
        // only once. Render positions are current poses, not retroactive input.
        for step in timing.steps.isEmpty ? [0]:timing.steps {
            if driving,!vehicleFollowCameraActive {
                if recordIsolatedDrawing {passiveCameraRay=nil}
                gameCameraFrame=gameCamera.followFoot(.init(position:boardingCameraFeet,
                    actorHeading:entryFacing,planarSpeed:0),delta:Float(step),look:cameraLookDirection)
            } else if driving,let input = nativeCameraVehicle() {
                if passiveCameraTrace != nil || (recordIsolatedDrawing && boardingInProgress){passiveCameraRay=nil}
                gameCameraFrame = gameCamera.followVehicle(input,delta:Float(step),look:cameraLookDirection,nowMilliseconds:now*1000)
            } else if !driving {
                gameCamera.setDirection(heading:heading,pitch:cameraPitch)
                let cameraAiming=aiming && canMaintainFootAim
                gameCameraFrame=gameCamera.followFoot(.init(position:footPresentationPosition,actorHeading:actorHeading,weapon:equippedWeapon,
                    aiming:cameraAiming,crouching:crouching,holdingLedge:climb != nil || swimController.hauled != nil,parachuting:personalFlight.chuting,
                    deployedCanopy:(5...9).contains(personalFlight.state),
                    sight:cameraAiming ? gameCamera.sightForWeapon(equippedWeapon):nil,
                    planarSpeed:Float(hypot(currentFootVelocity.x,currentFootVelocity.z))),delta:Float(step),look:cameraLookDirection)
            } else {gameCameraFrame=nil}
        }
        let defaultDistance: Float = driving ? 11 : 4.5
        let fallbackEye = camera+SIMD3<Float>(-sin(heading)*defaultDistance,-cos(heading)*defaultDistance,driving ? 4.5 : 2.4)
        let normal=NativeSAMPGameCamera.Pose(eye:gameCameraFrame?.source ?? fallbackEye,
            target:gameCameraFrame?.target ?? (camera+SIMD3(sin(heading)*2,cos(heading)*2,1.2)),
            up:gameCameraFrame?.up ?? SIMD3(0,0,1))
        var owner=legacyGameCamera
        do {
            let sampled=try owner.sample(at:now,normal:normal,subjectProvider:{[weak self] subject,mode in
                self?.legacySubjectFrame(subject,mode:mode,delta:delta,now:now)
            })
            legacyGameCamera=owner;legacyCameraSample=sampled
            if sampled.diagnostics != legacyCameraDiagnostics {
                legacyCameraDiagnostics=sampled.diagnostics
                if !sampled.diagnostics.isEmpty{onStatus?("SERVER CAMERA: \(sampled.diagnostics)")}
            }
        }catch{legacyCameraSample=nil;onStatus?("SERVER CAMERA UNAVAILABLE: \(error)")}
        prefetchScopedShotCoverage()
        let cameraFov = gameCameraFrame?.verticalFov ?? 55.41293
        var pose=legacyCameraSample?.pose ?? normal
        if let installedSection {
            if !usesInstalledGameplay && installedWalkSafeFeet == nil {
                pose=installedSection.camera(aspect:aspect,verticalFov:cameraFov)
            } else if gameCameraFrame == nil && !driving && !legacySpectating && legacyCameraSample?.active != true {
                let pivot = footPresentationPosition + SIMD3(0,0,1.3)
                let forward = SIMD3(sin(heading)*cos(cameraPitch),cos(heading)*cos(cameraPitch),sin(cameraPitch))
                let excluded = character.map { Set([$0.queries.walker,$0.queries.probe]) } ?? []
                let hit = groundVehicle?.world.raycast(origin:SwiftRapierWorld.gtaToRapier(pivot),
                    direction:SwiftRapierWorld.gtaToRapier(-forward),distance:defaultDistance,excludingColliders:excluded)
                let distance = hit.map { max(0.15,$0.distance-0.15) } ?? defaultDistance
                pose = .init(eye:pivot-forward*distance,target:pivot)
            }
        }
        let eye=pose.eye,target=pose.target
        // Keep the projection and camera mode from the same rendered frame.
        // Input or a drawable resize can arrive before the network tick.
        if legacyLocalPlayerID != nil, !legacySpectating, view.drawableSize.height > 0, view.drawableSize.width > 0,
           installedSection == nil || usesInstalledGameplay || installedWalkSafeFeet != nil {
            legacyNetworkCamera = (legacyNetworkCameraMode(), pose, Float(footWireAim ?? 0), cameraFov, Double(aspect))
        } else {
            legacyNetworkCamera = nil
        }
        if legacyCameraSample?.active == true{loadNearby()}
        let viewMatrix = Self.lookAt(eye:eye,target:target,up:pose.up)
        let forward = -SIMD3(viewMatrix.columns.0.z,viewMatrix.columns.1.z,viewMatrix.columns.2.z)
        let right = SIMD3(viewMatrix.columns.0.x,viewMatrix.columns.1.x,viewMatrix.columns.2.x)
        let up = SIMD3(viewMatrix.columns.0.y,viewMatrix.columns.1.y,viewMatrix.columns.2.y)
        bulletPass.update(delta:Double(delta),camera:.init(eye:SIMD3<Double>(eye),right:SIMD3<Double>(right),up:SIMD3<Double>(up),forward:SIMD3<Double>(forward)))
        let weather: NativeRegionalWeather.State
        if let legacyWeatherOverride {
            weather = .init(from: legacyWeatherOverride, to: legacyWeatherOverride, blend: 0)
        } else if installedOffline && (!automaticWeather || !regionalWeather.isLoaded) {
            weather = originalWeatherClock?.sample(hour: hour, camera: eye) ?? .init(from: 0, to: 0, blend: 0)
        } else {
            weather = regionalWeather.pick(automatic: automaticWeather && !returningToRegionalWeather,
                epochMilliseconds: Date().timeIntervalSince1970*1000+weatherClockShiftMilliseconds,position: SIMD2(eye.x,eye.y),
                manualFrom: weatherFrom,manualTo: weatherTo,manualBlend: manualBlend,delta: delta)
        }
        let sampledWeatherFrom = weather.from,sampledWeatherTo = weather.to,blend = weather.blend
        roadWetness = ([8,16].contains(sampledWeatherFrom) ? 1-blend : 0)+([8,16].contains(sampledWeatherTo) ? blend : 0)
        let indoors = isInterior
        // FindPlayerCoors uses the model origin of the occupied vehicle, or
        // the pedestrian root (one metre above the native motor's feet).
        let weatherPlayerRoot: SIMD3<Float>
        if (driving || isPassenger), let vehicle = nativeVehicleTransform {
            weatherPlayerRoot = SIMD3(vehicle.columns.3.x, vehicle.columns.3.y, vehicle.columns.3.z)
        } else { weatherPlayerRoot = camera + SIMD3(0, 0, 1) }
        let noRain: Bool
        if let zones = installedSection?.cullZones {
            noRain = NativeWorldPlacement.CullZone.suppressesRain(zones, camera: eye, player: weatherPlayerRoot)
        } else { noRain = false }
        atmosphereAir = indoors ? 0 : eye.z < 900 ? min(1,atmosphereAir+delta) : max(0,atmosphereAir-delta)
        waterWaves.set(timeMilliseconds: atmosphereMilliseconds,roughness: waterWaves.weatherRoughness(from: sampledWeatherFrom,to: sampledWeatherTo,blend: blend))
        waterWaves.look(x: eye.x,y: eye.y)
        let cameraWaterShare: Float = usesClassicPlayerMovement ? NativeWorldEnvironment.originalUnderwaterShare(
            camera:eye,forward:forward,water:{ self.waterSurface(at:$0)?.height }) : 0
        conditions = environment?.sample(weatherFrom: sampledWeatherFrom, to: sampledWeatherTo, blend: blend,
                                         hour: hour, altitude: eye.z, interiorSky: installedSection?.interiorSky,
                                         underwater: cameraWaterShare)
        if recordIsolatedDrawing, installedSection?.originalWeather != nil {
            installedWaterWeather = "\(sampledWeatherFrom),\(sampledWeatherTo)"
        }
        let planes = gameCamera.projection(air: atmosphereAir,farClip: conditions?.farClip ?? 25000)
        if let recorder=passiveCameraTrace {
            func array(_ v:SIMD3<Float>)->[Float]{[v.x,v.y,v.z]}
            let subject=nativeVehicleTransform.map{matrix in (0..<4).flatMap{column in (0..<4).map{matrix[column][$0]}}}
            recorder.submit(.init(camera:nil,ray:nil,draw:.init(monotonicMilliseconds:now*1000,eye:array(eye),target:array(target),
                nearPlane:planes.near,farPlane:planes.far,verticalFov:gameCameraFrame?.verticalFov ?? 55.41293,aspect:aspect,
                legacyCameraOverride:legacyCameraSample?.active == true,subjectTransform:subject)))
        }
        ownCameraVisibility.update(eye:eye,feet:camera,nearPlane:planes.near,
            attachmentRadius:personalFlight.worn ? 0.2:0,presentationClearance:1)
        let projection=Self.perspective(aspect:aspect,verticalFov:cameraFov,near:planes.near,far:planes.far)
        let matrix=projection*viewMatrix
        night = NativeWorldEnvironment.nightShare(hour: hour)
        if let conditions {
            atmosphereSnapshot = atmosphere.update(delta: delta,hour: hour,weatherFrom: sampledWeatherFrom,weatherTo: sampledWeatherTo,blend: blend,
                camera: eye,cameraFar: planes.far,cameraRight: right,cameraUp: up,conditions: conditions,air: atmosphereAir,interiorColor: indoors ? 0 : nil)
            let weatherFrame = weatherParticles.update(delta: delta,camera: eye,forward: forward,cameraRight: right,cameraUp: up,
                weatherFrom: sampledWeatherFrom,weatherTo: sampledWeatherTo,blend: blend,skyTop: SIMD3(conditions.skyTop.x,conditions.skyTop.y,conditions.skyTop.z),
                outdoors: !indoors,rainSheltered: noRain,textured: effectAtlas != nil,ground: { [weak self] x,y,z,drop in
                    guard let self else { return nil }
                    return self.collisionFor(SIMD3(x,y,self.camera.z))?.height(x: x,y: y,near: z,maxDrop: drop)
                })
            weatherSnapshot = indoors || noRain ? nil : weatherFrame
            view.clearColor = MTLClearColor(red: Double(conditions.skyBottom.x),green: Double(conditions.skyBottom.y),blue: Double(conditions.skyBottom.z),alpha: 1)
        }
        guard let drawable = view.currentDrawable,let pass = view.currentRenderPassDescriptor,
              let command = queue.makeCommandBuffer() else { return }
        pointLightFrame = nil
        if usesClassicPlayerMovement, usesInstalledGameplay, let section=installedSection,
           let spriteBrightness=conditions?.spriteBrightness {
            pointLightFrameCounter &+= 1
            pointLightRandomState = pointLightRandomState &* 214013 &+ 2531011
            pointLightFrame=section.pointLights(context:.init(
                milliseconds:UInt32(atmosphereMilliseconds.truncatingRemainder(dividingBy:4294967296)),
                night:night,rain:roadWetness,wetRoads:roadWetness,camera:eye,
                spriteBrightness:spriteBrightness,frameCounter:pointLightFrameCounter,
                randomNumber:(pointLightRandomState>>16)&0x7fff),hour:hour)
        }
        let sceneColours=usesClassicPlayerMovement && usesInstalledGameplay ? conditions?.sceneColours:nil
        let sceneTarget=sceneColours == nil ? nil:sceneColourRenderer?.target(for:drawable.texture)
        if let sceneTarget {
            pass.colorAttachments[0].texture=sceneTarget
            pass.colorAttachments[0].storeAction = .store
        } else {sceneColourState.reset()}
        guard let encoder = command.makeRenderCommandEncoder(descriptor:pass) else{return}
        encoder.setCullMode(.none)
        if let skyPipeline,let conditions {
            let below = atmosphereSnapshot?.belowColor ?? SIMD3(conditions.skyBottom.x,conditions.skyBottom.y,conditions.skyBottom.z)
            var uniforms = DomeUniforms(inverseMatrix: matrix.inverse,eye: SIMD4(eye,1),forward: SIMD4(forward,0),
                high: conditions.skyTop,low: weatherSnapshot?.flash == true ? SIMD4(1,1,1,1) : conditions.skyBottom,
                below: SIMD4(below,1),settings: SIMD4(atmosphereAir,indoors ? 1 : 0,0,0))
            encoder.setRenderPipelineState(skyPipeline); encoder.setDepthStencilState(skyDepth)
            encoder.setFragmentBytes(&uniforms,length: MemoryLayout<DomeUniforms>.stride,index: 1)
            encoder.drawPrimitives(type: .triangle,vertexStart: 0,vertexCount: 3)
        }
        if let atmosphereSnapshot {
            drawAtmosphereQuads(atmosphereSnapshot.quads.filter(\.paintedOnSky),matrix: matrix,encoder: encoder)
            drawSkyDetails(atmosphereSnapshot,eye: eye,matrix: matrix,encoder: encoder)
        }
        encoder.setDepthStencilState(depth)
        drawWorldMeshes(matrix: matrix,encoder: encoder)
        var environment = Uniforms(viewProjection: matrix, settings: .zero)
        configureEnvironment(&environment)
        let headlights = installedHeadlights(eye: eye, hour: hour)
        var installedEnvironment = NativeRenderWareModel.Environment(fogColor: environment.fogColor,
            fogSettings: environment.fogSettings)
        installedEnvironment.setHeadlights(headlights.map(\.light))
        var installedSceneEncoded = false
        if let installedSection {
            do {
                try installedSection.encode(encoder: encoder, matrix: matrix, eye: eye, hour: hour,
                    textureAnimationSeconds: Float(atmosphereMilliseconds / 1000),
                    environment: installedEnvironment)
                installedSceneEncoded = true
            } catch {
                let completion = installedSectionCompletion
                installedSectionCompletion = nil
                completion?(.failure(error))
            }
            encoder.setRenderPipelineState(pipeline)
            encoder.setDepthStencilState(depth)
        }
        particleDrawDelta=Double(delta)
        // Gameplay runs after this draw. Only this frame's submitted vehicle
        // occurrences may contribute heat, including when none remain.
        vehicleThermalHot.removeAll(keepingCapacity:true)
        deferredVehicleSurfaces=[]
        drawActors(encoder: encoder, matrix: matrix, environment: installedEnvironment, headlights: headlights, eye: eye)
        drawInstalledWeaponPickups(eye: eye, matrix: matrix, encoder: encoder)
        let transparentVehicles=deferredVehicleSurfaces ?? [];deferredVehicleSurfaces=nil
        drawLegacyObjects(encoder:encoder,matrix:matrix,eye:eye)
        drawHostedScenery(encoder:encoder,matrix:matrix,eye:eye)
        drawGroundShadows(eye: eye, matrix: matrix, encoder: encoder)
        encodeWorldAndVehicleSurfaces(vehicles:transparentVehicles,encoder:encoder)
        deferredWorldSurfaces.removeAll(keepingCapacity:true)
        installedWaterEncoded = false
        if !indoors { drawWater(eye: eye,matrix: matrix,encoder: encoder) }
        if installedSceneEncoded, let section = installedSection, let completion = installedSectionCompletion,
           let focus = installedSceneryFocus {
            let waterDrawnAtFocus = installedWaterEncoded && section.residentPlacementCount == 0 &&
                waterSurface(at: focus) != nil
            if !usesInstalledGameplay || section.hasScene(near: focus, waterDrawnAtFocus: waterDrawnAtFocus) {
                installedSectionCompletion = nil
                command.addCompletedHandler { buffer in
                    let result: Result<Void, Error> = buffer.error.map { .failure($0) } ?? .success(())
                    DispatchQueue.main.async { completion(result) }
                }
            } else { section.stream(near: focus) }
        }
        if let installedSection {
            let lamps = installedSection.trafficSignalLamps(eye: eye, forward: forward, matrix: matrix, hour: hour,
                                                           time: installedOffline ? installedPopulationSeconds : now)
            drawTrafficSignalLamps(lamps, eye: eye, matrix: matrix, encoder: encoder)
        }
        if let atmosphereSnapshot { drawAtmosphereQuads(atmosphereSnapshot.quads.filter { !$0.paintedOnSky },matrix: matrix,encoder: encoder) }
        drawEffects(encoder:encoder,matrix:matrix,eye:eye,viewMatrix:viewMatrix,projection:projection,delta:Double(delta))
        if let weatherSnapshot {
            drawAtmosphereQuads(weatherSnapshot.quads,matrix: matrix,encoder: encoder)
            drawRainLines(weatherSnapshot.lines,matrix: matrix,encoder: encoder)
        }
        drawObjective(encoder: encoder,matrix: matrix)
        drawInstalledDoorMarker(eye: eye, right: right, hour: hour, matrix: matrix, encoder: encoder)
        encoder.endEncoding()
        if let sceneTarget,let sceneColours {
            let colours=sceneColourState.prepare(sceneColours,lighting:conditions?.entityLighting,
                contactBrightness:pedestrianLightingContacts.retainedBrightness(identity:"own"),delta:delta)
            guard sceneColourRenderer?.encode(command:command,source:sceneTarget,output:drawable.texture,
                first:colours.first,second:colours.second)==true else{return}
        }
        command.present(drawable); command.commit(); onFrame?()
    }

    private func drawWorldMeshes(matrix: simd_float4x4, encoder: MTLRenderCommandEncoder) {
        deferredWorldSurfaces.removeAll(keepingCapacity:true)
        encoder.setRenderPipelineState(worldPipeline)
        defer {
            encoder.setDepthBias(0,slopeScale: 0,clamp: 0)
            encoder.setRenderPipelineState(pipeline)
        }
        let loadedDetails=Set(activeDetails.compactMap { name -> Int? in
            guard name.hasPrefix("c"),meshes[name] != nil else{return nil}
            return Int(name.dropFirst())
        })
        for (name,mesh) in meshes where name.hasPrefix("t") {
            encoder.setDepthBias(0.0005,slopeScale: 0,clamp: 0)
            draw(mesh:mesh,cellSize:64,matrix:matrix,encoder:encoder,
                 ranges:worldLOD?.ranges(tile:name,indexCount:mesh.indexCount,loadedDetails:loadedDetails))
        }
        encoder.setDepthBias(0,slopeScale: 0,clamp: 0)
        for name in activeDetails {if let mesh=meshes[name] {
            if stageWorldSurface(name:name,mesh:mesh,matrix:matrix,encoder:encoder){continue}
            if name==worldSharpName,worldSharpSource==fixedCJSourceIdentity(),let images=worldSharpGPU,
               let worldSharpPipeline,(try? images.bind(encoder:encoder,queue:queue)) != nil {
                encoder.setRenderPipelineState(worldSharpPipeline)
            }else{encoder.setRenderPipelineState(worldPipeline)}
            draw(mesh:mesh,cellSize:128,matrix:matrix,encoder:encoder)
        }}
    }

    /// Admit the split only against the exact current source and geometry.
    private func stageWorldSurface(name:String,mesh:Mesh,matrix:simd_float4x4,encoder:MTLRenderCommandEncoder)->Bool {
        let source=fixedCJSourceIdentity()
        guard worldSharpSource==source,let base=worldSharpBase[name],base.source==source,
              let entry=worldSharpManifest?.entries[name],entry.layers==base.layers,
              let plan=NativeWorldDrawPlan(indexCount:mesh.indexCount,triangles:entry.triangles,blend:entry.blend),
              base.indices==mesh.indexCount,worldSurfacePipelines["base.solid"] != nil,
              worldSurfacePipelines["base.clear"] != nil else{return false}
        var native:NativeWorldSharpTextures?
        if name==worldSharpName,let images=worldSharpGPU,
           worldSurfacePipelines["sharp.solid"] != nil,worldSurfacePipelines["sharp.clear"] != nil {native=images}
        var uniforms=Uniforms(viewProjection:matrix,settings:SIMD4(Float(mesh.atlas.width),Float(mesh.atlas.height),night,128))
        configureEnvironment(&uniforms)
        if plan.solid.count>0 {
            guard encodeWorldSurface(mesh:mesh,range:plan.solid,uniforms:uniforms,native:native,clear:false,encoder:encoder)else{return false}
        }
        if plan.clear.count>0 {
            deferredWorldSurfaces.append(.init(mesh:mesh,range:plan.clear,uniforms:uniforms,native:native,
                depth:NativeVehicleRig.projectedDepth(base.center,matrix:matrix)))
        }
        return true
    }
    @discardableResult private func encodeWorldSurface(mesh:Mesh,range:NativeWorldDrawPlan.Range,uniforms:Uniforms,
        native:NativeWorldSharpTextures?,clear:Bool,encoder:MTLRenderCommandEncoder)->Bool {
        guard range.start>=0,range.count>0,range.count<=mesh.indexCount,range.start<=mesh.indexCount-range.count,
              range.start%3==0,range.count%3==0 else{return false}
        var images=native
        if let candidate=images,(try? candidate.bind(encoder:encoder,queue:queue))==nil{images=nil}
        let key=(images==nil ? "base.":"sharp.")+(clear ? "clear":"solid")
        guard let state=worldSurfacePipelines[key]else{return false}
        var current=uniforms,phase:UInt32=clear ? 1:0
        encoder.setRenderPipelineState(state);encoder.setDepthStencilState(clear ? markerDepth:depth)
        encoder.setDepthBias(0,slopeScale:0,clamp:0)
        encoder.setVertexBuffer(mesh.vertices,offset:0,index:0)
        encoder.setVertexBytes(&current,length:MemoryLayout<Uniforms>.stride,index:1)
        encoder.setFragmentBytes(&current,length:MemoryLayout<Uniforms>.stride,index:1)
        encoder.setFragmentBytes(&phase,length:MemoryLayout<UInt32>.stride,index:3)
        encoder.setFragmentTexture(mesh.atlas,index:0)
        encoder.drawIndexedPrimitives(type:.triangle,indexCount:range.count,indexType:.uint32,indexBuffer:mesh.indices,indexBufferOffset:range.start*4)
        return true
    }
    private func encodeWorldAndVehicleSurfaces(vehicles:[TransparentVehicleDraw],encoder:MTLRenderCommandEncoder) {
        let world=deferredWorldSurfaces
        // Stable ties retain creation order: world cells precede actor parts.
        let depths=world.map(\.depth)+vehicles.map(\.depth)
        for index in NativeVehicleRig.farToNear(depths) {
            if index<world.count {
                let packet=world[index]
                encodeWorldSurface(mesh:packet.mesh,range:packet.range,uniforms:packet.uniforms,native:packet.native,clear:true,encoder:encoder)
            }else{encodeTransparentVehicles([vehicles[index-world.count]],encoder:encoder)}
        }
        encoder.setDepthBias(0,slopeScale:0,clamp:0)
        encoder.setRenderPipelineState(pipeline);encoder.setDepthStencilState(depth)
    }

    private func makeObjectiveMarker() -> Mesh? {
        let textureDescriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm, width: 1, height: 1, mipmapped: false)
        guard let atlas = device.makeTexture(descriptor: textureDescriptor) else { return nil }
        let white: [UInt8] = [255, 255, 255, 255]
        white.withUnsafeBytes { bytes in
            atlas.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0,
                          withBytes: bytes.baseAddress!, bytesPerRow: 4)
        }
        var vertices: [NativeVertex] = []
        var indices: [UInt32] = []
        func vertex(_ x: Float, _ y: Float, _ z: Float, alpha: Float) {
            let tint = SIMD4<Float>(1, 0.64, 0.06, alpha)
            vertices.append(NativeVertex(position: SIMD4(x, y, z, 1),
                                         uvLayer: SIMD4(0.5, 0.5, 0, 0),
                                         tint: tint, dusk: tint))
        }
        let sections = 40
        for n in 0..<sections {
            let a = Float(n) * 2 * .pi / Float(sections)
            let b = Float(n + 1) * 2 * .pi / Float(sections)
            let base = UInt32(vertices.count)
            vertex(cos(a) * 1.0, sin(a) * 1.0, 0.12, alpha: 0.62)
            vertex(cos(a) * 1.18, sin(a) * 1.18, 0.12, alpha: 0.62)
            vertex(cos(b) * 1.0, sin(b) * 1.0, 0.12, alpha: 0.62)
            vertex(cos(b) * 1.18, sin(b) * 1.18, 0.12, alpha: 0.62)
            indices += [base, base + 1, base + 2, base + 1, base + 3, base + 2]
            let wall = UInt32(vertices.count)
            vertex(cos(a) * 1.0, sin(a) * 1.0, 0.15, alpha: 0.06)
            vertex(cos(b) * 1.0, sin(b) * 1.0, 0.15, alpha: 0.06)
            vertex(cos(a) * 1.0, sin(a) * 1.0, 2.2, alpha: 0.14)
            vertex(cos(b) * 1.0, sin(b) * 1.0, 2.2, alpha: 0.14)
            indices += [wall, wall + 1, wall + 2, wall + 1, wall + 3, wall + 2]
        }
        guard let vertexBuffer = device.makeBuffer(bytes: vertices,
                                                   length: vertices.count * MemoryLayout<NativeVertex>.stride),
              let indexBuffer = device.makeBuffer(bytes: indices,
                                                  length: indices.count * MemoryLayout<UInt32>.stride)
        else { return nil }
        return Mesh(vertices: vertexBuffer, indices: indexBuffer,
                    indexCount: indices.count, atlas: atlas)
    }

    private func makeWater(_ water: NativeWorldWater) -> Mesh? {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: 1, height: 1, mipmapped: false)
        guard let atlas = device.makeTexture(descriptor: descriptor) else { return nil }
        let pixel: [UInt8] = [255,255,255,255]
        pixel.withUnsafeBytes { atlas.replace(region: MTLRegionMake2D(0,0,1,1), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: 4) }
        var vertices: [NativeVertex] = []; var indices: [UInt32] = []
        let coast = NativeWorldWater.coastBoundary, ocean = NativeWorldWater.oceanBoundary
        let outside: [[SIMD3<Float>]] = [(-ocean,-ocean,ocean,-coast),(-ocean,coast,ocean,ocean),
                                        (-ocean,-coast,-coast,coast),(coast,-coast,ocean,coast)].map { x0,y0,x1,y1 in
            [SIMD3(x0,y0,0),SIMD3(x1,y0,0),SIMD3(x0,y1,0),SIMD3(x1,y1,0)]
        }
        for (index,p) in (water.polygons+outside).enumerated() {
            if index < water.polygons.count && !water.isVisibleOutside(index) { continue }
            let wavy: Bool
            if waterWaves.usesOriginalSurface {
                wavy = index < water.polygons.count && water.hasSourceWaves(index)
            } else {
                wavy = index >= water.polygons.count || waterWaves.isWavy(
                    min: SIMD2(p.map(\.x).min()!,p.map(\.y).min()!), max: SIMD2(p.map(\.x).max()!,p.map(\.y).max()!))
            }
            let base = UInt32(vertices.count)
            for point in p {
                let tint = SIMD4<Float>(1,1,1,1)
                vertices.append(NativeVertex(position: SIMD4(point.x,point.y,point.z,1), uvLayer: SIMD4(0,0,wavy ? 1 : 0,0), tint: tint, dusk: tint))
            }
            indices += [base,base+1,base+2]
            if p.count == 4 { indices += [base+1,base+3,base+2] }
        }
        guard !vertices.isEmpty, let v = device.makeBuffer(bytes: vertices, length: vertices.count * MemoryLayout<NativeVertex>.stride),
              let i = device.makeBuffer(bytes: indices, length: indices.count * 4) else { return nil }
        return Mesh(vertices: v, indices: i, indexCount: indices.count, atlas: atlas)
    }

    private func drawAtmosphereGeometry(vertices: [NativeVertex],indices: [UInt32] = [],key: String,
                                        matrix: simd_float4x4,depthTest: Bool,primitive: MTLPrimitiveType = .triangle,
                                        encoder: MTLRenderCommandEncoder) {
        guard !vertices.isEmpty,let pipeline = atmospherePipelines[key],
              let buffer = device.makeBuffer(bytes: vertices,length: vertices.count*MemoryLayout<NativeVertex>.stride) else { return }
        var uniforms = AtmosphereUniforms(matrix: matrix,atlas: SIMD4(Float(effectAtlas?.width ?? 2048),Float(effectAtlas?.height ?? 128),128,0))
        encoder.setRenderPipelineState(pipeline); encoder.setDepthStencilState(depthTest ? markerDepth : skyDepth)
        encoder.setVertexBuffer(buffer,offset: 0,index: 0)
        encoder.setVertexBytes(&uniforms,length: MemoryLayout<AtmosphereUniforms>.stride,index: 1)
        encoder.setFragmentBytes(&uniforms,length: MemoryLayout<AtmosphereUniforms>.stride,index: 1)
        if let effectAtlas { encoder.setFragmentTexture(effectAtlas,index: 0) }
        if indices.isEmpty { encoder.drawPrimitives(type: primitive,vertexStart: 0,vertexCount: vertices.count) }
        else if let index = device.makeBuffer(bytes: indices,length: indices.count*4) {
            encoder.drawIndexedPrimitives(type: primitive,indexCount: indices.count,indexType: .uint32,indexBuffer: index,indexBufferOffset: 0)
        }
    }
    private func drawAtmosphereQuads(_ quads: [NativeAtmosphere.Quad],matrix: simd_float4x4,encoder: MTLRenderCommandEncoder) {
        guard effectAtlas != nil else { return }
        var vertices: [NativeVertex] = [],indices: [UInt32] = [],key = "",testDepth = true
        func flush() {
            drawAtmosphereGeometry(vertices: vertices,indices: indices,key: key,matrix: matrix,depthTest: testDepth,encoder: encoder)
            vertices.removeAll(keepingCapacity: true); indices.removeAll(keepingCapacity: true)
        }
        for quad in quads {
            guard let slot = effectSprites[quad.texture] else { continue }
            let nextKey = quad.shading == .sky ? "sky" : quad.shading == .cloud ? "cloud" : quad.blend == .additive ? "splash" : "particle"
            if nextKey != key || quad.depthTest != testDepth { flush(); key = nextKey; testDepth = quad.depthTest }
            let base = UInt32(vertices.count)
            for (x,y) in [(Float(-1),Float(-1)),(1,-1),(-1,1),(1,1)] {
                let point = quad.center+quad.right*x+quad.up*y
                let tint = x < 0 && y > 0 ? quad.topLeftTint ?? quad.tint : quad.tint
                let u = x*0.5+0.5,v = quad.flipV ? 0.5-y*0.5 : y*0.5+0.5
                vertices.append(NativeVertex(position: SIMD4(point,1),uvLayer: SIMD4(u,v,Float(slot),quad.paintedOnSky ? 1 : 0),tint: tint,dusk: tint))
            }
            indices += [base,base+1,base+2,base+1,base+3,base+2]
        }
        flush()
    }
    private func drawTrafficSignalLamps(_ lamps: [NativeInstalledWorldGeometry.SignalLamp], eye: SIMD3<Float>,
                                        matrix: simd_float4x4, encoder: MTLRenderCommandEncoder) {
        guard !lamps.isEmpty else { return }
        var vertices: [NativeVertex] = [], indices: [UInt32] = []
        for lamp in lamps {
            let alpha = min(1, max(0, (50 - simd_distance(eye, lamp.center)) / 10))
            let tint = SIMD4(lamp.color, alpha)
            let base = UInt32(vertices.count)
            for (x, y) in [(Float(-1), Float(-1)), (1,-1), (-1,1), (1,1)] {
                let point = lamp.center + lamp.right * x + lamp.up * y
                vertices.append(.init(position: SIMD4(point, 1), uvLayer: SIMD4(x, y, 0, 0), tint: tint, dusk: tint))
            }
            indices += [base, base+1, base+2, base+1, base+3, base+2]
        }
        drawAtmosphereGeometry(vertices: vertices, indices: indices, key: "signal", matrix: matrix, depthTest: true, encoder: encoder)
    }
    private func drawSkyDetails(_ sky: NativeAtmosphere.Snapshot,eye: SIMD3<Float>,matrix: simd_float4x4,encoder: MTLRenderCommandEncoder) {
        if let bow = sky.rainbow {
            var vertices: [NativeVertex] = [],indices: [UInt32] = []
            for turn in 0...96 {
                let angle = Float(turn)/96*6.28319
                for band in [Float(0),1] {
                    let wide = (bow.angle+(band-0.5)*bow.width)*Float.pi/180
                    let way = bow.middle*cos(wide)+(bow.across*cos(angle)+bow.over*sin(angle))*sin(wide)
                    let tint = SIMD4<Float>(bow.strength,1,1,1)
                    vertices.append(NativeVertex(position: SIMD4(eye+way*bow.distance,1),uvLayer: SIMD4(Float(turn)/96,band,way.z,1),tint: tint,dusk: tint))
                }
                if turn < 96 { let n = UInt32(turn*2); indices += [n,n+2,n+1,n+2,n+3,n+1] }
            }
            drawAtmosphereGeometry(vertices: vertices,indices: indices,key: "rainbow",matrix: matrix,depthTest: false,encoder: encoder)
        }
        if let meteor = sky.meteor {
            let vertices = [(meteor.head,meteor.headAlpha),(meteor.tail,Float(0))].map { point,alpha in
                NativeVertex(position: SIMD4(point,1),uvLayer: SIMD4(0,0,0,1),tint: SIMD4(1,1,1,alpha),dusk: .zero)
            }
            drawAtmosphereGeometry(vertices: vertices,key: "color",matrix: matrix,depthTest: false,primitive: .line,encoder: encoder)
        }
    }
    private func drawRainLines(_ lines: [NativeWeatherParticles.Line],matrix: simd_float4x4,encoder: MTLRenderCommandEncoder) {
        var vertices: [NativeVertex] = []
        for line in lines {
            for (point,alpha) in [(line.from,line.fromAlpha),(line.to,line.toAlpha)] {
                vertices.append(NativeVertex(position: SIMD4(point,1),uvLayer: .zero,tint: SIMD4(line.color,alpha),dusk: .zero))
            }
        }
        drawAtmosphereGeometry(vertices: vertices,key: "color",matrix: matrix,depthTest: true,primitive: .line,encoder: encoder)
    }
    private func drawInstalledWeaponPickups(eye: SIMD3<Float>, matrix: simd_float4x4, encoder: MTLRenderCommandEncoder) {
        installedPickupModel = nil
        let showWorldPickups = !installedOffline || installedGameplayArea == 0
        guard let section = installedSection, let collision = installedSectionCollision,
              (showWorldPickups && (!installedWeaponPickups.isEmpty || !installedGoodiePickups.isEmpty)) || !droppedJetpacks.isEmpty else { return }
        let seconds = installedWeaponPickupTime
        let milliseconds = (seconds * 1000).rounded(.down)
        let angle = Float(milliseconds.truncatingRemainder(dividingBy: 2048)) * 0.0030566407
        let c = cos(angle), s = sin(angle)
        for pickup in installedWeaponPickups where showWorldPickups && collectedWeaponPickups[pickup.source.id] == nil {
            let point = pickup.source.position
            guard section.pickupVisible(pickup.weapon, at: point, eye: eye), collision.containsMappedPosition(point) else { continue }
            let transform = simd_float4x4(columns: (SIMD4(c, s, 0, 0), SIMD4(-s, c, 0, 0),
                                                   SIMD4(0, 0, 1, 0), SIMD4(point.x, point.y, point.z, 1)))
            do {
                if try section.encodeHeldWeapon(pickup.weapon, encoder: encoder, matrix: matrix, transform: transform, opacity: 1),
                   recordIsolatedDrawing { installedPickupModel = pickup.weapon }
            } catch { onStatus?("Original pickup draw failed. " + error.localizedDescription) }
        }
        for pickup in installedGoodiePickups where installedGameplayArea == 0 && collectedWeaponPickups[pickup.id] == nil {
            let point = pickup.position
            guard section.pickupVisible(pickup.kind.model, at: point, eye: eye), collision.containsMappedPosition(point) else { continue }
            let transform = simd_float4x4(columns: (SIMD4(c, s, 0, 0), SIMD4(-s, c, 0, 0),
                                                   SIMD4(0, 0, 1, 0), SIMD4(point.x, point.y, point.z, 1)))
            do {
                if try section.encodeGoodie(pickup.kind, encoder: encoder, matrix: matrix, transform: transform),
                   recordIsolatedDrawing { installedPickupModel = pickup.kind.model }
            } catch { onStatus?("Original pickup draw failed. " + error.localizedDescription) }
        }
        for pack in droppedJetpacks where pack.area == installedGameplayArea && pack.room == section.activeRoom && seconds <= pack.expires {
            let point = pack.point
            guard section.pickupVisible(370, at: point, eye: eye), collision.containsMappedPosition(point) else { continue }
            let transform = simd_float4x4(columns: (SIMD4(c, s, 0, 0), SIMD4(-s, c, 0, 0),
                                                   SIMD4(0, 0, 1, 0), SIMD4(point.x, point.y, point.z, 1)))
            do {
                if try section.encodeDroppedJetpack(encoder: encoder, matrix: matrix, transform: transform), recordIsolatedDrawing {
                    installedPickupModel = 370
                }
            } catch { onStatus?("Original jetpack pickup draw failed. " + error.localizedDescription) }
        }
        encoder.setRenderPipelineState(pipeline)
        encoder.setDepthStencilState(depth)
    }

    private func drawWater(eye: SIMD3<Float>,matrix: simd_float4x4,encoder: MTLRenderCommandEncoder) {
        guard let waterPipeline, let waterTexture, let waterMesh, let worldWater, let conditions,
              waterWaves.isLoaded || installedSection != nil else { return }
        if waterWaves.isLoaded,
           nearWaterOrigin == nil || abs(eye.x-nearWaterOrigin!.x) > 16 || abs(eye.y-nearWaterOrigin!.y) > 16 {
            let origin = SIMD2<Float>(2*floor(eye.x/2+0.5),2*floor(eye.y/2+0.5))
            nearWaterOrigin = origin; nearWaterMesh = nil
            let original: ((Float, Float) -> (height: Float, waves: SIMD2<Float>?)?)?
            if waterWaves.usesOriginalSurface, let collision = installedSectionCollision {
                let fullWorld = installedSection?.hasCompleteExteriorWater == true
                original = { x, y in
                    worldWater.exteriorSurface(at: SIMD3(x, y, 0), fullWorld: fullWorld, within: collision.containsMappedPosition)
                        .map { ($0.height, $0.waves) }
                }
            } else { original = nil }
            if (!waterWaves.usesOriginalSurface || (original != nil && worldWater.hasSourceWaves(near: origin, radius: 66))),
               let sea = waterWaves.nearGrid(origin: origin, ground: { x,y in worldWater.height(x: x,y: y,z: 0) }, original: original) {
                var vertices: [NativeVertex] = []; vertices.reserveCapacity(265*265)
                for row in 0..<265 { for col in 0..<265 {
                    let value = sea[row*265+col],point = SIMD3(origin.x+Float(col)*0.5-66,origin.y+Float(row)*0.5-66,value.x)
                    vertices.append(NativeVertex(position: SIMD4(point,1),uvLayer: SIMD4(value.y,value.z,value.w,1),tint: .zero,dusk: .zero))
                } }
                if nearWaterIndices == nil {
                    // Recentring the water grid changes its vertices, but every
                    // grid on this device uses the same triangle indices.
                    var indices: [UInt32] = []
                    indices.reserveCapacity(264 * 264 * 6)
                    for row in 0..<264 {
                        for col in 0..<264 {
                            let n = UInt32(row * 265 + col)
                            indices.append(contentsOf: [n, n+1, n+265, n+1, n+266, n+265])
                        }
                    }
                    nearWaterIndices = device.makeBuffer(bytes: indices, length: indices.count * MemoryLayout<UInt32>.stride)
                }
                if let v = device.makeBuffer(bytes: vertices,length: vertices.count*MemoryLayout<NativeVertex>.stride),
                   let indices = nearWaterIndices {
                    nearWaterMesh = Mesh(vertices: v, indices: indices, indexCount: indices.length / MemoryLayout<UInt32>.stride, atlas: waterTexture)
                }
            }
        }
        let render = waterWaves.renderUniforms(timeMilliseconds: atmosphereMilliseconds,color: conditions.waterColor)
        // The streamed profile supplies regional modifiers when available.
        let x = waterWaves.isLoaded ? waterWaves.xFactors : [Float](repeating: 0, count: 8)
        let y = waterWaves.isLoaded ? waterWaves.yFactors : [Float](repeating: 0, count: 8)
        guard x.count == 8,y.count == 8 else { return }
        let origin = nearWaterOrigin ?? .zero
        let visible = nearWaterMesh != nil && waterWaves.rough > 0
        var uniforms = WaterUniforms(matrix: matrix,eye: SIMD4(eye,1),tint: render.tint,alphas: SIMD4(render.alphas.x,render.alphas.y,0,0),shifts: render.shifts,
            waves: SIMD4(render.waves.x,render.waves.y,render.waves.z,waterWaves.rough),
            fogColor: weatherSnapshot?.flash == true ? SIMD4(1,1,1,1) : conditions.skyBottom,
            fog: SIMD4(conditions.fogStart,conditions.farClip,atmosphereAir,0),net: SIMD4(origin.x,origin.y,visible ? 65 : 0,0),
            alongX0: SIMD4(x[0],x[1],x[2],x[3]),alongX1: SIMD4(x[4],x[5],x[6],x[7]),
            alongY0: SIMD4(y[0],y[1],y[2],y[3]),alongY1: SIMD4(y[4],y[5],y[6],y[7]))
        encoder.setRenderPipelineState(waterPipeline); encoder.setDepthStencilState(depth)
        encoder.setVertexBytes(&uniforms,length: MemoryLayout<WaterUniforms>.stride,index: 1)
        encoder.setFragmentBytes(&uniforms,length: MemoryLayout<WaterUniforms>.stride,index: 1)
        encoder.setFragmentTexture(waterTexture,index: 0)
        for mesh in [waterMesh]+(visible ? [nearWaterMesh!] : []) {
            encoder.setVertexBuffer(mesh.vertices,offset: 0,index: 0)
            encoder.setDepthBias(mesh.vertices === nearWaterMesh?.vertices ? 0.0005 : 0,slopeScale: 0,clamp: 0)
            encoder.drawIndexedPrimitives(type: .triangle,indexCount: mesh.indexCount,indexType: .uint32,indexBuffer: mesh.indices,indexBufferOffset: 0)
        }
        installedWaterEncoded = installedSection != nil
        encoder.setDepthBias(0,slopeScale: 0,clamp: 0)
    }

    private func drawObjective(encoder: MTLRenderCommandEncoder, matrix: simd_float4x4) {
        guard let objective, let objectiveMarker,
              simd_distance(objective, SIMD2(camera.x, camera.y)) <= 180 else { return }
        let floor = collision?.height(x: objective.x, y: objective.y,
                                      near: camera.z, maxDrop: 25) ?? camera.z
        let pulse = 1 + 0.08 * sin(Float(ProcessInfo.processInfo.systemUptime) * 3)
        let transform = simd_float4x4(columns: (
            SIMD4(pulse, 0, 0, 0), SIMD4(0, pulse, 0, 0),
            SIMD4(0, 0, 1, 0), SIMD4(objective.x, objective.y, floor, 1)))
        encoder.setRenderPipelineState(pipeline)
        encoder.setDepthStencilState(markerDepth)
        draw(mesh: objectiveMarker, cellSize: 1, matrix: matrix * transform, encoder: encoder)
        encoder.setDepthStencilState(depth)
    }

    private func drawInstalledDoorMarker(eye: SIMD3<Float>, right: SIMD3<Float>, hour: Float,
                                         matrix: simd_float4x4, encoder: MTLRenderCommandEncoder) {
        guard installedOffline, let section = installedSection, let door = section.interiorDoorway(near: eye)?.door,
              NativeISORegionInstallation.Hours(on: Int(door.opensAt), off: Int(door.closesAt)).contains(hour),
              simd_distance_squared(door.entrance, eye) <= 1_600 else { return }
        if let marker = section.doorMarker {
            let offset = door.entrance - position
            let distance = simd_length(SIMD2(offset.x, offset.y))
            let size = 2 * (0.7 + 0.015 * (min(25, max(5, distance)) - 5))
            let alpha = 0.65 + 0.35 * min(1, max(0, (distance - 3) / 11))
            let phase = Float(atmosphereMilliseconds / 1000) * (250 * .pi / 180)
            let center = door.entrance + SIMD3(0, 0, 2 + sin(phase) * 0.3)
            guard simd_distance_squared(center, eye) >= 1.6 * 1.6 else { return }
            let transform = simd_float4x4(columns: (SIMD4(size, 0, 0, 0), SIMD4(0, size, 0, 0),
                SIMD4(0, 0, size, 0), SIMD4(center, 1)))
            let color = NativeRenderWareModel.DrawOverrides(materialColorOverride: SIMD4(1, 1, 0, alpha),
                                                             blendOverride: true, ignoreVertexColor: true)
            for index in marker.plan.draws.indices {
                try? marker.encode(drawIndex: index, encoder: encoder, pipelines: section.pipelines,
                    viewProjection: matrix, modelTransform: transform, overrides: color)
            }
            return
        }
        let tip = door.entrance + SIMD3(0, 0, 1.25)
        let center = tip + SIMD3(0, 0, 0.7)
        let tint = SIMD4<Float>(1, 0.86, 0.12, 0.9)
        let points = [tip, center - right * 0.34, center + right * 0.34]
        let vertices = points.map { NativeVertex(position: SIMD4($0, 1), uvLayer: .zero, tint: tint, dusk: tint) }
        drawAtmosphereGeometry(vertices: vertices, key: "color", matrix: matrix, depthTest: true, encoder: encoder)
    }

    private func draw(mesh: Mesh, cellSize: Float, matrix: simd_float4x4,
                      encoder: MTLRenderCommandEncoder, tint: SIMD4<Float> = SIMD4(1,1,1,1),
                      ranges: [NativeWorldLOD.Range]? = nil) {
        var uniforms = Uniforms(viewProjection: matrix,
                                settings: SIMD4(Float(mesh.atlas.width), Float(mesh.atlas.height),
                                                night, cellSize))
        configureEnvironment(&uniforms)
        uniforms.tintColor = tint
        encoder.setVertexBuffer(mesh.vertices, offset: 0, index: 0)
        encoder.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
        encoder.setFragmentTexture(mesh.atlas, index: 0)
        for range in ranges ?? [.init(start:0,count:mesh.indexCount)] {
            encoder.drawIndexedPrimitives(type:.triangle,indexCount:range.count,indexType:.uint32,
                                          indexBuffer:mesh.indices,indexBufferOffset:range.start*4)
        }
    }

    /// Driver look keys come from in-car sync, not passenger Aim/BulletSync.
    /// This owner supplies presentation only; hit replay remains separate.
    private func remoteDriverCombatFrame(_ player:RemotePlayer,definition:NativeRiderDefinitions.Definition,
                                         model:String,identity:String,inside:Bool,at time:Double)->NativeDriveByAnimation.Frame {
        guard let library=skeletalLibrary,player.ridingVehicleID==nil,player.vehicleID != nil,
              !player.code.hasPrefix("s"),!definition.astride,
              installedSection?.roadCars[model]?.physics?.configuration.kind=="car" else {
            remoteDriverDriveByAnimations[player.id]=nil;return .init()
        }
        let owner:NativeDriverDriveByAnimation
        if let cached=remoteDriverDriveByAnimations[player.id],cached.0==ObjectIdentifier(library){owner=cached.1}
        else{
            owner=NativeDriverDriveByAnimation(duration:library.duration(of:))
            remoteDriverDriveByAnimations[player.id]=(ObjectIdentifier(library),owner)
        }
        let side=NativeDriveByResources.driverSide(keys:player.legacyVehicleKeys)
        let clip=side.flatMap{definition.clips[$0 == .left ? "driverDriveByLeft":"driverDriveByRight"]}
        let allowed=inside && player.life>0 && !player.paused &&
            NativeDriveByResources.permitsDriverWeapon(player.weapon) &&
            NativeDriveByResources.permitsLeanOut(kind:"car",animationGroup:definition.originalVehicleAnimationGroup,seat:0)
        return owner.update(at:time,presentationActive:UIApplication.shared.applicationState == .active && view.window != nil,
            identity:identity+":\(player.legacyDriverEpoch):\(player.weapon)",clip:clip,allowed:allowed,
            aiming:clip != nil,firing:false,ready:false,emitShot:{_,_ in false})
    }

    /// Wire appearance determines rendering role. Optional registry IDs remain
    /// optional: local/free-play driver rows have a vehicle code without one.
    private func remotePassengerCombatFrame(_ player:RemotePlayer,definition:NativeRiderDefinitions.Definition,
                                           model:String,heading:Float,identity:String,inside:Bool,at time:Double)->NativeDriveByAnimation.Frame {
        guard let library=skeletalLibrary,player.ridingSeat>0,definition.seats.indices.contains(player.ridingSeat) else{
            remoteDriveByAnimations[player.id]=nil;return .init()
        }
        let owner:NativeDriveByAnimation
        if let cached=remoteDriveByAnimations[player.id],cached.0==ObjectIdentifier(library){owner=cached.1}
        else{
            owner=NativeDriveByAnimation(duration:library.duration(of:))
            remoteDriveByAnimations[player.id]=(ObjectIdentifier(library),owner)
        }
        let kind=installedSection?.roadCars[model]?.physics?.configuration.kind
        let family:NativeDriveByResources.Family?
        if definition.astrideKind=="quad" {family = .quad}
        else if definition.astride,kind=="bike" || kind=="bicycle" {family = .bike}
        else if !definition.astride,kind=="car" {family = .car}
        else {family=nil}
        let seat=definition.seats[player.ridingSeat]
        let clip=family.flatMap { family in player.legacyCameraFront.flatMap { front in
            NativeDriveByResources.clip(family:family,seatSide:seat.side,vehicleHeading:Double(heading),cameraFront:SIMD3<Double>(front))
        } }
        let canLeanOut=NativeDriveByResources.permitsLeanOut(kind:kind ?? "",animationGroup:definition.originalVehicleAnimationGroup,seat:player.ridingSeat)
        let allowed=inside && player.life>0 && !player.legacyCuffed && family != nil && canLeanOut && footWeaponDefinitions[player.weapon]?.use=="gun"
        var frame=owner.update(at:time,presentationActive:UIApplication.shared.applicationState == .active && view.window != nil,
            identity:identity+":\(player.legacyPassengerEpoch):\(player.weapon)",clip:clip,allowed:allowed,
            aiming:player.legacyDriveBy && player.legacyCameraMode==55 && clip != nil,
            firing:player.legacyVehicleKeys&4 != 0,ready:player.legacyVehicleWeaponReady,emitShot:{true})
        // Server bullet observations already own remote effects. Pose cadence
        // cannot manufacture a shot, inventory change or damage report.
        frame.shots=0
        return frame
    }
    private static func remoteAppearanceIsDriver(code:String,ridingVehicleID:String?)->Bool {
        ridingVehicleID==nil && !code.hasPrefix("s")
    }
    private static func remoteAppearanceIsFoot(code:String,ridingVehicleID:String?)->Bool {
        ridingVehicleID==nil && code.hasPrefix("s")
    }
    private static func remoteDriverRenderKey(playerID:String,vehicleID:String?)->String {
        // Length-tagging keeps arbitrary registry IDs distinct from the
        // ID-less player fallback. These are private cache keys, not wire IDs.
        if let vehicleID{return "vehicle:\(vehicleID.utf8.count):\(vehicleID)"}
        return "player:\(playerID.utf8.count):\(playerID)"
    }
    private func resetRemoteFootPresentation() {
        remoteFootMotions.removeAll();remoteFootPresentation.removeAll();remoteFootPresentationTime=nil
    }
    private func recordRemoteFootPackets() {
        let now=ProcessInfo.processInfo.systemUptime
        let feet=remotePlayers.filter {
            Self.remoteAppearanceIsFoot(code:$0.code,ridingVehicleID:$0.ridingVehicleID) &&
                $0.supportVehicleID == nil && remoteSupportPosition($0) == nil
        }
        let live=Set(feet.map(\.id))
        remoteFootMotions=remoteFootMotions.filter{live.contains($0.key)}
        remoteFootPresentation=remoteFootPresentation.filter{live.contains($0.key)}
        for player in feet {
            let identity="\(player.code):\(player.skin):\(player.paused):\(player.life<=0)"
            let received=player.packetReceivedAt>0 ? player.packetReceivedAt:now
            // A sender clock is a duplicate identity only. Own-server clocks
            // are client wall times and cannot select a local timeline epoch.
            let serial=player.packetClockMilliseconds>0 ? player.packetClockMilliseconds:received
            let motion:NativeRemoteFootMotion<RemotePlayer>
            if let old=remoteFootMotions[player.id],old.identity==identity {
                if old.serial==serial {continue}
                motion=old.motion
            }else {
                remoteFootMotions[player.id]=nil
                motion=NativeRemoteFootMotion<RemotePlayer>();remoteFootPresentation[player.id]=nil
            }
            let action=player.action&63
            let ordinary=player.swimState==0 && !(50...62).contains(action)
            let velocity=player.paused || player.life<=0 ? .zero:player.velocity
            if motion.record(.init(at:received,position:SIMD3<Double>(player.position),
                heading:Double(player.heading),velocity:SIMD3<Double>(velocity),ordinary:ordinary,state:player)) {
                remoteFootMotions[player.id]=(identity,serial,motion)
            }
        }
    }
    func advanceRemoteFootPresentation(at time:Double,active:Bool) {
        guard active,time.isFinite else{resetRemoteFootPresentation();return}
        if let previous=remoteFootPresentationTime,time<previous || time-previous>0.5 {resetRemoteFootPresentation()}
        if remoteFootMotions.isEmpty {recordRemoteFootPackets()}
        remoteFootPresentationTime=time
        remoteFootPresentation.removeAll(keepingCapacity:true)
        for (id,owner) in remoteFootMotions {
            guard let sample=owner.motion.sample(at:time) else{continue}
            var player=sample.state
            player.position=SIMD3<Float>(sample.position);player.heading=Float(sample.heading)
            player.velocity=SIMD3<Float>(sample.velocity)
            if let newest=owner.motion.snapshots.last,time-newest.at>0.5 {player.movementRatio=0}
            remoteFootPresentation[id]=player
        }
    }
    private func recordRemoteAnimationPackets() {
        let now = ProcessInfo.processInfo.systemUptime
        let wallOffset = Date().timeIntervalSince1970-now
        let live = Set(remotePlayers.filter{Self.remoteAppearanceIsDriver(code:$0.code,ridingVehicleID:$0.ridingVehicleID)}.map(\.id))
        remoteBikeSamples = remoteBikeSamples.filter { live.contains($0.key) }
        for player in remotePlayers where Self.remoteAppearanceIsDriver(code:player.code,ridingVehicleID:player.ridingVehicleID) {
            let serial = player.packetClockMilliseconds > 0 ? player.packetClockMilliseconds : player.packetReceivedAt
            if remoteBikeSamples[player.id]?.0.serial == serial { continue }
            let received = player.packetReceivedAt > 0 ? player.packetReceivedAt : now
            var at = received
            if player.packetClockMilliseconds > 0,let offset = remoteServerTimeOffsetMilliseconds {
                at = min(received,(player.packetClockMilliseconds-offset)/1000-wallOffset)
            }
            if let previous = remoteBikeSamples[player.id]?.0,at <= previous.time { continue }
            let sample = NativeRemoteBikeAnimation.Sample(serial:serial,time:at,speed:Double(player.speed),
                yawRate:Double(player.angularVelocity.z),health:Double(player.vehicleHealth),kit:player.kit?.map(Double.init))
            remoteBikeSamples[player.id] = (sample,remoteBikeSamples[player.id]?.0)
        }
    }

    private func bindVehicleTextures(_ textures:NativeVehicleTextures,name:String,slot:Int,encoder:MTLRenderCommandEncoder)->Bool {
        guard vehicleTextures[name] === textures else{return false}
        do{try textures.bind(slot:slot,encoder:encoder,queue:queue);return true}
        catch{
            // A failed family retries as one unit. Never sample its staging
            // image with an old atlas shader or keep a permanently blank rig.
            if vehicleTextures[name] === textures {
                vehicleTextures.removeValue(forKey:name);vehicleRigs.removeValue(forKey:name)
                vehicleRigMeshes.removeValue(forKey:name);vehicleWaterMasks.removeValue(forKey:name)
                actorMeshes.removeValue(forKey:name);actorRetryAfter[name]=Date().addingTimeInterval(2)
                onStatus?("VEHICLE TEXTURES WILL RETRY")
            }
            return false
        }
    }
    @discardableResult private func encodeNativeVehicle(frame:NativeVehicleRig.Frame,textures:NativeVehicleTextures,name:String,mesh:Mesh,
                                     uniforms:Uniforms,matrix:simd_float4x4,encoder:MTLRenderCommandEncoder)->Bool {
        var drawn=false
        for part in frame.draws {
            guard bindVehicleTextures(textures,name:name,slot:part.texture,encoder:encoder)else{break}
            var current=uniforms;current.viewProjection=matrix*part.transform
            var material=SIMD4<Float>(part.layerOverride,part.emissive ? 1:0,part.scorched ? 0.14:1,part.alphaTest)
            var paint=part.paint
            encoder.setVertexBytes(&current,length:MemoryLayout<Uniforms>.stride,index:1)
            encoder.setFragmentBytes(&current,length:MemoryLayout<Uniforms>.stride,index:1)
            encoder.setFragmentBytes(&material,length:MemoryLayout<SIMD4<Float>>.stride,index:2)
            encoder.setFragmentBytes(&paint,length:MemoryLayout<SIMD4<Float>>.stride,index:3)
            encoder.drawIndexedPrimitives(type:.triangle,indexCount:part.count,indexType:.uint32,indexBuffer:mesh.indices,indexBufferOffset:part.start*4)
            drawn=true
        }
        return drawn
    }
    private func encodeTransparentVehicles(_ packets:[TransparentVehicleDraw],encoder:MTLRenderCommandEncoder) {
        // Archived transparent vehicle materials retain depthWrite=true. Phase
        // ordering and stable back-to-front compositing are the missing policy.
        encoder.setDepthStencilState(depth)
        for index in NativeVehicleRig.farToNear(packets.map(\.depth)) {
            let packet=packets[index],part=packet.part,mesh=packet.mesh
            var uniforms=packet.uniforms
            var material=SIMD4<Float>(part.layerOverride,part.emissive ? 1:0,part.scorched ? 0.14:1,part.alphaTest)
            encoder.setRenderPipelineState(packet.pipeline)
            encoder.setVertexBuffer(mesh.vertices,offset:0,index:0)
            encoder.setVertexBytes(&uniforms,length:MemoryLayout<Uniforms>.stride,index:1)
            encoder.setFragmentBytes(&uniforms,length:MemoryLayout<Uniforms>.stride,index:1)
            if let bind=packet.bindTextures {guard bind(encoder)else{continue}}
            else{encoder.setFragmentTexture(mesh.atlas,index:0)}
            encoder.setFragmentBytes(&material,length:MemoryLayout<SIMD4<Float>>.stride,index:2)
            // Every vehicle packet owns this ABI even after a world clear
            // draw has bound a four-byte phase at fragment slot3.
            if packet.painted || packet.bindTextures != nil {
                var paint=part.paint
                encoder.setFragmentBytes(&paint,length:MemoryLayout<SIMD4<Float>>.stride,index:3)
            }
            encoder.drawIndexedPrimitives(type:.triangle,indexCount:part.count,indexType:.uint32,indexBuffer:mesh.indices,indexBufferOffset:part.start*4)
        }
        encoder.setRenderPipelineState(pipeline);encoder.setDepthStencilState(depth)
    }
    private func drawActors(encoder: MTLRenderCommandEncoder, matrix: simd_float4x4,
                            environment: NativeRenderWareModel.Environment, headlights: [InstalledHeadlight], eye: SIMD3<Float>) {
        simpleShadowCasters.removeAll(keepingCapacity: true)
        installedAnimatedShadowEncoded = false
        defer { if !installedAnimatedShadowEncoded { animatedShadowRenderer?.reset() } }
        installedSeatedDriverEncoded = false
        installedSeatedPassengerEncoded = false
        installedRemoteAvatarsEncoded = 0
        installedUnderwaterWeights = nil
        installedRemoteSeatDraws.removeAll(keepingCapacity: true)
        installedRemoteDriveByDraws.removeAll(keepingCapacity:true)
        installedHostedNPCDraws.removeAll(keepingCapacity: true)
        installedHostedTrafficDraws.removeAll(keepingCapacity: true)
        isolatedOfflineTrafficDriverDraws.removeAll(keepingCapacity: true)
        installedHostedSeatDraws.removeAll(keepingCapacity: true)
        installedCiviliansEncoded = 0
        installedFleeingCiviliansEncoded = 0
        isolatedCivilianHazards.removeAll(keepingCapacity: true)
        isolatedPoliceDraws.removeAll(keepingCapacity: true)
        installedRoadVehiclesEncoded = 0
        installedVehicleLightingTrace = ""
        installedTrafficTrace = ""
        isolatedMovingTraffic.removeAll(keepingCapacity: true)
        isolatedRoadPursuit.removeAll(keepingCapacity: true)
        legacyCustomSkinsEncoded.removeAll(keepingCapacity: true)
        installedHeldWeaponsEncoded.removeAll(keepingCapacity: true)
        pedAtlasDemand.removeAll(keepingCapacity:true)
        // Establish the selected actor before constructing this frame's poses.
        synchronizeStockPedDemand()
        remoteSuspensionRayBudget = 64
        vehicleLightingRayBudget = 16
        pedestrianLightingRayBudget = 8
        let riderTime = riderMonotonicNow()
        lastRiderDraw = riderTime
        let riderPoseInterval=riderPoseClock.interval(at:riderTime,
            active:UIApplication.shared.applicationState == .active && view.window != nil)
        let riderDelta=riderPoseInterval.presentationDelta
        if !riderPoseInterval.canPrime {remoteRiderFootHandoff.reset()}
        remoteRiderFootHandoff.retain(Set(remotePlayers.map(\.id)),at:riderTime)
        let riderIDs = Set(remotePlayers.filter { Self.remoteAppearanceIsDriver(code:$0.code,ridingVehicleID:$0.ridingVehicleID) || $0.ridingVehicleID != nil }.map(\.id))
        remoteRiderAnimations = remoteRiderAnimations.filter { riderIDs.contains($0.key) }
        let passengerIDs=Set(remotePlayers.filter{$0.ridingVehicleID != nil}.map(\.id))
        remoteDriveByAnimations=remoteDriveByAnimations.filter{passengerIDs.contains($0.key)}
        remoteDriverDriveByAnimations=remoteDriverDriveByAnimations.filter{riderIDs.contains($0.key) && !passengerIDs.contains($0.key)}
        remoteRiderPlayback=remoteRiderPlayback.filter{riderIDs.contains($0.key)}
        remoteRiderActions=remoteRiderActions.filter{riderIDs.contains($0.key)}
        remoteRiderCapture=remoteRiderCapture.filter{riderIDs.contains($0.key)}
        remoteRiderPrevious=remoteRiderPrevious.filter{riderIDs.contains($0.key)}
        riderDoorHolds.removeAll(keepingCapacity:true)
        flightAudioVoices.removeAll(keepingCapacity:true)
        remoteBikeAnimations = remoteBikeAnimations.filter { riderIDs.contains($0.key) }
        let footIDs = Set(remotePlayers.filter { Self.remoteAppearanceIsFoot(code:$0.code,ridingVehicleID:$0.ridingVehicleID) }.map(\.id))
        remoteFootAnimations = remoteFootAnimations.filter { footIDs.contains($0.key) }
        let latestStreamShots = Dictionary(remotePlayers.compactMap { player -> (String, Int)? in
            guard player.legacyStream == nil,
                  NativeRemoteFootAnimation.StreamPresentation.effect(for: player.weapon) != nil else { return nil }
            return (player.id, player.shotCount)
        }, uniquingKeysWith: { _, latest in latest })
        var sampledRemoteFootIDs=Set<String>()
        remoteBikeFrames.removeAll(keepingCapacity:true)
        let flightIDs=Set(remotePlayers.map(\.id)).union(["own"])
        flightCanopyPoses=flightCanopyPoses.filter{flightIDs.contains($0.key)}
        flightCanopyLanded=flightCanopyLanded.filter{flightIDs.contains($0.key)}
        var modelInstances: [(String, SIMD3<Float>, Float, Float, String, Double, Int, VehicleDrawContext?, Int?)] = []
        var transparentVehicleDraws:[TransparentVehicleDraw]=[]
        // Vehicle source, appearance and physical transform stay with each
        // occurrence; coordinates are never used as an ownership key.
        var driverPose: NativeSkeletalActor.Pose?
        // Each occurrence refers to its own draw-local override, including
        // co-located players with the same skin. No position key is needed.
        var actorOverrides: [ActorPoseOverride] = []
        var driveByPoseClips:[String:String]=[:]
        var fleeingCivilianDraws=Set<String>()
        var civilianHazardDraws: [String: String] = [:]
        var policeDraws: [String: String] = [:]
        var overturnedCrawlDraws: [String: String] = [:]
        ownedVehicleShots.beginFrame(owner:ownedVehicleShotOwner())
        var nextShotVehicles:[LocalShotVehicleFrame]=[]
        var nextShotOccupants:[String:[LocalShotOccupantFrame]]=[:]
        var nextShotPeople:[LocalShotPersonKey:LocalShotPersonFrame]=[:]
        func appendPed(_ name:String,_ at:SIMD3<Float>,_ heading:Float,_ pitch:Float,_ clip:String,_ elapsed:Double,_ weapon:Int,
                       pose:NativeSkeletalActor.Pose? = nil,transform:simd_float4x4? = nil,original:Bool = false,flight:NativeFlightAnimation.Frame? = nil,identity:String? = nil,ownFoot:Bool = false,weaponSkill:Int? = nil,seatedDriver:Bool = false,seatedPassenger:Bool = false,remoteSeat:Int? = nil,hostedNPC:UInt16? = nil,actorFire:Bool = false,actorFireLowered:Bool = false,canopySamples:[NativeFlightAnimation.Canopy?] = [],trafficOccupant:(id:UInt16,generation:UInt64,seat:Int,skin:Int,dead:Bool)? = nil,trafficArrival:(serial:UInt64,id:UInt16,generation:UInt64)? = nil,shotSeat:(car:String,target:String)? = nil,offlineDriverVehicleID: String? = nil) {
            let occurrence = actorOverrides.count
            actorOverrides.append(.init(pose:pose,transform:transform,original:original,flight:flight,identity:identity,ownFoot:ownFoot,weaponSkill:weaponSkill,seatedDriver:seatedDriver,seatedPassenger:seatedPassenger,remoteSeat:remoteSeat,hostedNPC:hostedNPC,actorFire:actorFire,actorFireLowered:actorFireLowered,canopySamples:canopySamples,trafficOccupant:trafficOccupant,trafficArrival:trafficArrival,shotSeat:shotSeat,offlineDriverVehicleID:offlineDriverVehicleID))
            modelInstances.append((name,at,heading,pitch,clip,elapsed,weapon,nil,occurrence))
        }
        if driving,isPassenger,!legacySpectating,let seat=passengerSeat,let frame=passengerFrame,
           let ped=pedModels[String(localSkin)] {
            loadActor(ped)
            if let actor=skeletalActors[ped],let library=skeletalLibrary,let definition=riderDefinitions?.models[activeVehicleModel],definition.seats.indices.contains(seat) {
                if !usesInstalledGameplay {
                    startPassengerBoarding(at: riderTime, definition: definition, seat: seat,
                                           library: library, damage: frame.vehicle.damage)
                }
                let sampled = usesInstalledGameplay ? ownRiderPlayback?.consumeSimulationPose() :
                    ownRiderPlayback?.update(interval:riderPoseInterval, input: .init(dead: health <= 0, skipOutsideClose: localExitSkipsOutsideClose))
                if let sample = sampled {
                    if let release=sample.releasedDoor,let id=currentVehicleID {
                        groundVehicle?.others.releaseDoor(id,part:release.0,amount:release.1)
                    }
                    let pose=localRiderPose(sample, actor:actor, library:library)
                    let model = ownRiderPlayback?.riderModel(frame.transform, frame: sample) ?? frame.transform
                    ownRiderPrevious=pose;ownRiderFeet=localRiderFeet(pose,actor:actor,model:model,origin:Float(definition.origin))
                    captureOwnedRiderShot(actor:actor,pose:pose,transform:model,body:frame.transform)
                    if let id=currentVehicleID,let part=sample.doorPart{riderDoorHolds[id,default:[:]][part]=sample.doorOpen}
                    appendPed(ped,frame.vehicle.position,frame.vehicle.heading,0,"",0,0,pose:pose,transform:model,original:true,seatedPassenger:sample.state == .inside && pendingVehicleExit == nil)
                    if !usesInstalledGameplay, sample.state == .stood, let ready = pendingVehicleExit {
                        pendingVehicleExit = nil
                        DispatchQueue.main.async(execute: ready)
                    }
                }
            }
        }else if driving && !legacySpectating {
            let code = ownVehicleAppearanceCode
            if let name = actorName(code: code) {
                let context=ownVehicleDrawContext(name:name,code:code)
                modelInstances.append((name,camera,heading,vehiclePitch,"",0,0,context,nil))
                if !controllingRCVehicle, let seat = riderDefinitions?.models[activeVehicleModel]?.seats.first?.position ?? vehicleSeats[name], let ped = pedModels[String(localSkin)] {
                    // A pose cannot be the prerequisite for loading its actor:
                    // eviction or fast boarding would otherwise hide it forever.
                    loadActor(ped)
                    let time = ProcessInfo.processInfo.systemUptime - entryStarted
                    let definition = seating?.models[activeVehicleModel]
                    let entry = definition?.clip("entry") ?? "ped/car_getin_lhs"
                    let duration = skeletalLibrary?.duration(of: entry) ?? 1
                    let entering = !seatPlacedByServer && time < duration
                    let seated = definition?.clip(abs(drivingSpeed) < 0.5 ? "still" : "sit") ?? "ped/car_sit"
                    let clip = entering ? entry : seated
                    let elapsed = entering ? time : ownClipTime
                    var layers: [NativeSkeletalLayer] = []
                    var driverModel: simd_float4x4?
                    var driveByWeapon = 0
                    if !entering,let definition {
                        let weight = min(1,abs(steeringInput))
                        let steerClip = definition.clip(steeringInput < 0 ? "left" : "right")
                        if skeletalLibrary?.contains(steerClip) == true && weight > 0 {
                            layers.append(.init(clip:steerClip,elapsed:elapsed,weight:weight))
                        }
                    }
                    driverPose = skeletalActors[ped].flatMap { actor in skeletalLibrary.flatMap {
                        actor.pose(clip:clip,elapsed:elapsed,library:$0,layers:layers,looping:!entering)
                    } }
                    var originalDriver = false
                    if let definition = riderDefinitions?.models[activeVehicleModel],
                       let sourceSeat = definition.seats.first,let place = sourceSeat.position,
                       let actor = skeletalActors[ped],let library = skeletalLibrary {
                        if ownRiderAnimation == nil { ownRiderAnimation = NativeRiderAnimation(duration:{ [weak self] in self?.skeletalLibrary?.duration(of:$0) }) }
                        let input = driverRiderInput
                        let car=nativeVehicleTransform ?? (Self.translation(camera)*Self.rotationZ(-heading)*Self.rotationX(vehiclePitch))
                        if !usesInstalledGameplay {
                            if ownRiderPlayback==nil,let playback=NativeRiderPlayback(definition:definition,library:library) {
                                let near=car.inverse*SIMD4(entryOrigin,1);ownRiderSide=near.x<0 ? -1:1
                                if pullingTrafficDriver,sourceSeat.side != 0 {ownRiderSide=sourceSeat.side}
                                let door=playback.entryDoorPart(side:ownRiderSide,jack:pullingTrafficDriver).map{groundVehicle?.damageController?.state.isOpen($0) ?? false} ?? false
                                if seatPlacedByServer || time>3{playback.sit(at:riderTime)}else{playback.enter(at:riderTime,side:ownRiderSide,jack:pullingTrafficDriver,doorOpen:door ? 1:0)}
                                ownRiderPlayback=playback
                            }
                        }
                        let sampled = usesInstalledGameplay ? ownRiderPlayback?.consumeSimulationPose() : ownRiderPlayback?.update(interval:riderPoseInterval,input:input)
                        if let frame = sampled {
                            let driveBy = frame.state == .inside && canDriverDriveBy ? driverDriveBySamples : []
                            driverPose=localRiderPose(frame, actor:actor, library:library, driveBy:driveBy)
                            if !driveBy.isEmpty { driveByWeapon = equippedWeapon }
                            ownRiderPrevious=driverPose
                            let model = ownRiderPlayback?.riderModel(car, frame: frame) ?? car
                            driverModel = model
                            if let part=frame.doorPart{riderDoorHolds[currentVehicleID ?? "own",default:[:]][part]=frame.doorOpen}
                            if let release=frame.releasedDoor,let damage=groundVehicle?.damageController?.state,damage.doors.indices.contains(release.0){damage.letGo(release.0,angle:damage.doors[release.0].open*release.1)}
                            if let driverPose{ownRiderFeet=localRiderFeet(driverPose,actor:actor,model:model,origin:Float(definition.origin))}
                            if !usesInstalledGameplay, frame.state == .stood, let ready = pendingVehicleExit {
                                pendingVehicleExit = nil
                                DispatchQueue.main.async(execute: ready)
                            }
                            originalDriver=true
                        } else if let frame=ownRiderAnimation?.update(interval:riderPoseInterval,configuration:definition.configuration(),input:input) {
                            driverPose=actor.riderPose(frame:frame,library:library,figurePosition:place,figureTurn:Float(sourceSeat.turn ?? 0));originalDriver=true
                        }
                    }
                    let alias = entering ? "entryEnd" : "car_sit"
                    let fallback = pedestrianAnchors[ped]?[alias]
                    if driverPose != nil || fallback?.count == 3 {
                        let pelvis = driverPose.map { SIMD3($0.pelvis.columns.3.x,$0.pelvis.columns.3.y,$0.pelvis.columns.3.z) } ??
                            SIMD3(fallback![0],fallback![1],fallback![2])
                        let car = nativeVehicleTransform ?? (Self.translation(camera) * Self.rotationZ(-heading) * Self.rotationX(vehiclePitch))
                        var transform = originalDriver ? driverModel ?? car : car * Self.translation(seat) * Self.rotationZ(.pi) * Self.translation(-pelvis)
                        let sitting = SIMD3(transform.columns.3.x,transform.columns.3.y,transform.columns.3.z)
                        let amount = Float(min(1,max(0,time/max(0.001,duration))))
                        let at = entering && !originalDriver ? entryOrigin+(sitting-entryOrigin)*amount : sitting
                        transform.columns.3 = SIMD4(at,1)
                        if originalDriver,let pose=driverPose,let actor=skeletalActors[ped] {
                            captureOwnedRiderShot(actor:actor,pose:pose,transform:transform,body:car)
                        }
                        var riderVisible=true
                        if originalDriver,let pose=driverPose,let actor=skeletalActors[ped],let head=actor.transform(bone:5,in:pose),let eye=gameCameraFrame?.source {
                            let world=transform*head.columns.3;riderVisible=simd_distance(SIMD3(world.x,world.y,world.z),eye)>0.45
                        }
                        if riderVisible{appendPed(ped,at,heading,0,clip,elapsed,driveByWeapon,pose:driverPose,transform:transform,original:originalDriver,
                            identity:driveByWeapon > 0 ? "own" : nil,
                            weaponSkill:footWeaponDefinitions[driveByWeapon]?.skill,
                            seatedDriver:originalDriver && (ownRiderPlayback?.inside ?? !entering) && pendingVehicleExit == nil)}
                    }
                }
            }
        } else if !driving && !legacySpectating && !scopedCameraHidesPlayer,
                  installedSection == nil || installedWalkSafeFeet != nil,let name = pedModels[String(localSkin)] {
            let original = footAnimationFrame != nil && skeletalActors[name] != nil
            let pose = skeletalActors[name].flatMap { actor in skeletalLibrary.flatMap { library in
                footAnimationFrame.map { localFootPose(actor:actor,library:library,frame:$0,at:riderTime) }
            } }
            let handWeapon = climb != nil || footAnimationFrame?.handWeaponVisible == false ? 0:effectiveWireWeapon
            appendPed(name,footPresentationPosition,actorHeading,swimmingPitch,ownClip,ownClipTime,handWeapon,pose:pose,original:original,flight:footAnimationFrame?.flight,identity:"own",ownFoot:true)
        }
        if let civilians = installedCivilianPopulation {
            for walker in civilians.walkers {
                guard walker.health > 0 || walker.reaction != nil,
                      let name = pedModels[String(walker.model)], let actor = installedActors[name] else { continue }
                guard let appearance = installedCivilianPose(for: walker, avatar: actor,
                                                              time: installedOffline ? installedPopulationSeconds : riderTime) else { continue }
                let identity = "offline-civilian/" + String(walker.id)
                if recordIsolatedDrawing {
                    if civilians.isPolice(walker) {
                        policeDraws[identity] = String(format: "%llu,%d,%.3f,%.3f,%.3f,%.3f",
                            walker.id, walker.model, walker.feet.x, walker.feet.y, walker.feet.z, walker.runBlend)
                    } else if appearance.fleeing { fleeingCivilianDraws.insert(identity) }
                }
                if recordIsolatedDrawing, let clip = appearance.sampledClip,
                   walker.burning || clip == "ped/gas_cwr" {
                    civilianHazardDraws[identity] = String(format: "%llu,%d,%.3f,%@,%d,%d",
                        walker.id, walker.model, walker.health, clip, walker.burning ? 1 : 0, appearance.fleeing ? 1 : 0)
                }
                let arresting = civilians.arrestingOfficer == walker.id && civilians.officerHoldingArrestAim
                let heldWeapon: Int
                if arresting || walker.hasSidearmVisible { heldWeapon = 22 }
                else { heldWeapon = walker.nightstickStrike != nil ? 3 : 0 }
                appendPed(name, SIMD3<Float>(walker.feet), Float(walker.heading), 0, appearance.walk, walker.animationTime, heldWeapon,
                          pose: appearance.pose, original: true, identity: identity,
                          actorFire: walker.burning, actorFireLowered: walker.isDown)
            }
        }
        for player in presentedRemotePlayers {
            // A passenger's public carText is still a pedestrian; draw its
            // source seat inside the referenced car instead of a second walker.
            if let vehicleID = player.ridingVehicleID {
                guard let shared=sharedVehicleFrame(id:vehicleID),simd_distance(shared.vehicle.position,scenePosition)<remoteDrawDistance,
                      let ped=pedModels[String(player.skin)]else{continue}
                let code=shared.vehicle.code
                guard let actor=skeletalActors[ped],let library=skeletalLibrary else {loadActor(ped);continue}
                let model=String(code.split(separator:".").first ?? "")
                guard let definition=riderDefinitions?.models[model],definition.seats.indices.contains(player.ridingSeat),
                      let seat=definition.seats[player.ridingSeat].position else {continue}
                let animator=remoteRiderAnimations[player.id] ?? NativeRiderAnimation(duration:{ [weak self] in self?.skeletalLibrary?.duration(of:$0) })
                remoteRiderAnimations[player.id]=animator
                let input=NativeRiderAnimation.Input(dead:player.life<=0),playbackKey="\(vehicleID):\(model):\(player.ridingSeat):\(ObjectIdentifier(actor))"
                var heldDriveByWeapon=0
                func combatPose(_ base:NativeRiderAnimation.Frame,inside:Bool)->NativeRiderAnimation.Frame {
                    let extra=remotePassengerCombatFrame(player,definition:definition,model:model,heading:shared.vehicle.heading,
                        identity:playbackKey,inside:inside,at:riderTime)
                    var result=base
                    for sample in extra.samples {result.mixes.append(.init(clip:sample.clip,time:sample.time,weight:sample.weight))}
                    if let sample=extra.samples.last(where:{$0.weight>0.5}) {driveByPoseClips[player.id]=sample.clip}
                    if !extra.samples.isEmpty {heldDriveByWeapon=player.weapon}
                    return result
                }
                let playback:NativeRiderPlayback?
                if let cached=remoteRiderPlayback[player.id],cached.0==playbackKey{playback=cached.1}
                else {
                    playback=NativeRiderPlayback(definition:definition,seat:player.ridingSeat,library:library)
                    if let playback{remoteRiderPlayback[player.id]=(playbackKey,playback);remoteRiderActions[player.id]=nil;remoteRiderCapture[player.id]=nil;remoteRiderPrevious[player.id]=nil}
                }
                let pose:NativeSkeletalActor.Pose
                if let playback {
                    let action=player.action&63,sourceSeat=definition.seats[player.ridingSeat]
                    if remoteRiderActions[player.id] != action {
                        remoteRiderActions[player.id]=action
                        let side=action==1 || action==2 ? -1:1
                        let part=action==1 || action==3 ? playback.entryDoorPart(side:side):sourceSeat.door
                        let doorOpen=Self.sharedDoorOpen(part,damage:shared.vehicle.damage)
                        switch action {
                        case 1,3:playback.enter(at:riderTime,side:side,doorOpen:doorOpen ? 1:0)
                        case 2,4:playback.leave(at:riderTime,side:side,leaveOpen:doorOpen,doorOpen:doorOpen ? 1:0)
                        default:if playback.state != .entering{playback.sit(at:riderTime)}
                        }
                    }
                    if let frame=playback.update(interval:riderPoseInterval,input:input) {
                        if let capture=frame.capture {
                            switch capture {
                            case .current:remoteRiderCapture[player.id]=remoteRiderPrevious[player.id]
                            case .sample(let value):remoteRiderCapture[player.id]=actor.riderPose(frame:value.pose,library:library,figurePosition:SIMD3<Float>(value.anchor))
                            }
                        }
                        pose=actor.riderPose(frame:combatPose(frame.sample.pose,inside:frame.state == .inside && !frame.transitioning),library:library,figurePosition:SIMD3<Float>(frame.sample.anchor),figureTurn:Float(frame.turn),previous:frame.transitioning ? remoteRiderCapture[player.id]:nil,transition:frame.transition)
                        remoteRiderPrevious[player.id]=pose
                        if let part=frame.doorPart{riderDoorHolds[vehicleID,default:[:]][part]=frame.doorOpen}
                    }else{pose=actor.riderPose(frame:combatPose(animator.update(interval:riderPoseInterval,configuration:definition.configuration(seat:player.ridingSeat),input:input),inside:false),library:library,figurePosition:seat)}
                }else{pose=actor.riderPose(frame:combatPose(animator.update(interval:riderPoseInterval,configuration:definition.configuration(seat:player.ridingSeat),input:input),inside:false),library:library,figurePosition:seat,figureTurn:Float(definition.seats[player.ridingSeat].turn ?? 0))}
                remoteRiderFootHandoff.observe(id:player.id,name:ped,actor:actor,pose:pose,model:shared.transform,
                    feet:actor.riderFeet(pose:pose,model:shared.transform,origin:Float(definition.origin))?.position,
                    normalExit:riderPoseInterval.canPrime && [2,4].contains(player.action&63) &&
                        playback.map{$0.state == .leaving || $0.state == .stood} == true,
                    alive:player.life>0 && !player.paused,at:riderTime)
                appendPed(ped,shared.vehicle.position,shared.vehicle.heading,0,"",0,heldDriveByWeapon,pose:pose,transform:shared.transform,original:true,
                    identity:player.id,remoteSeat:player.ridingSeat,
                    shotSeat:player.life>0 ? ("vehicle:\(vehicleID)",player.id):nil)
                continue
            }
            guard simd_distance(player.position,scenePosition)<remoteDrawDistance else{continue}
            guard let name=actorName(code:player.code) else {continue}
            if Self.remoteAppearanceIsFoot(code:player.code,ridingVehicleID:player.ridingVehicleID) {
                let footPosition=remoteSupportPosition(player) ?? player.position
                var pose:NativeSkeletalActor.Pose?
                var original=false
                var flight:NativeFlightAnimation.Frame?
                var canopySamples:[NativeFlightAnimation.Canopy?] = []
                var handWeapon=player.weapon
                let skill = installedPlayerFirearm(player.weapon, levels: player.weaponSkills)?.skill
                if let actor=skeletalActors[name],let library=skeletalLibrary,let style=playerFootStyle(for:name,library:library) {
                    let animator:NativeRemoteFootAnimation
                    if let cached=remoteFootAnimations[player.id],cached.0==name {animator=cached.1}
                    else {
                        animator=NativeRemoteFootAnimation(library:library,style:style,weapons:standardFootWeaponDefinitions,meleeDefinitions:meleeDefinitions,fightingStyles:installedSection?.installedFightingStyles)
                        humanShots.clearStrike(player.id)
                        remoteFootAnimations[player.id]=(name,animator)
                    }
                    let support = player.supportVehicleID.flatMap { id -> NativeRemoteFootAnimation.Support? in
                        // Independent offsets are local to the body. Stock
                        // SA-MP offsets are world-aligned and follow a different rule.
                        guard player.legacyFootSupport == nil, let transform = remoteSupportTransform(id) else { return nil }
                        let at = player.packetReceivedAt
                        return .init(vehicle: id, offset: SIMD3<Double>(player.supportOffset), transform: transform,
                                     receivedAt: at, serial: player.packetClockMilliseconds > 0 ? player.packetClockMilliseconds : at)
                    }
                    let groundContext=NativeRemoteMeleeContext.nearFlooredTarget(attackerID:player.id,
                        position:SIMD3<Double>(player.position),heading:Double(player.heading),
                        own:.init(id:"own",position:SIMD3<Double>(camera),walking:!driving,
                            down:footAnimator?.floored == true,life:Double(health)),
                        people:presentedRemotePlayers.map{.init(id:$0.id,position:SIMD3<Double>($0.position),
                            walking:Self.remoteAppearanceIsFoot(code:$0.code,ridingVehicleID:$0.ridingVehicleID),
                            down:$0.down != 0,life:Double($0.life))})
                    let state=NativeRemoteFootAnimation.Snapshot(position:SIMD3<Double>(footPosition),heading:Double(player.heading),
                        velocity:SIMD3<Double>(player.velocity),movement:Double(player.movementRatio),originalMovementRequested:player.legacyFootMovementRequested,airborne:player.airborne,crouching:player.crouching,
                        weapon:player.weapon,weaponAnimation:skill.flatMap { installedWeaponAnimations[player.weapon]?[$0] },aim:player.aim.map(Double.init),aimYaw:Double(player.legacyAimYaw ?? 0),action:player.action,shots:player.shotCount,latestShots:latestStreamShots[player.id],life:Double(player.life),
                        armour:Double(player.armour),down:player.down,paused:player.paused,pitch:Double(player.pitch),
                        usesOriginalSwimPitch:usesClassicPlayerMovement,roll:Double(player.roll),script:player.scriptAnimation,legacyAirClip:player.legacyAirClip,
                        legacyJumpTransition:player.legacyJumpTransition,originalBodyModifier:NativeOriginalJumpProfile.initial.modifier,legacyStream:player.legacyStream,
                        nearFlooredTarget:groundContext,meleeKeys:player.legacyMeleeKeys,meleeStyle:player.legacyFightingStyle,struck:humanShots.recentStrike(player.id,at:riderTime).map{
                            .init(weapon:$0.weapon,origin:$0.origin,piece:$0.piece,atMilliseconds:$0.atMilliseconds)
                        }, support: support)
                    sampledRemoteFootIDs.insert(player.id)
                    let wasHeadless=animator.animator.lostHead
                    if let frame=animator.update(at:riderTime,
                        active:UIApplication.shared.applicationState == .active && view.window != nil,snapshot:state) {
                    if !frame.handWeaponVisible { handWeapon=0 }
                    flight=frame.flight
                    canopySamples=frame.canopySamples
                    if !animator.hasUnsupportedFlight {
                        pose=remoteRiderFootHandoff.pose(id:player.id,name:name,actor:actor,library:library,
                            frame:frame,feet:footPosition,heading:player.heading,
                            allow:player.life>0 && player.down==0 && !player.paused && !player.airborne &&
                                player.supportVehicleID==nil && player.legacyFootSupport==nil,at:riderTime)
                        original=true
                    } else {remoteRiderFootHandoff.remove(player.id)}
                    if !wasHeadless,animator.animator.lostHead,let pose,let head=actor.transform(bone:5,in:pose) {
                        let world=Self.translation(footPosition)*Self.rotationZ(-player.heading)*head.columns.3
                        ordinaryShotEffects.particles=particleEffects
                        ordinaryShotEffects.blood(at:SIMD3<Double>(SIMD3(world.x,world.y,world.z)),direction:SIMD3(0,0,1),count:40)
                    }
                    emitRemoteFootShots(frame,player:player,actor:actor,pose:pose,feet:footPosition,skill:skill)
                    if let stream = animator.streamPresentation {
                        emitRemoteFootStream(stream, frame: frame, player: player, actor: actor, pose: pose,
                            feet: footPosition, skill: skill)
                    }
                    }
                }
                if (10...16).contains(player.action & 63) || (20...25).contains(player.action & 63) { handWeapon=0 }
                appendPed(name,footPosition,player.heading,player.pitch,player.animation,riderTime-player.animationStarted,handWeapon,pose:pose,original:original,flight:flight,identity:player.id,weaponSkill:skill,actorFire:player.burning,actorFireLowered:player.life<=0,canopySamples:canopySamples)
                continue
            }
            let context=remoteVehicleDrawContext(name:name,player:player)
            modelInstances.append((name,player.position,player.heading,player.pitch,"",0,0,context,nil))
            guard let ped=pedModels[String(player.skin)] else {continue}
            guard let actor=skeletalActors[ped],let library=skeletalLibrary else {loadActor(ped);continue}
            let model=String(player.code.split(separator:".").first ?? "")
            guard let source=riderDefinitions?.models[model],let sourceSeat=source.seats.first,let place=sourceSeat.position else {continue}
            let animator=remoteRiderAnimations[player.id] ?? NativeRiderAnimation(duration:{ [weak self] in self?.skeletalLibrary?.duration(of:$0) })
            remoteRiderAnimations[player.id]=animator
            var input=NativeRiderAnimation.Input(speed:Double(player.speed),steer:remoteSteeringPose(player, at: riderTime),dead:player.life<=0)
            if source.astride,let samples=remoteBikeSamples[player.id] {
                let bike=remoteBikeAnimations[player.id] ?? NativeRemoteBikeAnimation();remoteBikeAnimations[player.id]=bike
                let frame=bike.update(model:model,maxLean:source.bike?["maxLean"],now:riderTime,presentationDelta:riderDelta,sample:samples.0,previous:samples.1,
                    owner:.init(appearance:player.code,vehicleID:player.vehicleID,asset:actorMeshes[name].map{ObjectIdentifier($0.vertices)}))
                remoteBikeFrames[player.id]=frame
                input.lean=frame.lean;input.tuck=frame.tuck;input.pedal=frame.pedal;input.crank=frame.crank;input.hop=frame.hop
            }
            var pose:NativeSkeletalActor.Pose
            let playbackKey="\(player.vehicleID ?? ""):\(model):0:\(ObjectIdentifier(actor))"
            var heldDriverWeapon=0
            let playback:NativeRiderPlayback?
            if let cached=remoteRiderPlayback[player.id],cached.0==playbackKey{playback=cached.1}
            else {
                playback=NativeRiderPlayback(definition:source,library:library)
                if let playback{remoteRiderPlayback[player.id]=(playbackKey,playback);remoteRiderActions[player.id]=nil;remoteRiderCapture[player.id]=nil;remoteRiderPrevious[player.id]=nil}
            }
            if let playback {
                let action=player.action&63
                if remoteRiderActions[player.id] != action {
                    remoteRiderActions[player.id]=action
                    let side=action==1 || action==2 || action==5 ? -1:1,jack=action==5 || action==6
                    let entering=action==1 || action==3 || jack
                    let part=entering ? playback.entryDoorPart(side:side,jack:jack):sourceSeat.door
                    let doorOpen=Self.sharedDoorOpen(part,damage:player.vehicleDamage)
                    switch action {
                    case 1,3,5,6:playback.enter(at:riderTime,side:side,jack:jack,doorOpen:doorOpen ? 1:0)
                    case 2,4:playback.leave(at:riderTime,side:side,leaveOpen:doorOpen,doorOpen:doorOpen ? 1:0)
                    default:if playback.state != .entering{playback.sit(at:riderTime)}
                    }
                }
                if let frame=playback.update(interval:riderPoseInterval,input:input) {
                    if let capture=frame.capture {
                        switch capture {
                        case .current:remoteRiderCapture[player.id]=remoteRiderPrevious[player.id]
                        case .sample(let value):remoteRiderCapture[player.id]=actor.riderPose(frame:value.pose,library:library,figurePosition:SIMD3<Float>(value.anchor))
                        }
                    }
                    var sample=frame.sample.pose
                    let extra=remoteDriverCombatFrame(player,definition:source,model:model,identity:playbackKey,
                        inside:frame.state == .inside && !frame.transitioning,at:riderTime)
                    for part in extra.samples {sample.mixes.append(.init(clip:part.clip,time:part.time,weight:part.weight))}
                    if let part=extra.samples.last(where:{$0.weight>0.5}){driveByPoseClips[player.id]=part.clip}
                    if !extra.samples.isEmpty{heldDriverWeapon=player.weapon}
                    pose=actor.riderPose(frame:sample,library:library,figurePosition:SIMD3<Float>(frame.sample.anchor),figureTurn:Float(frame.turn),previous:frame.transitioning ? remoteRiderCapture[player.id]:nil,transition:frame.transition)
                    remoteRiderPrevious[player.id]=pose
                    if let part=frame.doorPart,let vehicle=player.vehicleID {riderDoorHolds[vehicle,default:[:]][part]=frame.doorOpen}
                } else {pose=actor.riderPose(frame:animator.update(interval:riderPoseInterval,configuration:source.configuration(),input:input),library:library,figurePosition:place)}
            } else {pose=actor.riderPose(frame:animator.update(interval:riderPoseInterval,configuration:source.configuration(),input:input),library:library,figurePosition:place)}
            let car = player.vehicleID.flatMap{sharedVehicleFrame(id:$0)?.transform} ?? Self.translation(player.position) * Self.rotationZ(-player.heading) *
                Self.rotationX(player.pitch) * Self.rotationY(player.roll) *
                Self.translation(SIMD3(0,0,vehicleModelOrigin(player.code)))
            remoteRiderFootHandoff.observe(id:player.id,name:ped,actor:actor,pose:pose,model:car,
                feet:actor.riderFeet(pose:pose,model:car,origin:Float(source.origin))?.position,
                normalExit:riderPoseInterval.canPrime && [2,4].contains(player.action&63) &&
                    playback.map{$0.state == .leaving || $0.state == .stood} == true,
                alive:player.life>0 && !player.paused,at:riderTime)
            appendPed(ped,player.position,player.heading,0,"",0,heldDriverWeapon,pose:pose,transform:car,original:true,
                    identity:player.id,weaponSkill:installedPlayerFirearm(heldDriverWeapon,levels:player.weaponSkills)?.skill,remoteSeat:0,
                shotSeat:player.life>0 ? (player.vehicleID.map{"vehicle:\($0)"} ?? "player:\(player.id)",player.id):nil)
        }
        for event in remoteGunAudio.advance(delta:min(0.1,riderDelta)){onRemoteGunAudio?(event)}
        for arrival in trafficPedestrianArrivals.values where arrival.shown {
            trafficRiderRetention.complete(arrival.serial)
            trafficRiderDestinations[arrival.serial]=nil
        }
        trafficRiderClaimed=trafficRiderClaimed.filter{ambientPedestrians.contains(id:$0.id,generation:$0.generation)}
        // Previously detached drivers advance once, before current seat
        // work can detach another. They retain their own frozen model matrix.
        trafficRiderRetention.advance(delta:riderDelta)
        for retained in trafficRiderRetention.passengers {
            let owner=retained.owner
            guard let current=skeletalActors[owner.name],owner.bindCompatible(current),let output=owner.heldOutput else{continue}
            let position=SIMD3(output.model.columns.3.x,output.model.columns.3.y,output.model.columns.3.z)
            appendPed(owner.name,position,0,0,"",0,0,pose:output.pose,transform:output.model,original:true,
                identity:owner.seat.targetID,
                trafficOccupant:(owner.seat.id,owner.seat.generation,owner.seat.index,owner.seat.skin,owner.seat.dead || owner.falling))
        }
        var trafficFallFrames:[UInt64:NativeTrafficRiderActor.Output]=[:]
        for entry in trafficRiderRetention.detached {
            let owner=entry.owner
            guard let current=skeletalActors[owner.name],owner.bindCompatible(current),
                  let output=owner.update(interval:riderPoseInterval,model:matrix_identity_float4x4,
                    origin:0,input:.init(dead:true))else{continue}
            trafficFallFrames[entry.serial]=output
            let position=SIMD3(output.model.columns.3.x,output.model.columns.3.y,output.model.columns.3.z)
            appendPed(owner.name,position,0,0,"",0,0,pose:output.pose,transform:output.model,original:true,
                identity:"fallen:\(owner.seat.targetID):\(entry.serial)",
                trafficOccupant:(owner.seat.id,owner.seat.generation,owner.seat.index,owner.seat.skin,true))
        }
        let detachedSerials=Set(trafficRiderRetention.detached.map(\.serial))
        trafficPedestrianArrivals=trafficPedestrianArrivals.filter{key,value in
            ambientPedestrians.contains(id:key.id,generation:key.generation) && (detachedSerials.contains(value.serial) ||
                value.acceptedAt.map{riderTime-$0<0.25} == true)
        }
        trafficRiderDestinations=trafficRiderDestinations.filter{detachedSerials.contains($0.key) && ambientPedestrians.contains(id:$0.value.id,generation:$0.value.generation)}
        var recoveryDraw:(id:UInt16,receipt:String)?
        let handoffSources=trafficRiderRetention.detached.compactMap{entry -> NativeTrafficRiderHandoff.Source? in
            guard let feet=trafficFallFrames[entry.serial]?.feet else{return nil}
            return .init(serial:entry.serial,skin:entry.owner.seat.skin,feet:SIMD3<Double>(feet.position))
        }
        // An explicit car-to-pedestrian identity takes precedence over a
        // nearby bike rider using the same skin.
        for npc in presentedAmbientPedestrians {
            if let released=releasedTrafficDrivers[npc.id],released.skin==npc.skin,released.seed==npc.seed,
               npc.admittedAt>=released.time,riderTime-released.time<5 {
                trafficRiderClaimed.insert(.init(id:npc.id,generation:npc.generation))
            }
        }
        releasedTrafficBlends=releasedTrafficBlends.filter{riderTime-$0.value.start<0.25}
        let matches=NativeTrafficRiderHandoff.match(sources:handoffSources,candidates:presentedAmbientPedestrians.filter{!trafficRiderClaimed.contains(.init(id:$0.id,generation:$0.generation))}.map{
            .init(destination:.init(id:$0.id,generation:$0.generation),skin:Int($0.skin),position:$0.position,admittedAt:$0.admittedAt)
        },now:riderTime,assigned:trafficRiderDestinations)
        for (serial,destination) in matches where trafficRiderDestinations[serial]==nil {
            guard let entry=trafficRiderRetention.detached.first(where:{$0.serial==serial}),
                  let output=trafficFallFrames[serial],let feet=output.feet else{continue}
            trafficRiderDestinations[serial]=destination
            trafficRiderClaimed.insert(destination)
            trafficPedestrianArrivals[destination] = .init(serial:serial,destination:destination,
                actor:entry.owner.actor,pose:output.pose,model:output.model,
                feet:SIMD3<Double>(feet.position),heading:Double(feet.heading))
        }
        for npc in presentedAmbientPedestrians {
            guard let name=pedModels[String(npc.skin)]else{continue}
            loadActor(name)
            guard let actor=skeletalActors[name],let library=skeletalLibrary else{continue}
            let identity="\(name):\(npc.seed):\(npc.generation)",animator:NativeAmbientPedestrianAnimation
            if let current=ambientAnimations[npc.id],current.identity==identity{animator=current.animation}
            else{
                guard let style = footStyle(for: name, library: library) else { continue }
                animator=NativeAmbientPedestrianAnimation(library:library,style:style,weapons:standardFootWeaponDefinitions)
                ambientAnimations[npc.id]=(identity,animator)
            }
            let destination=NativeTrafficRiderHandoff.Destination(id:npc.id,generation:npc.generation)
            var drawPosition=npc.position,drawHeading=npc.heading
            if let released=releasedTrafficDrivers[npc.id],released.skin==npc.skin,released.seed==npc.seed,
               riderTime>=released.time,npc.admittedAt>=released.time,riderTime-released.time<5 {
                if let driver=registeredTrafficDrivers[released.car],driver.skin==Int(npc.skin),driver.pullTime != nil,
                   let landed=registeredTrafficPose(id:released.car,driver:driver,time:riderTime,atEnd:true),
                   let length=library.duration(of:landed.clip),
                   let feet=actor.riderLanded(pose:landed.pose,rootTranslation:library.rootPosition(landed.clip,at:length),
                        model:landed.transform,origin:vehicleModelOrigin(driver.car)),
                   simd_distance(SIMD3<Double>(feet.position),npc.position)<2,
                   ambientPedestrians.acceptRider(id:npc.id,generation:npc.generation,
                        feet:SIMD3<Double>(feet.position),heading:Double(actor.footHeading(fromRider:feet.heading,library:library)),at:riderTime) {
                    drawPosition=SIMD3<Double>(feet.position)
                    drawHeading=Double(actor.footHeading(fromRider:feet.heading,library:library))
                    releasedTrafficBlends[destination]=ambientRiderFootBlend(actor:actor,pose:landed.pose,
                        model:landed.transform,feet:drawPosition,heading:drawHeading,library:library,at:riderTime)
                }
                animator.beginAfterDriverEjection()
                if recordIsolatedDrawing {
                    observedReleasedDriver=(destination,released.car,npc.skin)
                    installedLastDriverRecovery=nil
                }
                registeredTrafficDrivers[released.car]?.finished=true
                registeredTrafficDrivers[released.car]?.finishedAt=riderTime
                releasedTrafficDrivers.removeValue(forKey:npc.id)
            }
            var arrival=trafficPedestrianArrivals[destination]
            if var pending=arrival,pending.acceptedAt==nil {
                guard pending.actor === actor || pending.actor.matchesRig(actor) else{continue}
                let facing=Double(actor.footHeading(fromRider:Float(pending.heading),library:library))
                guard ambientPedestrians.acceptRider(id:npc.id,generation:npc.generation,
                    feet:pending.feet,heading:facing,at:riderTime)else{continue}
                animator.acceptRider(lying:npc.flags&9 != 0)
                pending.blend=ambientRiderFootBlend(actor:actor,pose:pending.pose,model:pending.model,
                    feet:pending.feet,heading:facing,library:library,at:riderTime)
                pending.acceptedAt=riderTime;arrival=pending;trafficPedestrianArrivals[destination]=pending
                drawPosition=pending.feet;drawHeading=facing
                ambientGround[npc.id]=("\(npc.skin):\(npc.seed):\(npc.generation)",pending.feet.z,riderTime)
            }
            let femaleActivity = usesInstalledGameplay
                ? sampSkinCatalog?.femaleActivity(forInstalledSkin: Int(npc.skin), model: name)
                : sampSkinCatalog?.femaleActivity(forModel: legacyPedStyles[name] ?? name, sourceIdentity: fixedCJSourceIdentity())
            let snapshot=NativeAmbientPedestrianAnimation.Snapshot(position:drawPosition,heading:drawHeading,
                speed:hypot(npc.velocity.x,npc.velocity.y),flags:npc.flags,state:npc.state,
                id:npc.id,seed:npc.seed,femaleActivity:femaleActivity ?? false,
                waitingLinkKind:npc.waitingLinkKind)
            guard let frame=animator.update(at:riderTime,active:UIApplication.shared.applicationState == .active && view.window != nil,snapshot:snapshot)else{continue}
            if recordIsolatedDrawing,let watched=observedReleasedDriver,watched.destination==destination,
               let getUp=frame.blends.first(where:{$0.weight>0 && ($0.clip=="ped/getup" || $0.clip=="ped/getup_front")}) {
                recoveryDraw=(npc.id,"\(watched.car)/\(npc.id)/\(watched.skin)/\(getUp.clip)")
            }
            let pose=ambientRiderFootPose(actor:actor,library:library,frame:frame,feet:drawPosition,
                blend:releasedTrafficBlends[destination] ?? arrival?.blend,at:riderTime)
            appendPed(name,SIMD3<Float>(drawPosition),Float(drawHeading),0,"",0,frame.handWeaponVisible && !npc.down ? Int(npc.state?.weapon ?? 0):0,
                pose:pose,original:true,identity:npc.targetID,hostedNPC:npc.id,
                actorFire:npc.state?.burning==true && !npc.dead,actorFireLowered:npc.down,
                trafficArrival:arrival.map{($0.serial,npc.id,npc.generation)})
        }
        for (id,cached) in remoteFootAnimations where !sampledRemoteFootIDs.contains(id) {
            cached.1.resetDisplayClock()
        }
        let trafficSeatIDs=Set(trafficOccupantSeats.map(\.targetID))
        trafficRiderOwners=trafficRiderOwners.filter{trafficSeatIDs.contains($0.key)}
        let retainedTrafficTargets=trafficSeatIDs.union(trafficRiderRetention.detached.map{$0.owner.seat.targetID}).union(trafficRiderRetention.passengers.map{$0.owner.seat.targetID})
        trafficOccupantDrawn=trafficOccupantDrawn.filter{retainedTrafficTargets.contains($0.key)}
        for seat in NativeTrafficOccupants.followOrder(trafficOccupantSeats) {
            guard !trafficRiderRetention.isThrown(id:seat.id,generation:seat.generation),
                  let car=presentedAmbientTraffic.first(where:{$0.identity.id==seat.id && $0.generation==seat.generation}),
                  let definition=riderDefinitions?.models[String(seat.model)],definition.seats.indices.contains(seat.index),
                  definition.seats[seat.index].position != nil,let name=pedModels[String(seat.skin)]else{continue}
            loadActor(name)
            guard let actor=skeletalActors[name],let library=skeletalLibrary else{continue}
            let identity="\(fixedCJSourceIdentity()):\(seat.generation):\(seat.model):\(seat.skin)"
            let owner:NativeTrafficRiderActor
            if let old=trafficRiderOwners[seat.targetID],old.identity==identity,old.bindCompatible(actor){owner=old}
            else {
                owner=NativeTrafficRiderActor(identity:identity,name:name,seat:seat,actor:actor,definition:definition,library:library)
                trafficRiderOwners[seat.targetID]=owner
            }
            let position=SIMD3<Float>(car.body.position)
            let transform=ambientTrafficModel(car)
            guard let output=owner.update(interval:riderPoseInterval,model:transform,origin:vehicleModelOrigin(car.code),
                input:.init(speed:car.speed,steer:car.body.steering,dead:seat.dead))else{continue}
            appendPed(name,position,Float(car.body.heading),0,"",0,0,pose:output.pose,transform:output.model,original:true,identity:seat.targetID,
                trafficOccupant:(seat.id,seat.generation,seat.index,seat.skin,seat.dead || owner.falling))
            if seat.index==0,owner.falling {
                trafficRiderRetention.detach(id:seat.id,generation:seat.generation,owner:owner)
                for other in trafficOccupantSeats where other.id==seat.id && other.generation==seat.generation && other.index>0 {
                    guard let passenger=trafficRiderOwners[other.targetID],passenger.heldOutput != nil else{continue}
                    trafficRiderRetention.retainPassenger(id:seat.id,generation:seat.generation,seat:other.index,owner:passenger)
                    trafficRiderOwners[other.targetID]=nil
                }
                trafficRiderOwners[seat.targetID]=nil
            }
        }
        let drivenVehicleIDs = Set(remotePlayers.compactMap(\.vehicleID))
        if installedOffline {
            for (id, driver) in installedTrafficDrivers {
                guard let draw = driver.presented else { continue }
                let transform = draw.transform, point = transform.columns.3
                if driver.pullout == nil, let part = draw.frame.doorPart { riderDoorHolds[id, default: [:]][part] = draw.frame.doorOpen }
                let identity = "offlineTrafficDriver/\(driver.generation)/\(driver.skin)/\(draw.frame.state.rawValue)"
                if recordIsolatedDrawing, driver.playback?.crawlLanding != nil, draw.frame.state == .leaving,
                   let clip = draw.frame.sample.pose.base {
                    overturnedCrawlDraws[identity] = String(format: "crawl/%llu/%d/%.3f/%.3f/",
                        driver.generation, driver.skin, draw.frame.sample.pose.time, transform.columns.2.z) + clip
                }
                appendPed(draw.name, SIMD3(point.x, point.y, point.z), 0, 0, "", 0, 0, pose: draw.pose,
                    transform: transform, original: true, identity: identity,
                    offlineDriverVehicleID: draw.frame.state == .inside && driver.exitSide == nil && !driver.dead ? id : nil)
            }
        }
        for (id,driver) in registeredTrafficDrivers {
            if driver.finished{continue}
            guard let draw=registeredTrafficPose(id:id,driver:driver,time:riderTime) else{continue}
            let at=draw.transform.columns.3
            appendPed(draw.name,SIMD3(at.x,at.y,at.z),0,0,draw.clip,0,0,pose:draw.pose,transform:draw.transform,
                original:true,identity:"trafficDriver/\(id)/\(driver.skin)/\(draw.clip)")
        }
        for projectile in weaponEffects.projectiles {
            let direction = atan2(projectile.velocity.x,projectile.velocity.y)
            let pitch = atan2(projectile.velocity.z,hypot(projectile.velocity.x,projectile.velocity.y))
            if installedOffline, let section = installedSection {
                let model = projectile.rocket ? 19 : projectile.weapon
                let transform = Self.translation(projectile.position) * Self.rotationZ(-direction)
                    * Self.rotationX(projectile.rocket ? pitch : projectile.rotation)
                _ = try? section.encodeHeldWeapon(model, encoder: encoder, matrix: matrix, transform: transform, opacity: 1)
                continue
            }
            modelInstances.append((projectile.model,projectile.position,direction,pitch,"",0,0,nil,nil))
        }
        var parkedTrainCandidates:[RemoteVehicle] = []
        for traffic in presentedAmbientTraffic {
            guard let name=vehicleModels[String(traffic.identity.model)]else{continue}
            let context=ambientTrafficDrawContext(name:name,frame:traffic)
            modelInstances.append((name,SIMD3<Float>(traffic.body.position),Float(traffic.body.heading),Float(traffic.body.pitch),"",0,0,context,nil))
        }
        for source in remoteVehicles where (isPassenger || source.id != currentVehicleID) && !drivenVehicleIDs.contains(source.id) {
            let vehicle=predictedVehicle(source)
            guard simd_distance(vehicle.position,camera)<remoteDrawDistance,let name=actorName(code:vehicle.code) else{continue}
            let context=parkedVehicleDrawContext(name:name,vehicle:vehicle)
            modelInstances.append((name,vehicle.position,vehicle.heading,vehicle.pitch,"",0,0,context,nil))
            parkedTrainCandidates.append(vehicle)
        }
        var trainLayoutIDs:Set<String> = []
        func appendCarriages(_ carriages:[NativeGroundVehicle.Carriage],identity:String?,own:Bool=false) {
            for (index,carriage) in carriages.enumerated() {
                guard let name=actorName(code:carriage.model) else{continue}
                let context=carriageVehicleDrawContext(name:name,model:carriage.model,transform:carriage.transform,identity:identity,own:own,index:index)
                modelInstances.append((name,carriage.position,0,0,"",0,0,context,nil))
            }
        }
        if driving,let carriages=groundVehicle?.carriages {
            appendCarriages(carriages,identity:currentVehicleID,own:true)
            if let currentVehicleID {trainLayoutIDs.insert(currentVehicleID)}
        }
        for vehicle in parkedTrainCandidates {
            let model=String(vehicle.code.split(separator:".").first ?? "")
            trainLayoutIDs.insert(vehicle.id)
            let carriages=groundVehicle?.trainCarriages(id:vehicle.id,model:model,bodyPosition:vehicle.position,
                heading:vehicle.heading,pitch:vehicle.pitch,roll:vehicle.roll,bodyPose:groundVehicle?.otherVehicle(vehicle.id)?.physicalPose) ?? []
            appendCarriages(carriages,identity:vehicle.id)
        }
        for player in remotePlayers {
            guard let id=player.vehicleID,id != currentVehicleID,!trainLayoutIDs.contains(id) else{continue}
            trainLayoutIDs.insert(id)
            let model=String(player.code.split(separator:".").first ?? "")
            let carriages=groundVehicle?.trainCarriages(id:id,model:model,bodyPosition:player.position,
                heading:player.heading,pitch:player.pitch,roll:player.roll) ?? []
            appendCarriages(carriages,identity:id)
        }
        groundVehicle?.retainTrainCarriageLayouts(trainLayoutIDs)
        let pedAtlasDrawSource=pedAtlasFamilies.isEmpty ? nil:fixedCJSourceIdentity()
        pedestrianLightingContacts.beginFrame(identities:usesClassicPlayerMovement ? actorOverrides.compactMap(\.identity) : [],
            source:installedSectionCollision.map(ObjectIdentifier.init))
        let modelLighting = NativeWorldEnvironment.modelLighting(hour: gameHour, sun: atmosphereSnapshot?.sunDirection,
            outdoors: !isInterior, flash: weatherSnapshot?.flash == true)
        for (name, position, angle, pitch, clip, elapsed, weapon, vehicleContext, occurrence) in modelInstances {
            let queued = occurrence.map { actorOverrides[$0] }
            let mesh = (vehicleContext != nil ? vehicleRigMeshes[name]:nil) ?? actorMeshes[name]
            let fixedPlayer=name=="null" ? fixedCJ?.ready:nil
            let originalPed=stockPedResource(name)
            let localAvatar = installedActors[name]
            let customPed=localAvatar?.gpu ?? fixedPlayer?.gpu.uploaded ?? legacyPedModels[name] ?? originalPed
            let originalCar = vehicleContext.flatMap { context in
                context.appearanceCode.split(separator: ".").first.flatMap { installedSection?.roadCars[String($0)] }
            }
            guard mesh != nil || customPed != nil || originalCar != nil else { loadActor(name); continue }
            if customPed==nil,pedAtlasFamilies[name] != nil {
                guard let bound=pedAtlasGPU[name],bound.source==pedAtlasDrawSource,bound.family==pedAtlasFamilies[name] else{loadActor(name);continue}
            }
            let originalFoot = queued?.original ?? false
            // Archived pedestrian DFFs face local -Y after the RenderWare axis
            // conversion, while the world protocol defines heading zero as +Y.
            let modelAngle = angle + (pedModels.values.contains(name) && !originalFoot ? Float.pi : 0)
            let c = cos(modelAngle), s = sin(modelAngle)
            // The pedestrian's fixed model-facing half turn is below its
            // body-pitch pivot in the original hierarchy. Commuting it into
            // this single model matrix reverses the local X rotation.
            let bodyPitch = originalFoot ? 0 : pedModels.values.contains(name) ? -pitch : pitch
            let cp = cos(bodyPitch), sp = sin(bodyPitch)
            var transform = simd_float4x4(columns: (
                SIMD4(c, -s, 0, 0), SIMD4(s * cp, c * cp, sp, 0),
                SIMD4(-s * sp, -c * sp, cp, 0),
                SIMD4(position.x, position.y, position.z, 1)))
            transform=Self.vehicleDrawTransform(transform,context:vehicleContext)
            if let exact=queued?.transform {transform=exact}
            if let originalCar, let section = installedSection, let context = vehicleContext {
                do {
                    let carFrame = originalCar.rig.map {
                        vehicleRigFrame(position: position, modelTransform: transform, rig: $0.rig, context: context)
                    }
                    let localOccupiedGeometry:Bool
                    switch context.source {
                    case .own:localOccupiedGeometry = !isPassenger
                    case .parked(let vehicle,_):localOccupiedGeometry = isPassenger && vehicle.id==currentVehicleID
                    case .remote(let player):localOccupiedGeometry = isPassenger && player.vehicleID==currentVehicleID
                    case .traffic,.carriage:localOccupiedGeometry = false
                    }
                    if localOccupiedGeometry,let owner=ownedVehicleShotOwner(),owner.car==ObjectIdentifier(originalCar),
                       let geometry=originalCar.shotGeometry,
                       let pose=geometry.frame(pose:{originalCar.drawPose(instance:$0,frame:carFrame)}) {
                        ownedVehicleShots.recordVehicle(.init(mesh:originalCar.shotMeshForDraw(),matrices:pose.matrices,
                            visible:pose.visible,low:pose.low,high:pose.high,tyres:originalCar.shotTyres),owner:owner)
                    }
                    var roadCarScene = environment
                    if let owner = HeadlightOwner.of(context), headlights.contains(where: { $0.owner == owner }) {
                        roadCarScene.setHeadlights(headlights.compactMap { $0.owner == owner ? nil : $0.light })
                    }
                    // The four original COL samples belong to this draw occurrence.
                    // Unknown/kinematic contacts retain the earlier fallback.
                    let lightSamples: [UInt8?]
                    if usesInstalledGameplay, !isInterior, conditions?.entityLighting != nil, let world=installedSectionCollision {
                        lightSamples=vehicleLightingContacts.samples(token:context.heldDoorID ?? context.token,
                            world:world,asset:originalCar,pose:transform,physical:context.collisionLightingSamples,
                            configuration:originalCar.lightingSuspension,now:ProcessInfo.processInfo.systemUptime,
                            query:{self.remoteSuspensionContact($0,lighting:true)})
                    } else { lightSamples=[] }
                    let baseCarLighting = usesInstalledGameplay && !isInterior ?
                        conditions?.entityLighting?.modelLighting(contacts: lightSamples,
                            hour: gameHour, sun: atmosphereSnapshot?.sunDirection, flash: weatherSnapshot?.flash == true) ?? modelLighting : modelLighting
                    let carOrigin=SIMD3(transform.columns.3.x,transform.columns.3.y,transform.columns.3.z)
                    let carLighting=pointLightFrame?.lighting(at:carOrigin,interior:isInterior).applying(to:baseCarLighting) ?? baseCarLighting
                    if recordIsolatedDrawing, context.own != nil || installedVehicleLightingTrace.isEmpty {
                        let bytes=lightSamples.map{$0.map{String($0)} ?? "u"}.joined(separator:",")
                        installedVehicleLightingTrace=String(format:"%d;%@;%@;%.4f;%.4f,%.4f,%.4f;%.4f",
                            originalCar.source.modelID,context.own != nil ? "driver":"other",bytes,carLighting.ambient,carLighting.ambientColor.x,
                            carLighting.ambientColor.y,carLighting.ambientColor.z,carLighting.diffuse)
                    }
                    let submitted = try originalCar.encode(appearance: context.appearanceCode, transform: transform, matrix: matrix,
                                           encoder: encoder, pipelines: section.pipelines, frame: carFrame,
                                           scorched: context.scorched,
                                           lighting: carLighting, scene: roadCarScene)
                    if submitted {
                        installedRoadVehiclesEncoded += 1
                        if let bounds = originalCar.physics?.bounds,
                           let shadow = NativeSimpleShadows.vehicle(model: originalCar.source.modelID,
                            minimum: bounds.minimum, maximum: bounds.maximum, transform: transform,
                            camera: eye, strength: conditions?.shadowStrength ?? 0, own: context.own != nil) {
                            simpleShadowCasters.append(shadow)
                        }
                        if let target = localShotVehicleTarget(context),
                           let generation = localShotVehicleIncarnation(target.owner),
                           let geometry = originalCar.shotGeometry,
                           let pose = geometry.frame(pose: { originalCar.drawPose(instance: $0, frame: carFrame) }) {
                            nextShotVehicles.append(.init(owner: target.owner, key: target.key,
                                target: target.target, mesh: originalCar.shotMeshForDraw(), model: name,
                                source: .installed(model: String(originalCar.source.modelID), car: ObjectIdentifier(originalCar)),
                                incarnation: generation, body: Self.shotMatrix(transform), matrices: pose.matrices,
                                visible: pose.visible, low: pose.low, high: pose.high, nominalTyres: originalCar.shotTyres))
                        }
                    }
                    if submitted, installedTrafficPopulation == nil, let traffic = context.traffic {
                        ambientTraffic.didPresent(traffic.identity.id, generation: traffic.generation)
                        if recordIsolatedDrawing { installedHostedTrafficDraws.insert("\(traffic.identity.id)/\(traffic.identity.model)") }
                    }
                    if submitted, recordIsolatedDrawing, installedTrafficPopulation != nil, let traffic = context.traffic {
                        let point = traffic.body.position
                        isolatedMovingTraffic.append(String(format: "%llu,%.3f,%.3f,%.3f,%u,%.3f,%.3f,%.3f",
                            traffic.generation, point.x, point.y, point.z, traffic.identity.model,
                            traffic.speed, traffic.velocity.x, traffic.velocity.y))
                        if traffic.police, traffic.flags & 2 != 0 {
                            isolatedRoadPursuit.append(String(format: "%llu,%u,%.3f,%.3f,%.3f,%.3f",
                                traffic.generation, traffic.identity.model, point.x, point.y, point.z, traffic.speed))
                        }
                        if traffic.speed > 0.5, installedTrafficTrace.isEmpty {
                            installedTrafficTrace = String(format: "%llu,%d,%.3f,%.3f", traffic.generation,
                                                           Int(traffic.identity.model), position.x, position.y)
                        }
                    }
                } catch { onStatus?("Original vehicle draw failed: " + error.localizedDescription) }
                encoder.setRenderPipelineState(pipeline)
                encoder.setDepthStencilState(depth)
                continue
            }
            var uniforms = Uniforms(viewProjection: matrix * transform,
                                    settings: SIMD4(Float(mesh?.atlas.width ?? 1), Float(mesh?.atlas.height ?? 1), night, 128))
            configureEnvironment(&uniforms)
            let opacity:Float = queued?.identity == "own" ? ownCameraVisibility.opacity:1
            uniforms.tintColor.w *= opacity
            encoder.setDepthStencilState(opacity<1 ? markerDepth:depth)
            let locomotion = queued?.ownFoot == true && name == pedModels[String(localSkin)] && !driving && actionTimeRemaining > 0 &&
                !swimming && health > 0 ? locomotionClip : nil
            let wire = clip.split(separator: "/")
            let loops: Bool? = wire.count >= 2 ? (wire.count < 3 || wire[2] == "l") : nil
            // The owned original/rider pose already supplies this occurrence.
            // Keep the legacy fallback lazy instead of calculating a second
            // complete hierarchy that will be discarded.
            let pose = queued?.pose ?? skeletalActors[name].flatMap { actor in skeletalLibrary.flatMap {
                actor.pose(clip: clip, elapsed: elapsed, library: $0,
                           locomotion: locomotion, locomotionElapsed: locomotionTime, looping: loops)
            } }
            if let queued,let pose,let actor=skeletalActors[name] {
                if let id=queued.identity,queued.shotSeat==nil,!queued.ownFoot {
                    let owner:LocalShotPersonFrame.Owner?,incarnation:UInt64?,key:LocalShotPersonKey?
                    if let target=queued.hostedNPC,
                       let npc=presentedAmbientPedestrians.first(where:{$0.id==target}),!npc.dead {
                        owner = .ambient(id:target,skin:npc.skin);incarnation=npc.bodyGeneration;key = .ambient(target)
                    } else if let player=presentedRemotePlayers.first(where:{$0.id==id}),player.life>0,
                       Self.remoteAppearanceIsFoot(code:player.code,ridingVehicleID:player.ridingVehicleID) {
                        owner = .player(id:id,skin:player.skin);incarnation=localShotPlayerOwners.generation(id);key = .player(id)
                    } else {owner=nil;incarnation=nil;key=nil}
                    if let owner,let incarnation,let key {
                        let spheres=shotSpheres(actor:actor,pose:pose,transform:transform)
                        if !spheres.isEmpty {nextShotPeople[key] = .init(owner:owner,model:name,actor:actor,
                            incarnation:incarnation,spheres:spheres)}
                    }
                }
                var seat=queued.shotSeat
                if let traffic=queued.trafficOccupant,!traffic.dead {
                    seat=("traffic:\(traffic.id):\(traffic.generation)","c\(traffic.id).\(traffic.seat)")
                }
                if let id = queued.offlineDriverVehicleID {
                    seat = ("vehicle:\(id)", "offline-driver/\(id)")
                }
                if let seat {
                    let spheres=shotSpheres(actor:actor,pose:pose,transform:transform)
                    let owner:LocalShotOccupantFrame.Owner?
                    if let traffic=queued.trafficOccupant {
                        owner = .traffic(id:traffic.id,generation:traffic.generation,seat:traffic.seat,skin:traffic.skin)
                    } else if let id = queued.offlineDriverVehicleID, let driver = installedTrafficDrivers[id] {
                        owner = .offlineDriver(vehicle: id, skin: driver.skin)
                    }else if let player=presentedRemotePlayers.first(where:{$0.id==seat.target}) {
                        owner = .player(id:player.id,skin:player.skin,car:player.ridingVehicleID ?? player.vehicleID,
                            seat:player.ridingSeat,driver:player.ridingVehicleID==nil)
                    }else{owner=nil}
                    if !spheres.isEmpty,let owner,let incarnation=localShotOccupantIncarnation(owner) {
                        let offlineVehicle: NativeLocalShots.OfflineVehicle?
                        switch owner {
                        case let .traffic(id, generation, index, _) where installedOffline && index == 0:
                            offlineVehicle = .traffic(id: id, generation: generation)
                        case let .offlineDriver(id, _):
                            offlineVehicle = .parked(id: id, incarnation: incarnation)
                        default:
                            offlineVehicle = nil
                        }
                        nextShotOccupants[seat.car,default:[]].append(.init(owner:owner,model:name,actor:actor,incarnation:incarnation,
                            hit:.init(id:seat.target,spheres:spheres,offlineVehicle:offlineVehicle)))
                    }
                }
            }
            var actorDrawSubmitted=false
            var heldModelLighting: NativeWorldEnvironment.ModelLighting? = nil
            if let customPed {
                guard let pose,let pipelines=localAvatar?.pipelines ?? fixedPlayer?.gpu.pipelines ?? legacyPedPipelines else{continue}
                var overrides=NativeRenderWareModel.DrawOverrides();overrides.tint.w=opacity
                if usesInstalledGameplay {
                    let pedestrianLighting=pedestrianModelLighting(identity:queued?.identity,position:position,fallback:modelLighting)
                    overrides.ambient = pedestrianLighting.ambient
                    overrides.diffuse = pedestrianLighting.diffuse
                    overrides.ambientColor = pedestrianLighting.ambientColor
                    overrides.lightDirection = pedestrianLighting.direction
                    let lighting=pointLightFrame?.lighting(at:position+SIMD3(0,0,1),interior:isInterior)
                        .applying(to:pedestrianLighting) ?? pedestrianLighting
                    overrides.ambient = lighting.ambient
                    overrides.diffuse = lighting.diffuse
                    overrides.extraLights = lighting.extraLights
                    heldModelLighting = lighting
                }
                do {for index in customPed.plan.model.draws.indices {
                    try customPed.encode(drawIndex:index,pose:pose,encoder:encoder,pipelines:pipelines,viewProjection:matrix,worldTransform:transform,overrides:overrides,environment:environment)
                    actorDrawSubmitted=true
                }
                    let downloadedSkin = legacyPedModels[name] === customPed
                    if actorDrawSubmitted, downloadedSkin, recordIsolatedDrawing,
                       let id = Int(name.dropFirst("samp-dl-".count)) {
                        legacyCustomSkinsEncoded.insert(id)
                    }
                    if actorDrawSubmitted, localAvatar != nil || (usesInstalledGameplay && downloadedSkin) {
                        if recordIsolatedDrawing,localAvatar != nil,let identity=queued?.identity,
                           identity.hasPrefix("trafficDriver/"),identity.contains("jacked") {
                            installedLastTrafficPull=identity
                        }
                        if recordIsolatedDrawing, let id = queued?.hostedNPC, let actor = localAvatar {
                            if let recoveryDraw,recoveryDraw.id==id {installedLastDriverRecovery=recoveryDraw.receipt}
                            installedHostedNPCDraws.insert("\(id)/\(actor.source.modelID)")
                        }
                        if recordIsolatedDrawing, let seat = queued?.trafficOccupant, let actor = localAvatar {
                            if installedOffline {
                                isolatedOfflineTrafficDriverDraws.insert("\(seat.generation)/\(actor.source.modelID)/road")
                            } else {
                                installedHostedSeatDraws.insert("\(seat.id)/\(seat.seat)/\(actor.source.modelID)")
                            }
                        }
                        if recordIsolatedDrawing, installedOffline, let identity = queued?.identity {
                            if identity.hasPrefix("offlineTrafficDriver/") {
                                isolatedOfflineTrafficDriverDraws.insert(String(identity.dropFirst("offlineTrafficDriver/".count)))
                                if let crawl = overturnedCrawlDraws[identity] { isolatedOfflineTrafficDriverDraws.insert(crawl) }
                            } else if identity.hasPrefix("offline-civilian/"), !isolatedEscapedTrafficDriver.isEmpty,
                                      isolatedEscapedTrafficDriver.split(separator: ",").dropFirst(2).first.map(String.init) == identity.split(separator: "/").last.map(String.init) {
                                isolatedOfflineTrafficDriverDraws.insert("escaped/\(identity)")
                            }
                        }
                        if queued?.ownFoot == true {
                            installedAvatarEncoded = true
                            if recordIsolatedDrawing, swimController.under, queued?.pose != nil, let frame = footAnimationFrame {
                                installedUnderwaterWeights = (
                                    frame.blends.last(where: { $0.clip == "swim/swim_glide" })?.weight ?? 0,
                                    frame.blends.last(where: { $0.clip == "swim/swim_under" })?.weight ?? 0
                                )
                            }
                            if recordIsolatedDrawing, swimming, let frame = footAnimationFrame,
                               let stroke = frame.blends.last(where: { $0.weight > 0.5 &&
                                   ($0.clip == "swim/swim_breast" || $0.clip == "swim/swim_crawl") }) {
                                installedLastSwimStroke = stroke.clip
                            }
                        }
                        else if queued?.seatedDriver == true { installedSeatedDriverEncoded = true }
                        else if queued?.seatedPassenger == true { installedSeatedPassengerEncoded = true }
                        else if let id=queued?.identity, id.hasPrefix("offline-civilian/") {
                            installedCiviliansEncoded += 1
                            if fleeingCivilianDraws.contains(id) { installedFleeingCiviliansEncoded += 1 }
                            if let hazard = civilianHazardDraws[id] { isolatedCivilianHazards.append(hazard) }
                            if let patrol = policeDraws[id] { isolatedPoliceDraws.append(patrol) }
                        }
                        else if queued?.identity != nil {
                            installedRemoteAvatarsEncoded += 1
                            if recordIsolatedDrawing,let id=queued?.identity,let seat=queued?.remoteSeat,let clip=driveByPoseClips[id] {
                                installedRemoteDriveByDraws.insert("\(id)/\(seat)/\(clip)")
                            }
                            if recordIsolatedDrawing, let seat = queued?.remoteSeat, let actor = localAvatar {
                                installedRemoteSeatDraws.insert("\(actor.source.modelID)/\(seat)")
                            }
                        }
                    }
                    if customPed === originalPed,let id=stockPedIDs[name],stockPedDrawn.insert(id).inserted {
                        stockPedLogger.info("Encoded original pedestrian \(name,privacy:.public) id \(id,privacy:.public)")
                    }
                }catch{onStatus?("CUSTOM CHARACTER DRAW FAILED: \(error)");continue}
            } else if let mesh {
            if let pose, let actor = skeletalActors[name], let skeletalPipeline {
                if let bound=pedAtlasGPU[name] {guard let selected=bound.native == nil ? pedAtlasSkeletalPipeline:pedNativeSkeletalPipeline else{continue};encoder.setRenderPipelineState(selected)}
                else{encoder.setRenderPipelineState(skeletalPipeline)}
                actor.bind(pose: pose, encoder: encoder)
            } else if let frames = actorAnimations[name]?.sample(clip: clip, elapsed: elapsed) {
                if let bound=pedAtlasGPU[name] {guard let selected=bound.native == nil ? pedAtlasAnimatedPipeline:pedNativeAnimatedPipeline else{continue};encoder.setRenderPipelineState(selected)}
                else{encoder.setRenderPipelineState(animatedPipeline)}
                encoder.setVertexBuffer(frames.0, offset: 0, index: 2)
                encoder.setVertexBuffer(frames.1, offset: 0, index: 3)
                var blend = frames.2
                encoder.setVertexBytes(&blend, length: MemoryLayout<Float>.stride, index: 4)
            } else {
                if let bound=pedAtlasGPU[name] {guard let selected=bound.native == nil ? pedAtlasPipeline:pedNativePipeline else{continue};encoder.setRenderPipelineState(selected)}
                else{encoder.setRenderPipelineState(pipeline)}
            }
            if let layout=pedAtlasGPU[name] {encoder.setFragmentBuffer(layout.layout,offset:0,index:2)}
            encoder.setVertexBuffer(mesh.vertices, offset: 0, index: 0)
            encoder.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
            encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
            let native=pedAtlasGPU[name]?.native
            func drawActorRange(count:Int,offset:Int)throws {
                guard count>=0,offset>=0,count<=mesh.indexCount,offset<=mesh.indexCount-count else{throw NativePedTextureArrays.Failure.indexBuffer}
                if let native {try native.encode(indices:mesh.indices,encoder:encoder,queue:queue,range:offset..<offset+count)}
                else{encoder.drawIndexedPrimitives(type:.triangle,indexCount:count,indexType:.uint32,indexBuffer:mesh.indices,indexBufferOffset:offset*4)}
                if count>0{actorDrawSubmitted=true}
            }
            do {
                if native==nil{encoder.setFragmentTexture(mesh.atlas,index:0)}
                if clip.isEmpty,let context=vehicleContext,let rig=vehicleRigs[name],vehicleRigMeshes[name] != nil {
                    let completeFrame=vehicleRigFrame(position:position,modelTransform:transform,rig:rig,context:context)
                    if let geometry=localShotMeshes[name],let box=cameraVehicleDefinitions[String(rig.document.id)]?.bounds.box,
                       box.min.count==3,box.max.count==3 {
                        if let (owner,key,target)=localShotVehicleTarget(context),let incarnation=localShotVehicleIncarnation(owner) {
                            var tyres=localShotTyreDefinitions[rig.document.id] ?? []
                            if let bike=rig.document.joints.bike,!bike.pedalled {
                                tyres=["front","rear"].enumerated().compactMap{index,name in
                                    guard let hub=bike.hubs[name],hub.at.count==3 else{return nil}
                                    return .init(index:index,center:SIMD3(hub.at[0],hub.at[1],hub.at[2]+bike.restDrop),radius:hub.radius)
                                }
                            }
                            let nominalTyres=tyres
                            let shotBody=Self.shotMatrix(transform)
                            tyres=tyres.map{tyre in
                                let center=shotBody*SIMD4(tyre.center,1)
                                return .init(index:tyre.index,center:SIMD3(center.x,center.y,center.z),radius:tyre.radius)
                            }
                            nextShotVehicles.append(.init(owner:owner,key:key,target:target,mesh:geometry,model:name,source:.prepared(ObjectIdentifier(rig)),incarnation:incarnation,body:shotBody,
                                matrices:completeFrame.matrices,visible:completeFrame.visible,
                                low:SIMD3(Double(box.min[0]),Double(box.min[1]),Double(box.min[2])),high:SIMD3(Double(box.max[0]),Double(box.max[1]),Double(box.max[2])),nominalTyres:nominalTyres,tyres:tyres))
                        }
                    }
                    // Keep opaque hulls in the normal actor phase. Transparent
                    // materials must wait until every opaque rider has drawn.
                    let frame=completeFrame.opaque
                    let nativeTextures=vehicleTextures[name]
                    if rig.document.version==3 {
                        guard nativeTextures != nil,let vehicleNativePipeline else{continue}
                        encoder.setRenderPipelineState(vehicleNativePipeline)
                    }else if rig.hasDynamicPaint {
                        guard let vehiclePaintPipeline else{onStatus?("VEHICLE PAINT SHADER IS UNAVAILABLE");continue}
                        encoder.setRenderPipelineState(vehiclePaintPipeline)
                    }else{encoder.setRenderPipelineState(vehiclePipeline ?? pipeline)}
                    let alphaPipeline=rig.document.version==3 ? vehicleNativePipeline:rig.hasDynamicPaint ? vehiclePaintPipeline:(vehiclePipeline ?? pipeline)
                    if let alphaPipeline {
                        for part in completeFrame.transparent {
                            var partUniforms=uniforms
                            partUniforms.viewProjection=matrix*transform*part.transform
                            transparentVehicleDraws.append(.init(mesh:mesh,part:part,uniforms:partUniforms,pipeline:alphaPipeline,
                                painted:rig.hasDynamicPaint,depth:NativeVehicleRig.projectedDepth(part.sortCenter,matrix:partUniforms.viewProjection),
                                bindTextures:nativeTextures.map{textures in { [weak self] encoder in
                                    guard let self else{return false}
                                    return self.bindVehicleTextures(textures,name:name,slot:part.texture,encoder:encoder)
                                }}))
                        }
                    }
                    var trafficDrawn=false
                    if let nativeTextures {
                        trafficDrawn=encodeNativeVehicle(frame:frame,textures:nativeTextures,name:name,mesh:mesh,uniforms:uniforms,matrix:matrix*transform,encoder:encoder)
                    }else{for part in frame.draws {
                        uniforms.viewProjection=matrix*transform*part.transform
                        var material=SIMD4<Float>(part.layerOverride,part.emissive ? 1:0,part.scorched ? 0.14:1,part.alphaTest)
                        encoder.setVertexBytes(&uniforms,length:MemoryLayout<Uniforms>.stride,index:1)
                        encoder.setFragmentBytes(&uniforms,length:MemoryLayout<Uniforms>.stride,index:1)
                        encoder.setFragmentBytes(&material,length:MemoryLayout<SIMD4<Float>>.stride,index:2)
                        if rig.hasDynamicPaint {
                            var paint=part.paint
                            encoder.setFragmentBytes(&paint,length:MemoryLayout<SIMD4<Float>>.stride,index:3)
                        }
                        encoder.drawIndexedPrimitives(type:.triangle,indexCount:part.count,indexType:.uint32,indexBuffer:mesh.indices,indexBufferOffset:part.start*4)
                    }}
                    if nativeTextures==nil{trafficDrawn = !frame.draws.isEmpty}
                    if trafficDrawn,let traffic=context.traffic{
                        ambientTraffic.didPresent(traffic.identity.id,generation:traffic.generation)
                        #if DEBUG
                        let key="\(traffic.identity.id):\(traffic.generation)"
                        if trafficVehicleDrawn.count<64,trafficVehicleDrawn.insert(key).inserted {
                            stockPedLogger.info("Submitted traffic vehicle id \(traffic.identity.id,privacy:.public) generation \(traffic.generation,privacy:.public) model \(name,privacy:.public) rig \(rig.document.version,privacy:.public)")
                        }
                        #endif
                    }
                    if let vehicleMaskPipeline {
                        encoder.setRenderPipelineState(vehicleMaskPipeline)
                        for (node,mask) in vehicleWaterMasks[name] ?? [] {
                            let m=frame.matrices[node],local=simd_float4x4(columns:(SIMD4<Float>(m[0]),SIMD4<Float>(m[1]),SIMD4<Float>(m[2]),SIMD4<Float>(m[3])))
                            draw(mesh:mask,cellSize:128,matrix:matrix*transform*local,encoder:encoder)
                        }
                    }
                } else if clip.isEmpty, let parts = actorParts[name], !parts.isEmpty {
                    let speed=vehicleContext?.own?.speed ?? 0
                    for part in parts {
                        let pivot = SIMD3<Float>(part.pivot[0], part.pivot[1], part.pivot[2])
                        var local = matrix_identity_float4x4
                        if let wheel = part.wheel {
                            let index = wheel.contains("lf_") ? 0 : wheel.contains("lb_") || wheel.contains("lr_") ? 1 : wheel.contains("rf_") ? 2 : 3
                            let state=Self.legacyVehicleWheel(index:index,front:wheel.contains("f_dummy"),context:vehicleContext,time:Float(ProcessInfo.processInfo.systemUptime))
                            local = Self.translation(SIMD3(0,0,state.offset)) * Self.translation(pivot) *
                                Self.rotationZ(state.turn) * Self.rotationX(state.spin) * Self.translation(-pivot)
                        } else if part.name.hasPrefix("static_prop") && speed != 0 {
                            local = Self.translation(pivot) * Self.rotationY(Float(ProcessInfo.processInfo.systemUptime) * 35) * Self.translation(-pivot)
                        } else if part.name.hasPrefix("static_rotor") && speed != 0 {
                            local = Self.translation(pivot) * Self.rotationZ(Float(ProcessInfo.processInfo.systemUptime) * 35) * Self.translation(-pivot)
                        }
                        uniforms.viewProjection = matrix * transform * local
                        encoder.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
                        try drawActorRange(count:part.count,offset:part.start)
                    }
                } else {
                    try drawActorRange(count:mesh.indexCount,offset:0)
                }
            }catch{
                clearPedAtlas(name);actorRetryAfter[name]=Date().addingTimeInterval(2)
                pedAtlasError(name,"NATIVE PED TEXTURE DRAW FAILED: \(name)");continue
            }
            }
#if DEBUG
            if actorDrawSubmitted,queued?.ownFoot==true,originalFoot,let pose,let actor=skeletalActors[name] {
                recordOwnFootContact(model:name,actor:customPed?.actor ?? actor,pose:pose,transform:transform,at:riderTime)
            }
#endif
            if actorDrawSubmitted, let queued, !queued.seatedDriver, !queued.seatedPassenger,
               queued.remoteSeat == nil, queued.trafficOccupant == nil, queued.offlineDriverVehicleID == nil,
               let pose, let actor = customPed?.actor ?? skeletalActors[name], let root = actor.transform(bone: 0, in: pose) {
                let world = transform*root.columns.3
                if let shadow = pedestrianGroundShadow(uploaded: customPed, actor: actor, pose: pose,
                    transform: transform, root: SIMD3(world.x,world.y,world.z), own: queued.ownFoot,
                    eye: eye, delta: riderDelta) { simpleShadowCasters.append(shadow) }
            }
            if actorDrawSubmitted,queued?.actorFire==true,
               let origin=NativeOriginalWorldEffects.actorFireOrigin(atFeet:position,lowered:queued?.actorFireLowered==true) {
                particleEffects?.burst("fire",at:origin,delta:particleDrawDelta)
            }
            if actorDrawSubmitted,let occupant=queued?.trafficOccupant,let actor=skeletalActors[name] {
                let kind=customPed==nil ? "converted":customPed === originalPed ? "stock":fixedPlayer != nil ? "fixed-cj":"custom"
                recordTrafficOccupantDraw(occupant,model:name,kind:kind,asset:ObjectIdentifier(actor))
            }
            if actorDrawSubmitted,let receipt=queued?.trafficArrival {
                let key=NativeTrafficRiderHandoff.Destination(id:receipt.id,generation:receipt.generation)
                if trafficPedestrianArrivals[key]?.serial==receipt.serial,trafficPedestrianArrivals[key]?.shown==false {
                    trafficPedestrianArrivals[key]?.shown=true
                    stockPedLogger.info("Submitted fallen traffic rider as NPC id \(receipt.id,privacy:.public) generation \(receipt.generation,privacy:.public) serial \(receipt.serial,privacy:.public)")
                }
            }
            let heldWeapon = NativeWeaponAttachment.selectedWeapon(weapon,swimming:false,
                jetpackFlying:queued?.identity == "own" && personalFlight.flying,
                armWeapon:footWeaponDefinitions[weapon]?.flags?["arm"] == true)
            let heldSkill = queued?.ownFoot == true ? footWeaponDefinitions[heldWeapon]?.skill : queued?.weaponSkill
            let heldMuzzle = weaponMuzzleCatalog?.definition(weapon:heldWeapon,skill:heldSkill)
            if let identity=queued?.identity{weaponFlashes.select(identity:identity,weapon:heldWeapon,model:name)}
            let rightHand:simd_float4x4?
            if let pose,let actor=skeletalActors[name] {
                rightHand=actor.transform(bone:NativeWeaponAttachment.rightHandBone,in:pose)
            } else {rightHand=actorAttachments[name]?.frame(clip:clip,elapsed:elapsed)}
            let spine = pose.flatMap { p in skeletalActors[name]?.transform(bone:NativeWeaponAttachment.parachuteBone,in:p) }
            if let section = installedSection, section.heldWeapons[heldWeapon] != nil,
               let attachment = NativeWeaponAttachment.transform(weapon:heldWeapon,rightHand:rightHand,spine:spine) {
                do {
                    if try section.encodeHeldWeapon(heldWeapon, encoder: encoder, matrix: matrix,
                                                    transform: transform * attachment, opacity: opacity,
                                                    barrel: queued?.ownFoot == true ? minigunBarrel :
                                                        queued?.identity.flatMap { remoteFootAnimations[$0]?.1.minigunBarrel },
                                                    lighting: heldModelLighting, environment: environment) {
                        installedHeldWeaponsEncoded.insert(heldWeapon)
                    }
                    if let identity = queued?.identity,
                       weaponFlashes.visible(identity: identity, weapon: heldWeapon, left: false, at: weaponFlashTime) {
                        try section.encodeWeaponFlash(heldWeapon, encoder: encoder, matrix: matrix,
                            transform: transform * attachment, opacity: opacity)
                    }
                    if heldMuzzle?.twin == true, queued?.seatedDriver != true, let pose,
                       let actor = skeletalActors[name], let left = actor.transform(bone:34,in:pose) {
                        try section.encodeHeldWeapon(heldWeapon, encoder: encoder, matrix: matrix,
                            transform: transform * left * NativeWeaponMuzzle.attachment(left:true), opacity: opacity,
                            lighting: heldModelLighting, environment: environment)
                        if let identity = queued?.identity,
                           weaponFlashes.visible(identity: identity, weapon: heldWeapon, left: true, at: weaponFlashTime) {
                            try section.encodeWeaponFlash(heldWeapon, encoder: encoder, matrix: matrix,
                                transform: transform * left * NativeWeaponMuzzle.attachment(left:true), opacity: opacity)
                        }
                    }
                } catch { onStatus?("Original held weapon draw failed: " + error.localizedDescription) }
                encoder.setRenderPipelineState(pipeline)
                encoder.setDepthStencilState(depth)
            } else if let weaponName = weaponModels[String(heldWeapon)], heldWeapon > 0,
               let pistol = actorMeshes[weaponName],
               let attachment = NativeWeaponAttachment.transform(weapon:heldWeapon,rightHand:rightHand,spine:spine) {
                encoder.setRenderPipelineState(pipeline)
                draw(mesh: pistol, cellSize: 128, matrix: matrix * transform * attachment,
                     encoder: encoder,tint:SIMD4(1,1,1,opacity))
                drawWeaponFlash(name:weaponName,identity:queued?.identity,weapon:heldWeapon,left:false,
                    transform:transform*attachment,matrix:matrix,encoder:encoder)
                if heldMuzzle?.twin == true,let pose,
                   let actor=skeletalActors[name],let left=actor.transform(bone:34,in:pose) {
                    draw(mesh:pistol,cellSize:128,matrix:matrix*transform*left*NativeWeaponMuzzle.attachment(left:true),
                        encoder:encoder,tint:SIMD4(1,1,1,opacity))
                    drawWeaponFlash(name:weaponName,identity:queued?.identity,weapon:heldWeapon,left:true,
                        transform:transform*left*NativeWeaponMuzzle.attachment(left:true),matrix:matrix,encoder:encoder)
                }
            } else if let weaponName = weaponModels[String(heldWeapon)], heldWeapon > 0 {
                loadActor(weaponName)
            }
            if let queued,queued.flight != nil || !queued.canopySamples.isEmpty,
               let identity=queued.identity,let pose,let actor=skeletalActors[name] {
                drawFlightAttachments(queued.flight ?? .init(),identity:identity,actor:actor,pose:pose,transform:transform,matrix:matrix,encoder:encoder,opacity:opacity,canopySamples:queued.canopySamples,lighting:heldModelLighting,environment:environment)
            }
            encoder.setDepthStencilState(depth)
        }
        for index in nextShotVehicles.indices {nextShotVehicles[index].occupants=nextShotOccupants[nextShotVehicles[index].key] ?? []}
        localShotVehicles=nextShotVehicles;localShotPeople=nextShotPeople;localShotVehicleSource=fixedCJSourceIdentity()
        if deferredVehicleSurfaces != nil {deferredVehicleSurfaces=transparentVehicleDraws}
        else{encodeTransparentVehicles(transparentVehicleDraws,encoder:encoder)}
        let visible = Set(modelInstances.map { $0.0 } + modelInstances.compactMap { weaponModels[String($0.6)] })
        for name in Array(pedAtlasLoads.keys) where !visible.contains(name) && !pedAtlasDemand.contains(name) {
            pedAtlasLoads.removeValue(forKey:name)?.request?.cancel();pedAtlasAdmission.removeValue(forKey:name)
        }
        if actorMeshes.count > 32 {
            actorMeshes = actorMeshes.filter { visible.contains($0.key) }
            actorAnimations = actorAnimations.filter { visible.contains($0.key) }
            skeletalActors = skeletalActors.filter { visible.contains($0.key) || legacyPedModels[$0.key] != nil || ($0.key=="null" && fixedCJ?.ready != nil) }
            actorAttachments = actorAttachments.filter { visible.contains($0.key) }
            actorParts = actorParts.filter { visible.contains($0.key) }
            pedAtlasGPU=pedAtlasGPU.filter{visible.contains($0.key)}
            vehicleRigs=vehicleRigs.filter{visible.contains($0.key)}
            vehicleRigMeshes=vehicleRigMeshes.filter{visible.contains($0.key)}
            localShotMeshes=localShotMeshes.filter{visible.contains($0.key)}
            vehicleTextures=vehicleTextures.filter{visible.contains($0.key)}
            vehicleWaterMasks=vehicleWaterMasks.filter{visible.contains($0.key)}
        }
    }

    private func installOriginalParticles(_ assets: NativeOriginalParticleResources.Assets?) {
        particleAssetEpoch &+= 1
        particleLoading = false; particleEffects = nil; particleRenderer = nil
        simpleShadowRenderer = nil
        animatedShadowRenderer = nil
        if let library = device.makeDefaultLibrary() {
            simpleShadowRenderer = NativeSimpleShadowRenderer(device: device, library: library, sources: assets?.shadowTextures ?? [:])
            animatedShadowRenderer = NativeAnimatedShadowRenderer(device: device, queue: queue, library: library)
        }
        guard let assets else { return }
        do {
            let metadata = try assets.textures.encodedMetadata()
            guard let library = device.makeDefaultLibrary(),
                  let renderer = NativeParticleRenderer(device: device, queue: queue, library: library, metadata: metadata),
                  assets.textures.pixels.enumerated().allSatisfy({ renderer.install(sheet: $0.offset, data: $0.element) }),
                  renderer.ready else { throw NativeOriginalParticleResources.Failure.invalid }
            let effects = try NativeParticleEffects(data: assets.runtimeDefinitions, textures: Set(renderer.document.sprites.keys))
            effects.water = { [weak self] point in
                self?.worldWater?.height(x: Float(point.x), y: Float(point.y), z: Float(point.z)).map(Double.init)
            }
            particleRenderer = renderer; particleEffects = effects
        } catch { onStatus?("Original particle installation failed: " + error.localizedDescription) }
    }

    private func pedestrianGroundShadow(uploaded: NativeRenderWarePedModel.Uploaded?, actor: NativeSkeletalActor,
        pose: NativeSkeletalActor.Pose, transform: simd_float4x4, root: SIMD3<Float>, own: Bool,
        eye: SIMD3<Float>, delta: Double) -> NativeSimpleShadows.Footprint? {
        let sun = atmosphereSnapshot?.sunDirection ?? SIMD3(0,-1,0), strength = conditions?.shadowStrength ?? 0
        if own, let uploaded, let frame = actor.sourceFrame(in: pose), let mask = animatedShadowRenderer,
           let output = mask.encode(.init(identity: ObjectIdentifier(actor),skin: actor.skinVertices,
            indices: uploaded.resources.geometries[0].indices,indexCount: uploaded.plan.model.geometries[0].indices.count,
            palette: pose.palette,world: transform,sourceFrame: frame,sphere: uploaded.shadowSphere,
            root: root,sun: sun,camera: eye,strength: strength),delta: delta),
           simpleShadowRenderer?.installAnimated(output.texture) == true {
            installedAnimatedShadowEncoded = mask.submittedIndices > 0
            return output.footprint
        }
        return NativeSimpleShadows.pedestrian(at: root,sun: sun,camera: eye,strength: strength)
    }

    private func drawGroundShadows(eye: SIMD3<Float>, matrix: simd_float4x4, encoder: MTLRenderCommandEncoder) {
        installedGroundShadowTriangles = 0
        guard let renderer = simpleShadowRenderer, let ground = installedSectionCollision?.owner,
              !simpleShadowCasters.isEmpty else { return }
        var batches: [String:[NativeSimpleShadows.Vertex]] = [:], remaining = 49_152
        let casters = simpleShadowCasters.sorted {
            simd_length_squared($0.center-eye) < simd_length_squared($1.center-eye)
        }.prefix(48)
        for caster in casters where renderer.textureNames.contains(caster.texture) {
            let bounds = caster.bounds
            var receivers = ground.shadowTriangles(minimum: bounds.minimum, maximum: bounds.maximum)
            if let objects = legacyCollisionWorld {
                receivers += objects.shadowTriangles(minimum: bounds.minimum, maximum: bounds.maximum, limit: 256)
            }
            for triangle in receivers {
                let vertices = NativeSimpleShadows.project(caster, a: triangle.a, b: triangle.b, c: triangle.c,
                                                           lighting: triangle.lighting, night: night)
                guard vertices.count <= remaining else { continue }
                batches[caster.texture,default: []].append(contentsOf: vertices); remaining -= vertices.count
            }
        }
        renderer.encode(batches, matrix: matrix, encoder: encoder)
        installedGroundShadowTriangles = renderer.triangles
        encoder.setRenderPipelineState(pipeline); encoder.setDepthStencilState(depth)
    }

    private func loadParticleEffects() {
        guard installedSection == nil, !particleLoading,particleRenderer==nil,let server else{return}
        particleLoading=true
        let epoch = particleAssetEpoch
        let group=DispatchGroup(),lock=NSLock();var metadata:Data?,definitions:Data?
        for (name,url) in [("metadata",server.path("game/native/effects/fx-textures.json")),("definitions",server.path("game/world/fx.json"))] {
            group.enter();NativeResourceTransport.dataTask(with:url){data,response,_ in
                lock.lock();if (response as? HTTPURLResponse)?.statusCode==200{if name=="metadata"{metadata=data}else{definitions=data}};lock.unlock();group.leave()
            }.resume()
        }
        group.notify(queue:.main){[weak self] in
            guard let self, self.particleAssetEpoch == epoch, self.installedSection == nil else { return }
            guard let metadata,let definitions,let library=self.device.makeDefaultLibrary(),
                  let renderer=NativeParticleRenderer(device:self.device,queue:self.queue,library:library,metadata:metadata),
                  let effects=try? NativeParticleEffects(data:definitions,textures:Set(renderer.document.sprites.keys)) else{self.particleLoading=false;return}
            effects.water={[weak self] point in self?.worldWater?.height(x:Float(point.x),y:Float(point.y),z:Float(point.z)).map(Double.init)}
            let loaded=DispatchGroup()
            for(index,sheet)in renderer.document.sheets.enumerated() {
                guard !sheet.file.isEmpty,sheet.file.count<64,sheet.file.utf8.allSatisfy({(48...57).contains($0)||(65...90).contains($0)||(97...122).contains($0)||[45,46,95].contains($0)}) else{continue}
                loaded.enter();NativeResourceTransport.dataTask(with:server.path("game/native/effects/"+sheet.file)){data,response,_ in
                    DispatchQueue.main.async {
                        if (response as? HTTPURLResponse)?.statusCode==200,let data{_ = renderer.install(sheet:index,data:data)}
                        loaded.leave()
                    }
                }.resume()
            }
            loaded.notify(queue:.main){[weak self] in
                guard let self, self.particleAssetEpoch == epoch, self.installedSection == nil else { return }
                self.particleLoading=false
                if renderer.ready{self.particleRenderer=renderer;self.particleEffects=effects}
            }
        }
    }

    private func loadFlightAssets() {
        guard !flightAssetLoading,let server else{return}
        flightAssetLoading=true
        let group=DispatchGroup(),lock=NSLock()
        var files:[String:Data]=[:]
        for name in ["parachute.bin","parachute.png","parachute.skel.bin","jetpack.bin","jetpack.png","jetpack.flight.json"] {
            group.enter()
            NativeResourceTransport.dataTask(with:server.path("game/native/models/"+name)){data,response,_ in
                lock.lock();if (response as? HTTPURLResponse)?.statusCode==200,let data{files[name]=data};lock.unlock();group.leave()
            }.resume()
        }
        group.notify(queue:.main){[weak self] in
            guard let self else{return};self.flightAssetLoading=false
            func mesh(_ name:String)->Mesh? {
                guard let bytes=files[name+".bin"],let pixels=files[name+".png"],let world=try? WorldBinary(data:bytes),
                      let atlas=try? self.textureLoader.newTexture(data:pixels,options:[.SRGB:false]),
                      let vertices=self.device.makeBuffer(bytes:world.vertices,length:world.vertices.count*MemoryLayout<NativeVertex>.stride),
                      let indices=self.device.makeBuffer(bytes:world.indices,length:world.indices.count*4) else{return nil}
                return Mesh(vertices:vertices,indices:indices,indexCount:world.indices.count,atlas:atlas)
            }
            if let model=mesh("parachute"),let bytes=files["parachute.skel.bin"] {
                self.flightCanopyActor=NativeSkeletalActor(data:bytes,vertexCount:model.vertices.length/MemoryLayout<NativeVertex>.stride,device:self.device,allowAccessory:true)
                if self.flightCanopyActor != nil {self.flightCanopyMesh=model}
            }
            if let model=mesh("jetpack"),let bytes=files["jetpack.flight.json"],let document=try? JSONDecoder().decode(NativeFlightAssets.self,from:bytes),document.draws.allSatisfy({$0.node>=0 && $0.node<document.nodes.count && $0.start>=0 && $0.count>=0 && $0.start+$0.count<=model.indexCount}) {
                self.flightJetMesh=model;self.flightJetAssets=document
            }
        }
    }

    private func drawFlightAttachments(_ flight:NativeFlightAnimation.Frame,identity:String,actor:NativeSkeletalActor,pose:NativeSkeletalActor.Pose,
                                       transform:simd_float4x4,matrix:simd_float4x4,encoder:MTLRenderCommandEncoder,opacity:Float=1,canopySamples:[NativeFlightAnimation.Canopy?] = [],
                                       lighting:NativeWorldEnvironment.ModelLighting? = nil,
                                       environment:NativeRenderWareModel.Environment = .init()) {
        if installedSection == nil && (flightCanopyMesh == nil || flightJetMesh == nil) { loadFlightAssets() }
        let installedCanopy = installedSection?.flightCanopy
        let canopyActor = installedCanopy?.actor ?? flightCanopyActor
        let targets=canopySamples.isEmpty ? [flight.canopy]:canopySamples
        for target in targets {
            if let canopy = target, let accessory = canopyActor, let library = skeletalLibrary {
                flightCanopyPoses[identity]=accessory.canopyPose(clip:canopy.clip,time:canopy.time,easing:canopy.easing,pitch:canopy.pitch,roll:canopy.roll,library:library,previous:flightCanopyPoses[identity])
                if canopy.landed && flightCanopyLanded[identity]==nil {flightCanopyLanded[identity]=transform}
                if !canopy.landed {flightCanopyLanded[identity]=nil}
            } else {flightCanopyLanded[identity]=nil}
        }
        if let canopy = flight.canopy, canopy.visible, let posed = flightCanopyPoses[identity] {
            let parent=canopy.landed ? flightCanopyLanded[identity] ?? transform:transform
            var scale=matrix_identity_float4x4;scale.columns.0.x=Float(canopy.scale);scale.columns.1.y=Float(canopy.scale);scale.columns.2.z=Float(canopy.scale)
            let tint = SIMD4<Float>(1, 1, 1, canopy.landed ? 1 : opacity)
            if let installedCanopy, let pipelines = installedWalkAvatar?.pipelines {
                let placement = parent * scale
                do {
                    for draw in installedCanopy.plan.model.draws.indices {
                        try installedCanopy.encode(drawIndex: draw, pose: posed, encoder: encoder, pipelines: pipelines,
                                                   viewProjection: matrix, worldTransform: placement,
                                                   overrides: .init(tint: tint))
                    }
                } catch { onStatus?("Original parachute draw failed: " + error.localizedDescription) }
            } else if let mesh = flightCanopyMesh, let accessory = flightCanopyActor, let skeletalPipeline {
                encoder.setRenderPipelineState(skeletalPipeline);accessory.bind(pose:posed,encoder:encoder)
                draw(mesh:mesh,cellSize:128,matrix:matrix*parent*scale,encoder:encoder,tint:tint)
            }
        }
        func emitExhaust(_ nozzle: simd_float4x4) {
            guard let jet = flight.jet, jet.visible, let effects = particleEffects else { return }
            let axis = -SIMD3<Double>(SIMD3(nozzle.columns.2.x, nozzle.columns.2.y, nozzle.columns.2.z))
            let length = simd_length(axis)
            guard length.isFinite, length > 0 else { return }
            let direction = axis / length
            let origin = SIMD3<Double>(SIMD3(nozzle.columns.3.x, nozzle.columns.3.y, nozzle.columns.3.z)) + direction * 0.15
            effects.burst("jetpack", at: origin, delta: particleDrawDelta,
                options: .init(time: jet.thrust, velocity: flight.velocity, scale: 0.6,
                               turn: simd_quatd(from: SIMD3(0,0,-1), to: direction)))
        }
        if let jet = flight.jet, let spine = actor.transform(bone: 3, in: pose), let section = installedSection {
            do {
                if try section.encodeJetpack(jet, encoder: encoder, matrix: matrix, transform: transform * spine, opacity: opacity,
                                             lighting: lighting, environment: environment, exhaust: emitExhaust) {
                    flightAudioVoices.append(.init(id: identity, sound: jet.sound,
                        position: SIMD3(transform.columns.3.x, transform.columns.3.y, transform.columns.3.z), thrust: Float(jet.thrust)))
                }
            } catch { onStatus?("Original jetpack draw failed: " + error.localizedDescription) }
        } else if let jet=flight.jet,let mesh=flightJetMesh,let document=flightJetAssets,let spine=actor.transform(bone:3,in:pose) {
            flightAudioVoices.append(.init(id:identity,sound:jet.sound,position:SIMD3(transform.columns.3.x,transform.columns.3.y,transform.columns.3.z),thrust:Float(jet.thrust)))
            let matrices=document.jetPose(jet)
            guard matrices.count==document.nodes.count else{return}
            NativeFlightAssets.forEachNozzle(nodes: document.nodes, poses: matrices, parent: transform * spine, emitExhaust)
            encoder.setRenderPipelineState(pipeline)
            var uniforms=Uniforms(viewProjection:matrix*transform*spine,settings:SIMD4(Float(mesh.atlas.width),Float(mesh.atlas.height),night,128));configureEnvironment(&uniforms)
            uniforms.tintColor.w *= opacity
            encoder.setVertexBuffer(mesh.vertices,offset:0,index:0);encoder.setFragmentTexture(mesh.atlas,index:0)
            for part in document.draws where part.visible && part.count>0 {
                uniforms.viewProjection=matrix*transform*spine*matrices[part.node]
                encoder.setVertexBytes(&uniforms,length:MemoryLayout<Uniforms>.stride,index:1);encoder.setFragmentBytes(&uniforms,length:MemoryLayout<Uniforms>.stride,index:1)
                encoder.drawIndexedPrimitives(type:.triangle,indexCount:part.count,indexType:.uint32,indexBuffer:mesh.indices,indexBufferOffset:part.start*4)
            }
        }
    }

    private func remoteSteeringPose(_ player: RemotePlayer, at time: Double) -> Double {
        guard let sample = player.legacySteering else { return Double(player.steer) }
        let axis = NativeSAMPProtocol.SteeringSample(start:sample.start,target:sample.target,changedAt:sample.changedAt).value(at:time)
        let model = String(player.code.prefix { $0 != "." })
        return groundVehicle?.stockSteeringPose(model: model, axis: axis, forwardSpeed: player.speed) ?? 0
    }

    private func vehicleRigFrame(position:SIMD3<Float>,modelTransform:simd_float4x4,rig:NativeVehicleRig,context:VehicleDrawContext)->NativeVehicleRig.Frame {
        let now=ProcessInfo.processInfo.systemUptime
        let player=context.player,parked=context.parked,own=context.own,token=context.token
        let delta=min(0.1,max(0,now-(vehicleRigTimes[token] ?? now)));vehicleRigTimes[token]=now
        var input=own?.input ?? NativeVehicleRig.Input()
        input.appearanceCode=context.appearanceCode
        if own==nil {
            let speed=context.traffic?.speed ?? Double(context.isCarriage ? context.carriageSpeed:player?.speed ?? 0)
            input.steering=context.traffic?.body.steering ?? player.map { remoteSteeringPose($0, at: now) } ?? 0
            var spins=vehicleRigSpins[token] ?? .zero
            let front=rig.document.joints.bike?.hubs["front"]?.radius ?? 0.36
            let rear=rig.document.joints.bike?.hubs["rear"]?.radius ?? 0.36
            spins -= SIMD2(speed*delta/front,speed*delta/rear);vehicleRigSpins[token]=spins
            input.frontSpin=spins.x;input.rearSpin=spins.y
            if let traffic=context.traffic {
                input.frontSpin=traffic.body.wheelPhase*0.36/front
                input.rearSpin=traffic.body.wheelPhase*0.36/rear
            }
            if context.traffic != nil {
                // Compact pose calls omit rotor options. Applicable geometry
                // uses the original helper's heli/other defaults.
                input.rotor=rig.document.kind=="heli" ? 0.22:0.18
            }else if player != nil {
                if rig.document.kind=="heli" {input.rotor=0.22}
                else if rig.document.kind=="plane" {input.rotor=0.18}
            }
            if let player,let bike=remoteBikeFrames[player.id] {input.lean=bike.lean;input.crank=bike.crank}
            if let kit=player?.kit {
                if rig.document.joints.working != nil, let work = kit.first {
                    // The working-vehicle packet starts with its normalized implement position.
                    // Older peers placed the same value in the extended channel.
                    input.work = Double(work == 0 && kit.indices.contains(5) ? kit[5] : work) * 1000
                }
                if kit.indices.contains(5),rig.document.joints.working == nil,rig.document.id != 520,((groundVehicle?.handlingFlags(String(rig.document.id)) ?? 0)&64) != 0 {input.rearSteering=Double(kit[5])}
            }
            if let frame=context.parkedPhysical {
                input.work=frame.work
                input.rotor=frame.rotor;input.gearUp=frame.gearUp
                input.frontSpin=frame.frontSpin;input.rearSpin=frame.rearSpin
                vehicleRigSpins[token]=SIMD2(frame.frontSpin,frame.rearSpin)
                if frame.dynamic {
                    input.offsets=frame.offsets
                }
            }
            if let kit = player?.kit ?? parked?.flightKit {
                if kit.indices.contains(5), rig.document.id == 520 { input.nozzle = Double(kit[5]) * 5000 }
                if kit.indices.contains(6) { input.gearUp = kit[6] != 0 }
            }
            let text=player?.vehicleDamage ?? parked?.damage ?? ""
            if let decoded=NativeVehicleDamage.decode(text) {
                input.looks=decoded.looks;input.tyres=decoded.wheels;input.brokenLights=decoded.lights
                let model=String(rig.document.id)
                let damage=NativeVehicleDamage(mass:1000,flags:groundVehicle?.modelFlags(model) ?? 0,model:rig.document.id)
                input.doorAngles=damage.doors.indices.map{decoded.open[$0] ? damage.doors[$0].open:damage.doors[$0].closed}
                input.doorAxes=damage.doors.map(\.axis)
            }
            input.scorched=context.scorched
            if let traffic=context.traffic {
                input.lights=NativeAmbientTrafficPresentation.mainLamps(hour:Double(gameHour),id:traffic.identity.id,weatherShare:Double(roadWetness))
                input.braking=traffic.braking
            }else{input.lights=(player?.lights ?? false) && !input.scorched}
            // Existing physical suspension, including working/hydraulic owners,
            // takes priority. Remote projection changes wheel locals only.
            if input.offsets.isEmpty, !context.isCarriage, simd_distance(position,camera)<120,
               let configuration=remoteSuspensionConfigurations[rig.document.id],
               let projected=NativeRemoteSuspension.sample(configuration,model:modelTransform,tyres:input.tyres,query:{remoteSuspensionContact($0)}) {
                input.offsets=projected.offsets
            }
        }
        if let id=context.heldDoorID, let vehicle=remoteVehicles.first(where: { $0.id == id }),
           vehicle.legacyLights != nil || vehicle.legacyAlarm == true || vehicle.legacyDoors?.contains(where: { $0 != nil }) == true {
            let doors = NativeVehicleDamage(mass:1000,flags:groundVehicle?.modelFlags(String(rig.document.id)) ?? 0,model:rig.document.id).doors
            let lamps=NativeVehicleAlarmController.lights(alarm:vehicle.legacyAlarm,health:vehicle.health,
                milliseconds:ProcessInfo.processInfo.systemUptime*1000) ?? vehicle.legacyLights
            input.applyServerControls(lights:lamps,doors:vehicle.legacyDoors ?? [],
                                      limits:doors.map { ($0.closed,$0.open,$0.axis) })
        }
        if let heldID=context.heldDoorID,let held=riderDoorHolds[heldID] {
            let doors=own != nil ? own?.doors:NativeVehicleDamage(mass:1000,flags:groundVehicle?.modelFlags(String(rig.document.id)) ?? 0,model:rig.document.id).doors
            if let doors {
                // An undamaged parked car can receive its first open angle from
                // passenger playback before it has any damage state of its own.
                if input.doorAngles.isEmpty { input.doorAngles = doors.map(\.closed); input.doorAxes = doors.map(\.axis) }
                for(part,fraction)in held where doors.indices.contains(part) && input.doorAngles.indices.contains(part){input.doorAngles[part]=doors[part].open*fraction}
            }
        }
        var state=vehicleRigStates[token] ?? .init()
        let frame=rig.pose(input,state:&state,delta:delta);vehicleRigStates[token]=state
        emitVehicleThermalEffects(rig:rig,context:context,transform:modelTransform,delta:delta,now:now)
        if vehicleRigTimes.count>128 {
            vehicleRigTimes=vehicleRigTimes.filter{now-$0.value<30}
            vehicleRigStates=vehicleRigStates.filter{vehicleRigTimes[$0.key] != nil}
            vehicleRigSpins=vehicleRigSpins.filter{vehicleRigTimes[$0.key] != nil}
            vehicleThermalStates=vehicleThermalStates.filter{vehicleRigTimes[$0.key] != nil}
            vehicleThermalHot=vehicleThermalHot.filter{now-$0.value.time<0.2}
        }
        return frame
    }

    private func emitVehicleThermalEffects(rig:NativeVehicleRig,context:VehicleDrawContext,
                                           transform:simd_float4x4,delta:Double,now:Double) {
        guard let effects=particleEffects,!context.isCarriage else{return}
        let health:Double,burning:Bool,velocity:SIMD3<Double>
        switch context.source {
        case .own:
            guard let owner=groundVehicle,owner.active,let damage=owner.damageController?.state else{return}
            health=damage.health;burning=damage.burning;velocity=SIMD3<Double>(owner.nativeLinearVelocity)
        case .parked(let vehicle,_):
            let physical=groundVehicle?.otherVehicle(vehicle.id)
            health=Double(physical?.health ?? vehicle.health)
            burning=physical?.burning ?? (health>0 && health<250)
            velocity=physical.map{SIMD3<Double>($0.velocity)} ?? .zero
        case .remote(let player):
            health=Double(player.vehicleHealth);burning=health>0 && health<250
            velocity=SIMD3<Double>(player.velocity)
        case .traffic(let traffic):
            guard simd_distance(SIMD3<Double>(camera),traffic.body.position)<80 else{return}
            // Road traffic's source presentation requests overheat only. An
            // authoritative registered/dynamic handoff owns subsequent fire.
            health=traffic.health;burning=false
            velocity=traffic.velocity
        case .carriage:return
        }
        let model=simd_double4x4(columns:(SIMD4<Double>(transform.columns.0),SIMD4<Double>(transform.columns.1),
            SIMD4<Double>(transform.columns.2),SIMD4<Double>(transform.columns.3)))
        var state=vehicleThermalStates[context.token] ?? .init()
        let emissions=NativeVehicleThermalEffects.sample(.init(model:rig.document.id,kind:rig.document.kind,
            electric:groundVehicle?.electric(String(rig.document.id)) ?? false,health:health,burning:burning,
            engine:NativeVehicleThermalEffects.point(rig.enginePosition,transform:model),transform:model,
            velocity:velocity,delta:delta),state:&state)
        vehicleThermalStates[context.token]=state
        vehicleThermalHot[context.token]=emissions.first(where:{if case .fire=$0.kind{return true};return false}).map{($0.position,now)}
        NativeVehicleThermalEffects.render(emissions,into:effects)
    }

    private func pedestrianModelLighting(identity: String?, position: SIMD3<Float>,
                                         fallback: NativeWorldEnvironment.ModelLighting) -> NativeWorldEnvironment.ModelLighting {
        guard usesClassicPlayerMovement, usesInstalledGameplay, let light=conditions?.entityLighting else {return fallback}
        let brightness=pedestrianLightingContacts.brightness(identity:identity,night:night) {
            let ray=NativeRemoteSuspension.Ray(origin:SIMD3<Double>(position+SIMD3(0,0,0.45)),
                direction:SIMD3(0,0,-1),distance:0.95)
            guard case .hit(_,let normal,let lighting)=remoteSuspensionContact(ray,pedestrianLighting:true),
                  normal.z>=0.65 else{return nil}
            return lighting
        }
        return light.modelLighting(contactBrightness:brightness,hour:gameHour,sun:atmosphereSnapshot?.sunDirection,
            flash:weatherSnapshot?.flash == true) ?? fallback
    }

    private func remoteSuspensionContact(_ ray:NativeRemoteSuspension.Ray, lighting: Bool = false,
                                         pedestrianLighting: Bool = false)->NativeRemoteSuspension.Contact {
        guard let vehicle=groundVehicle else{return .unavailable}
        if pedestrianLighting {guard pedestrianLightingRayBudget>0 else{return .unavailable};pedestrianLightingRayBudget-=1}
        else if lighting { guard vehicleLightingRayBudget>0 else{return .unavailable};vehicleLightingRayBudget-=1 }
        else { guard remoteSuspensionRayBudget>0 else{return .unavailable};remoteSuspensionRayBudget-=1 }
        let origin=SIMD3<Float>(ray.origin),direction=SIMD3<Float>(ray.direction),distance=Float(ray.distance)
        let magnitude=simd_length(direction)
        guard distance.isFinite,distance>0,(0..<3).allSatisfy({origin[$0].isFinite && direction[$0].isFinite}),
              magnitude.isFinite,magnitude>0.0001 else{return .unavailable}
        let unit=direction/magnitude
        let installed=installedSectionCollision
        if let installed {
            guard installed.residentCoveredDistance(from:origin,direction:unit,distance:distance)>=distance-0.00001 else{return .unavailable}
        } else {
        guard let coverage=NativeWorldRay.coverage(from:origin,to:origin+direction*distance,interior:isInterior,loaded:{_ in true})else{return .unavailable}
        collisionRequests.request(coverage.cells,now:ProcessInfo.processInfo.systemUptime,visible:activeDetails)
        desiredPhysicsCells=collisionRequests.retained(now:ProcessInfo.processInfo.systemUptime,visible:activeDetails)
        retireUnretainedCollisionLoads()
        for name in desiredPhysicsCells {loadCollision(name:name)}
        }
        var excluded=vehicle.otherColliders.union(vehicle.chassisColliders)
        if let queries=character?.queries{excluded.formUnion([queries.walker,queries.probe])}
        var exhausted=false
        var contactLighting: UInt8?
        let trace:(SIMD3<Float>,SIMD3<Float>,Float)->NativeWorldRay.Hit? = {start,way,limit in
            // Query only authored static supports. A parked/kinematic/remote
            // chassis or a pedestrian must never become its own tire contact.
            for _ in 0..<16 {
                guard let hit=vehicle.world.raycast(origin:SwiftRapierWorld.gtaToRapier(start),direction:SwiftRapierWorld.gtaToRapier(way),
                    distance:limit,excludingColliders:excluded,groups:0xffff0001)else{return nil}
                let metadata=self.installedSectionCollision?.owner.metadata(collider:hit.collider,triangle:hit.triangle)
                if let body=hit.body {
                    let kind=vehicle.world.bodyKind(body)
                    // Installed COL placements use kinematic transforms. Only
                    // that exact map owner may certify a non-fixed support.
                    guard kind == .fixed || (kind == .kinematicPosition && metadata != nil) else {
                        excluded.insert(hit.collider);continue
                    }
                }
                contactLighting=metadata?.surface?.lighting
                return .init(distance:hit.distance,normal:SwiftRapierWorld.rapierToGTA(hit.normal))
            }
            exhausted=true;return nil
        }
        let result:NativeWorldRay.Result
        if installed != nil {
            result=trace(origin,unit,distance).map{.hit($0)} ?? .clear
        } else {
            result=NativeWorldRay.query(from:origin,direction:direction,distance:distance,interior:isInterior,
                loaded:vehicle.isCellLoaded,trace:trace)
        }
        if exhausted{return .unavailable}
        switch result {
        case .unavailable:return .unavailable
        case .clear:return .clear
        case .hit(let hit):return .hit(distance:Double(hit.distance),normal:SIMD3<Double>(hit.normal),lighting:contactLighting)
        }
    }

    private func configureEnvironment(_ uniforms: inout Uniforms) {
        guard let conditions, !isInterior else { return }
        uniforms.fogColor = weatherSnapshot?.flash == true ? SIMD4(1,1,1,1) : conditions.skyBottom
        uniforms.fogSettings = SIMD4(conditions.fogStart,conditions.farClip,atmosphereAir,0)
    }

    private func installedHeadlights(eye: SIMD3<Float>, hour: Float) -> [InstalledHeadlight] {
        guard usesInstalledGameplay, !isInterior, let section = installedSection else { return [] }
        typealias Candidate = (distance: Float, owner: HeadlightOwner, car: NativeInstalledRoadCar,
            pose: simd_float4x4, broken: [Int])
        var candidates: [Candidate] = []
        func add(owner: HeadlightOwner, model: String, pose: simd_float4x4, damage: String) {
            guard let car = section.roadCars[model], !car.headlights.isEmpty else { return }
            let origin = SIMD3(pose.columns.3.x, pose.columns.3.y, pose.columns.3.z)
            let distance = simd_distance_squared(origin, eye)
            guard distance < 55 * 55 else { return }
            let broken = NativeVehicleDamage.decode(damage)?.lights ?? []
            candidates.append((distance, owner, car, pose, broken))
        }
        let ownedID = driving && !isPassenger ? currentVehicleID : nil
        let vehicleOverrides = Dictionary(remoteVehicles.compactMap { vehicle in
            (NativeVehicleAlarmController.lights(alarm:vehicle.legacyAlarm,health:vehicle.health,
                milliseconds:ProcessInfo.processInfo.systemUptime*1000) ?? vehicle.legacyLights).map { (vehicle.id, $0) }
        }, uniquingKeysWith: { first, _ in first })
        if driving, !isPassenger, vehicleHealth > 0, let pose = nativeVehicleTransform,
           ownedID.flatMap({ vehicleOverrides[$0] }) ?? vehicleLights {
            add(owner: .localDriver, model: activeVehicleModel, pose: pose, damage: vehicleDamage)
        }
        var driven: Set<String> = []
        for player in remotePlayers {
            guard let id = player.vehicleID, id != ownedID, driven.insert(id).inserted else { continue }
            guard player.vehicleHealth > 0, vehicleOverrides[id] ?? player.lights,
                  simd_distance_squared(player.position, eye) < 55 * 55,
                  let frame = sharedVehicleFrame(id: id),
                  let model = player.code.split(separator: ".").first else { continue }
            add(owner: .registered(id), model: String(model), pose: frame.transform, damage: player.vehicleDamage)
        }
        for vehicle in remoteVehicles where vehicle.id != ownedID && !driven.contains(vehicle.id) && vehicleOverrides[vehicle.id] == true {
            guard vehicle.health > 0, simd_distance_squared(vehicle.position, eye) < 55 * 55,
                  let frame = sharedVehicleFrame(id: vehicle.id),
                  let model = vehicle.code.split(separator: ".").first else { continue }
            add(owner: .registered(vehicle.id), model: String(model), pose: frame.transform, damage: vehicle.damage)
        }
        for traffic in presentedAmbientTraffic where traffic.health > 0 {
            guard NativeAmbientTrafficPresentation.mainLamps(hour: Double(hour),
                id: traffic.identity.id, weatherShare: Double(roadWetness)) else { continue }
            add(owner: .traffic(traffic.identity.id, traffic.generation), model: String(traffic.identity.model),
                pose: ambientTrafficModel(traffic), damage: "")
        }
        let strength = 0.10 + 0.95 * NativeWorldEnvironment.nightShare(hour: hour)
        var result: [InstalledHeadlight] = []
        for candidate in candidates.sorted(by: { $0.distance < $1.distance }) {
            let forward = simd_normalize(SIMD3(candidate.pose.columns.1.x, candidate.pose.columns.1.y, candidate.pose.columns.1.z))
            let up = simd_normalize(SIMD3(candidate.pose.columns.2.x, candidate.pose.columns.2.y, candidate.pose.columns.2.z))
            let beam = simd_normalize(forward - up * 0.14)
            for lamp in candidate.car.headlights {
                if candidate.broken.indices.contains(lamp.lens), candidate.broken[lamp.lens] == 1 { continue }
                let center = candidate.pose * SIMD4(lamp.position, 1)
                let origin = SIMD3(center.x, center.y, center.z) + forward * 0.12
                let range: Float = 25
                var light = NativeRenderWareModel.Headlight(originRange: SIMD4(origin, range), axisPower: SIMD4(beam, strength))
                if case .hit(let wall) = worldRay(from: origin, direction: forward, distance: range, groups: 0xffff0001),
                   abs(wall.normal.z) < 0.60, abs(simd_dot(wall.normal, forward)) > 0.05 {
                    let normal = simd_dot(wall.normal, forward) < 0 ? wall.normal : -wall.normal
                    light.occluder = SIMD4(normal, wall.distance * simd_dot(normal, forward))
                }
                result.append(.init(owner: candidate.owner, light: light))
                if result.count == 4 { return result }
            }
        }
        return result
    }

    var playsOriginalDiveSound: Bool {
        usesClassicPlayerMovement && swimController.on && swimController.state == .dive
    }

    func audibleSwimmers(at time: Double) -> [NativeContactAudio.Swimmer] {
        guard usesClassicPlayerMovement, view.window != nil,
              UIApplication.shared.applicationState == .active else { return [] }
        var result: [NativeContactAudio.Swimmer] = []
        if !legacySpectating, !driving, health > 0 {
            result.append(.init(id: "own", state: swimmingState,
                                origin: SIMD3<Double>(NativeSAMPPedCoordinates.root(camera))))
        }
        guard installedPlayerMode == .classicMultiplayer else { return result }
        for player in remotePlayers where player.life > 0 && !player.paused &&
            Self.remoteAppearanceIsFoot(code: player.code, ridingVehicleID: player.ridingVehicleID) &&
            player.packetReceivedAt > 0 && (0..<0.5).contains(time - player.packetReceivedAt) {
            let origin = NativeSAMPPedCoordinates.root(player.position)
            guard simd_distance_squared(origin, audioEar) <= 45 * 45 else { continue }
            result.append(.init(id: "peer:" + player.id, state: player.swimState, origin: SIMD3<Double>(origin)))
        }
        return result
    }

    private func remoteSurfaceSwimmers(at time: Double) -> [NativeParticleEffects.SurfaceSwimmer] {
        guard installedPlayerMode == .classicMultiplayer, !remotePlayers.isEmpty,
              view.window != nil, UIApplication.shared.applicationState == .active else { return [] }
        return presentedRemotePlayers.compactMap { player in
            let state = player.swimState
            guard (1...3).contains(state), player.life > 0, !player.paused,
                  Self.remoteAppearanceIsFoot(code: player.code, ridingVehicleID: player.ridingVehicleID),
                  player.packetReceivedAt > 0, (0..<0.5).contains(time - player.packetReceivedAt),
                  let water = waterSurface(at: player.position) else { return nil }
            let heading = Double(player.heading)
            let surface = SIMD3(Double(player.position.x) + 0.4 * sin(heading),
                                Double(player.position.y) + 0.4 * cos(heading), Double(water.height))
            return .init(id: player.id, point: surface, heading: heading, treading: state == 1)
        }
    }

    private func drawEffects(encoder:MTLRenderCommandEncoder,matrix:simd_float4x4,eye:SIMD3<Float>,viewMatrix:simd_float4x4,projection:simd_float4x4,delta:Double) {
        ordinaryShotEffects.tracers.advance(delta:delta)
        if let renderer=shotTracerRenderer {
            let count=renderer.draw(ordinaryShotEffects.tracers.lines,matrix:matrix,encoder:encoder)
            if count>0,!ordinaryShotDrawReported {
                ordinaryShotDrawReported=true
                ordinaryShotLogger.info("Submitted ordinary shot tracer batch lines \(count,privacy:.public)")
            }
            encoder.setDepthStencilState(depth)
        }
        if let effects=particleEffects,let renderer=particleRenderer {
            effects.remoteSwimSurfaces(remoteSurfaceSwimmers(at: ProcessInfo.processInfo.systemUptime),
                                       eye: SIMD3<Double>(eye), delta: delta)
            if originalActorBurning,!driving{effects.burst("fire",at:SIMD3<Double>(camera)+SIMD3(0,0,health>0 ? 1:0.1),delta:delta)}
            effects.update(delta:delta,brightness:1-0.6*Double(night))
            let fog=weatherSnapshot?.flash==true ? SIMD4<Float>(1,1,1,1):conditions?.skyBottom ?? SIMD4<Float>(0,0,0,1)
            renderer.draw(effects.particles,eye:eye,view:viewMatrix,projection:projection,fogColor:SIMD3(fog.x,fog.y,fog.z),fogNear:conditions?.fogStart ?? 0,fogFar:conditions?.farClip ?? 25000,fogAmount:conditions==nil || isInterior ? 0:atmosphereAir,encoder:encoder)
            encoder.setDepthStencilState(depth)
        }
        let now = ProcessInfo.processInfo.systemUptime
        blasts.removeAll { now-$0.2 > 1.1 }
        guard let atlas=effectAtlas else{return}
        var vertices: [NativeVertex] = [], indices: [UInt32] = []
        let right = SIMD3<Float>(cos(heading),-sin(heading),0)
        func sprite(_ name: String, at point: SIMD3<Float>, width: Float, height: Float, color: SIMD4<Float>) {
            guard let slot = effectSprites[name] else { return }
            let base = UInt32(vertices.count)
            for (x,y,u,v) in [(-1 as Float,-1 as Float,0 as Float,1 as Float),(1,-1,1,1),(-1,1,0,0),(1,1,1,0)] {
                let p = point + right*(x*width/2) + SIMD3<Float>(0,0,y*height/2)
                vertices.append(NativeVertex(position:SIMD4(p.x,p.y,p.z,1),uvLayer:SIMD4(u,v,Float(slot),0),tint:color,dusk:color))
            }
            indices += [base,base+1,base+2,base+1,base+3,base+2]
        }
        for (position,_,started) in blasts where particleEffects==nil {
            let age = Float(now-started), size = 1+age*7
            sprite("fireball6",at:position+SIMD3(0,0,size*0.25),width:size,height:size,color:SIMD4(1,0.65,0.22,max(0,1-age)))
            if age > 0.15 { sprite("smoke5",at:position+SIMD3(0,0,age*4),width:size*1.3,height:size,color:SIMD4(0.3,0.3,0.3,0.45*(1-age))) }
        }
        for fire in weaponEffects.fires where particleEffects==nil { for flame in fire.flames where flame.strength > 0 {
            sprite("fireball6",at:flame.position+SIMD3(0,0,0.8),width:1,height:1.8,color:SIMD4(1,0.55,0.1,min(1,flame.strength)))
        } }
        for stream in weaponEffects.streams where particleEffects==nil {
            let texture = stream.weapon == 37 ? "fireball6" : stream.weapon == 42 ? "smoke" : "sphere"
            let color = stream.weapon == 37 ? SIMD4<Float>(1,0.55,0.1,0.6) : SIMD4<Float>(0.9,0.95,1,0.35)
            for n in 1...12 {
                let share = Float(n)/12, spread = 0.15+share*0.7
                sprite(texture,at:stream.position+stream.direction*(share*stream.range),width:spread,height:spread,color:color)
            }
        }
        for projectile in weaponEffects.projectiles where particleEffects==nil && projectile.weapon==17 && projectile.lying {
            sprite("smoke5",at:projectile.position+SIMD3(0,0,0.8),width:2,height:2,color:SIMD4(0.7,0.8,0.65,0.35))
        }
        guard !vertices.isEmpty,
              let v = device.makeBuffer(bytes:vertices,length:vertices.count*MemoryLayout<NativeVertex>.stride),
              let i = device.makeBuffer(bytes:indices,length:indices.count*4) else { return }
        encoder.setRenderPipelineState(pipeline);encoder.setDepthStencilState(markerDepth)
        draw(mesh:Mesh(vertices:v,indices:i,indexCount:indices.count,atlas:atlas),cellSize:128,matrix:matrix,encoder:encoder)
        encoder.setDepthStencilState(depth)
    }

    private static func translation(_ p: SIMD3<Float>) -> simd_float4x4 {
        var m = matrix_identity_float4x4; m.columns.3 = SIMD4(p.x, p.y, p.z, 1); return m
    }
    private static func rotationX(_ a: Float) -> simd_float4x4 {
        simd_float4x4(columns: (SIMD4(1,0,0,0), SIMD4(0,cos(a),sin(a),0), SIMD4(0,-sin(a),cos(a),0), SIMD4(0,0,0,1)))
    }
    private static func rotationY(_ a: Float) -> simd_float4x4 {
        simd_float4x4(columns: (SIMD4(cos(a),0,-sin(a),0), SIMD4(0,1,0,0), SIMD4(sin(a),0,cos(a),0), SIMD4(0,0,0,1)))
    }
    private static func rotationZ(_ a: Float) -> simd_float4x4 {
        simd_float4x4(columns: (SIMD4(cos(a),sin(a),0,0), SIMD4(-sin(a),cos(a),0,0), SIMD4(0,0,1,0), SIMD4(0,0,0,1)))
    }

    static func lookAt(eye: SIMD3<Float>, target: SIMD3<Float>,up referenceUp:SIMD3<Float> = SIMD3(0,0,1)) -> simd_float4x4 {
        var forward = target-eye
        if simd_length_squared(forward) == 0 { forward = SIMD3(0,1,0) }
        forward = simd_normalize(forward)
        var right = simd_cross(forward,referenceUp)
        // Three.Matrix4.lookAt perturbs its local z by 0.0001 when view and
        // up are parallel. Its local z maps to negative GTA y.
        if simd_length_squared(right) == 0 {
            forward.y += 0.0001;forward = simd_normalize(forward)
            right = simd_cross(forward,referenceUp)
        }
        right = simd_normalize(right)
        let up = simd_cross(right,forward)
        return simd_float4x4(columns: (
            SIMD4(right.x, up.x, -forward.x, 0),
            SIMD4(right.y, up.y, -forward.y, 0),
            SIMD4(right.z, up.z, -forward.z, 0),
            SIMD4(-simd_dot(right, eye), -simd_dot(up, eye), simd_dot(forward, eye), 1)))
    }

    static func perspective(aspect: Float, zoom: Float = 1, verticalFov: Float = 60, near: Float = 0.15, far: Float = 3000) -> simd_float4x4 {
        let scale: Float = zoom / tan(verticalFov * .pi / 360)
        return simd_float4x4(columns: (
            SIMD4(scale / aspect, 0, 0, 0),
            SIMD4(0, scale, 0, 0),
            SIMD4(0, 0, far / (near - far), -1),
            SIMD4(0, 0, far * near / (near - far), 0)))
    }
}

/// Bounded bootstrap metadata only. Model/COL bytes use the shared verified
/// NativeSAMPStockAssetLoader instead of a second asset transfer engine.
private final class LegacyStockMetadataTransfer:NSObject,URLSessionDataDelegate {
    private let url:URL,maximumBytes:Int,completion:(Result<Data,Error>)->Void
    private let access:NativeStockAssetAccess?
    private let queue:OperationQueue={let value=OperationQueue();value.maxConcurrentOperationCount=1;return value}()
    private var session:URLSession?,task:URLSessionDataTask?,bytes=Data(),finished=false
    init(url:URL,maximumBytes:Int,access:NativeStockAssetAccess?=nil,completion:@escaping(Result<Data,Error>)->Void) {
        self.url=url;self.maximumBytes=maximumBytes;self.completion=completion;self.access=access
    }
    func start(){queue.addOperation {
        guard !self.finished else{return}
        guard (1...16*1024*1024).contains(self.maximumBytes),["http","https"].contains(self.url.scheme?.lowercased() ?? ""),
              self.url.user==nil,self.url.password==nil,self.url.query==nil,self.url.fragment==nil else {
            self.finish(.failure(NativeSAMPStockAssetLoader.Failure.invalidURL));return
        }
        do {
            if let prepared=try NativeStockAssetAccess.preparedData(for:self.url,maximumBytes:self.maximumBytes) {
                self.finish(.success(prepared));return
            }
        } catch {
            // Installed misses/corruption must stay local failures. Only an
            // explicit development cache miss may reach the bounded HTTP sink.
            self.finish(.failure(error));return
        }
        let configuration=URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage=nil;configuration.httpShouldSetCookies=false;configuration.urlCredentialStorage=nil;configuration.urlCache=nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest=15;configuration.timeoutIntervalForResource=30
        self.session=URLSession(configuration:configuration,delegate:self,delegateQueue:self.queue)
        var request=URLRequest(url:self.url);request.httpShouldHandleCookies=false
        request.setValue("identity",forHTTPHeaderField:"Accept-Encoding")
        if let cookie=self.access?.cookieHeader(for:self.url){request.setValue(cookie,forHTTPHeaderField:"Cookie")}
        self.task=self.session!.dataTask(with:request);self.task?.resume()
    }}
    func cancel(){queue.addOperation{self.finish(.failure(NativeSAMPStockAssetLoader.Failure.cancelled))}}
    private func finish(_ result:Result<Data,Error>) {
        guard !finished else{return};finished=true
        task?.cancel();task=nil;session?.invalidateAndCancel();session=nil;bytes=Data()
        DispatchQueue.main.async{self.completion(result)}
    }
    func urlSession(_ session:URLSession,dataTask:URLSessionDataTask,didReceive response:URLResponse,
                    completionHandler:@escaping(URLSession.ResponseDisposition)->Void) {
        guard !finished else{completionHandler(.cancel);return}
        guard let http=response as?HTTPURLResponse,http.statusCode==200,http.url==url else {
            completionHandler(.cancel);finish(.failure(NativeSAMPStockAssetLoader.Failure.http((response as?HTTPURLResponse)?.statusCode ?? 0)));return
        }
        let encoding=http.value(forHTTPHeaderField:"Content-Encoding")?.trimmingCharacters(in:.whitespacesAndNewlines).lowercased() ?? "identity"
        guard encoding=="identity" || encoding.isEmpty else{completionHandler(.cancel);finish(.failure(NativeSAMPStockAssetLoader.Failure.encoding));return}
        guard response.expectedContentLength<0 || response.expectedContentLength<=maximumBytes else {
            completionHandler(.cancel);finish(.failure(NativeSAMPStockAssetLoader.Failure.limit("stock metadata bytes")));return
        }
        completionHandler(.allow)
    }
    func urlSession(_ session:URLSession,dataTask:URLSessionDataTask,didReceive data:Data) {
        guard !finished else{return}
        guard data.count<=maximumBytes-bytes.count else{finish(.failure(NativeSAMPStockAssetLoader.Failure.limit("stock metadata stream")));return}
        bytes.append(data)
    }
    func urlSession(_ session:URLSession,task:URLSessionTask,didCompleteWithError error:Error?) {
        guard !finished else{return}
        if let error{finish(.failure(error))}else{finish(.success(bytes))}
    }
    func urlSession(_ session:URLSession,task:URLSessionTask,willPerformHTTPRedirection response:HTTPURLResponse,
                    newRequest request:URLRequest,completionHandler:@escaping(URLRequest?)->Void) {
        completionHandler(nil);finish(.failure(NativeSAMPStockAssetLoader.Failure.redirect))
    }
}
