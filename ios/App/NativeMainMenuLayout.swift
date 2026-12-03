import Foundation
import CoreGraphics

/// Recovered 1920x1080 UMG anchors. The button hit rows alone expand on small
/// screens to remain 44pt tall; artwork retains its original proportions.
struct NativeMainMenuLayout {
    let logo: CGRect
    let portrait: CGRect
    let buttons: [CGRect]
    let fontSize: CGFloat
    let visualRowHeight: CGFloat
    let scale: CGFloat

    init(bounds: CGRect, safe: CGRect) {
        let width=max(1,bounds.width), height=max(1,bounds.height)
        scale=min(safe.width/1920,height/1080)
        let canvasWidth=1920*scale, canvasHeight=1080*scale
        let canvasX=safe.midX-canvasWidth/2, canvasY=bounds.midY-canvasHeight/2
        let leftWidth=(1920*0.25779617-4.444214)*scale
        let leftTop=canvasY+(1080*0.02256518+4.296274)*scale
        let leftHeight=(1080*0.95-4.296274-3.037109)*scale
        let logoSlot=CGRect(x:canvasX+4*scale,y:leftTop+leftHeight*0.02831765+2.814819*scale,
                            width:leftWidth-4*scale,height:leftHeight*(0.47459787-0.02831765)-4.226027*scale)
        let logoSide=min(logoSlot.width,logoSlot.height)
        logo=CGRect(x:logoSlot.midX-logoSide/2,y:logoSlot.midY-logoSide/2,width:logoSide,height:logoSide)
        let girlSlot=CGRect(x:bounds.minX+width*0.42,y:bounds.minY-height*0.03,width:width*0.58,height:height*1.03)
        let girlSide=min(girlSlot.width,girlSlot.height)
        portrait=CGRect(x:girlSlot.midX-girlSide/2,y:girlSlot.maxY-girlSide,width:girlSide,height:girlSide)
        fontSize=50*scale
        // The running iPhone menu centers all three captions under the logo.
        // Its first row is three quarters down the title canvas.
        visualRowHeight = 94 * scale
        let rowHeight = max(44, visualRowHeight)
        let firstCenter = canvasY + canvasHeight * 0.75
        let top = min(firstCenter - rowHeight / 2, safe.maxY - rowHeight * 3)
        let center = logo.midX
        let designScale = scale
        buttons = (0..<3).map { index in
            let rowWidth = max(44, (index == 0 ? 390 : 312) * designScale)
            return CGRect(x: center - rowWidth / 2, y: top + CGFloat(index) * rowHeight,
                          width: rowWidth, height: rowHeight)
        }
    }
}
