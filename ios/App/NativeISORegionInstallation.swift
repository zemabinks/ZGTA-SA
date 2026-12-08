// SPDX-License-Identifier: AGPL-3.0-only
import CryptoKit
import Darwin
import Foundation
import simd

/// Durable map section with separate authored visual and collision resources. Keeps original placement ordinals for LOD links;
/// registration with physics and admission as a complete playable world are separate.
enum NativeISORegionInstallation {
    struct Source: Codable, Hashable {
        let sourcePath: String
        let originalSlot: Int
    }
    struct Cell: Codable, Equatable {
        let center: SIMD3<Float>
        let radius: Float
    }
    struct Hours: Codable, Equatable {
        let on: Int
        let off: Int

        var valid: Bool { (0...24).contains(on) && (0...24).contains(off) }

        func contains(_ hour: Float) -> Bool {
            guard hour.isFinite else { return false }
            let remainder = hour.truncatingRemainder(dividingBy: 24)
            let value = remainder < 0 ? remainder + 24 : remainder
            if on > off { return value >= Float(on) || value < Float(off) }
            return value >= Float(on) && value < Float(off)
        }
    }

    struct Omission: Codable {
        let source: Source
        let modelID: Int
        let reason: String
    }
    struct ParkedGenerator: Codable, Equatable {
        let source: Source
        let car: NativeWorldStreamIPL.CarGenerator
    }
    struct OriginalInterior {
        let id: String
        let name: String
        let doorName: String
        let area: UInt8
        let insideText: String
        let outsideText: String?
        let firstPlacement: String
        let radius: Float
        let placementCount: ClosedRange<Int>
        let solidModel: Int
        var additionalStreams: [String] = []
        var additionalExteriorPaths: [String] = []
        var expectedExteriorDoors: Int? = nil

        var filename: String { "installed-original-" + id + "-v1.zgta" }
        var placementMembers: [String] { [firstPlacement] + additionalStreams }
        var exteriorPaths: [String] { [outsideText].compactMap { $0 } + additionalExteriorPaths }
        var exteriorDoorCount: Int { expectedExteriorDoors ?? exteriorPaths.count }

        static let house = Self(id: "carl-house", name: "Johnson house", doorName: "CARLS", area: 3,
            insideText: "data/maps/interior/int_la.ipl", outsideText: "data/maps/la/lae2.ipl",
            firstPlacement: "int_la_stream1.ipl", radius: 32, placementCount: 36...64, solidModel: 14476)
        static let barber = Self(id: "reeces-barber", name: "Reece’s barbershop", doorName: "BARBERS", area: 2,
            insideText: "data/maps/interior/gen_int5.ipl", outsideText: "data/maps/la/lae.ipl",
            firstPlacement: "gen_int5_stream0.ipl", radius: 27, placementCount: 11...11, solidModel: 18003)
        static let sharedBarber = Self(id: "shared-barber", name: "shared barbershop", doorName: "BARBER2", area: 3,
            insideText: "data/maps/interior/gen_int5.ipl", outsideText: "data/maps/la/law.ipl",
            firstPlacement: "gen_int5_stream3.ipl", radius: 27, placementCount: 28...28, solidModel: 18082,
            additionalExteriorPaths: ["data/maps/sf/sfs.ipl", "data/maps/country/countryn.ipl",
                                      "data/maps/country/countrye.ipl", "data/maps/vegas/vegasw.ipl"])
        static let subUrban = Self(id: "sub-urban", name: "Sub Urban", doorName: "LACS1", area: 1,
            insideText: "data/maps/interior/gen_int5.ipl", outsideText: "data/maps/la/lae.ipl",
            firstPlacement: "gen_int5_stream5.ipl", radius: 27, placementCount: 122...122, solidModel: 18024,
            additionalStreams: ["gen_int5_stream4.ipl"],
            additionalExteriorPaths: ["data/maps/sf/sfs.ipl", "data/maps/vegas/vegasn.ipl"], expectedExteriorDoors: 3)
        static let prolaps = Self(id: "prolaps", name: "Prolaps", doorName: "CSSPRT", area: 3,
            insideText: "data/maps/interior/gen_int5.ipl", outsideText: "data/maps/la/law2.ipl",
            firstPlacement: "gen_int5_stream6.ipl", radius: 27, placementCount: 107...107, solidModel: 18025,
            additionalExteriorPaths: ["data/maps/vegas/vegasn.ipl"], expectedExteriorDoors: 2)
        static let binco = Self(id: "binco", name: "Binco", doorName: "CSCHP", area: 15,
            insideText: "data/maps/interior/gen_int5.ipl", outsideText: "data/maps/la/lae2.ipl",
            firstPlacement: "gen_int5_stream6.ipl", radius: 27, placementCount: 86...86, solidModel: 18026,
            additionalStreams: ["gen_int5_stream4.ipl", "gen_int5_stream5.ipl"],
            additionalExteriorPaths: ["data/maps/sf/sfw.ipl", "data/maps/vegas/vegass.ipl", "data/maps/vegas/vegasw.ipl"], expectedExteriorDoors: 4)
        static let zip = Self(id: "zip", name: "Zip", doorName: "CLOTHGP", area: 18,
            insideText: "data/maps/interior/gen_int5.ipl", outsideText: "data/maps/la/lan2.ipl",
            firstPlacement: "gen_int5_stream4.ipl", radius: 32, placementCount: 225...225, solidModel: 18030,
            additionalStreams: ["gen_int5_stream6.ipl"],
            additionalExteriorPaths: ["data/maps/sf/sfe.ipl", "data/maps/vegas/vegase.ipl", "data/maps/vegas/vegasw.ipl"], expectedExteriorDoors: 4)
        static let didierSachs = Self(id: "didier-sachs", name: "Didier Sachs", doorName: "CSEXL", area: 14,
            insideText: "data/maps/interior/gen_int5.ipl", outsideText: "data/maps/la/law2.ipl",
            firstPlacement: "gen_int5_stream6.ipl", radius: 27, placementCount: 34...34, solidModel: 18031, expectedExteriorDoors: 1)
        // The CHANGER entrances in the original save houses are themselves indoors.
        static let changingRoom = Self(id: "changing-room", name: "changing room", doorName: "CHANGER", area: 14,
            insideText: "data/maps/interior/gen_int5.ipl", outsideText: nil,
            firstPlacement: "gen_int5_stream5.ipl", radius: 9, placementCount: 12...12, solidModel: 18088)
        static let victim = Self(id: "victim", name: "Victim", doorName: "CSDESGN", area: 5,
            insideText: "data/maps/interior/gen_int5.ipl", outsideText: "data/maps/la/law2.ipl",
            firstPlacement: "gen_int5_stream5.ipl", radius: 27, placementCount: 6...6, solidModel: 18008,
            additionalExteriorPaths: ["data/maps/sf/sfe.ipl", "data/maps/vegas/vegasn.ipl"], expectedExteriorDoors: 3)
        static let groveGym = Self(id: "grove-gym", name: "Ganton gym", doorName: "GYM1", area: 5,
            insideText: "data/maps/interior/gen_int3.ipl", outsideText: "data/maps/la/lae2.ipl",
            firstPlacement: "gen_int3_stream0.ipl", radius: 27, placementCount: 16...16, solidModel: 14824)
        static let losSantosPolice = Self(id: "los-santos-police", name: "Los Santos police station", doorName: "POLICE1", area: 6,
            insideText: "data/maps/interior/gen_int4.ipl", outsideText: "data/maps/la/lan.ipl",
            firstPlacement: "gen_int4_stream1.ipl", radius: 27, placementCount: 45...45, solidModel: 14846,
            additionalStreams: ["gen_int4_stream2.ipl"], additionalExteriorPaths: ["data/maps/country/countrye.ipl"])
        static let convenienceStore = Self(id: "large-convenience-store", name: "24/7 store", doorName: "X7_11B", area: 18,
            insideText: "data/maps/interior/gen_int1.ipl", outsideText: "data/maps/la/las.ipl",
            firstPlacement: "data/maps/interior/gen_int1.ipl", radius: 27, placementCount: 15...15, solidModel: 14667,
            additionalExteriorPaths: ["data/maps/la/lawn.ipl", "data/maps/vegas/vegasn.ipl"], expectedExteriorDoors: 4)
        static let smallConvenienceStore = Self(id: "small-convenience-store", name: "small 24/7 store", doorName: "X7_11S", area: 6,
            insideText: "data/maps/interior/gen_int1.ipl", outsideText: "data/maps/la/lan.ipl",
            firstPlacement: "data/maps/interior/gen_int1.ipl", radius: 27, placementCount: 15...15, solidModel: 14665,
            additionalExteriorPaths: ["data/maps/country/countn2.ipl", "data/maps/country/countrys.ipl",
                                      "data/maps/vegas/vegasn.ipl", "data/maps/vegas/vegasw.ipl"], expectedExteriorDoors: 8)
        // The San Fierro floor mesh is correctly placed over 30 metres from its ENEX target.
        static let sanFierroGym = Self(id: "san-fierro-gym", name: "San Fierro gym", doorName: "GYM2", area: 6,
            insideText: "data/maps/interior/gen_int3.ipl", outsideText: "data/maps/sf/sfs.ipl",
            firstPlacement: "gen_int3_stream0.ipl", radius: 32, placementCount: 15...15, solidModel: 14789)
        static let lasVenturasGym = Self(id: "las-venturas-gym", name: "Las Venturas gym", doorName: "GYM3", area: 7,
            insideText: "data/maps/interior/gen_int3.ipl", outsideText: "data/maps/vegas/vegasw.ipl",
            firstPlacement: "gen_int3_stream0.ipl", radius: 27, placementCount: 16...16, solidModel: 14794)
        static let losSantosTattoo = Self(id: "los-santos-tattoo", name: "Los Santos tattoo shop", doorName: "TATTOO", area: 16,
            insideText: "data/maps/interior/gen_int1.ipl", outsideText: "data/maps/la/lae.ipl",
            firstPlacement: "data/maps/interior/gen_int1.ipl", radius: 27, placementCount: 9...9, solidModel: 14682,
            additionalExteriorPaths: ["data/maps/la/las2.ipl"])
        static let sanFierroTattoo = Self(id: "san-fierro-tattoo", name: "San Fierro tattoo shop", doorName: "TATTO2", area: 17,
            insideText: "data/maps/interior/gen_int1.ipl", outsideText: "data/maps/sf/sfs.ipl",
            firstPlacement: "data/maps/interior/gen_int1.ipl", radius: 27, placementCount: 9...9, solidModel: 14664)
        static let lasVenturasTattoo = Self(id: "las-venturas-tattoo", name: "Las Venturas tattoo shop", doorName: "TATTO3", area: 3,
            insideText: "data/maps/interior/gen_int1.ipl", outsideText: "data/maps/vegas/vegasw.ipl",
            firstPlacement: "data/maps/interior/gen_int1.ipl", radius: 27, placementCount: 9...9, solidModel: 14689)
        static let ammuNationRange = Self(id: "ammu-nation-range", name: "Ammu-Nation with range", doorName: "AMMUN1", area: 1,
            insideText: "data/maps/interior/gen_int5.ipl", outsideText: "data/maps/la/lan2.ipl",
            firstPlacement: "gen_int5_stream5.ipl", radius: 27, placementCount: 38...38, solidModel: 18033,
            additionalExteriorPaths: ["data/maps/sf/sfs.ipl"])
        static let additional: [Self] = [.sharedBarber, .subUrban, .prolaps, .binco, .zip, .didierSachs, .victim,
                                         .groveGym, .losSantosPolice, .convenienceStore, .smallConvenienceStore,
                                         .sanFierroGym, .lasVenturasGym, .losSantosTattoo,
                                         .sanFierroTattoo, .lasVenturasTattoo, .ammuNationRange, .changingRoom]
        static let supported: [Self] = [.house, .barber] + additional
    }

