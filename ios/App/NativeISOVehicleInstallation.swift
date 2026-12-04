// SPDX-License-Identifier: AGPL-3.0-only
import Darwin
import Foundation
import simd

/// Original road-car resources from the supplied PC archive and cabinet.
/// New catalogs store the common sources once. Older single-car receipts remain readable.
enum NativeISOVehicleInstallation {
    private typealias Section = NativeISORegionInstallation
    static let slot = 411
    static let stagedName = "original-411.resources"
    private static let names = ["data/vehicles.ide", "models/gta3.img/infernus.dff", "models/gta3.img/infernus.txd", "models/generic/vehicle.txd", "data/carcols.dat"]
    private static let limits = [1024 * 1024, 4 * 1024 * 1024, 4 * 1024 * 1024, 8 * 1024 * 1024, 1024 * 1024]
    private static let maxBytes = 12 * 1024 * 1024
    private static let legacyCatalogLimit = 32 << 20
    private static let catalogLimit = 192 << 20
    struct Part: Codable { let name: String; let bytes: Int; let sha256: String }
    struct HandlingSource: Codable {
        let bytes: Int
        let sha256: String
        let row: String
    }
    enum Vehicle: Int, CaseIterable {
        case peren = 404, infernus = 411, taxi = 420, cabbie = 438, admiral = 445
        case pcj600 = 461, faggio = 462, oceanic = 467, sanchez = 468, dinghy = 473, bmx = 481, greenwoo = 492
        case cruiser = 509, mountainBike = 510, policeMotorcycle = 523, sultan = 560, dodo = 593, losSantosPolice = 596
        var name: String {
            switch self {
            case .peren: return "peren"
            case .infernus: return "infernus"
            case .taxi: return "taxi"
            case .cabbie: return "cabbie"
            case .admiral: return "admiral"
            case .pcj600: return "pcj600"
            case .faggio: return "faggio"
            case .oceanic: return "oceanic"
            case .sanchez: return "sanchez"
            case .dinghy: return "dinghy"
            case .bmx: return "bmx"
            case .greenwoo: return "greenwoo"
            case .cruiser: return "bike"
            case .mountainBike: return "mtbike"
            case .policeMotorcycle: return "copbike"
            case .sultan: return "sultan"
            case .dodo: return "dodo"
            case .losSantosPolice: return "copcarla"
            }
        }
        var handling: String {
            switch self {
            case .pcj600: return "BIKE"
            case .faggio: return "MOPED"
            case .sanchez: return "DIRTBIKE"
            case .cruiser: return "CHOPPERB"
            case .mountainBike: return "MTB"
            case .policeMotorcycle: return "HPV1000"
            case .losSantosPolice: return "POLICE_LA"
            default: return name.uppercased()
            }
        }
        var riderAnimationGroup: String? {
            switch self {
            case .pcj600, .policeMotorcycle: return "bikes"
            case .faggio: return "bikev"
            case .sanchez: return "biked"
            case .bmx: return "bmx"
            case .cruiser: return "choppa"
            case .mountainBike: return "mtb"
            default: return nil
            }
        }
        var sourceClass: String {
            switch self {
            case .pcj600, .faggio, .sanchez, .policeMotorcycle: return "bike"
            case .bmx, .cruiser, .mountainBike: return "bmx"
            case .dinghy: return "boat"
            case .dodo: return "plane"
            default: return "car"
            }
        }
        var displayName: String {
            switch self {
            case .peren: return "Perennial"
            case .greenwoo: return "Greenwood"
            case .pcj600: return "PCJ-600"
            case .policeMotorcycle: return "HPV1000"
            case .bmx: return "BMX"
            case .cruiser: return "Bike"
            case .mountainBike: return "Mountain Bike"
            case .losSantosPolice: return "Police"
            default: return name.capitalized
            }
        }
        var needsHandling: Bool { riderAnimationGroup != nil || self == .dinghy || self == .dodo }
        var modelPath: String { "models/gta3.img/" + name + ".dff" }
        var texturePath: String { "models/gta3.img/" + name + ".txd" }
    }
    fileprivate struct ModelDependencies {
        let descriptor: Descriptor
        let shared: NativeRenderWareTXD.TextureDictionary
        let originalDictionary: () throws -> Data
    }

    struct Asset {
        let modelID: Int
        let modelName: String
        var displayName: String? = nil
        let textureName: String
        let sharedTextureNames: Set<String>
        let handlingIdentifier: String
        let riderAnimationGroup: String?
        private(set) var plan: NativeRenderWareModel.Plan
        let colors: Data
        let paint: NativeVehiclePaint?
        let bodyOrigin: Float
        private(set) var physicsInputs: (ide: Data, dff: Data, handling: NativeOriginalVehicleHandling)?
        let bicycleParameters: [String: Double]?
        let boatParameters: [String: Any]?
        let flightParameters: [String: Any]?
        private(set) var isPersonalReplacement = false
        fileprivate var modelDependencies: ModelDependencies? = nil

