// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

/// Links near IPL occurrences to their original parent in the owning text IPL.
/// Far geometry is visual only. The near occurrences retain their collision.
enum NativeISOLODInstallation {
    typealias Source = NativeISORegionInstallation.Source
    typealias Instance = NativeWorldPlacement.Instance
    typealias Omission = NativeISORegionInstallation.Omission

    static let filename = "visual-detail-models"
    private static let payloadLimit = 24 << 20
    private static let modelLimit = NativeISOModelInstallation.rgbaLimit
    private static let maximumGroups = 1_024
    private static let maximumChildrenPerGroup = 16
    private static let oilPumpModelID = 3428
    private static let oilPumpModel = "oilplodbitbase"
    private static let oilPumpGroup = "counxref"
    private static let oilPumpClump = "05b27582f4c31552577c9b18da083a2a6d240b7f51ed2b64a4f0e848905f238d"
    private static let oilPumpMotion = "6bc3c6e43a9c23ba35b5c8369ac23b0e809d5af36dbcea6f9dbad794cd562733"

    // A verified PC clump can reference rasters missing from its authored
    // dictionary. Retain only those exact unset material slots. Each key
    // hashes the original clump digest followed by the original TXD digest.
    private static let authoredUnboundRasters: [String: Set<String>] = [
        "fe18a9ee883d6d91bd0571f5708540723647b2c2be5bd4d049ea4672ea765fcb": ["vgnhsewall1_256"], // 3479 lodhseblk2
        "83dc15d663dfe84645916908fe320d014c70d4ebce6bd9fa6d8d17add1bd085d": ["vgnhsewall1_256"], // 3480 lodhseblk1
        "2a1e9f8c898ed7aaa233eecf9f26a84b672107393b3fc2ed3bb4628e0619ab23": ["vgnhsewall1_256"], // 3481 lodhseblk03
        "15eb3833204067a23d283ff9dac641078bcfce53dda4d7810f36cde85485f1f3": ["vgnhsepsh12_256", "vgnhsepsh13_128"], // 3540 lodasxrexhse09
        "5e332eeb199bd852d383c169daf8f61eb478adf9994cf8b7a9be644624021274": ["vgnhseledgw1_64", "vgnhsepsh7_128"], // 3545 lodasxrexhse07
        "9f9a81d0b6c49c722624ddfe69dcc78ed08003ad944bb5605778c50b842b7d39": ["woodfloor1"], // 3888 loddemolish4_sfxrf
        "87098aef6cfbd90c690945400d6a7b1e84674de3304631fbec1ebfcc8a663698": ["adeta", "ahoodgardr", "lasjmscruffwall1", "sjmlahus23", "sjmpostback"], // 5547 lodlasruff201
        "117350a909c030d6300374bdf4db9148cf4b49553bce41aa40f046f859da83b4": ["gaz18law2_lod"], // 6154 lodgaz18_law
        "bb681d536c472607d993325bcf0e28d33d77e3fafb26738abdca55eae1af848b": ["bevgrnd03b_lawlod"], // 6240 lodcanal_floor3
        "a666169ae0f81d9167b06a1946c4134c36d42c85f46472778394539602136f87": ["vgnburger_256_lod"], // 7160 lodboigashot15
        "7de5466b75596d90a0f0d9aaddfc04377f656ea3b6739bd4192a5a867db2dad8": ["vgnburger_256_lod"], // 7162 lodboigashot25
        "5aaa7c149f64b2086a6a5c4b159f30e0b388d43a7d12bbcc4901ba02d734e93d": ["pizza_wellstacked_lod"], // 7214 lodinoblock2
        "fc539265a1a0e22348ba0ad179599c07b94c1aef1764b569092c310fac7b3726": ["concpanel_la", "ws_white_wall1"], // 7689 lodprtlstation03
        "72347dc268ec75e31cedaafbeda9a208c59a613c31c6aa745b9e66e607c792c1": ["swimpoolbtm1_128", "ws_rooftarmac1"], // 7726 lodastadium
        "460a2a9ab8684f2674edd7f5157ec57321f6ad4d285b8d685410b0f2ca308223": ["greyground256128"], // 7824 lodaswedge18
        "b0fa7cb8dc0a922fc33a8ea9acfacc02000a445183ced7ec56438485cec7a25d": ["ceaserwall03_256"], // 7825 lodcnstructlnd
        "c9fd1146cc40bcc2a8864570b917df171b2ec902308eee5f6c693d5fc4a216de": ["ceaserwall03_256"], // 7830 lodagebuild10
        "e9205b508d051f029c41c54a466dc9ff73fddc7e5c12b3ac924e88d182683596": ["ceaserwall03_256"], // 7831 lodagebuild12
        "14ab71505fb54472f21fe20e2948f998dfe271b8f1ba4ee47bc483e9e3ce452c": ["dt_road_stoplinea", "vegasdirtypave1_256"], // 7873 lodwindustroad05
        "fbdf40e198c09f2b00a2826435c9de522fca28cccb810a8298aed867c5e965e0": ["vgscarprk01_lod", "vgscarprk01b_lod"], // 8104 lodprtcrprk02_lvs
        "5b5eeedb66ee23d8f5b03ce02d76f44e4db166791c2d9bb2ecb0a8626792d55b": ["airportwall02_64"], // 8108 lodport01_lvs
        "0a5ee34069570d8a4b3a0699f022a3578441bd249e8fbfb541673a600ccb9d22": ["gravelground_lod"], // 8142 lodassedge20
        "e53067557538e2506171620cead1a5ec841bc19fafaa8450d3c61a92b9ade6c3": ["gb_truckdepot18_lod"], // 8179 lodvgs_concwall01
        "9ccb6b2f4d79e01e9d7f939a6fa9db8929bfdfde9c19961507ed75c73cde3d7b": ["gb_truckdepot18_lod"], // 8180 lod_concwall03
        "984217ed0b457fb1059dd09ce564efc86f361ca72eedeba8955207346fec3bdf": ["gb_truckdepot18_lod"], // 8181 lodvgs_concwall06
        "b0151e82e0f221b3fa580dcec705637dca1264fcd2eb056caff56ef734fa16af": ["gb_truckdepot18_lod"], // 8183 lod_concwall05
        "34a1e1687cdaefbc037cc06142ab07e7ab8121aa25aea98f1231b0c668b3479e": ["gb_truckdepot18_lod"], // 8184 lod_concwall02
        "c8fe48c5f4bb50ae48bd6226cc14f5aa07fea433509158ec0fda1112a86ecd55": ["gravelground_lod"], // 8233 lodbikeschl06
        "54f653f494cf9edb5daa7b3a7c5bfdb188b436d741578fbaacf1f21fb06850c1": ["ws_glass_balustrade"], // 8289 lodassland56b
        "ed7328021ee326d1ac3531fb7cfc87348f8117e70888d37ef820df6c047a9698": ["gnhotel01_lod"], // 8415 lodotel01_lvs
        "ca168cfcf9f6e4b3c8dca9f5447c5bcea2a2ea47972deb0cd4ee68d7183bb9e8": ["bluapartwall1_256", "dt_road_to_alley", "vegparking2_256", "ws_alley_conc3"], // 10526 lod_sfs57b
        "3d1869ca45b0c14fdaa50cef20095750ac3eecbe2a7676958c8ec4e795a3e9e8": ["lod_cinema2"], // 10658 lodens_03_sfs
        "382807c435700290855e43aa7ff7fcc153aa916d1b4866943dac3df9848e758c": ["sf_road5"], // 11046 lod_sfs036
        "60606ef706337795198a99d2dc511e111b967e662de3c6dd9b2571511ca1a688": ["ws_stationgirder1"], // 11159 lodunction_06_sfse
        "051b23b5153007d63816d6bfc6761c4ac5b6cbbd7919e32c8d591641adfdd5ee": ["asjmsfse2"], // 11372 LODvingschlgrg_SFS
        "8154244bcd9b6e0a3b9a2febe2a589bbe70ea751179b092b9a64c46f137973ed": ["pierplanks_128"], // 11405 lod_03b_sfse
    ]

