// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import simd

/// Builds the intact near-detail car from its authored clump. Short wheel
/// hierarchies sometimes contain geometry at one hub only. The other authored
/// hubs instance the same assembled wheel.
enum NativeRenderWareVehicle {
    /// Browser vehicle positions use an offset from the lower bound of the
    /// entire original clump, including hidden damage and distant geometry.
    static func bodyOrigin(model: NativeRenderWareDFF, replicatingRoadWheels: Bool = true) throws -> Float {
        let floor = try model.visibleClumpBounds(replicatingRoadWheels: replicatingRoadWheels).minimum.z
        guard abs(floor) <= 100 else { throw NativeRenderWareModel.Failure.malformed("car body origin") }
        return -floor
    }

    static func paintSlot(_ color: SIMD4<UInt8>) -> Int? {
        switch SIMD3(color.x, color.y, color.z) {
        case SIMD3(60, 255, 0): return 0
        case SIMD3(255, 0, 175): return 1
        case SIMD3(0, 255, 255): return 2
        case SIMD3(255, 0, 255): return 3
        default: return nil
        }
    }

    /// White submeshes can also use the lamp texture. Only the four original
    /// material markers select an independently switchable lens.
    static func lightSlot(_ source: NativeRenderWareDFF.Material) -> Int? {
        guard source.textureName?.lowercased() == "vehiclelights128" else { return nil }
        switch SIMD3(source.color.x,source.color.y,source.color.z) {
        case SIMD3(255,175,0): return 0
        case SIMD3(0,255,200): return 1
        case SIMD3(185,255,0): return 2
        case SIMD3(255,60,0): return 3
        default: return nil
        }
    }

    /// The four width flags in handling.cfg apply to front and rear axles
    /// independently. Scale around each authored hub so the wheel centre stays put.
    private static func wheelWidthScale(hub: String, flags: Int?) -> Float {
        guard let flags else { return 1 }
        let axle = hub.hasPrefix("wheel_lf") || hub.hasPrefix("wheel_rf") ? flags : flags >> 4
        let factors: [(Int, Float)] = [(0x100,0.65),(0x200,0.8),(0x400,1.1),(0x800,1.25)]
        for (bit, width) in factors where axle & bit != 0 {
            return width
        }
        return 1
    }

    static func railWheelNames(in names: [String]) -> [String] {
        guard names.contains("bogie_front"), names.contains("bogie_rear") else { return [] }
        return names.filter { name in
            guard name.hasPrefix("wheel_"), name.hasSuffix("_dummy") else { return false }
            let stem = name.dropLast(6)
            return stem.count == 9 && ["lf", "rf", "lb", "rb"].contains(String(stem.dropLast().suffix(2))) &&
                ["1", "2", "3"].contains(String(stem.suffix(1)))
        }
    }

    static func hydraNozzle(modelID: Int?, frame: String) -> Bool {
        modelID == 520 && (frame == "wheel_lm_dummy" || frame == "wheel_rm_dummy")
    }