        func applyingHandling(_ override: NativeOriginalVehicleHandling) -> Self? {
            guard let input = physicsInputs else { return nil }
            let handling = input.handling.applyingPersonalDrivingValues(from: override)
            var result = self
            result.physicsInputs = (input.ide, input.dff, handling)
            return result
        }

        func replacingModel(_ dff: Data, dictionary: Data?, ownOverrides: [String: NativeRenderWareTXD.Texture] = [:],
                            sharedOverrides: [String: NativeRenderWareTXD.Texture] = [:]) throws -> Self? {
            guard let dependencies = modelDependencies, let inputs = physicsInputs else { return nil }
            let shared = Self.overlay(sharedOverrides, onto: dependencies.shared)
            let source = try dictionary ?? dependencies.originalDictionary()
            let own = try Self.overlay(ownOverrides, onto: NativeISOVehicleInstallation.decodeDictionary(source, alongside: shared))
            var replacement = try NativeISOVehicleInstallation.asset(dependencies.descriptor, ide: inputs.ide,
                dff: dff, own: own, shared: shared, colors: colors, handling: inputs.handling,
                bicycleParameters: bicycleParameters, boatParameters: boatParameters, flightParameters: flightParameters)
            let originalBounds = try NativeRenderWareModel.Bounds(plan: plan)
            let replacementBounds = try NativeRenderWareModel.Bounds(plan: replacement.plan)
            guard replacementBounds.radius <= max(4, originalBounds.radius * 4),
                  simd_distance(replacementBounds.center, originalBounds.center) <= max(4, originalBounds.radius * 2)
            else { return nil }
            replacement.displayName = displayName
            replacement.isPersonalReplacement = true
            return replacement
        }

        private static func overlay(_ rasters: [String: NativeRenderWareTXD.Texture],
                                    onto dictionary: NativeRenderWareTXD.TextureDictionary) -> NativeRenderWareTXD.TextureDictionary {
            guard !rasters.isEmpty else { return dictionary }
            var remaining = rasters
            let original = dictionary.textures.map { remaining.removeValue(forKey: $0.lookupName) ?? $0 }
            let textures = original + remaining.keys.sorted().compactMap { remaining[$0] }
            let bytes = textures.reduce(0) { count, texture in
                count + texture.mipLevels.reduce(0) { $0 + ($1.rgba8?.count ?? 0) }
            }
            return .init(version: dictionary.version, deviceID: dictionary.deviceID, textures: textures, decodedByteCount: bytes)
        }

        func replacingTextures(own: [String: NativeRenderWareTXD.Texture],
                               shared: [String: NativeRenderWareTXD.Texture],
                               maximumTextureBytes: Int) -> Self? {
            // The common dictionary takes precedence over the vehicle's own
            // dictionary, even when both contain the same raster name.
            var rasters = own.filter { !sharedTextureNames.contains($0.key) }
            for name in sharedTextureNames { rasters[name] = shared[name] }
            guard let replacement = plan.replacingRasters(rasters, excluding: []),
                  replacement.plan.textureByteCount <= maximumTextureBytes else { return nil }
            var asset = self
            asset.plan = replacement.plan
            return asset
        }
    }
    static let catalogStagedName = "original-road-cars-v1.resources"
    private static let commonNames = ["data/vehicles.ide", "models/generic/vehicle.txd", "data/carcols.dat", "data/handling.cfg"]
    private static let commonLimits = [1<<20, 8<<20, 256<<10, 2<<20]

    struct Descriptor: Codable, Equatable {
        let modelID: Int
        let model: String
        let dictionary: String
        let sourceClass: String
        let handling: String
        let animation: String

        var riderAnimationGroup: String? {
            sourceClass == "bike" || sourceClass == "bmx" ? animation : nil
        }
        var needsHandling: Bool {
            riderAnimationGroup != nil || sourceClass == "boat" || sourceClass == "plane"
        }
        var modelPath: String { "models/gta3.img/" + model + ".dff" }
        var texturePath: String { "models/gta3.img/" + dictionary + ".txd" }

        private static func validName(_ name: String, limit: Int) -> Bool {
            (1...limit).contains(name.utf8.count) && name.utf8.allSatisfy {
                (97...122).contains($0) || (48...57).contains($0) || $0 == 95
            }
        }

