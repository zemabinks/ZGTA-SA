// SPDX-License-Identifier: AGPL-3.0-only
import CoreGraphics
import Metal
import simd

struct NativeInstalledWalkAvatar {
    let source: NativeISOAvatarInstallation.Avatar
    let gpu: NativeRenderWarePedModel.Uploaded
    let pipelines: NativeRenderWarePedModel.Pipelines

    let peers: [String: NativeInstalledWalkAvatar]

    init(source: NativeISOAvatarInstallation.Avatar, gpu: NativeRenderWarePedModel.Uploaded,
         pipelines: NativeRenderWarePedModel.Pipelines) {
        self.source = source
        self.gpu = gpu
        self.pipelines = pipelines
        peers = [:]
    }

    init(source: NativeISOAvatarInstallation.Avatar, device: MTLDevice,
         sharedPipelines: NativeRenderWarePedModel.Pipelines? = nil,
         personalResources: NativePersonalModLibrary.OfflineResources = .empty,
         cancellation: NativeISOExtraction.Cancellation? = nil) throws {
        try cancellation?.check()
        if let sharedPipelines {
            pipelines = sharedPipelines
        } else {
            guard let metal = device.makeDefaultLibrary() else {
                throw NativeRenderWarePedModel.Failure.gpu("missing character shaders")
            }
            pipelines = try NativeRenderWarePedModel.Pipelines(device: device, library: metal, color: .bgra8Unorm)
        }
        var others: [String: NativeInstalledWalkAvatar] = [:]
        for peer in source.peers.values {
            others[peer.modelName] = try .init(source: peer, device: device, sharedPipelines: pipelines,
                                               personalResources: personalResources, cancellation: cancellation)
        }
        peers = others
        try cancellation?.check()
        let roles = source.locomotion
        if let (plan, uploaded) = Self.replacement(personalResources.pedestrianSource(named: source.modelName),
                                                   modelID: source.modelID, gait: roles, library: source.library, device: device) {
            self.source = .init(modelID: source.modelID, modelName: source.modelName, plan: plan,
                                library: source.library, locomotion: roles, peers: source.peers, playerIssue: source.playerIssue)
            gpu = uploaded
        } else {
            self.source = source
            gpu = try .init(plan: source.plan, device: device)
            for clip in [roles.idle, roles.walk, roles.run, roles.sprint] {
                guard gpu.actor.pose(clip: clip, elapsed: 0, library: source.library) != nil else {
                    throw NativeRenderWarePedModel.Failure.incompatible("missing \(clip) pose for the installed character")
                }
            }
        }
        try cancellation?.check()
    }

    static func replacement(_ source: NativePersonalModLibrary.ModelSource?, modelID: Int,
                            gait: NativeISOAvatarInstallation.Locomotion, library: NativeSkeletalAnimationLibrary,
                            device: MTLDevice) -> (NativeRenderWarePedModel.Plan, NativeRenderWarePedModel.Uploaded)? {
        guard modelID > 0, let source, let plan = try? source.pedestrianPlan(),
              let uploaded = try? NativeRenderWarePedModel.Uploaded(plan: plan, device: device) else { return nil }
        let clips = [gait.idle, gait.walk, gait.run, gait.sprint].map(gait.qualified)
        guard clips.allSatisfy({ uploaded.actor.pose(clip: $0, elapsed: 0, library: library) != nil }) else { return nil }
        return (plan, uploaded)
    }
}

private struct NativeInstalledJetpack {
    let mesh: NativeRenderWareModel.Uploaded
    let nodes: [NativeFlightAssets.Node]
    let frameByInstance: [Int]
    let inverseFrames: [simd_float4x4]

    init(_ source: NativeISOWeaponModels.Jetpack, device: MTLDevice) throws {
        mesh = try .init(plan: source.plan, device: device)
        frameByInstance = source.frameByInstance
        nodes = source.frames.map { frame in
            let matrix = frame.localTransform
            let values = (0..<4).flatMap { column in (0..<4).map { row in matrix[column][row] } }
            return NativeFlightAssets.Node(name: frame.name?.lowercased() ?? "", parent: frame.parent, matrix: values)
        }
        inverseFrames = try source.frames.map { frame in
            let determinant = simd_determinant(frame.worldTransform)
            guard determinant.isFinite, abs(determinant) > 1e-6 else {
                throw NativeRenderWareModel.Failure.malformed("invalid original jetpack frame")
            }
            return simd_inverse(frame.worldTransform)
        }
    }

    func encode(_ jet: NativeFlightAnimation.Jet, encoder: MTLRenderCommandEncoder, pipelines: NativeRenderWareModel.Pipelines,
                matrix: simd_float4x4, transform: simd_float4x4, opacity: Float,
                lighting: NativeWorldEnvironment.ModelLighting?, environment: NativeRenderWareModel.Environment,
                exhaust: (simd_float4x4) -> Void) throws {
        let poses = NativeFlightAssets.jetPose(jet, nodes: nodes)
        guard poses.count == nodes.count else { throw NativeRenderWareModel.Failure.malformed("invalid original jetpack pose") }
        for (index, draw) in mesh.plan.draws.enumerated() {
            let frame = frameByInstance[draw.instance]
            var overrides = NativeRenderWareModel.DrawOverrides(transform: poses[frame] * inverseFrames[frame],
                                                                tint: SIMD4(1, 1, 1, opacity))
            if let lighting {
                overrides.ambient=lighting.ambient
                overrides.diffuse=lighting.diffuse
                overrides.ambientColor=lighting.ambientColor
                overrides.lightDirection=lighting.direction
                overrides.extraLights=lighting.extraLights
            }
            try mesh.encode(drawIndex: index, encoder: encoder, pipelines: pipelines,
                            viewProjection: matrix, modelTransform: transform, overrides: overrides, environment: environment)
        }
        NativeFlightAssets.forEachNozzle(nodes: nodes, poses: poses, parent: transform, exhaust)
    }
}

/// Local static IPL geometry drawn in GTA coordinates inside the world render pass.
final class NativeInstalledWorldSection {
    typealias Doorway = (door: NativeWorldPlacement.EntryExit, arrival: NativeWorldPlacement.EntryExit, room: String?, exteriorDoor: Int)

