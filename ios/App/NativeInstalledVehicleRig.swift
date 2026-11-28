// SPDX-License-Identifier: AGPL-3.0-only
import simd

/// Bind original DFF draw instances to the same wheel/door joint solver used by
/// network-prepared cars. A draw override moves an instance about its pivot and
/// retains its own unanimated parent transform, mirror, and wheel-width scale.
struct NativeInstalledVehicleRig {
    typealias Rig = NativeVehicleRig
    struct Binding { let node: Int; let inverseRest: simd_float4x4 }
    struct Bicycle {
        let parameters: [String: Double]
        let front: Rig.Hub
        let rear: Rig.Hub
        let restDrop: Double
        let minimumZ: Double
        var pedalled = true
    }
    struct WorkingAttachment {
        let frame: String
        let lift: Double
        let turn: Double
        var tow = false
        var frames: [String] { tow ? [frame, "misc_b"] : [frame] }
    }
    let rig: Rig
    private let bindings: [Binding?]
    private static let wheels = ["wheel_rf_dummy", "wheel_lf_dummy", "wheel_lb_dummy", "wheel_rb_dummy"]
    private static let panels = [(0, "bonnet_dummy"), (1, "boot_dummy"), (2, "door_lf_dummy"), (3, "door_rf_dummy"),
                                 (4, "door_lr_dummy"), (5, "door_rr_dummy"),
                                 (8, "windscreen_dummy"), (9, "bump_front_dummy"), (10, "bump_rear_dummy")]

    private static func gearAxes(for model: Int) -> [(frame: String, axis: [Double], degrees: Double)] {
        let x = [1.0, 0, 0], y = [0.0, 1, 0]
        switch model {
        case 476: return [("gear_l", y, -85), ("gear_r", y, 85)]
        case 519, 577: return [("gear_l", y, -85), ("gear_r", y, 85), ("misc_a", x, model == 519 ? 110 : 90)]
        case 520: return [("gear_l", x, -90), ("gear_r", x, -90), ("misc_a", x, -80), ("misc_b", x, 130)]
        case 553: return [("gear_l", x, 75), ("gear_r", x, 75)]
        case 592: return [("gear_l", x, 130), ("gear_r", x, 130), ("misc_a", x, -130)]
        default: return []
        }
    }

