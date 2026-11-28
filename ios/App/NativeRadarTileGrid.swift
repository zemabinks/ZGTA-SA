// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import CoreGraphics

/// Original PC radarNN textures start in the northwest corner. Each of the
/// 12 columns and 12 rows spans 500 game units; north is up in each image.
enum NativeRadarTileGrid {
    struct Tile: Equatable {
        let id: Int
        let rect: CGRect
    }

    static func visible(center: SIMD2<Float>, span: CGFloat, in rect: CGRect) -> [Tile] {
        guard center.x.isFinite, center.y.isFinite, span.isFinite, span > 0,
              rect.origin.x.isFinite, rect.origin.y.isFinite, rect.width.isFinite, rect.height.isFinite,
              rect.width > 0, rect.height > 0 else { return [] }
        let scale = rect.width / span
        guard scale.isFinite, scale > 0 else { return [] }
        let halfHeight = rect.height / (2 * scale)
        let x = CGFloat(center.x), y = CGFloat(center.y)
        func boundary(_ value: CGFloat) -> Int { Int(max(0, min(12, value))) }
        let columns = boundary(floor((x-span/2+3000)/500))..<boundary(ceil((x+span/2+3000)/500))
        let rows = boundary(floor((3000-y-halfHeight)/500))..<boundary(ceil((3000-y+halfHeight)/500))
        var tiles: [Tile] = []
        for row in rows {
            for column in columns {
                let left = CGFloat(column*500-3000), north = CGFloat(3000-row*500)
                let origin = CGPoint(x: rect.midX+(left-x)*scale, y: rect.midY+(y-north)*scale)
                tiles.append(Tile(id: row*12+column,
                                  rect: CGRect(origin: origin, size: CGSize(width: 500*scale, height: 500*scale))))
            }
        }
        return tiles
    }
}
