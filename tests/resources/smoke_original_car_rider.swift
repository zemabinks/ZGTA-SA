// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import simd

@main enum InstalledCarRiderSmoke {
    typealias Row = [String: Any]
    struct Failure: Error, CustomStringConvertible { let description: String; init(_ text: String) { description = text } }
    static func compareJoints(model: NativeRenderWareDFF, plan: NativeRenderWareModel.Plan, reference: URL) throws {
        guard let browser = NativeVehicleRig(data: try Data(contentsOf: reference)) else { throw Failure("independent vehicle rig") }
        let installed = try NativeInstalledVehicleRig(model: model, plan: plan)
        var browserState = NativeVehicleRig.State(), installedState = NativeVehicleRig.State()
        let base = browser.pose(.init(), state: &browserState, delta: 0)
        let wheelLabels = ["wheel","wheel_lf_dummy","wheel_lb_dummy","wheel_rb_dummy"]
        let wheels = Dictionary(uniqueKeysWithValues: zip(wheelLabels, browser.document.joints.wheels.map(\.node)))
        let panelParts = [0,2,3,8,9,10]
        let meshNodes = browser.document.nodes.indices.filter { browser.document.nodes[$0].node != nil }
        let panels = Dictionary(uniqueKeysWithValues: meshNodes.map { (browser.document.nodes[$0].name, $0) })
        guard wheels.count == 4, panels.count == 12, plan.textures.contains(where: { $0.lookupName == "vehiclelightson128" }) else {
            throw Failure("source rig, twelve physical damage meshes or original lit lamp dictionary is missing")
        }
        let binary = try Data(contentsOf:reference.deletingPathExtension().appendingPathExtension("bin"))
        guard binary.count>=16, binary.prefix(4) == Data("VPC2".utf8) || binary.prefix(4) == Data("VPC3".utf8) else { throw Failure("reference indexed vehicle binary") }
        func word(_ offset:Int) throws -> UInt32 {
            guard (0...binary.count-4).contains(offset) else { throw Failure("reference vertex buffer truncated") }
            return binary.withUnsafeBytes{UInt32(littleEndian:$0.loadUnaligned(fromByteOffset:offset, as:UInt32.self))}
        }
        let originalVertexCount = Int(try word(4)), indexStart = 16 + originalVertexCount * 20
        var sourceExtents: [Int: (SIMD3<Float>,SIMD3<Float>)] = [:], importedExtents=sourceExtents
        func include(_ p:SIMD4<Float>,slot:Int,in extents:inout [Int:(SIMD3<Float>,SIMD3<Float>)]) {
            let xyz = SIMD3(p.x,p.y,p.z), old = extents[slot] ?? (xyz,xyz)
            extents[slot] = (simd_min(old.0,xyz), simd_max(old.1,xyz))
        }
        var expectedLenses: [String:[Int]] = [:], actualLenses: [String:[Int]] = [:]
        for draw in browser.document.draws where draw.lens >= 0 {
            let name = browser.document.nodes[draw.node].name
            expectedLenses[name,default:[]].append(draw.lens)
            if name == "chassis" {
                let m = base.matrices[draw.node]
                for i in draw.start..<draw.start+draw.count {
                    let n = Int(try word(indexStart+4*i))
                    guard n < originalVertexCount else { throw Failure("reference lamp index") }
                    let p = try (0..<3).map { Float(bitPattern: try word(16+12*n+4*$0)) }
                    include(SIMD4<Float>(m*SIMD4(Double(p[0]),Double(p[1]),Double(p[2]),1)),slot:draw.lens,in:&sourceExtents)
                }
            }
        }
        for draw in plan.draws {
            let instance = plan.instances[draw.instance], g = plan.geometries[instance.geometry]
            let material = g.materials[g.parts[draw.part].material].source
            if let slot = NativeRenderWareVehicle.lightSlot(material) {
                actualLenses[instance.frameName ?? "",default:[]].append(slot)
                if instance.frameName == "chassis" {
                    let part = g.parts[draw.part]
                    for i in part.indexStart..<part.indexStart+part.indexCount {
                        include(instance.frameTransform * SIMD4(g.vertices[Int(g.indices[i])].position,1),slot:slot,in:&importedExtents)
                    }
                }
            }
        }
        guard actualLenses.mapValues({$0.sorted()}) == expectedLenses.mapValues({$0.sorted()}) else {
            throw Failure("native lens material grouping \(actualLenses); source \(expectedLenses)")
        }
        for slot in 0..<4 {
            guard let a = sourceExtents[slot], let b = importedExtents[slot],
                  simd_distance(a.0,b.0) < 0.00001, simd_distance(a.1,b.1) < 0.00001 else { throw Failure("lamp selected wrong physical vertices for lens \(slot)") }
        }
        var worst = 0.0, wheelMoved = Set<String>(), wheelHidden = Set<String>()
        var panelShown = Set<String>(), panelHidden = Set<String>(), masks = Set<UInt8>()
        for tick in 0..<90 {
            let t = Double(tick)/60
            var input = NativeVehicleRig.Input()
            input.frontSpin = -t * 7
            input.rearSpin = -t * 9
            input.steering = sin(t) * 0.42
            input.offsets = [0.04*sin(2*t), -0.03*sin(t),0.07*sin(3*t),0.02*cos(t)]
            input.tyres = [tick > 60 ? 2:0,0,tick > 12 ? 1:0,0]
            input.doorAxes = [0,0,2,2]
            input.doorAngles = [sin(t)*0.6,0, sin(t)*1.1, -sin(t)*1.1]
            input.looks = Array(repeating:0,count:11)
            for part in panelParts { input.looks[part] = (tick/10 + part)%3 }
            input.lights = tick & 16 != 0
            input.braking = tick & 32 != 0
            input.brokenLights = (0..<4).map { tick & (1 << $0) == 0 ? 0 : 1 }
            let truth = browser.pose(input,state:&browserState,delta:1/60)
            let measured = installed.rig.pose(input,state:&installedState,delta:1/60)
            var mask: UInt8 = 0
            for (slot, broken) in [0,1,3,2].enumerated() where input.brokenLights[broken] == 0 && (input.lights || slot>=2 && input.braking) {
                mask |= 1 << slot
            }
            guard measured.litLenses == mask else { throw Failure("lamp switching failed for frame \(tick)") }
            masks.insert(mask)
            for (index, instance) in plan.instances.enumerated() {
                let name = instance.frameName ?? ""
                guard let node = wheels[name] ?? panels[name] else {
                    guard installed.pose(instance:index,frame:measured) == nil else { throw Failure("unrelated geometry moved") }
                    continue
                }
                let delta = truth.matrices[node] * simd_inverse(base.matrices[node])
                guard let result = installed.pose(instance:index,frame:measured), result.visible == truth.visible[node] else { throw Failure("articulated part visibility " + name) }
                if wheels[name] != nil {
                    if !result.visible { wheelHidden.insert(name) }
                    if (0..<4).contains(where: { simd_length(delta[$0] - matrix_identity_double4x4[$0]) > 0.01 }) { wheelMoved.insert(name) }
                } else if result.visible { panelShown.insert(name) } else { panelHidden.insert(name) }
                for column in 0..<4 { worst = max(worst,simd_length(SIMD4<Double>(result.transform[column]) - delta[column])) }
            }
        }
        guard wheelMoved.count == 4, wheelHidden == ["wheel_lf_dummy"], panelShown.count == 12, panelHidden == panelShown,
              masks.count == 16, worst < 0.00001 else {
            throw Failure("wheel states \(wheelMoved.count)/\(wheelHidden), panel states \(panelShown.count)/\(panelHidden.count), lens masks \(masks.count), deviation \(worst)")
        }
        print("PASS original wheel and 12 intact/damaged panel draw transforms over 90 frames, six joints including both doors, detached panels and tyre loss; max difference \(worst). All 16 lamp masks validated across headlights, braking and damaged lamps.")
    }

