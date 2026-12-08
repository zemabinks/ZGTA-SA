import Foundation
import CoreGraphics

final class SettingsMemory: NativeAppSettingsStorage {
    var values: [String: Any] = [:]
    func object(forKey key: String) -> Any? { values[key] }
    func set(_ value: Any?, forKey key: String) { values[key] = value }
}
var settingsChecks = 0
func settingsCheck(_ condition: @autoclosure () -> Bool, _ message: String) {
    settingsChecks += 1
    precondition(condition(), message)
}
func settingsClose(_ value: Double, _ expected: Double, _ message: String) {
    settingsCheck(abs(value - expected) < 1e-6, message)
}

func verifySettingsStore() throws {
    let memory = SettingsMemory(), center = NotificationCenter()
    let store = NativeAppSettings(storage: memory, notifications: center)
    settingsCheck(store.snapshot == NativeAppSettings.defaults, "fresh installation defaults")
    settingsCheck(store.snapshot.controllerPreset==0 && !store.snapshot.touchControlsAlwaysVisible && store.snapshot.controllerDeadzone==0.05,"Modern and Auto are persistent new-install defaults")
    settingsCheck(store.snapshot.radarSpan == 360, "original on-foot radar diameter")
    settingsCheck(store.snapshot.aimSensitivity==1 && store.snapshot.scopedSensitivity==1,"existing aiming response is the default")
    settingsClose(Double(store.snapshot.effectiveEffectsGain), 0.7, "old effects default preserved")
    settingsClose(Double(store.snapshot.effectiveRadioGain), 0.6, "old radio default preserved")
    var changes = 0
    let token = center.addObserver(forName: NativeAppSettings.didChange, object: nil, queue: nil) { note in
        if note.object as? NativeAppSettings === store { changes += 1 }
    }
    defer { center.removeObserver(token) }
    store.update { _ in }
    settingsCheck(changes == 0, "no duplicate apply for unchanged preferences")
    store.update {
        $0.renderScale = 0.7; $0.frameRate = 120; $0.cameraSensitivity = 1.7; $0.invertY = true
        $0.aimSensitivity=0.5; $0.scopedSensitivity=1.5
        $0.footView = 3; $0.vehicleView = 6; $0.radarVisible = false; $0.radarCircular = false
        $0.radarSpan = 850; $0.radarWorldMarkers = false; $0.regionalWeather = true; $0.reduceMenuMotion = true
        $0.controllerPreset=1;$0.touchControlsAlwaysVisible=true;$0.controllerDeadzone=0.15
        $0.masterVolume = 0.5; $0.effectsVolume = 0.4; $0.radioVolume = 0.2
    }
    settingsCheck(changes == 1, "one complete snapshot notification")
    let reopened = NativeAppSettings(storage: memory, notifications: center)
    settingsCheck(reopened.snapshot == store.snapshot, "every setting survives new store construction")
    settingsClose(Double(store.snapshot.effectiveEffectsGain), 0.14, "master times effects")
    settingsClose(Double(store.snapshot.effectiveRadioGain), 0.06, "master times radio")
    settingsCheck(memory.values["world.view.foot"] as? Int == 3, "legacy foot preference synchronized")
    settingsCheck(memory.values["world.view.car"] as? Int == 6, "legacy vehicle preference synchronized")
    settingsCheck(memory.values["world.weather.auto"] as? Bool == true, "legacy weather preference synchronized")
    store.reset()
    settingsCheck(changes == 2, "reset notifies running game")
    settingsCheck(store.snapshot == NativeAppSettings.defaults, "reset applies actual defaults")
    settingsCheck(NativeAppSettings(storage: memory).snapshot == NativeAppSettings.defaults, "reset survives restart")
    store.reset()
    settingsCheck(changes == 2, "idempotent reset")

    let legacy = SettingsMemory()
    legacy.values = ["world.view.foot": 1, "world.view.car": 5, "world.weather.auto": true]
    let migrated = NativeAppSettings(storage: legacy)
    settingsCheck(migrated.snapshot.footView == 1 && migrated.snapshot.vehicleView == 5 && migrated.snapshot.regionalWeather,
                  "existing camera/weather preferences preserved")
    migrated.reset()
    settingsCheck(NativeAppSettings(storage: legacy).snapshot == NativeAppSettings.defaults, "reset prevents remigrating old views")

    let partial = SettingsMemory()
    partial.values[NativeAppSettings.storageKey] = Data("{\"frameRate\":120,\"invertY\":true,\"renderScale\":\"bad\",\"radioVolume\":0.3,\"unknownFutureField\":1}".utf8)
    let recovered = NativeAppSettings(storage: partial).snapshot
    settingsCheck(recovered.frameRate == 120 && recovered.invertY, "valid independent fields recovered")
    settingsCheck(recovered.radarSpan == 360, "defaults for a missing saved radar width")
    let previousRadar = SettingsMemory()
    previousRadar.values[NativeAppSettings.storageKey] = Data("{\"radarSpan\":400}".utf8)
    settingsCheck(NativeAppSettings(storage: previousRadar).snapshot.radarSpan == 400, "preserve saved pre-change radar width")
    settingsCheck(recovered.renderScale == 1 && recovered.footView == 2, "wrong types and missing fields use defaults")
    settingsCheck(recovered.aimSensitivity==1 && recovered.scopedSensitivity==1,"old documents preserve aiming response")
    let invalidAim=SettingsMemory()
    invalidAim.values[NativeAppSettings.storageKey]=Data("{\"aimSensitivity\":\"bad\",\"scopedSensitivity\":0.6,\"cameraSensitivity\":1.4}".utf8)
    let recoveredAim=NativeAppSettings(storage:invalidAim).snapshot
    settingsCheck(recoveredAim.aimSensitivity==1 && recoveredAim.scopedSensitivity==0.6 && recoveredAim.cameraSensitivity==1.4,"wrong aiming type does not discard independent settings")
    settingsClose(recovered.radioVolume, 0.3, "partial audio document retained")
    partial.values[NativeAppSettings.storageKey] = Data("corrupted".utf8)
    settingsCheck(NativeAppSettings(storage: partial).snapshot == NativeAppSettings.defaults, "corrupt document safe fallback")

    for number in [-Double.infinity, Double.infinity, .nan, -100, 0, 0.4, 0.75, 1, 2, 100] {
        var value = NativeAppSettings.defaults
        value.renderScale = number; value.cameraSensitivity = number; value.radarSpan = number
        value.aimSensitivity=number;value.scopedSensitivity=number
        value.controllerDeadzone=number
        value.masterVolume = number; value.effectsVolume = number; value.radioVolume = number
        store.replace(value)
        let valid = store.snapshot
        settingsCheck(valid.controllerDeadzone.isFinite && (0...0.4).contains(valid.controllerDeadzone),"finite bounded controller deadzone")
        settingsCheck(valid.renderScale.isFinite && (0.5...1).contains(valid.renderScale), "finite render scale")
        settingsCheck(valid.cameraSensitivity.isFinite && (0.25...3).contains(valid.cameraSensitivity), "finite sensitivity")
        settingsCheck(valid.aimSensitivity.isFinite && (0.25...3).contains(valid.aimSensitivity), "bounded aim sensitivity")
        settingsCheck(valid.scopedSensitivity.isFinite && (0.25...3).contains(valid.scopedSensitivity), "bounded scope sensitivity")
        settingsCheck(valid.radarSpan.isFinite && (200...1200).contains(valid.radarSpan), "bounded radar range")
        settingsCheck(valid.masterVolume.isFinite && (0...1).contains(valid.masterVolume), "bounded master")
        settingsCheck(valid.effectsVolume.isFinite && (0...1).contains(valid.effectsVolume), "bounded effects")
        settingsCheck(valid.radioVolume.isFinite && (0...1).contains(valid.radioVolume), "bounded radio")
        settingsCheck(NativeAppSettings(storage: memory).snapshot == valid, "validated values round-trip")
    }
    for integer in [Int.min, -1, 0, 1, 2, 3, 6, 30, 60, 120, Int.max] {
        var value = NativeAppSettings.defaults
        value.controllerPreset=integer
        value.frameRate = integer; value.footView = integer; value.vehicleView = integer
        store.replace(value)
        settingsCheck(store.snapshot.controllerPreset==(integer==1 ? 1:0),"Invalid saved preset returns to usable Modern layout")
        settingsCheck((30...120).contains(store.snapshot.frameRate), "bounded requested FPS")
        settingsCheck((1...3).contains(store.snapshot.footView), "bounded foot view")
        settingsCheck((1...6).contains(store.snapshot.vehicleView), "bounded vehicle view")
    }
}