    struct WeaponPickup {
        let source: NativeOriginalZoneInitialization.WeaponPickup
        let weapon: Int
    }
    private let exteriorGeometry: NativeInstalledWorldGeometry
    private let interiorRegions: [String: NativeISORegionInstallation.Region]
    private let interiorGeometry: [String: NativeInstalledWorldGeometry]
    private let exteriorDoorways: [Doorway]
    private(set) var activeRoom: String?
    private(set) var activeExteriorDoor = 0
    private var activeInteriorDoors: NativeISORegionInstallation.InteriorDoors? {
        activeRoom.flatMap { interiorRegions[$0]?.interiorDoors }
    }
    private var activeStreetDoor: NativeWorldPlacement.EntryExit? {
        guard let doors = activeInteriorDoors?.exteriorDoors, doors.indices.contains(activeExteriorDoor) else { return nil }
        return doors[activeExteriorDoor]
    }
    var activeInterior: Int { Int(activeInteriorDoors?.interior.destinationArea ?? 0) }
    var hasCompleteExteriorWater: Bool { activeRoom == nil && region.hasCompleteExteriorReceipts }
    private var geometry: NativeInstalledWorldGeometry {
        activeRoom.flatMap { interiorGeometry[$0] } ?? exteriorGeometry
    }
    var streamIssue: String? { geometry.streamIssue }
    var residentModelCount: Int { geometry.residentModelCount }
    var residentPlacementCount: Int { geometry.residentPlacementCount }
    var submittedPersonalModelIDs: Set<Int> { geometry.submittedPersonalModelIDs }
    func pointLights(context: NativeOriginalPointLights.Context, hour: Float) -> NativeOriginalPointLights.Frame {
        geometry.pointLights(context: context, hour: hour)
    }
    func trafficSignalLamps(eye: SIMD3<Float>, forward: SIMD3<Float>, matrix: simd_float4x4,
                            hour: Float, time: TimeInterval) -> [NativeInstalledWorldGeometry.SignalLamp] {
        geometry.trafficSignalLamps(eye: eye, forward: forward, matrix: matrix, hour: hour, time: time)
    }

    var startingPoint: SIMD3<Float>? { region.cells.first?.center }
    let summary: String
    private let region: NativeISORegionInstallation.Region
    // Accessed only by the renderer's serial RenderWare import queue.
    private lazy var legacyAddOn = Result { try NativeSAMPInstalledAddOn.open(in: NativeSAMPInstalledAddOn.root) }
    private lazy var legacyRetailDictionaries: NativeISOModelInstallation.ExactDictionaryIndex = {
        var index = NativeISOModelInstallation.ExactDictionaryIndex()
        for source in [region] + Array(interiorRegions.values) {
            // Complete exterior keeps the pages reachable through each model
            // even after discarding the installation's conversion lookup table.
            for page in source.modelPages.values { index.include(page.dictionary) }
            for page in source.dictionaryPages.values { index.include(page) }
        }
        return index
    }()

    /// Reuse a verified static model and its authored collision from the disc
    /// installation. A model absent from these receipts needs its own importer.
    func prepareLegacyStockObject(_ id: Int) throws -> NativeSAMPInstalledAddOn.Asset? {
        if region.visibilityHours[id] == nil, region.rigidAnimations[id] == nil, !region.tagModelIDs.contains(id),
           let collision = try region.collisions[id] ?? region.collisionPages[id]?.model() {
            if let plan = region.models[id] { return .init(plan: plan, collisions: [collision]) }
            if let page = region.modelPages[id] {
                return .init(plan: try page.plan(textures: page.dictionary.textures), collisions: [collision])
            }
        }
        let retailStock = NativeSAMPInstalledAddOn.RetailStock()
        if let local = try? retailStock.load(id) { return local }
        if let addOn = try legacyAddOn.get()?.prepare(id, retailDictionary: { try self.legacyRetailDictionaries.data(named: $0) }) {
            return addOn
        }
        try? retailStock.request(id)
        return nil
    }
    private var verifiedVehicleOrigins: [Int: Float] = [:]
    private weak var vehicleCoordinateSession: NativeSAMPWorldConnection?
    var initialVehicleOrigins: [Int: Float] {
        let indexed = region.vehiclePages.compactMapValues(\.bodyOrigin)
        return indexed.merging(region.installedVehicles.mapValues(\.bodyOrigin)) { _, resident in resident }
            .merging(verifiedVehicleOrigins) { _, verified in verified }
    }

    var unplacedLegacyVehicleRoots: [(model: Int, root: SIMD3<Float>)] {
        vehicleCoordinateSession?.unplacedVehicleRoots ?? []
    }

    func trackVehicleOrigins(in session: NativeSAMPWorldConnection) {
        vehicleCoordinateSession = session
        session.shouldWaitForVehiclePage = { [weak self] id in
            guard let self else { return false }
            let key = String(id)
            return self.region.vehiclePages[id] != nil && self.roadCars[key] == nil &&
                !self.unavailableVehicles.contains(key)
        }
    }

    func bindInstalledResources(to session: NativeSAMPWorldConnection, avatar: NativeInstalledWalkAvatar) throws -> NativeSAMPSkinCatalog {
        let skins = try session.installOriginalResources(region: region, avatar: avatar.source, vehicleOrigins: initialVehicleOrigins)
        trackVehicleOrigins(in: session)
        return skins
    }
    func pedestrianPage(_ id: Int) -> NativeISOAvatarInstallation.PedestrianPage? { region.pedestrianPages[id] }
    func personalPedestrian(named name: String) -> NativePersonalModLibrary.ModelSource? {
        personalResources.pedestrianSource(named: name)
    }
    func pedestrianTurningRate(model: String) -> Double? {
        region.pedestrianHeadingRates[model].map { NativeFootAnimationStyle.radiansPerSecond(headingChange: $0) }
    }
    var hasAdditionalPedestrians: Bool { !region.pedestrianPages.isEmpty }
    func makeCivilianPopulation() -> NativeInstalledCivilianPopulation? {
        guard let graph = region.roadPaths, let tables = region.population, hasAdditionalPedestrians else { return nil }
        let models = Dictionary(uniqueKeysWithValues: region.pedestrianPages.values.map { ($0.entry.model, $0.entry.id) })
        let types = Dictionary(uniqueKeysWithValues: region.pedestrianPages.values.compactMap { page -> (Int, String)? in
            region.pedestrianTypes[page.entry.model].map { (page.entry.id, $0) }
        })
        return NativeInstalledCivilianPopulation(graph: graph, tables: tables, models: models, pedestrianTypes: types)
    }
    private var parkedFrequencies: [String: Int]?
    private var selectedParking: [NativeISORegionInstallation.Source: (model: Int, appearance: String)] = [:]

