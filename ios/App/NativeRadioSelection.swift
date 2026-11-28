import Foundation

/// Cycle the radio's actual currently available station/off ring.
enum NativeRadioSelection {
    // These original models have no selectable music station. Emergency
    // dispatch uses a separate source from the installed music station packs.
    static func hasInstalledMusicRadio(_ model: Int) -> Bool {
        switch model {
        case 407, 416, 427, 472, 490, 497, 523, 528, 544, 595...599, 601,
             435, 441, 450, 464, 465, 481, 501, 509, 510, 530, 564, 584, 591,
             432, 433, 449, 486, 531, 537, 538, 568...570, 590, 594, 606...608, 610, 611:
            return false
        default:
            return true
        }
    }

    static func cycle(_ current:Int,choices:[Int],direction:Int)->Int? {
        guard !choices.isEmpty,direction != 0 else{return nil}
        let index=choices.firstIndex(of:current) ?? 0
        return choices[(index+(direction>0 ? 1:choices.count-1)) % choices.count]
    }
}
