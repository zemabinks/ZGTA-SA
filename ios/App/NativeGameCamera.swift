import Foundation
import simd

/// Keep boarding's third-person target outside the door while the original
/// rider root moves into the cabin. The anchor follows the actual vehicle;
/// it never changes the rider, physics feet, seat state or camera collision.
struct NativeBoardingCameraAnchor {
    let vehicleID:String,serial:UInt64
    private let local:SIMD3<Float>
    init?(feet:SIMD3<Float>,vehicle:simd_float4x4,vehicleID:String,serial:UInt64) {
        guard !vehicleID.isEmpty,(0..<3).allSatisfy({feet[$0].isFinite}),
              Self.valid(vehicle) else{return nil}
        let point=vehicle.inverse*SIMD4(feet,1)
        guard (0..<4).allSatisfy({point[$0].isFinite}),abs(point.w-1)<0.0001 else{return nil}
        self.vehicleID=vehicleID;self.serial=serial;local=SIMD3(point.x,point.y,point.z)
    }
    func position(vehicle:simd_float4x4,vehicleID:String,serial:UInt64)->SIMD3<Float>? {
        guard self.vehicleID==vehicleID,self.serial==serial,Self.valid(vehicle) else{return nil}
        let point=vehicle*SIMD4(local,1)
        guard (0..<4).allSatisfy({point[$0].isFinite}),abs(point.w-1)<0.0001 else{return nil}
        return SIMD3(point.x,point.y,point.z)
    }
    private static func valid(_ value:simd_float4x4)->Bool {
        let determinant=simd_determinant(value)
        return determinant.isFinite && abs(determinant)>0.000001 &&
            (0..<4).allSatisfy({c in (0..<4).allSatisfy{value[c][$0].isFinite}})
    }
}