    struct InteriorDoors: Codable {
        let exterior: NativeWorldPlacement.EntryExit?
        let interior: NativeWorldPlacement.EntryExit
        var additionalExteriors: [NativeWorldPlacement.EntryExit]? = nil
        var exteriorDoors: [NativeWorldPlacement.EntryExit] { [exterior].compactMap { $0 } + (additionalExteriors ?? []) }

        func isValid(for original: OriginalInterior) -> Bool {
            func valid(_ door: NativeWorldPlacement.EntryExit) -> Bool {
                door.name == original.doorName && (0.1...8).contains(door.entranceSize.x) && (0.1...8).contains(door.entranceSize.y) &&
                    door.entranceAngle.isFinite && door.exitHeadingDegrees.isFinite &&
                    simd_length_squared(door.entrance - door.exit) < 100
            }
            let outside = exteriorDoors
            return (exterior == nil) == original.exteriorPaths.isEmpty &&
                outside.count <= original.exteriorDoorCount && Set(outside.map(\.entrance)).count == outside.count &&
                outside.allSatisfy { valid($0) && $0.destinationArea == 0 && $0.flags & 4 != 0 && $0.entrance.z < 100 } &&
                valid(interior) && interior.destinationArea == original.area && (950...1100).contains(interior.entrance.z)
        }
    }
    struct CollisionPage {
        let file: NativeISOModelInstallation.ReceiptFile
        let offset: UInt64
        let bytes: Int
        let sha256: String
        let name: String
        let bounds: NativeWorldFootprint.Bounds?

        func model() throws -> NativeRenderWareCollision.Model {
            let raw = try file.read(bytes, at: offset)
            guard NativeISORegionInstallation.digest(raw) == sha256 else {
                throw NativeISOExtraction.Failure.invalid("Original collision page changed during gameplay.")
            }
            let models = try NativeRenderWareCollision.decode(raw)
            guard models.count == 1, let model = models.first, model.name?.lowercased() == name.lowercased(),
                  model.hasCollisionVolumes || model.isAuthoredNonSolid,
                  NativeWorldFootprint.physicalBounds(of: model) == bounds else {
                throw NativeISOExtraction.Failure.invalid("Invalid original collision page identity.")
            }
            return model
        }
    }
    struct RigidAnimation {
        private typealias Failure = NativeRenderWareModel.Failure
        private let library: NativeSkeletalAnimationLibrary
        private let clip: String
        private let duration: Double
        private let frames: [NativeRenderWareDFF.Frame]
        private let order: [Int]
        private let scales: [SIMD3<Float>]
        private let frameByInstance: [Int]
        private let inverseRest: [simd_float4x4]
        let sweepRadius: Float