        var isValid: Bool {
            (400...611).contains(modelID) && Self.validName(model, limit: 24) &&
                Self.validName(dictionary, limit: 24) && Self.validName(handling.lowercased(), limit: 32) &&
                Self.validName(animation, limit: 32) &&
                ["car", "bike", "bmx", "boat", "plane", "heli", "mtruck", "quad", "trailer", "train"].contains(sourceClass)
        }

        static func read(_ data: Data, onTextKey: ((Int, String) -> Void)? = nil) throws -> [Int: Self] {
            guard data.count <= limits[0], let text = String(data: data, encoding: .isoLatin1) else {
                throw fail("Invalid original vehicle definitions.")
            }
            var inCars = false
            var result: [Int: Self] = [:]
            for raw in text.split(whereSeparator: \.isNewline) {
                let line = raw.prefix { $0 != "#" }.trimmingCharacters(in: .whitespaces).lowercased()
                if line == "cars" { inCars = true; continue }
                if line == "end" { inCars = false; continue }
                guard inCars, !line.isEmpty else { continue }
                let fields = line.split { $0 == "," || $0.isWhitespace }
                // This section can include unused IDs outside the retail range.
                guard let first = fields.first, let id = Int(first) else {
                    throw fail("Invalid record in the original vehicle definitions.")
                }
                guard (400...611).contains(id) else { continue }
                guard fields.count >= 7 else { throw fail("Incomplete original vehicle definition.") }
                let descriptor = Self(modelID: id, model: String(fields[1]), dictionary: String(fields[2]),
                                      sourceClass: String(fields[3]), handling: fields[4].uppercased(), animation: String(fields[6]))
                guard descriptor.isValid, result.updateValue(descriptor, forKey: id) == nil else {
                    throw fail("Invalid or duplicate original vehicle definition \(id).")
                }
                onTextKey?(id, fields[5].uppercased())
            }
            return result
        }
    }

    struct CarIndex: Codable {
        let modelID: Int
        let dff: Part
        let txd: Part
        var descriptor: Descriptor? = nil
        var bodyOrigin: Float? = nil
        var bodyOriginVersion: Int? = nil

        func verifyBodyOrigin(_ actual: Float, dff: Data) throws {
            if let bodyOrigin, abs(actual - bodyOrigin) > 0.0001 {
                // A pre-wheel-instancing receipt records the raw clump floor. Authenticate
                // that floor before accepting the corrected runtime geometry for the same DFF.
                guard bodyOriginVersion == nil,
                      abs((try NativeRenderWareVehicle.bodyOrigin(model: NativeRenderWareDFF.decode(dff),
                          replicatingRoadWheels: false)) - bodyOrigin) <= 0.0001 else {
                    throw fail("Mismatched original vehicle origin.")
                }
            }
        }
    }
    struct Catalog: Codable {
        let common: [Part]
        let cars: [CarIndex]
        var version: Int? = nil
        var displayNames: [Int: String]? = nil