    static func prepare(model: NativeRenderWareDFF, own: NativeRenderWareTXD.TextureDictionary,
                        shared: NativeRenderWareTXD.TextureDictionary, wheelHandlingFlags: Int? = nil,
                        includeDamageVariants: Bool = false, modelID: Int? = nil) throws -> NativeRenderWareModel.Plan {
        typealias RW = NativeRenderWareModel
        // PC vehicle lookup searches the common vehicle dictionary first.
        let sources = [shared, own]
        var textures = [NativeRenderWareTXD.Texture](), seen = Set<String>()
        for dictionary in sources {
            var local = Set<String>()
            for texture in dictionary.textures {
                guard local.insert(texture.lookupName).inserted else { throw RW.Failure.malformed("duplicate car texture") }
                if seen.insert(texture.lookupName).inserted { textures.append(texture) }
            }
        }
        let (bytes, overflow) = own.decodedByteCount.addingReportingOverflow(shared.decodedByteCount)
        guard !overflow, (0...64 * 1024 * 1024).contains(bytes) else { throw RW.Failure.limit("car texture bytes") }
        let dictionary = NativeRenderWareTXD.TextureDictionary(version: own.version, deviceID: own.deviceID,
                                                               textures: textures, decodedByteCount: bytes)
        let names = model.frames.map { ($0.name ?? "").lowercased() }
        let railWheels = railWheelNames(in: names)
        let rail = !railWheels.isEmpty
        let hubs = rail ? Set(railWheels) : NativeRenderWareDFF.roadWheelHubs
        let templateHub = rail ? "wheel_rf1_dummy" : "wheel_rf_dummy"
        var hubIndices = [String: Int]()
        for (i, name) in names.enumerated() where hubs.contains(name) {
            guard hubIndices.updateValue(i, forKey: name) == nil else { throw RW.Failure.malformed("ambiguous wheel pivot") }
        }
        var visible: [NativeRenderWareDFF.Atomic] = [], sourceIndices: [Int] = [], wheelHubs: [Int: String] = [:]
        var occupied = Set<String>()
        for (index, atomic) in model.atomics.enumerated() where atomic.flags & 4 != 0 {
            let role = try model.vehicleAtomicRole(atomic, names: names, hubs: hubs, includeDamageVariants: includeDamageVariants)
            guard role.visible else { continue }
            // The Hydra places its swivelling exhaust meshes directly on the
            // middle wheel frames. Its road-wheel template is a separate draw.
            if let wheel = role.wheel, !hydraNozzle(modelID: modelID, frame: names[atomic.frame]) {
                wheelHubs[index] = wheel
                occupied.insert(wheel)
            }
            visible.append(atomic)
            sourceIndices.append(index)
        }
        let intact = NativeRenderWareDFF(version: model.version, frames: model.frames, geometries: model.geometries, atomics: visible)
        let base = try RW.prepare(dff: intact, txd: dictionary)
        guard !base.draws.isEmpty, !base.textures.isEmpty,
              !base.diagnostics.contains(where: { if case .missingTexture = $0 { return true }; return false }) else {
            throw RW.Failure.malformed("incomplete textured car")
        }
        let emptyHubs = hubIndices.keys.sorted().filter { !occupied.contains($0) }
        var instances = [RW.Instance](), draws = [RW.Draw]()
        let limits = RW.Limits()
        func add(source: Int, geometry: Int, frame: String?, transform: simd_float4x4) throws {
            let parts = base.geometries[geometry].parts
            guard instances.count < limits.instances, parts.count <= limits.draws - draws.count else {
                throw RW.Failure.limit("instanced car draws")
            }
            let index = instances.count
            instances.append(.init(sourceAtomic: source, geometry: geometry, frameName: frame, frameTransform: transform))
            for part in parts.indices { draws.append(.init(instance: index, part: part)) }
        }
        for instance in base.instances {
            let source = sourceIndices[instance.sourceAtomic]
            guard let name = wheelHubs[source], let pivot = hubIndices[name] else {
                try add(source: source, geometry: instance.geometry, frame: instance.frameName, transform: instance.frameTransform)
                if rail, instance.frameName == "bogie_front",
                   let front = names.firstIndex(of: "bogie_front"), let rear = names.firstIndex(of: "bogie_rear"),
                   !base.instances.contains(where: { $0.frameName == "bogie_rear" }) {
                    let frontPivot = model.frames[front].worldTransform
                    guard abs(simd_determinant(frontPivot)) > 1e-8 else { throw RW.Failure.malformed("singular rail bogie") }
                    let relative = simd_inverse(frontPivot) * instance.frameTransform
                    try add(source: source, geometry: instance.geometry, frame: "bogie_rear",
                            transform: model.frames[rear].worldTransform * relative)
                }
                continue
            }
            let hub = model.frames[pivot].worldTransform
            guard abs(simd_determinant(hub)) > 1e-8 else { throw RW.Failure.malformed("singular wheel pivot") }
            let original = simd_inverse(hub) * instance.frameTransform
            let relative = rail ? original : model.assembledWheelRelative(original, atomic: model.atomics[source], hub: pivot)
            var localHub = hub
            if !rail { localHub.columns.0 *= wheelWidthScale(hub: name, flags: wheelHandlingFlags) }
            try add(source: source, geometry: instance.geometry, frame: rail ? name : instance.frameName, transform: localHub * relative)
            guard name == templateHub else { continue }
            for target in emptyHubs {
                guard let targetIndex = hubIndices[target] else { continue }
                var targetFrame = model.frames[targetIndex].worldTransform
                let width = rail ? 1 : wheelWidthScale(hub: target, flags: wheelHandlingFlags)
                targetFrame.columns.0 *= target.hasPrefix("wheel_l") ? -width : width
                try add(source: source, geometry: instance.geometry, frame: target, transform: targetFrame * relative)
            }
        }
        var usedTextures = base.textures, textureBytes = base.textureByteCount
        if includeDamageVariants, usedTextures.contains(where: { $0.lookupName == "vehiclelights128" }),
           !usedTextures.contains(where: { $0.lookupName == "vehiclelightson128" }),
           let lit = dictionary.textures.first(where: { $0.lookupName == "vehiclelightson128" }) {
            guard lit.mipLevels.first?.rgba8 != nil else { throw RW.Failure.malformed("missing original lamp base texture") }
            for mip in lit.mipLevels {
                let bytes = mip.rgba8?.count ?? 0
                guard bytes <= limits.textureBytes - textureBytes else { throw RW.Failure.limit("original lamp texture mips") }
                textureBytes += bytes
            }
            usedTextures.append(lit)
        }
        return .init(geometries: base.geometries, textures: usedTextures, instances: instances, draws: draws,
                     diagnostics: base.diagnostics, meshByteCount: base.meshByteCount, textureByteCount: textureBytes)
    }
}