        init(original data: Data, group: String, name: String, model: NativeRenderWareDFF, plan: NativeRenderWareModel.Plan,
             cancellation: NativeISOExtraction.Cancellation?) throws {
            let frames = model.frames
            guard (1...64).contains(frames.count) else { throw Failure.malformed("original object's frame count") }
            self.frames = frames
            var names: [String:Int] = [:]
            for (index, frame) in frames.enumerated() {
                if let name = frame.name?.lowercased(), !name.isEmpty {
                    guard names.updateValue(index, forKey: name) == nil else { throw Failure.malformed("duplicate original object frame") }
                }
            }
            let converted = try NativeIFPAnimation.rigidObjectClip(data, group: group, model: name, frameSlots: names, cancellation: cancellation)
            let clip = group + "/" + name
            guard let library = NativeSkeletalAnimationLibrary(data: converted.clp1, requiresPedestrianRoot: false),
                  let seconds = library.duration(of: clip), seconds > 0 else { throw Failure.malformed("original object animation clip") }
            self.library = library; self.clip = clip; duration = Double(seconds)
            var ordered: [Int] = [], ready = Set<Int>()
            while ordered.count < frames.count {
                let previous = ordered.count
                for i in frames.indices where !ready.contains(i) && (frames[i].parent < 0 || ready.contains(frames[i].parent)) {
                    ready.insert(i); ordered.append(i)
                }
                guard previous < ordered.count else { throw Failure.malformed("original object frame hierarchy") }
            }
            order = ordered
            let scales = try frames.map { frame in
                let c = frame.localTransform.columns
                let a = SIMD3(c.0.x,c.0.y,c.0.z), b = SIMD3(c.1.x,c.1.y,c.1.z), c2 = SIMD3(c.2.x,c.2.y,c.2.z)
                let scale = SIMD3(simd_length(a),simd_length(b),simd_length(c2))
                guard (0..<3).allSatisfy({ scale[$0].isFinite && scale[$0] > 1e-6 }),
                      abs(simd_dot(a/scale.x,b/scale.y)) < 1e-3, abs(simd_dot(a/scale.x,c2/scale.z)) < 1e-3,
                      abs(simd_dot(b/scale.y,c2/scale.z)) < 1e-3, simd_dot(simd_cross(a,b),c2) > 0 else {
                    throw Failure.malformed("original object frame contains a non-rigid transform")
                }
                return scale
            }
            self.scales = scales
            let frameByInstance = plan.instances.map { model.atomics[$0.sourceAtomic].frame }
            self.frameByInstance = frameByInstance
            inverseRest = try frames.map { frame in
                let determinant = simd_determinant(frame.worldTransform)
                guard determinant.isFinite, abs(determinant) > 1e-10 else { throw Failure.malformed("original object rest transform") }
                return simd_inverse(frame.worldTransform)
            }
            let maxTranslations = library.maximumTrackTranslations(clip)
            var radius = [Float](repeating: 0, count: frames.count), worldScale = [Float](repeating: 1, count: frames.count)
            for i in ordered {
                let parent = frames[i].parent, rest = frames[i].localTransform.columns.3
                let reach = max(simd_length(SIMD3(rest.x,rest.y,rest.z)), maxTranslations[i] ?? 0)
                let parentScale = parent < 0 ? 1 : worldScale[parent]
                radius[i] = (parent < 0 ? 0 : radius[parent]) + reach * parentScale
                worldScale[i] = parentScale * max(scales[i].x,scales[i].y,scales[i].z)
            }
            let meshRadii = plan.geometries.map { mesh in mesh.vertices.map { simd_length($0.position) }.max() ?? 0 }
            let sweep = plan.instances.indices.map { i -> Float in
                let f = frameByInstance[i]
                return radius[f] + worldScale[f] * meshRadii[plan.instances[i].geometry]
            }.max() ?? 0
            guard sweep.isFinite, sweep > 0, sweep <= 8192 else { throw Failure.malformed("original object animation bounds") }
            sweepRadius = sweep
        }

        func localOverrides(at seconds: Float) -> [simd_float4x4] {
            let time = seconds.isFinite ? Double(max(0,seconds)).truncatingRemainder(dividingBy: duration) : 0
            var local = frames.map(\.localTransform)
            for sample in library.originalSamples(clip, at: time) {
                var matrix = simd_float4x4(simd_quatf(vector: simd_normalize(sample.turn)))
                let scale = scales[sample.bone]
                matrix.columns.0 *= scale.x; matrix.columns.1 *= scale.y; matrix.columns.2 *= scale.z
                matrix.columns.3 = sample.place.map { SIMD4($0,1) } ?? local[sample.bone].columns.3
                local[sample.bone] = matrix
            }
            for i in order where frames[i].parent >= 0 { local[i] = local[frames[i].parent] * local[i] }
            return frameByInstance.map { local[$0] * inverseRest[$0] }
        }
    }

    struct Region {
        var originalSourceID: String? = nil
        let placementPath: String
        private(set) var models: [Int: NativeRenderWareModel.Plan]
        var modelPages: [Int: NativeISOModelInstallation.ModelPage] = [:]
        var rigidAnimations: [Int: RigidAnimation] = [:]
        var dictionaryPages: [String: NativeISOModelInstallation.DictionaryPage] = [:]
        private(set) var instances: [NativeWorldPlacement.Instance]
        private(set) var sourceSlots: [Int]
        private(set) var collisions: [Int: NativeRenderWareCollision.Model]
        var collisionPages: [Int: CollisionPage] = [:]
        let walkingAvatarReceipt: Data?
        private(set) var sources: [Source]
        let cell: Cell?
        private(set) var skipped: [Omission]
        private(set) var textureDictionaryIDs: [Int: String]
        let water: NativeWorldWater?
        var waterSurfaceTexture: NativeWorldWater.SurfaceTexture? = nil
        var originalWeather: NativeOriginalWeatherTables? = nil
        var cullZones: [NativeWorldPlacement.CullZone]? = nil
        let environment: NativeWorldEnvironment?
        let roadPaths: NativeOriginalPathGraph?
        private(set) var tagModelIDs: Set<Int>
        private(set) var visibilityHours: [Int: Hours]
        private(set) var lodBySource: [Source: NativeISOLODInstallation.Asset]
        private(set) var cells: [Cell]
        private(set) var geometryIDs: [Int: String]
        private(set) var modelSourceIDs: [Int: String]
        private(set) var parkedGenerators: [ParkedGenerator]
        let additionalReceiptIDs: [String]
        let adjacentReceiptID: String?
        var placementGroups: [String]? = nil
        var plannedStreetCells: [Cell]? = nil
        var unavailableSectorDescription: String? = nil
        var exteriorTileStartIndex: Int? = nil
        var sectorPacks: [NativeISOGeographicSection.SectorPack]? = nil
        var interiorDoors: InteriorDoors? = nil
        var houseImportIssue: String? = nil
        var houseReceipt: InteriorReceipt? = nil
        var barberReceipt: InteriorReceipt? = nil
        var additionalInteriorReceipts: [String: InteriorReceipt] = [:]
        var doorMarker: NativeRenderWareModel.Plan? = nil
        func receipt(for room: OriginalInterior) -> InteriorReceipt? {
            switch room.id {
            case OriginalInterior.house.id: return houseReceipt
            case OriginalInterior.barber.id: return barberReceipt
            default: return additionalInteriorReceipts[room.id]
            }
        }
        var hasCompleteExteriorReceipts: Bool {
            exteriorTileStartIndex != nil && plannedStreetCells?.count == cells.count
        }
        let radarTiles: [Int: Data]
        let installedFootSFX: NativeOriginalFootSFX.Library?
        let originalHUD: NativeOriginalGameplayHUD.Assets?
        var originalParticles: NativeOriginalParticleResources.Assets? = nil
        var particleIssue: String? = nil
        let hudIssue: String?
        let footSoundIssue: String?
        let vehicleSoundIssue: String?
        let installedVehicleSFX: NativeOriginalVehicleSFX.Library?
        let installedVehicles: [Int: NativeISOVehicleInstallation.Asset]
        let vehiclePages: [Int: NativeISOVehicleInstallation.Page]
        var pedestrianPages: [Int: NativeISOAvatarInstallation.PedestrianPage] = [:]
        var pedestrianHeadingRates: [String: Double] = [:]
        var pedestrianTypes: [String: String] = [:]
        var pedestrianFemaleActivity: [Int: String] = [:]
        var population: NativeOriginalPopulationTables? = nil
        var originalTrainTracks: NativeTrainTracks? = nil
        let weaponAssets: NativeISOWeaponModels.Installed
        var installedWeapons: [Int: NativeRenderWareModel.Plan] { weaponAssets.plans }
        var installedFirearms: [Int: [NativeISOWeaponModels.Firearm]] { weaponAssets.rows }
        var installedVehicle: NativeISOVehicleInstallation.Asset? { installedVehicles[411] }
        var roadVehicle: NativeRenderWareModel.Plan? { installedVehicle?.plan }
        var roadVehicleColors: Data? { installedVehicle?.colors }
        var roadVehicleOrigin: Float? { installedVehicle?.bodyOrigin }
        private(set) var stagedDictionaries: [String: NativeISOGeographicSection.DictionaryOwner]