        func validatedSize() throws -> Int {
            let expanded = version == 2
            let budget = expanded ? catalogLimit : legacyCatalogLimit
            guard version == nil || expanded, (3...4).contains(common.count),
                  (1...(expanded ? 212 : Vehicle.allCases.count)).contains(cars.count),
                  cars.map(\.modelID) == cars.map(\.modelID).sorted(), Set(cars.map(\.modelID)).count == cars.count else {
                throw fail("Invalid original vehicle catalog.")
            }
            var total = 0
            if let displayNames {
                let ids = Set(cars.map(\.modelID))
                guard displayNames.count <= ids.count, displayNames.allSatisfy({ id, text in
                    ids.contains(id) && (1...96).contains(text.utf8.count) &&
                        text.utf8.allSatisfy { (32...126).contains($0) }
                }) else { throw fail("Invalid installed vehicle display names.") }
            }
            func add(_ part: Part, name: String, limit: Int) throws {
                guard part.name == name, (1...limit).contains(part.bytes), NativeResourceManifest.validDigest(part.sha256),
                      part.bytes <= budget - total else { throw fail("Invalid source in original vehicle catalog: " + name) }
                total += part.bytes
            }
            for (i, part) in common.enumerated() { try add(part, name: commonNames[i], limit: commonLimits[i]) }
            for car in cars {
                if expanded {
                    guard let descriptor = car.descriptor, descriptor.isValid, descriptor.modelID == car.modelID,
                          !descriptor.needsHandling || common.count == 4,
                          car.bodyOriginVersion == nil || (car.bodyOriginVersion == 2 && car.bodyOrigin != nil),
                          car.bodyOrigin.map({ $0.isFinite && abs($0) <= 100 }) ?? true else {
                        throw fail("Invalid source definition in original vehicle catalog.")
                    }
                    try add(car.dff, name: descriptor.modelPath, limit: limits[1])
                    try add(car.txd, name: descriptor.texturePath, limit: limits[2])
                    continue
                }
                guard let v = Vehicle(rawValue: car.modelID),
                      car.descriptor == nil, car.bodyOrigin == nil, car.bodyOriginVersion == nil,
                      !v.needsHandling || common.count == 4 else { throw fail("Unknown or incomplete original road vehicle.") }
                try add(car.dff, name: v.modelPath, limit: limits[1])
                try add(car.txd, name: v.texturePath, limit: limits[2])
            }
            return total
        }
    }
    struct Index: Codable {
        let modelID: Int
        let parts: [Part]
        var handling: HandlingSource? = nil
        func validatedSize() throws -> Int {
            guard modelID == slot, parts.count == names.count else { throw fail("Unknown installed original vehicle.") }
            if let handling {
                guard (1...2_097_152).contains(handling.bytes), NativeResourceManifest.validDigest(handling.sha256),
                      handling.row.utf8.count <= 4096 else { throw fail("Invalid original handling source.") }
            }
            var total = 0
            for (i, part) in parts.enumerated() {
                guard part.name == names[i], (1...limits[i]).contains(part.bytes),
                      NativeResourceManifest.validDigest(part.sha256), part.bytes <= maxBytes - total else { throw fail("Invalid original vehicle source index.") }
                total += part.bytes
            }
            return total
        }
    }
    private static func fail(_ message: String) -> NativeISOExtraction.Failure { .invalid(message) }
    private static func check(_ cancellation: NativeISOExtraction.Cancellation?) throws {
        if cancellation?.isCancelled == true { throw NativeISOExtraction.Failure.cancelled }
    }
    private static let textTableName = "text/american.gxt"

    private static func textTableEntry(_ entries: [NativeISOExtraction.Entry]) throws -> NativeISOExtraction.Entry? {
        let matches = entries.filter { $0.path.lowercased() == textTableName }
        guard matches.count <= 1 else { throw fail("Ambiguous original vehicle text table.") }
        guard let entry = matches.first else { return nil }
        guard entry.source == .cabinet, (1...UInt64(4 << 20)).contains(entry.bytes) else {
            throw fail("Invalid original vehicle text table.")
        }
        return entry
    }

    private static func displayNames(table: Data, keys: [Int: String], models: Set<Int>) throws -> [Int: String] {
        let names = try NativeOriginalVehicleLabels.labels(table: table, keys: Set(keys.values))
        var result: [Int: String] = [:]
        for model in models {
            if let key = keys[model], let name = names[key], name.utf8.count <= 96 {
                result[model] = name
            }
        }
        return result
    }