    static func main() throws {
        guard CommandLine.arguments.count == 4 else { throw Failure("Expected original vehicle source, browser vehicle table and decoded PED.IFP") }
        let source = URL(fileURLWithPath: CommandLine.arguments[1])
        func read(_ name: String) throws -> Data { try Data(contentsOf: source.appendingPathComponent(name)) }
        let handling = try NativeOriginalVehicleHandling(table: read("data/handling.cfg"),identifier:"INFERNUS")
        let raw = try read("infernus.dff"), model = try NativeRenderWareDFF.decode(raw)
        let row = try NativeOriginalCarPhysics.make(ide: read("data/vehicles.ide"), dff: raw, handling: handling)
        let own = try NativeRenderWareTXD.decode(read("infernus.txd")), shared = try NativeRenderWareTXD.decode(read("models/generic/vehicle.txd"))
        let browserURL = URL(fileURLWithPath: CommandLine.arguments[2])
        let truth = try JSONSerialization.jsonObject(with:Data(contentsOf: browserURL)) as! Row
        let original = (truth["models"] as! [String: Row])["411"]!
        let wheels = original["wheels"] as! [Row]
        var measured: [[Double]] = []
        for flags in [nil, handling.values["flags"] as? Int] {
            let mesh = try NativeRenderWareVehicle.prepare(model:model,own:own,shared:shared,wheelHandlingFlags: flags, includeDamageVariants: flags != nil)
            if flags != nil {
                try compareJoints(model: model, plan: mesh, reference: browserURL.deletingLastPathComponent().appendingPathComponent("models/infernus.rig.json"))
            }
            var sizes = [Double](repeating:0,count:4)
            let names = ["wheel","wheel_lf_dummy","wheel_lb_dummy","wheel_rb_dummy"]
            for instance in mesh.instances {
                guard let label = instance.frameName, let index = names.firstIndex(of:label) else { continue }
                var minX = Float.infinity, maxX = -Float.infinity
                for vertex in mesh.geometries[instance.geometry].vertices {
                    let x = (instance.frameTransform * SIMD4(vertex.position,1)).x
                    minX = min(minX,x); maxX = max(maxX,x)
                }
                sizes[index] = Double(maxX - minX)
                let reference = wheels[flags == nil ? 0:index]["width"] as! Double
                guard abs(sizes[index]-reference) < 0.00001 else { throw Failure("rendered width \(label) \(sizes[index]) vs \(reference)") }
            }
            guard sizes.allSatisfy({$0 > 0}) else { throw Failure("four drawn original wheel bounds") }
            measured.append(sizes)
        }
        guard let clips = NativeSkeletalAnimationLibrary(data:try Data(contentsOf:URL(fileURLWithPath:CommandLine.arguments[3]))) else {
            throw Failure("installed pedestrian clip archive")
        }
        let seats = row["frontSeats"] as! [SIMD3<Float>], doors = row["frontDoors"] as! [SIMD3<Float>]
        guard let rider = NativeInstalledCarRider.definition(seats: seats, doors: doors, origin: Float(row["origin"] as! Double),
                    modelFlags: handling.values["modelFlags"] as! Int, library: clips) else { throw Failure("original 411 rider definition") }
        for index in 0..<2 {
            guard let playback = NativeRiderPlayback(definition:rider,seat:index,library:clips) else { throw Failure("missing seat playback") }
            let side = index == 0 ? -1:1, sideName = index == 0 ? "lhs":"rhs"
            var used = Set<String>(), hinge = false, anchored = false, stood = false
            playback.enter(side:side)
            for _ in 0..<360 {
                guard let frame = playback.update(delta:1/60,input:.init()) else { continue }
                if let clip = frame.sample.pose.base { used.insert(clip) }
                if frame.doorPart == index+2 && frame.doorOpen>0.1 { hinge = true }
                if frame.state == .inside {
                    anchored = simd_distance(frame.sample.anchor, SIMD3<Double>(seats[index])) < 0.00001
                    if anchored { break }
                }
            }
            guard anchored,hinge,used.contains("ped/car_getinl_" + sideName),used.contains(index == 0 ? "ped/car_lsit":"ped/car_sitplo") else {
                throw Failure("entry seat \(index), observed \(used.sorted()), hinge \(hinge), anchor \(anchored)")
            }
            playback.leave(side:side)
            for _ in 0..<360 {
                guard let frame = playback.update(delta:1/60,input:.init()) else { continue }
                if let clip = frame.sample.pose.base { used.insert(clip) }
                if frame.state == .stood { stood=true;break }
            }
            guard stood,used.contains("ped/car_getoutl_" + sideName) else { throw Failure("exit seat \(index), \(used.sorted())") }
        }
        guard NativeInstalledCarRider.definition(seats:seats,doors:doors,origin:0,modelFlags:4,library:nil) == nil else { throw Failure("missing clip library accepted") }
        print("PASS original low-car PED.IFP driver/passenger entry, both door phases, source seat anchoring, distinct sit clips and matching exit phases; missing library refused.")
        print("Wheel widths (metres) legacy \(measured[0]); handling.cfg \(measured[1]); all four matched original independent geometry.")
    }
}