func verifySettingsSizingAndCamera() {
    for width in [320.0, 568, 844, 932, 1024, 1366] {
        for scale in [1.0, 2, 3] { for factor in [0.5, 0.75, 1] {
            var settings = NativeAppSettings.defaults; settings.renderScale = factor
            let size = settings.drawableSize(bounds: CGSize(width: width, height: 390), displayScale: scale)!
            settingsCheck(size.width == (width * scale * factor).rounded(), "real pixel width")
            settingsCheck(size.height == (390 * scale * factor).rounded(), "real pixel height")
            settingsCheck(settings.drawableSize(bounds: CGSize(width: width, height: 390), displayScale: scale) == size,
                          "repeated apply cannot compound resolution scale")
        } }
    }
    for invalid in [CGSize.zero, CGSize(width: -1, height: 390), CGSize(width: Double.nan, height: 390)] {
        settingsCheck(NativeAppSettings.defaults.drawableSize(bounds: invalid, displayScale: 3) == nil, "invalid viewport deferred")
    }
    for maximum in [0, 1, 24, 30, 60, 90, 120, 144, 240] {
        for requested in [30, 60, 90, 120] {
            var settings = NativeAppSettings.defaults; settings.frameRate = requested
            settingsCheck(settings.effectiveFrameRate(maximum: maximum) == min(max(1, maximum), requested), "hardware FPS cap")
        }
    }
    // Exercise the actual native camera, not a duplicate camera equation.
    for hz in [30, 60, 120] {
        for gain: Float in [0.25, 1, 2, 3] { for inverted in [false, true] {
            let camera = NativeGameCamera(persistViews: false)
            camera.setDirection(heading: 0, pitch: 0)
            for _ in 0..<hz { camera.lookAnalog(x: 0.1, y: 0.1, delta: 1 / Float(hz), sensitivity: gain, inverted: inverted) }
            let direction = inverted ? 1.0 : -1.0
            settingsCheck(camera.heading > 0, "sensitivity preserves horizontal direction")
            settingsCheck(Double(camera.pitch) * direction > 0, "invert Y reaches actual camera")
            let baseline = NativeGameCamera(persistViews: false)
            baseline.setDirection(heading: 0, pitch: 0)
            baseline.lookAnalog(x: 0.1, y: 0.1, delta: 1, sensitivity: gain, inverted: inverted)
            settingsClose(Double(camera.heading), Double(baseline.heading), "look remains frame-rate independent")
            settingsClose(Double(camera.pitch), Double(baseline.pitch), "vertical look remains frame-rate independent")
        } }
    }
}