    static func updateDisplayNames(matching originalIDE: Part, models: Set<Int>, from iso: URL, in work: URL,
                                   cancellation: NativeISOExtraction.Cancellation) throws -> [Int: String] {
        guard originalIDE.name == commonNames[0], (1...commonLimits[0]).contains(originalIDE.bytes),
              models.allSatisfy({ (400...611).contains($0) }) else { throw fail("Invalid installed vehicle definitions.") }
        return try NativeISOExtraction.withCoordinatedRead(of: iso) { source in
            let reader = try NativeISOExtraction(source: source, cancellation: cancellation)
            guard let text = try textTableEntry(reader.entries) else { return [:] }
            let ides = reader.entries.filter { $0.path.lowercased() == commonNames[0] }
            guard !ides.isEmpty else { return [:] }
            guard ides.count == 1, let ide = ides.first, ide.source == .cabinet,
                  ide.bytes == UInt64(originalIDE.bytes) else { throw fail("The selected vehicle definitions do not match this installation.") }
            let directory = work.appendingPathComponent("vehicle-text", isDirectory: true)
            defer { try? FileManager.default.removeItem(at: directory) }
            try reader.extract(indices: [ide.index, text.index], to: directory)
            let definitions = try Data(contentsOf: directory.appendingPathComponent(ide.path))
            guard Section.digest(definitions) == originalIDE.sha256 else { throw fail("The selected vehicle definitions do not match this installation.") }
            var keys: [Int: String] = [:]
            _ = try Descriptor.read(definitions) { keys[$0] = $1 }
            let table = try Data(contentsOf: directory.appendingPathComponent(text.path))
            do {
                return try displayNames(table: table, keys: keys, models: models)
            } catch is NativeOriginalVehicleLabels.Failure {
                return [:]
            }
        }
    }
    /// Optional family. Validate every matching member even if another is missing.
    static func originalEffectEntries(in entries: [NativeISOExtraction.Entry]) throws -> [NativeISOExtraction.Entry]? {
        var selected: [NativeISOExtraction.Entry] = []
        for (path, limit) in NativeOriginalParticleResources.sourceFiles {
            let matches = entries.filter { $0.path.lowercased() == path }
            guard matches.count <= 1 else { throw fail("Ambiguous original effect source: " + path) }
            guard let entry = matches.first else { continue }
            guard entry.source == .cabinet, entry.bytes > 0, entry.bytes <= UInt64(limit) else {
                throw fail("Invalid original effect source: " + path)
            }
            selected.append(entry)
        }
        return selected.count == NativeOriginalParticleResources.sourceFiles.count ? selected : nil
    }
    static func stageCatalog(from iso: URL, archive: NativeISOArchiveModel, into stage: URL,
                             cancellation: NativeISOExtraction.Cancellation,
                             preparingHUD: ((Data, Data, Data) throws -> Void)? = nil,
                             preparingEffects: ((Data, Data, Data) throws -> Void)? = nil,
                             preparingFootsteps: ((Data, Data, URL, URL, Data, Data) throws -> Void)? = nil,
                             preparingSounds: ((Data, Data, URL, URL?) throws -> Void)? = nil) throws -> Catalog? {
        try check(cancellation)
        let directory = stage.appendingPathComponent("vehicle-cabinet", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        var textTable: Data?
        let selected = try NativeISOExtraction.withCoordinatedRead(of: iso) { source -> [NativeISOExtraction.Entry]? in
            let reader = try NativeISOExtraction(source: source, cancellation: cancellation)
            var entries: [NativeISOExtraction.Entry] = []
            for (i, name) in commonNames.enumerated() {
                let matches = reader.entries.filter { $0.path.lowercased() == name }
                if matches.isEmpty {
                    if name == "data/handling.cfg" { continue }
                    return nil
                }
                guard matches.count == 1, let entry = matches.first, entry.source == .cabinet,
                      (1...UInt64(commonLimits[i])).contains(entry.bytes) else { throw fail("Ambiguous or oversized original source: " + name) }
                entries.append(entry)
            }
            var sounds: [NativeISOExtraction.Entry] = []
            if preparingSounds != nil || preparingFootsteps != nil {
                let paths = [("audio/config/pakfiles.dat", 64 << 10), ("audio/config/banklkup.dat", 256 << 10), ("audio/sfx/genrl", 64 << 20)]
                for (name, maximum) in paths {
                    let found = reader.entries.filter { $0.path.lowercased() == name }
                    guard found.count <= 1 else { throw fail("Ambiguous vehicle audio file: " + name) }
                    guard let entry = found.first else { sounds.removeAll(); break }
                    guard entry.source == .cabinet, (1...UInt64(maximum)).contains(entry.bytes) else { throw fail("Invalid vehicle audio source: " + name) }
                    sounds.append(entry)
                }
            }
            var foot: [NativeISOExtraction.Entry] = []
            var executable: [NativeISOExtraction.Entry] = []
            if sounds.count == 3, preparingSounds != nil {
                let matches = reader.entries.filter { NativeOriginalVehicleSFX.PCRouting.isOriginalExecutablePath($0.path) }
                guard matches.count <= 1 else { throw fail("Ambiguous original vehicle audio executable.") }
                if let entry = matches.first {
                    guard entry.source == .cabinet, (1...UInt64(32 << 20)).contains(entry.bytes) else {
                        throw fail("Invalid original vehicle audio executable.")
                    }
                    executable = [entry]
                }
            }
            if sounds.count == 3, preparingFootsteps != nil {
                for (name,limit) in [("audio/sfx/feet",4<<20),("data/surfaud.dat",128<<10),("data/surfinfo.dat",128<<10)] {
                    let matches=reader.entries.filter{$0.path.lowercased()==name}
                    guard matches.count<=1 else {throw fail("Ambiguous original footstep file: "+name)}
                    guard let entry=matches.first else {foot.removeAll();break}
                    guard entry.source == .cabinet,(1...UInt64(limit)).contains(entry.bytes) else {throw fail("Invalid original footstep source: "+name)}
                    foot.append(entry)
                }
            }
            var hud: [NativeISOExtraction.Entry] = []
            if preparingHUD != nil {
                for (name,limit) in [("data/fonts.dat",65536),("models/fonts.txd",2<<20),("models/hud.txd",1<<20)] {
                    let matches=reader.entries.filter{$0.path.lowercased()==name}
                    guard matches.count<=1 else {throw fail("Ambiguous original HUD source: "+name)}
                    guard let entry=matches.first else {hud.removeAll();break}
                    guard entry.source == .cabinet,(1...UInt64(limit)).contains(entry.bytes) else {throw fail("Invalid original HUD source: "+name)}
                    hud.append(entry)
                }
            }
            var effects: [NativeISOExtraction.Entry] = []
            if preparingEffects != nil {
                effects = try originalEffectEntries(in: reader.entries) ?? []
            }
            var selected = entries
            let text = try? textTableEntry(reader.entries)
            if let text { selected.append(text) }
            for group in [sounds, foot, hud, executable, effects] {
                selected.append(contentsOf: group)
            }
            try reader.extract(indices: selected.map(\.index), to: directory)
            if let text { textTable = try Data(contentsOf: directory.appendingPathComponent(text.path)) }
            if effects.count == 3, let preparingEffects {
                let files = try effects.map { try Data(contentsOf: directory.appendingPathComponent($0.path)) }
                try preparingEffects(files[0], files[1], files[2])
            }
            if hud.count==3,let preparingHUD {
                let files=hud.map{directory.appendingPathComponent($0.path)}
                try preparingHUD(Data(contentsOf:files[0]),Data(contentsOf:files[1]),Data(contentsOf:files[2]))
            }
            if sounds.count == 3 {
                let paths = sounds.map { directory.appendingPathComponent($0.path) }
                let names=try Data(contentsOf:paths[0]),lookup=try Data(contentsOf:paths[1])
                try preparingSounds?(names,lookup,paths[2],executable.first.map { directory.appendingPathComponent($0.path) })
                if foot.count==3,let preparingFootsteps {
                    let files=foot.map{directory.appendingPathComponent($0.path)}
                    try preparingFootsteps(names,lookup,files[0],paths[2],Data(contentsOf:files[1]),Data(contentsOf:files[2]))
                }
            }
            return entries
        }
        guard let entries = selected else { return nil }
        let destination = stage.appendingPathComponent(catalogStagedName)
        let fd = Darwin.open(destination.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
        let output = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? output.close() }
        var written = 0
        func write(_ data: Data, name: String, limit: Int) throws -> Part {
            try check(cancellation)
            guard (1...limit).contains(data.count), data.count <= catalogLimit - written else {
                throw fail("Vehicle source exceeds its budget: " + name)
            }
            try output.write(contentsOf: data)
            written += data.count
            return Part(name: name, bytes: data.count, sha256: Section.digest(data))
        }
        var common: [Part] = [], ide = Data()
        for (i, entry) in entries.enumerated() {
            let input = try FileHandle(forReadingFrom: directory.appendingPathComponent(entry.path))
            let data: Data
            do { defer { try? input.close() }; data = try Section.exact(Int(entry.bytes), from: input) }
            if i == 0 { ide = data }
            common.append(try write(data, name: commonNames[i], limit: commonLimits[i]))
        }
        var cars: [CarIndex] = []
        var textKeys: [Int: String] = [:]
        let descriptors = try Descriptor.read(ide) { textKeys[$0] = $1 }.values.sorted { $0.modelID < $1.modelID }
        for v in descriptors {
            try check(cancellation)
            guard !v.needsHandling || common.count == 4,
                  try archive.containsSourcePair(modelName: v.model, textureName: v.dictionary) else { continue }
            let record = try autoreleasepool {
                let pair = try archive.sourcePair(modelName: v.model, textureName: v.dictionary, cancellation: cancellation)
                let origin = (try? NativeRenderWareDFF.decode(pair.dff)).flatMap { try? NativeRenderWareVehicle.bodyOrigin(model: $0) }
                return try CarIndex(modelID: v.modelID, dff: write(pair.dff, name: v.modelPath, limit: limits[1]),
                                    txd: write(pair.txd, name: v.texturePath, limit: limits[2]), descriptor: v, bodyOrigin: origin,
                                    bodyOriginVersion: origin == nil ? nil : 2)
            }
            cars.append(record)
        }
        guard !cars.isEmpty else { return nil }
        // Text is optional. Preserve original models and their fallback names on discs with unsupported text encodings.
        let names = textTable.flatMap { try? displayNames(table: $0, keys: textKeys, models: Set(cars.map(\.modelID))) } ?? [:]
        let catalog = Catalog(common: common, cars: cars, version: 2, displayNames: names)
        guard try catalog.validatedSize() == written else { throw fail("Vehicle source catalog size mismatch.") }
        try output.synchronize()
        return catalog
    }

    fileprivate struct Conversion {
        let ide: Data
        let shared: NativeRenderWareTXD.TextureDictionary
        let colors: Data
        let handling: Data?
        let displayNames: [Int: String]

        func asset(_ v: Descriptor, dff: Data, texture: Data, originalDictionary: @escaping () throws -> Data) throws -> Asset {
            let bicycle = try (v.riderAnimationGroup != nil ? handling : nil).map {
                try NativeOriginalVehicleHandling.bicycleParameters(table: $0, identifier: v.handling)
            }
            let waterHandling = v.sourceClass == "boat" || (v.sourceClass == "plane" && v.modelID == 460)
            let boat = try (waterHandling ? handling : nil).map {
                try NativeOriginalVehicleHandling.boatParameters(table: $0, identifier: v.handling)
            }
            let flight = try handling.flatMap { table -> [String: Any]? in
                if v.sourceClass == "plane" {
                    return try NativeOriginalVehicleHandling.flightParameters(table: table, identifier: v.handling)
                }
                if v.sourceClass == "heli" {
                    // An invalid aircraft controller row must not hide its
                    // checked original mesh and textures from observers.
                    return try? NativeOriginalVehicleHandling.flightParameters(table: table, identifier: v.handling)
                }
                return nil
            }
            let own = try NativeISOVehicleInstallation.decodeDictionary(texture, alongside: shared)
            var asset = try NativeISOVehicleInstallation.asset(v, ide: ide, dff: dff, own: own, shared: shared,
                colors: colors, handling: try handling.map { try NativeOriginalVehicleHandling(table: $0, identifier: v.handling) },
                bicycleParameters: bicycle, boatParameters: boat, flightParameters: flight)
            asset.displayName = displayNames[v.modelID]
            asset.modelDependencies = .init(descriptor: v, shared: shared, originalDictionary: originalDictionary)
            return asset
        }
    }

    struct Page {
        let descriptor: Descriptor
        let bodyOrigin: Float?
        fileprivate let index: CarIndex
        fileprivate let file: NativeISOModelInstallation.ReceiptFile
        fileprivate let offset: UInt64
        fileprivate let conversion: Conversion
        var originalVehicleIDE: Data { conversion.ide }

        func load() throws -> Asset {
            let dff = try verified(index.dff, at: offset)
            let asset = try conversion.asset(descriptor, dff: dff, texture: originalDictionary(), originalDictionary: originalDictionary)
            try index.verifyBodyOrigin(asset.bodyOrigin, dff: dff)
            return asset
        }

        fileprivate func originalDictionary() throws -> Data {
            try verified(index.txd, at: offset + UInt64(index.dff.bytes))
        }

        private func verified(_ part: Part, at start: UInt64) throws -> Data {
            let data = try file.read(part.bytes, at: start)
            guard Section.digest(data) == part.sha256 else { throw fail("Original vehicle checksum mismatch for " + part.name + ".") }
            return data
        }
    }

    struct Installed {
        var resident: [Int: Asset] = [:]
        var pages: [Int: Page] = [:]
    }

    static func restoreCatalog(_ catalog: Catalog, from file: FileHandle,
                               receipt: NativeISOModelInstallation.ReceiptFile,
                               verifyAllSources: Bool,
                               cancellation: NativeISOExtraction.Cancellation?) throws -> Installed {
        _ = try catalog.validatedSize()
        func read(_ part: Part) throws -> Data {
            try check(cancellation)
            let data = try Section.exact(part.bytes, from: file)
            guard Section.digest(data) == part.sha256 else { throw fail("Original vehicle checksum mismatch for " + part.name + ".") }
            return data
        }
        let ide = try read(catalog.common[0])
        var textureLimits = NativeRenderWareTXD.Limits.default
        textureLimits.maximumDecodedBytes = 32<<20
        let shared = try NativeRenderWareTXD.decode(read(catalog.common[1]), limits: textureLimits)
        let colors = try read(catalog.common[2])
        let handling = catalog.common.count == 4 ? try read(catalog.common[3]) : nil
        let conversion = Conversion(ide: ide, shared: shared, colors: colors, handling: handling, displayNames: catalog.displayNames ?? [:])
        let descriptors = try Descriptor.read(ide)
        var installed = Installed()
        for car in catalog.cars {
            try check(cancellation)
            guard let v = descriptors[car.modelID],
                  car.descriptor.map({ $0 == v }) ?? (Vehicle(rawValue: car.modelID).map { matches(v, $0) } ?? false) else {
                throw fail("Unbound installed vehicle model.")
            }
            let start = try file.offset()
            let page = Page(descriptor: v, bodyOrigin: car.bodyOrigin, index: car, file: receipt,
                            offset: start, conversion: conversion)
            if Vehicle(rawValue: car.modelID) != nil {
                let dff = try read(car.dff), texture = try read(car.txd)
                installed.resident[car.modelID] = try conversion.asset(v, dff: dff, texture: texture,
                                                                       originalDictionary: page.originalDictionary)
            } else {
                if verifyAllSources {
                    try autoreleasepool { _ = try read(car.dff); _ = try read(car.txd) }
                } else {
                    try file.seek(toOffset: start + UInt64(car.dff.bytes + car.txd.bytes))
                }
                installed.pages[car.modelID] = page
            }
        }
        return installed
    }

    private static func decodeDictionary(_ bytes: Data, alongside shared: NativeRenderWareTXD.TextureDictionary)
        throws -> NativeRenderWareTXD.TextureDictionary {
        var limit = NativeRenderWareTXD.Limits.default
        limit.maximumDecodedBytes = (32<<20) - shared.decodedByteCount
        return try NativeRenderWareTXD.decode(bytes, limits: limit)
    }

    private static func asset(_ v: Descriptor, ide: Data, dff: Data, own: NativeRenderWareTXD.TextureDictionary,
                              shared: NativeRenderWareTXD.TextureDictionary, colors: Data,
                              handling: NativeOriginalVehicleHandling?, bicycleParameters: [String: Double]? = nil,
                              boatParameters: [String: Any]? = nil, flightParameters: [String: Any]? = nil, requirePalette: Bool = true) throws -> Asset {
        let model = try NativeRenderWareDFF.decode(dff)
        let paint = NativeVehiclePaint(original: colors, modelName: v.model, allowUnlistedModel: v.sourceClass == "trailer")
        // An authored fixed livery needs no colour variants. A paint-slot
        // material still requires its model's palette on a fresh install.
        let needsPalette = model.geometries.contains { geometry in
            geometry.materials.contains { NativeRenderWareVehicle.paintSlot($0.color) != nil }
        }
        guard !requirePalette || !needsPalette || paint != nil else {
            throw fail("Cannot resolve the original vehicle palette for " + v.model + ".")
        }
        let plan = try NativeRenderWareVehicle.prepare(model: model, own: own, shared: shared,
            wheelHandlingFlags: handling?.values["flags"] as? Int,
            includeDamageVariants: handling != nil && ["car", "quad", "mtruck"].contains(v.sourceClass), modelID: v.modelID)
        let sharedTextureNames = Set(shared.textures.map(\.lookupName)).intersection(plan.textures.map(\.lookupName))
        return Asset(modelID: v.modelID, modelName: v.model, textureName: v.dictionary, sharedTextureNames: sharedTextureNames,
            handlingIdentifier: v.handling, riderAnimationGroup: v.sourceClass == "quad" ? v.animation : v.riderAnimationGroup, plan: plan,
            colors: colors, paint: paint, bodyOrigin: try NativeRenderWareVehicle.bodyOrigin(model: model),
            physicsInputs: handling.map { (ide: ide, dff: dff, handling: $0) }, bicycleParameters: bicycleParameters,
            boatParameters: boatParameters, flightParameters: flightParameters)
    }

    static func restore(_ index: Index, from file: FileHandle, cancellation: NativeISOExtraction.Cancellation?) throws -> Asset {
        _ = try index.validatedSize()
        func verified(_ i: Int) throws -> Data {
            try check(cancellation)
            let part = index.parts[i], data = try Section.exact(part.bytes, from: file)
            guard Section.digest(data) == part.sha256 else { throw fail("Original vehicle checksum mismatch for " + part.name + ".") }
            return data
        }
        let ide = try verified(0)
        guard let v = try Descriptor.read(ide)[slot], matches(v, .infernus) else {
            throw fail("The installed vehicle has lost its original IDE binding.")
        }
        let dff = try verified(1), own = try verified(2)
        var limits = NativeRenderWareTXD.Limits.default
        limits.maximumDecodedBytes = 32<<20
        let shared = try NativeRenderWareTXD.decode(verified(3), limits: limits)
        let colors = try verified(4)
        var asset = try asset(v, ide: ide, dff: dff, own: decodeDictionary(own, alongside: shared), shared: shared, colors: colors,
            handling: try index.handling.map { try NativeOriginalVehicleHandling(row: $0.row, identifier: "INFERNUS") }, requirePalette: false)
        asset.modelDependencies = .init(descriptor: v, shared: shared, originalDictionary: { own })
        return asset
    }

    private static func matches(_ descriptor: Descriptor, _ vehicle: Vehicle) -> Bool {
        descriptor.model == vehicle.name && descriptor.dictionary == vehicle.name &&
            descriptor.sourceClass == vehicle.sourceClass && descriptor.handling == vehicle.handling &&
            descriptor.riderAnimationGroup == vehicle.riderAnimationGroup
    }
}