/// Public client camera algorithms: main9737 on-foot follow, module98726 vehicle
/// cameras, and module62540 camera collision/FOV wrapper. Native GTA axes.
final class NativeGameCamera {
    struct Planes { let near: Float;let far: Float }
    struct Frame {
        let source: SIMD3<Float>
        let target: SIMD3<Float>
        let verticalFov: Float
        let heading: Float
        let pitch: Float
        let hidesPlayer: Bool
        let aimSource: SIMD3<Float>?
        var up = SIMD3<Float>(0, 0, 1)
        // Logical look preference, separate from automatic aircraft framing.
        // Carry it with the rendered frame through seat/teleport resets.
        var preferredFootPitch: Float? = nil
        // The render look point may be deliberately far along the view ray
        // to retain precision beside walls. Handoffs need the subject focus,
        // whose depth must not inherit that arbitrary projection distance.
        var focusDistance: Double? = nil
    }
    struct Foot {
        var position: SIMD3<Float>
        var actorHeading: Float = 0
        var weapon: Int = 0
        var aiming = false
        var crouching = false
        var holdingLedge = false
        var parachuting = false
        var deployedCanopy = false
        var sight: String?
        /// Committed horizontal motor speed in world units/second. Fixed-step
        /// poses may repeat between display frames or camera substeps; their
        /// render-time difference cannot establish whether the ped is moving.
        /// Nil retains the archived variable-step camera contract.
        var planarSpeed: Float?
    }
    struct Bounds {
        var maxX: Float
        var minY: Float
        var maxZ: Float
        var min: SIMD3<Float>?
        var max: SIMD3<Float>?
    }
    struct Vehicle {
        var kind = "car"
        var position: SIMD3<Float>
        var forward: SIMD3<Float>
        var right: SIMD3<Float>
        var up: SIMD3<Float>?
        /// The original camera consumes velocity/50 and angularVelocity/50.
        var moveSpeed = SIMD3<Float>.zero
        var turnSpeed = SIMD3<Float>.zero
        var wheels = 4
        var bounds: Bounds
        var heightAboveRoad: Float = 0
        /// Original model ped_frontseat frame in local GTA axes.
        var eye: SIMD3<Float>?
        var passenger = false
    }
    /// Optional passive diagnostics. This reports observed inputs and results;
    /// it does not apply controls, choose a view, or affect camera integration.
    struct VehicleObservation: Codable {
        let monotonicMilliseconds: Double
        let delta: Float
        let view: Int
        let viewName: String
        let lookOverride: String?
        let orbitPixels: [Double]
        let resetRequested: Bool
        let kind: String
        let subjectPosition, forward, right, moveSpeed, turnSpeed: [Float]
        let up: [Float]?
        let wheels: Int
        let boundsMaxX, boundsMinY, boundsMaxZ: Float
        let boundsMinimum, boundsMaximum: [Float]?
        let heightAboveRoad: Float
        let around, desiredEye, collisionResolvedEye, actualEye, target: [Float]
        let requestedDistance, collisionDistance: Float?
        let verticalFov: Float
    }
    var onVehicleObservation: ((VehicleObservation)->Void)?
    private struct VehicleTraceGeometry {
        let around, desired, resolved: SIMD3<Double>
        let requestedDistance, hit: Double?
    }
    private var vehicleTraceGeometry: VehicleTraceGeometry?
    struct Sight: Decodable { let first: Double; let least: Double; let most: Double }
    private struct Document: Decodable {
        let vehicleProfiles: [String:[Double]]
        let vehicleDistances: [String:[Double]]
        let vehicleAngles: [String:[Double]]
        let cinematic: [String:[Double]]
        let footDistances: [Double]
        let footSights: [String:Sight]
        let footWeaponFov: [[Double]]
        let weaponSights: [String:String]
    }
    enum Error: Swift.Error { case invalidTable }
    private let persistViews: Bool
    private var table: Document?
    private var usesInstalledWorldProfile = false
    // PC 1.0 US camera-init zoom offsets, also present in the owner browser
    // table. The foot solver adds two metres: near 1.45, middle 3.5, far 5.6.
    // https://github.com/gta-reversed/gta-reversed/blob/master/source/game_sa/Camera.cpp
    private static let installedFootDistances = [-0.55, 1.5, 3.6]
    private static let installedScope = Sight(first: 70, least: 15, most: 70)
    private static let installedAimFov = [30: 50.0, 31: 50.0, 33: 35.0]
    // PC 1.0 US follow settings. Zoom offsets are in metres relative to the hull.
    // The vehicle classes and the solver parameter order are documented in
    // https://github.com/erorcun/SACarCam/blob/master/SACarCam/SACarCam.cpp#L53-L71
    // and lines 319–325 of the same reference.
    private static let installedFollow: [String: (profile: [Double], distances: [Double], angles: [Double])] = [
        "car": ([1.3, 1, 0.4, 10, 15, 0.5, 1, 1, 0.85, 0.2, 0.075, 0.05, 0.8, 0.78539819, 1.5533431],
                [-1, 1, 6], [0.08, 0.07, 0.055]),
        "bike": ([1.1, 1, 0.1, 10, 11, 0.5, 1, 1, 0.85, 0.2, 0.075, 0.05, 0.75, 0.78539819, 1.5533431],
                 [-0.2, 1.4, 6], [0.08, 0.08, 0.05]),
        "boat": ([1.3, 1, 0.4, 10, 15, 0.5, 1, 0, 0.9, 0.05, 0.005, 0.05, 1, 0.34906587, 1.2217305],
                 [-2.41, 6.49, 15], [0.08, 0.08, 0.08]),
        "plane": ([1.1, 3.5, 0.2, 10, 25, 0.5, 1, 1, 0.75, 0.1, 0.005, 0.2, 1, 1.5533431, 1.5533431],
                  [0.05, 1.9, 15.9], [0.08, 0.08, 0.06]),
        "heli": ([1.1, 1, 0.2, 10, 15, 0.05, 0.05, 0, 0.9, 0.05, 0.01, 0.05, 1, 0.17453294, 1.2217305],
                 [-3.2, 0.65, 15.9], [0.15, 0.3, 0.15])
    ]
    // Standalone fly-by placement uses the multiplayer presentation distances.
    private static let groundFlyby = [24.0, 7.0, 1.6, 42.0]
    private static let airFlyby = [90.0, 30.0, 12.0, 150.0]
    private var footDistances: [Double]? {
        table?.footDistances ?? (usesInstalledWorldProfile ? Self.installedFootDistances : nil)
    }
    private var request: NativeResourceTask?
    private var requestToken = UUID()
    var trace: ((SIMD3<Float>,SIMD3<Float>,Float) -> Float?)?
    /// Optional native safety envelope after the archived centre-line solve.
    /// Return swept-ball centre travel, not surface distance or padded reach.
    var volumeTrace: ((SIMD3<Float>,SIMD3<Float>,Float,Float) -> Float?)?
    var viewportAspect: Float = 4/3
    /// Streaming boundaries are not solid surfaces. They may be closer than
    /// the original solid-wall minimum and must never be crossed by that clamp.
    var unavailableDistance: ((SIMD3<Float>,SIMD3<Float>,Float) -> Float?)?
    private(set) var heading: Float = 0
    private(set) var radarHeading: Float = 0
    private(set) var pitch: Float = -0.15
    private(set) var footZoom = 2
    private(set) var vehicleView = 2
    private var nearPlane: Float = 2,farPlane: Float = 60000
    private var currentVerticalFov: Double = 45
    private var lastSource = SIMD3<Double>.zero
    /// Intent for this followFoot call, before collision compresses the eye.
    /// It is never a placement or a collision result, and is cleared per call.
    private var footReverseReference:(eye:SIMD3<Double>,compressed:Bool)?
    private var vehicleEntryView:(seed:Frame,base:Frame?,elapsed:Double)?
    private struct FootExitView {
        let seed:Frame,heading:Float,pitch:Float,bike:Bool
        var base:Frame?,elapsed:Double=0
    }
    private var footExitView:FootExitView?
    private var shakeGain: Double = 0,shakeSince: Double = 0
    private var footDistance: Double = 1.5
    private var footAim = false,oldFootAim = false
    private var footNeedsReset = false
    private var aimShare: Double = 0,aimStart: Double = 0,aimClock: Double = 0,targetFov: Double = 70
    private var crouchDrop: Double = 0,aimDrop: Double = 0
    /// The same smoothed drop owns the missing-hand hip-fire fallback.
    var footShotCrouchDrop:Double {crouchDrop}
    private var ledgeClock: Double = 0
    private var canopyFraming: Double = 0
    private var feetAnchor = SIMD3<Double>.zero,previousFeet = SIMD3<Double>.zero
    private var chaseSource = SIMD3<Double>.zero,chaseBack = SIMD3<Double>.zero
    private var chase = false,previousDistance: Double = 0
    private var footAimSource: SIMD3<Double>?
    private var sight: String?
    private var sightTarget: [String:Double] = [:],sightFov: [String:Double] = [:]
    private var sightVelocity: Double = 0,sightClock: Double = 0
    private var carKind = "car",carZoom = 2
    private var carDistance: Double = 1
    private var carElevation: Double = 0,carAzimuth: Double = 0
    private var carPitchVelocity: Double = 0,carYawVelocity: Double = 0,carFov: Double = 70
    private var oldElevation: Double = -9999,oldAzimuth: Double = -9999,manualHold: Double = 0
    private var carReset = true,carLookReset = false
    private var carFarSource = SIMD3<Double>.zero,carOldSource = SIMD3<Double>.zero
    private var carLook = SIMD2<Double>.zero
    private var vehicleFootPitch: Float?
    private var cockpitYaw: Double = 0,cockpitPitch: Double = 0,cockpitHold: Double = 0
    private var cinematicSource: SIMD3<Double>?
    private var cinematicSide = 0
    var isLoaded: Bool { table != nil }
    var hasFootProfile: Bool { isLoaded || usesInstalledWorldProfile }
    var footTurning: Float { Float(sight.flatMap { sightFov[$0] }.map { $0/80 } ?? ((70+(targetFov-70)*aimShare)/70)) }
    private var aimSensitivity: Float = 1, scopedSensitivity: Float = 1
    // The active camera owns this context. A held target key during swimming,
    // vehicle use or another incompatible task cannot select an aiming gain.
    var footLookSensitivity: Float { sight != nil ? scopedSensitivity : footAim ? aimSensitivity : 1 }
    func setLookSensitivity(aim: Float, scoped: Float) {
        func bounded(_ value: Float) -> Float { value.isFinite ? min(3, max(0.25, value)) : 1 }
        aimSensitivity = bounded(aim); scopedSensitivity = bounded(scoped)
    }
    var vehicleViewName: String { ["near","middle","far","eye","bumper","cinematic"][vehicleView-1] }
    init(persistViews: Bool = true) {
        self.persistViews = persistViews
        if persistViews {
            let foot = UserDefaults.standard.integer(forKey: "world.view.foot"),car = UserDefaults.standard.integer(forKey: "world.view.car")
            footZoom = (1...3).contains(foot) ? foot : 2
            vehicleView = (1...6).contains(car) ? car : 2;carZoom = min(vehicleView,3)
        }
    }
    convenience init(data: Data) throws { self.init(persistViews: false);try install(data) }
    deinit { request?.cancel() }
    func load(server: ServerAddress,completion: (() -> Void)? = nil) {
        let token = UUID(); requestToken = token
        request?.cancel()
        request = NativeResourceTransport.dataTask(with: server.path("game/native/camera.json")) { [weak self] data,response,_ in
            guard let data,(response as? HTTPURLResponse)?.statusCode == 200 else { return }
            // A completed transport callback can already have queued this
            // block when cancel() runs. Only the latest invocation may publish,
            // including retries at the same origin. Clear before notification
            // so a reentrant completion can retain its own newer request.
            DispatchQueue.main.async {
                guard let self,self.requestToken == token,(try? self.install(data)) != nil else { return }
                self.request = nil;completion?()
            }
        };request?.resume()
    }
    private func install(_ data: Data) throws {
        let value = try JSONDecoder().decode(Document.self,from: data)
        let required = Set(["car","bike","heli","plane"])
        let keys = Set(value.vehicleProfiles.keys)
        guard required.isSubset(of: keys), keys.allSatisfy({ key in
            value.vehicleProfiles[key]?.count == 15 && value.vehicleDistances[key]?.count == 3 && value.vehicleAngles[key]?.count == 3
        }),value.footDistances.count == 3,["scope","camera","rocket"].allSatisfy({ value.footSights[$0] != nil }),
              value.cinematic["ground"]?.count == 4,value.cinematic["air"]?.count == 4,
              value.footWeaponFov.allSatisfy({ $0.count == 2 }),
              (Array(value.vehicleProfiles.values).flatMap{$0}+Array(value.vehicleDistances.values).flatMap{$0}+Array(value.vehicleAngles.values).flatMap{$0}+value.footDistances).allSatisfy(\.isFinite) else { throw Error.invalidTable }
        if !keys.contains(carKind) { carKind = "car"; beginVehicle() }
        table = value;footDistance = value.footDistances[footZoom-1];carDistance = value.vehicleDistances[carKind]![carZoom-1]
        sightTarget = value.footSights.mapValues(\.first);sightFov = sightTarget
    }
    /// Main-loop projection for active on-foot/driving gameplay. The original
    /// camera also retains a one-metre far-plane update deadband.
    func projection(air: Float,farClip: Float) -> Planes {
        let near: Float = 0.15,far: Float = air >= 1 ? farClip : 25000
        if abs(near-nearPlane) > 0.15*nearPlane || abs(far-farPlane) > 1 { nearPlane = near;farPlane = far }
        return Planes(near: nearPlane,far: farPlane)
    }
    func sightForWeapon(_ weapon: Int) -> String? {
        if let table { return table.weaponSights[String(weapon)] }
        return usesInstalledWorldProfile && weapon == 34 ? "scope" : nil
    }
    private func sightProfile(_ name: String) -> Sight? {
        if let table { return table.footSights[name] }
        return usesInstalledWorldProfile && name == "scope" ? Self.installedScope : nil
    }
    private func aimFov(_ weapon: Int) -> Double {
        if let table { return table.footWeaponFov.first { Int($0[0]) == weapon }?[1] ?? 70 }
        return usesInstalledWorldProfile ? Self.installedAimFov[weapon] ?? 70 : 70
    }
    func setInstalledWorldProfile(_ enabled: Bool) {
        guard enabled != usesInstalledWorldProfile else { return }
        usesInstalledWorldProfile = enabled
        if enabled && table == nil {
            carKind = "car"
            carDistance = Self.installedFollow["car"]!.distances[carZoom - 1]
        }
        resetFoot(heading: heading, pitch: pitch)
        beginVehicle()
    }
    func setDirection(heading: Float,pitch: Float) {
        guard heading.isFinite, pitch.isFinite else { return }
        self.heading = heading;self.pitch = pitch
    }
    /// Clear queued deltas when an input source disappears. This deliberately
    /// preserves the current view and the player's chosen zoom.
    func cancelLookInput() { carLook = .zero }
    /// A mode/teleport boundary must not reuse an old foot chase/aim anchor.
    func resetFoot(heading: Float, pitch: Float) {
        vehicleEntryView=nil;footExitView=nil
        vehicleFootPitch=nil
        setDirection(heading: heading, pitch: max(-1.4835299, min(.pi / 4, pitch)))
        footNeedsReset = true; chase = false; previousDistance = 0; ledgeClock = 0
        canopyFraming = 0
        footAim = false; oldFootAim = false; aimShare = 0; aimStart = 0; aimClock = 0
        crouchDrop = 0; aimDrop = 0; footAimSource = nil; sight = nil; sightVelocity = 0; sightClock = 0
        if let footDistances { footDistance = footDistances[footZoom - 1] }
        cancelLookInput()
    }
    /// Keep the direction currently on screen on vehicle exit. Angles differing
    /// by a whole turn represent the same view; choose the nearest equivalent.
    @discardableResult func resumeFoot(from frame: Frame?, fallbackHeading: Float, fallbackPitch: Float, transition:Bool=false, bike:Bool=false) -> SIMD2<Float> {
        let reference = fallbackHeading.isFinite ? fallbackHeading : 0
        let wanted = frame?.heading ?? reference
        let target = wanted.isFinite ? reference + Self.shortestAngle(wanted - reference) : reference
        let preferred=frame?.preferredFootPitch
        let exitPitch=transition && preferred?.isFinite == true ? preferred:nil
        resetFoot(heading: target, pitch: exitPitch ?? frame?.pitch ?? fallbackPitch)
        if transition,let frame,Self.finite(frame.source),Self.finite(frame.target),Self.finite(frame.up),
           frame.verticalFov.isFinite,frame.verticalFov>1,frame.verticalFov<179,
           simd_distance(frame.source,frame.target)>0.001 {
            footExitView = .init(seed:frame,heading:heading,pitch:pitch,bike:bike)
        }
        return SIMD2(heading, pitch)
    }
    static func shortestAngle(_ angle: Float) -> Float {
        guard angle.isFinite else { return 0 }
        return Float(atan2(sin(Double(angle)), cos(Double(angle))))
    }
    func cycleFootZoom() { setFootZoom(footZoom%3+1) }
    func setFootZoom(_ value: Int) { footZoom = max(1,min(3,value));if persistViews { UserDefaults.standard.set(footZoom,forKey: "world.view.foot") } }
    func cycleVehicleView() { setVehicleView(vehicleView%6+1) }
    func setVehicleView(_ value: Int) {
        let view = max(1, min(6, value))
        guard view != vehicleView else { return }
        vehicleEntryView=nil
        if table == nil, usesInstalledWorldProfile, Self.isAirOrWater(carKind),
           vehicleView > 3, view <= 3 {
            // Body-mounted and fly-by views can leave chase history at the old position.
            beginVehicle()
            if let follow = Self.installedFollow[carKind] { carDistance = follow.distances[view - 1] }
        } else { resetCockpit() }
        vehicleView = view
        if view <= 3 { carZoom = view }
        if persistViews { UserDefaults.standard.set(view, forKey: "world.view.car") }
    }
    func setVehicleKind(_ value: String) {
        guard let table else { return };let kind = table.vehicleProfiles[value] != nil ? value : "car"
        if kind != carKind {carKind = kind;carDistance = table.vehicleDistances[kind]![carZoom-1]}
    }
    func resetVehicle() { carReset = true; resetCockpit() }
    /// Entering a different vehicle is a lifecycle boundary, beyond the public
    /// camera helper's reset flag. Old manual deltas must not affect the new car.
    func beginVehicle(from view:Frame?=nil) {
        footExitView=nil
        vehicleFootPitch=pitch
        let currentLook=carLook
        carReset = true; carLookReset = false; manualHold = 0; carLook = .zero
        carYawVelocity = 0; carPitchVelocity = 0; oldElevation = -9999; oldAzimuth = -9999
        resetCockpit()
        vehicleEntryView=view.flatMap{frame in
            guard vehicleView<=3,!frame.hidesPlayer,Self.finite(frame.source),Self.finite(frame.target),
                  frame.verticalFov.isFinite,frame.verticalFov>1,frame.verticalFov<179,
                  simd_distance(frame.source,frame.target)>0.001 else{return nil}
            return (frame,nil,0)
        }
        if vehicleEntryView != nil {carLook=currentLook}
    }
    private func resetCockpit() { cockpitYaw = 0;cockpitPitch = 0;cockpitHold = 0;cinematicSource = nil }
    /// Browser pointer deltas are CSS pixels; positive y moves the view down.
    func lookPixels(x: Float,y: Float,driving: Bool = false) {
        guard x.isFinite, y.isFinite else { return }
        if driving { carLook += SIMD2(Double(x),Double(y));return }
        heading += x*0.0022
        adjustFootPitch(by: -y*0.0022)
    }
    private func adjustFootPitch(by delta: Float) {
        let lower: Float = sight != nil ? -1.55 : footAim ? -1.5533431 : -1.4835299
        let upper: Float = sight != nil ? 1.55 : .pi/4
        pitch = max(lower,min(upper,pitch+delta))
    }
    func dragFootLook(viewportHeights: SIMD2<Float>, sensitivity: Float, inverted: Bool) {
        guard viewportHeights.x.isFinite, viewportHeights.y.isFinite, sensitivity.isFinite, sensitivity >= 0 else { return }
        let gain = sensitivity * footTurning * footLookSensitivity
        // A 6%-width right drag rotated the reference compass about 41° on iPhone 12 Pro.
        heading += viewportHeights.x * 5.5 * gain
        let tilt = viewportHeights.y * (2 * .pi) * gain
        adjustFootPitch(by: inverted ? tilt : -tilt)
    }
    func lookTouch(x: Float,y: Float,driving: Bool = false,sensitivity: Float = 1,aimSensitivity: Float = 1,inverted: Bool = false) {
        guard sensitivity.isFinite, aimSensitivity.isFinite, sensitivity >= 0, aimSensitivity >= 0 else { return }
        let scale = sensitivity*(driving ? 1.5 : 2.3)*(driving ? 1 : footTurning*footLookSensitivity*(footAim || sight != nil ? aimSensitivity : 1))
        lookPixels(x: x*scale,y: y*scale*(inverted ? -1 : 1),driving: driving)
    }
    func lookAnalog(x: Float,y: Float,delta: Float,driving: Bool = false,sensitivity: Float = 1,inverted: Bool = false) {
        guard x.isFinite, y.isFinite, delta.isFinite, delta > 0, sensitivity.isFinite, sensitivity >= 0 else { return }
        let scale = 3.2*sensitivity*(0.3+0.7*hypot(x,y))*(driving ? 1 : footTurning*footLookSensitivity*(footAim || sight != nil ? 0.5 : 1))*delta/0.0022
        lookPixels(x: x*scale,y: y*scale*0.6*(inverted ? -1 : 1),driving: driving)
    }
    func supportsSightZoom(weapon:Int)->Bool {
        guard let name=sightForWeapon(weapon),let config=sightProfile(name) else{return false}
        return config.least<config.most
    }
    func canZoomSight(weapon:Int)->Bool {sight != nil && sight==sightForWeapon(weapon) && supportsSightZoom(weapon:weapon)}
    func zoomSight(_ delta: Float) {
        guard delta.isFinite,delta != 0,let sight,let config = sightProfile(sight) else { return }
        let factor = abs(delta) > 1 ? 1.084 : pow(1.0255,0.07*50)
        sightTarget[sight] = Self.clamp((sightTarget[sight] ?? config.first)*(delta < 0 ? 1/factor : factor),config.least,config.most)
    }
    /// Integrate the existing zoom response in elapsed gameplay time. A held
    /// button must not zoom faster on a high-refresh display. This retains the
    /// archived response rate; exact PC-retail timing still needs comparison.
    func advanceSightZoom(direction:Float,delta:Float) {
        guard direction.isFinite,delta.isFinite,delta>0,delta<=0.5,
              direction != 0,let sight,let config=sightProfile(sight) else{return}
        let exponent=Double(min(1,max(-1,direction)))*Double(delta)*50
        sightTarget[sight]=Self.clamp((sightTarget[sight] ?? config.first)*pow(1.0255,exponent),config.least,config.most)
    }