func verifyAimingSensitivity() {
    func prepared(_ kind:Int,_ gain:Float)->NativeGameCamera {
        let camera=NativeGameCamera(persistViews:false)
        camera.setInstalledWorldProfile(true)
        camera.setLookSensitivity(aim:gain,scoped:gain)
        let weapon=kind==2 ? 34:22
        let input=NativeGameCamera.Foot(position:.zero,weapon:weapon,aiming:kind != 0,
                                       sight:camera.sightForWeapon(weapon))
        for _ in 0..<90 {_=camera.followFoot(input,delta:1/60)}
        camera.setDirection(heading:0,pitch:0)
        return camera
    }
    for kind in 0..<3 {
        for gain:Float in [0.25,0.6,1,2.4,3] {
            for hz in [15,30,60,120,144] {
                for source in 0..<3 {
                    let baseline=prepared(kind,1),custom=prepared(kind,gain)
                    let expected=kind==0 ? Float(1):gain
                    settingsClose(Double(custom.footLookSensitivity),Double(expected),"active camera selects correct preference")
                    settingsClose(Double(custom.footTurning),Double(baseline.footTurning),"preference preserves original FOV-dependent turning factor")
                    for _ in 0..<hz {
                        for camera in [baseline,custom] {
                            switch source {
                            case 0:camera.lookAnalog(x:0.02,y:0.01,delta:1/Float(hz))
                            case 1:camera.dragFootLook(viewportHeights:SIMD2(0.02,0.01)/Float(hz),sensitivity:1,inverted:false)
                            default:camera.lookTouch(x:0.2/Float(hz),y:0.1/Float(hz))
                            }
                        }
                    }
                    settingsClose(Double(custom.heading),Double(baseline.heading*expected),"aiming yaw gain across input cadence")
                    settingsClose(Double(custom.pitch),Double(baseline.pitch*expected),"aiming pitch gain across input cadence")
                }
            }
        }
    }
    let camera=prepared(2,1)
    camera.setLookSensitivity(aim:0.4,scoped:2)
    settingsClose(Double(camera.footLookSensitivity),2,"scope preference is independent of ordinary aim")
    _=camera.followFoot(.init(position:.zero,weapon:22,aiming:true),delta:0)
    settingsClose(Double(camera.footLookSensitivity),0.4,"scope-to-shoulder transition selects aim preference")
    _=camera.followFoot(.init(position:.zero,weapon:22,aiming:false),delta:0)
    settingsClose(Double(camera.footLookSensitivity),1,"aim release restores ordinary look immediately")
    _=camera.followFoot(.init(position:.zero,weapon:34,aiming:true,sight:camera.sightForWeapon(34)),delta:0)
    camera.setLookSensitivity(aim:.nan,scoped:.infinity)
    settingsClose(Double(camera.footLookSensitivity),1,"invalid direct preference recovers without poisoning camera")
    camera.setLookSensitivity(aim:0.4,scoped:2);camera.cancelLookInput()
    camera.resetFoot(heading:0,pitch:0)
    settingsClose(Double(camera.footLookSensitivity),1,"camera reset clears active aiming context")
    _=camera.followFoot(.init(position:.zero,weapon:34,aiming:true,sight:camera.sightForWeapon(34)),delta:0)
    settingsClose(Double(camera.footLookSensitivity),2,"camera reset retains user preference")
    camera.setLookSensitivity(aim:0.25,scoped:3)
    camera.beginVehicle()
    let baseline=NativeGameCamera(persistViews:false)
    baseline.setInstalledWorldProfile(true);baseline.beginVehicle()
    camera.setDirection(heading:0,pitch:0);baseline.setDirection(heading:0,pitch:0)
    camera.lookAnalog(x:0.02,y:0.01,delta:0.2,driving:true)
    baseline.lookAnalog(x:0.02,y:0.01,delta:0.2,driving:true)
    settingsClose(Double(camera.heading),Double(baseline.heading),"aiming preference cannot alter vehicle look")
}

@main enum NativeSettingsVerification {
    static func main() throws {
        try verifySettingsStore()
        verifySettingsSizingAndCamera()
        verifyAimingSensitivity()
        verifyNativeSettingsOwnerIntegration()
        print("native settings PASS: \(settingsChecks) checks")
    }
}