    // These original text IPL placements have no linked child or matching COL.
    private static let standaloneSources: [Source: Int] = [
        .init(sourcePath: "data/maps/country/countryw.ipl", originalSlot: 204): 3338,
        .init(sourcePath: "data/maps/country/countn2.ipl", originalSlot: 129): 3343,
        .init(sourcePath: "data/maps/country/countn2.ipl", originalSlot: 161): 3347,
        .init(sourcePath: "data/maps/vegas/vegasn.ipl", originalSlot: 352): 3523,
    ]

    // These two PC archive members contain the same native carlot1_lan
    // record. The recipe is scoped to its original LA South near/far pair.
    private static let carlotDictionaries = [
        (name: "newstuff_sfn", digest: "f2fbd0911fcccbd6cc5f4e5aa5a205e1f40c5afcb0b762e7f44f4f9fbb4c8afa"),
        (name: "stuff2_sfn", digest: "00fb974d0461fe8489b62f7703b004eec86fdd668852dec94d33c61ffb7c236f"),
    ]

    private static func isCarlotLink(_ link: Link) -> Bool {
        link.modelID == 4904 && link.nearModelID == 4809 &&
            link.parent == .init(sourcePath: "data/maps/la/las.ipl", originalSlot: 62)
    }

    struct Asset {
        let source: Source
        let nearModelID: Int?
        let nearDistance: Float
        let modelID: Int
        let instance: Instance
        let farDistance: Float
        let hours: NativeISORegionInstallation.Hours?
        let mesh: MeshPage
        let geometryID: String
        let textureID: String
        let additionalTextureID: String?
        var textureCacheKey: String {
            NativeISOModelInstallation.dictionaryIdentity(textureID, supplement: additionalTextureID)
        }
    }

    struct Part: Codable {
        let bytes: Int
        let digest: String
    }

    struct SourcePage {
        let part: Part
        let file: NativeISOModelInstallation.ReceiptFile
        let offset: UInt64

        func read() throws -> Data {
            let data = try file.read(part.bytes, at: offset)
            guard NativeISORegionInstallation.digest(data) == part.digest else { throw fail("Original detail model checksum mismatch.") }
            return data
        }
    }

    enum DictionarySource {
        case installed(NativeISOModelInstallation.DictionaryPage)
        case legacy(NativeRenderWareTXD.TextureDictionary)
        case original(SourcePage)