    // Parking demand is appended after visible/occupied vehicles in the existing page stream.
    // Keep pending order across refreshes; a rejected original page cannot restart a load loop.
    private var parkingWarmup: [String] = []
    private var rejectedParkingPages = Set<String>()

    func clearParkingWarmup() { parkingWarmup.removeAll(keepingCapacity: true) }

    var parkingPageDemand: String? {
        // Keep a newly resident page pinned until parking consumes its completed generation.
        parkingWarmup.first { !unavailableVehicles.contains($0) }
    }

    func randomParkingCandidates(near focus: SIMD3<Float>, hour: Double, weekend: Bool,
                                 riderReady: (String) -> Bool) -> [NativeOriginalPopulationTables.ParkingCandidate] {
        guard let tables = region.population else { clearParkingWarmup(); return [] }
        if parkedFrequencies == nil, let ide = roadCars.values.lazy.compactMap({ $0.source.physicsInputs?.ide }).first
                ?? region.vehiclePages.values.first?.originalVehicleIDE {
            parkedFrequencies = NativeOriginalPopulationTables.parkedFrequencies(in: ide)
        }
        guard let frequencies = parkedFrequencies else { clearParkingWarmup(); return [] }
        let groups = tables.civilianVehicleGroups(at: focus, hour: hour, weekend: weekend)
        let appropriate = Set(groups.flatMap(\.models))
        let residents = roadCars.values.compactMap { car -> NativeOriginalPopulationTables.ParkingCandidate? in
            let name = car.source.modelName, id = car.source.modelID
            guard appropriate.contains(name), let frequency = frequencies[name] else { return nil }
            // These GTA-space bounds come from the original embedded collision box.
            guard let body = car.physics, body.configuration.kind != "boat",
                  body.buoyancyMaximum.y > body.buoyancyMinimum.y,
                  body.buoyancyMaximum.y - body.buoyancyMinimum.y <= 8, riderReady(String(id)) else {
                if parkingWarmup.contains(String(id)) { rejectedParkingPages.insert(String(id)) }
                return nil
            }
            return .init(model: id, frequency: frequency)
        }.sorted { $0.model < $1.model }

        if residents.isEmpty {
            let available = region.vehiclePages.compactMap { id, page -> NativeOriginalPopulationTables.ParkingCandidate? in
                let key = String(id), row = page.descriptor
                guard roadCars[key] == nil, !unavailableVehicles.contains(key), !rejectedParkingPages.contains(key),
                      ["car", "bike", "bmx"].contains(row.sourceClass), appropriate.contains(row.model),
                      let frequency = frequencies[row.model] else { return nil }
                return .init(model: id, frequency: frequency)
            }
            let keys = Set(available.map { String($0.model) })
            parkingWarmup.removeAll { !keys.contains($0) }
            let retained = Set(parkingWarmup)
            let added = available.filter { !retained.contains(String($0.model)) }
            if let first = NativeOriginalPopulationTables.ParkingCandidate.choose(from: added, inUse: [:]) {
                parkingWarmup.append(String(first))
                parkingWarmup += added.filter { $0.model != first }.shuffled().map { String($0.model) }
            }
        } else {
            clearParkingWarmup()
        }
        return residents
    }

    func parkedVehicleChoice(for source: NativeISORegionInstallation.Source, inUse: [Int: Int],
                             riderReady: (String) -> Bool,
                             candidates: () -> [NativeOriginalPopulationTables.ParkingCandidate]) -> (model: Int, appearance: String)? {
        if let previous = selectedParking[source], roadCars[String(previous.model)]?.physics != nil,
           riderReady(String(previous.model)) { return previous }
        selectedParking.removeValue(forKey: source)
        guard let model = NativeOriginalPopulationTables.ParkingCandidate.choose(from: candidates(), inUse: inUse),
              let asset = roadCars[String(model)] else { return nil }
        var appearance = String(model)
        if let paint = asset.source.paint, let colors = paint.metadata.colorVariants.randomElement(), colors.count >= 2 {
            appearance = paint.parkedCode(model: model, primary: colors[0], secondary: colors[1])
        }
        selectedParking[source] = (model, appearance)
        return (model, appearance)
    }

    func parkedModelForStreaming(_ generator: NativeISORegionInstallation.ParkedGenerator) -> Int? {
        generator.car.modelID == -1 ? selectedParking[generator.source]?.model : generator.car.modelID
    }

    func makeTrafficPopulation() -> NativeInstalledTrafficPopulation? {
        guard let graph = region.roadPaths, let tables = region.population else { return nil }
        var cars: [String: UInt16] = [:]
        for (id, page) in region.vehiclePages where page.descriptor.sourceClass == "car" {
            cars[page.descriptor.model] = UInt16(id)
        }
        for car in roadCars.values where car.physics?.configuration.kind == "car" {
            cars[car.source.modelName] = UInt16(car.source.modelID)
        }
        guard !cars.isEmpty else { return nil }
        let drivers = Dictionary(uniqueKeysWithValues: region.pedestrianPages.values.map { ($0.entry.model, $0.entry.id) })
        return NativeInstalledTrafficPopulation(graph: graph, tables: tables, models: cars, driverModels: drivers)
    }
    var originalParticles: NativeOriginalParticleResources.Assets? { region.originalParticles }
    var originalHUD: NativeOriginalGameplayHUD.Assets? {region.originalHUD}
    var installedFootSFX: NativeOriginalFootSFX.Library? { region.installedFootSFX }
    let installedVehicleSFX: NativeOriginalVehicleSFX.Library?
    var radarTiles: [Int: Data] { region.radarTiles }
    var roadPaths: NativeOriginalPathGraph? { region.roadPaths }