        mutating func discardStagedDictionaries() {
            stagedDictionaries.removeAll()
            dictionaryPages.removeAll()
        }
        mutating func appendVerifiedSector(_ sector: Region, placements: [(Source, NativeWorldPlacement.Instance)],
                                           generators: [ParkedGenerator]) {
            for (source, instance) in placements {
                sourceSlots.append(instances.count)
                sources.append(source)
                instances.append(instance)
            }
            parkedGenerators.append(contentsOf: generators)
            cells.append(contentsOf: sector.cells)
            models.merge(sector.models) { first, _ in first }
            modelPages.merge(sector.modelPages) { first, _ in first }
            rigidAnimations.merge(sector.rigidAnimations) { first, _ in first }
            collisions.merge(sector.collisions) { first, _ in first }
            collisionPages.merge(sector.collisionPages) { first, _ in first }
            textureDictionaryIDs.merge(sector.textureDictionaryIDs) { first, _ in first }
            tagModelIDs.formUnion(sector.tagModelIDs)
            visibilityHours.merge(sector.visibilityHours) { first, _ in first }
            lodBySource.merge(sector.lodBySource) { first, _ in first }
            modelSourceIDs.merge(sector.modelSourceIDs) { first, _ in first }
            geometryIDs.merge(sector.geometryIDs) { first, _ in first }
            if cells.count <= additionalReceiptIDs.count + 1 {
                stagedDictionaries.merge(sector.stagedDictionaries) { first, _ in first }
                dictionaryPages.merge(sector.dictionaryPages) { first, _ in first }
            } else {
                discardStagedDictionaries()
            }
        }

        mutating func finishCoverage(omissions: [Omission]) {
            skipped = omissions
        }
        init(placementPath: String, models: [Int: NativeRenderWareModel.Plan], instances: [NativeWorldPlacement.Instance], sourceSlots: [Int],
             collisions: [Int: NativeRenderWareCollision.Model], walkingAvatarReceipt: Data?, sources: [Source]? = nil, cell: Cell? = nil, skipped: [Omission] = [], textureDictionaryIDs: [Int: String] = [:], water: NativeWorldWater? = nil, environment: NativeWorldEnvironment? = nil, roadPaths: NativeOriginalPathGraph? = nil, tagModelIDs: Set<Int> = [], visibilityHours: [Int: Hours] = [:], lodBySource: [Source: NativeISOLODInstallation.Asset] = [:], cells: [Cell]? = nil, modelSourceIDs: [Int: String] = [:], geometryIDs: [Int: String] = [:], adjacentReceiptID: String? = nil, additionalReceiptIDs: [String] = [], parkedGenerators: [ParkedGenerator] = [], originalHUD: NativeOriginalGameplayHUD.Assets? = nil, hudIssue: String? = nil, installedFootSFX: NativeOriginalFootSFX.Library? = nil, footSoundIssue: String? = nil, installedVehicleSFX: NativeOriginalVehicleSFX.Library? = nil, vehicleSoundIssue: String? = nil, installedVehicles: [Int: NativeISOVehicleInstallation.Asset] = [:], vehiclePages: [Int: NativeISOVehicleInstallation.Page] = [:], weaponAssets: NativeISOWeaponModels.Installed = .init(), radarTiles: [Int: Data] = [:], stagedDictionaries: [String: NativeISOGeographicSection.DictionaryOwner] = [:]) {
            self.radarTiles = radarTiles
            self.installedVehicles = installedVehicles
            self.vehiclePages = vehiclePages
            self.weaponAssets = weaponAssets
            self.stagedDictionaries = stagedDictionaries
            self.cells = cells ?? cell.map { [$0] } ?? []
            self.modelSourceIDs = modelSourceIDs
            self.geometryIDs = geometryIDs
            self.adjacentReceiptID = adjacentReceiptID
            self.additionalReceiptIDs = additionalReceiptIDs
            self.parkedGenerators = parkedGenerators
            self.originalHUD=originalHUD;self.hudIssue=hudIssue
            self.installedFootSFX = installedFootSFX
            self.footSoundIssue = footSoundIssue
            self.installedVehicleSFX = installedVehicleSFX
            self.vehicleSoundIssue = vehicleSoundIssue
            self.tagModelIDs = tagModelIDs
            self.visibilityHours = visibilityHours
            self.lodBySource = lodBySource
            self.water = water
            self.environment = environment
            self.roadPaths = roadPaths
            self.placementPath = placementPath; self.models = models; self.instances = instances; self.sourceSlots = sourceSlots
            self.collisions = collisions; self.walkingAvatarReceipt = walkingAvatarReceipt; self.cell = cell; self.skipped = skipped; self.textureDictionaryIDs = textureDictionaryIDs
            self.sources = sources ?? sourceSlots.map { Source(sourcePath: placementPath, originalSlot: $0) }
        }

        func isVisible(modelID: Int, atHour hour: Float) -> Bool {
            visibilityHours[modelID]?.contains(hour) ?? true
        }

        /// The PC tag pipeline starts the second material at zero spray
        /// coverage. The authored first material is visible from a fresh game.
        func showsInitialMaterial(_ material: Int, of model: Int) -> Bool { material != 1 || !tagModelIDs.contains(model) }
    }

    private struct PlacedModel: Codable {
        let slot: Int
        let id: Int
        let model: String
        let dictionary: String
        let position: SIMD3<Float>
        let rotation: SIMD4<Float>
        let interior: UInt32
        let lod: Int
        let pairBytes: Int64
        let dffSHA256: String
        let txdSHA256: String
        let collisionCollection: String?
        let collisionBytes: Int?
        let collisionSHA256: String?
        var sourceMember: String? = nil
        var payloadOwner: Int? = nil
        var hours: Hours? = nil

        var stagingName: String { (sourceMember.map { $0 + "-" } ?? "") + String(slot) }
    }
    private struct Index: Codable {
        let schema: Int
        let placementPath: String
        let models: [PlacedModel]
        let avatarBytes: Int?
        let avatarSHA256: String?
        var interiorArea: UInt8? = nil
        var interiorArrival: SIMD3<Float>? = nil
        var houseDoors: InteriorDoors? = nil
    }

    private static let placementPath = "data/maps/la/lae.ipl"
    // These adjacent exterior placements share an IDE texture dictionary and
    // have distinct authored transforms and LOD targets. LOD is kept as metadata.
    private static let selectedSlots = [62, 64]
    private static let magic = Data("ZGTA-LA1".utf8)
    static let receiptName = "installed-lae-section-v1.zgta"
    static let originalHouseReceiptName = OriginalInterior.house.filename

    struct InteriorReceipt: Codable, Equatable {
        let bytes: Int64
        let sha256: String

        var isValid: Bool {
            (1...192 * 1024 * 1024).contains(bytes) && sha256.utf8.count == 64 &&
                sha256.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
        }

        func installedURL(in root: URL, for original: OriginalInterior = .house) -> URL {
            root.appendingPathComponent("original-" + original.id + "-" + sha256 + ".zgta")
        }

        fileprivate static func measure(_ file: FileHandle, bytes: Int64, cancellation: NativeISOExtraction.Cancellation?) throws -> Self {
            guard (1...192 * 1024 * 1024).contains(bytes) else { throw fail("Invalid original house size.") }
            var hash = SHA256()
            var remaining = bytes
            while remaining > 0 {
                if cancellation?.isCancelled == true { throw NativeISOExtraction.Failure.cancelled }
                let count = Int(min(remaining, 512 * 1024))
                hash.update(data: try exact(count, from: file))
                remaining -= Int64(count)
            }
            return Self(bytes: bytes, sha256: hash.finalize().map { String(format: "%02x", $0) }.joined())
        }

        static func measure(at url: URL, cancellation: NativeISOExtraction.Cancellation?) throws -> Self {
            let fd = Darwin.open(url.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
            guard fd >= 0 else { throw ioError() }
            let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
            defer { try? file.close() }
            var info = stat()
            guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG else {
                throw fail("Invalid original house file.")
            }
            return try measure(file, bytes: info.st_size, cancellation: cancellation)
        }
    }
    private static let maximumPairBytes: Int64 = 25 * 1024 * 1024
    private static let indexLimit = 64 * 1024
    private static let originalInteriorIndexLimit = 256 * 1024