        func resolve(using cache: inout NativeISOModelInstallation.DictionaryCache) throws -> NativeRenderWareTXD.TextureDictionary {
            switch self {
            case .installed(let page): return try cache.resolve(page)
            case .legacy(let textures): return textures
            case .original(let page):
                return try cache.resolve(page.part.digest) { try decodeDictionary(page.read()) }
            }
        }
    }

    struct MeshPage {
        let clump: SourcePage
        let dictionary: DictionarySource
        let supplement: DictionarySource?
        let supplementMaterial: String?
        let dictionaryDigest: String
        let bounds: NativeRenderWareModel.Bounds
        var animation: AnimationPage? = nil
        var textureName: String? = nil

        func plan(using cache: inout NativeISOModelInstallation.DictionaryCache) throws -> NativeRenderWareModel.Plan {
            try renderData(using: &cache).plan
        }

        func renderData(using cache: inout NativeISOModelInstallation.DictionaryCache, includeTextureBindings: Bool = false)
            throws -> (plan: NativeRenderWareModel.Plan, rig: NativeISORegionInstallation.RigidAnimation?, supplementalTextures: Set<String>) {
            let textures = try dictionary.resolve(using: &cache)
            let additional = try supplement?.resolve(using: &cache)
            let bytes = try clump.read()
            let plan = try verifyModel(bytes, textures: textures, dictionaryDigest: dictionaryDigest,
                                       supplement: additional, material: supplementMaterial)
            guard try NativeRenderWareModel.Bounds(plan: plan).matchesStreamingBounds(bounds) else { throw fail("Original detail model bounds changed during gameplay.") }
            let supplementalTextures: Set<String>
            if includeTextureBindings, let additional {
                supplementalTextures = Set(additional.textures.map(\.lookupName)).subtracting(textures.textures.map(\.lookupName))
            } else { supplementalTextures = [] }
            return (plan, try animation?.rig(clump: bytes, plan: plan), supplementalTextures)
        }
    }

    struct AnimationRecord: Codable {
        let source: Part
        let sweepRadius: Float
    }

    struct AnimationPage {
        let source: SourcePage
        let sweepRadius: Float

        func rig(clump: Data, plan: NativeRenderWareModel.Plan) throws -> NativeISORegionInstallation.RigidAnimation {
            let rig = try makeOilPumpRig(clump: clump, motion: source.read(), plan: plan, cancellation: nil)
            guard rig.sweepRadius == sweepRadius else { throw fail("Original distant animation bounds changed during gameplay.") }
            return rig
        }
    }

    struct Mesh: Codable {
        let id: Int
        let dff: Part
        let dictionary: String
        var additionalDictionary: String? = nil
        var bounds: NativeRenderWareModel.Bounds? = nil
        var animation: AnimationRecord? = nil
        // Keep the IDE dictionary identity distinct from payload deduplication
        // by digest. Older receipts can still draw their original rasters.
        var textureName: String? = nil

        var archiveMaterial: String? {
            guard id == 4904, let additionalDictionary,
                  carlotDictionaries.contains(where: { $0.digest == additionalDictionary }) else { return nil }
            return "carlot1_lan"
        }

        var validAnimation: Bool {
            guard let animation else { return true }
            return id == oilPumpModelID && dff.digest == oilPumpClump && bounds != nil &&
                animation.source.bytes == 5_008 && animation.source.digest == oilPumpMotion &&
                animation.sweepRadius.isFinite && (0...8_192).contains(animation.sweepRadius) && animation.sweepRadius > 0
        }
    }

    struct Link: Codable {
        let child: Source
        let nearModelID: Int
        let nearDistance: Float
        let parent: Source
        let modelID: Int
        let name: String
        let position: SIMD3<Float>
        let rotation: SIMD4<Float>
        let interiorFlags: UInt32
        let farDistance: Float
        var hours: NativeISORegionInstallation.Hours? = nil
        var childHours: NativeISORegionInstallation.Hours? = nil

        func sharesProxy(with other: Link) -> Bool {
            modelID == other.modelID && name == other.name && position == other.position &&
                rotation == other.rotation && interiorFlags == other.interiorFlags &&
                farDistance == other.farDistance && hours == other.hours
        }
    }

    struct Standalone: Codable {
        let source: Source
        let modelID: Int
        let name: String
        let position: SIMD3<Float>
        let rotation: SIMD4<Float>
        let interiorFlags: UInt32
        let farDistance: Float
    }

    struct Index: Codable {
        let dictionaries: [Part]
        let models: [Mesh]
        let links: [Link]
        let omissions: [Omission]
        var standalone: [Standalone]? = nil

        var payloadParts: [Part] {
            dictionaries + models.flatMap { model -> [Part] in
                guard let animation = model.animation else { return [model.dff] }
                return [model.dff, animation.source]
            }
        }