    init(model: NativeRenderWareDFF, plan: NativeRenderWareModel.Plan, modelID: Int = 411,
         bicycle: Bicycle? = nil, aircraft: Bool = false, helicopter: Bool = false, train: Bool = false,
         rearSteerOnly: Bool = false, working: WorkingAttachment? = nil) throws {
        if let bicycle {
            let parts = try Self.bindBicycle(model: model, plan: plan, modelID: modelID, bicycle: bicycle)
            rig = parts.rig
            bindings = parts.bindings
            return
        }
        typealias Failure = NativeRenderWareModel.Failure
        let names = model.frames.map { ($0.name ?? "").lowercased() }
        let wheelNames: [String]
        if (aircraft && (modelID == 460 || modelID == 539)) ||
            ((aircraft || helicopter) && [464, 465, 501].contains(modelID)) {
            // These aircraft have original suspension locators but no rolling wheel geometry.
            wheelNames = []
        } else if train {
            wheelNames = NativeRenderWareVehicle.railWheelNames(in: names)
        } else {
            let middle = ["wheel_lm_dummy", "wheel_rm_dummy"].filter { names.contains($0) }
            wheelNames = Self.wheels + middle
        }
        if train && ![8, 12].contains(wheelNames.count) { throw Failure.malformed("original train axle pivots") }
        var nodes: [Rig.Node] = [], wheels: [Rig.WheelJoint] = [], doors: [Rig.DamageJoint] = []
        var attachments: [Rig.AttachmentFrame] = [], mapping: [String: Binding] = [:]
        var rotors: [Rig.RotorJoint] = []
        var workingParts: [Rig.WorkingPart] = []
        let workingNames = working?.frames ?? []
        func flatten(_ matrix: simd_float4x4) -> [Double] {
            (0..<4).flatMap { column in (0..<4).map { Double(matrix[column][$0]) } }
        }
        // The Dodo windshield is part of the chassis mesh, so its named
        // frame has no independent damage draw in the original clump.
        let panels = Self.panels.filter { names.contains($0.1) && (!aircraft || $0.1 != "windscreen_dummy") }
        let panelIDs = Dictionary(uniqueKeysWithValues: panels.map { ($1, $0) })
        let rotorNames = helicopter
            ? ["static_rotor", "static_rotor2", "moving_rotor", "moving_rotor2"].filter { names.contains($0) }
            : aircraft ? ["static_prop", "moving_prop", "static_prop2", "moving_prop2"].filter { names.contains($0) } : []
        if helicopter, !rotorNames.contains("static_rotor") {
            throw Failure.malformed("original helicopter has no rotor pivot")
        }
        let engine = names.contains("engine") ? ["engine"] : []
        var ownersByFrame: [Int: String] = [:]
        var gear: [Rig.GearJoint] = [], gearNodes: [Int: Int] = [:]
        for spec in aircraft ? Self.gearAxes(for: modelID) : [] {
            let indices = names.indices.filter { names[$0] == spec.frame }
            guard indices.count == 1, let index = indices.first else { throw Failure.malformed("original landing gear pivot " + spec.frame) }
            let pivot = model.frames[index], world = pivot.worldTransform
            guard names.indices.contains(pivot.parent), abs(simd_determinant(world) - 1) < 0.001 else {
                throw Failure.malformed("nonrigid landing gear pivot")
            }
            let over = model.frames[pivot.parent].worldTransform
            guard abs(simd_determinant(over) - 1) < 0.001 else { throw Failure.malformed("nonrigid landing gear parent") }
            let at = (over.inverse * world).columns.3, node = nodes.count
            // This node applies a model-space delta to original draws and wheel
            // nodes, which already carry their complete authored rest transforms.
            nodes.append(.init(name: spec.frame, parent: -1, position: [0,0,0], rotation: [0,0,0,1],
                scale: [1,1,1], matrix: flatten(matrix_identity_float4x4), matrixAutoUpdate: false, visible: true,
                wheel: false, damaged: false, lowDetail: false, hub: nil, node: nil, extra: nil))
            gear.append(.init(node: node, frame: spec.frame, axis: spec.axis, angle: spec.degrees * .pi / 180,
                over: flatten(over), at: [Double(at.x), Double(at.y), Double(at.z)], undo: flatten(world.inverse)))
            gearNodes[index] = node
            ownersByFrame[index] = spec.frame
            mapping[spec.frame] = .init(node: node, inverseRest: matrix_identity_float4x4)
        }
        func panelFrame(_ candidates: [Int]) throws -> Int? {
            let candidates = Set(candidates)
            var owners = Set<Int>()
            for instance in plan.instances {
                guard model.atomics.indices.contains(instance.sourceAtomic) else { throw Failure.malformed("car joint atomic") }
                var index = model.atomics[instance.sourceAtomic].frame, depth = 0
                while index >= 0 {
                    guard names.indices.contains(index), depth < names.count else { throw Failure.malformed("panel ancestry") }
                    if candidates.contains(index) { owners.insert(index); break }
                    index = model.frames[index].parent
                    depth += 1
                }
            }
            return owners.count == 1 ? owners.first : nil
        }
        for name in wheelNames + panels.map(\.1) + engine + rotorNames + workingNames {
            let indices = names.indices.filter { names[$0] == name }
            let selected: Int?
            if indices.count <= 1 || name == "engine" {
                // The Tug has two positional engine markers. The last is the active locator.
                selected = indices.last
            } else if panelIDs[name] != nil {
                selected = try panelFrame(indices)
            } else {
                selected = nil
            }
            guard let frame = selected else { throw Failure.malformed("original vehicle pivot " + name) }
            let transform = model.frames[frame].worldTransform
            attachments.append(.init(name: name, parent: nil, matrix: flatten(transform)))
            if name == "engine" { continue }
            let xyz: (SIMD4<Float>) -> SIMD3<Float> = { SIMD3($0.x, $0.y, $0.z) }
            var local = transform
            var parent = -1
            if !gearNodes.isEmpty {
                var ancestor = model.frames[frame].parent
                for _ in model.frames.indices {
                    guard names.indices.contains(ancestor) else { break }
                    if let gearNode = gearNodes[ancestor] { parent = gearNode; break }
                    ancestor = model.frames[ancestor].parent
                }
            }
            if working?.tow == true, name == "misc_b" {
                guard let boom = mapping["misc_a"] else { throw Failure.malformed("missing tow boom") }
                var ancestor = model.frames[frame].parent
                for _ in model.frames.indices {
                    guard names.indices.contains(ancestor), names[ancestor] != "misc_a" else { break }
                    ancestor = model.frames[ancestor].parent
                }
                guard names.indices.contains(ancestor), names[ancestor] == "misc_a" else { throw Failure.malformed("tow hook outside boom hierarchy") }
                parent = boom.node
                local = boom.inverseRest * transform
            }
            let basis = simd_float3x3(xyz(local[0]), xyz(local[1]), xyz(local[2]))
            guard abs(simd_determinant(basis) - 1) < 0.001,
                  (0..<3).allSatisfy({ abs(simd_length_squared(basis[$0]) - 1) < 0.001 }) else {
                throw Failure.malformed("nonrigid original vehicle pivot " + name)
            }
            let q = simd_quatf(basis).normalized.vector
            let rest = [Double(q.x),Double(q.y),Double(q.z),Double(q.w)]
            let p = local.columns.3, home = [Double(p.x),Double(p.y),Double(p.z)]
            let isWheel = wheelNames.contains(name), index = nodes.count
            nodes.append(.init(name:name,parent:parent,position:home,rotation:rest,scale:[1,1,1],matrix:flatten(local),
                               matrixAutoUpdate:true,visible:!name.hasPrefix("moving_"),wheel:isWheel,damaged:false,lowDetail:false,
                               hub:isWheel ? name : nil,node:nil,extra:nil))
            ownersByFrame[frame] = name
            mapping[name] = .init(node:index,inverseRest:simd_inverse(transform))
            if isWheel {
                wheels.append(.init(node:index,hub:name,home:home,rest:rest,lean:[0,0,0,1],
                                     front:name.hasPrefix("wheel_lf") || name.hasPrefix("wheel_rf"),
                                     left:name.hasPrefix("wheel_l"),bogie:false))
            } else if let part = panelIDs[name] {
                doors.append(.init(part:part,node:index,rest:rest,hinge:home))
            } else if workingNames.contains(name) {
                workingParts.append(.init(node: index, role: name, rest: rest, home: home))
            } else if rotorNames.contains(name) {
                rotors.append(.init(node: index, name: name, rest: rest))
            }
        }
        var nozzleBindings: [Int: Binding] = [:], nozzles: [Rig.NozzleJoint] = []
        if aircraft && modelID == 520 {
            for index in names.indices where NativeRenderWareVehicle.hydraNozzle(modelID: modelID, frame: names[index]) {
                let pivot = model.frames[index].worldTransform
                guard abs(simd_determinant(pivot) - 1) < 0.001 else { throw Failure.malformed("nonrigid Hydra nozzle") }
                let p = pivot.columns.3, node = nodes.count
                nodes.append(.init(name: names[index], parent: -1, position: [Double(p.x),Double(p.y),Double(p.z)],
                    rotation: [0,0,0,1], scale: [1,1,1], matrix: flatten(pivot), matrixAutoUpdate: true,
                    visible: true, wheel: false, damaged: false, lowDetail: false, hub: nil, node: nil, extra: nil))
                nozzleBindings[index] = .init(node: node, inverseRest: pivot.inverse)
                nozzles.append(.init(node: node))
            }
            guard nozzles.count == 2 else { throw Failure.malformed("missing Hydra nozzle pivot") }
        }
        var seenNozzles = Set<Int>()
        var bound: [Binding?] = [], seen = Set<String>()
        for instance in plan.instances {
            var owner: String?
            // Copies of the front road wheel carry the same destination
            // frame name as the original exhaust. The source atomic distinguishes them.
            if !nozzleBindings.isEmpty, model.atomics.indices.contains(instance.sourceAtomic),
               let nozzle = nozzleBindings[model.atomics[instance.sourceAtomic].frame] {
                seenNozzles.insert(nozzle.node)
                bound.append(nozzle)
                continue
            }
            if let label = instance.frameName, wheelNames.contains(label) { owner = label }
            else {
                guard model.atomics.indices.contains(instance.sourceAtomic) else { throw Failure.malformed("car joint atomic") }
                var index = model.atomics[instance.sourceAtomic].frame, depth = 0
                while index >= 0 {
                    guard names.indices.contains(index), depth < names.count else { throw Failure.malformed("car joint hierarchy") }
                    if let name = ownersByFrame[index] { owner = name; break }
                    depth += 1
                    index = model.frames[index].parent
                }
            }
            guard let owner, let pivot = mapping[owner] else { bound.append(nil); continue }
            seen.insert(owner)
            if panelIDs[owner] != nil, let label = instance.frameName, label.hasSuffix("_ok") || label.hasSuffix("_dam") {
                let damaged = label.hasSuffix("_dam"), index = nodes.count
                let rest = matrix_identity_float4x4
                nodes.append(.init(name:label,parent:pivot.node,position:[0,0,0],rotation:[0,0,0,1],scale:[1,1,1],
                                   matrix:flatten(rest),matrixAutoUpdate:false,visible:!damaged,wheel:false,
                                   damaged:damaged,lowDetail:false,hub:nil,node:owner,extra:nil))
                bound.append(.init(node:index,inverseRest:pivot.inverseRest))
            } else { bound.append(pivot) }
        }
        // The Sparrow, Maverick and other skid-equipped originals have
        // suspension contact frames without any drawable wheel at the pivot.
        // Some original clumps contain a windscreen pivot without an atomic.
        // A named attachment alone does not require a drawable panel. Keep
        // rejecting missing bindings for panels that do own renderable geometry.
        let missingPanels = Set(panelIDs.keys).subtracting(seen)
        var requiredPanels = [String]()
        if !train && !missingPanels.isEmpty {
            for atomic in model.atomics where atomic.flags & 4 != 0 {
                var index = atomic.frame
                var depth = 0
                while index >= 0 {
                    guard names.indices.contains(index), depth < names.count else { throw Failure.malformed("panel ancestry") }
                    if missingPanels.contains(names[index]) { requiredPanels.append(names[index]); break }
                    index = model.frames[index].parent
                    depth += 1
                }
            }
        }
        let required = Set((helicopter ? [] : wheelNames) + requiredPanels + rotorNames.filter {
            !helicopter || $0.hasPrefix("static_")
        })
        if !Set(workingNames).isSubset(of: seen) { throw Failure.malformed("unbound original working part") }
        guard required.isSubset(of: seen) else {
            throw Failure.malformed("unbound original draw pivots " + required.subtracting(seen).sorted().joined(separator: ", "))
        }
        guard seenNozzles.count == nozzles.count else { throw Failure.malformed("missing Hydra nozzle mesh") }
        let articulation = working.map { Rig.Working(tow: $0.tow, turn: $0.turn, lift: $0.lift, parts: workingParts) }
        rig = Rig(originalCarID: modelID, nodes: nodes, wheels: wheels, doors: doors, frames: attachments,
                  aircraft: aircraft, helicopter: helicopter, rotors: rotors, train: train, rearSteerOnly: rearSteerOnly, working: articulation, gear: gear, nozzles: nozzles)
        bindings = bound
    }