    /// Main9737's held look-behind is a render-time override after normal
    /// follow, restored before the next update. Keep chase/aim and input yaw
    /// advancing normally; never feed the returned reverse heading into them.
    func followFoot(_ input: Foot,delta: Float,look: String? = nil) -> Frame? {
        footReverseReference=nil
        guard delta.isFinite,delta>=0,Self.finite(input.position) else{return nil}
        // A held glance is drawn after normal follow. Keep the exit clock running
        // so releasing the control returns to the current point in the handoff.
        if input.aiming {footExitView=nil}
        if var exit=footExitView,exit.base==nil {
            // Establish the new mode without absorbing the first post-exit
            // look input into the offset that is going to be retired.
            let direction=SIMD2(heading,pitch)
            setDirection(heading:exit.heading,pitch:exit.pitch)
            exit.base=processFoot(input,delta:0)
            setDirection(heading:direction.x,pitch:direction.y)
            footExitView=exit
        }
        guard let followed=processFoot(input,delta:delta) else{return nil}
        let normal=footExitFrame(followed,input:input,delta:delta)
        radarHeading = normal.heading
        guard look == "behind",!input.aiming else{return normal}
        let focus=Self.double(input.position)+SIMD3(0,0,1.4)
        var direction=focus-lastSource;direction.z=0
        let separation=simd_length(direction),compressed=separation<=0.05 || footReverseReference?.compressed==true
        var height=lastSource.z
        let distance:Double
        if compressed {
            // A fully clipped ordinary eye cannot supply the reverse offset.
            // Use this call's preferred eye, preserving current zoom, chase,
            // stance and look input without placing an eye beyond the query.
            guard let reference=footReverseReference?.eye else{return normal}
            direction=focus-reference;direction.z=0;distance=simd_length(direction)
            guard distance>0.05 else{return normal}
            direction /= distance;height=reference.z
        }else{direction /= separation;distance=separation}
        let hit=collision(focus,direction,distance)
        let contact=hit.flatMap{$0.isFinite && $0>=0 && $0<=distance ? $0:nil}
        // The archived solid-wall minimum is .6m. Missing streamed geometry
        // remains a boundary and may shorten that minimum, as in normal follow.
        let preferred=max(0.6,(contact ?? distance)-0.3)
        let reach=availableReach(focus,direction,preferred,padding:0.3)
        var intended=focus+direction*preferred;intended.z=height
        var source=focus+direction*reach
        source.z=compressed ? focus.z+(height-focus.z)*reach/preferred:height
        source=clearCameraVolume(from:focus,to:source,verticalFov:normal.verticalFov)
        let displaySource=Self.float(source)
        let flatDelta=SIMD2(displaySource.x-Float(focus.x),displaySource.y-Float(focus.y))
        // Keep reverse view ownership when the bounded eye has no horizontal
        // offset, including Float rounding at streamed geometry boundaries.
        let target=simd_length_squared(flatDelta)==0 || Self.hasCompressedEyeOffset(source,around:focus)
            ? source+Self.normalized(focus-intended)*10:focus
        let displayTarget=Self.float(target)
        guard Self.finite(displaySource),Self.finite(displayTarget),
              simd_length_squared(displayTarget-displaySource)>0 else{return normal}
        let facing=Self.normalized(target-source)
        // Do not call frame(): lastSource belongs to normal follow, just as the
        // original wrapper restores its saved camera after drawing this view.
        return Frame(source:displaySource,target:displayTarget,verticalFov:normal.verticalFov,
            heading:Float(atan2(facing.x,facing.y)),pitch:Float(asin(Self.clamp(facing.z,-1,1))),
            hidesPlayer:normal.hidesPlayer,aimSource:normal.aimSource)
    }