        func size() throws -> Int {
            guard links.count <= maximumGroups * maximumChildrenPerGroup else { throw fail("Excessive original detail links.") }
            let groups = Dictionary(grouping: links, by: \.parent)
            let individual = standalone ?? []
            let individualSources = Set(individual.map(\.source))
            guard individualSources.count == individual.count, individual.count <= standaloneSources.count,
                  individualSources.isDisjoint(with: groups.keys), individualSources.isDisjoint(with: links.map(\.child)),
                  individual.allSatisfy({ standaloneSources[$0.source] == $0.modelID }) else {
                throw fail("Invalid standalone original detail placements.")
            }
            let expectedModels = Set(links.map(\.modelID) + individual.map(\.modelID))
            guard (!links.isEmpty || !omissions.isEmpty || !individual.isEmpty), groups.count + individual.count <= maximumGroups,
                  omissions.count <= maximumGroups, models.count <= links.count + individual.count, dictionaries.count <= models.count * 2,
                  Set(omissions.map(\.source)).count == omissions.count,
                  Set(omissions.map(\.source)).isDisjoint(with: individualSources.union(groups.keys)),
                  omissions.allSatisfy({ (0...19999).contains($0.modelID) && !$0.reason.isEmpty && $0.reason.utf8.count <= 256 }),
                  Set(links.map(\.child)).count == links.count,
                  groups.values.allSatisfy({ group in
                      guard let first = group.first, group.count <= maximumChildrenPerGroup else { return false }
                      return group.dropFirst().allSatisfy { $0.sharesProxy(with: first) }
                  }),
                  Set(models.map(\.id)).count == models.count, Set(models.map(\.id)) == expectedModels,
                  Set(dictionaries.map(\.digest)).count == dictionaries.count,
                  Set(dictionaries.map(\.digest)).isSubset(of: Set(models.flatMap { model in
                      if model.archiveMaterial != nil, let digest = model.additionalDictionary { return [model.dictionary, digest] }
                      return [model.dictionary]
                  })),
                  models.allSatisfy({ model in
                      (0...19999).contains(model.id) && NativeResourceManifest.validDigest(model.dictionary) &&
                          (model.bounds?.isValid ?? true) && model.validAnimation &&
                          (model.textureName.map { name in
                              (1...23).contains(name.utf8.count) && name == name.lowercased() &&
                                  name.utf8.allSatisfy { (32...126).contains($0) && $0 != 47 && $0 != 92 }
                          } ?? true) &&
                          (model.additionalDictionary.map { $0 != model.dictionary && NativeResourceManifest.validDigest($0) } ?? true)
                  })
            else { throw fail("Invalid original detail model catalog.") }
            var count = 0
            for part in payloadParts {
                guard (12...payloadLimit).contains(part.bytes), part.bytes <= payloadLimit - count, NativeResourceManifest.validDigest(part.digest)
                else { throw fail("Invalid original detail model payload.") }
                count += part.bytes
            }
            return count
        }
    }

    private static func fail(_ reason: String) -> NativeISOExtraction.Failure { .invalid(reason) }

    // A far clump may also be a near prop elsewhere in the world. In that
    // case its installed material binding must agree with the linked child.
    private static func acceptsChildDictionary(_ child: String, primary: String, installed: String?) -> Bool {
        guard let installed else { return true }
        return installed == NativeISOModelInstallation.dictionaryIdentity(primary, supplement: child)
    }

    private static func check(_ cancellation: NativeISOExtraction.Cancellation?) throws {
        if cancellation?.isCancelled == true { throw NativeISOExtraction.Failure.cancelled }
    }

    private static func makeOilPumpRig(clump: Data, motion: Data, plan: NativeRenderWareModel.Plan,
                                       cancellation: NativeISOExtraction.Cancellation?) throws -> NativeISORegionInstallation.RigidAnimation {
        guard NativeISORegionInstallation.digest(clump) == oilPumpClump,
              NativeISORegionInstallation.digest(motion) == oilPumpMotion else {
            throw fail("The original distant oil-pump animation does not match its model.")
        }
        return try .init(original: motion, group: oilPumpGroup, name: oilPumpModel,
                         model: NativeRenderWareDFF.decode(clump), plan: plan, cancellation: cancellation)
    }

    private static func model(_ bytes: Data, using textures: NativeRenderWareTXD.TextureDictionary,
                              dictionaryDigest: String,
                              supplement: NativeRenderWareTXD.TextureDictionary?,
                              material: String? = nil) throws -> (NativeRenderWareModel.Plan, Bool) {
        let geometry = try NativeRenderWareDFF.decode(bytes)
        func unresolved(_ plan: NativeRenderWareModel.Plan) -> Set<String> {
            Set(plan.diagnostics.compactMap { issue in
                if case .missingTexture(_, _, let name) = issue { return name.lowercased() }
                return nil
            })
        }
        var plan = try NativeRenderWareModel.prepare(dff: geometry, txd: textures)
        let required = unresolved(plan)
        if !required.isEmpty, let supplement {
            let additional = supplement.textures.filter {
                required.contains($0.lookupName) && (material == nil || $0.lookupName == material)
            }
            if additional.count == required.count {
                let addedBytes = additional.flatMap(\.mipLevels).reduce(0) { $0 + ($1.rgba8?.count ?? 0) }
                let combined = NativeRenderWareTXD.TextureDictionary(version: textures.version, deviceID: textures.deviceID,
                    textures: textures.textures + additional, decodedByteCount: textures.decodedByteCount + addedBytes)
                plan = try NativeRenderWareModel.prepare(dff: geometry, txd: combined)
            }
        }
        let missing = unresolved(plan)
        if !missing.isEmpty && !NativeISOModelInstallation.hasVerifiedUntexturedMaterial(in: bytes, named: missing) {
            let pair = NativeISORegionInstallation.digest(bytes) + dictionaryDigest
            guard authoredUnboundRasters[NativeISORegionInstallation.digest(Data(pair.utf8))] == missing else {
                throw fail("LOD dictionary lacks material: " + missing.sorted().joined(separator: ", "))
            }
        }
        guard !plan.draws.isEmpty else { throw fail("LOD model has no drawable material.") }
        return (plan, !required.isEmpty && missing.isEmpty)
    }

