// SPDX-License-Identifier: AGPL-3.0-only
import UIKit

extension NativeGameViewController {
    func applyOriginalGameplayMedia(_ section: NativeInstalledWorldSection) {
        precondition(Thread.isMainThread)
        gameHUD.useOriginalGameplayMedia(tiles: section.radarTiles, artwork: section.originalHUD,
                                         weaponIcons: section.installedWeaponIcons)
        audio.useInstalledSounds(vehicle:section.installedVehicleSFX,foot:section.installedFootSFX)
    }
}