    /// SA's reconstructed StartTransition preserves source/target/up/FOV,
    /// with a 1350ms exterior exit (800ms from bikes) and a separate 600ms
    /// target transition. This independently implemented offset transport
    /// keeps live foot movement/look responsive. Two stationary PC car exits
    /// confirm the cosine phases. Moving exits and bike timing need separate comparison.
    private func footExitFrame(_ live:Frame,input:Foot,delta:Float)->Frame {
        guard var exit=footExitView,let base=exit.base else{return live}
        let duration=exit.bike ? 0.8:1.35,hold=exit.bike ? 0.02:0.25
        exit.elapsed+=Double(delta)
        let age=exit.elapsed
        guard age<duration else{footExitView=nil;return live}
        footExitView=exit
        func remaining(_ time:Double,_ delay:Double,_ span:Double)->Float {
            let t=Self.clamp((time/span-delay)/(1-delay),0,1)
            return Float(0.5+0.5*cos(.pi*t))
        }
        let sourceShare=remaining(age,hold,duration),targetShare=remaining(age,0,0.6)
        let yaw=simd_quatf(angle:-(heading-exit.heading),axis:SIMD3(0,0,1))
        let right=SIMD3<Float>(cos(exit.heading),-sin(exit.heading),0)
        let rotation=yaw*simd_quatf(angle:pitch-exit.pitch,axis:right)
        let intended=live.source+rotation.act(exit.seed.source-base.source)*sourceShare
        let target=Self.focusPoint(live)+Self.double(rotation.act(Self.float(Self.focusPoint(exit.seed)-Self.focusPoint(base))))*Double(targetShare)
        let fov=live.verticalFov+(exit.seed.verticalFov-base.verticalFov)*sourceShare
        let focus=Self.double(input.position)+SIMD3(0,0,1.6)
        // Changing ownership also changes the collision exclusion set. Keep
        // collision/streaming safety even if the departing hull blocks the eye.
        var bounded=Self.double(intended)
        let offset=bounded-focus,distance=simd_length(offset)
        if distance>0.0001 {
            let direction=offset/distance
            let hit=collision(focus,direction,distance+0.25)
            let contact=hit.flatMap{$0.isFinite && $0>=0 && $0<=distance+0.25 ? $0:nil}
            let reach=availableReach(focus,direction,contact.map{min(distance,max(0,$0-0.25))} ?? distance,padding:0.25)
            bounded=focus+direction*reach
        }
        let source=clearCameraVolume(from:focus,to:bounded,verticalFov:fov)
        guard target.x.isFinite,target.y.isFinite,target.z.isFinite,simd_distance(source,target)>0.001 else{footExitView=nil;return live}
        var result=frame(source:source,target:target,fov:Double(fov),aimSource:live.aimSource.map(Self.double))
        if usesInstalledWorldProfile {result=Self.renderDepth(result,from:exit.seed,focus:target)}
        let up=live.up+(exit.seed.up-base.up)*sourceShare
        if Self.finite(up),simd_length_squared(up)>0.0001 {result.up=simd_normalize(up)}
        return result
    }