    private static func decodeDictionary(_ bytes: Data) throws -> NativeRenderWareTXD.TextureDictionary {
        var limits = NativeRenderWareTXD.Limits.default
        limits.maximumDecodedBytes = modelLimit
        return try NativeRenderWareTXD.decode(bytes, limits: limits)
    }

    private static func fits(_ plan: NativeRenderWareModel.Plan, dictionary: NativeRenderWareTXD.TextureDictionary,
                             supplement: NativeRenderWareTXD.TextureDictionary?) -> Bool {
        plan.meshByteCount + dictionary.decodedByteCount + (supplement?.decodedByteCount ?? 0) <= modelLimit
    }

    private static func verifyModel(_ raw: Data, textures: NativeRenderWareTXD.TextureDictionary,
                                    dictionaryDigest: String,
                                    supplement: NativeRenderWareTXD.TextureDictionary?,
                                    material: String?) throws -> NativeRenderWareModel.Plan {
        let (plan, usedSupplement) = try model(raw, using: textures, dictionaryDigest: dictionaryDigest,
                                               supplement: supplement, material: material)
        guard usedSupplement == (supplement != nil) else { throw fail("Invalid supplemental detail dictionary.") }
        guard fits(plan, dictionary: textures, supplement: supplement) else { throw fail("An original detail model exceeds the decode limit.") }
        return plan
    }

    private static func carlotSource(from archive: NativeISOArchiveModel, cancellation: NativeISOExtraction.Cancellation) throws -> (Data, String)? {
        for source in carlotDictionaries {
            try check(cancellation)
            if let bytes = try archive.textureDictionary(named: source.name, cancellation: cancellation),
               bytes.count <= 1 << 20, NativeISORegionInstallation.digest(bytes) == source.digest {
                return (bytes, source.digest)
            }
        }
        return nil
    }

    /// A stream's LOD index always addresses the original text IPL of its map group.
    private static func stem(_ path: String) -> String {
        let name = URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
        return name.components(separatedBy: "_stream")[0]
    }

