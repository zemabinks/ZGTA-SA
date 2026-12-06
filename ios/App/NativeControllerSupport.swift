// SPDX-License-Identifier: AGPL-3.0-only
import UIKit
import GameController

/// Shared by gameplay and menus. GameController has already applied the
/// player's system remapping before we sample the extended profile.
enum NativePhysicalController {
    private static var selection=NativeControllerSelection<ObjectIdentifier>()
    private static let virtualControllers=NSHashTable<GCController>.weakObjects()
    /// Register any future GCVirtualController.controller by identity. Our
    /// current UIKit sticks do not create framework controller devices.
    static func excludeVirtual(_ controller:GCController) {virtualControllers.add(controller)}
    static func active() -> GCController? {
        let controllers=GCController.controllers()
        let candidates=controllers.map { controller in
            let category=controller.productCategory.lowercased()
            return NativeControllerSelection<ObjectIdentifier>.Candidate(id:ObjectIdentifier(controller),
                extended:controller.extendedGamepad != nil,snapshot:controller.isSnapshot,
                virtual:virtualControllers.contains(controller) || category.contains("touch") || category.contains("virtual") ||
                    category == "mouse" || category == "keyboard",attached:controller.isAttachedToDevice)
        }
        guard let id=selection.update(candidates)else{return nil}
        return controllers.first{ObjectIdentifier($0)==id}
    }
    static var activeControllers:[GCController] {active().map{[$0]} ?? []}
}

/// The parent owns gameplay touch presentation. Contextual child refreshes
/// cannot override it, and its empty area never eats menu/world touches.
final class NativeGameplayTouchLayer:UIView {
    func setGameplayVisible(_ visible:Bool) {
        if !visible {cancelTracking(in:self)}
        isUserInteractionEnabled=visible
        accessibilityElementsHidden = !visible
        isHidden = !visible
    }
    private func cancelTracking(in view:UIView) {
        (view as? UIControl)?.cancelTracking(with:nil)
        // Cancel an in-flight recognizer without changing its configured
        // enabled state. The disabled parent prevents new recognition.
        view.gestureRecognizers?.filter(\.isEnabled).forEach{$0.isEnabled=false;$0.isEnabled=true}
        for child in view.subviews {cancelTracking(in:child)}
    }
    override func hitTest(_ point:CGPoint,with event:UIEvent?)->UIView? {
        let target=super.hitTest(point,with:event)
        return target === self ? nil:target
    }
}