    private func processFoot(_ input: Foot,delta: Float) -> Frame? {
        guard let footDistances, delta.isFinite, delta >= 0, Self.finite(input.position), input.actorHeading.isFinite else { return nil }
        let dt = footNeedsReset ? 0 : Double(delta), feet = Self.double(input.position), speed = 50 * dt
        footNeedsReset = false
        let profile = input.aiming ? input.sight.flatMap { sightProfile($0) } : nil
        let nextSight = profile == nil ? nil : input.sight
        footAim = input.aiming && nextSight == nil
        if nextSight != sight {
            sight = nextSight
            if let sight,let config = profile { sightTarget[sight] = config.first;sightFov[sight] = config.first;sightVelocity = 0;sightClock = 0 }
        }
        ledgeClock = input.holdingLedge ? 0.6 : max(0,ledgeClock-dt)
        feetAnchor = ledgeClock > 0 && dt > 0 ? feetAnchor+(feet-feetAnchor)*min(1,9*dt) : feet
        let moving = input.planarSpeed.flatMap { value -> Bool? in
            value.isFinite && value >= 0 ? value > 0.05 : nil
        } ?? (dt > 0 && simd_length_squared(previousFeet-feet) > pow(0.05*dt,2))
        previousFeet = feet
        let drop: Double = input.crouching ? (moving ? 0.2 : 0.7) : 0,aimCrouch: Double = input.crouching ? 0.35 : 0
        if footAim != oldFootAim || dt <= 0 {
            oldFootAim = footAim;if !footAim { footAimSource = nil };aimStart = aimShare;aimClock = 0;crouchDrop = drop;aimDrop = aimCrouch
            if footAim { targetFov = input.weapon == 33 ? 70 : aimFov(input.weapon) }
        }
        aimClock += dt
        aimShare = footAim ? aimStart+(1-aimStart)*(0.5-0.5*cos(Double.pi*min(1,aimClock/0.4))) : aimStart*(0.5+0.5*cos(Double.pi*Self.clamp((aimClock/0.35-0.1)/0.9,0,1)))
        if footAim {
            let desired = aimFov(input.weapon)
            targetFov = targetFov > desired ? max(desired,targetFov-speed) : min(desired,targetFov+speed)
            aimDrop += (aimCrouch-aimDrop)*min(1,0.13*speed)
        } else { crouchDrop += (drop-crouchDrop)*min(1,0.1*speed) }
        if let sight {
            sightClock = min(sightClock+50*dt,10)
            while sightClock >= 1 {
                sightClock -= 1
                let difference = (sightTarget[sight] ?? 70)-(sightFov[sight] ?? 70),target = 0.5*difference
                if abs(difference) <= 0.5 { sightVelocity = 0;continue }
                sightVelocity += (target-sightVelocity)*0.25
                if target < 0 && target > sightVelocity || target > 0 && target < sightVelocity { sightVelocity = target }
                sightFov[sight,default: 70] += sightVelocity
            }
        }
        let fov = Self.verticalFov(sight.flatMap{sightFov[$0]} ?? (aimShare > 0 ? 70+(targetFov-70)*aimShare : 70))
        let forward = SIMD3<Double>(sin(Double(heading))*cos(Double(pitch)),cos(Double(heading))*cos(Double(pitch)),sin(Double(pitch)))
        if sight != nil {
            let source = feetAnchor+SIMD3(0,0,1.62-crouchDrop)
            return frame(source: source,target: source+forward*10,fov: fov,hidesPlayer: true)
        }
        let canopyTarget: Double = usesInstalledWorldProfile && input.deployedCanopy ? 1 : 0
        let transition = 1 - exp(-dt / 0.55)
        canopyFraming += (canopyTarget - canopyFraming) * transition
        var focus = feetAnchor + SIMD3(0, 0, 1.6 + 2.4 * canopyFraming)
        let back = -forward,wanted = footDistances[footZoom-1],rate = 6*dt
        footDistance = footDistance < wanted ? min(wanted,footDistance+rate) : max(wanted,footDistance-rate)
        let distance = footDistance + (footZoom == 3 && input.parachuting ? 4 : 2) + 4.8 * canopyFraming
        var follow = distance
        if aimShare > 0 || dt <= 0 || chase && simd_length_squared(focus-chaseSource) > 100 { chase = false }
        var flat = SIMD3(forward.x,forward.y,0)
        if simd_length_squared(flat) < 1e-6 { chase = false } else { flat = simd_normalize(flat) }
        var elevation: Double = 0
        if chase {
            let separation = simd_distance(focus,chaseSource)
            if separation < distance && distance > 2 { follow = max(distance > previousDistance ? distance : 2,separation) }
            let direction = Self.normalized(focus-chaseBack)
            elevation = Self.clamp(asin(Self.clamp(direction.z,-1,1)),-1.4835299,Double.pi/4)
        }
        previousDistance = distance
        let chasing = flat*cos(elevation)+SIMD3(0,0,sin(elevation))
        chaseSource = focus-chasing*follow;chaseBack = focus-chasing*max(follow,4)
        chase = aimShare <= 0 && dt > 0 && simd_length_squared(flat) > 0.5
        focus.z -= crouchDrop
        var reach = follow
        if aimShare > 0 || footAim {
            let zoom = Self.clamp((70-targetFov)/20,0,1),narrow = Self.clamp((70-targetFov)/35,0,1)
            let right = Self.normalized(SIMD3(forward.y,-forward.x,0))
            let facing = Self.clamp(cos(Double(heading-input.actorHeading)),0,1)
            let shoulder = (0.2+0.1*narrow)*(1-acos(facing)/(Double.pi/2))
            var aimPoint = feetAnchor+SIMD3(0,0,1.5+0.1*zoom-aimDrop)
            let hit = collision(aimPoint,right,shoulder+0.25)
            aimPoint += right*min(shoulder,hit.map{max(0,$0-0.25)} ?? shoulder)
            let aimedDistance = 1+1.6*cos(asin(Self.clamp(back.z,-1,1)))
            if footAim {
                let aimHit = collision(aimPoint,back,aimedDistance+0.25)
                let actual = aimHit.map{max(0.4,$0-0.25)} ?? aimedDistance
                footAimSource = clearCameraVolume(from:aimPoint,to:aimPoint+back*availableReach(aimPoint,back,actual,padding:0.25),verticalFov:Float(fov))
            }
            focus += (aimPoint-focus)*aimShare
            reach = follow+(aimedDistance-follow)*aimShare
        }
        let hit = collision(focus,back,reach+0.25)
        let actual = availableReach(focus,back,hit.map {max(0.4,$0-0.25)} ?? reach,padding:0.25)
        let source = clearCameraVolume(from:focus,to:focus+back*actual,verticalFov:Float(fov))
        // Aim release can offset this focus from the reverse-view pivot.
        // Detect compression against the actual query origin, not that pivot.
        footReverseReference=(focus+back*reach,Self.horizontal(source-focus)<=0.05)
        var result=frame(source: source,target: source+forward*10,fov: fov,hidesPlayer: false,aimSource: footAimSource)
        if usesInstalledWorldProfile,!Self.hasCompressedEyeOffset(source,around:focus) {
            result.focusDistance=simd_distance(source,focus)
        }
        return result
    }

    /// Circumscribe the actual near-plane corners about the eye. This is a
    /// native projection safety bound, not an asserted retail cone parameter.
    static func volumeRadius(verticalFov:Float,aspect:Float,near:Float=0.15)->Float? {
        guard verticalFov.isFinite,verticalFov>0,verticalFov<180,
              aspect.isFinite,aspect>0,near.isFinite,near>0 else{return nil}
        let height=tan(Double(verticalFov)*Double.pi/360)*Double(near)
        let radius=sqrt(Double(near)*Double(near)+height*height*(1+Double(aspect)*Double(aspect)))
        guard radius.isFinite,radius<=Double(Float.greatestFiniteMagnitude) else{return nil}
        return Float(radius)
    }
    private func clearCameraVolume(from origin:SIMD3<Double>,to source:SIMD3<Double>,verticalFov:Float)->SIMD3<Double> {
        guard let volumeTrace,let radius=Self.volumeRadius(verticalFov:verticalFov,aspect:viewportAspect)else{return source}
        let offset=source-origin,distance=simd_length(offset)
        guard distance.isFinite,distance>0.0001 else{return source}
        let direction=offset/distance,requested=Float(distance)
        guard requested.isFinite,
              let hit=volumeTrace(Self.float(origin),Self.float(direction),requested,radius),
              hit.isFinite,hit>=0,hit<=requested else{return source}
        // The shape query already includes radius. Reusing the centre-ray
        // .25m padding here would subtract the same clearance twice.
        // Validate against the Float query contract, then clamp back to the
        // Double segment: an endpoint rounded up must not discard a real hit.
        return origin+direction*max(0,min(distance,Double(hit))-0.005)
    }