    // Only the serial queue reads this lazy value. Prepare it once for this installed world.
    private let hostedPathQueue = DispatchQueue(label: "zgtasa.installed-hosted-paths", qos: .utility)
    private lazy var hostedPaths: NativeAmbientPedestrianPaths? = {
        guard let graph = region.roadPaths, let bytes = try? graph.encodeHostedPedestrianPaths() else { return nil }
        return try? NativeAmbientPedestrianPaths(data: bytes, expectedCRC: NativeAmbientPedestrianPaths.crc32(bytes))
    }()

    func matchingHostedPaths(_ hash: String, completion: @escaping (NativeAmbientPedestrianPaths?) -> Void) {
        hostedPathQueue.async { [weak self] in
            let paths = self?.hostedPaths
            let match = paths?.crc32 == hash ? paths : nil
            DispatchQueue.main.async { completion(match) }
        }
    }
    private lazy var hostedRoads: NativeAmbientTrafficRoads? = {
        guard let graph = region.roadPaths, let bytes = try? graph.encodeHostedTrafficRoads() else { return nil }
        return try? NativeAmbientTrafficRoads(data: bytes, expectedCRC: NativeAmbientPedestrianPaths.crc32(bytes))
    }()

    func matchingHostedRoads(_ hash: String, completion: @escaping (NativeAmbientTrafficRoads?) -> Void) {
        hostedPathQueue.async { [weak self] in
            let roads = self?.hostedRoads
            let match = roads?.crc32 == hash ? roads : nil
            DispatchQueue.main.async { completion(match) }
        }
    }
    var originalTrainTracks: NativeTrainTracks? { region.originalTrainTracks }
    var parkedGenerators: [NativeISORegionInstallation.ParkedGenerator] { region.parkedGenerators }
    var water: NativeWorldWater? { region.water }
    let waterTexture: MTLTexture?
    var environment: NativeWorldEnvironment? { region.environment }
    var originalWeather: NativeOriginalWeatherTables? { region.originalWeather }
    var cullZones: [NativeWorldPlacement.CullZone]? { region.cullZones }
    var installedFirearms: [Int: [NativeISOWeaponModels.Firearm]] { region.installedFirearms }
    func weaponPickups() -> [WeaponPickup] {
        (region.population?.weaponPickups ?? []).compactMap { source in
            guard let weapon = NativeISOWeaponModels.heldWeaponID(sourceModel: source.model),
                  heldWeapons[weapon] != nil else { return nil }
            return .init(source: source, weapon: weapon)
        }
    }
    func pickupVisible(_ id: Int, at point: SIMD3<Float>, eye: SIMD3<Float>) -> Bool {
        let offset = point - eye
        let horizontalSquared = offset.x * offset.x + offset.y * offset.y
        let modelDistance = region.weaponAssets.pickupDrawDistances[id] ?? 45
        return horizontalSquared < 100 * 100 && simd_length_squared(offset) < modelDistance * modelDistance
    }

    func goodiePickups() -> [NativeOriginalZoneInitialization.GoodiePickup] {
        (region.population?.goodiePickups ?? []).filter { goodieModels[$0.kind.model] != nil }
    }
    var installedMeleeWeapons: [Int: NativeMeleeDefinitions.OriginalWeapons.Weapon] { region.weaponAssets.originalMelee }
    var installedUnarmedMelee: NativeMeleeDefinitions.OriginalUnarmed? { region.weaponAssets.unarmedMelee }
    var installedFightingStyles:NativeMeleeDefinitions.OriginalFightingStyles? {region.weaponAssets.fightingStyles}
    var installedWeaponIcons: [Int: CGImage] { region.weaponAssets.icons }
    private(set) var roadCars: [String: NativeInstalledRoadCar]
    private let device: MTLDevice
    private let vehicleLoader = DispatchQueue(label: "zgtasa.installed-vehicles", qos: .userInitiated)
    private static let vehicleCacheBudget = 48 << 20
    private let vehicleMods: VehicleModProfile
    private let personalResources: NativePersonalModLibrary.OfflineResources
    private let personalCollisions: [String: NativeRenderWareCollision.Model]

    private struct VehicleModProfile {
        let resources: NativePersonalModLibrary.OfflineResources
        let shared: [String: NativeRenderWareTXD.Texture]
        let handling: [String: NativeOriginalVehicleHandling]

        init(_ resources: NativePersonalModLibrary.OfflineResources) {
            self.resources = resources
            shared = (try? resources.textureSource(for: "models/generic/vehicle.txd")?.textures()) ?? [:]
            handling = resources.vehicleHandlingRows()
        }

        static func cost(_ asset: NativeISOVehicleInstallation.Asset) -> Int {
            (asset.plan.meshByteCount + asset.plan.textureByteCount) * 2 + (asset.physicsInputs?.dff.count ?? 0)
        }

        private func bind(_ asset: NativeISOVehicleInstallation.Asset, device: MTLDevice) throws -> NativeInstalledRoadCar {
            if let row = handling[asset.handlingIdentifier.lowercased()], let tuned = asset.applyingHandling(row),
               let car = try? NativeInstalledRoadCar(source: tuned, device: device), car.physics != nil, car.warning == nil {
                return car
            }
            return try NativeInstalledRoadCar(source: asset, device: device)
        }

