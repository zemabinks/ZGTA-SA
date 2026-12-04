import Foundation
import CoreGraphics

/// The title artwork and captions share a 1920 × 1080 reference canvas.
struct NativeMainMenuLayout {
    let logo: CGRect
    let portrait: CGRect
    let buttons: [CGRect]
    let captionCenters: [CGFloat]
    let fontSize: CGFloat
    let visualRowHeight: CGFloat
    let scale: CGFloat

    init(bounds: CGRect, safe: CGRect, largeTargets: Bool = false) {
        let width=max(1,bounds.width), height=max(1,bounds.height)
        scale=min(safe.width/1920,height/1080)
        let canvasWidth=1920*scale, canvasHeight=1080*scale
        let canvasX=safe.midX-canvasWidth/2, canvasY=bounds.midY-canvasHeight/2
        let leftWidth=(1920*0.25779617-4.444214)*scale
        let leftTop=canvasY+(1080*0.02256518+4.296274)*scale
        let leftHeight=(1080*0.95-4.296274-3.037109)*scale
        let logoSlot=CGRect(x:canvasX+4*scale,y:leftTop+leftHeight*0.02831765+2.814819*scale,
                            width:leftWidth-4*scale,height:leftHeight*(0.47459787-0.02831765)-4.226027*scale)
        let logoSide=min(logoSlot.width,logoSlot.height) + 6 * scale
        logo=CGRect(x:logoSlot.midX + 14 * scale - logoSide/2,y:logoSlot.midY-logoSide/2,width:logoSide,height:logoSide)
        let girlSlot=CGRect(x:bounds.minX+width*0.42,y:bounds.minY-height*0.03,width:width*0.58,height:height*1.03)
        let girlSide=min(girlSlot.width,girlSlot.height)
        portrait=CGRect(x:girlSlot.midX-girlSide/2,y:girlSlot.maxY-girlSide,width:girlSide,height:girlSide)
        fontSize = 60 * scale
        visualRowHeight = 94 * scale
        let first = canvasY + canvasHeight * 0.755
        let spacing = canvasHeight * 0.085
        let hitHeight = max(44, visualRowHeight)
        let centers: [CGFloat]
        let edges: [CGFloat]
        if largeTargets {
            let top = min(first - hitHeight / 2, safe.maxY - 3 * hitHeight)
            edges = (0...3).map { top + CGFloat($0) * hitHeight }
            centers = (0..<3).map { (edges[$0] + edges[$0 + 1]) / 2 }
        } else {
            // Keep the captions at the same canvas positions on short phones.
            // Divide the space between neighbours so each tap has a single owner.
            centers = [first, first + spacing, first + 2 * spacing]
            edges = [max(safe.minY, first - hitHeight / 2),
                     first + spacing / 2, min(first + 1.5 * spacing, safe.maxY - 24),
                     min(safe.maxY, centers[2] + hitHeight / 2)]
        }
        captionCenters = centers
        let centerX = logo.midX
        let designScale = scale
        let widths = [390, 312, 312].map { max(44, CGFloat($0) * designScale) }
        buttons = widths.enumerated().map { index, width in
            CGRect(x: centerX - width / 2, y: edges[index], width: width,
                   height: edges[index + 1] - edges[index])
        }
    }
}
