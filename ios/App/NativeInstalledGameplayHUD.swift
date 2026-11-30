// SPDX-License-Identifier: AGPL-3.0-only
import UIKit

/// Map and vitals for the installed original world. The overlay never takes a
/// gameplay touch or requests a prepared HUD pack from another computer.
final class NativeInstalledGameplayHUD: UIView {
    private let radar = NativeRadarView()
    private let health = NativeHUDBar(), armour = NativeHUDBar(), breath = NativeHUDBar()
    private var nextUpdate: TimeInterval = 0
    private var onFootWidth: CGFloat = 360

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isHidden = true
        backgroundColor = .clear
        radar.accessibilityIdentifier = "isoRegion.radar"
        radar.isAccessibilityElement = true
        radar.accessibilityLabel = "Minimap"
        health.colour = UIColor(red: 180/255, green: 25/255, blue: 29/255, alpha: 1)
        armour.colour = UIColor(white: 225/255, alpha: 1)
        breath.colour = UIColor(red: 172/255, green: 203/255, blue: 241/255, alpha: 1)
        for (bar, label) in [(health,"Health"), (armour,"Armour"), (breath,"Breath")] {
            bar.isAccessibilityElement = true
            bar.accessibilityIdentifier = "isoRegion." + label.lowercased()
            bar.accessibilityLabel = label
            addSubview(bar)
        }
        addSubview(radar)
        armour.isHidden = true
        breath.isHidden = true
    }
    required init?(coder: NSCoder) { fatalError("Programmatic gameplay HUD") }

    override func layoutSubviews() {
        super.layoutSubviews()
        let safe = bounds.inset(by: safeAreaInsets)
        let side = min(104, max(76, safe.height*0.24))
        radar.frame = CGRect(x: safe.minX+8, y: safe.maxY-side-66, width: side, height: side)
        var top = safe.minY+55
        for bar in [health,armour,breath] where !bar.isHidden {
            bar.frame = CGRect(x: safe.maxX-91, y: top, width: 81, height: 7)
            top += 9
        }
    }

    func showMap(_ tiles: [Int:Data]) {
        radar.useInstalledTiles(tiles)
        applySettings()
        nextUpdate = 0
    }

    @objc func applySettings() {
        let options = NativeAppSettings.shared.snapshot
        radar.isHidden = !options.radarVisible || !radar.hasInstalledTiles
        radar.circular = options.radarCircular
        onFootWidth = CGFloat(options.radarSpan)
        radar.showWorldMarkers = options.radarWorldMarkers
    }

    func update(world: NativeWorldRenderer, client: NativeMultiplayerClient?) {
        let now = ProcessInfo.processInfo.systemUptime
        guard !isHidden, now >= nextUpdate else { return }
        nextUpdate = now+0.1
        func set(_ bar: NativeHUDBar, _ amount: Int, shown: Bool) {
            let percent = min(100,max(0,amount))
            let progress = Float(percent)/100
            if bar.progress != progress || bar.accessibilityValue == nil {
                bar.progress = progress
                bar.accessibilityValue = "\(percent) percent"
            }
            if bar.isHidden == shown { bar.isHidden = !shown; setNeedsLayout() }
        }
        set(health, client?.health ?? world.health, shown: true)
        set(armour, client?.armour ?? 0, shown: (client?.armour ?? 0)>0)
        let oxygen = world.swimmingBreath
        set(breath, oxygen ?? 100, shown: oxygen != nil)
        guard !radar.isHidden else { return }
        radar.span = world.gameplayRadarSpan(onFoot: onFootWidth)
        let p = SIMD2(world.position.x,world.position.y)
        if radar.position != p { radar.position = p }
        if radar.heading != world.direction { radar.heading = world.direction }
        radar.bearing = CGFloat(world.radarDirection)
        let players = world.presentedRemotePlayers.map { SIMD2($0.position.x,$0.position.y) }
        let cars = world.remoteVehicles.filter { $0.id != world.currentVehicleID }.map { SIMD2($0.position.x,$0.position.y) }
        if radar.players != players { radar.players = players }
        if radar.vehicles != cars { radar.vehicles = cars }
    }
}