        func upload(_ stock: NativeISOVehicleInstallation.Asset, device: MTLDevice,
                    maximumBytes: Int, overrideBudget: Int) throws -> (NativeInstalledRoadCar, Int)? {
            let stockBytes = Self.cost(stock)
            let fixedBytes = stockBytes - stock.plan.textureByteCount * 2
            guard (1...maximumBytes).contains(stockBytes) else { return nil }
            let own = (try? resources.textureSource(for: stock.textureName + ".txd")?.textures()) ?? [:]
            if overrideBudget > 0, let source = resources.vehicleSource(named: stock.modelName),
               let input = try? source.contents(),
               let modified = try? stock.replacingModel(input.model, dictionary: input.dictionary,
                                                        ownOverrides: own, sharedOverrides: shared),
               Self.cost(modified) <= overrideBudget,
               let car = try? bind(modified, device: device),
               car.physics != nil, car.warning == nil {
                return (car, Self.cost(modified))
            }
            if fixedBytes < overrideBudget {
                let available = (overrideBudget - fixedBytes) / 2
                if let modified = stock.replacingTextures(own: own, shared: shared, maximumTextureBytes: available),
                   let car = try? bind(modified, device: device) {
                    return (car, Self.cost(modified))
                }
            }
            return (try bind(stock, device: device), stockBytes)
        }
    }
    private var streamedVehicles: [String: Int] = [:]
    private var requestedVehicles: [String] = []
    private var unavailableVehicles = Set<String>()
    private var deferredVehicles = Set<String>()
    private var loadingVehicle: String?
    var onVehicleChange: ((String, NativeInstalledRoadCar?) -> Void)?
    let heldWeapons: [Int: NativeRenderWareModel.Uploaded]
    let goodieModels: [Int: NativeRenderWareModel.Uploaded]
    let heldWeaponFlashes: [Int: NativeRenderWareModel.Uploaded]
    private let weaponFlashPipelines: NativeRenderWareModel.Pipelines?
    let doorMarker: NativeRenderWareModel.Uploaded?
    let flightCanopy: NativeRenderWarePedModel.Uploaded?
    private let installedJetpack: NativeInstalledJetpack?
    var hasJetpack: Bool { installedJetpack != nil }
    let pipelines: NativeRenderWareModel.Pipelines
    private var heading: Float = -1.2
    private var elevation: Float = 0.66
    private var zoom: Float = 1