    static func install(from url: URL, store: NativeResourceStore, cancellation: NativeISOExtraction.Cancellation,
                        progress: (String) -> Void = { _ in }) throws -> Region {
        try install(from: url, store: store, cancellation: cancellation, preparingAvatar: nil, progress: progress)
    }

    static func install(from url: URL, store: NativeResourceStore, cancellation: NativeISOExtraction.Cancellation,
                        preparingAvatar: ((NativeISOArchiveModel) throws -> Data?)?, progress: (String) -> Void) throws -> Region {
        func check() throws { if cancellation.isCancelled { throw NativeISOExtraction.Failure.cancelled } }
        try check()
        let staging = store.root.appendingPathComponent("staging", isDirectory: true)
        let output = staging.appendingPathComponent("placed-models-\(UUID())", isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: output) }
        // Check the selected source for replacement between the two coordinated ISO reads.
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        let before = try sourceStamp(url)
        progress("Reading the original Los Santos object definitions and placements…")
        let world = try NativeWorldPlacement.importRegion(from: url, placementPath: placementPath, stagingParent: staging, cancellation: cancellation)
        try check()
        progress("Extracting the original world archive…")
        var avatar: Data?
        let records = try NativeISOArchiveModel.withExtractedArchive(from: url, stagingParent: staging, cancellation: cancellation) { archive in
            let names = try selectedSlots.map { slot -> String in
                guard world.instances.indices.contains(slot), let name = world.instances[slot].modelName else { throw fail("Unresolved world placement.") }
                return name
            }
            let collision = try archive.collisionRecords(for: Set(names), region: "lae", cancellation: cancellation)
            let models = try selectedSlots.map { slot -> PlacedModel in
                try check()
                guard world.instances.indices.contains(slot) else { throw fail("This disc does not contain the selected Los Santos section.") }
                let instance = world.instances[slot]
                guard instance.isVisibleInExterior, let definition = world.definitions[instance.modelID],
                      instance.modelName?.lowercased() == definition.modelName.lowercased() else { throw fail("Unresolved exterior placement at slot \(slot).") }
                progress("Converting \(definition.modelName) and its material textures…")
                let dff = definition.modelName.lowercased() + ".dff", txd = definition.textureName.lowercased() + ".txd"
                let source = try archive.sourcePair(modelName: definition.modelName, textureName: definition.textureName, cancellation: cancellation)
                let path = output.appendingPathComponent("\(slot).pair")
                try NativeISOModelInstallation.writeReceipt(dff: source.dff, txd: source.txd, to: path, modelPath: dff, texturePath: txd, cancellation: cancellation)
                let bytes = try path.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                guard bytes > 0, bytes <= maximumPairBytes else { throw fail("Converted placement exceeds the installed resource budget.") }
                guard let coll = collision[definition.modelName.lowercased()], coll.byteCount <= 2 * 1024 * 1024 else { throw fail("Missing exact authored collision for \(definition.modelName).") }
                let collisionBytes = try coll.load()
                try collisionBytes.write(to: output.appendingPathComponent("\(slot).col"), options: .withoutOverwriting)
                return PlacedModel(slot: slot, id: instance.modelID, model: definition.modelName, dictionary: definition.textureName,
                                   position: instance.position, rotation: instance.rotation, interior: instance.interiorFlags, lod: instance.lodIndex,
                                   pairBytes: Int64(bytes), dffSHA256: digest(source.dff), txdSHA256: digest(source.txd),
                                   collisionCollection: coll.collection, collisionBytes: collisionBytes.count, collisionSHA256: digest(collisionBytes))
            }
            try check()
            avatar = try preparingAvatar?(archive)
            if let avatar, !(1...17 * 1024 * 1024).contains(avatar.count) { throw fail("Installed walking avatar exceeds the regional resource budget.") }
            return models
        }
        try before.validateRead(sourceStamp(url), "The source ISO changed during installation. Select the disc image again")
        try check()
        let index = Index(schema: avatar == nil ? 2 : 3, placementPath: world.placementPath, models: records,
                          avatarBytes: avatar?.count, avatarSHA256: avatar.map(digest))
        return try publish(index, avatar: avatar, in: output, to: store.root.appendingPathComponent(receiptName),
                           cancellation: cancellation, progress: progress)
    }

