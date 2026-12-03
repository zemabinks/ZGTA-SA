// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

/// Original streamed far-mesh groups identify the detailed cell they replace.
/// Keep the far fallback until that detailed mesh is actually ready to draw.
struct NativeWorldLOD {
    struct Range: Equatable { var start: Int; var count: Int }
    enum Failure: Error { case invalidGroups }
    private struct Document: Decodable { let tiles: [Tile] }
    private struct Tile: Decodable { let name: String; let groups: [[Int]]? }
    private struct Group { let detail: Int; let range: Range }
    private struct Plan { let groups: [Group]; let indexCount: Int }
    private let plans: [String: Plan]

    init(data: Data) throws {
        guard data.count <= 2*1024*1024 else { throw Failure.invalidGroups }
        let document = try JSONDecoder().decode(Document.self, from: data)
        guard document.tiles.count <= 16 else { throw Failure.invalidGroups }
        var made: [String: Plan] = [:], names = Set<String>()
        for tile in document.tiles {
            guard let number = Int(tile.name.dropFirst()), tile.name == "t\(number)",
                  (0..<16).contains(number), names.insert(tile.name).inserted else { throw Failure.invalidGroups }
            guard let rows = tile.groups else { continue }
            guard !rows.isEmpty, rows.count <= 257 else { throw Failure.invalidGroups }
            var cursor = 0, groups: [Group] = []
            for row in rows {
                guard row.count == 3, (-1..<256).contains(row[0]), row[1] == cursor,
                      row[2] > 0, row[2] <= 3_000_000-cursor, row[2]%3 == 0 else { throw Failure.invalidGroups }
                groups.append(.init(detail: row[0], range: .init(start: cursor, count: row[2])))
                cursor += row[2]
            }
            made[tile.name] = .init(groups: groups, indexCount: cursor)
        }
        plans = made
    }

    func ranges(tile: String, indexCount: Int, loadedDetails: Set<Int>) -> [Range] {
        guard indexCount > 0, indexCount <= 3_000_000, indexCount%3 == 0 else { return [] }
        let whole = [Range(start: 0, count: indexCount)]
        guard let plan = plans[tile], plan.indexCount == indexCount else { return whole }
        var result: [Range] = []
        for group in plan.groups where group.detail < 0 || !loadedDetails.contains(group.detail) {
            if let last = result.last, last.start+last.count == group.range.start {
                result[result.count-1].count += group.range.count
            } else { result.append(group.range) }
        }
        return result
    }
}