    /// Exact blast/collision camera shake envelope from the vehicle wrapper.
    func cancelShake() {shakeGain=0;shakeSince=0}
    func shake(at point: SIMD3<Float>,strength: Float,nowMilliseconds: Double = ProcessInfo.processInfo.systemUptime*1000) {
        let remaining = shakeGain*exp(-2.5*(nowMilliseconds-shakeSince)/1000)
        shakeGain = max(remaining,Double(strength)*max(0,1-simd_distance(lastSource,Self.double(point))/100))
        shakeSince = nowMilliseconds
    }
    func followVehicle(_ input: Vehicle,delta: Float,look: String? = nil,
                       nowMilliseconds: Double = ProcessInfo.processInfo.systemUptime*1000,
                       random: () -> Double = { Double.random(in: 0..<1) }) -> Frame? {
        let observer=onVehicleObservation,orbit=carLook,reset=carReset || carLookReset
        vehicleTraceGeometry=nil
        guard delta.isFinite,delta>=0 else{return nil}
        if var entry=vehicleEntryView,entry.base==nil {
            // Establish the new follow-camera origin without consuming this
            // frame's pointer delta or discrete glance. Otherwise current
            // input becomes part of the offset and disappears at the boundary.
            let queued=carLook;carLook = .zero
            guard let baseline=processVehicle(input,delta:0,look:nil) else{carLook=queued;return nil}
            entry.base=baseline;vehicleEntryView=entry;carLook=queued
        }
        guard let followed = processVehicle(input,delta: delta,look: look) else { return nil }
        let frame=vehicleEntryFrame(followed,delta:delta,originalCar:usesInstalledWorldProfile && input.kind=="car")
        var actual=frame
        let amplitude = shakeGain > 0 ? shakeGain*exp(-2.5*(nowMilliseconds-shakeSince)/1000) : 0
        if amplitude > 0.002 {
            let x = random()-0.5,z = random()-0.5,y = -(random()-0.5)
            let source = Self.double(frame.source)+SIMD3(x,y,z)*amplitude
            lastSource = source
            let target=Self.focusPoint(frame),direction = Self.normalized(target-source)
            actual = Frame(source: Self.float(source),target:Self.float(target),verticalFov: frame.verticalFov,
                heading: Float(atan2(direction.x,direction.y)),pitch: Float(asin(Self.clamp(direction.z,-1,1))),
                hidesPlayer: frame.hidesPlayer,aimSource: frame.aimSource,up: frame.up)
            if frame.focusDistance != nil {actual=Self.renderDepth(actual,from:frame,focus:target)}
        } else {shakeGain = 0}
        // Clear the eye that will actually be rendered, after both the entry
        // interpolation and camera shake. Neither intermediate endpoints nor
        // a pre-shake query establish clearance for that final position.
        if vehicleView<=3,let geometry=vehicleTraceGeometry {
            let source=Self.float(clearCameraVolume(from:geometry.around,to:Self.double(actual.source),verticalFov:actual.verticalFov))
            if source != actual.source {
                let focus=Self.focusPoint(actual),hadFocus=actual.focusDistance != nil,prior=actual
                let target=Self.hasCompressedEyeOffset(Self.double(source),around:geometry.around)
                    ? source+Self.float(Self.normalized(Self.double(actual.target)-Self.double(actual.source)))*10:Self.float(focus)
                let direction=Self.normalized(Self.double(target)-Self.double(source))
                actual=Frame(source:source,target:target,verticalFov:actual.verticalFov,
                    heading:Float(atan2(direction.x,direction.y)),pitch:Float(asin(Self.clamp(direction.z,-1,1))),
                    hidesPlayer:actual.hidesPlayer,aimSource:actual.aimSource,up:actual.up)
                if hadFocus {actual=Self.renderDepth(actual,from:prior,focus:Self.double(target))}
                lastSource=Self.double(source)
            }
        }
        if let observer,let geometry=vehicleTraceGeometry {
            func array(_ v:SIMD3<Float>)->[Float]{[v.x,v.y,v.z]}
            observer(.init(monotonicMilliseconds:nowMilliseconds,delta:delta,view:vehicleView,
                viewName:vehicleViewName,lookOverride:look,orbitPixels:[orbit.x,orbit.y],resetRequested:reset,
                kind:input.kind,subjectPosition:array(input.position),forward:array(input.forward),right:array(input.right),
                moveSpeed:array(input.moveSpeed),turnSpeed:array(input.turnSpeed),up:input.up.map(array),wheels:input.wheels,
                boundsMaxX:input.bounds.maxX,boundsMinY:input.bounds.minY,boundsMaxZ:input.bounds.maxZ,
                boundsMinimum:input.bounds.min.map(array),boundsMaximum:input.bounds.max.map(array),
                heightAboveRoad:input.heightAboveRoad,around:array(Self.float(geometry.around)),
                desiredEye:array(Self.float(geometry.desired)),collisionResolvedEye:array(Self.float(geometry.resolved)),
                actualEye:array(actual.source),target:array(actual.target),requestedDistance:geometry.requestedDistance.map(Float.init),
                collisionDistance:geometry.hit.map(Float.init),verticalFov:actual.verticalFov))
        }
        if usesInstalledWorldProfile,input.kind=="heli",vehicleView<=3 {
            // A descent can tilt the follow camera without a look request.
            // That automatic angle must not become the permanent foot view.
            actual.preferredFootPitch=vehicleFootPitch ?? pitch
        }
        if look == nil || vehicleView == 6 { radarHeading = actual.heading }
        return actual
    }

