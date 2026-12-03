// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import CoreGraphics

/// Full HUD width in world metres. The PC radar stores a radius; a chosen
/// on-foot width scales the entire curve by the same factor.
enum NativeRadarRange {
    static func vehicleWidth(onFoot width: CGFloat, metresPerSecond speed: Float) -> CGFloat {
        guard speed.isFinite else { return width }
        let fraction = CGFloat(min(30, max(0, abs(speed) - 15))) / 30
        return width * (1 + fraction * (17.0 / 18.0))
    }

    static func planeWidth(onFoot width: CGFloat, worldZ: Float) -> CGFloat {
        guard worldZ.isFinite else { return width }
        // The PC altitude branch rises by only 0.02 metres of width between
        // Z 60 and Z 180, then steps to 700. It uses world Z, including on a runway.
        let originalWidth: CGFloat = worldZ >= 180 ? 700 : 680 + CGFloat(max(0, worldZ - 60)) / 6000
        return width * (originalWidth / 360)
    }
}

/// UIKit coordinates after projecting east/north into the camera's right/forward axes.
struct NativeRadarProjection {
    let center: SIMD2<Float>
    let span: CGFloat
    let bounds: CGRect
    let bearing: CGFloat

    var mapTransform: CGAffineTransform {
        CGAffineTransform(translationX: bounds.midX, y: bounds.midY)
            .rotated(by: -bearing).translatedBy(x: -bounds.midX, y: -bounds.midY)
    }

    func screen(_ world: SIMD2<Float>) -> CGPoint {
        let scale = bounds.width / span
        return CGPoint(x: bounds.midX + CGFloat(world.x - center.x) * scale,
                       y: bounds.midY - CGFloat(world.y - center.y) * scale).applying(mapTransform)
    }

    func world(at point: CGPoint) -> SIMD2<Float> {
        guard bounds.width > 0, span > 0 else { return center }
        let northUp = point.applying(mapTransform.inverted())
        let units = span / bounds.width
        return center + SIMD2(Float((northUp.x - bounds.midX) * units),
                              Float((bounds.midY - northUp.y) * units))
    }
}

/// Original PC radarNN textures start in the northwest corner. Each of the
/// 12 columns and 12 rows spans 500 game units; north is up in each image.
enum NativeRadarTileGrid {
    struct Tile: Equatable {
        let id: Int
        let rect: CGRect
    }

    static func visible(center: SIMD2<Float>, span: CGFloat, in rect: CGRect, bearing: CGFloat = 0) -> [Tile] {
        guard center.x.isFinite, center.y.isFinite, span.isFinite, span > 0,
              rect.origin.x.isFinite, rect.origin.y.isFinite, rect.width.isFinite, rect.height.isFinite,
              rect.width > 0, rect.height > 0, bearing.isFinite else { return [] }
        let scale = rect.width / span
        guard scale.isFinite, scale > 0 else { return [] }
        let cosine = abs(cos(bearing)), sine = abs(sin(bearing))
        let halfWidth = (rect.width * cosine + rect.height * sine) / (2 * scale)
        let halfHeight = (rect.height * cosine + rect.width * sine) / (2 * scale)
        let x = CGFloat(center.x), y = CGFloat(center.y)
        func boundary(_ value: CGFloat) -> Int { Int(max(0, min(12, value))) }
        let columns = boundary(floor((x-halfWidth+3000)/500))..<boundary(ceil((x+halfWidth+3000)/500))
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
