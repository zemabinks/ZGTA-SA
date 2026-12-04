// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import simd

@main struct WorldPlacementSmoke {
    static func main() throws {
        func source(_ text: String) -> Data { Data(text.utf8) }
        func rejected(_ test: () throws -> Void) {
            do { try test(); fatalError("Expected rejection") } catch {}
        }
        var definitions: [Int: NativeWorldPlacement.Definition] = [:], parents: [String: String] = [:]
        try NativeWorldPlacement.readDefinitions(source("""
            objs
            123, model_a, base_a, 125, 4
            456, far_a, base_a, 2, 200, 400, 0
            end
            tobj
            789, night_a, base_n, 200, 1, 22, 6
            end
            anim
            840, model_b, base_b, move_b, 80, 0
            end
            txdp
            base_a, common
            common, extras
            end
            """), path: "fixture.ide", into: &definitions, parents: &parents)
        precondition(definitions.count == 4 && definitions[456]?.drawDistances == [200, 400])
        precondition(definitions[789]?.timeOn == 22 && definitions[789]?.timeOff == 6)
        precondition(definitions[840]?.animation == "move_b")
        func pickupRanges(_ text: String) throws -> [Int: Float] {
            try NativeWorldPlacement.pickupDrawDistances(source(text), path: "pickup.ide") { id, model, dictionary in
                model == "item" && dictionary == "items" ? id : nil
            }
        }
        let ranges = try pickupRanges("""
            weap
            12, item, items, anim, 2, 35
            13, ITEM, ITEMS, null, 0, 40, 0
            end
            objs
            14, item, items, 60, 0
            15, item, items, 3, 10, 55, 140, 0
            11, unrelated, textures, 0, 0
            end
            """)
        precondition(ranges == [12:35, 13:40, 14:60, 15:140])
        for bad in ["12,item,items,nan,0", "12,item,items,-1,0", "12,item,items,10001,0",
                    "12,item,items,2,20,0", "12,item,items,60,0\n12,item,items,80,0"] {
            rejected { _ = try pickupRanges("objs\n" + bad + "\nend") }
        }
        let row = "123, model_a, 1025, -30, 5.25, 12, 0, 0, -0.5, 0.8660254, 1"
        let lod = "456, far_a, 0, -30, 5.25, 12, 0, 0, 0, 1, -1"
        let instances = try NativeWorldPlacement.readInstances(source("inst\n\(row)\n\(lod)\nend\n"), path: "fixture.ipl")
        precondition(instances.count == 2 && instances[0].interiorFlags == 1025 && instances[0].interior == 1)
        precondition(instances[0].rotation.z == -0.5 && instances[0].lodIndex == 1)
        precondition(instances[1].lodIndex == -1)
        let placed = try instances[0].worldTransform()
        let placedX = placed * SIMD4<Float>(1, 0, 0, 0)
        precondition(abs(placedX.x - 0.5) < 0.0001 && abs(placedX.y - sqrt(0.75)) < 0.0001)
        precondition(placed.columns.3 == SIMD4(-30, 5.25, 12, 1))
        let tilt = NativeWorldPlacement.Instance(modelID: 123, modelName: nil, interiorFlags: 0,
                        position: .zero, rotation: SIMD4(sqrt(0.5), 0, 0, sqrt(0.5)), lodIndex: -1)
        let tiltMatrix = try tilt.worldTransform()
        precondition(simd_distance(tiltMatrix * SIMD4(0,1,0,0), SIMD4(0,0,-1,0)) < 0.0001)
        var fixtureRegion = NativeWorldPlacement.Region(placementPath: "data/maps/fixture.ipl", definitions: definitions, instances: instances, textureParents: parents)
        let chain = try fixtureRegion.parentTextureNames(for: "BASE_A")
        precondition(chain == ["common", "extras"])
        fixtureRegion.textureParents["extras"] = "base_a"
        rejected { _ = try fixtureRegion.parentTextureNames(for: "base_a") }
        let named = try fixtureRegion.resolvedStream(named: "fixture_stream0.ipl", instances: [tilt])
        precondition(named.count == 1 && named[0].modelName == "model_a" && named[0].rotation == tilt.rotation)
        rejected { _ = try fixtureRegion.resolvedStream(named: "other_stream0.ipl", instances: [tilt]) }
        rejected { _ = try NativeWorldPlacement.readInstances(source("inst\n\(row)\nend"), path: "outside.ipl") }
        rejected { _ = try NativeWorldPlacement.readInstances(source("inst\n\(lod.replacingOccurrences(of: "-1", with: "0"))\nend"), path: "self.ipl") }
        rejected { _ = try NativeWorldPlacement.readInstances(source("inst\n\(lod.replacingOccurrences(of: "-30", with: "NaN"))\nend"), path: "finite.ipl") }
        rejected { _ = try NativeWorldPlacement.readInstances(source("inst\n\(lod)"), path: "incomplete.ipl") }
        rejected { try NativeWorldPlacement.readDefinitions(source("objs\n123, model_a, other, 20, 0\nend"), path: "duplicate.ide", into: &definitions, parents: &parents) }
        print("PASS text IDE/IPL bounds, timed definitions, signed rotation, interior flags and LOD integrity")
        try StreamPlacementCheck.fixtures()
        try SectorIndexChecks.run()
    }
}