    /// Keep entry continuous from the accepted door view. Original-PC car
    /// captures establish independent cosine phases: source750ms with a10%
    /// hold, target600ms. Carry current motion/look without fading new input;
    /// exact moving-input transport and other vehicle classes remain separate.
    private func vehicleEntryFrame(_ live:Frame,delta:Float,originalCar:Bool=false)->Frame {
        guard var entry=vehicleEntryView else{return live}
        guard delta.isFinite,delta>=0,vehicleView<=3,!live.hidesPlayer else{vehicleEntryView=nil;return live}
        if entry.base==nil {entry.base=live}
        entry.elapsed+=Double(delta)
        let age=entry.elapsed,duration=originalCar ? 0.75:0.8
        guard age<duration,let base=entry.base else{vehicleEntryView=nil;return live}
        vehicleEntryView=entry
        let sourceRemaining,targetRemaining:Float
        if originalCar {
            func remaining(_ span:Double,hold:Double=0)->Float {
                let t=Self.clamp((age/span-hold)/(1-hold),0,1)
                return Float(0.5+0.5*cos(.pi*t))
            }
            sourceRemaining=remaining(0.75,hold:0.1)
            targetRemaining=remaining(0.6)
        } else {
            let t=age/0.8,remaining=Float(1-t*t*(3-2*t))
            sourceRemaining=remaining;targetRemaining=remaining
        }
        let source=live.source+(entry.seed.source-base.source)*sourceRemaining
        let target=originalCar
            ? Self.focusPoint(live)+(Self.focusPoint(entry.seed)-Self.focusPoint(base))*Double(targetRemaining)
            : Self.double(live.target+(entry.seed.target-base.target)*targetRemaining)
        let fov=live.verticalFov+(entry.seed.verticalFov-base.verticalFov)*sourceRemaining
        // Recheck the interpolated eye. Two individually safe camera endpoints
        // do not establish that the space between them is unobstructed.
        let around=vehicleTraceGeometry?.around ?? Self.double(live.target)
        let result=vehicleFrame(source:Self.double(source),target:target,around:around,
            fov:Double(fov),vertical:true)
        return originalCar ? Self.renderDepth(result,from:entry.seed,focus:target):result
    }
    private func processVehicle(_ input: Vehicle,delta: Float,look: String? = nil) -> Frame? {
        guard delta.isFinite, delta >= 0, Self.finite(input.position), Self.finite(input.forward), Self.finite(input.right),
              Self.finite(input.moveSpeed), Self.finite(input.turnSpeed), input.up.map(Self.finite) ?? true else { return nil }
        let manual = carLook
        defer { carLook = .zero }
        // These body-mounted views need the installed model and its live pose,
        // independent of any follow-camera tuning table.
        if table == nil, usesInstalledWorldProfile, Self.isAirOrWater(input.kind), vehicleView >= 4 {
            guard vehicleView != 4 || input.eye.map(Self.finite) == true else { return nil }
            if carKind != input.kind { carKind = input.kind; beginVehicle() }
            return cockpit(input, kind: input.kind, step: Double(delta) * 50, manual: manual,
                           look: look, fov: vehicleView == 4 ? 60 : 70, installedBodyView: true)
        }
        let kind: String
        let p: [Double], desiredDistance: Double, defaultAngle: Double
        if let table {
            kind = table.vehicleProfiles[input.kind] != nil ? input.kind : "car"
            setVehicleKind(kind)
            p = table.vehicleProfiles[kind]!
            desiredDistance = table.vehicleDistances[kind]![carZoom - 1]
            defaultAngle = table.vehicleAngles[kind]![carZoom - 1]
        } else {
            guard usesInstalledWorldProfile else { return nil }
            kind = input.kind
            guard let follow = Self.installedFollow[kind] else { return nil }
            p = follow.profile
            desiredDistance = follow.distances[carZoom - 1]
            defaultAngle = follow.angles[carZoom - 1]
            if carKind != kind {
                carKind = kind
                carDistance = desiredDistance
            }
        }
        let step = Double(delta)*50,position = Self.double(input.position),forward = Self.double(input.forward),right = Self.double(input.right)
        let move = Self.double(input.moveSpeed),turn = Self.double(input.turnSpeed),up = input.up.map(Self.double)
        let maxX = Double(input.bounds.maxX),minY = Double(input.bounds.minY),maxZ = Double(input.bounds.maxZ)
        let ground = kind == "car" || kind == "bike"
        carDistance = carDistance < desiredDistance ? min(desiredDistance,carDistance+0.12*step) : max(desiredDistance,carDistance-0.12*step)
        var center = position
        var slope = defaultAngle
        let length = 2*abs(minY)
        var distance = carDistance+p[1]+length
        let minimumDistance = length*p[3]
        var extendedDistance = distance
        let lift = maxZ*p[0]-p[2]
        if kind == "heli" { if let up { center += up*(0.6*maxZ) } }
        else if lift > 0 { center.z += lift;distance += lift;extendedDistance = distance;slope += 0.3/distance*lift }
        let farDistance = max(distance,carZoom == 1 && ground ? 0.65*p[4] : p[4])
        if carReset { carFov = 70 }
        else {
            let speed = simd_dot(forward,move)
            if ground && speed > 0.4 { carFov += (speed-0.4)*step }
            if carFov > 70 { carFov = pow(0.98,step)*(carFov-70)+70 }
            carFov = Self.clamp(carFov,70,100)
        }
        if carReset || carLookReset {
            // Normal entry into a stationary original-world car keeps the
            // incoming view's azimuth. Resetting behind the vehicle here caused
            // a forced turn during entry and supplied the wrong seed on exit.
            // Explicit resets and server placements still start behind it.
            var initialWay = forward
            if usesInstalledWorldProfile,kind == "car",carReset,!carLookReset,
               let entry = vehicleEntryView,entry.base == nil {
                let incoming = Self.double(entry.seed.target)-Self.double(entry.seed.source)
                if Self.horizontal(incoming)>0.001 { initialWay = incoming }
            }
            carReset = false;carLookReset = false;carElevation = 0;carAzimuth = Self.azimuth(initialWay)-Double.pi/2
            carYawVelocity = 0;carPitchVelocity = 0
            let way = Self.carWay(carElevation,carAzimuth)
            carFarSource = center-way*farDistance;carOldSource = center-way*distance;carElevation = -slope
        }
        let previousWay = Self.normalized(center-carFarSource)
        var oldDirection = Self.azimuth(previousWay)-Double.pi/2
        if oldDirection < -Double.pi { oldDirection += 2*Double.pi }
        var movementDirection = Self.horizontal(move) <= 0.02 ? oldDirection : Self.azimuth(move)-Double.pi/2
        if movementDirection < oldDirection-Double.pi { movementDirection += 2*Double.pi }
        else if movementDirection > oldDirection+Double.pi { movementDirection -= 2*Double.pi }
        let turnRate = step*p[10],turnLimit = step*p[11]
        let sideways = simd_length(move-previousWay*simd_dot(move,previousWay))
        let turnStep = Self.clamp(min(1,turnRate*sideways)*(movementDirection-oldDirection),-turnLimit,turnLimit)
        var targetDirection = oldDirection+turnStep
        if targetDirection < carAzimuth-Double.pi/2 { targetDirection += 2*Double.pi }
        else if targetDirection > carAzimuth+Double.pi { targetDirection -= 2*Double.pi }
        let oldDistance = simd_distance(center,carOldSource)
        if oldDistance < distance && distance > minimumDistance { distance = max(minimumDistance,oldDistance) }
        var maxElevation = p[13]
        if simd_length_squared(move) < 0.04 && kind != "heli" && (kind != "plane" || input.wheels > 0) && (kind != "bike" || input.wheels > 3) {
            let across = Self.normalized(simd_cross(forward,SIMD3(0,0,1)))
            let over = Self.normalized(simd_cross(across,forward))
            if simd_dot(over,previousWay) > 0 {
                let difference = carAzimuth-(Self.azimuth(forward)-Double.pi/2)
                let folded = asin(abs(sin(difference)))
                let clearance = folded <= atan2(maxX,-minY) ? (1.5-minY)/cos(folded) : (1.2+maxX)/cos(max(0,Double.pi/2-folded))
                maxElevation = cos(difference)*atan2(forward.z,Self.horizontal(forward))+atan2(center.z-position.z+Double(input.heightAboveRoad),1.2*clearance)
                if kind == "car" && input.wheels > 1 && abs(simd_dot(turn,forward)) < 0.05 {
                    maxElevation += cos(difference+Double.pi/2)*atan2(right.z,Self.horizontal(right))
                }
            }
        }
        var desiredElevation = Self.clamp(asin(Self.clamp(previousWay.z,-1,1))-slope,-p[14],maxElevation)
        let elevationLimit = step*p[6]
        let elevationStep = Self.clamp((1-pow(p[5],step))*(desiredElevation-carElevation),-elevationLimit,elevationLimit)
        var yawInput: Double = 0,pitchInput: Double = 0,manuallyTurning = false
        if manual.x != 0 || manual.y != 0 {
            let rate = 0.0125*carFov*0.0025
            yawInput = -2*manual.x*rate;pitchInput = -2*manual.y*rate
            carYawVelocity = 0;carPitchVelocity = 0;desiredElevation = carElevation;manualHold = 50;manuallyTurning = true
        } else if manualHold > 0 {
            carYawVelocity = 0;carPitchVelocity = 0;desiredElevation = carElevation;manualHold = max(0,manualHold-step);manuallyTurning = true
        }
        var vertical = pitchInput*p[12]
        let horizontal = yawInput*p[12],decay = pow(p[8],step),share = 1-decay
        carYawVelocity = Self.clamp(horizontal+(targetDirection-carAzimuth)/max(step,1),-p[9],p[9])*share+decay*carYawVelocity
        if abs(carYawVelocity) < 0.0001 { carYawVelocity = 0 }
        carAzimuth += manuallyTurning ? horizontal : step*carYawVelocity
        if carAzimuth < -Double.pi { carAzimuth += 2*Double.pi } else if carAzimuth > Double.pi { carAzimuth -= 2*Double.pi }
        if ground && desiredElevation < carElevation && oldDistance >= distance && input.wheels > 1 { vertical += (desiredElevation-carElevation)*0.075 }
        carPitchVelocity = share*vertical+decay*carPitchVelocity
        let pitchLimit = vertical > 0 ? 0.5*p[9] : p[9]
        carPitchVelocity = Self.clamp(carPitchVelocity,-pitchLimit,pitchLimit)
        if abs(carPitchVelocity) < 0.0001 { carPitchVelocity = 0 }
        let adjustedElevation: Double
        if manuallyTurning { adjustedElevation = vertical+desiredElevation;carElevation += vertical }
        else { adjustedElevation = step*carPitchVelocity+desiredElevation;carElevation += elevationStep }
        if carElevation > maxElevation { carElevation = maxElevation;carPitchVelocity = 0 }
        else if carElevation < -p[14] { carElevation = -p[14];carPitchVelocity = 0 }
        if usesInstalledWorldProfile,kind=="heli",vehicleView<=3,manual.y != 0 {
            vehicleFootPitch=Float(carElevation)
        }
        if abs(oldElevation-carElevation) < 0.0001 { carElevation = oldElevation };oldElevation = carElevation
        if abs(oldAzimuth-carAzimuth) < 0.0001 { carAzimuth = oldAzimuth };oldAzimuth = carAzimuth
        let source = center-Self.carWay(carElevation,carAzimuth)*distance
        // During a glance the radar still refers to the ordinary follow camera.
        radarHeading = Float(atan2(center.x - source.x, center.y - source.y))
        let lagWay = Self.carWay(adjustedElevation+slope,carAzimuth)
        carFarSource = center-lagWay*farDistance;carOldSource = center-lagWay*distance
        if vehicleView > 3 { return cockpit(input,kind: kind,step: step,manual: manual,look: look,fov: carFov) }
        var around = center,target = center,finalSource = source
        let side = look == "right" ? 1.0 : look == "left" ? -1.0 : 0
        if side != 0 && kind != "heli" && kind != "plane" {
            carLookReset = true
            let direction = atan2(forward.y,forward.x)+side*Double.pi/2
            let edge = side > 0 ? input.bounds.min.map { Double($0.x) } ?? -maxX : input.bounds.max.map { Double($0.x) } ?? maxX
            let roof = position.z+edge*right.z+maxZ*(up?.z ?? 1)
            // Original car glances retain the ordinary solved eye height.
            // Clamping to the roof lowered the eye and made it look upward.
            let glanceZ = usesInstalledWorldProfile && kind == "car" ? source.z : min(source.z,max(roof,center.z)+0.1)
            finalSource = SIMD3(position.x+extendedDistance*cos(direction),position.y+extendedDistance*sin(direction),glanceZ)
            target = position+SIMD3(0,0,1.1);around = position
        } else if look == "behind" {
            finalSource = center+forward*extendedDistance;finalSource.z = center.z+extendedDistance*(forward.z+0.2);target = position
        }
        return vehicleFrame(source: finalSource,target: target,around: around,fov: carFov)
    }
    static func isAirOrWater(_ kind: String) -> Bool {
        kind == "heli" || kind == "plane" || kind == "boat"
    }
    private func cockpit(_ input: Vehicle,kind: String,step: Double,manual: SIMD2<Double>,look: String?,fov: Double,installedBodyView: Bool = false) -> Frame? {
        let position = Self.double(input.position),forward = Self.double(input.forward),right = Self.double(input.right)
        let up = input.up.map(Self.double) ?? Self.normalized(simd_cross(right,forward))
        if vehicleView == 6 {
            let airborne = kind == "heli" || kind == "plane"
            let profile = table?.cinematic[airborne ? "air" : "ground"] ?? (airborne ? Self.airFlyby : Self.groundFlyby)
            if cinematicSource == nil || simd_distance(cinematicSource!,position) > profile[3] {
                var direction = Self.double(input.moveSpeed);direction.z = 0
                if simd_length_squared(direction) < 0.0004 { direction = forward;direction.z = 0 }
                if simd_length_squared(direction) < 0.0004 {
                    // A vertical aircraft still has a horizontal wing axis.
                    direction = SIMD3(-right.y, right.x, 0)
                }
                direction = Self.normalized(direction)
                let side = SIMD3(direction.y,-direction.x,0)*(cinematicSide%2 != 0 ? profile[1] : -profile[1]);cinematicSide += 1
                cinematicSource = position+direction*profile[0]+side;cinematicSource!.z += profile[2]
            }
            return vehicleFrame(source: cinematicSource!,target: position,around: position,fov: 50)
        }
        if manual.x != 0 || manual.y != 0 {
            let rate = 0.0125*fov*0.005
            cockpitYaw = Self.clamp(cockpitYaw-manual.x*rate,-2.4,2.4)
            cockpitPitch = Self.clamp(cockpitPitch-manual.y*rate,-1.1,1.1);cockpitHold = 50
        } else if cockpitHold > 0 { cockpitHold = max(0,cockpitHold-step) }
        else { cockpitYaw *= pow(0.92,step);cockpitPitch *= pow(0.92,step) }
        radarHeading = Float(atan2(forward.x, forward.y))
        let yaw = look == "behind" ? Double.pi : look == "left" ? Double.pi/2 : look == "right" ? -Double.pi/2 : cockpitYaw
        let bounds = input.bounds
        let local: SIMD3<Double>
        if vehicleView == 5 && kind != "bike" {
            local = SIMD3(0,(bounds.max.map{Double($0.y)} ?? -Double(bounds.minY))-0.15,0.45*Double(bounds.maxZ))
        } else if installedBodyView, let seat = input.eye {
            // PC vehicle first person is centred on the longitudinal seat
            // position. A multiplayer passenger keeps their assigned seat.
            local = SIMD3(input.passenger ? Double(seat.x) : 0, Double(seat.y) + 0.08, Double(seat.z) + 0.62)
        } else if let eye = input.eye { local = Self.double(eye)+SIMD3(0,0.12,0.62) }
        else { local = SIMD3(-0.4*Double(bounds.maxX),-0.05*Double(bounds.minY),0.7*Double(bounds.maxZ)) }
        var source = position+right*local.x+forward*local.y+up*local.z
        if installedBodyView && vehicleView == 4 && kind == "boat" { source.z += 0.5 }
        let across = forward*cos(yaw)-right*sin(yaw)
        let direction = across*cos(cockpitPitch)+up*sin(cockpitPitch)
        var result = vehicleFrame(source: source,target: source+direction*10,around: source,fov: fov)
        if installedBodyView { result.up = Self.float(up) }
        return result
    }
    private func vehicleFrame(source: SIMD3<Double>,target: SIMD3<Double>,around: SIMD3<Double>,fov: Double,vertical:Bool=false) -> Frame {
        var source = source
        let desired=source
        var requested:Double?,contact:Double?
        let offset = source-around,distance = simd_length(offset)
        if distance > 0.0001 {
            let direction = offset/distance
            requested=distance+0.3
            let hit=collision(around,direction,distance+0.3)
            contact=hit
            let clamped = min(distance, hit.map { max(0, $0 - 0.3) } ?? distance)
            let covered = usesInstalledWorldProfile ? availableReach(around, direction, clamped, padding: 0.3) : clamped
            if covered < distance { source = around + direction * covered }
        }
        // Entry interpolation consumes this origin even without diagnostics.
        // Enabling an observer must never change the camera collision solve.
        vehicleTraceGeometry = .init(around:around,desired:desired,resolved:source,requestedDistance:requested,hit:contact)
        let resolvedTarget=vehicleView<=3 && Self.hasCompressedEyeOffset(source,around:around)
            ? source+Self.normalized(target-desired)*10:target
        return frame(source: source,target: resolvedTarget,fov: vertical ? fov:Self.verticalFov(fov))
    }
    /// Below a few Float coordinate steps, subtracting rounded world points
    /// can remove XY while retaining Z. Keep the intended view direction;
    /// the eye itself remains at the collision result.
    private static func hasCompressedEyeOffset(_ source:SIMD3<Double>,around:SIMD3<Double>)->Bool {
        let p=Self.float(around),resolution=max(p.x.ulp,max(p.y.ulp,p.z.ulp))
        return simd_distance(source,around)<=max(0.00001,Double(resolution)*4)
    }
    private static func viewDirection(_ frame:Frame)->SIMD3<Double> {
        let h=Double(frame.heading),p=Double(frame.pitch)
        return SIMD3(sin(h)*cos(p),cos(h)*cos(p),sin(p))
    }
    private static func focusPoint(_ frame:Frame)->SIMD3<Double> {
        guard let distance=frame.focusDistance,distance.isFinite,distance>0.001 else{return double(frame.target)}
        return double(frame.source)+viewDirection(frame)*distance
    }
    /// Keep a well-separated render point on the resulting ray. This changes
    /// neither the collision-resolved eye nor the calculated field of view.
    private static func renderDepth(_ frame:Frame,from seed:Frame,focus:SIMD3<Double>)->Frame {
        let source=double(frame.source),depth=simd_distance(double(seed.source),double(seed.target))
        guard depth.isFinite,depth>0.001 else{return frame}
        let distance=simd_distance(source,focus)
        return Frame(source:frame.source,target:float(source+viewDirection(frame)*depth),
            verticalFov:frame.verticalFov,heading:frame.heading,pitch:frame.pitch,
            hidesPlayer:frame.hidesPlayer,aimSource:frame.aimSource,up:frame.up,
            preferredFootPitch:frame.preferredFootPitch,focusDistance:distance.isFinite && distance>0.001 ? distance:nil)
    }
    private static func finite(_ value: SIMD3<Float>) -> Bool { value.x.isFinite && value.y.isFinite && value.z.isFinite }
    private static func horizontal(_ value: SIMD3<Double>) -> Double { hypot(value.x,value.y) }
    private static func azimuth(_ value: SIMD3<Double>) -> Double { atan2(-value.x,value.y) }
    private static func carWay(_ elevation: Double,_ azimuth: Double) -> SIMD3<Double> { SIMD3(-cos(azimuth)*cos(elevation),-sin(azimuth)*cos(elevation),sin(elevation)) }