    /// Converts a supported original interior from its active IPL/IMG resources.
    /// Each interior has an independent receipt so a failed conversion cannot
    /// replace the current playable exterior or its save.
    static func installOriginalInterior(from url: URL, store: NativeResourceStore, cancellation: NativeISOExtraction.Cancellation,
                                     exteriorArchive: NativeISOArchiveModel? = nil,
                                     publicationDirectory: URL? = nil,
                                     original: OriginalInterior = .house,
                                     interiorArchive: NativeISOArchiveModel? = nil,
                                     placements: NativeWorldPlacement.Region? = nil,
                                     progress: (String) -> Void = { _ in }) throws -> Region {
        let stage = store.root.appendingPathComponent("staging", isDirectory: true)
        let output = stage.appendingPathComponent("original-interior-\(UUID())", isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: output) }
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        let stamp = try sourceStamp(url)
        let definitionPath = original.insideText
        let world = try placements ?? NativeWorldPlacement.importRegion(from: url, placementPath: definitionPath,
            additionalText: original.exteriorPaths, includeEntryExits: true, stagingParent: output, cancellation: cancellation)
        let streetDoors: [NativeWorldPlacement.EntryExit] = original.exteriorPaths.flatMap { path in
            (world.entryExits[path] ?? []).filter { $0.name == original.doorName && $0.flags & 4 != 0 }
        }
        guard let entrance = world.entryExits[definitionPath]?.first(where: { $0.name == original.doorName && $0.destinationArea == original.area }),
              streetDoors.count == original.exteriorDoorCount else {
            throw fail("The original room doors are missing from the active IPLs.")
        }
        let doors = InteriorDoors(exterior: streetDoors.first, interior: entrance,
                                  additionalExteriors: streetDoors.count > 1 ? Array(streetDoors.dropFirst()) : nil)
        guard doors.isValid(for: original) else { throw fail("The original interior door metadata is incompatible.") }
        func convertRoom(_ archive: NativeISOArchiveModel) throws -> [PlacedModel] {
            let room = try original.placementMembers.flatMap { member -> [(Source, NativeWorldPlacement.Instance)] in
                let rows: [NativeWorldPlacement.Instance]
                if member == definitionPath {
                    guard let text = member == world.placementPath ? world.instances : world.adjacentText[member] else {
                        throw fail("Missing original interior text placements.")
                    }
                    rows = text
                } else {
                    let input = try archive.readPlacement(named: member, cancellation: cancellation)
                    rows = try world.resolvedStream(named: member, instances: NativeWorldStreamIPL.decode(input).instances,
                                                    text: definitionPath)
                }
                return rows.enumerated().compactMap { slot, row in
                    guard row.interior == original.area && simd_distance(row.position, entrance.exit) < original.radius else { return nil }
                    return (.init(sourcePath: member, originalSlot: slot), row)
                }
            }
            guard original.placementCount.contains(room.count), room.contains(where: { $0.1.modelID == original.solidModel }) else {
                throw fail("The original layout differs from this supported interior.")
            }
            let names = Set(room.compactMap { $0.1.modelName?.lowercased() })
            let collision = try archive.collisionMatches(for: names, cancellation: cancellation)
            guard collision.ambiguous.isEmpty else { throw fail("Conflicting original interior collision identities.") }
            let sharedModels = try room.compactMap { _, instance -> String? in
                guard let definition = world.definitions[instance.modelID] else { throw fail("Missing original interior object definition.") }
                return try archive.containsSourcePair(modelName: definition.modelName, textureName: definition.textureName)
                    ? nil : definition.modelName.lowercased()
            }
            func convert(using exterior: NativeISOArchiveModel?) throws -> [PlacedModel] {
                let exteriorCollision = try exterior.flatMap { source in
                    try source.collisionMatches(for: Set(sharedModels), cancellation: cancellation)
                }
                guard exteriorCollision?.ambiguous.isEmpty != false else { throw fail("Conflicting shared interior collision identities.") }
                var records: [PlacedModel] = []
                var owners: [Int: Int] = [:]
                for (provenance, instance) in room {
                    if cancellation.isCancelled { throw NativeISOExtraction.Failure.cancelled }
                    let secondaryMember = provenance.sourcePath == original.firstPlacement ? nil : provenance.sourcePath
                    if let ownerIndex = owners[instance.modelID] {
                        let owner = records[ownerIndex]
                        records.append(.init(slot: provenance.originalSlot, id: instance.modelID, model: owner.model, dictionary: owner.dictionary,
                            position: instance.position, rotation: instance.rotation, interior: instance.interiorFlags, lod: instance.lodIndex,
                            pairBytes: 0, dffSHA256: owner.dffSHA256, txdSHA256: owner.txdSHA256,
                            collisionCollection: nil, collisionBytes: nil, collisionSHA256: nil,
                            sourceMember: secondaryMember, payloadOwner: ownerIndex, hours: owner.hours))
                        continue
                    }
                    guard let definition = world.definitions[instance.modelID] else { throw fail("Missing original interior object definition.") }
                    let hours: Hours?
                    if let on = definition.timeOn, let off = definition.timeOff {
                        hours = .init(on: on, off: off)
                    } else {
                        hours = nil
                    }
                    guard hours?.valid != false else { throw fail("Invalid original interior visibility hours.") }
                    let model = definition.modelName.lowercased(), dictionary = definition.textureName.lowercased()
                    let source = sharedModels.contains(model) ? exterior : archive
                    guard let source else { throw fail("Missing original world archive for \(model).") }
                    progress("Converting original interior model \(model)…")
                    var sourceDictionaries = try world.parentTextureNames(for: dictionary)
                    // The exact ceiling light raster occurs once in the original interior archive.
                    let usesSharedCeilingLight = original.id == OriginalInterior.lasVenturasGym.id &&
                        model == "ab_vegasgymlitesa" && dictionary == "ab_vegasgymlites"
                    if usesSharedCeilingLight, !sourceDictionaries.contains("genintrestrest2") {
                        sourceDictionaries.append("genintrestrest2")
                    }
                    let pair = try source.prepare(modelName: model, textureName: dictionary,
                        parentTextureNames: sourceDictionaries, cancellation: cancellation)
                    let local = try NativeRenderWareTXD.decode(pair.txd)
                    let used = Set(pair.plan.geometries.flatMap(\.materials).compactMap(\.textureIndex).map { pair.plan.textures[$0].lookupName })
                    let missing = used.subtracting(local.textures.map(\.lookupName))
                    if usesSharedCeilingLight, !missing.isEmpty, missing != ["ceiling_light64"] {
                        throw fail("Unexpected original Las Venturas ceiling light material.")
                    }
                    var supplement: NativeISOModelInstallation.SourceSupplement?
                    if !missing.isEmpty {
                        for parent in sourceDictionaries {
                            guard let bytes = try source.textureDictionary(named: parent, cancellation: cancellation),
                                  missing.isSubset(of: try NativeRenderWareTXD.decode(bytes).textures.map(\.lookupName)) else { continue }
                            supplement = .init(source: bytes, dictionary: parent + ".txd", names: missing.sorted())
                            break
                        }
                        guard supplement != nil else { throw fail("The original interior material set for \(model) could not be installed.") }
                    }
                    let stageName = (secondaryMember.map { $0 + "-" } ?? "") + String(provenance.originalSlot)
                    let converted = output.appendingPathComponent(stageName + ".pair")
                    try NativeISOModelInstallation.writeReceipt(dff: pair.dff, txd: pair.txd, to: converted,
                        modelPath: model + ".dff", texturePath: dictionary + ".txd", supplement: supplement,
                        cancellation: cancellation, standalone: false)
                    let bytes = try converted.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                    guard (1...Int(maximumPairBytes)).contains(bytes) else { throw fail("Original interior pair exceeds its resource budget.") }
                    let authored = collision.records[model] ?? exteriorCollision?.records[model]
                    let col = try authored?.load()
                    if let col {
                        guard (32...2 * 1024 * 1024).contains(col.count) else { throw fail("Original interior collision exceeds its resource budget.") }
                        try col.write(to: output.appendingPathComponent(stageName + ".col"), options: .withoutOverwriting)
                    }
                    owners[instance.modelID] = records.count
                    records.append(.init(slot: provenance.originalSlot, id: instance.modelID, model: model, dictionary: dictionary,
                        position: instance.position, rotation: instance.rotation, interior: instance.interiorFlags, lod: instance.lodIndex,
                        pairBytes: Int64(bytes), dffSHA256: digest(pair.dff), txdSHA256: digest(pair.txd),
                        collisionCollection: authored?.collection, collisionBytes: col?.count, collisionSHA256: col.map(digest),
                        sourceMember: secondaryMember, hours: hours))
                }
                return records
            }
            if sharedModels.isEmpty { return try convert(using: nil) }
            if let exteriorArchive { return try convert(using: exteriorArchive) }
            progress("Reading shared fixtures from the original world archive…")
            return try NativeISOArchiveModel.withExtractedArchive(from: url, stagingParent: output,
                cancellation: cancellation) { try convert(using: $0) }
        }
        let models: [PlacedModel]
        if let interiorArchive { models = try convertRoom(interiorArchive) }
        else {
            models = try NativeISOArchiveModel.withExtractedArchive(from: url, image: .interiors, stagingParent: output,
                cancellation: cancellation, convertRoom)
        }
        try stamp.validateRead(sourceStamp(url), "The source ISO changed during interior conversion")
        let schema = models.contains(where: { $0.payloadOwner != nil }) ? 5 : 4
        let index = Index(schema: schema, placementPath: original.firstPlacement, models: models, avatarBytes: nil, avatarSHA256: nil,
                          interiorArea: original.area, interiorArrival: entrance.exit, houseDoors: doors)
        let destination = (publicationDirectory ?? store.root).appendingPathComponent(original.filename)
        return try publish(index, avatar: nil, in: output, to: destination,
                           cancellation: cancellation, progress: progress)
    }

    static func loadOriginalInterior(from store: NativeResourceStore, receipt: InteriorReceipt? = nil,
                                  original: OriginalInterior = .house,
                                  pagingGeometry: Bool = false,
                                  cancellation: NativeISOExtraction.Cancellation? = nil) throws -> Region? {
        guard receipt?.isValid != false else { throw fail("Invalid original interior receipt.") }
        let url = receipt?.installedURL(in: store.root, for: original) ?? store.root.appendingPathComponent(original.filename)
        let room = try read(url, cancellation: cancellation, pagingGeometry: pagingGeometry,
                            expectedReceipt: receipt, expectedOriginal: original)
        if receipt != nil, room == nil { throw fail("An original interior referenced by this installation is missing.") }
        return room
    }

    private static func publish(_ index: Index, avatar: Data?, in output: URL, to target: URL,
                                cancellation: NativeISOExtraction.Cancellation, progress: (String) -> Void) throws -> Region {
        func check() throws { if cancellation.isCancelled { throw NativeISOExtraction.Failure.cancelled } }
        try check()
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        let header = try encoder.encode(index)
        let headerLimit = index.interiorArea == nil ? indexLimit : originalInteriorIndexLimit
        guard header.count <= headerLimit else { throw fail("The placement index exceeds its size limit.") }
        let staged = output.appendingPathComponent(target.lastPathComponent)
        let fd = Darwin.open(staged.path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard fd >= 0 else { throw ioError() }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? file.close() }
        let size = withUnsafeBytes(of: UInt32(header.count).littleEndian) { Data($0) }
        for data in [magic, size, Data(SHA256.hash(data: header)), header] { try file.write(contentsOf: data) }
        for record in index.models where record.payloadOwner == nil {
            let source = try FileHandle(forReadingFrom: output.appendingPathComponent(record.stagingName + ".pair"))
            defer { try? source.close() }
            var remaining = record.pairBytes
            while remaining > 0 {
                try check()
                let data = try exact(Int(min(remaining, 512 * 1024)), from: source)
                try file.write(contentsOf: data)
                remaining -= Int64(data.count)
            }
            if let count = record.collisionBytes {
                let collision = try FileHandle(forReadingFrom: output.appendingPathComponent(record.stagingName + ".col"))
                defer { try? collision.close() }
                try file.write(contentsOf: exact(count, from: collision))
            }
        }
        if let avatar { try check(); try file.write(contentsOf: avatar) }
        try file.synchronize()
        progress("Verifying the placed models and textures…")
        guard let verified = try read(staged, cancellation: cancellation) else { throw fail("The staged map section is missing.") }
        try check()
        guard Darwin.rename(staged.path, target.path) == 0 else { throw ioError() }
        return verified
    }

    static func load(from store: NativeResourceStore) throws -> Region? {
        try read(store.root.appendingPathComponent(receiptName), cancellation: nil)
    }

    static func loadWalkingCoverage(from store: NativeResourceStore, pagingGeometry: Bool = false,
                                    requirePlayableRecovery: Bool = false,
                                    finishingStagedUpdate: Bool = false,
                                    cancellation: NativeISOExtraction.Cancellation? = nil,
                                    loadingArtwork: ((NativeISOGeographicSection.LoadingArtwork) -> Void)? = nil,
                                    progress: ((String) -> Void)? = nil, onMissingExtension: ((Error) -> Void)? = nil) throws -> Region? {
        if finishingStagedUpdate {
            return try NativeISOGeographicSection.finishStagedUpdate(in: store, pagingGeometry: pagingGeometry,
                cancellation: cancellation, loadingArtwork: loadingArtwork, progress: progress)
        }
        var initial = try read(store.root.appendingPathComponent(receiptName), cancellation: cancellation, retainingDictionaries: true,
                               pagingGeometry: pagingGeometry, published: true)
        if initial == nil {
            if let recovered = try NativeISOGeographicSection.recoverInterruptedInstallation(in: store, pagingGeometry: pagingGeometry,
                requirePlayableWorld: requirePlayableRecovery, cancellation: cancellation,
                loadingArtwork: loadingArtwork, progress: progress) { return recovered }
            // Another importer may have committed while recovery acquired its locks.
            initial = try read(store.root.appendingPathComponent(receiptName), cancellation: cancellation, retainingDictionaries: true,
                               pagingGeometry: pagingGeometry, published: true)
        }
        guard let first = initial else { return nil }
        guard let id = first.adjacentReceiptID else { return first }
        return try NativeISOGeographicSection.loadAdjacent(id: id, primary: first, root: store.root, pagingGeometry: pagingGeometry,
            cancellation: cancellation, progress: progress, onMissingExtension: onMissingExtension)
    }

    private static func read(_ url: URL, cancellation: NativeISOExtraction.Cancellation?, retainingDictionaries: Bool = false,
                             pagingGeometry: Bool = false, published: Bool = false, expectedReceipt: InteriorReceipt? = nil,
                             expectedOriginal: OriginalInterior? = nil) throws -> Region? {
        let fd = Darwin.open(url.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else { if errno == ENOENT { return nil }; throw ioError() }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? file.close() }
        var info = stat(); guard fstat(fd, &info) == 0 else { throw ioError() }
        guard info.st_mode & S_IFMT == S_IFREG else { throw fail("Invalid installed map section.") }
        if let expectedReceipt {
            guard expectedReceipt.isValid, info.st_size == expectedReceipt.bytes,
                  try InteriorReceipt.measure(file, bytes: info.st_size, cancellation: cancellation) == expectedReceipt else {
                throw fail("The installed original interior differs from the verified world receipt.")
            }
            try file.seek(toOffset: 0)
        }
        let signature = try exact(magic.count, from: file)
        if expectedOriginal == nil, signature == NativeISOGeographicSection.magic {
            return try NativeISOGeographicSection.read(from: file, length: info.st_size, cancellation: cancellation,
                retainingDictionaries: retainingDictionaries, pagingGeometry: pagingGeometry, published: published)
        }
        guard signature == magic else { throw fail("Unknown installed map section format.") }
        let original = expectedOriginal ?? OriginalInterior.supported.first { $0.filename == url.lastPathComponent }
        let size = try exact(4, from: file).withUnsafeBytes { Int(UInt32(littleEndian: $0.loadUnaligned(as: UInt32.self))) }
        let headerLimit = original == nil ? indexLimit : originalInteriorIndexLimit
        guard (1...headerLimit).contains(size) else { throw fail("Invalid installed placement header size.") }
        let headerDigest = try exact(SHA256.Digest.byteCount, from: file), header = try exact(size, from: file)
        guard headerDigest.elementsEqual(SHA256.hash(data: header)) else { throw fail("Installed placement index checksum mismatch.") }
        let index = try JSONDecoder().decode(Index.self, from: header)
        let sources = index.models.map { Source(sourcePath: $0.sourceMember ?? index.placementPath, originalSlot: $0.slot) }
        let roomCell: Cell?
        if let original {
            let members = Dictionary(uniqueKeysWithValues: original.placementMembers.enumerated().map { ($0.element, $0.offset) })
            let order = sources.compactMap { source in members[source.sourcePath].map { ($0, source.originalSlot) } }
            let radius = original.radius + 1
            guard (4...5).contains(index.schema), index.placementPath == original.firstPlacement, index.interiorArea == original.area,
                  let arrival = index.interiorArrival, arrival.x.isFinite, arrival.y.isFinite, arrival.z.isFinite,
                  index.houseDoors.map({ $0.isValid(for: original) && $0.interior.exit == arrival }) == true,
                  original.placementCount.contains(sources.count), order.count == sources.count,
                  Set(sources.map(\.sourcePath)) == Set(original.placementMembers),
                  zip(order, order.dropFirst()).allSatisfy({ $0.0 < $0.1 }),
                  index.models.allSatisfy({ (0...65_535).contains($0.slot) && $0.sourceMember != original.firstPlacement }),
                  index.models.allSatisfy({ UInt8(truncatingIfNeeded: $0.interior) == original.area && simd_distance($0.position, arrival) < radius }),
                  info.st_size <= 192 * 1024 * 1024 else { throw fail("Invalid installed original interior extent.") }
            roomCell = .init(center: arrival, radius: radius)
        } else {
            guard (1...3).contains(index.schema), index.interiorArea == nil, index.interiorArrival == nil, index.houseDoors == nil,
                  index.placementPath == placementPath, index.models.map(\.slot) == selectedSlots,
                  index.models.allSatisfy({ $0.sourceMember == nil }),
                  Set(index.models.map(\.id)).count == index.models.count else { throw fail("Invalid installed placement manifest.") }
            roomCell = nil
        }
        let hasAvatar = (1...17 * 1024 * 1024).contains(index.avatarBytes ?? 0) && index.avatarSHA256 != nil
        guard (index.schema == 3 ? hasAvatar : index.avatarBytes == nil && index.avatarSHA256 == nil),
              index.models.allSatisfy({
                  guard $0.hours?.valid != false else { return false }
                  if $0.payloadOwner != nil {
                      return index.schema == 5 && $0.pairBytes == 0 && $0.collisionBytes == nil &&
                          $0.collisionCollection == nil && $0.collisionSHA256 == nil
                  }
                  guard (1...maximumPairBytes).contains($0.pairBytes) else { return false }
                  if let count = $0.collisionBytes { return index.schema != 1 && (32...2 * 1024 * 1024).contains(count) }
                  return index.schema == 1 || (original != nil && $0.collisionCollection == nil && $0.collisionSHA256 == nil)
              }),
              Int64(magic.count + 4 + headerDigest.count + size + (index.avatarBytes ?? 0)) + index.models.reduce(0, { $0 + $1.pairBytes + Int64($1.collisionBytes ?? 0) }) == info.st_size else { throw fail("Invalid installed placement manifest.") }
        var models: [Int: NativeRenderWareModel.Plan] = [:], instances: [NativeWorldPlacement.Instance] = []
        var modelPages: [Int: NativeISOModelInstallation.ModelPage] = [:]
        let pagedRoom = original != nil && pagingGeometry
            ? try NativeISOModelInstallation.ReceiptFile(file: file, length: info.st_size) : nil
        var collisions: [Int: NativeRenderWareCollision.Model] = [:]
        var seenModels: [Int: PlacedModel] = [:]
        var visibilityHours: [Int: Hours] = [:]
        for (ordinal, record) in index.models.enumerated() {
            if cancellation?.isCancelled == true { throw NativeISOExtraction.Failure.cancelled }
            guard (0...19_999).contains(record.id), record.position.x.isFinite, record.position.y.isFinite, record.position.z.isFinite,
                  !record.model.isEmpty, !record.dictionary.isEmpty, record.model.utf8.count <= 23, record.dictionary.utf8.count <= 23 else { throw fail("Invalid installed model identity or position.") }
            let instance = NativeWorldPlacement.Instance(modelID: record.id, modelName: record.model, interiorFlags: record.interior,
                                                        position: record.position, rotation: record.rotation, lodIndex: record.lod)
            _ = try instance.worldTransform()
            if let ownerIndex = record.payloadOwner {
                guard (0..<ordinal).contains(ownerIndex) else { throw fail("Invalid installed interior model payload reference.") }
                let owner = index.models[ownerIndex]
                guard owner.payloadOwner == nil, owner.id == record.id, owner.model == record.model, owner.dictionary == record.dictionary,
                      owner.dffSHA256 == record.dffSHA256, owner.txdSHA256 == record.txdSHA256,
                      owner.hours == record.hours,
                      models[record.id] != nil || modelPages[record.id] != nil else {
                    throw fail("Conflicting installed interior model payload reference.")
                }
                instances.append(instance)
                continue
            }
            if let previous = seenModels.updateValue(record, forKey: record.id) {
                guard index.schema != 5, previous.model == record.model, previous.dictionary == record.dictionary,
                      previous.dffSHA256 == record.dffSHA256, previous.txdSHA256 == record.txdSHA256,
                      previous.collisionSHA256 == record.collisionSHA256, previous.hours == record.hours else { throw fail("Conflicting installed interior model identities.") }
            }
            if let hours = record.hours { visibilityHours[record.id] = hours }
            let offset = try file.offset()
            let asset = try NativeISOModelInstallation.readReceipt(from: file, fileSize: record.pairBytes, modelPath: record.model.lowercased() + ".dff",
                                                                    texturePath: record.dictionary.lowercased() + ".txd", cancellation: cancellation)
            guard asset.manifest.modelSHA256 == record.dffSHA256, asset.manifest.textureSHA256 == record.txdSHA256 else { throw fail("Placed model differs from the original source identity.") }
            if let count = record.collisionBytes {
                let bytes = try exact(count, from: file)
                guard digest(bytes) == record.collisionSHA256, record.collisionCollection?.hasSuffix(".col") == true else { throw fail("Invalid installed collision provenance or checksum.") }
                let decoded: [NativeRenderWareCollision.Model]
                do { decoded = try NativeRenderWareCollision.decode(bytes) }
                catch { throw fail(String(describing: error)) }
                guard decoded.count == 1, let model = decoded.first, model.name?.lowercased() == record.model.lowercased(),
                      model.hasCollisionVolumes || (original != nil && model.isAuthoredNonSolid) else { throw fail("The authored collision does not belong to \(record.model).") }
                if model.hasCollisionVolumes { collisions[record.id] = model }
            }
            if let pagedRoom {
                let dictionary = NativeISOModelInstallation.DictionaryPage(modelID: record.id, file: pagedRoom,
                    offset: offset, bytes: Int(record.pairBytes), manifest: asset.manifest)
                modelPages[record.id] = .init(dictionary: dictionary, texturePath: asset.manifest.texturePath,
                                             clump: nil, bounds: try .init(plan: asset.plan))
            } else {
                models[record.id] = asset.plan
            }
            instances.append(instance)
        }
        let avatar = try index.avatarBytes.map { try exact($0, from: file) }
        guard avatar.map(digest) == index.avatarSHA256 else { throw fail("Installed regional walking avatar checksum mismatch.") }
        if let original, collisions[original.solidModel] == nil { throw fail("The original interior floor collision is missing.") }
        let physicsSlots = original?.additionalStreams.isEmpty == false ? Array(index.models.indices) : index.models.map(\.slot)
        var region = Region(placementPath: index.placementPath, models: models, instances: instances, sourceSlots: physicsSlots,
                            collisions: collisions, walkingAvatarReceipt: avatar, sources: sources, cell: roomCell, visibilityHours: visibilityHours)
        region.modelPages = modelPages
        region.interiorDoors = index.houseDoors
        return region
    }

    struct Stamp: Codable {
        let size: UInt64
        let volume: UInt64
        let inode: UInt64
        let modification: Date
        let file: NativeRawResourceFileStamp?
        // Only a live read compares the filesystem's write generation. Resume
        // records retain their original format and content-hash verification.
        private enum CodingKeys: String, CodingKey { case size, volume, inode, modification, file }
        var dataVersion: NativeISOSourceFileStamp.DataVersion?

        init(size: UInt64, volume: UInt64, inode: UInt64, modification: Date, file: NativeRawResourceFileStamp? = nil,
             dataVersion: NativeISOSourceFileStamp.DataVersion? = nil) {
            self.size = size
            self.volume = volume
            self.inode = inode
            self.modification = modification
            self.file = file
            self.dataVersion = dataVersion
        }

        func sharesLegacyIdentity(with other: Stamp) -> Bool {
            size == other.size && volume == other.volume && inode == other.inode && modification == other.modification
        }

        func validateRead(_ other: Stamp, _ message: String) throws {
            guard let otherFile = other.file else { throw fail(message + " (missing file identity).") }
            try validateRead(.init(file: otherFile, version: other.dataVersion), message)
        }

        func validateRead(_ other: NativeISOSourceFileStamp, _ message: String) throws {
            guard let file else { throw fail(message + " (missing file identity).") }
            let original = NativeISOSourceFileStamp(file: file, version: dataVersion)
            guard original.hasSameContents(as: other) else {
                let fields = original.changedFields(comparedTo: other).joined(separator: ", ")
                throw fail(message + " (" + fields + ").")
            }
        }
    }
    static func sourceStamp(_ url: URL) throws -> Stamp {
        try NativeISOExtraction.withCoordinatedRead(of: url) { file in
            // Bind resume records to the file the extractor actually opens.
            let source = file.resolvingSymlinksInPath()
            let attrs = try FileManager.default.attributesOfItem(atPath: source.path)
            let selection = try NativeISOSourceFileStamp.read(at: source)
            guard let bytes = attrs[.size] as? NSNumber, let volume = attrs[.systemNumber] as? NSNumber,
                  let inode = attrs[.systemFileNumber] as? NSNumber,
                  let modified = attrs[.modificationDate] as? Date, selection.size == bytes.int64Value,
                  UInt64(selection.file.device) == volume.uint64Value, selection.file.inode == inode.uint64Value else {
                throw fail("Could not identify the selected disc image.")
            }
            return Stamp(size: bytes.uint64Value, volume: volume.uint64Value, inode: inode.uint64Value,
                         modification: modified, file: selection.file, dataVersion: selection.version)
        }
    }
    static func digest(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }
    private static func fail(_ description: String) -> NativeISOExtraction.Failure { .invalid(description) }
    private static func ioError() -> NSError { NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
    static func exact(_ size: Int, from file: FileHandle) throws -> Data {
        guard size >= 0 else { throw fail("Invalid installed map section size.") }
        if size == 0 { return Data() }
        guard var data = try file.read(upToCount: size), !data.isEmpty else { throw fail("Truncated installed map section.") }
        while data.count < size {
            guard let chunk = try file.read(upToCount: size - data.count), !chunk.isEmpty else { throw fail("Truncated installed map section.") }
            data.append(chunk)
        }
        return data
    }
}
