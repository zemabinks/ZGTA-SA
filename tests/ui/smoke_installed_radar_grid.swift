// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import CoreGraphics

@main enum InstalledRadarGridRegression {
    static func main() {
        let bounds = CGRect(x: 0,y: 0,width: 100,height: 100)
        func tiles(_ x: Float, _ y: Float, _ span: CGFloat) -> [NativeRadarTileGrid.Tile] {
            NativeRadarTileGrid.visible(center: SIMD2(x,y), span: span, in: bounds)
        }
        let spawn = tiles(2046,-1613,400)
        precondition(Set(spawn.map(\.id)) == [105,106,117,118])
        let playerTile = spawn.first { $0.rect.contains(CGPoint(x: 50, y: 50)) }
        precondition(playerTile?.id == 118)
        let grid = tiles(2000,-1500,100)
        precondition(grid.map(\.id) == [105,106,117,118])
        let nw = grid[0].rect, ne = grid[1].rect, sw = grid[2].rect, se = grid[3].rect
        precondition(nw.maxX == ne.minX && nw.maxY == sw.minY && se.minX == 50 && se.minY == 50)
        let shifted = tiles(2050,-1450,100)
        precondition(shifted.count == 1 && shifted[0].id == 106 && shifted[0].rect.minX == 0 && shifted[0].rect.maxY == 100)
        precondition(tiles(-2750,2750,500).map(\.id) == [0])
        precondition(tiles(2750,-2750,500).map(\.id) == [143])
        precondition(tiles(-4000,4000,400).isEmpty && tiles(4000,-4000,400).isEmpty)
        precondition(tiles(.nan,0,400).isEmpty && tiles(0,0,0).isEmpty)
        let wide = NativeRadarTileGrid.visible(center: .zero, span: 500,
            in: CGRect(x: 20,y: 40,width: 120,height: 240))
        precondition(wide.map(\.id) == [65,66,77,78])
        print("PASS original 12×12 radar indexing, LAe spawn tile 118, shared edges, north-up, aspect ratio and outside-map clipping")
    }
}