    private func collision(_ origin: SIMD3<Double>,_ direction: SIMD3<Double>,_ distance: Double) -> Double? {
        trace?(Self.float(origin),Self.float(direction),Float(distance)).map(Double.init)
    }
    private func availableReach(_ origin: SIMD3<Double>,_ direction: SIMD3<Double>,_ distance: Double,padding: Double) -> Double {
        guard let missing=unavailableDistance?(Self.float(origin),Self.float(direction),Float(distance+padding)),
              missing.isFinite,missing>=0 else {return distance}
        return min(distance,max(0,Double(missing)-padding))
    }
    private func frame(source: SIMD3<Double>,target: SIMD3<Double>,fov: Double,hidesPlayer: Bool = false,aimSource: SIMD3<Double>? = nil) -> Frame {
        let direction = Self.normalized(target-source)
        lastSource = source
        if abs(fov-currentVerticalFov) > 0.01 { currentVerticalFov = fov }
        return Frame(source: Self.float(source),target: Self.float(target),verticalFov: Float(currentVerticalFov),heading: Float(atan2(direction.x,direction.y)),pitch: Float(asin(Self.clamp(direction.z,-1,1))),hidesPlayer: hidesPlayer,aimSource: aimSource.map(Self.float))
    }
    private static func verticalFov(_ horizontal: Double) -> Double { 2*atan(0.75*tan(horizontal*Double.pi/360))*180/Double.pi }
    private static func double(_ value: SIMD3<Float>) -> SIMD3<Double> { SIMD3(Double(value.x),Double(value.y),Double(value.z)) }
    private static func float(_ value: SIMD3<Double>) -> SIMD3<Float> { SIMD3(Float(value.x),Float(value.y),Float(value.z)) }
    private static func normalized(_ value: SIMD3<Double>) -> SIMD3<Double> { let size = simd_length(value);return size > 0 ? value/size : .zero }
    private static func clamp(_ value: Double,_ lower: Double,_ upper: Double) -> Double { min(upper,max(lower,value)) }
}