    init(region: NativeISORegionInstallation.Region, device: MTLDevice, streaming: Bool = false,
         interiors: [String: NativeISORegionInstallation.Region] = [:], updatedEngineSounds: NativeOriginalVehicleSFX.Library? = nil,
         deferExteriorUpload: Bool = false,
         personalResources: NativePersonalModLibrary.OfflineResources = .empty,
         cancellation: NativeISOExtraction.Cancellation? = nil) throws {
        try cancellation?.check()
        self.personalResources = personalResources
        self.installedVehicleSFX = updatedEngineSounds ?? region.installedVehicleSFX
        self.region = region
        self.device = device
        let vehicleMods = VehicleModProfile(personalResources)
        self.vehicleMods = vehicleMods
        var collisionOccurrences: [String: Int] = [:]
        if personalResources.hasCollision {
            for source in [region] + Array(interiors.values) {
                for row in source.instances where source.collisions[row.modelID] != nil || source.collisionPages[row.modelID] != nil {
                    if let name = row.modelName?.lowercased() { collisionOccurrences[name, default: 0] += 1 }
                }
            }
        }
        personalCollisions = personalResources.collisionModels(occurrences: collisionOccurrences)
        guard let library = device.makeDefaultLibrary() else { throw NativeRenderWareModel.Failure.gpu("missing model shaders") }
        let modelPipelines = try NativeRenderWareModel.Pipelines(device: device, library: library, color: .bgra8Unorm)
        pipelines = modelPipelines
        waterTexture = try region.waterSurfaceTexture.map { surface in
            guard surface.hasValidLayout else { throw NativeRenderWareModel.Failure.malformed("invalid original water texture") }
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: surface.width, height: surface.height, mipmapped: false)
            guard let texture = device.makeTexture(descriptor: descriptor) else { throw NativeRenderWareModel.Failure.gpu("original water texture") }
            surface.rgba8.withUnsafeBytes { bytes in
                texture.replace(region: MTLRegionMake2D(0, 0, surface.width, surface.height),
                                mipmapLevel: 0, withBytes: bytes.baseAddress!, bytesPerRow: surface.width * 4)
            }
            return texture
        }
        var cars: [String: NativeInstalledRoadCar] = [:]
        var extraResidentBytes = Self.vehicleCacheBudget
        for id in region.installedVehicles.keys.sorted() {
            try cancellation?.check()
            guard let asset = region.installedVehicles[id] else { continue }
            let stockBytes = VehicleModProfile.cost(asset)
            if let (car, bytes) = try vehicleMods.upload(asset, device: device, maximumBytes: Int.max,
                                                        overrideBudget: stockBytes + extraResidentBytes) {
                cars[String(id)] = car
                extraResidentBytes -= max(0, bytes - stockBytes)
            }
        }
        roadCars = cars
        var weapons: [Int: NativeRenderWareModel.Uploaded] = [:]
        var flashes: [Int: NativeRenderWareModel.Uploaded] = [:]
        var weaponModBudget = 24 << 20
        for (id, stock) in region.installedWeapons.sorted(by: { $0.key < $1.key }) {
            try cancellation?.check()
            if let name = NativeISOWeaponModels.resourceName(for: id),
               let source = personalResources.source(named: name),
               let plans = try? source.weaponPlans(budget: weaponModBudget),
               let replacement = try? Self.uploadWeapon(body: plans.body, flash: plans.flash, device: device) {
                weapons[id] = replacement.body
                flashes[id] = replacement.flash
                weaponModBudget -= plans.cost
            } else {
                let weapon = try Self.uploadWeapon(body: stock, flash: region.weaponAssets.flashes[id], device: device)
                weapons[id] = weapon.body
                flashes[id] = weapon.flash
            }
        }
        heldWeapons = weapons
        heldWeaponFlashes = flashes
        weaponFlashPipelines = try flashes.isEmpty ? nil : NativeRenderWareModel.Pipelines(device: device, library: library,
                                                                                          color: .bgra8Unorm, additive: true)
        goodieModels = try region.weaponAssets.goodies.mapValues { try .init(plan: $0, device: device) }
        doorMarker = region.doorMarker.flatMap { try? NativeRenderWareModel.Uploaded(plan: $0, device: device) }
        installedJetpack = try region.weaponAssets.jetpack.map { try NativeInstalledJetpack($0, device: device) }
        flightCanopy = try region.weaponAssets.canopy.map { try .init(plan: $0, device: device, allowAccessory: true) }
        var warnings = cars.keys.sorted().compactMap { cars[$0]?.warning }
        if let issue=region.hudIssue {warnings.append("Original HUD unavailable: " + issue)}
        if let issue = region.particleIssue { warnings.append("Original particles unavailable: " + issue) }
        if let issue = region.footSoundIssue { warnings.append("Original footsteps unavailable: " + issue) }
        if let issue = region.vehicleSoundIssue { warnings.append("Original vehicle audio unavailable: " + issue) }
        exteriorGeometry = try NativeInstalledWorldGeometry(region: region, device: device, pipelines: pipelines,
            streaming: streaming, deferInitialUpload: deferExteriorUpload, personalResources: personalResources, cancellation: cancellation)
        interiorRegions = interiors
        exteriorDoorways = interiors.keys.sorted().flatMap { room -> [Doorway] in
            guard let doors = interiors[room]?.interiorDoors else { return [] }
            return doors.exteriorDoors.enumerated().map { ($0.element, doors.interior, room, $0.offset) }
        }
        interiorGeometry = try interiors.mapValues {
            try NativeInstalledWorldGeometry(region: $0, device: device, pipelines: modelPipelines,
                                             streaming: true, deferInitialUpload: true,
                                             personalResources: personalResources, cancellation: cancellation)
        }
        let filename = region.exteriorTileStartIndex == nil ? URL(fileURLWithPath: region.placementPath).lastPathComponent : "San Andreas exterior"
        let physicalCount = region.collisions.values.filter(\.hasCollisionVolumes).count + region.collisionPages.values.filter { $0.bounds != nil }.count
        let collision = physicalCount == 0 ? "" : " · \(physicalCount) collision models"
        let omitted = region.skipped.isEmpty ? "" : " · \(region.skipped.count) placements omitted"
        summary = "Rendered \(filename) · \(region.instances.count) placements · \(exteriorGeometry.totalModelCount) models\(collision)\(omitted)" + warnings.map { "\n" + $0 }.joined()
    }

    private static func uploadWeapon(body: NativeRenderWareModel.Plan, flash: NativeRenderWareModel.Plan?, device: MTLDevice)
        throws -> (body: NativeRenderWareModel.Uploaded, flash: NativeRenderWareModel.Uploaded?) {
        (try .init(plan: body, device: device), try flash.map { try .init(plan: $0, device: device) })
    }

    var hasAdditionalVehicles: Bool { !region.vehiclePages.isEmpty }

    func installedVehicleOrigin(_ model: String) -> Float? {
        if let car = roadCars[model] { return car.source.bodyOrigin }
        return Int(model).flatMap { verifiedVehicleOrigins[$0] ?? region.vehiclePages[$0]?.bodyOrigin }
    }

    /// Requested IDs are sorted nearest-first, with the local active vehicle
    /// pinned first. Point queries never run texture conversion on the draw loop.
    func streamVehicles(_ models: [String]) {
        var seen = Set<String>()
        var nearby: [String] = []
        // A server may assign the player a vehicle between ordinary streaming ticks.
        let assigned = vehicleCoordinateSession?.requestedSeatModel
        let prioritized = assigned.map { [String($0)] + models } ?? models
        let desired = prioritized.flatMap { model -> [String] in
            guard let id = Int(model), let carriage = NativeOriginalCarPhysics.carriageModel(for: id) else { return [model] }
            return [model, String(carriage)]
        }
        for model in desired {
            guard let id = Int(model), region.vehiclePages[id] != nil,
                  !unavailableVehicles.contains(model), seen.insert(model).inserted else { continue }
            nearby.append(model)
            if nearby.count == 8 { break }
        }
        if requestedVehicles != nearby {
            requestedVehicles = nearby
            deferredVehicles.removeAll()
            for model in streamedVehicles.keys.filter({ !seen.contains($0) }).sorted() {
                removeStreamedVehicle(model)
            }
        }
        loadRequestedVehicle()
    }

    private func removeStreamedVehicle(_ model: String) {
        streamedVehicles[model] = nil
        roadCars[model] = nil
        onVehicleChange?(model, nil)
    }

    private func loadRequestedVehicle() {
        guard loadingVehicle == nil,
              let model = requestedVehicles.first(where: { roadCars[$0] == nil && !unavailableVehicles.contains($0) && !deferredVehicles.contains($0) }),
              let id = Int(model), let page = region.vehiclePages[id] else { return }
        loadingVehicle = model
        let device = self.device
        let budget = Self.vehicleCacheBudget
        let protectedBytes = requestedVehicles.prefix { $0 != model }.reduce(0) { $0 + (streamedVehicles[$1] ?? 0) }
        let vehicleMods = self.vehicleMods
        vehicleLoader.async { [weak self] in
            guard self != nil else { return }
            let prepared = autoreleasepool { () -> (NativeInstalledRoadCar, Int)? in
                do {
                    // Both the CPU plan and GPU packet survive while the car
                    // is visible. Keep higher-priority vehicles resident when
                    // optional textures take more memory than the original.
                    return try vehicleMods.upload(page.load(), device: device, maximumBytes: budget,
                                                  overrideBudget: budget - protectedBytes)
                } catch { return nil }
            }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.loadingVehicle = nil
                if let (car, bytes) = prepared, let priority = self.requestedVehicles.firstIndex(of: model) {
                    var occupied = self.streamedVehicles.values.reduce(0, +)
                    for lower in self.requestedVehicles.dropFirst(priority + 1).reversed() where bytes > budget - occupied {
                        if let cost = self.streamedVehicles[lower] {
                            occupied -= cost
                            self.removeStreamedVehicle(lower)
                            self.deferredVehicles.insert(lower)
                        }
                    }
                    if bytes <= budget - occupied {
                        self.roadCars[model] = car
                        self.streamedVehicles[model] = bytes
                        self.verifiedVehicleOrigins[car.source.modelID] = car.source.bodyOrigin
                        self.onVehicleChange?(model, car)
                        self.vehicleCoordinateSession?.updateInstalledVehicleOrigin(car.source.bodyOrigin, model: car.source.modelID)
                        self.vehicleCoordinateSession?.flushServerEnter()
                    } else {
                        // Retry after the set of relevant vehicles changes.
                        self.deferredVehicles.insert(model)
                    }
                } else if prepared == nil {
                    self.unavailableVehicles.insert(model)
                    self.vehicleCoordinateSession?.flushServerEnter()
                }
            }
        }
    }

    func stream(near point: SIMD3<Float>) { geometry.stream(near: point) }
    func hasScene(near point: SIMD3<Float>, waterDrawnAtFocus: Bool) -> Bool {
        geometry.hasScene(near: point, waterDrawnAtFocus: waterDrawnAtFocus)
    }

    var hasUnavailableWorldSectors: Bool { region.unavailableSectorDescription != nil }

    func unavailableNetworkPosition(_ point: SIMD3<Float>, requiresGround: Bool) -> String {
        let coordinates = String(format: "%.1f, %.1f, %.1f", point.x, point.y, point.z)
        var reason = "The server requested (\(coordinates)) outside the available map."
        if let issue = region.unavailableSectorDescription {
            return reason + " " + issue
        }
        if let expected = region.plannedStreetCells?.count {
            reason += " Loaded \(region.cells.count) of \(expected) world sectors."
        }
        if requiresGround {
            reason += " This placement requires solid ground."
        } else if region.water == nil {
            reason += " This installation has no original water table."
        }
        return reason
    }

    /// Use the destination exterior even when the current camera is in a room.
    func exteriorSurface(at point: SIMD3<Float>, collision: NativeInstalledSectionCollision) -> NativeWorldWater.Surface? {
        region.water?.exteriorSurface(at: point, fullWorld: region.hasCompleteExteriorReceipts,
                                      within: collision.containsMappedPosition)
    }

    func supportsInterior(_ area: Int) -> Bool {
        area == 0 || interiorRegions.values.contains { Int($0.interiorDoors?.interior.destinationArea ?? 0) == area }
    }

    func interiorRoom(in area: Int, near point: SIMD3<Float>, preferred: String?) -> String? {
        func distance(to room: NativeISORegionInstallation.Region) -> Float? {
            guard let doors = room.interiorDoors, Int(doors.interior.destinationArea) == area,
                  let cell = room.cells.first else { return nil }
            let offset = point - cell.center
            guard abs(offset.z) <= cell.radius,
                  simd_length_squared(SIMD2(offset.x, offset.y)) <= cell.radius * cell.radius else { return nil }
            return simd_length_squared(offset)
        }
        if let preferred {
            guard let room = interiorRegions[preferred], distance(to: room) != nil else { return nil }
            return preferred
        }
        // A server sends a numeric area and position. More than one original room can share the area.
        var nearest: (id: String, distance: Float)?
        for (id, room) in interiorRegions {
            guard let candidate = distance(to: room) else { continue }
            if let nearest, candidate > nearest.distance || (candidate == nearest.distance && id >= nearest.id) { continue }
            nearest = (id, candidate)
        }
        return nearest?.id
    }

    var interiorSky: UInt8? { activeInteriorDoors?.interior.sky }

    func hospitalForFreeRoam(deathAt point: SIMD3<Float>) -> NativeOriginalZoneInitialization.HospitalRestart? {
        var exteriorPoint = point
        if let doors = activeInteriorDoors, let streetDoor = activeStreetDoor {
            exteriorPoint += streetDoor.entrance - doors.interior.exit
        }
        // This standalone mode opens all three cities from the start.
        return region.population?.hospital(near: exteriorPoint, unlockedCityProgress: 2)
    }

    func policeStationForFreeRoam(near point: SIMD3<Float>) -> NativeOriginalZoneInitialization.RestartPoint? {
        region.population?.policeStation(near: point, unlockedCityProgress: 2)
    }

    func interiorDoorway(near point: SIMD3<Float>) -> Doorway? {
        if let doors = activeInteriorDoors {
            guard let streetDoor = activeStreetDoor else { return nil }
            return (doors.interior, streetDoor, nil, activeExteriorDoor)
        }
        return exteriorDoorways.min {
            simd_distance_squared($0.door.entrance, point) < simd_distance_squared($1.door.entrance, point)
        }
    }

    func activateInterior(_ room: String?, via exteriorDoor: Int, warmStreet: Bool) {
        if let room {
            guard let cell = interiorRegions[room]?.cells.first, let scene = interiorGeometry[room] else {
                preconditionFailure("Unverified installed room")
            }
            scene.stream(near: cell.center)
        }
        if let previous = activeRoom, previous != room { interiorGeometry[previous]?.evictScene() }
        activeRoom = room
        activeExteriorDoor = activeInteriorDoors?.exteriorDoors.indices.contains(exteriorDoor) == true ? exteriorDoor : 0
        if warmStreet, let door = activeStreetDoor {
            // Prepare the actual return street in the background while the room is active.
            exteriorGeometry.stream(near: door.exit)
        }
    }

    func registerCollision(in world: SwiftRapierWorld?, streaming: Bool = false, room: String? = nil) throws -> NativeInstalledSectionCollision? {
        let source: NativeISORegionInstallation.Region
        if let room {
            guard let installed = interiorRegions[room] else { return nil }
            source = installed
        } else { source = region }
        guard !source.collisions.isEmpty || !source.collisionPages.isEmpty else { return nil } // Earlier visual-only installation.
        guard let world else { throw NativeRenderWareCollisionWorld.Failure.bridge("local physics world") }
        let collision = try NativeInstalledSectionCollision(world: world, instances: source.instances,
                                                           sourceSlots: source.sourceSlots, collisions: source.collisions, collisionPages: source.collisionPages,
                                                           overrides: personalCollisions,
                                                           walkingAreas: source.cells.map { ($0.center, $0.radius) },
                                                           usesAuthoredFootprintCoverage: source.hasCompleteExteriorReceipts,
                                                           streamingNear: streaming ? source.cells.first?.center : nil,
                                                           acceptsVisualOnlyPlacements: room != nil)
        guard world.step() else { throw NativeRenderWareCollisionWorld.Failure.bridge("section broad phase") }
        return collision
    }

    func orbit(horizontal: Float, vertical: Float) {
        heading -= horizontal
        elevation = max(-1.35, min(1.5, elevation + vertical))
    }

    func magnify(by scale: Float) {
        guard scale.isFinite, scale > 0 else { return }
        zoom = max(0.06, min(3, zoom / scale))
    }

    func camera(aspect: Float, verticalFov: Float) -> NativeSAMPGameCamera.Pose {
        let halfFov = verticalFov * Float.pi / 360
        let narrow = atan(tan(halfFov) * min(1, aspect))
        let distance = 1.05 * geometry.radius * zoom / sin(narrow)
        let axis = SIMD3(cos(heading) * cos(elevation), sin(heading) * cos(elevation), sin(elevation))
        return .init(eye: geometry.center + distance * axis, target: geometry.center)
    }

    func encode(encoder: MTLRenderCommandEncoder, matrix: simd_float4x4, eye: SIMD3<Float>, hour: Float,
                textureAnimationSeconds: Float = 0, environment: NativeRenderWareModel.Environment = .init()) throws {
        try geometry.encode(encoder: encoder, matrix: matrix, eye: eye, hour: hour,
                            textureAnimationSeconds: textureAnimationSeconds, environment: environment)
    }

    @discardableResult
    func encodeHeldWeapon(_ id: Int, encoder: MTLRenderCommandEncoder, matrix: simd_float4x4,
                          transform: simd_float4x4, opacity: Float, barrel: NativeMinigunBarrel? = nil,
                          lighting: NativeWorldEnvironment.ModelLighting? = nil,
                          environment: NativeRenderWareModel.Environment = .init()) throws -> Bool {
        guard let model = heldWeapons[id] else { return false }
        for index in model.plan.draws.indices {
            let instance = model.plan.instances[model.plan.draws[index].instance]
            let rotation = id == 38 && instance.frameName?.lowercased() == "minigun2"
                ? barrel?.correction(frame: instance.frameTransform) ?? matrix_identity_float4x4 : matrix_identity_float4x4
            var overrides = NativeRenderWareModel.DrawOverrides(transform: rotation, tint: SIMD4(1, 1, 1, opacity))
            if let lighting {
                overrides.alphaCutoff=20 / 255
                overrides.ambient=lighting.ambient
                overrides.diffuse=lighting.diffuse
                overrides.ambientColor=lighting.ambientColor
                overrides.lightDirection=lighting.direction
                overrides.extraLights=lighting.extraLights
            }
            try model.encode(drawIndex: index, encoder: encoder, pipelines: pipelines,
                             viewProjection: matrix, modelTransform: transform, overrides: overrides, environment: environment)
        }
        return true
    }

    @discardableResult
    func encodeGoodie(_ kind: NativeOriginalZoneInitialization.Goodie, encoder: MTLRenderCommandEncoder,
                      matrix: simd_float4x4, transform: simd_float4x4) throws -> Bool {
        try encodePickup(goodieModels[kind.model], encoder: encoder, matrix: matrix, transform: transform)
    }

    func encodeDroppedJetpack(encoder: MTLRenderCommandEncoder, matrix: simd_float4x4,
                              transform: simd_float4x4) throws -> Bool {
        try encodePickup(installedJetpack?.mesh, encoder: encoder, matrix: matrix, transform: transform)
    }

    private func encodePickup(_ model: NativeRenderWareModel.Uploaded?, encoder: MTLRenderCommandEncoder,
                              matrix: simd_float4x4, transform: simd_float4x4) throws -> Bool {
        guard let model else { return false }
        for index in model.plan.draws.indices {
            try model.encode(drawIndex: index, encoder: encoder, pipelines: pipelines,
                             viewProjection: matrix, modelTransform: transform)
        }
        return true
    }

    @discardableResult
    func encodeWeaponFlash(_ id: Int, encoder: MTLRenderCommandEncoder, matrix: simd_float4x4,
                           transform: simd_float4x4, opacity: Float) throws -> Bool {
        guard let model = heldWeaponFlashes[id], let weaponFlashPipelines else { return false }
        let overrides = NativeRenderWareModel.DrawOverrides(tint: SIMD4(1, 1, 1, opacity), blendOverride: true)
        for index in model.plan.draws.indices {
            try model.encode(drawIndex: index, encoder: encoder, pipelines: weaponFlashPipelines,
                             viewProjection: matrix, modelTransform: transform, overrides: overrides)
        }
        return true
    }

    func encodeJetpack(_ jet: NativeFlightAnimation.Jet, encoder: MTLRenderCommandEncoder, matrix: simd_float4x4,
                       transform: simd_float4x4, opacity: Float,
                       lighting: NativeWorldEnvironment.ModelLighting? = nil,
                       environment: NativeRenderWareModel.Environment = .init(),
                       exhaust: (simd_float4x4) -> Void) throws -> Bool {
        guard let installedJetpack, jet.visible else { return false }
        try installedJetpack.encode(jet, encoder: encoder, pipelines: pipelines,
                                    matrix: matrix, transform: transform, opacity: opacity,
                                    lighting: lighting, environment: environment, exhaust: exhaust)
        return true
    }
}


extension NativeSAMPWorldConnection {
    /// Bind only peds and models restored from the same verified installation
    /// that the full Metal world will draw. The RakNet socket is still closed.
    @discardableResult
    func installOriginalResources(region: NativeISORegionInstallation.Region,
                                  avatar: NativeISOAvatarInstallation.Avatar, vehicleOrigins: [Int: Float]) throws -> NativeSAMPSkinCatalog {
        var names = region.pedestrianPages.mapValues { $0.entry.model }
        names.merge(avatar.peers.mapValues(\.modelName)) { _, resident in resident }
        names[avatar.modelID] = avatar.modelName
        let skins = try NativeSAMPSkinCatalog(installedModels: names, femaleActivity: region.pedestrianFemaleActivity,
                                              hasCompositePlayer: avatar.peers[0]?.modelName == "null")
        let coordinates = try NativeSAMPVehicleCoordinates(installedOrigins: vehicleOrigins)
        guard bindOriginalMetadata(skins: skins, coordinates: coordinates) else {
            throw NativeRenderWareModel.Failure.malformed("The original ISO resources must be bound before connecting to the server.")
        }
        return skins
    }
}
