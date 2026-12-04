import Foundation
import CoreGraphics

@main struct MenuGeometryChecks {
    static func main() {
        var checks=0
        func check(_ value: Bool, _ detail: String) {
            checks += 1
            if !value {
                FileHandle.standardError.write(Data(("FAIL " + detail + "\n").utf8))
                exit(1)
            }
        }
        let screens:[(String,CGFloat,CGFloat,CGFloat,CGFloat)]=[
            ("SE landscape",568,320,0,0),("SE3 landscape",667,375,0,0),
            ("mini landscape",812,375,50,21),("12Pro landscape",844,390,47,21),("15Pro landscape",852,393,59,21),
            ("ProMax landscape",956,440,62,21),("iPad landscape",1194,834,0,20),
            ("original canvas",1920,1080,0,0)]
        for (name,width,height,inset,bottom) in screens {
            let bounds=CGRect(x:0,y:0,width:width,height:height)
            let safe=CGRect(x:inset,y:0,width:width-inset*2,height:height-bottom)
            let layout=NativeMainMenuLayout(bounds:bounds,safe:safe)
            check(layout.buttons.count==3,name+" entries")
            check(layout.logo.width>0 && abs(layout.logo.width-layout.logo.height)<0.001,name+" logo aspect")
            check(safe.contains(layout.logo),name+" visible logo")
            check(abs(layout.portrait.maxY-height)<0.001,name+" bottom anchored character")
            check(abs(layout.portrait.width-layout.portrait.height)<0.001,name+" portrait aspect")
            check(layout.fontSize.isFinite && layout.fontSize>0,name+" font scale")
            for largeTargets in [false, true] {
                let menu = NativeMainMenuLayout(bounds: bounds, safe: safe, largeTargets: largeTargets)
                for (index, button) in menu.buttons.enumerated() {
                    let center = CGPoint(x: menu.logo.midX, y: menu.captionCenters[index])
                    check(safe.insetBy(dx: -0.001, dy: -0.001).contains(button), name + " reachable action")
                    check(button.width >= 44 && button.height >= (largeTargets ? 44 : 24), name + " target size")
                    check(menu.buttons.filter { $0.contains(center) } == [button], name + " caption selects its action")
                    if index > 0 {
                        check(button.minY >= menu.buttons[index-1].maxY - 0.001, name + " distinct targets")
                    }
                    if !largeTargets {
                        let canvas = 1080 * menu.scale
                        let fraction = (center.y - bounds.midY) / canvas + 0.5
                        check(abs(fraction - [0.755, 0.840, 0.925][index]) < 0.001, name + " reference row anchor")
                    }
                }
            }
            if name == "12Pro landscape" {
                // Both physical captures were measured after resizing to 950 × 439.
                for (center, pixelY) in zip(layout.captionCenters, [331.5, 369.0, 406.5]) {
                    check(abs(center / height * 439 - pixelY) < 1, "12 Pro captured row centre")
                }
                check(abs(layout.logo.midX / width * 950 - 190) < 2, "12 Pro captured logo centre")
                check(abs(layout.fontSize / height * 439 - 24.4) < 0.2, "12 Pro caption scale")
            }
        }
        let original=NativeMainMenuLayout(bounds:CGRect(x:0,y:0,width:1920,height:1080),safe:CGRect(x:0,y:0,width:1920,height:1080))
        check(original.scale==1 && original.fontSize==60,"recovered font design units")
        let observedCenters: [CGFloat] = [0.755, 0.84, 0.925]
        for (index, fraction) in observedCenters.enumerated() {
            check(abs(original.captionCenters[index] / 1080 - fraction) < 0.005,"physical title row height")
        }
        check(original.buttons[0].width > original.buttons[1].width,"long Multiplayer caption")
        check(original.buttons[1].width == original.buttons[2].width,"original Game and Options widths")
        check(original.portrait.maxY==1080,"recovered portrait alignment")
        print("PASS main menu geometry: \(checks) checks across compact/wide iPhone, iPad and original canvas")
    }
}
