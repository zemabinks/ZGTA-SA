// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import CoreGraphics

@main enum InstalledRadarGridRegression {
    static func main() {
        let fullWidth: CGFloat = 360
        for (speed, expected): (Float, CGFloat) in [(0,360),(15,360),(30,530),(-30,530),(45,700),(75,700)] {
            precondition(abs(NativeRadarRange.vehicleWidth(onFoot: fullWidth, metresPerSecond: speed) - expected) < 0.0001)
            precondition(abs(NativeRadarRange.vehicleWidth(onFoot: 720, metresPerSecond: speed) - 2*expected) < 0.0001)
        }
        for (z, expected): (Float, CGFloat) in [(-5,680),(60,680),(120,680.01),(179,680.0198333),(180,700),(400,700)] {
            precondition(abs(NativeRadarRange.planeWidth(onFoot: fullWidth, worldZ: z) - expected) < 0.0001)
        }
        precondition(NativeRadarRange.vehicleWidth(onFoot: 400, metresPerSecond: .nan) == 400)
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
        let viewport = CGRect(x: 20, y: 37, width: 136, height: 88)
        let origin = SIMD2<Float>(1986, -1508)
        for degrees in [-180, -120, -90, -45, 0, 30, 90, 135, 180] {
            let angle = CGFloat(degrees) * .pi / 180
            let projection = NativeRadarProjection(center: origin, span: 350, bounds: viewport, bearing: angle)
            let forward = SIMD2(Float(sin(angle)), Float(cos(angle)))
            let ahead = projection.screen(origin + forward * 90)
            precondition(abs(ahead.x - viewport.midX) < 0.001 && ahead.y < viewport.midY)
            let north = projection.screen(origin + SIMD2(0, 100))
            if degrees == 90 { precondition(north.x < viewport.midX && abs(north.y - viewport.midY) < 0.001) }
            let selected = NativeRadarTileGrid.visible(center: origin, span: 350, in: viewport, bearing: angle)
            for col in 0...8 {
                for row in 0...8 {
                    let point = CGPoint(x: viewport.minX + viewport.width * CGFloat(col) / 8,
                                        y: viewport.minY + viewport.height * CGFloat(row) / 8)
                    let world = projection.world(at: point)
                    let roundTrip = projection.screen(world)
                    precondition(hypot(roundTrip.x - point.x, roundTrip.y - point.y) < 0.001)
                    let tileID = Int(floor((3000 - world.y) / 500)) * 12 + Int(floor((world.x + 3000) / 500))
                    precondition(selected.contains { $0.id == tileID })
                }
            }
        }
        let city = NativeRadarProjection(center: .zero, span: 6000, bounds: viewport, bearing: 0)
        let east = city.screen(SIMD2(2000, 0))
        precondition(east.x > viewport.midX && east.y == viewport.midY && abs(city.world(at: east).x - 2000) < 0.001)
        print("PASS original radar tiles, camera-relative projection, rotated viewport coverage, and north-up city map waypoint coordinates")
    }
}