/// Compile the geographic reader's actual group selection and model-overlap
/// guard with authored headers. No ISO, installed resource or simulator needed.
private enum SectorIndexChecks {
    private enum Failure: Error { case invalid }
    static func fail(_ reason: String) -> Error { Failure.invalid }
    enum Section {
        typealias Cell = Int
        struct Source { let sourcePath: String; let originalSlot: Int }
    }
    static let path = "data/maps/la/lae.ipl", adjacentPath = "data/maps/la/lae2.ipl", centralPath = "data/maps/la/lan.ipl"
    static let centralArrival = 1
    static let legacyGroups = [path, adjacentPath, centralPath].sorted()
    static let maxPlacements = 256
    struct Header {
        let placementGroups: [String]?
        var modelSourceIDs: [Int:String] = [:]
    }
    // PLACEMENT_GROUPS

    static func choose(_ primary: Header?, _ value: Header, _ validatedGroups: PlacementGroups?) throws -> PlacementGroups {
        let secondary = primary != nil
        // SELECT_PLACEMENT_GROUPS
        return sourceGroups
    }
    static func verify(_ ids: Set<Int>, _ shared: [Int], _ primary: Header) throws {
        // CHECK_MODEL_OVERLAP
    }

    static func run() throws {
        let root = Header(placementGroups: legacyGroups)
        let empty = Header(placementGroups: nil)
        let cached = try choose(nil, root, nil)
        let reopened = try choose(root, empty, cached)
        precondition(reopened.valid(.init(sourcePath: "lae_stream1.ipl", originalSlot: 1)))
        let changed = Header(placementGroups: (legacyGroups + ["data/maps/vegas/test.ipl"]).sorted())
        let updated = try choose(changed, empty, cached)
        precondition(updated.valid(.init(sourcePath: "test_stream0.ipl", originalSlot: 1)))
        let invalid = Header(placementGroups: legacyGroups + ["data/maps/other/bad.ipl"])
        precondition((try? choose(invalid, empty, cached)) == nil && (try? choose(nil, invalid, cached)) == nil)
        let models = Dictionary(uniqueKeysWithValues: (0..<8000).map { ($0, "fixture") })
        let base = Header(placementGroups: nil, modelSourceIDs: models)
        for ids: Set<Int> in [[], [8000], Set(8000..<8100)] { try verify(ids, [], base) }
        for overlap in [0, 3999, 7999] {
            precondition((try? verify([9000, overlap], [], base)) == nil)
        }
        precondition((try? verify([9998, 9999], Array(repeating: 0, count: 255), base)) == nil)
        print("PASS secondary world indexes, stale group cache and overlapping model rejection")
    }
}