    static func stage(rows: [(String,[Instance])], definitions: [Int: NativeWorldPlacement.Definition],
                      accepted: Set<Source>, nearbyParents: Set<Source>, standaloneCandidates: Set<Source> = [], archive: NativeISOArchiveModel,
                      originalTextures: (String) throws -> NativeRenderWareTXD.TextureDictionary?,
                      nearDictionaries: [Int: String],
                      directory: URL, filename: String = Self.filename, cancellation: NativeISOExtraction.Cancellation) throws -> Index? {
        let texts = rows.filter { $0.0.contains("/") }
        var parents: [String:String] = [:], instances: [Source:Instance] = [:], children: [Source:[Source]] = [:]
        for (path, _) in texts {
            guard parents.updateValue(path, forKey: stem(path)) == nil else { throw fail("Ambiguous text IPL parent for a detail model.") }
        }
        for (member, placements) in rows {
            try check(cancellation)
            guard let parentPath = parents[stem(member)] else { throw fail("Unknown source of detail model indices.") }
            for (slot, row) in placements.enumerated() {
                let source = Source(sourcePath: member, originalSlot: slot)
                if member == parentPath || accepted.contains(source) { instances[source] = row }
                if row.lodIndex >= 0 {
                    children[.init(sourcePath: parentPath, originalSlot: row.lodIndex), default: []].append(source)
                }
            }
        }

        var dictionaries: [Part] = [], meshes: [Mesh] = [], links: [Link] = []
        var textureData = Data(), geometryData = Data()
        var recent: (digest: String, texture: NativeRenderWareTXD.TextureDictionary)?
        var models = Set<Int>(), storedDictionaries = Set<String>(), groupCount = 0
        var supplements: [Int: String] = [:]
        var archiveCompanions = Set<Int>()
        var omissions: [Omission] = []
        var standalone: [Standalone] = []
        let individual = standaloneCandidates.intersection(standaloneSources.keys)
        let parentsToInstall = Set(children.keys).union(individual)
        for parent in parentsToInstall.sorted(by: { ($0.sourcePath,$0.originalSlot) < ($1.sourcePath,$1.originalSlot) }) {
            try check(cancellation)
            guard let far = instances[parent] else { continue }
            let group = children[parent] ?? []
            let isStandalone = group.isEmpty && individual.contains(parent) && standaloneSources[parent] == far.modelID
            let installedChildren = group.filter(accepted.contains)
            if !isStandalone && installedChildren.isEmpty && !nearbyParents.contains(parent) { continue }
            func omit(_ reason: String) {
                omissions.append(.init(source: parent, modelID: far.modelID, reason: reason))
            }
            guard isStandalone || !installedChildren.isEmpty else { omit("LOD child outside installed coverage"); continue }
            guard installedChildren.count == group.count, group.count <= maximumChildrenPerGroup else {
                omit("Shared LOD requires all original child placements"); continue
            }
            guard !accepted.contains(parent), far.isVisibleInExterior,
                  let farDef = definitions[far.modelID],
                  farDef.drawDistances.count == 1, let farDistance = farDef.drawDistances.first, farDistance > 0, farDistance <= 10_000,
                  groupCount < maximumGroups
            else { omit("Unsupported LOD placement, draw distances or activity"); continue }
            if far.lodIndex != -1 {
                // A verified single-child outer proxy at the same transform and
                // distance has no separate range when its intermediate is resident.
                let outerSource = Source(sourcePath: parent.sourcePath, originalSlot: far.lodIndex)
                guard !isStandalone, let outer = instances[outerSource], outer.lodIndex == -1, outer.isVisibleInExterior,
                      outer.position == far.position, outer.rotation == far.rotation, outer.interiorFlags == far.interiorFlags,
                      children[outerSource] == [parent],
                      let outerDef = definitions[outer.modelID], outerDef.animation == nil, farDef.animation == nil,
                      outerDef.timeOn == farDef.timeOn, outerDef.timeOff == farDef.timeOff,
                      outerDef.drawDistances == farDef.drawDistances else {
                    omit("Unsupported nested original LOD placement"); continue
                }
            }
            let animated = farDef.animation != nil
            guard !animated || (!isStandalone && far.modelID == oilPumpModelID &&
                farDef.modelName.lowercased() == oilPumpModel && farDef.animation?.lowercased() == oilPumpGroup) else {
                omit("Unsupported original distant model animation"); continue
            }
            let hours = farDef.timeOn.map { NativeISORegionInstallation.Hours(on: $0, off: farDef.timeOff ?? -1) }
            guard (farDef.timeOn == nil) == (farDef.timeOff == nil), hours?.valid != false,
                  !isStandalone || hours == nil else {
                omit("Unsupported LOD placement hours"); continue
            }
            let groupLinks: [Link] = installedChildren.compactMap { child in
                // The verified near model keeps its own animation. Its
                // authored static proxy only replaces the drawing at range.
                guard let near = instances[child], near.isVisibleInExterior, let definition = definitions[near.modelID],
                      definition.drawDistances.count == 1,
                      let nearDistance = definition.drawDistances.first, nearDistance > 0, nearDistance <= farDistance else { return nil }
                let childHours = definition.timeOn.map { NativeISORegionInstallation.Hours(on: $0, off: definition.timeOff ?? -1) }
                guard (definition.timeOn == nil) == (definition.timeOff == nil), childHours?.valid != false,
                      hours == nil || childHours == hours else { return nil }
                return .init(child: child, nearModelID: near.modelID, nearDistance: nearDistance,
                             parent: parent, modelID: far.modelID, name: farDef.modelName, position: far.position,
                             rotation: far.rotation, interiorFlags: far.interiorFlags, farDistance: farDistance,
                             hours: hours, childHours: hours == nil ? childHours : nil)
            }
            guard groupLinks.count == group.count else { omit("Unsupported LOD child placement or distance"); continue }
            // Use materials only from the original, directly linked near
            // placements. All children must name the same verified dictionary.
            let firstDictionary = groupLinks.first.flatMap { nearDictionaries[$0.nearModelID] }
            let sameDictionary = groupLinks.allSatisfy { nearDictionaries[$0.nearModelID] == firstDictionary }
            let childDictionary = sameDictionary ? firstDictionary : nil
            if let previous = supplements[far.modelID], previous != childDictionary {
                omit("LOD child uses a different original material dictionary"); continue
            }
            if archiveCompanions.contains(far.modelID), isStandalone || !groupLinks.allSatisfy(isCarlotLink) {
                omit("Original archive companion applies to a different placement"); continue
            }
            if !models.contains(far.modelID) {
                guard try archive.containsSourcePair(modelName: farDef.modelName, textureName: farDef.textureName) else {
                    omit("Missing original LOD model or texture archive member"); continue
                }
                let pair = try archive.sourcePair(modelName: farDef.modelName, textureName: farDef.textureName, cancellation: cancellation)
                let digest = NativeISORegionInstallation.digest(pair.txd)
                let existing = try originalTextures(digest)
                let storeDictionary = existing == nil && !storedDictionaries.contains(digest)
                let newTextureBytes = storeDictionary ? pair.txd.count : 0
                guard pair.dff.count <= 1 << 20, pair.txd.count <= 4 << 20,
                      pair.dff.count + newTextureBytes <= payloadLimit - textureData.count - geometryData.count else { omit("LOD source byte budget"); continue }
                let texture: NativeRenderWareTXD.TextureDictionary
                let plan: NativeRenderWareModel.Plan
                let usedSupplement: Bool
                var availableSupplement: NativeRenderWareTXD.TextureDictionary? = try childDictionary.flatMap { key in
                    guard key != digest, acceptsChildDictionary(key, primary: digest, installed: nearDictionaries[far.modelID]) else { return nil }
                    return try originalTextures(key)
                }
                var extraBytes: (Data, String)?
                var sourceDigest = childDictionary
                do {
                    let cached = recent?.digest == digest ? recent?.texture : nil
                    texture = try existing ?? cached ?? decodeDictionary(pair.txd)
                    if existing == nil { recent = (digest, texture) }
                    do {
                        (plan, usedSupplement) = try model(pair.dff, using: texture, dictionaryDigest: digest,
                                                          supplement: availableSupplement)
                    } catch NativeISOExtraction.Failure.invalid(let detail)
                                where !isStandalone && detail == "LOD dictionary lacks material: carlot1_lan" &&
                                      groupLinks.allSatisfy(isCarlotLink) && nearDictionaries[far.modelID] == nil {
                        guard let source = try carlotSource(from: archive, cancellation: cancellation), source.1 != digest else {
                            throw fail(detail)
                        }
                        let original = try originalTextures(source.1)
                        if original == nil && !storedDictionaries.contains(source.1) {
                            guard source.0.count <= payloadLimit - textureData.count - geometryData.count - pair.dff.count - newTextureBytes else {
                                throw fail("LOD source byte budget")
                            }
                            extraBytes = source
                        }
                        availableSupplement = try original ?? decodeDictionary(source.0)
                        sourceDigest = source.1
                        (plan, usedSupplement) = try model(pair.dff, using: texture, dictionaryDigest: digest,
                                                          supplement: availableSupplement, material: "carlot1_lan")
                    }
                } catch NativeISOExtraction.Failure.cancelled {
                    throw NativeISOExtraction.Failure.cancelled
                } catch NativeISOExtraction.Failure.invalid(let detail) {
                    omit(String(detail.prefix(240))); continue
                } catch { omit("LOD geometry or texture format is unsupported"); continue }
                guard fits(plan, dictionary: texture, supplement: usedSupplement ? availableSupplement : nil),
                      let bounds = try? NativeRenderWareModel.Bounds(plan: plan) else {
                    omit("LOD model decode budget or invalid visual bounds"); continue
                }
                var motion: (Data, AnimationRecord)?
                if animated {
                    do {
                        let bytesLeft = payloadLimit - textureData.count - geometryData.count -
                            pair.dff.count - newTextureBytes - (extraBytes?.0.count ?? 0)
                        guard let bytes = try archive.animationBlock(named: oilPumpGroup, cancellation: cancellation),
                              bytes.count == 5_008, bytes.count <= bytesLeft else {
                            throw fail("The original distant oil-pump animation is missing or oversized.")
                        }
                        let rig = try makeOilPumpRig(clump: pair.dff, motion: bytes, plan: plan, cancellation: cancellation)
                        motion = (bytes, .init(source: .init(bytes: bytes.count, digest: oilPumpMotion), sweepRadius: rig.sweepRadius))
                    } catch NativeISOExtraction.Failure.cancelled {
                        throw NativeISOExtraction.Failure.cancelled
                    } catch { omit("The original distant oil-pump animation could not be verified"); continue }
                }
                if storeDictionary {
                    storedDictionaries.insert(digest)
                    dictionaries.append(.init(bytes: pair.txd.count, digest: digest))
                    textureData.append(pair.txd)
                }
                if let (bytes, key) = extraBytes {
                    storedDictionaries.insert(key)
                    dictionaries.append(.init(bytes: bytes.count, digest: key))
                    textureData.append(bytes)
                }
                let spec = Mesh(id: far.modelID, dff: .init(bytes: pair.dff.count, digest: NativeISORegionInstallation.digest(pair.dff)),
                                dictionary: digest, additionalDictionary: usedSupplement ? sourceDigest : nil, bounds: bounds,
                                animation: motion?.1, textureName: farDef.textureName.lowercased())
                if spec.archiveMaterial == nil { supplements[far.modelID] = spec.additionalDictionary }
                else { archiveCompanions.insert(far.modelID) }
                meshes.append(spec)
                geometryData.append(pair.dff)
                if let motion { geometryData.append(motion.0) }
                models.insert(far.modelID)
            }
            if isStandalone {
                standalone.append(.init(source: parent, modelID: far.modelID, name: farDef.modelName,
                                        position: far.position, rotation: far.rotation, interiorFlags: far.interiorFlags,
                                        farDistance: farDistance))
            } else {
                links.append(contentsOf: groupLinks)
            }
            groupCount += 1
        }
        guard !links.isEmpty || !omissions.isEmpty || !standalone.isEmpty else { return nil }
        let index = Index(dictionaries: dictionaries, models: meshes, links: links, omissions: omissions,
                          standalone: standalone.isEmpty ? nil : standalone)
        guard try index.size() == textureData.count + geometryData.count else { throw fail("Incomplete original detail model data.") }
        let url = directory.appendingPathComponent(filename)
        try textureData.write(to: url, options: .withoutOverwriting)
        let handle = try FileHandle(forWritingTo: url)
        defer { try? handle.close() }
        _ = try handle.seekToEnd()
        try handle.write(contentsOf: geometryData)
        try handle.synchronize()
        return index
    }