    private static func bindBicycle(model: NativeRenderWareDFF, plan: NativeRenderWareModel.Plan, modelID: Int,
                                    bicycle: Bicycle) throws -> (rig: Rig, bindings: [Binding?]) {
        typealias Failure = NativeRenderWareModel.Failure
        let names = model.frames.map { ($0.name ?? "").lowercased() }
        var nodes: [Rig.Node] = [], anchors: [SIMD3<Float>] = []
        var assignments: [Int: Int] = [:]
        func point(_ name: String) throws -> (Int, SIMD3<Float>) {
            let indices = names.indices.filter { names[$0] == name }
            guard indices.count == 1, let index = indices.first else { throw Failure.malformed("original bicycle pivot " + name) }
            let p = model.frames[index].worldTransform.columns.3
            return (index, SIMD3(p.x, p.y, p.z))
        }
        func insert(_ name: String, at position: SIMD3<Float>, parent: Int) -> Int {
            let home = parent < 0 ? position : position - anchors[parent]
            let xyz = [Double(home.x), Double(home.y), Double(home.z)]
            let matrix: [Double] = [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, xyz[0], xyz[1], xyz[2], 1]
            let node = nodes.count
            nodes.append(.init(name: name, parent: parent, position: xyz, rotation: [0, 0, 0, 1],
                               scale: [1, 1, 1], matrix: matrix, matrixAutoUpdate: true, visible: true,
                               wheel: false, damaged: false, lowDetail: false, hub: nil, node: nil, extra: nil))
            anchors.append(position)
            return node
        }
        func pivot(_ name: String, parent: Int) throws -> Int {
            let (source, position) = try point(name)
            let node = insert(name, at: position, parent: parent)
            assignments[source] = node
            return node
        }
        let chassis = insert("chassis", at: .zero, parent: -1)
        // Some original scooter models author the steering pivot directly
        // in the front fork frame and omit a separate bargrip dummy.
        let steeringPivot = names.contains("bargrip") ? "bargrip" : "forks_front"
        let front = try pivot(steeringPivot, parent: chassis)
        let frontWheel = try pivot("wheel_front", parent: front)
        for name in ["handlebars", "forks_front"] {
            assignments[try point(name).0] = front
        }
        let (rearFrame, rearOrigin) = try point("wheel_rear")
        let rear = try bicycle.pedalled ? insert("rear axle", at: rearOrigin, parent: chassis) :
            pivot("forks_rear", parent: chassis)
        let rearWheel = insert("wheel_rear", at: rearOrigin, parent: rear)
        assignments[rearFrame] = rearWheel
        var crank: Int?, pedals: [Int] = [], mudguards: [Int] = []
        var required = [chassis, front, frontWheel, rearWheel]
        if bicycle.pedalled {
            let hub = try pivot("chainset", parent: chassis)
            crank = hub
            pedals = try ["pedal_r", "pedal_l"].map { try pivot($0, parent: hub) }
            required.append(hub)
            required.append(contentsOf: pedals)
        } else {
            mudguards = [try pivot("mudguard", parent: front)]
            required.append(rear)
            required.append(contentsOf: mudguards)
        }
        let rearForkLength = bicycle.pedalled ? 0.1 : Double(simd_distance(anchors[rear], rearOrigin))
        guard rearForkLength.isFinite, rearForkLength > 0.01 else { throw Failure.malformed("original motorcycle rear fork") }
        var seen = Set<Int>()
        let bindings: [Binding?] = try plan.instances.map { instance in
            guard model.atomics.indices.contains(instance.sourceAtomic) else { throw Failure.malformed("original bicycle atomic") }
            var source = model.atomics[instance.sourceAtomic].frame
            var owner = chassis
            var remaining = model.frames.count
            while source >= 0 {
                guard model.frames.indices.contains(source), remaining > 0 else { throw Failure.malformed("original bicycle hierarchy") }
                if let match = assignments[source] { owner = match; break }
                source = model.frames[source].parent
                remaining -= 1
            }
            seen.insert(owner)
            var offset = matrix_identity_float4x4
            offset.columns.3 = SIMD4(-anchors[owner], 1)
            return Binding(node: owner, inverseRest: offset)
        }
        guard seen.isSuperset(of: required) else {
            throw Failure.malformed("unbound original bicycle draw")
        }
        let joints = Rig.Bike(model: chassis, front: front, rear: rear, crank: crank,
                              parameters: bicycle.parameters, hubs: ["front": bicycle.front, "rear": bicycle.rear],
                              restDrop: bicycle.restDrop, frontWheels: [frontWheel], frontMudguards: mudguards,
                              rearWheels: [rearWheel], pedals: pedals, pedalled: bicycle.pedalled,
                              rearForkLength: rearForkLength, minimumZ: bicycle.minimumZ)
        let rig = Rig(originalCarID: modelID, nodes: nodes, wheels: [], doors: [], frames: [], bike: joints)
        return (rig, bindings)
    }

    func pose(instance: Int, frame: Rig.Frame) -> (transform: simd_float4x4, visible: Bool)? {
        guard bindings.indices.contains(instance), let binding = bindings[instance],
              frame.matrices.indices.contains(binding.node), frame.visible.indices.contains(binding.node) else { return nil }
        let m = frame.matrices[binding.node]
        let transform = simd_float4x4(columns: (SIMD4<Float>(m[0]), SIMD4<Float>(m[1]), SIMD4<Float>(m[2]), SIMD4<Float>(m[3])))
        return (transform * binding.inverseRest, frame.visible[binding.node])
    }
}