    static func restore(_ index: Index, from input: FileHandle, receipt: NativeISOModelInstallation.ReceiptFile,
                        originalDictionary: (String) -> DictionarySource?, near: [Source:Instance], nearDictionaries: [Int:String],
                        nearHours: [Int: NativeISORegionInstallation.Hours] = [:],
                        cancellation: NativeISOExtraction.Cancellation?, published: Bool = false) throws -> [Source:Asset] {
        _ = try index.size()
        func page(_ part: Part) throws -> SourcePage {
            try check(cancellation)
            let offset = try input.offset()
            try input.seek(toOffset: offset + UInt64(part.bytes))
            return .init(part: part, file: receipt, offset: offset)
        }
        var dictionaries: [String: DictionarySource] = [:]
        var models: [Int: (page: MeshPage, spec: Mesh)] = [:]
        var cache = NativeISOModelInstallation.DictionaryCache()
        let useSavedBounds = published && index.models.allSatisfy { $0.bounds != nil }
        for spec in index.dictionaries {
            guard originalDictionary(spec.digest) == nil else { throw fail("Original detail catalog repeats an installed dictionary.") }
            let source = DictionarySource.original(try page(spec))
            if !useSavedBounds { _ = try source.resolve(using: &cache) }
            dictionaries[spec.digest] = source
        }
        for spec in index.models {
            guard let primary = originalDictionary(spec.dictionary) ?? dictionaries[spec.dictionary] else {
                throw fail("Missing verified original detail dictionary.")
            }
            let supplement = spec.additionalDictionary.flatMap { digest in
                originalDictionary(digest) ?? (spec.archiveMaterial == nil ? nil : dictionaries[digest])
            }
            guard (supplement != nil) == (spec.additionalDictionary != nil) else { throw fail("Missing supplemental detail dictionary.") }
            let clump = try page(spec.dff)
            let animation: AnimationPage? = try spec.animation.map {
                try .init(source: page($0.source), sweepRadius: $0.sweepRadius)
            }
            let bounds: NativeRenderWareModel.Bounds
            if useSavedBounds, let saved = spec.bounds {
                bounds = saved
            } else {
                let textures = try primary.resolve(using: &cache)
                let additional = try supplement?.resolve(using: &cache)
                let bytes = try clump.read()
                let plan = try verifyModel(bytes, textures: textures, dictionaryDigest: spec.dictionary,
                                           supplement: additional, material: spec.archiveMaterial)
                _ = try animation?.rig(clump: bytes, plan: plan)
                bounds = try .init(plan: plan)
                if let saved = spec.bounds, !bounds.matchesStreamingBounds(saved) { throw fail("Original detail model streaming bounds mismatch.") }
            }
            models[spec.id] = (.init(clump: clump, dictionary: primary, supplement: supplement,
                                    supplementMaterial: spec.archiveMaterial, dictionaryDigest: spec.dictionary, bounds: bounds,
                                    animation: animation, textureName: spec.textureName), spec)
        }
        var result: [Source:Asset] = [:]
        for link in index.links {
            guard let child = near[link.child], child.modelID == link.nearModelID, child.lodIndex == link.parent.originalSlot,
                  link.parent.sourcePath.contains("/"), stem(link.child.sourcePath) == stem(link.parent.sourcePath),
                  !link.name.isEmpty, link.name.utf8.count <= 23, Instance.visibleInExterior(interiorFlags: link.interiorFlags),
                  link.nearDistance.isFinite, link.nearDistance > 0, link.nearDistance <= link.farDistance, link.farDistance <= 10_000,
                  link.hours?.valid != false, link.childHours?.valid != false, link.childHours == nil || link.hours == nil,
                  (link.childHours ?? link.hours) == nearHours[link.nearModelID],
                  let model = models[link.modelID],
                  model.spec.additionalDictionary.map({ digest in
                      if model.spec.archiveMaterial != nil {
                          return nearDictionaries[link.modelID] == nil && isCarlotLink(link)
                      }
                      return digest == nearDictionaries[link.nearModelID] &&
                          acceptsChildDictionary(digest, primary: model.spec.dictionary, installed: nearDictionaries[link.modelID])
                  }) ?? true
            else { throw fail("Invalid installed near-to-far placement link.") }
            let instance = Instance(modelID: link.modelID, modelName: link.name, interiorFlags: link.interiorFlags,
                                    position: link.position, rotation: link.rotation, lodIndex: -1)
            _ = try instance.worldTransform()
            result[link.child] = Asset(source: link.parent, nearModelID: child.modelID, nearDistance: link.nearDistance,
                                       modelID: link.modelID, instance: instance, farDistance: link.farDistance, hours: link.hours, mesh: model.page,
                                       geometryID: model.spec.dff.digest, textureID: model.spec.dictionary, additionalTextureID: model.spec.additionalDictionary)
        }
        for row in index.standalone ?? [] {
            guard near[row.source] == nil, !row.name.isEmpty, row.name.utf8.count <= 23,
                  Instance.visibleInExterior(interiorFlags: row.interiorFlags),
                  row.farDistance.isFinite, row.farDistance > 0, row.farDistance <= 10_000,
                  let model = models[row.modelID], model.spec.additionalDictionary == nil else {
                throw fail("Invalid installed standalone distant placement.")
            }
            let instance = Instance(modelID: row.modelID, modelName: row.name, interiorFlags: row.interiorFlags,
                                    position: row.position, rotation: row.rotation, lodIndex: -1)
            _ = try instance.worldTransform()
            result[row.source] = Asset(source: row.source, nearModelID: nil, nearDistance: 0,
                                       modelID: row.modelID, instance: instance, farDistance: row.farDistance, hours: nil, mesh: model.page,
                                       geometryID: model.spec.dff.digest, textureID: model.spec.dictionary, additionalTextureID: nil)
        }
        return result
    }
}
