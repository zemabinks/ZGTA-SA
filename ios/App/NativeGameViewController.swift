import UIKit
import GameController
import MetalKit
import UniformTypeIdentifiers

final class NativeGameViewController: UIViewController, UIDocumentPickerDelegate {
    enum InstalledWorld { case offline, multiplayer }
    private enum OfflineSaveState { case disabled, waitingForFrame, ready }
    let installedWorld: InstalledWorld?
    private let selectDiscOnOpen: Bool
    private let finishStagedUpdate: Bool
    private let finishStagedRoomUpdate: Bool
    private let updateEngineSoundsFromDisc: Bool
    private let updateCharactersFromDisc: Bool
    private let updateWeatherFromDisc: Bool
    private let saveOriginalSourceFromDisc:Bool
    private var didOpenDiscPicker = false
    private var waitingForInstalledPlay = false
    private let worldLoading = NativeWorldLoadingView()
    private static let installationQueue = DispatchQueue(label: "org.zgtasa.gameplay.original-world", qos: .userInitiated,
                                                         autoreleaseFrequency: .workItem)
    private var installation: NativeISOExtraction.Cancellation?
    private var installedWorldReady = false
    private let recordIsolatedGameplay = ProcessInfo.processInfo.arguments.contains("--isolated-original-disc-test")
    // Explicit isolated QA only. Records the actual rendered camera; no input,
    // camera correction or settings migration is attached to this capture.
    private let recordOriginalCamera = ProcessInfo.processInfo.arguments.contains("--record-original-camera")
    private var originalCameraTraceBegan: TimeInterval?
    private var didRecordOriginalCamera = false
    private var airborneFrames = 0
    private var isolatedSimulationSteps = 0
    private struct ShotCost {
        var count = 0
        var total = 0.0
        var maximum = 0.0
    }
    private var isolatedShotCosts: [String: ShotCost] = [:]
    /// Passive timing only in the existing isolated QA session. Do not change
    /// shot admission, simulation debt or weapon cadence to hide a slow path.
    private func measuringShot<T>(_ phase: String, _ work: () -> T) -> T {
        guard recordIsolatedGameplay else { return work() }
        let began = ProcessInfo.processInfo.systemUptime
        let result = work()
        let elapsed = ProcessInfo.processInfo.systemUptime - began
        var cost = isolatedShotCosts[phase] ?? ShotCost()
        cost.count += 1
        cost.total += elapsed
        cost.maximum = max(cost.maximum, elapsed)
        isolatedShotCosts[phase] = cost
        return result
    }
    private var isolatedPlacementCount = 0
    private var isolatedUnarmedStrikes = 0
    // Isolated QA observes event delivery separately from input admission.
    // Counts and the last HID usage are diagnostic metadata, never text.
    private var isolatedKeyboardBegan = 0
    private var isolatedKeyboardEnded = 0
    private var isolatedLastKeyboardUsage = -1
    private var lastOfflineSave: TimeInterval = 0
    private var lastWrittenPosition: NativeInstalledWalkResume?
    private var offlineSaveState: OfflineSaveState = .disabled
    private var networkStarted = false
    private var installedServerPlaced = false
    private enum ClassScenery { case waiting, placed, unavailable }
    private var legacyClassScenery = ClassScenery.waiting
    private var pendingLegacySpawn: (id: UUID, point: SIMD3<Float>, heading: Float?, ground: Bool)?
    private var offlineVehicles: [RemoteVehicle] = []
    private var offlineParkingFocus: SIMD3<Float>?
    private var offlineParkingVehicleGeneration: Int?
    private var relocatedOfflineVehicles: [String: RemoteVehicle] = [:]
    private var offlineDamageRemainder: Double = 0
    private var offlineArmourDamageRemainder: Double?
    private var offlineDeathRecovery = NativeInstalledWalkResume.DeathRecovery.alive
    private let offlineDeathFade = UIView()
    private var installationIssue: String?
    private var sessionPlayable: Bool {
        switch installedWorld {
        case .offline: return installedWorldReady && !waitingForInstalledPlay && worldLoading.isHidden
        case .multiplayer:
            return installedWorldReady && installedServerPlaced && network.isReady && renderer?.installedGameplayFrameCompleted == true
        case nil: return network.isReady
        }
    }
    private var registeredCars: [RemoteVehicle] {
        guard installedWorld == .offline else { return network.orderedVehicles }
        return renderer?.installedGameplayArea == 0 ? offlineVehicles : []
    }

    private let server: ServerAddress
    private let network: NativeMultiplayerClient
    private let hostedScenery: NativeServerScenery.Loader?
    private let gameplay: NativeGameplayClient
    private let radio: NativeVehicleRadio
    private let weapons: NativeWeaponState
    private let offlineActionTime: NativeGameplayElapsedClock
    let audio: NativeGameAudio
    private let renderer: NativeWorldRenderer?
    private let appSettings: NativeAppSettings
    private var settingsObserver: NSObjectProtocol?
    private let status = NativeTransientStatusLabel()
    private let players = NativeHUDTextLabel()
    private let objective = NativeHUDTextLabel()
    private let chatFeed = NativeHUDTextLabel()
    let gameHUD = NativeGameHUD()
    private let mapButton = UIButton(type: .custom)
    private let vehicleButton = NativeIconButton()
    private let radioButton = NativeIconButton()
    private let missionButton = NativeIconButton()
    private let attackButton = NativeIconButton()
    private let weaponButton = NativeIconButton()
    private let reloadButton = NativeIconButton()
    private let aimButton = NativeIconButton()
    private let crouchButton = NativeIconButton()
    private let runButton = NativeIconButton()
    private let jumpButton = NativeIconButton()
    private let zoomInButton = NativeIconButton(),zoomOutButton = NativeIconButton()
    private var touchZoomIn=false,touchZoomOut=false
    private let gasButton = NativeIconButton()
    private let brakeButton = NativeIconButton()
    private let rudderLeftButton=NativeIconButton(),rudderRightButton=NativeIconButton()
    private var rudderLeftPressed=false,rudderRightPressed=false
    private let handbrakeButton = NativeIconButton()
    private let ammoLabel = UILabel()
    private let vitals = UILabel()
    private let stick = VirtualStick()
    private let lookStick = VirtualStick()
    private let backgroundLook = VirtualStick()
    private weak var gameplayPanel: NativeGameplayPanel?
    private weak var chatPanel: NativeChatPanel?
    private weak var weaponPanel: NativeWeaponShopPanel?
    private var currentVehicle: RemoteVehicle?
    private var legacyOverlay:NativeSAMPTextDrawOverlay?
    private var legacyDialog:NativeSAMPDialogController?
    private var legacySelection=false,legacyClassIndex=0
    private let legacyAimSender = NativeSAMPCombatSync.AimSender()
    private var legacyKeys:UInt16=0
    private var legacyAxes=SIMD2<Int16>.zero
    private var legacySpecialKeys:UInt8=0
    private var legacyCrouchUntil:Double=0
    private var legacyMeleeAlternateUntil:Double=0
    private var legacyArtwork:NativeSAMPArtworkSession?
    private var legacyClassSkin:Int?
    private var legacyClassPresentation:UUID?
    private let originalEffects=NativeOriginalWorldEffects()
    private var originalExitToken:UInt64?

    private var nearbyMissionAction: String?
    private var nearbyMissionPayload: [String:Any] = [:]
    private var displayLink: CADisplayLink?
    private var frameClock = NativeGameFrameClock()
    private let gameplayTouchControls=NativeGameplayTouchLayer()
    private var activeGameController:GCController?
    private var controllerConfiguration=(preset:0,alwaysShow:false,deadzone:0.05)
    private var controllerPreset:NativeGameBindings.ControllerPreset {
        NativeGameBindings.ControllerPreset(rawValue:appSettings.snapshot.controllerPreset) ?? .modern
    }
    private var controllerGate = NativeControllerInputGate()
    private weak var menuControllerPad:GCExtendedGamepad?
    private var controllerMenuEdge=NativeReleaseEdge(pressed:true)
    private var previousPad = NativeGameBindings.Pad()
    private let weaponCycle = NativeWeaponCycleQueue()
    private var applicationActive = true
    private let idleOwner=UUID()
    private var gameStopped=false
    private weak var availableMouseInput: GCMouseInput?
    private var mouseObservers: [NSObjectProtocol] = []
    private var mouseLookInput: GCMouseInput?
    private weak var mouseSightScroll: GCDeviceCursor?
    private var mouseLookGeneration: UInt = 0
    private var inputWasAvailable = false
    // A neutral frame keeps the source that last supplied accepted foot movement.
    private var footMovementFromStick = false
    private var lastNetwork: CFTimeInterval = 0
    private var lastGameplay: CFTimeInterval = 0
    private var lastHUD: CFTimeInterval = 0
    private var lastVehicleButton = false
    private var lastJobsButton = false
    private var lastAutomaticCheckpoint: [String: Date] = [:]
    private var run = false
    private var gasPressed = false
    private var brakePressed = false
    private var handbrakePressed = false
    private var jetpackTouchControls = false
    private lazy var roadHandbrakeAnchor = handbrakeButton.trailingAnchor.constraint(equalTo: crouchButton.leadingAnchor, constant: -10)
    private lazy var jetpackBrakeAnchor = handbrakeButton.centerXAnchor.constraint(equalTo: crouchButton.centerXAnchor)
    private var hornPressed = false
    private var bunnyHopPressed=false
    private var nozzleUpPressed = false
    private var nozzleDownPressed = false
    private var lastGearButton = false
    private var lastLightsButton = false
    private var lastJumpButton = false
    private var lastAttackButton = false
    private var lastWeaponButton = false
    private var lastReloadButton = false
    private var lastAttackTime: CFTimeInterval = 0
    private var usingPistol: Bool { weapons.current.isGun }
    private var usingMelee:Bool {weapons.current.isMelee}
    private var magazine: Int { weapons.rounds }
    private var reserve: Int { weapons.reserve }
    private var aiming = false
    private var touchMeleeGuard=false
    private var guardWeapon:Int?
    private var pauseEscapeHandoff:NativeModalKeyHandoff?
    private var firePressed = false
    private var touchDriveBySide: NativeDriveByResources.Side?
    private var lastCrouchButton = false
    private var lastGamepadAim = false
    private var lastCameraButton = false
    private var previousAudioPosition: SIMD3<Float>?
    private var contextActionShown:String?
    private var autoReloadWeapon:Int?
    private var auxiliaryMode:String?
    private var vehicleTuck:Double=0
    private var heldKeys: Set<UIKeyboardHIDUsage> = []
    private weak var admittedInputController: GCController?
    private weak var carriedMovementController: GCController?
    private var exitControllerCarry = NativeExitControllerCarry()
    private var canNavigateMenus:Bool { applicationActive && viewIfLoaded?.window != nil && presentedViewController == nil }
    private var acceptsHeldInput: Bool {
        canNavigateMenus && sessionPlayable && !legacySelection && !network.originalInputBlocked &&
            !offlineDeathRecovery.arrestPending && renderer?.originalCoughing != true
    }
    override var canBecomeFirstResponder: Bool { true }
    override var prefersPointerLocked: Bool { mouseLookInput != nil }

    private var canUseMouseLook: Bool {
        guard installedWorld != nil, !gameStopped, acceptsHeldInput, let renderer,
              renderer.driving == (currentVehicle != nil) else { return false }
        return renderer.acceptsMouseLook
    }
    private func usesFootLookDrag(in mode: NativeGameBindings.Mode) -> Bool {
        mode == .foot && !aiming && canUseMouseLook
    }
    private var canUseSightZoom:Bool {
        !gameStopped && acceptsHeldInput && aiming && renderer?.canZoomCameraSight == true
    }

    private var mouseOwnsCameraLook: Bool {
        guard canUseMouseLook, let input = mouseLookInput else { return false }
        return viewIfLoaded?.window?.windowScene?.pointerLockState?.isLocked == true || input.rightButton?.isPressed == true
    }

    private func startMouseDiscovery() {
        let changes: [Notification.Name] = [.GCMouseDidConnect, .GCMouseDidDisconnect,
                                            .GCMouseDidBecomeCurrent, .GCMouseDidStopBeingCurrent]
        mouseObservers = changes.map { name in
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.mouseDevicesChanged()
            }
        }
        mouseDevicesChanged()
    }

    private func mouseDevicesChanged() {
        availableMouseInput = (GCMouse.current ?? GCMouse.mice().first)?.mouseInput
        updateMouseLook(enabled: canUseMouseLook)
    }

    private func updateMouseLook(enabled: Bool) {
        let next = enabled ? availableMouseInput : nil
        guard next !== mouseLookInput else { return }
        if mouseLookInput == nil, next?.mouseMovedHandler != nil { return }
        let wantedLock = mouseLookInput != nil
        mouseLookGeneration &+= 1
        let generation = mouseLookGeneration
        mouseLookInput?.mouseMovedHandler = nil
        mouseSightScroll?.valueChangedHandler=nil;mouseSightScroll=nil
        mouseLookInput = nil
        // Other screens can own the device, including the system sign-in sheet.
        if let next, next.mouseMovedHandler == nil {
            mouseLookInput = next
            next.mouseMovedHandler = { [weak self] input, dx, dy in
                guard let self, self.mouseLookGeneration == generation, self.mouseLookInput === input else { return }
                // The OS can decline pointer lock. Leave the cursor available for the HUD
                // in that case and only orbit while the secondary button is held.
                guard self.mouseOwnsCameraLook else { return }
                self.renderer?.lookMouse(deltaX: dx, deltaY: dy)
            }
            if next.scroll.valueChangedHandler == nil {
                mouseSightScroll=next.scroll
                next.scroll.valueChangedHandler = { [weak self,weak next] scroll,_,dy in
                    guard let self,let next,self.mouseLookGeneration==generation,self.mouseSightScroll === scroll,
                          self.mouseLookInput === next,self.mouseOwnsCameraLook,self.canUseSightZoom,
                          dy.isFinite,dy != 0 else{return}
                    // GCDeviceCursor is +Y up, opposite browser wheel deltaY.
                    self.renderer?.zoomCameraSight(dy>0 ? -2:2)
                }
            }
        }
        if (mouseLookInput != nil) != wantedLock { setNeedsUpdateOfPrefersPointerLocked() }
    }


    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        applicationActive = UIApplication.shared.applicationState == .active
        if !gameStopped{NativeGameplayIdleTimer.shared.claim(idleOwner,active:applicationActive)}
        applyAppSettings()
        if networkStarted { network.setApplicationActive(applicationActive) }
        if installedWorld != nil, !installedWorldReady, installation == nil {
            if installationIssue != nil { presentInstallationIssue() }
            else if selectDiscOnOpen {
                if !didOpenDiscPicker {
                    didOpenDiscPicker = true
                    if (updateCharactersFromDisc || updateEngineSoundsFromDisc || updateWeatherFromDisc),
                       (try? retainedOriginalSourceForInstalledWorld()) != nil {
                        loadInstalledWorld(from:nil)
                    } else {presentOriginalDiscPicker()}
                }
            }
            else { loadInstalledWorld(from: nil) }
        } else if installedWorld == .multiplayer, installedWorldReady { startGameConnection() }
        becomeFirstResponder()
    }
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        renderer?.updateSettingsViewport()
    }
    deinit {
        mouseObservers.forEach(NotificationCenter.default.removeObserver)
        mouseLookInput?.mouseMovedHandler = nil
        mouseSightScroll?.valueChangedHandler=nil
        let token=idleOwner
        DispatchQueue.main.async{NativeGameplayIdleTimer.shared.release(token)}
        if let settingsObserver { NotificationCenter.default.removeObserver(settingsObserver) }
        displayLink?.invalidate();network.disconnect();gameplay.setConnectionReady(false)
    }
    override func present(_ viewControllerToPresent: UIViewController, animated flag: Bool, completion: (() -> Void)? = nil) {
        renderer?.setOfflinePresentationActive(false)
        resetControls()
        super.present(viewControllerToPresent, animated: flag, completion: completion)
    }
    override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange(); stick.reset(); lookStick.reset();cancelSightZoomTouch();cancelTouchRudder()
    }
    @objc private func applicationResigned() {
        renderer?.setOfflinePresentationActive(false)
        NativeGameplayIdleTimer.shared.setActive(idleOwner,false)
        pauseEscapeHandoff?.release()
        saveOfflinePosition()
        applicationActive = false;if networkStarted {network.setApplicationActive(false)}; frameClock.reset();renderer?.resetDisplayClock(); resetControls()
    }
    @objc private func applicationReturned() {
        guard !gameStopped else{return}
        NativeGameplayIdleTimer.shared.setActive(idleOwner,true)
        applicationActive = true;if networkStarted {network.setApplicationActive(true)}; frameClock.reset();renderer?.resetDisplayClock(); resetControls();updateControllerPresentation()
    }
    private var trafficVehicleEntry=NativeTrafficVehicleEntry()
    private var vehicleDoorApproach=NativeVehicleDoorApproach()
    private func cancelTrafficApproach() {
        guard let pending = trafficVehicleEntry.pending else { return }
        trafficVehicleEntry.cancel()
        network.cancelTrafficVehicleRequest(pending.trafficID)
    }
    private func resetControls() {
        cancelSightZoomTouch()
        vehicleDoorApproach.cancel()
        footMovementFromStick = false
        updateMouseLook(enabled: false)
        cancelTrafficApproach()
        legacyKeys=0;legacyAxes = .zero;legacySpecialKeys=0;legacyCrouchUntil=0;legacyMeleeAlternateUntil=0
        heldKeys.removeAll(); stick.reset(); lookStick.reset(); controllerGate.reset()
        admittedInputController=nil;carriedMovementController=nil;exitControllerCarry.reset()
        renderer?.exitFootIntent=false
        previousPad = .init(); resetControllerMenuInput(); weaponCycle.cancel()
        touchMeleeGuard=false
        renderer?.meleeGuardHeld=false;renderer?.meleeBlockHeld=false
        run = false; gasPressed = false; brakePressed = false; handbrakePressed = false
        autoReloadWeapon=nil
        hornPressed = false; bunnyHopPressed=false; nozzleUpPressed = false; nozzleDownPressed = false; firePressed = false
        cancelTouchRudder()
        touchDriveBySide = nil
        renderer?.cancelDriverDriveBy()
        lastVehicleButton = false; lastJobsButton = false; lastGearButton = false; lastLightsButton = false
        lastJumpButton = false; lastAttackButton = false; lastWeaponButton = false; lastReloadButton = false
        lastCrouchButton = false; lastGamepadAim = false; lastCameraButton = false
        setAiming(false)
        runButton.layer.borderWidth = 1; runButton.layer.borderColor = UIColor.white.withAlphaComponent(0.3).cgColor
        renderer?.walkHeld = false
        renderer?.vehicleHop=false
        renderer?.weaponTriggerHeld = false; renderer?.vehicleHandbrake = false; renderer?.vehicleHorn = false
        renderer?.vehicleJetControl = 0; renderer?.personalFlightDown = false; renderer?.personalFlightBrake = false
        renderer?.vehicleWorkingControl=0;vehicleTuck=0
        renderer?.cancelCameraInput(); renderer?.cancelGameplayInput(); renderer?.streamWeapon(nil, delta: 0)
        audio.cancelHornInput()
        audio.cancelMinigunAudio()
        audio.stream(weapon: 0, active: false)
    }
    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        if recordIsolatedGameplay {
            isolatedKeyboardBegan += presses.count
            isolatedLastKeyboardUsage = presses.compactMap { $0.key?.keyCode.rawValue }.map { Int($0) }.max() ?? -1
        }
        let unhandled=Set(presses.filter{$0.key == nil})
        defer {if !unhandled.isEmpty {super.pressesBegan(unhandled,with:event)}}
        guard applicationActive, presentedViewController == nil else { return }
        if presses.contains(where:{$0.key?.keyCode == .keyboardEscape}) {
            guard !NativeMenuKeyLatch.isHeld(Int(UIKeyboardHIDUsage.keyboardEscape.rawValue)) else { return }
            if heldKeys.insert(.keyboardEscape).inserted {performBinding(.pause)}
            return
        }
        guard sessionPlayable,!network.originalInputBlocked,renderer?.originalCoughing != true else{return}
        var firstKeys:[UIKeyboardHIDUsage]=[]
        for press in presses {
            guard let code=press.key?.keyCode else {continue}
            guard !NativeMenuKeyLatch.isHeld(Int(code.rawValue)) else { continue }
            if heldKeys.insert(code).inserted {firstKeys.append(code)}
        }
        // All simultaneous modifiers must be visible before jump/enter edges.
        // Otherwise an unordered Shift+aim batch can jump instead of blocking.
        let context=bindingContext
        for code in firstKeys {
            if let action=NativeGameBindings.keyAction(Int(code.rawValue),context:context) {performBinding(action)}
            if presentedViewController != nil {break}
        }
        // Keyboard input belongs to the game. Forwarding a handled key can
        // invoke the presenting connection/menu controller behind this screen.
    }
    private var bindingMode: NativeGameBindings.Mode {
        if currentVehicle != nil { return .vehicle(renderer?.vehicleKind ?? "car") }
        if renderer?.isClimbing == true { return .climb }
        if renderer?.swimming == true { return .swim }
        if renderer?.isChuting == true { return .parachute }
        if renderer?.wearingJetpack == true { return .jetpack }
        return .foot
    }
    private var bindingContext:NativeGameBindings.Context {
        let mode = bindingMode
        let canGuard=usingMelee && renderer?.canNativeFootMeleeTarget == true && network.health>0 && !network.passive
        let keyboardAim=heldKeys.contains { [NativeGameBindings.Key.delete.rawValue,NativeGameBindings.Key.caps.rawValue].contains(Int($0.rawValue)) }
        let passenger = renderer?.isPassenger == true
        let driver = currentVehicle != nil && !passenger
        return .init(mode:mode,landingGear:driver && renderer?.hasLandingGear == true,nozzle:driver && renderer?.hasJetNozzle == true,
                     melee:canGuard,gun:usingPistol,guarding:canGuard && (touchMeleeGuard || keyboardAim || lastGamepadAim),
                     meleeBlock:mode == .foot && renderer?.canNativeFootMeleeGuard == true,
                     working:driver && renderer?.hasVehicleWorkingControls == true,
                     workingIsTow:driver && renderer?.vehicleWorkingIsTow == true,
                     hasCoupling:driver && renderer?.canUnhitchVehicle == true,passenger:passenger,
                     passengerEntry:mode == .foot && network.legacy != nil,driverDriveBy:canUseDriverDriveBy,sightZoom:canUseSightZoom)
    }
    private func performBinding(_ action:NativeGameBindings.Action) {
        if action == .pause {if canNavigateMenus {openPause()};return}
        guard acceptsHeldInput else{return}
        switch action {
        case .jump:jump()
        case .crouch,.dive:toggleCrouch()
        case .enter:toggleVehicle()
        case .enterPassenger:enterAsPassenger()
        case .meleeAlternate:
            if renderer?.requestFootMeleeAttack(alternate:true) == true {legacyMeleeAlternateUntil=ProcessInfo.processInfo.systemUptime+0.12}
            else {status.text="SPECIAL MELEE ATTACK IS NOT AVAILABLE FOR THIS PROFILE"}
        case .weaponPrevious:cycleWeapon(-1)
        case .weaponNext:cycleWeapon(1)
        case .reload:reload()
        case .action:performNearbyMissionAction()
        case .jobs:openGameplay()
        case .chat:openChat()
        case .map:openMap()
        case .animations:openAnimations()
        case .camera:cycleCameraPreference()
        case .lights:if bindingContext.controlsVehicle {renderer?.vehicleLights.toggle()}
        case .gear:toggleGear()
        case .unhitch:renderer?.releaseVehicleCoupling()
        case .radioPrevious:
            if currentVehicle != nil && renderer?.vehicleKind != "bicycle" {radio.previous();updateRadioControl()}
        case .radioNext:nextRadioStation()
        case .pause:openPause()
        case .attack:attack()
        }
    }
    private func cycleWeapon(_ direction:Int) {
        if weapons.usesClientOwnedInventory {
            guard currentVehicle==nil,renderer?.isClimbing != true,renderer?.swimming != true,renderer?.isChuting != true,weapons.synchronized else{return}
            renderer?.cancelWeaponInput();_ = weapons.cycleOriginalWeapon(direction);updateWeaponHUD();return
        }
        guard currentVehicle==nil,renderer?.isClimbing != true,renderer?.swimming != true,renderer?.isChuting != true,
              weapons.synchronized else{return}
        let rows=(gameplay.state["weaponInventory"] as? [String:Any])?["weapons"] as? [[String:Any]] ?? []
        let order=NativeGameBindings.weaponOrder(rows,owned:weapons.weapons.map(\.id))
        if let request=weaponCycle.request(direction:direction,owned:order,selected:weapons.selected) {
            sendWeaponSelection(request)
        }
    }
    private func sendWeaponSelection(_ request:NativeWeaponCycleQueue.Request) {
        renderer?.cancelWeaponInput()
        let connection=network.inventoryConnection
        gameplay.perform("weapon.select",payload:["weapon":request.weapon]) { [weak self] result in
            guard let self,self.network.inventoryConnection==connection else{return}
            let next=self.weaponCycle.complete(request.id,succeeded:result)
            if result==nil {self.network.requestInventoryResync()}
            if let next {self.sendWeaponSelection(next)}
        }
    }
    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        if recordIsolatedGameplay {isolatedKeyboardEnded += presses.count}
        for press in presses {
            if let code=press.key?.keyCode {
                heldKeys.remove(code)
                NativeMenuKeyLatch.release(Int(code.rawValue))
                if code == .keyboardEscape {pauseEscapeHandoff?.release()}
            }
        }
        super.pressesEnded(presses, with: event)
    }
    override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        NativeMenuKeyLatch.reset()
        pauseEscapeHandoff?.release();resetControls(); super.pressesCancelled(presses, with: event)
    }

    init(server: ServerAddress, settings: NativeAppSettings = .shared,
         networkServer: ServerAddress? = nil, networkSession: URLSession = .shared,
         flavor: NativeMultiplayerClient.Flavor = .selfHost, legacy:NativeLegacyWorldConnection?=nil,
         installedWorld: InstalledWorld? = nil, selectDiscOnOpen: Bool = false, updateCharactersFromDisc: Bool = false,
         updateEngineSoundsFromDisc: Bool = false, updateWeatherFromDisc: Bool = false, finishStagedUpdate: Bool = false,
         finishStagedRoomUpdate: Bool = false,saveOriginalSourceFromDisc:Bool=false) {
        self.installedWorld = installedWorld
        self.finishStagedUpdate = finishStagedUpdate && installedWorld == .offline
        self.finishStagedRoomUpdate = finishStagedRoomUpdate && installedWorld == .offline
        self.updateEngineSoundsFromDisc = updateEngineSoundsFromDisc && installedWorld == .offline
        self.updateWeatherFromDisc = updateWeatherFromDisc && installedWorld == .offline
        self.saveOriginalSourceFromDisc=saveOriginalSourceFromDisc && installedWorld == .offline
        self.selectDiscOnOpen = (selectDiscOnOpen || updateCharactersFromDisc || updateEngineSoundsFromDisc || updateWeatherFromDisc || saveOriginalSourceFromDisc) && installedWorld == .offline
        self.updateCharactersFromDisc = updateCharactersFromDisc && installedWorld == .offline
        self.server = server
        self.appSettings = settings
        self.network = NativeMultiplayerClient(server: networkServer ?? server, session:networkSession,flavor:flavor,legacy:legacy)
        self.gameplay = NativeGameplayClient(server: networkServer ?? server, session: networkSession)
        self.radio = installedWorld == nil ? NativeVehicleRadio(server:server) : NativeVehicleRadio(server:server,local:.forInstalledGameplay(),installedPacksOnly:true)
        let original:Bool = {if case .originalWorld=flavor{return true};return false}()
        self.hostedScenery = installedWorld != .offline && legacy == nil && !original
            ? NativeServerScenery.Loader(server: networkServer ?? server, configuration: networkSession.configuration)
            : nil
        let actionTime = NativeGameplayElapsedClock()
        self.offlineActionTime = actionTime
        if installedWorld == .offline {
            self.weapons = NativeWeaponState(policy: .installedOffline, clock: { actionTime.seconds })
        } else {
            self.weapons = NativeWeaponState(server: server, policy: legacy != nil ? .legacySAMP : original ? .originalWorld : .acknowledgedSelfHost)
        }
        self.audio = NativeGameAudio(server:server,installedOnly:installedWorld != nil)
        self.renderer = NativeWorldRenderer()
        super.init(nibName: nil, bundle: nil)
        renderer?.usesInstalledBrowserSkins = installedWorld == .multiplayer && legacy == nil
        if installedWorld == .multiplayer, legacy == nil, let origin = networkServer {
            renderer?.hostedPopulationConnection = (origin, { request, limit, completion in
                NativeBoundedResourceTask(request: request, maximumBytes: limit,
                    configuration: networkSession.configuration, completion: completion)
            })
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func viewDidLoad() {
        super.viewDidLoad()
        if installedWorld != nil { gameHUD.useOriginalGameplayMedia(tiles:[:]) }
        view.backgroundColor = .black
        if let renderer {
            renderer.view.isPaused = installedWorld != nil
            if installedWorld == .multiplayer {
                renderer.installedNetworkView = { [weak self] in
                    (playerPlaced: self?.installedServerPlaced == true, sceneVisible: self?.worldLoading.isHidden == true)
                }
            }
            renderer.view.accessibilityIdentifier = "gameplay.world"
            renderer.server = installedWorld == nil ? server : nil
            if network.legacy != nil {renderer.networkInterior=0}
            renderer.view.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(renderer.view)
            NSLayoutConstraint.activate([
                renderer.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                renderer.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
                renderer.view.topAnchor.constraint(equalTo: view.topAnchor),
                renderer.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)
            ])
            renderer.onStatus = { [weak self] text in self?.status.text = text }
            renderer.onActorSelectionChanged = { [weak self] state in self?.actorSelectionChanged(state) }
            if installedWorld == nil {
                renderer.loadNearby()
                renderer.loadModelIndex()
            }
        } else {
            status.text = "METAL IS UNAVAILABLE ON THIS DEVICE"
        }
        installHUD()
        if installedWorld == .offline {
            offlineDeathFade.frame = view.bounds
            offlineDeathFade.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            offlineDeathFade.backgroundColor = .black
            offlineDeathFade.isUserInteractionEnabled = false
            offlineDeathFade.accessibilityElementsHidden = true
            offlineDeathFade.alpha = 0
            view.addSubview(offlineDeathFade)
        }
        if installedWorld != nil { installWorldLoadingView() }
        settingsObserver = NotificationCenter.default.addObserver(forName: NativeAppSettings.didChange,
            object: nil, queue: .main) { [weak self] notification in
                guard let self, notification.object as? NativeAppSettings === self.appSettings else { return }
                self.applyAppSettings()
            }
        applyAppSettings()
        audio.prepare()
        renderer?.weatherAudio = audio.weather
        renderer?.onCollision = { [weak self] speed in self?.audio.collision(severity: speed) }
        renderer?.onLand = { [weak self] in
            guard let self,self.renderer?.hasOriginalFootAnimation != true else {return}
            self.audio.land()
        }
        renderer?.onFootstep = { [weak self] kind in
            guard let self,let renderer=self.renderer else {return}
            self.audio.footstep(kind,material:renderer.groundMaterial,surface:renderer.groundSurface,wading:renderer.isWading)
        }
        renderer?.onSplash = { [weak self] in
            guard let self, self.renderer?.playsOriginalDiveSound != true else { return }
            self.audio.land(water: true)
        }
        renderer?.onVehicleExplosion = { [weak self] _ in self?.audio.explosion(weapon:51) }
        renderer?.canSimulateUnoccupiedVehicle = { [weak self] id in
            guard let self else{return false}
            return self.installedWorld == .offline || self.network.canSimulateUnoccupiedVehicle(id)
        }
        renderer?.onVehicleMove = { [weak self] id, state in
            guard let self else { return }
            if self.installedWorld == .offline {
                guard let moved = self.renderer?.installedParkedState(for: id),
                      let index = self.offlineVehicles.firstIndex(where: { $0.id == id }) else { return }
                self.offlineVehicles[index] = moved
                if id.hasPrefix("zgta-original-parked/") { self.relocatedOfflineVehicles[id] = moved }
            } else {
                if self.network.legacy is NativeSAMPWorldConnection {
                    guard let exact=self.renderer?.unoccupiedVehicleState(id)else{return}
                    self.network.sendVehicleMove(id,state:exact)
                }else{self.network.sendVehicleMove(id, state: state)}
            }
        }
        renderer?.onInstalledTrafficDisplaced = { [weak self] vehicle in
            guard let self, self.installedWorld == .offline else { return }
            self.offlineVehicles.append(vehicle)
        }
        renderer?.onContactAudio = { [weak self] collisions,body in self?.audio.vehicleContacts(collisions,body:body) }
        renderer?.onLocalImpact = { [weak self] value in self?.network.reportImpactDamage(value) }
        renderer?.onLocalHealth = { [weak self] value in self?.network.reportLocalHealth(value) }
        renderer?.onParachuteUsed = { [weak self] in
            guard let self else{return}
            if self.network.usesClientOwnedWeapons {_ = self.weapons.removeClientWeapon(46)}else{self.network.usedParachute()}
        }
        network.onFlightGear = { [weak self] parachute,jetpack in self?.renderer?.setFlightGear(parachute:parachute,jetpack:jetpack) }
        weapons.onChange = { [weak self] in
            guard let self else { return }
            if self.guardWeapon != self.weapons.selected {self.audio.cancelReload();self.guardWeapon=self.weapons.selected;self.touchMeleeGuard=false}
            self.renderer?.equippedWeapon = self.weapons.selected
            if self.network.usesClientOwnedWeapons,let renderer=self.renderer {
                renderer.setFlightGear(parachute:self.weapons.weapons.contains{$0.id==46},jetpack:renderer.wearingJetpack)
            }
            self.updateWeaponHUD()
        }
        weapons.onNeedsRefresh = { [weak self] in self?.gameplay.refresh() }
        weapons.onNeedsResync = { [weak self] in
            guard let self else { return }
            // The transport owns the initial baseline deadline. The shorter
            // inventory timeout protects unsettled writes in an accepted session.
            guard self.network.usesClientOwnedWeapons || self.network.state == .ready else { return }
            self.network.requestInventoryResync()
        }
        network.onInventoryConnection = { [weak self] nonce in
            guard let self else{return}
            if self.network.legacy == nil && !self.network.usesOriginalWorldProtocol {
                self.renderer?.setSelfhostBreathConnection(nonce)
            }
            self.renderer?.setVehicleCouplingConnection(nonce)
            self.weaponCycle.disconnected()
            self.gameplay.inventoryConnection=nonce
            self.weapons.setConnection(nonce)
            self.renderer?.cancelWeaponInput();self.renderer?.cancelReloadAnimation();self.audio.cancelReload()
        }
        network.onCouplings = { [weak self] links,revision,connection in
            guard let self,self.network.inventoryConnection==connection else{return}
            self.renderer?.applyVehicleCouplings(links,revision:revision,connection:connection)
            self.updateAuxiliaryControls()
        }
        renderer?.onCouplingRequest = { [weak self] request in self?.requestVehicleCoupling(request) ?? false }
        network.onInventory = { [weak self] state in self?.weapons.apply(state) }
        network.onOriginalGuns = { [weak self] rows,back in _ = self?.weapons.applyOriginalGuns(rows,back:back) }
        network.onOriginalCommand = { [weak self] in self?.renderer?.receiveTrafficCrews($0) }
        network.onAuthenticationRequired = { [weak self] in self?.status.text="SIGN IN TO THE ORIGINAL SERVER AGAIN TO CONTINUE" }
        (network.legacy as? NativeSAMPWorldConnection)?.onRequestedVehicleExit = { [weak self] release in
            self?.renderer?.requestServerVehicleExit(release) ?? false
        }
        (network.legacy as? NativeSAMPWorldConnection)?.supportedObjectRoot = { [weak self] id in
            self?.renderer?.legacySupportedObjectRoot(id)
        }
        network.onLegacyEvent = { [weak self] in self?.receiveLegacyEvent($0) }
        network.onOriginalVehicleHit = { [weak self] in _ = self?.renderer?.receiveOriginalVehicleHit($0) }
        network.onOriginalHit = { [weak self] in self?.receiveOriginalHit($0) }
        network.onOriginalEvent = { [weak self] event,packet in self?.receiveOriginalEvent(event,packet:packet) }
        network.onOriginalHitResult = { [weak self] result,hit in
            guard let self else{return}
            if result.startBurning{_=self.originalEffects.light(by:hit.source)}
            if result.startGas{self.originalEffects.whiff(by:hit.source)}
            if result.douse{self.originalEffects.douse(0.3)}
        }
        if installedWorld == .offline {
            renderer?.onLocalDamage = { [weak self] amount, weapon in
                guard let self, amount.isFinite, amount > 0, self.network.health > 0 else { return }
                // The original jetpack task remains equipped on the ground and rejects fall injuries until dropped.
                if weapon == 54, self.renderer?.wearingJetpack == true { return }
                let bypassArmour = weapon == 53 || weapon == 54
                self.applyOfflineVitals(self.currentOfflineVitals.damaging(amount, bypassArmour: bypassArmour))
                if weapon == 3 { self.audio.meleeHit(weapon: weapon) }
            }
        } else if network.usesOriginalWorldProtocol {
            renderer?.onLocalDamage = { [weak self] damage,weapon in
                guard let self else{return};_=self.network.applyOriginalDamage(.init(damage:damage,weapon:weapon,quiet:true),context:.init(swimming:self.renderer?.swimming==true))
            }
        }else if network.legacy != nil {
            network.resolveLegacyBullet = { [weak self] in self?.renderer?.resolveLegacyBullet($0) }
            network.resolveLegacyVehicleBullet = { [weak self] in self?.renderer?.resolveLegacyVehicleBullet($0) }
            network.onLegacyVehicleHit = { [weak self] in self?.renderer?.receiveLegacyVehicleHit($0) }
            renderer?.onLocalDamage = { [weak self] damage,weapon in
                _=self?.network.reportLegacyDamage(damage,weapon:weapon)
            }
            renderer?.onLocalFatal = {[weak self] weapon in _=self?.network.reportLegacyFatal(weapon:weapon)}
        }
        if let legacy=network.legacy as?NativeSAMPWorldConnection {
            legacy.remoteDriverRoot = { [weak self] in self?.renderer?.legacyRemoteDriverRoot($0) }
            legacy.weaponDamage = { [weak self] in self?.weapons.damage(for:$0) }
            legacy.meleeIntensity = { [weak self] weapon,attack,aside in
                self?.renderer?.legacyMeleeIntensity(weapon:weapon,attack:attack,aside:aside)
            }
        }
        network.onProjectiles = { [weak self] rows in self?.renderer?.synchronizeProjectiles(rows) }
        network.onBlast = { [weak self] weapon, position in
            guard let self, self.installedWorld != .offline else { return }
            self.renderer?.showBlast(weapon:weapon,position:position)
            let distance = self.renderer.map { simd_distance($0.position,position) } ?? 0
            self.audio.explosion(weapon:weapon,distance:distance)
        }
        renderer?.onInstalledBlast = { [weak self] weapon, position in
            guard let self, let renderer = self.renderer else { return }
            self.audio.explosion(weapon: weapon, distance: simd_distance(renderer.position, position))
        }
        network.onWeaponSound = { [weak self] weapon in self?.audio.shot(weapon:weapon) }
        network.onOriginalShot = {[weak self] shot in self?.renderer?.receiveOriginalShot(shot)}
        network.onAcceptedStrike = {[weak self] strike in self?.renderer?.receiveAcceptedStrike(strike)}
        renderer?.onSpatialWeaponShot = {[weak self] weapon,position in self?.audio.shot(weapon:weapon,at:position)}
        renderer?.onRemoteGunAudio = {[weak self] event in self?.audio.remoteGun(event)}
        renderer?.onBulletPass = {[weak self] event in
            switch event {
            case .sound(let sound):self?.audio.bulletPass(sound)
            case .preload(let samples):self?.audio.preloadBulletPass(samples)
            }
        }
        audio.preloadBulletPass()
        renderer?.equippedWeapon = weapons.selected
        renderer?.onFootWeaponShot = { [weak self] weapon, left in
            self?.consumeFootWeaponShot(weapon: weapon, left: left) ?? false
        }
        renderer?.onReloadTaskCancelled = { [weak self] in self?.audio.cancelReload() }
        renderer?.onFootAimCancelled = { [weak self] in self?.setAiming(false) }
        renderer?.onVehicleLostInWater = { [weak self] in self?.completeVehicleExit(water:true) }
        renderer?.onVehicleWrecked = { [weak self] in self?.completeVehicleExit(wrecked:true) }
        renderer?.onBikeEjection = { [weak self] event in self?.completeVehicleExit(ejection:event) }
        renderer?.onMeleeSwing = { [weak self] weapon in self?.audio.swing(weapon:weapon) }
        renderer?.onFootMeleeHit = { [weak self] event in self?.consumeFootMeleeHit(event) ?? false }
        renderer?.onMeleeGroundTarget = { [weak self] probe in
            guard let self,let renderer=self.renderer else{return false}
            return NativeMeleeTargeting.groundTarget(probe:probe,candidates:self.meleeCandidates,
                visible:renderer.hasClearShot) != nil
        }
        network.onConnectionState = { [weak self] state in self?.connectionChanged(state) }
        network.onHostedScenery = { [weak self] revision in self?.updateHostedScenery(revision) }
        network.onStatus = { [weak self] text in
            guard let self else { return }
            if self.installedWorld == .multiplayer, self.installedWorldReady,
               !self.installedServerPlaced, !self.worldLoading.isHidden,
               let legacy = self.network.legacy as? NativeSAMPWorldConnection {
                if let failure = legacy.client.terminalJoinFailure {
                    self.worldLoading.joinFailed(failure)
                    self.pauseAfterTerminalError()
                } else {
                    self.worldLoading.report(text)
                }
            }
            if self.installedWorld == .multiplayer, self.network.usesOriginalWorldProtocol,
               self.network.isReady, !self.installedServerPlaced, text.hasPrefix("ONLINE AS ") {
                self.status.text = text + " · WAITING FOR SERVER SPAWN"
            } else {
                self.status.text = text
            }
            if let legacy = self.network.legacy as? NativeSAMPWorldConnection,
               legacy.client.state == .failed {
                self.players.text = text
                self.players.isHidden = false
            }
        }
        network.onPresence = { [weak self] count, names in
            guard let self else { return }
            if let legacy = self.network.legacy as? NativeSAMPWorldConnection,
               legacy.client.lastFailure != nil, legacy.client.state != .spawned { return }
            let countText = "\(count) PLAYER\(count == 1 ? "" : "S") ONLINE"
            let roster = names.prefix(3).joined(separator: ", ")
            self.players.text = names.count > 1 ? countText + "  ·  " + roster : countText
        }
        network.onPlayers = { [weak self] players in
            guard let self else {return}
            self.renderer?.remoteServerTimeOffsetMilliseconds=self.network.serverTimeOffsetMilliseconds
            self.renderer?.remotePlayers=players
        }
        network.onAmbientPedestrianConfiguration = {[weak self]level,paths in
            self?.renderer?.configureAmbientPedestrians(level:level,paths:paths)
        }
        network.onReleasedTrafficDriver = {[weak self]car,id,skin,seed in
            self?.renderer?.receiveReleasedTrafficDriver(car:car,id:id,skin:skin,seed:seed)
        }
        network.onAmbientPedestrianEvent = {[weak self]event,serverNow,received in
            self?.renderer?.receiveAmbientPedestrians(event,serverNow:serverNow,received:received)
        }
        network.onAmbientTrafficConfiguration = {[weak self]level,roads in
            self?.renderer?.configureAmbientTraffic(level:level,roads:roads)
        }
        network.onAmbientTrafficEvent = {[weak self]event,serverNow,received in
            self?.renderer?.receiveAmbientTraffic(event,serverNow:serverNow,received:received)
        }
        network.onChat = { [weak self] lines in
            self?.chatFeed.text = lines.suffix(3).joined(separator: "\n")
            self?.chatFeed.isHidden = lines.isEmpty
            self?.chatPanel?.update(lines)
        }
        network.onVehicles = { [weak self] vehicles in self?.renderer?.remoteVehicles = vehicles }
        network.onVehicleCondition = { [weak self] id, health, damage in
            self?.renderer?.observeNetworkVehicleCondition(id:id,health:health,appearance:damage)
        }
        network.onVehicleRemoved = { [weak self] id in self?.vehicleRemoved(id) }
        network.onEnter = { [weak self] id, okay in
            guard let self else { return }
            guard okay, let vehicle = self.network.vehicles[id] else {
                self.status.text = "VEHICLE ACCESS DENIED"
                return
            }
            let placed = self.network.serverPlacingLegacyDriver
            if placed, self.renderer?.finishServerSeatPlacement(vehicle: id, seat: 0) == true { return }
            guard self.admitInstalledSeat(vehicle, seat: 0) else { return }
            if placed, self.currentVehicle != nil { self.renderer?.revokeVehicleForServerPlacement() }
            self.enterAsDriver(vehicle, serverPlacement: placed)
        }
        network.onPassengerEnter = { [weak self] id,seat,accepted in
            guard let self,let renderer=self.renderer else{return}
            if !accepted {
                if self.currentVehicle?.id==id,renderer.isPassenger {
                    renderer.revokePassenger();self.currentVehicle=nil;self.setDrivingControls(false)
                    self.vehicleButton.setTitle("ENTER CAR",for:.normal);self.gameHUD.updateVehicle(name:nil,speed:0);self.radio.stop()
                }
                self.status.text="PASSENGER SEAT UNAVAILABLE";return
            }
            if self.network.serverPlacedLegacyPassenger,
               renderer.finishServerSeatPlacement(vehicle: id, seat: seat) { return }
            guard let vehicle = self.network.vehicles[id], self.admitInstalledSeat(vehicle, seat: seat) else { return }
            if self.network.legacy != nil, self.currentVehicle != nil {
                renderer.revokeVehicleForServerPlacement()
                self.currentVehicle = nil
                self.setDrivingControls(false)
                self.vehicleButton.setTitle("ENTER CAR", for: .normal)
                self.gameHUD.updateVehicle(name: nil, speed: 0)
                self.radio.stop()
            }
            guard renderer.enterPassenger(vehicle, seat: seat, kind: self.vehicleModelType(vehicle), serverPlacement: self.network.serverPlacedLegacyPassenger) else {
                self.network.sendPassengerExit(renderer.position, heading: renderer.direction, notifyLegacyExit: false)
                self.status.text = "PASSENGER RESOURCES ARE NOT READY"
                return
            }
            self.cancelTrafficApproach()
            self.currentVehicle=vehicle;self.vehicleButton.setTitle("EXIT CAR",for:.normal)
            self.audio.cancelReload()
            self.status.text="PASSENGER · \(self.vehicleModelName(vehicle).uppercased())"
            self.gameHUD.updateVehicle(name:self.vehicleModelName(vehicle),speed:0);self.setDrivingControls(true)
            self.radio.enter(model:Int(vehicle.code.split(separator:".").first ?? "") ?? 0)
            self.updateRadioControl()
        }
        network.onTeleport = { [weak self] point, heading in
            self?.receiveNetworkPosition(point, heading: heading, ground: false)
        }
        network.onGroundTeleport = { [weak self] point, heading in
            self?.receiveNetworkPosition(point, heading: heading, ground: true)
        }
        network.onEnvironment = { [weak self] weather, shift, hold in
            guard let self else{return}
            if self.network.legacy != nil{self.renderer?.setLegacyWeather(weather)}
            else if self.network.usesOriginalWorldProtocol{self.renderer?.setWeatherOverride(weather)}
            else if let weather{self.renderer?.setWeather(weather)}
            if let shift { self.renderer?.dayShift = shift }
            self.renderer?.dayHold = hold
        }
        network.onVitals = { [weak self] health, armour in
            if health <= 0 { self?.resetControls();self?.audio.cancelReload() }
            self?.renderer?.health = health
            self?.vitals.text = "HEALTH \(health)  ·  ARMOUR \(armour)"
            self?.gameHUD.updateVitals(health: health, armour: armour)
            self?.attackButton.setTitle(health == 0 ? "RESPAWN" :
                                          (self?.usingPistol == true ? "FIRE" : "HIT"), for: .normal)
            self?.updateAuxiliaryControls()
            if let self, self.installedWorld == .offline, health == 0 {
                self.status.text = "WASTED"
                self.offlineDamageRemainder = 0
                self.saveOfflinePosition()
            }
        }
        network.onRespawn = { [weak self] in self?.finishRespawn() }
        network.onIncomingHit = { [weak self] hit in self?.renderer?.receiveHit(hit) }
        gameplay.onState = { [weak self] state in
            guard let self else { return }
            self.network.syncVitals(from: state)
            if let inventory = state["weaponInventory"] as? [String: Any] {
                self.weapons.apply(inventory)
                self.weaponPanel?.update(inventory, cash: (state["cash"] as? NSNumber)?.intValue ?? 0,
                                         onFoot: self.currentVehicle == nil)
            }
            self.gameHUD.updateWorld(state: state)
            if let amount = state["cash"] as? NSNumber { self.gameHUD.updateCash(amount.intValue) }
            if let wanted = state["wanted"] as? NSNumber { self.gameHUD.updateWanted(wanted.intValue) }
            self.gameplayPanel?.update(state)
            self.showObjective(state)
            self.updateRadarTarget(state)
            self.updateNearbyMissionAction(state)
            self.maybeAdvanceCheckpoint(state)
        }
        gameplay.onResult = { [weak self] result in self?.status.text = result.uppercased() }
        radio.onStatus = { [weak self] message in self?.status.text = message;self?.updateRadioControl() }
        configureLegacyArtwork()
        if installedWorld == nil {
            startGameConnection()
            gameHUD.radar.loadMap(server: server)
            gameHUD.loadFont(server: server)
            gameHUD.loadWeaponIcon(server: server, weapon: 0)
        }
        NotificationCenter.default.addObserver(self, selector: #selector(applicationResigned), name: UIApplication.willResignActiveNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(applicationReturned), name: UIApplication.didBecomeActiveNotification, object: nil)
        if installedWorld != nil { startMouseDiscovery() }
        NotificationCenter.default.addObserver(self, selector: #selector(controllerChanged), name: .GCControllerDidConnect, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(controllerChanged), name: .GCControllerDidDisconnect, object: nil)
        let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
        link.add(to: .main, forMode: .common)
        displayLink = link
        applyAppSettings()
    }

    private func startGameConnection() {
        guard !gameStopped, !networkStarted, installedWorld != .offline else { return }
        networkStarted = true
        players.text = "CONNECTING TO MULTIPLAYER"
        players.isHidden = false
        network.connect()
        network.setApplicationActive(applicationActive)
        gameplay.refresh()
    }

    private static let originalSourceStore=NativeOriginalSourceStore(root:NativeResourceProfile.current.root(.originalSources))

    private func retainedOriginalSourceForInstalledWorld()throws->NativeOriginalSourceStore.Retained? {
        if let sourceID=try NativeISOGeographicSection.installedOriginalSourceID(in:NativeResourceStore.shared.root) {
            return try Self.originalSourceStore.retained(sourceID:sourceID)
        }
        return nil
    }

    private func loadInstalledWorld(from url: URL?) {
        guard !gameStopped, installation == nil, !installedWorldReady, let renderer,
              let device = renderer.view.device else { return }
        let operation = NativeISOExtraction.Cancellation()
        let store = NativeResourceStore.shared
        let usePersonalResources = installedWorld == .offline
        let updateSounds = updateEngineSoundsFromDisc
        let updateCharacters = updateCharactersFromDisc
        let updateWeather = updateWeatherFromDisc
        let installsFullWorld = !updateCharacters && !updateSounds && !updateWeather && !saveOriginalSourceFromDisc
        let finishingRooms = url == nil && finishStagedRoomUpdate
        let finishingUpdate = url == nil && (finishStagedUpdate || finishingRooms)
        installation = operation
        installationIssue = nil
        status.text = url == nil ? "OPENING INSTALLED STREETS" : "OPENING ORIGINAL DISC"
        worldLoading.show(title: url == nil && !finishingUpdate ? "LOADING SAN ANDREAS" : "INSTALLING GAME FILES",
                          detail: url == nil ? "Checking your saved installation…" : "Reading your original disc…")
        Self.installationQueue.async { [weak self] in
            let showArtwork: (NativeISOGeographicSection.LoadingArtwork) -> Void = { [weak self] artwork in
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.installation === operation, !operation.isCancelled else { return }
                    self.worldLoading.setArtwork(artwork)
                }
            }
            func showInstalledArtwork() {
                if let artwork = try? NativeISOGeographicSection.installedLoadingArtwork(in: store.root) { showArtwork(artwork) }
            }
            showInstalledArtwork()
            var identifiedISO: NativeRawResourceStore.IdentifiedISO?
            var retainedOriginal:NativeOriginalSourceStore.Retained?
            var sourceISOURL=url
            let result = Result { () throws -> (NativeInstalledWorldSection, NativeInstalledWalkAvatar, String?) in
                var region: NativeISORegionInstallation.Region
                let actor: NativeISOAvatarInstallation.Avatar
                var warning: String?
                let progress: (String) -> Void = { [weak self] text in
                    DispatchQueue.main.async {
                        guard let self, self.installation === operation else { return }
                        self.status.text = text
                        self.worldLoading.report(text)
                    }
                }
                if let url {
                    retainedOriginal=try NativeISOExtraction.withCoordinatedRead(of:url) { coordinated in
                        let source=coordinated.resolvingSymlinksInPath()
                        let reader=try NativeISOExtraction(source:source,cancellation:operation)
                        let names=Set(try reader.gameResources().map{$0.path.lowercased()})
                        guard names.contains("models/gta3.img"),names.contains("anim/ped.ifp"),names.contains("data/gta.dat") else {
                            throw NativeISOExtraction.Failure.invalid("This image does not contain the supported original PC game resources.")
                        }
                        var lastReport:Double=0
                        return try Self.originalSourceStore.retain(source,check:{try operation.check()},progress:{ value in
                            let now=ProcessInfo.processInfo.systemUptime
                            if now-lastReport>=0.15 || value.completed==value.total {
                                lastReport=now
                                let percent=Int(Double(value.completed)*100/Double(max(1,value.total)))
                                progress("Saving the original source for future updates… \(percent)%")
                            }
                        })
                    }
                } else if !installsFullWorld {
                    retainedOriginal=try self?.retainedOriginalSourceForInstalledWorld()
                    guard retainedOriginal != nil else{throw NativeISOExtraction.Failure.invalid("This older installation needs its original ISO once to save the source for future local updates. Existing game files are preserved.")}
                }
                if let retainedOriginal {
                    if !installsFullWorld,let expected=try NativeISOGeographicSection.installedOriginalSourceID(in:store.root),
                       expected != retainedOriginal.sourceID {
                        throw NativeISOExtraction.Failure.invalid("This update needs the same original image used by the installed world. Existing game files are preserved.")
                    }
                    sourceISOURL=retainedOriginal.url
                    identifiedISO = .init(stamp:retainedOriginal.fileStamp,sha256:retainedOriginal.sourceID)
                }
                if let url=sourceISOURL, installsFullWorld {
                    let installed = try NativeISOWalkingWorldInstallation.install(from: url, store: store, cancellation: operation,
                        requirePlayableAvatar: true, pagingGeometry: true, completeExterior: true,
                        loadingArtwork: showArtwork, onIdentifiedISO: { identifiedISO = $0 }, verifiedISO:identifiedISO, progress: progress)
                    showInstalledArtwork()
                    region = installed.region
                    actor = try installed.avatar.get()
                } else {
                    if let url=sourceISOURL, updateCharacters {
                        try NativeISOGeographicSection.updateInstalledPedestrians(from: url, store: store,
                            cancellation: operation, progress: progress)
                        try NativeISOGeographicSection.updateInstalledCombat(from: url, store: store,
                            cancellation: operation, progress: progress)
                        do {
                            warning = try NativeISOGeographicSection.updateInstalledRetailStock(from: url, store: store,
                                cancellation: operation, progress: progress)
                        } catch NativeISOExtraction.Failure.cancelled {
                            throw NativeISOExtraction.Failure.cancelled
                        } catch {
                            warning = "Some original multiplayer objects could not be installed. " + error.localizedDescription
                        }
                    }
                    let installed: NativeISORegionInstallation.Region?
                    if finishingRooms {
                        installed = try NativeISOGeographicSection.finishStagedRoomUpdate(in: store,
                            pagingGeometry: true, cancellation: operation, progress: progress)
                    } else {
                        installed = try NativeISORegionInstallation.loadWalkingCoverage(from: store, pagingGeometry: true,
                            requirePlayableRecovery: true, finishingStagedUpdate: finishingUpdate,
                            cancellation: operation, loadingArtwork: showArtwork, progress: progress, onMissingExtension: { issue in
                            warning = "Some installed streets need repair. " + issue.localizedDescription
                        })
                    }
                    guard let installed else { throw NativeISOExtraction.Failure.invalid("Select your original San Andreas PC disc image to install the streets and character on this device.") }
                    guard let receipt = installed.walkingAvatarReceipt else {
                        throw NativeISOExtraction.Failure.invalid("This installation has no verified character. Select your original disc image to install it.")
                    }
                    region = installed
                    actor = try NativeISOAvatarInstallation.restore(receipt)
                }
                if let url=sourceISOURL,updateWeather {
                    guard let base=region.originalWeather else {throw NativeISOExtraction.Failure.invalid("Install the original world weather before updating it.")}
                    region.originalWeather=try NativeISOGeographicSection.updateInstalledWeather(from:url,base:base,in:store.root,cancellation:operation,progress:progress)
                } else {
                    region.originalWeather=NativeISOGeographicSection.updatedWeather(for:region.originalWeather,in:store.root) ?? region.originalWeather
                }
                region.cullZones=NativeISOGeographicSection.updatedCullZones(for:region.cullZones,weather:region.originalWeather,in:store.root)
                // Code-only launches with current weather do no source work.
                // An older typed weather pack can be upgraded from the durable
                // local image without a picker, world rebuild or Mac server.
                if url==nil,!updateWeather,let weather=region.originalWeather,
                   !weather.hasWindDirection || region.cullZones==nil {
                    do {
                        let local:NativeOriginalSourceStore.Retained?
                        if let id=try NativeISOGeographicSection.installedOriginalSourceID(in:store.root) {
                            local=try Self.originalSourceStore.retained(sourceID:id)
                        } else {local=nil}
                        if let local {
                            progress("Updating original weather from saved game files…")
                            let upgraded=try NativeISOGeographicSection.updateInstalledWeather(from:local.url,base:weather,
                                in:store.root,cancellation:operation,progress:progress)
                            region.originalWeather=upgraded
                            region.cullZones=NativeISOGeographicSection.updatedCullZones(for:region.cullZones,weather:upgraded,in:store.root)
                        }
                    } catch NativeISOExtraction.Failure.cancelled {throw NativeISOExtraction.Failure.cancelled}
                    catch {
                        warning=[warning,"The saved weather source needs repair. Your existing world is still available."].compactMap{$0}.joined(separator:"\n")
                    }
                }
                guard !operation.isCancelled else { throw NativeISOExtraction.Failure.cancelled }
                typealias Installation = NativeISORegionInstallation
                var interiors: [String: Installation.Region] = [:]
                for original in Installation.OriginalInterior.supported {
                    do {
                        if original.id == Installation.OriginalInterior.house.id, let issue = region.houseImportIssue {
                            warning = [warning, "The Johnson house could not be installed. " + issue].compactMap { $0 }.joined(separator: "\n")
                        } else {
                            interiors[original.id] = try Installation.loadOriginalInterior(from: store,
                                receipt: region.receipt(for: original), original: original,
                                pagingGeometry: true, cancellation: operation)
                        }
                    } catch NativeISOExtraction.Failure.cancelled {
                        throw NativeISOExtraction.Failure.cancelled
                    } catch {
                        let issue = "The installed " + original.name + " requires repair. " + error.localizedDescription
                        warning = [warning, issue].compactMap { $0 }.joined(separator: "\n")
                    }
                }
                let sounds: NativeOriginalVehicleSFX.Library?
                if let url=sourceISOURL, updateSounds {
                    guard let base = region.installedVehicleSFX else { throw NativeISOExtraction.Failure.invalid("Install the original vehicle sounds before updating them.") }
                    sounds = try NativeISOGeographicSection.updateInstalledEngineSounds(from:url,base:base,in:store.root,cancellation:operation,progress:progress)
                } else {
                    sounds = NativeISOGeographicSection.updatedEngineSounds(for:region.installedVehicleSFX,in:store.root)
                }
                progress("Preparing nearby scenery and character models…")
                var personalResources = NativePersonalModLibrary.OfflineResources.empty
                if usePersonalResources {
                    do {
                        let library = NativePersonalModLibrary(root: NativeResourceProfile.current.root(.personalMods))
                        personalResources = try library.offlineResources()
                    } catch {
                        let issue = "Could not read the offline mod profile. Using installed scenery."
                        warning = [warning, issue].compactMap { $0 }.joined(separator: "\n")
                    }
                }
                let section = try NativeInstalledWorldSection(region: region, device: device, streaming: true,
                    interiors: interiors, updatedEngineSounds: sounds, deferExteriorUpload: true,
                    personalResources: personalResources, cancellation: operation)
                try operation.check()
                let animations = try personalResources.animationLibrary(over: actor.library, cancellation: operation)
                let avatar = try NativeInstalledWalkAvatar(source: actor.withAnimationLibrary(animations), device: device,
                                                          personalResources: personalResources, cancellation: operation)
                if let retainedOriginal {
                    try NativeISOGeographicSection.bindInstalledOriginalSource(retainedOriginal.sourceID,in:store.root)
                    try Self.originalSourceStore.activate(retainedOriginal)
                }
                return (section, avatar, warning)
            }
            DispatchQueue.main.async { [weak self, identifiedISO, sourceISOURL] in
                guard let self, self.installation === operation, !self.gameStopped else { return }
                let finish = { [weak self] (radioWarning: String?) in
                    guard let self, self.installation === operation, !self.gameStopped,
                          let renderer = self.renderer else { return }
                    self.installation = nil
                    do {
                        let (section, avatar, warning) = try result.get()
                        guard !operation.isCancelled else { throw NativeISOExtraction.Failure.cancelled }
                        let savedState = self.installedWorld == .offline ? NativeInstalledWalkResume.read(from: store.root) : .missing
                        let saved = savedState.position
                        let playerMode = NativeInstalledPlayerMode(offline: self.installedWorld == .offline,
                                                                 legacySAMP: self.network.legacy is NativeSAMPWorldConnection)
                        try renderer.beginInstalledGameplay(section: section, avatar: avatar, resuming: saved, playerMode: playerMode)
                        if let session = self.network.legacy as? NativeSAMPWorldConnection {
                            let catalog = try section.bindInstalledResources(to: session, avatar: avatar)
                            try renderer.useInstalledLegacySkinCatalog(catalog)
                        }
                        self.applyOriginalGameplayMedia(section)
                        let originalFirearms = section.installedFirearms.compactMap { id, variants in
                            let installedDetonator = id == 40 && self.installedWorld == .offline && section.heldWeapons[id] != nil
                            return renderer.hasInstalledFirearmAnimation(id) || installedDetonator ? variants.first { $0.skill == 1 } : nil
                        }
                        self.weapons.useInstalledPresentation(originalFirearms.map(self.installedFirearmPresentation))
                        if self.network.legacy != nil {
                            renderer.enableInstalledUnarmedMelee()
                            let melee = section.installedMeleeWeapons.values.filter {
                                $0.id != 0 && renderer.hasInstalledMeleeAnimation($0.id)
                            }
                            self.weapons.useInstalledPresentation(melee.map { weapon in
                                .init(id:weapon.id,name:weapon.name,model:weapon.model,range:weapon.definition.range,
                                      capacity:0,interval:0,animation:weapon.definition.combo.group,fireKind:"MELEE")
                            })
                            var definitions: [NativeOriginalWorldArsenal.Definition] = originalFirearms.map { row in
                                .init(id:row.id,slot:row.slot,capacity:row.capacity,kind:row.fireKind,
                                      wait:0,reload:row.fireKind == "AREA_EFFECT" ? row.originalReloadDelay
                                          : (renderer.installedReloadDuration(row.id) ?? row.interval))
                            }
                            definitions += melee.map { .init(id:$0.id,slot:$0.slot,capacity:0,kind:"MELEE",wait:0,reload:0) }
                            if renderer.hasInstalledMeleeAnimation(0) {
                                definitions.append(.init(id:0,slot:0,capacity:0,kind:"MELEE",wait:0,reload:0))
                            }
                            _ = self.weapons.installLegacyWeaponDefinitions(definitions)
                        }
                        if self.network.legacy == nil { self.network.setLocalSkin(avatar.source.modelID) }
                        self.waitingForInstalledPlay = self.selectDiscOnOpen && url != nil
                        self.installedWorldReady = true
                        if let session = self.network.legacy as? NativeSAMPWorldConnection {
                            self.applyLegacyWeaponSkills(session.client.localWeaponSkills)
                        }
                        self.updateAuxiliaryControls()
                        self.updateWeaponHUD()
                        renderer.view.isAccessibilityElement = true
                        renderer.view.accessibilityLabel = section.summary
                        self.lastWrittenPosition = saved
                        self.frameClock.reset()
                        self.previousAudioPosition = nil
                        if self.installedWorld == .offline, let vitals = saved?.vitals {
                            self.applyOfflineVitals(vitals)
                        }
                        self.gameHUD.updateVitals(health: self.network.health, armour: self.network.armour)
                        if self.installedWorld == .offline {
                            let missingSectors = section.hasUnavailableWorldSectors
                            let canSave = savedState != .unavailable && NativeInstalledWalkResume.permitsSaving(
                                hasUnavailableSectors: missingSectors,
                                previous: saved, restoredPrevious: renderer.restoredInstalledWalkResume)
                            self.offlineSaveState = canSave ? .waitingForFrame : .disabled
                            if missingSectors {
                                self.status.restingText = "Repair Game Files before saving offline progress."
                            } else if savedState == .unavailable {
                                self.status.restingText = "Your offline save could not be read. Offline saving is paused."
                            } else if !canSave {
                                self.status.restingText = "Your saved location is unavailable. Offline saving is paused."
                            }
                            if avatar.source.peers[0] != nil { _ = renderer.setLocalSkin(0) }
                            renderer.enableInstalledCivilianPopulation()
                            renderer.enableInstalledUnarmedMelee()
                            let originalMelee = section.installedMeleeWeapons.values.filter {
                                $0.id != 0 && renderer.hasInstalledMeleeAnimation($0.id)
                            }
                            self.weapons.useInstalledPresentation(originalMelee.map { weapon in
                                .init(id: weapon.id, name: weapon.name, model: weapon.model, range: weapon.definition.range,
                                    capacity: 0, interval: 0, animation: weapon.definition.combo.group, fireKind: "MELEE")
                            })
                            let meleeInventory: [NativeOriginalWorldArsenal.Definition] = originalMelee.map {
                                .init(id: $0.id, slot: $0.slot, capacity: 0, kind: "MELEE", wait: 0, reload: 0)
                            }
                            self.weapons.configureOfflineArsenal(originalFirearms.map { row in
                                .init(id: row.id, slot: row.slot, capacity: row.capacity, kind: row.fireKind,
                                      wait: 0, reload: row.fireKind == "AREA_EFFECT" ? row.originalReloadDelay
                                          : (renderer.installedReloadDuration(row.id) ?? row.interval))
                            } + meleeInventory)
                            if let inventory = saved?.inventory {
                                self.weapons.restoreOfflineRounds(inventory.weapons.map { ($0.id, $0.clip, $0.reserve) },
                                                                  selected: inventory.selected)
                            }
                            renderer.enableInstalledWeaponPickups(resuming: saved?.inventory?.pickups ?? [])
                            self.refreshInstalledParking(renderer)
                        } else if self.view.window != nil {
                            self.worldLoading.show(title: "JOINING MULTIPLAYER", detail: "Connecting to the multiplayer server…")
                            self.startGameConnection()
                        }
                        let notes = [warning, self.status.restingText, avatar.source.playerIssue, radioWarning].compactMap { $0 }
                        self.status.text = notes.isEmpty
                            ? (self.installedWorld == .offline ? "SAN ANDREAS" : "CONNECTING TO MULTIPLAYER")
                            : notes.joined(separator: "\n")
                    } catch {
                        renderer.endInstalledGameplay()
                        self.showInstallationIssue(Self.originalWorldErrorMessage(error), canImport: true)
                    }
                }
                guard let url=sourceISOURL, installsFullWorld, case .success = result, !operation.isCancelled else { finish(nil); return }
                let accessing = url.startAccessingSecurityScopedResource()
                let title = "Installing original vehicle radio"
                self.worldLoading.report(title + "…")
                NativeRawResourceStore.originalRadio.extractISO(url, cancellation: operation, identifiedISO: identifiedISO, progress: { [weak self] value in
                    guard let self, self.installation === operation, !operation.isCancelled else { return }
                    let fraction = value.totalBytes > 0 ? Float(Double(value.completedBytes) / Double(value.totalBytes)) : nil
                    self.worldLoading.report("\(title)\n\(value.phase)", fraction: fraction)
                }, completion: { result in
                    if accessing { url.stopAccessingSecurityScopedResource() }
                    switch result {
                    case .success: finish(nil)
                    case .failure(let error): finish("Vehicle radio requires repair. " + error.localizedDescription)
                    }
                })
            }
        }
    }

    private func refreshInstalledParking(_ renderer: NativeWorldRenderer) {
        guard installedWorld == .offline else { return }
        guard renderer.installedGameplayArea == 0 else {
            if offlineParkingFocus != nil || !renderer.remoteVehicles.isEmpty {
                for moved in renderer.hideInstalledExteriorParking() {
                    if let index = offlineVehicles.firstIndex(where: { $0.id == moved.id }) { offlineVehicles[index] = moved }
                    if moved.id.hasPrefix("zgta-original-parked/") { relocatedOfflineVehicles[moved.id] = moved }
                }
            }
            offlineParkingFocus = nil
            return
        }
        let focus = renderer.driving ? renderer.vehicleWirePosition : renderer.position
        if offlineParkingVehicleGeneration == renderer.installedVehicleGeneration,
           let previous = offlineParkingFocus, simd_distance_squared(previous, focus) < 32 * 32 { return }
        offlineParkingFocus = focus
        offlineParkingVehicleGeneration = renderer.installedVehicleGeneration
        let displacedPrefix = NativeInstalledTrafficPopulation.displacedVehiclePrefix
        offlineVehicles.removeAll { vehicle in
            guard vehicle.id.hasPrefix(displacedPrefix), vehicle.id != currentVehicle?.id else { return false }
            let point = renderer.installedParkedState(for: vehicle.id)?.position ?? vehicle.position
            guard simd_distance_squared(point, focus) > 140 * 140 else { return false }
            renderer.removeVehicle(id: vehicle.id)
            return true
        }
        let generated = "zgta-original-parked/"
        var vehicles = offlineVehicles.filter { !$0.id.hasPrefix(generated) }
        vehicles += renderer.installedParkedVehicles(near: focus).filter {
            $0.id != currentVehicle?.id && relocatedOfflineVehicles[$0.id] == nil
        }
        vehicles += relocatedOfflineVehicles.values.filter {
            $0.id != currentVehicle?.id && simd_distance_squared($0.position, focus) <= 140 * 140
        }
        if let currentVehicle, !vehicles.contains(where: { $0.id == currentVehicle.id }) { vehicles.append(currentVehicle) }
        // Retry only missing local starters at the existing focus and resource-generation gates.
        vehicles += renderer.makeInstalledParkedVehicles(near: focus, heading: renderer.direction, preserving: vehicles)
        offlineVehicles = vehicles
        renderer.remoteVehicles = registeredCars
    }

    private func receiveNetworkPosition(_ point: SIMD3<Float>, heading: Float?, ground: Bool) {
        let legacySeat = network.legacy is NativeSAMPWorldConnection && currentVehicle != nil
        if network.positionAcknowledgements || legacySeat {
            // The server has already revoked occupancy. An ordinary Exit
            // would emit stale reports and choose a different foot offset.
            renderer?.revokeVehicleForServerPlacement()
            currentVehicle=nil;setDrivingControls(false)
            vehicleButton.setTitle("ENTER CAR",for:.normal)
            gameHUD.updateVehicle(name:nil,speed:0);radio.stop()
            previousAudioPosition=nil
        }else if renderer?.isPassenger==true {
            network.sendPassengerExit(point,heading:heading ?? renderer?.direction ?? 0,notifyLegacyExit:false)
            renderer?.revokePassenger(at:point);currentVehicle=nil;setDrivingControls(false)
            vehicleButton.setTitle("ENTER CAR",for:.normal);gameHUD.updateVehicle(name:nil,speed:0);radio.stop()
        }
        resetControls()
        audio.cancelReload()
        if installedWorld == .multiplayer, let legacy = network.legacy as? NativeSAMPWorldConnection {
            placeLegacyServerPlayer(at: point, heading: heading, client: legacy.client, ground: ground)
        } else {
            _ = placeServerPlayer(at: point, heading: heading, ground: ground)
        }
    }

    private func placeLegacyServerPlayer(at point: SIMD3<Float>, heading: Float?, client: NativeSAMPClient, ground: Bool = false) {
        guard let renderer else { return }
        let area = renderer.networkInterior ?? 0
        pendingLegacySpawn = nil
        if client.state == .selecting || client.state == .spawning {
            // SetPlayerPos during class selection stages the preview, before admission.
            do {
                try renderer.placeInstalledNetworkPlayer(at: point, heading: heading, interior: area, ground: ground)
                legacyClassScenery = .placed
            } catch {
                legacyClassScenery = .unavailable
            }
            updateLegacyClassAdmission()
            return
        }
        if client.state == .spawned, !installedServerPlaced {
            legacyClassScenery = .waiting
            worldLoading.show(title: "JOINING MULTIPLAYER", detail: "Loading scenery at your spawn point…")
        }
        if client.state == .spawned, !installedServerPlaced, area != 0,
           !renderer.containsInstalledRoom(area, at: point) {
            // Stock servers can change the interior in OnPlayerSpawn after sending
            // the class spawn point. Keep the requested position until then.
            let id = UUID()
            pendingLegacySpawn = (id, point, heading, ground)
            worldLoading.show(title: "JOINING MULTIPLAYER", detail: "Waiting for the server’s spawn interior…")
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
                guard let self, !self.gameStopped, self.pendingLegacySpawn?.id == id else { return }
                self.pendingLegacySpawn = nil
                _ = self.placeServerPlayer(at: point, heading: heading, ground: ground)
            }
            return
        }
        _ = placeServerPlayer(at: point, heading: heading, ground: ground)
    }

    private func placeServerPlayer(at point: SIMD3<Float>, heading: Float?, ground: Bool = false) -> Bool {
        guard let renderer else { return false }
        guard installedWorld == .multiplayer else {
            renderer.teleport(x: point.x, y: point.y, z: point.z, direction: heading)
            return true
        }
        do {
            try renderer.placeInstalledNetworkPlayer(at: point, heading: heading, interior: renderer.networkInterior ?? 0, ground: ground)
            installedServerPlaced = true
            if !worldLoading.isHidden { worldLoading.report("Loading scenery at your spawn point…") }
            if recordIsolatedGameplay { isolatedPlacementCount += 1 }
            lastNetwork = 0
            return true
        } catch {
            installedServerPlaced = false
            network.disconnect()
            showInstallationIssue(error.localizedDescription, canImport: false)
            return false
        }
    }

    private var canRepairInstallation = true
    private static func originalWorldErrorMessage(_ error: Error) -> String {
        let failure = error as NSError
        let underlying = failure.userInfo[NSUnderlyingErrorKey] as? NSError
        if [failure, underlying].compactMap({ $0 }).contains(where: {
            ($0.domain == NSCocoaErrorDomain && $0.code == CocoaError.fileWriteOutOfSpace.rawValue)
            || ($0.domain == NSPOSIXErrorDomain && $0.code == Int(POSIXErrorCode.ENOSPC.rawValue))
        }) {
            return "There isn’t enough free storage to install the original world. Free up space on this device and select the same ISO to retry."
        }
        return error.localizedDescription
    }

    private func showInstallationIssue(_ message: String, canImport: Bool) {
        installationIssue = message
        canRepairInstallation = canImport
        if !canImport { pauseAfterTerminalError() }
        worldLoading.dismiss()
        status.text = message
        presentInstallationIssue()
    }

    private func pauseAfterTerminalError() {
        // Back is the only remaining action. UIKit handles it without either game loop.
        displayLink?.isPaused = true
        renderer?.view.isPaused = true
        NativeGameplayIdleTimer.shared.release(idleOwner)
    }
    private func presentInstallationIssue() {
        guard let message = installationIssue, presentedViewController == nil, view.window != nil, !gameStopped else { return }
        let alert = UIAlertController(title: "Original world", message: message, preferredStyle: .alert)
        if canRepairInstallation {
            let manager = FileManager.default
            if let folder = manager.urls(for: .documentDirectory, in: .userDomainMask).first,
               let files = try? manager.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey], options: [.skipsHiddenFiles]) {
                let images = files.filter { url in
                    guard url.pathExtension.lowercased() == "iso",
                          let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]) else { return false }
                    return values.isRegularFile == true && values.isSymbolicLink == false
                }
                if images.count == 1, let local = images.first {
                    alert.addAction(UIAlertAction(title: "Install " + local.lastPathComponent, style: .default) { [weak self, weak alert] _ in
                        alert?.dismiss(animated: true) {
                            guard let self, !self.gameStopped else { return }
                            self.loadInstalledWorld(from: local)
                        }
                    })
                }
            }
            alert.addAction(UIAlertAction(title: "Select original ISO", style: .default) { [weak self, weak alert] _ in
                alert?.dismiss(animated: true) {
                    guard let self, !self.gameStopped else { return }
                    self.presentOriginalDiscPicker()
                }
            })
        }
        alert.addAction(UIAlertAction(title: "Back", style: .cancel) { [weak self, weak alert] _ in
            alert?.dismiss(animated: true) { self?.close() }
        })
        present(alert, animated: true)
    }
    private func presentOriginalDiscPicker() {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [UTType(filenameExtension: "iso") ?? .data], asCopy: false)
        picker.delegate = self
        picker.view.accessibilityIdentifier = "gameplay.originalDiscPicker"
        present(picker, animated: true)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        if let url = urls.first { loadInstalledWorld(from: url) }
    }
    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        controller.dismiss(animated: true) { [weak self] in
            guard let self else { return }
            if self.selectDiscOnOpen && self.installationIssue == nil { self.close() }
            else { self.presentInstallationIssue() }
        }
    }

    private func installWorldLoadingView() {
        worldLoading.translatesAutoresizingMaskIntoConstraints = false
        worldLoading.play.addTarget(self, action: #selector(playInstalledWorld), for: .touchUpInside)
        worldLoading.back.addTarget(self, action: #selector(close), for: .touchUpInside)
        view.addSubview(worldLoading)
        NSLayoutConstraint.activate([
            worldLoading.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            worldLoading.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            worldLoading.topAnchor.constraint(equalTo: view.topAnchor),
            worldLoading.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
    }

    @objc private func playInstalledWorld() {
        guard installedWorldReady, waitingForInstalledPlay else { return }
        waitingForInstalledPlay = false
        worldLoading.dismiss()
    }

    private func updateWorldLoading(renderer: NativeWorldRenderer) {
        guard installedWorldReady else { return }
        if installedWorld == .multiplayer && legacySelection { worldLoading.dismiss(); return }
        if legacyClassSkin != nil, legacyClassScenery == .placed,
           renderer.installedGameplayFrameCompleted, renderer.installedAvatarEncoded {
            worldLoading.dismiss()
            return
        }
        if !worldLoading.isHidden, let issue = renderer.installedSpawnIssue {
            worldLoading.report("Loading nearby original scenery failed. " + issue)
        }
        guard renderer.installedGameplayFrameCompleted, renderer.installedAvatarEncoded,
              installedWorld == .offline || sessionPlayable else { return }
        if installedWorld == .offline, offlineSaveState == .waitingForFrame {
            offlineSaveState = .ready
            saveOfflinePosition()
        }
        guard !worldLoading.isHidden else { return }
        if waitingForInstalledPlay { worldLoading.ready() }
        else { worldLoading.dismiss() }
    }

    private func saveOfflinePosition() {
        guard installedWorld == .offline, installedWorldReady, offlineSaveState == .ready,
              !offlineDeathRecovery.arrestPending, let renderer else { return }
        let grounded = !renderer.driving && renderer.installedWalkGrounded ? renderer.installedWalkResume : nil
        let rounds = weapons.offlineRounds.map { NativeInstalledWalkResume.Inventory.Rounds(id: $0.id, clip: $0.clip, reserve: $0.reserve) }
        let vitals = currentOfflineVitals
        guard let saved = NativeInstalledWalkResume.checkpoint(grounded: grounded, previous: lastWrittenPosition,
                    rounds: rounds, selected: weapons.selected, pickups: renderer.installedPickupCooldowns, vitals: vitals,
                    worldClockMilliseconds: renderer.offlineClockMilliseconds),
              saved != lastWrittenPosition else { return }
        do { try saved.save(in: NativeResourceStore.shared.root); lastWrittenPosition = saved }
        catch { status.text = "Could not save offline progress. " + error.localizedDescription }
    }

    private var currentOfflineVitals: NativeInstalledWalkResume.Vitals {
        .init(health: network.health, armour: network.armour, damageRemainder: offlineDamageRemainder,
              armourDamageRemainder: offlineArmourDamageRemainder)
    }

    private func applyOfflineVitals(_ vitals: NativeInstalledWalkResume.Vitals) {
        offlineDamageRemainder = vitals.damageRemainder
        offlineArmourDamageRemainder = vitals.armourDamageRemainder
        network.syncVitals(from: ["health": NSNumber(value: vitals.health), "armour": NSNumber(value: vitals.armour)])
    }

    private func collectOfflineWeaponPickup(_ id: Int, amount: Int, swap: Bool = false) -> Bool {
        guard weapons.collectOfflineWeapon(id, amount: amount, swap: swap) else { return false }
        audio.pickup(.weapon, at: offlineActionTime.seconds)
        return true
    }

    private func collectOfflineGoodie(_ kind: NativeOriginalZoneInitialization.Goodie) -> Bool {
        guard installedWorld == .offline, installedWorldReady, acceptsHeldInput else { return false }
        let current = currentOfflineVitals
        let restored = kind == .health ? current.restoringHealth() : current.restoringArmour()
        guard let restored else { return false }
        applyOfflineVitals(restored)
        audio.pickup(.goodie, at: offlineActionTime.seconds)
        return true
    }

    /// One complete snapshot applies to both display clocks and every live
    /// presentation owner. Options changes never issue gameplay/server actions.
    private func applyAppSettings() {
        guard isViewLoaded else { return }
        let snapshot = appSettings.snapshot
        let maximumFPS = (view.window?.screen ?? UIScreen.main).maximumFramesPerSecond
        let fps = snapshot.effectiveFrameRate(maximum: maximumFPS)
        renderer?.applySettings(snapshot, maximumFPS: maximumFPS)
        displayLink?.preferredFrameRateRange = CAFrameRateRange(minimum: Float(min(30, fps)),
            maximum: Float(fps), preferred: Float(fps))
        gameHUD.radar.isHidden = !snapshot.radarVisible
        mapButton.isHidden = !snapshot.radarVisible
        gameHUD.radar.circular = snapshot.radarCircular
        let onFootWidth = CGFloat(snapshot.radarSpan)
        gameHUD.radar.span = renderer?.gameplayRadarSpan(onFoot: onFootWidth) ?? onFootWidth
        gameHUD.radar.showWorldMarkers = snapshot.radarWorldMarkers
        audio.applySettings(snapshot)
        radio.applySettings(snapshot)
        updateControllerPresentation()
    }

    private func cycleCameraPreference() {
        guard let renderer else { return }
        renderer.cycleCameraView()
        appSettings.update {
            $0.footView = renderer.footCameraView
            $0.vehicleView = renderer.vehicleCameraView
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if isBeingDismissed || isMovingFromParent || presentingViewController?.isBeingDismissed == true {stopGame()}
    }
    private func connectionChanged(_ state:NativeMultiplayerClient.ConnectionState) {
        if state == .ready {
            resetControls();gameplay.setConnectionReady(network.legacy == nil && !network.usesOriginalWorldProtocol)
            lastNetwork=0;lastGameplay=0;gameplay.refresh()
            return
        }
        hostedScenery?.cancel()
        renderer?.clearHostedScenery()
        installedServerPlaced = false
        pendingLegacySpawn = nil
        legacyClassScenery = .waiting
        gameplay.setConnectionReady(false)
        audio.cancelReload()
        legacyClassSkin=nil;renderer?.cancelActorSelection()
        updateLegacyClassAdmission()
        originalEffects.reset();originalExitToken=nil;renderer?.setOriginalActorEffects(burning:false,coughing:false)
        renderer?.networkInterior=network.legacy != nil ? 0:nil
        legacyDialog?.invalidate();legacyDialog=nil;legacyOverlay?.clear();legacySelection=false
        for key in heldKeys {_ = NativeMenuKeyLatch.press(Int(key.rawValue))}
        resetControls();previousAudioPosition=nil;lastAutomaticCheckpoint.removeAll()
        renderer?.resetMultiplayerSession()
        currentVehicle=nil;setDrivingControls(false)
        vehicleButton.setTitle("ENTER CAR",for:.normal);gameHUD.updateVehicle(name:nil,speed:0)
        gameHUD.radar.target=nil;renderer?.objective=nil
        radio.stop()
        if let failure = (network.legacy as? NativeSAMPWorldConnection)?.client.lastFailure {
            players.text=state == .stopped ? failure : "RECONNECTING · " + failure
        } else {
            players.text=state == .stopped ? "MULTIPLAYER DISCONNECTED":"RECONNECTING TO MULTIPLAYER"
        }
    }

    private func updateHostedScenery(_ revision: String?) {
        guard let hostedScenery, let renderer else { return }
        guard let revision else {
            hostedScenery.cancel()
            renderer.clearHostedScenery()
            return
        }
        hostedScenery.load(revision) { [weak self, weak renderer] result in
            guard let self, let renderer, !self.gameStopped else { return }
            do { try renderer.installHostedScenery(result.get()) }
            catch {
                renderer.clearHostedScenery()
                self.status.text = "SERVER SCENERY UNAVAILABLE"
            }
        }
    }

    private func vehicleRemoved(_ id:String) {
        guard renderer?.removeVehicle(id:id) == true else{return}
        currentVehicle=nil
        resetControls();previousAudioPosition=nil
        setDrivingControls(false)
        vehicleButton.setTitle("ENTER CAR",for:.normal)
        gameHUD.updateVehicle(name:nil,speed:0)
        radio.stop()
    }

    private func updateOriginalCameraTrace(renderer: NativeWorldRenderer, now: TimeInterval) {
        guard recordIsolatedGameplay, recordOriginalCamera else { return }
        if !didRecordOriginalCamera, sessionPlayable {
            didRecordOriginalCamera = true
            if renderer.beginPassiveCameraTrace(maximumRecords: 7200, maximumBytes: 8 * 1024 * 1024) {
                originalCameraTraceBegan = now
            }
        }
        if let began = originalCameraTraceBegan, now - began >= 45 { finishOriginalCameraTrace() }
    }

    private func finishOriginalCameraTrace() {
        guard originalCameraTraceBegan != nil else { return }
        originalCameraTraceBegan = nil
        renderer?.endPassiveCameraTrace { _ in }
    }

    private func stopGame() {
        guard !gameStopped else { return }
        installation?.cancel()
        installation = nil
        saveOfflinePosition()
        finishOriginalCameraTrace()
        renderer?.endInstalledGameplay()
        gameStopped=true;NativeGameplayIdleTimer.shared.release(idleOwner)
        hostedScenery?.cancel()
        renderer?.clearHostedScenery()
        legacyClassSkin=nil;renderer?.cancelActorSelection()
        legacyArtwork?.cancel();legacyArtwork=nil;renderer?.clearLegacyWorld()
        gameplay.setConnectionReady(false)
        resetControls(); frameClock.reset()
        displayLink?.invalidate()
        network.disconnect()
        radio.stop()
        audio.stop()
        heldKeys.removeAll()
    }

    private func installHUD() {
        gameplayTouchControls.translatesAutoresizingMaskIntoConstraints=false
        gameplayTouchControls.accessibilityIdentifier="gameplay.touchControls"
        view.addSubview(gameplayTouchControls)
        NSLayoutConstraint.activate([
            gameplayTouchControls.leadingAnchor.constraint(equalTo:view.leadingAnchor),
            gameplayTouchControls.trailingAnchor.constraint(equalTo:view.trailingAnchor),
            gameplayTouchControls.topAnchor.constraint(equalTo:view.topAnchor),
            gameplayTouchControls.bottomAnchor.constraint(equalTo:view.bottomAnchor)
        ])
        let menu = button("MENU", action: #selector(openPause))
        menu.accessibilityIdentifier = "gameplay.menu"
        styleControl(menu, icon: "Touch_pause", fallback: "pause.fill", accessibility: "Open game menu")
        gameplayTouchControls.addSubview(menu)
        let missions = button("JOBS / GARAGE", action: #selector(openGameplay))
        styleControl(missions, icon: nil, fallback: "briefcase.fill", accessibility: "Jobs and garage")
        missions.isHidden = installedWorld == .offline
        gameplayTouchControls.addSubview(missions)
        let chat = button("CHAT", action: #selector(openChat))
        styleControl(chat, icon: nil, fallback: "bubble.left.and.bubble.right.fill", accessibility: "Open multiplayer chat")
        chat.isHidden = installedWorld == .offline
        gameplayTouchControls.addSubview(chat)
        status.text = "LOADING LOCAL CITY"
        status.textColor = .white
        status.font = .systemFont(ofSize: 12, weight: .bold, width: .condensed)
        status.backgroundColor = UIColor.black.withAlphaComponent(0.38)
        status.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(status)
        players.isHidden = true
        players.textColor = .white
        players.font = .systemFont(ofSize: 10, weight: .semibold, width: .condensed)
        players.backgroundColor = UIColor.black.withAlphaComponent(0.38)
        players.lineBreakMode = .byTruncatingTail
        players.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(players)
        objective.textColor = .white
        objective.font = .systemFont(ofSize: 11, weight: .bold, width: .condensed)
        objective.numberOfLines = 2
        objective.backgroundColor = UIColor.black.withAlphaComponent(0.38)
        objective.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(objective)
        chatFeed.textColor = .white
        chatFeed.font = .systemFont(ofSize: 11, weight: .semibold, width: .condensed)
        chatFeed.numberOfLines = 3
        chatFeed.lineBreakMode = .byTruncatingTail
        chatFeed.backgroundColor = UIColor.black.withAlphaComponent(0.3)
        chatFeed.translatesAutoresizingMaskIntoConstraints = false
        chatFeed.isHidden = true
        view.addSubview(chatFeed)
        gameHUD.translatesAutoresizingMaskIntoConstraints = false
        // Keep the scope mask below gameplay buttons and status/chat labels.
        view.insertSubview(gameHUD,belowSubview:gameplayTouchControls)
        mapButton.translatesAutoresizingMaskIntoConstraints = false
        mapButton.accessibilityLabel = "Open city map"
        mapButton.addTarget(self, action: #selector(openMap), for: .touchUpInside)
        gameplayTouchControls.addSubview(mapButton)
        stick.accessibilityIdentifier = "gameplay.move"
        stick.accessibilityLabel = "Move"
        stick.isAccessibilityElement = true
        runButton.accessibilityIdentifier = "gameplay.run"
        jumpButton.accessibilityIdentifier = "gameplay.jump"
        gasButton.accessibilityIdentifier = "gameplay.gas"
        brakeButton.accessibilityIdentifier = "gameplay.brake"
        stick.translatesAutoresizingMaskIntoConstraints = false
        gameplayTouchControls.addSubview(stick)
        let look = lookStick,background=backgroundLook
        look.onDrag = { [weak self] travel in
            guard let self,!self.gameplayTouchControls.isHidden,self.gameplayTouchControls.isUserInteractionEnabled, self.usesFootLookDrag(in: self.bindingMode) else { return }
            self.renderer?.dragFootLook(travel, viewportHeight: self.view.bounds.height)
        }
        // The small analog pad still owns aiming and vehicle orbit. Ordinary
        // foot look belongs to one invisible surface behind the HUD buttons,
        // including blank space above the old bottom-corner pad.
        background.showsControl=false;background.directTouchesOnly=true
        background.isAccessibilityElement=false;background.accessibilityElementsHidden=true
        background.acceptsPoint = { [weak self] point in
            guard let self else{return false}
            return point.x>=self.backgroundLook.bounds.midX && self.usesFootLookDrag(in:self.bindingMode)
        }
        look.acceptsPoint = { [weak self] _ in
            guard let self else{return false};return !self.usesFootLookDrag(in:self.bindingMode)
        }
        background.onDrag=look.onDrag
        // A newly admitted look touch takes ownership from the other surface,
        // including a finger held across an aim/movement-mode transition.
        background.onBegin = { [weak look] in look?.reset() }
        look.onBegin = { [weak background] in background?.reset() }
        // Every existing pause/ownership/rotation cleanup already resets the
        // analog pad. Retire this surface's held touch at that same boundary.
        look.onReset = { [weak background] in background?.reset() }
        background.translatesAutoresizingMaskIntoConstraints=false
        gameplayTouchControls.insertSubview(background,at:0)
        NSLayoutConstraint.activate([
            background.leadingAnchor.constraint(equalTo:gameplayTouchControls.leadingAnchor),
            background.trailingAnchor.constraint(equalTo:gameplayTouchControls.trailingAnchor),
            background.topAnchor.constraint(equalTo:gameplayTouchControls.topAnchor),
            background.bottomAnchor.constraint(equalTo:gameplayTouchControls.bottomAnchor)
        ])
        stick.accessibilityLabel = "Movement stick"; look.accessibilityLabel = "Camera look stick"
        look.translatesAutoresizingMaskIntoConstraints = false
        gameplayTouchControls.addSubview(look)
        runButton.setTitle("RUN", for: .normal)
        runButton.addTarget(self, action: #selector(toggleRun), for: .touchUpInside)
        styleControl(runButton, icon: nil, fallback: "figure.run", accessibility: "Toggle sprint")
        runButton.translatesAutoresizingMaskIntoConstraints = false
        gameplayTouchControls.addSubview(runButton)
        jumpButton.setTitle("JUMP", for: .normal)
        jumpButton.translatesAutoresizingMaskIntoConstraints = false
        jumpButton.addTarget(self, action: #selector(jump), for: .touchDown)
        jumpButton.addTarget(self, action: #selector(pressHandbrake), for: .touchDown)
        jumpButton.addTarget(self, action: #selector(releaseHandbrake), for: [.touchUpInside,.touchUpOutside,.touchCancel])
        styleControl(jumpButton, icon: "Touch_jump", fallback: "figure.run", accessibility: "Jump")
        gameplayTouchControls.addSubview(jumpButton)
        for (button,selector,name,symbol) in [
            (zoomInButton,#selector(pressSightZoomIn),"Hold to zoom in","plus.magnifyingglass"),
            (zoomOutButton,#selector(pressSightZoomOut),"Hold to zoom out","minus.magnifyingglass")
        ] {
            button.translatesAutoresizingMaskIntoConstraints=false;button.isHidden=true
            styleControl(button,icon:nil,fallback:symbol,accessibility:name)
            button.addTarget(self,action:selector,for:.touchDown)
            button.addTarget(self,action:#selector(releaseSightZoom),for:[.touchUpInside,.touchUpOutside,.touchCancel])
            gameplayTouchControls.addSubview(button)
        }
        gasButton.setTitle("GAS", for: .normal)
        gasButton.translatesAutoresizingMaskIntoConstraints = false
        styleControl(gasButton, icon: "Touch_gas", fallback: "pedal.accelerator.fill",
                     accessibility: "Hold to accelerate")
        gasButton.addTarget(self, action: #selector(pressGas), for: .touchDown)
        gasButton.addTarget(self, action: #selector(releaseGas),
                            for: [.touchUpInside, .touchUpOutside, .touchCancel])
        gasButton.isHidden = true
        gameplayTouchControls.addSubview(gasButton)
        brakeButton.setTitle("BRAKE", for: .normal)
        brakeButton.translatesAutoresizingMaskIntoConstraints = false
        styleControl(brakeButton, icon: nil, fallback: "minus.circle.fill",
                     accessibility: "Hold to brake or reverse")
        brakeButton.addTarget(self, action: #selector(pressBrake), for: .touchDown)
        brakeButton.addTarget(self, action: #selector(releaseBrake),
                              for: [.touchUpInside, .touchUpOutside, .touchCancel])
        brakeButton.isHidden = true
        gameplayTouchControls.addSubview(brakeButton)
        for (button,press,release,name,symbol,id) in [
            (rudderLeftButton,#selector(pressRudderLeft),#selector(releaseRudderLeft),"Hold aircraft rudder left","arrow.uturn.left","gameplay.rudderLeft"),
            (rudderRightButton,#selector(pressRudderRight),#selector(releaseRudderRight),"Hold aircraft rudder right","arrow.uturn.right","gameplay.rudderRight")
        ] {
            button.translatesAutoresizingMaskIntoConstraints=false;button.isHidden=true
            button.accessibilityIdentifier=id
            styleControl(button,icon:nil,fallback:symbol,accessibility:name)
            button.addTarget(self,action:press,for:.touchDown)
            button.addTarget(self,action:release,for:[.touchUpInside,.touchUpOutside,.touchCancel])
            gameplayTouchControls.addSubview(button)
        }
        handbrakeButton.translatesAutoresizingMaskIntoConstraints = false
        styleControl(handbrakeButton, icon: nil, fallback: "p.circle.fill",
                     accessibility: "Hold handbrake")
        handbrakeButton.addTarget(self, action: #selector(pressHandbrake), for: .touchDown)
        handbrakeButton.addTarget(self, action: #selector(releaseHandbrake),
                                 for: [.touchUpInside, .touchUpOutside, .touchCancel])
        handbrakeButton.isHidden = true
        gameplayTouchControls.addSubview(handbrakeButton)
        attackButton.setTitle("HIT", for: .normal)
        attackButton.setTitleColor(.white, for: .normal)
        attackButton.titleLabel?.font = .systemFont(ofSize: 18, weight: .black, width: .condensed)
        styleControl(attackButton, icon: nil, fallback: "hand.raised.fingers.spread.fill", accessibility: "Hit")
        attackButton.translatesAutoresizingMaskIntoConstraints = false
        attackButton.addTarget(self, action: #selector(pressFire), for: .touchDown)
        attackButton.addTarget(self, action: #selector(releaseFire), for: [.touchUpInside, .touchUpOutside])
        attackButton.addTarget(self, action: #selector(cancelFirePress), for: .touchCancel)
        gameplayTouchControls.addSubview(attackButton)
        aimButton.translatesAutoresizingMaskIntoConstraints = false
        styleControl(aimButton, icon: nil, fallback: "viewfinder", accessibility: "Toggle aim")
        aimButton.addTarget(self, action: #selector(toggleAim), for: .touchUpInside)
        gameplayTouchControls.addSubview(aimButton)
        crouchButton.translatesAutoresizingMaskIntoConstraints = false
        styleControl(crouchButton, icon: nil, fallback: "arrow.down.to.line", accessibility: "Toggle crouch")
        crouchButton.addTarget(self, action: #selector(toggleCrouch), for: .touchUpInside)
        gameplayTouchControls.addSubview(crouchButton)
        reloadButton.accessibilityIdentifier = "gameplay.reload"
        for (control, title, action) in [(weaponButton, "PISTOL", #selector(toggleWeapon)),
                                         (reloadButton, "RELOAD", #selector(reload))] {
            control.setTitle(title, for: .normal)
            control.setTitleColor(.white, for: .normal)
            control.titleLabel?.font = .systemFont(ofSize: 15, weight: .black, width: .condensed)
            styleControl(control, icon: control === weaponButton ? "Touch_weapons" : "Touch_reload",
                         fallback: control === weaponButton ? "circle.grid.2x2.fill" : "arrow.clockwise",
                         accessibility: title)
            control.translatesAutoresizingMaskIntoConstraints = false
            control.addTarget(self, action: action, for: .touchUpInside)
            control.addTarget(self, action: control === weaponButton ? #selector(pressNozzleUp) : #selector(pressNozzleDown), for: .touchDown)
            control.addTarget(self, action: control === weaponButton ? #selector(releaseNozzleUp) : #selector(releaseNozzleDown), for: [.touchUpInside,.touchUpOutside,.touchCancel])
            gameplayTouchControls.addSubview(control)
        }
        updateWeaponHUD()
        vehicleButton.setTitle("ENTER CAR", for: .normal)
        vehicleButton.setTitleColor(.white, for: .normal)
        vehicleButton.titleLabel?.font = .systemFont(ofSize: 18, weight: .black, width: .condensed)
        styleControl(vehicleButton, icon: "Touch_enter_exit", fallback: "car.side.fill", accessibility: "Enter vehicle")
        vehicleButton.accessibilityIdentifier = "gameplay.vehicle"
        vehicleButton.translatesAutoresizingMaskIntoConstraints = false
        vehicleButton.addTarget(self, action: #selector(toggleVehicle), for: .touchUpInside)
        vehicleButton.isHidden = true
        gameplayTouchControls.addSubview(vehicleButton)
        updateRadioControl()
        radioButton.setTitleColor(.white, for: .normal)
        radioButton.titleLabel?.font = .systemFont(ofSize: 12, weight: .black, width: .condensed)
        radioButton.titleLabel?.adjustsFontSizeToFitWidth = true
        styleControl(radioButton, icon: nil, fallback: "radio.fill", accessibility: "Change radio station")
        radioButton.translatesAutoresizingMaskIntoConstraints = false
        radioButton.isHidden = true
        radioButton.addTarget(self, action: #selector(nextRadioStation), for: .touchUpInside)
        gameplayTouchControls.addSubview(radioButton)
        missionButton.setTitle("OBJECTIVE", for: .normal)
        missionButton.translatesAutoresizingMaskIntoConstraints = false
        styleControl(missionButton, icon: nil, fallback: "hand.point.up.left.fill",
                     accessibility: "Use nearby mission objective")
        missionButton.addTarget(self, action: #selector(performNearbyMissionAction), for: .touchUpInside)
        missionButton.isHidden = true
        gameplayTouchControls.addSubview(missionButton)
        NSLayoutConstraint.activate([
            menu.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -12),
            menu.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 6),
            menu.widthAnchor.constraint(equalToConstant: 42),
            menu.heightAnchor.constraint(equalTo: menu.widthAnchor),
            missions.trailingAnchor.constraint(equalTo: menu.leadingAnchor, constant: -8),
            missions.centerYAnchor.constraint(equalTo: menu.centerYAnchor),
            missions.widthAnchor.constraint(equalToConstant: 42),
            missions.heightAnchor.constraint(equalTo: missions.widthAnchor),
            chat.trailingAnchor.constraint(equalTo: missions.leadingAnchor, constant: -8),
            chat.centerYAnchor.constraint(equalTo: menu.centerYAnchor),
            chat.widthAnchor.constraint(equalToConstant: 42),
            chat.heightAnchor.constraint(equalTo: chat.widthAnchor),
            status.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 12),
            status.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 9),
            players.leadingAnchor.constraint(equalTo: status.leadingAnchor),
            players.trailingAnchor.constraint(lessThanOrEqualTo: chat.leadingAnchor, constant: -8),
            players.topAnchor.constraint(equalTo: status.bottomAnchor, constant: 4),
            objective.leadingAnchor.constraint(equalTo: status.leadingAnchor),
            objective.topAnchor.constraint(equalTo: players.bottomAnchor, constant: 5),
            objective.widthAnchor.constraint(lessThanOrEqualToConstant: 390),
            chatFeed.leadingAnchor.constraint(equalTo: status.leadingAnchor),
            chatFeed.topAnchor.constraint(equalTo: objective.bottomAnchor, constant: 5),
            chatFeed.widthAnchor.constraint(lessThanOrEqualToConstant: 390),
            gameHUD.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 12),
            gameHUD.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -12),
            gameHUD.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 60),
            gameHUD.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            mapButton.leadingAnchor.constraint(equalTo: gameHUD.radar.leadingAnchor),
            mapButton.topAnchor.constraint(equalTo: gameHUD.radar.topAnchor),
            mapButton.widthAnchor.constraint(equalTo: gameHUD.radar.widthAnchor),
            mapButton.heightAnchor.constraint(equalTo: gameHUD.radar.heightAnchor),
            stick.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 10),
            stick.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -6),
            stick.widthAnchor.constraint(equalToConstant: 190),
            stick.heightAnchor.constraint(equalToConstant: 155),
            look.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -10),
            look.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -6),
            look.widthAnchor.constraint(equalToConstant: 150),
            look.heightAnchor.constraint(equalToConstant: 155),
            runButton.trailingAnchor.constraint(equalTo: look.leadingAnchor, constant: -14),
            runButton.bottomAnchor.constraint(equalTo: look.centerYAnchor, constant: -5),
            runButton.widthAnchor.constraint(equalToConstant: 48),
            runButton.heightAnchor.constraint(equalTo: runButton.widthAnchor),
            jumpButton.trailingAnchor.constraint(equalTo: look.leadingAnchor, constant: -14),
            jumpButton.topAnchor.constraint(equalTo: look.centerYAnchor, constant: 5),
            jumpButton.widthAnchor.constraint(equalToConstant: 48),
            jumpButton.heightAnchor.constraint(equalTo: jumpButton.widthAnchor)
            ,zoomInButton.centerXAnchor.constraint(equalTo:runButton.centerXAnchor),
            zoomInButton.centerYAnchor.constraint(equalTo:runButton.centerYAnchor),
            zoomInButton.widthAnchor.constraint(equalTo:runButton.widthAnchor),
            zoomInButton.heightAnchor.constraint(equalTo:runButton.heightAnchor),
            zoomOutButton.centerXAnchor.constraint(equalTo:jumpButton.centerXAnchor),
            zoomOutButton.centerYAnchor.constraint(equalTo:jumpButton.centerYAnchor),
            zoomOutButton.widthAnchor.constraint(equalTo:jumpButton.widthAnchor),
            zoomOutButton.heightAnchor.constraint(equalTo:jumpButton.heightAnchor)
            ,gasButton.trailingAnchor.constraint(equalTo: runButton.trailingAnchor),
            gasButton.centerYAnchor.constraint(equalTo: runButton.centerYAnchor),
            gasButton.widthAnchor.constraint(equalToConstant: 48),
            gasButton.heightAnchor.constraint(equalTo: gasButton.widthAnchor),
            brakeButton.trailingAnchor.constraint(equalTo: jumpButton.trailingAnchor),
            brakeButton.centerYAnchor.constraint(equalTo: jumpButton.centerYAnchor),
            brakeButton.widthAnchor.constraint(equalToConstant: 48),
            brakeButton.heightAnchor.constraint(equalTo: brakeButton.widthAnchor)
            ,attackButton.trailingAnchor.constraint(equalTo: runButton.leadingAnchor, constant: -12),
            attackButton.centerYAnchor.constraint(equalTo: runButton.centerYAnchor),
            attackButton.widthAnchor.constraint(equalToConstant: 48),
            attackButton.heightAnchor.constraint(equalTo: attackButton.widthAnchor)
            ,weaponButton.trailingAnchor.constraint(equalTo: attackButton.trailingAnchor),
            weaponButton.bottomAnchor.constraint(equalTo: attackButton.topAnchor, constant: -7),
            weaponButton.widthAnchor.constraint(equalToConstant: 48),
            weaponButton.heightAnchor.constraint(equalTo: weaponButton.widthAnchor),
            reloadButton.trailingAnchor.constraint(equalTo: weaponButton.leadingAnchor, constant: -7),
            reloadButton.centerYAnchor.constraint(equalTo: weaponButton.centerYAnchor),
            reloadButton.widthAnchor.constraint(equalToConstant: 48),
            reloadButton.heightAnchor.constraint(equalTo: reloadButton.widthAnchor)
            ,aimButton.trailingAnchor.constraint(equalTo: attackButton.leadingAnchor, constant: -10),
            aimButton.centerYAnchor.constraint(equalTo: attackButton.centerYAnchor),
            aimButton.widthAnchor.constraint(equalToConstant: 44),
            aimButton.heightAnchor.constraint(equalTo: aimButton.widthAnchor)
            ,crouchButton.centerXAnchor.constraint(equalTo: attackButton.centerXAnchor),
            crouchButton.centerYAnchor.constraint(equalTo: jumpButton.centerYAnchor),
            crouchButton.widthAnchor.constraint(equalToConstant: 44),
            crouchButton.heightAnchor.constraint(equalTo: crouchButton.widthAnchor)
            ,roadHandbrakeAnchor,
            handbrakeButton.centerYAnchor.constraint(equalTo: brakeButton.centerYAnchor),
            handbrakeButton.widthAnchor.constraint(equalToConstant: 44),
            handbrakeButton.heightAnchor.constraint(equalTo: handbrakeButton.widthAnchor)
            ,rudderRightButton.centerXAnchor.constraint(equalTo:handbrakeButton.centerXAnchor),
            rudderRightButton.centerYAnchor.constraint(equalTo:brakeButton.centerYAnchor),
            rudderRightButton.widthAnchor.constraint(equalToConstant:44),
            rudderRightButton.heightAnchor.constraint(equalTo:rudderRightButton.widthAnchor),
            rudderLeftButton.trailingAnchor.constraint(equalTo:rudderRightButton.leadingAnchor,constant:-8),
            rudderLeftButton.centerYAnchor.constraint(equalTo:rudderRightButton.centerYAnchor),
            rudderLeftButton.widthAnchor.constraint(equalTo:rudderRightButton.widthAnchor),
            rudderLeftButton.heightAnchor.constraint(equalTo:rudderRightButton.heightAnchor)
            ,vehicleButton.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -14),
            vehicleButton.bottomAnchor.constraint(equalTo: look.topAnchor, constant: 46),
            vehicleButton.heightAnchor.constraint(equalToConstant: 48),
            vehicleButton.widthAnchor.constraint(equalTo: vehicleButton.heightAnchor),
            radioButton.trailingAnchor.constraint(equalTo: vehicleButton.leadingAnchor, constant: -8),
            radioButton.centerYAnchor.constraint(equalTo: vehicleButton.centerYAnchor),
            radioButton.heightAnchor.constraint(equalToConstant: 48),
            radioButton.widthAnchor.constraint(equalTo: radioButton.heightAnchor),
            missionButton.trailingAnchor.constraint(equalTo: vehicleButton.leadingAnchor, constant: -8),
            missionButton.bottomAnchor.constraint(equalTo: vehicleButton.topAnchor, constant: -8),
            missionButton.widthAnchor.constraint(equalToConstant: 48),
            missionButton.heightAnchor.constraint(equalTo: missionButton.widthAnchor)
        ])
    }

    private func styleControl(_ button: UIButton, icon name: String?, fallback: String,
                              accessibility: String) {
        let icon = name.flatMap { UIImage(named: $0) }
        if let icon {
            let scaled = UIGraphicsImageRenderer(size: CGSize(width: 26, height: 26)).image { _ in
                icon.draw(in: CGRect(x: 0, y: 0, width: 26, height: 26))
            }
            button.setImage(scaled.withRenderingMode(.alwaysTemplate), for: .normal)
        } else {
            button.setImage(UIImage(systemName: fallback,
                                    withConfiguration: UIImage.SymbolConfiguration(pointSize: 23, weight: .bold)),
                            for: .normal)
        }
        button.accessibilityLabel = accessibility
        button.tintColor = .white
        button.backgroundColor = UIColor.black.withAlphaComponent(0.3)
        button.layer.cornerRadius = 24
        button.layer.borderWidth = 1
        button.layer.borderColor = UIColor.white.withAlphaComponent(0.3).cgColor
        button.layer.shadowColor = UIColor.black.cgColor
        button.layer.shadowOpacity = 0.25
        button.layer.shadowRadius = 5
        button.imageView?.contentMode = .scaleAspectFit
    }

    private func label(_ text: String, size: CGFloat, bold: Bool) -> UILabel {
        let result = UILabel()
        result.text = text
        result.textColor = .white
        result.font = .systemFont(ofSize: size, weight: bold ? .black : .regular, width: .condensed)
        result.translatesAutoresizingMaskIntoConstraints = false
        return result
    }

    private func button(_ text: String, action: Selector) -> NativeIconButton {
        let result = NativeIconButton()
        result.setTitle(text, for: .normal)
        result.setTitleColor(.white, for: .normal)
        result.titleLabel?.font = .systemFont(ofSize: 18, weight: .black, width: .condensed)
        result.translatesAutoresizingMaskIntoConstraints = false
        result.addTarget(self, action: action, for: .touchUpInside)
        return result
    }

    @objc private func close() {stopGame();dismiss(animated:true)}
    @objc private func openPause() {
        guard presentedViewController == nil else { return }
        let escapeState=NativeModalKeyHandoff(pressed:heldKeys.contains(.keyboardEscape))
        pauseEscapeHandoff=escapeState
        heldKeys.removeAll();firePressed = false;handbrakePressed = false
        let panel = NativePausePanel();panel.driving = currentVehicle != nil
        panel.escapeHandoff=escapeState
        panel.controlsHint=NativeGameBindings.legend(bindingContext,preset:controllerPreset)
        panel.cameraName = { [weak self] in self?.renderer?.cameraViewName ?? "middle" }
        if installedWorld != .offline { panel.onJobs = { [weak self] in self?.openGameplay() } }
        panel.onCamera = { [weak self] in self?.cycleCameraPreference() }
        if installedWorld != .offline {panel.onChat = { [weak self] in self?.openChat() }}
        if nearbyMissionAction != nil {panel.onContextAction = { [weak self] in self?.performNearbyMissionAction() }}
        if bindingContext.controlsVehicle {
            panel.onLights = { [weak self] in self?.performBinding(.lights) }
            if bindingContext.landingGear {panel.onGear = { [weak self] in self?.performBinding(.gear) }}
            if bindingContext.hasCoupling {panel.onUnhitch = { [weak self] in self?.performBinding(.unhitch) }}
        }
        panel.onMap = { [weak self] in self?.openMap() }
        panel.onOptions = { [weak self] in self?.openOptions() }
        panel.onAnimations = { [weak self] in self?.openAnimations() }
        panel.onRadio = { [weak self] in self?.nextRadioStation() }
        if installedWorld != .offline { panel.onFlightGear = { [weak self] in self?.openFlightEquipment() } }
        panel.weatherName = { [weak self] in
            if self?.renderer?.weatherAuto == true { return "REGIONAL AUTO" }
            return self?.installedWorld == .offline ? "GAME CLOCK" : "SERVER"
        }
        if network.legacy == nil {
            panel.onWeather = { [weak self] in
                self?.appSettings.update { $0.regionalWeather.toggle() }
            }
        }
        panel.onLeave = { [weak self] in
            guard let self else { return }
            if let menu = self.view.window?.rootViewController as? MainMenuViewController {
                self.stopGame()
                menu.dismiss(animated: true)
            } else {
                self.close()
            }
        }
        panel.modalPresentationStyle = .overFullScreen;present(panel,animated:true)
    }
    @objc private func openOptions() {
        guard presentedViewController == nil else { return }
        let options = NativeOptionsViewController(settings: appSettings)
        if installedWorld == .offline, renderer?.hasInstalledJetpack == true {
            options.onCheatCode = { [weak self] code in
                guard let self, self.installedWorld == .offline, self.sessionPlayable else { return "The game is unavailable." }
                guard code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() == "ROCKETMAN" else { return "Unknown cheat code." }
                guard self.renderer?.equipInstalledJetpack() == true else { return "The jetpack is unavailable here." }
                return "Cheat activated."
            }
        }
        options.modalPresentationStyle = .overFullScreen
        present(options, animated: true)
    }
    @objc private func openChat() {
        guard presentedViewController == nil else { return }
        heldKeys.removeAll();firePressed=false
        let panel = NativeChatPanel()
        panel.modalPresentationStyle = .overFullScreen
        panel.onSend = { [weak self] line in self?.network.sendChat(line) }
        panel.update(network.chatMessages)
        chatPanel = panel
        present(panel, animated: true)
    }

    private func openFlightEquipment() {
        guard presentedViewController==nil,currentVehicle==nil,network.health>0 else{return}
        let sheet=UIAlertController(title:"FLIGHT EQUIPMENT",message:"Use Fire to open the parachute. With the jetpack, hold Rise or move forward to climb. Hold Descend to lose height or Brake to slow down.",preferredStyle:.actionSheet)
        sheet.addAction(UIAlertAction(title:"Equip parachute",style:.default){[weak self] _ in self?.network.sendChat("/parachute")})
        let worn=renderer?.wearingJetpack == true
        let jetpack=UIAlertAction(title:worn ? "Remove jetpack":"Equip jetpack",style:.default){[weak self] _ in self?.network.sendChat(worn ? "/dropjetpack":"/jetpack")}
        jetpack.isEnabled = !worn || renderer?.canDropJetpack == true
        sheet.addAction(jetpack)
        sheet.addAction(UIAlertAction(title:"Cancel",style:.cancel))
        sheet.popoverPresentationController?.sourceView=view
        sheet.popoverPresentationController?.sourceRect=CGRect(x:view.bounds.midX,y:view.bounds.midY,width:1,height:1)
        present(sheet,animated:true)
    }
    @objc private func openMap() {
        guard presentedViewController == nil else { return }
        heldKeys.removeAll();firePressed=false
        let map = NativeCityMapViewController(image: gameHUD.radar.mapImage,
                                              installedTiles: gameHUD.radar.installedTiles,
                                              installedSprites: gameHUD.radar.installedSprites,
                                              position: gameHUD.radar.position,
                                              players: gameHUD.radar.players,
                                              vehicles: gameHUD.radar.vehicles,
                                              target: gameHUD.radar.target,
                                              markers: gameHUD.radar.markers,
                                              heading: gameHUD.radar.heading,
                                              waypoint: gameHUD.radar.waypoint,
                                              onWaypoint: { [weak self] point in self?.gameHUD.radar.waypoint = point })
        map.modalPresentationStyle = .overFullScreen
        present(map, animated: true)
    }
    /// Navigation observes its own release edge even when gameplay is blocked.
    /// Sample the real current state at an owner boundary, so an already-held
    /// Menu is consumed while the next genuinely new press remains available.
    private func resetControllerMenuInput() {
        let pad=NativePhysicalController.active()?.extendedGamepad
        menuControllerPad=pad
        controllerMenuEdge=NativeReleaseEdge(pressed:pad?.buttonMenu.isPressed ?? true)
    }
    private func pollControllerMenu(_ pad:GCExtendedGamepad?) {
        guard let pad else {
            menuControllerPad=nil;controllerMenuEdge=NativeReleaseEdge(pressed:true);return
        }
        guard menuControllerPad === pad else {
            menuControllerPad=pad
            controllerMenuEdge=NativeReleaseEdge(pressed:pad.buttonMenu.isPressed);return
        }
        let fresh=controllerMenuEdge.update(pressed:pad.buttonMenu.isPressed)
        if fresh,canNavigateMenus {performBinding(.pause)}
    }
    private func updateControllerPresentation() {
        let next=NativePhysicalController.active(), snapshot=appSettings.snapshot
        let configuration=(preset:snapshot.controllerPreset,alwaysShow:snapshot.touchControlsAlwaysVisible,deadzone:snapshot.controllerDeadzone)
        let visible=NativeTouchControlPolicy.visible(physicalController:next != nil,alwaysShow:configuration.alwaysShow)
        let changed=next !== activeGameController || configuration != controllerConfiguration || gameplayTouchControls.isHidden == visible
        activeGameController=next;controllerConfiguration=configuration
        if changed {resetControls()}
        if gameplayTouchControls.isHidden == visible || gameplayTouchControls.isUserInteractionEnabled != visible {
            gameplayTouchControls.setGameplayVisible(visible)
        }
    }
    @objc private func controllerChanged() {
        updateControllerPresentation()
        status.text=activeGameController == nil ? "TOUCH CONTROLS ACTIVE":"CONTROLLER CONNECTED"
    }
    @objc private func toggleRun() {
        guard acceptsHeldInput, !jetpackTouchControls, renderer?.wearingJetpack != true else { return }
        run.toggle()
        runButton.layer.borderColor = (run ? UIColor(red: 0.365, green: 0.714, blue: 0.898, alpha: 1) :
                                       UIColor.white.withAlphaComponent(0.3)).cgColor
        runButton.layer.borderWidth = run ? 2.5 : 1
    }
    @objc private func pressSightZoomIn() {
        guard canUseSightZoom,!gameplayTouchControls.isHidden,gameplayTouchControls.isUserInteractionEnabled else{return};touchZoomIn=true
    }
    @objc private func pressSightZoomOut() {
        guard canUseSightZoom,!gameplayTouchControls.isHidden,gameplayTouchControls.isUserInteractionEnabled else{return};touchZoomOut=true
    }
    @objc private func releaseSightZoom(_ sender:UIButton) {
        if sender === zoomInButton {touchZoomIn=false}
        if sender === zoomOutButton {touchZoomOut=false}
    }
    private func cancelSightZoomTouch() {
        touchZoomIn=false;touchZoomOut=false
        zoomInButton.cancelTracking(with:nil);zoomOutButton.cancelTracking(with:nil)
    }
    private func updateSightZoomControls() {
        let show=canUseSightZoom
        if zoomInButton.isHidden == show {
            cancelSightZoomTouch()
        }
        zoomInButton.isHidden = !show;zoomOutButton.isHidden = !show
        runButton.isHidden = currentVehicle != nil || jetpackTouchControls || show
        jumpButton.isHidden = currentVehicle != nil || jetpackTouchControls || show
    }
    private func advanceSightZoom(keyboard:NativeGameBindings.Frame,pad:NativeGameBindings.ControllerFrame,active:Bool,delta:Float) {
        guard active,canUseSightZoom else{touchZoomIn=false;touchZoomOut=false;return}
        let into=touchZoomIn || keyboard.zoomIn || pad.zoomIn
        let out=touchZoomOut || keyboard.zoomOut || pad.zoomOut
        renderer?.advanceCameraSightZoom(direction:(out ? 1:0)-(into ? 1:0),delta:delta)
    }
    @objc private func jump() {
        guard acceptsHeldInput, renderer?.wearingJetpack != true else { return }
        guard !bindingContext.jumpBlocksMelee else { return }
        renderer?.jump()
    }
    @objc private func pressGas() { if acceptsHeldInput { gasPressed = true } }
    @objc private func releaseGas() { gasPressed = false }
    @objc private func pressHandbrake() { if acceptsHeldInput { handbrakePressed = true } }
    @objc private func releaseHandbrake() { handbrakePressed = false }
    @objc private func pressBrake() { if acceptsHeldInput { brakePressed = true } }
    @objc private func releaseBrake() { brakePressed = false }
    private func updateRadioControl() {
        radioButton.isHidden = currentVehicle == nil || renderer?.vehicleKind == "bicycle" || !radio.canSelectStation
        radioButton.setTitle(radio.stationName, for: .normal)
        // The icon keeps its action name; the selected station is its value.
        radioButton.accessibilityLabel = "Change radio station"
        radioButton.accessibilityValue = radio.stationName
        radioButton.accessibilityIdentifier = "gameplay.radio"
    }

    @objc private func nextRadioStation() {
        guard acceptsHeldInput, currentVehicle != nil, renderer?.vehicleKind != "bicycle" else { return }
        radio.next()
        updateRadioControl()
    }
    @objc private func performNearbyMissionAction() {
        guard let nearbyMissionAction else { return }
        missionButton.isHidden = true
        if nearbyMissionAction == "native.weapons" { toggleWeapon() }
        else { gameplay.perform(nearbyMissionAction,payload:nearbyMissionPayload) }
    }

    private func updateNearbyMissionAction(_ state: [String: Any]) {
        nearbyMissionAction = nil
        nearbyMissionPayload = [:]
        guard let job = state["job"] as? [String: Any],
              let remaining = (job["remaining"] as? NSNumber)?.doubleValue,
              remaining <= ((job["radius"] as? NSNumber)?.doubleValue ?? 0) else {
            updatePropertyAction(state)
            return
        }
        let mode = job["mode"] as? String ?? "distance"
        let onFoot = state["onFoot"] as? Bool == true
        let driving = state["driving"] as? Bool == true
        let marked = (job["vehicleId"] as? String) == (state["drivingVehicle"] as? String)
        let stage = job["stage"] as? String ?? ""
        let id = job["id"] as? String ?? ""
        var label: String?
        switch mode {
        case "route":
            let ready = id == "courier" ? onFoot || stage == "delivery" : driving && marked
            if ready {
                nearbyMissionAction = stage == "pickup" ? "job.pickup" : "job.complete"
                label = stage == "pickup" ? "Collect or load mission item" : "Deliver mission item"
            }
        case "fire":
            if stage == "respond", driving && marked {
                nearbyMissionAction = "job.respond"
                label = "Arrive at fire call"
            } else if stage == "extinguish" {
                nearbyMissionAction = "job.extinguish"
                label = "Extinguish fire"
            } else if stage == "rescue", onFoot {
                nearbyMissionAction = "job.complete"
                label = "Rescue person"
            }
        case "heist":
            if stage == "plan", onFoot {
                nearbyMissionAction = "heist.rob"
                label = "Collect heist bag"
            } else if stage == "escape", driving && marked,
                      (state["wanted"] as? NSNumber)?.intValue == 0 {
                nearbyMissionAction = "job.complete"
                label = "Deliver heist bag"
            }
        case "flight":
            if stage == "landing", driving && marked, job["landingReady"] as? Bool == true {
                nearbyMissionAction = "job.complete"
                label = "Finish flight"
            }
        case "distance":
            nearbyMissionAction = "job.complete"
            label = "Complete mission"
        default: break
        }
        missionButton.accessibilityLabel = label
        missionButton.isHidden = nearbyMissionAction == nil
    }

    private func updatePropertyAction(_ state: [String:Any]) {
        missionButton.isHidden = true
        guard currentVehicle == nil, network.health > 0 else { return }
        if state["insideHome"] is [String:Any] {
            nearbyMissionAction = "home.exit"; missionButton.accessibilityLabel = "Exit home"
        } else if let renderer, let homes = state["homes"] as? [[String:Any]],
                  let home = homes.first(where: { value in
                      guard let out = value["out"] as? [NSNumber],out.count>=3 else { return false }
                      return simd_distance(renderer.position,SIMD3(out[0].floatValue,out[1].floatValue,out[2].floatValue)) <= 8
                  }), let id = home["id"] as? String {
            nearbyMissionAction = "home.enter";nearbyMissionPayload = ["home":id]
            missionButton.accessibilityLabel = "Enter \(home["name"] as? String ?? "home")"
        } else if let inventory = state["weaponInventory"] as? [String:Any],
                  let shop = inventory["nearestShop"] as? [String:Any],shop["within"] as? Bool == true {
            nearbyMissionAction = "native.weapons";missionButton.accessibilityLabel = "Open Ammu-Nation"
        }
        missionButton.isHidden = nearbyMissionAction == nil
    }

    private func updateWeaponHUD() {
        guard currentVehicle == nil else {
            if canUseDriverDriveBy {
                gameHUD.updateWeapon(id: weapons.selected, name: weapons.current.name, magazine: magazine, reserve: reserve)
            }
            return
        }
        weaponButton.setTitle(weapons.current.name.uppercased(), for: .normal)
        weaponButton.accessibilityLabel = "Choose weapon. \(weapons.current.name) equipped"
        reloadButton.isHidden = currentVehicle != nil || !usingPistol ||
            (weapons.selected != 39 && (magazine >= weapons.current.capacity || reserve == 0))
        reloadButton.accessibilityLabel = weapons.selected == 39 ? "Detonate planted satchels" : "Reload"
        aimButton.isHidden = currentVehicle != nil || ((!usingPistol || usingMelee) && renderer?.canNativeFootMeleeGuard != true)
        ammoLabel.text = weapons.reloading ? "RELOADING" : "\(weapons.current.name.uppercased()) · \(magazine) / \(reserve)"
        gameHUD.updateWeapon(id: weapons.selected, name: weapons.current.name, magazine: magazine, reserve: reserve)
        if installedWorld == nil || installedWorldReady {
            gameHUD.loadWeaponIcon(server: server, weapon: weapons.selected)
        }
        styleControl(weaponButton,icon:"Touch_weapons",fallback:"circle.grid.2x2.fill",accessibility:"Choose weapon")
        styleControl(reloadButton,icon:"Touch_reload",fallback:"arrow.clockwise",accessibility:weapons.selected == 39 ? "Detonate planted satchels" : "Reload")
        attackButton.setTitle(network.health == 0 ? "RESPAWN" :
                              (usingPistol ? "FIRE" : "HIT"), for: .normal)
        styleControl(attackButton, icon: usingPistol ? "Touch_fire" : nil,
                     fallback: usingPistol ? "scope" : "hand.raised.fingers.spread.fill",
                     accessibility: network.health == 0 ? "Respawn" : usingPistol ? "Fire" : "Hit")
        updateAuxiliaryControls()
    }

    private func setDrivingControls(_ driving: Bool) {
        resetControls()
        vehicleButton.isHidden = false
        let bicycle = driving && renderer?.vehicleKind == "bicycle"
        radioButton.isHidden = !driving || bicycle || !radio.canSelectStation
        updateMovementTouchControls(driving: driving)
        if driving {updateAuxiliaryControls()}else{updateWeaponHUD()}
        if driving { setAiming(false); firePressed = false }
        if !driving { gasPressed = false; brakePressed = false; handbrakePressed = false }
        hornPressed = false;nozzleUpPressed = false;nozzleDownPressed = false
    }

    /// The pedal buttons accept a hold and release on every exit/cancel path.
    /// Flight owns these controls until the pack is removed, including while grounded.
    private func updateMovementTouchControls(driving: Bool) {
        let flight = !driving && renderer?.wearingJetpack == true
        if flight != jetpackTouchControls {
            for button in [runButton, jumpButton, crouchButton, gasButton, brakeButton, handbrakeButton] {
                button.cancelTracking(with: nil)
            }
            run = false
            runButton.layer.borderWidth = 1
            runButton.layer.borderColor = UIColor.white.withAlphaComponent(0.3).cgColor
            gasPressed = false
            brakePressed = false
            handbrakePressed = false
            legacyCrouchUntil = 0
            jetpackTouchControls = flight
        }
        let driver = driving && renderer?.isPassenger != true
        let road = driver && !["plane", "helicopter", "boat", "train"].contains(renderer?.vehicleKind ?? "car")
        let helicopter = driving && renderer?.vehicleKind == "helicopter"
        let bicycle = driving && renderer?.vehicleKind == "bicycle"
        runButton.isHidden = driving || flight
        jumpButton.isHidden = driving || flight
        gasButton.isHidden = !driver && !flight
        brakeButton.isHidden = !driver && !flight
        handbrakeButton.isHidden = !road && !flight
        if !driving { crouchButton.isHidden = flight || renderer?.isChuting == true }
        if flight {
            roadHandbrakeAnchor.isActive = false
            jetpackBrakeAnchor.isActive = true
        } else {
            jetpackBrakeAnchor.isActive = false
            roadHandbrakeAnchor.isActive = true
        }
        styleControl(gasButton, icon: flight || helicopter ? nil : "Touch_gas",
                     fallback: flight || helicopter ? "arrow.up" : "pedal.accelerator.fill",
                     accessibility: flight ? "Hold to rise" : helicopter ? "Climb" : bicycle ? "Pedal" : "Accelerate")
        styleControl(brakeButton, icon: nil,
                     fallback: flight || helicopter ? "arrow.down" : "minus.circle.fill",
                     accessibility: flight ? "Hold to descend" : helicopter ? "Descend" : bicycle ? "Brake" : "Brake or reverse")
        styleControl(handbrakeButton, icon: nil, fallback: flight ? "pause.fill" : "p.circle.fill",
                     accessibility: flight ? "Hold to brake jetpack" : "Hold handbrake")
    }

    /// Metadata and confirmed links can arrive after entry. Refresh only the
    /// contextual controls; setDrivingControls owns the one-time input reset.
    private func updateAuxiliaryControls() {
        let driving=currentVehicle != nil && renderer?.isPassenger != true,working=driving && renderer?.hasVehicleWorkingControls == true
        let nozzle=driving && !working && renderer?.hasJetNozzle == true
        let tow=working && renderer?.vehicleWorkingIsTow == true
        let aircraft=driving && (renderer?.vehicleKind=="plane" || renderer?.vehicleKind=="helicopter")
        let mode="\(currentVehicle?.id ?? "foot"):\(working ? (tow ? "tow":"working") : nozzle ? "nozzle":"normal"):\(aircraft)"
        if mode != auxiliaryMode {
            auxiliaryMode=mode;nozzleUpPressed=false;nozzleDownPressed=false
            cancelTouchRudder()
            renderer?.vehicleWorkingControl=0;renderer?.vehicleJetControl=0
        }
        let dead=network.health<=0
        rudderLeftButton.isHidden = !aircraft || dead
        rudderRightButton.isHidden = !aircraft || dead
        if (!aircraft || dead) && (rudderLeftPressed || rudderRightPressed) {cancelTouchRudder()}
        weaponButton.accessibilityTraits = .button
        reloadButton.accessibilityTraits = .button
        if renderer?.isPassenger==true {
            weaponButton.isHidden=true;reloadButton.isHidden=true;aimButton.isHidden=true;crouchButton.isHidden=true
            attackButton.isHidden = !dead
            if dead{styleControl(attackButton,icon:nil,fallback:"arrow.clockwise",accessibility:"Respawn")}
            return
        }
        if driving {
            let bicycle=renderer?.vehicleKind == "bicycle",unhitch=renderer?.canUnhitchVehicle == true
            let driveBy = !dead && canUseDriverDriveBy
            let firingFromSeat = driveBy && driverDriveBySide != nil
            weaponButton.isHidden = !working && !nozzle && !driveBy
            reloadButton.isHidden = !working && !nozzle && !driveBy
            aimButton.isHidden = bicycle
            crouchButton.isHidden = !unhitch && renderer?.hasLandingGear != true
            attackButton.isHidden = !dead && !bicycle && !firingFromSeat && renderer?.hasVehicleHorn != true
            styleControl(crouchButton,icon:nil,fallback:unhitch ? "link":"airplane.circle",
                         accessibility:unhitch ? "Unhitch vehicle":"Toggle landing gear")
            styleControl(aimButton,icon:nil,fallback:"light.max",accessibility:"Toggle vehicle lights")
            styleControl(attackButton,icon:firingFromSeat ? "Touch_fire" : nil,
                         fallback:dead ? "arrow.clockwise":bicycle ? "arrow.up.circle.fill":firingFromSeat ? "scope":"speaker.wave.2.fill",
                         accessibility:dead ? "Respawn":bicycle ? "Hold and release bunny hop":firingFromSeat ? "Hold drive-by fire":"Hold horn")
            if working {
                styleControl(weaponButton,icon:nil,fallback:"arrow.up",accessibility:tow ? "Hold to raise tow bar":"Hold to raise working part")
                styleControl(reloadButton,icon:nil,fallback:"arrow.down",accessibility:tow ? "Hold to lower tow bar":"Hold to lower working part")
            } else if nozzle {
                styleControl(weaponButton,icon:nil,fallback:"arrow.up.right",accessibility:"Hold to rotate jets forward")
                styleControl(reloadButton,icon:nil,fallback:"arrow.down",accessibility:"Hold to rotate jets downward")
            } else if driveBy {
                styleControl(reloadButton,icon:nil,fallback:"arrow.left",accessibility:"Aim drive-by left")
                styleControl(weaponButton,icon:nil,fallback:"arrow.right",accessibility:"Aim drive-by right")
                reloadButton.backgroundColor = UIColor.black.withAlphaComponent(touchDriveBySide == .left ? 0.7 : 0.3)
                weaponButton.backgroundColor = UIColor.black.withAlphaComponent(touchDriveBySide == .right ? 0.7 : 0.3)
                reloadButton.accessibilityTraits = touchDriveBySide == .left ? [.button, .selected] : .button
                weaponButton.accessibilityTraits = touchDriveBySide == .right ? [.button, .selected] : .button
            }
            return
        }
        let chuting = renderer?.isChuting == true
        let deploy = renderer?.canDeployParachute == true
        let detonator = weapons.selected == 40
        let canGuard=renderer?.canNativeFootMeleeTarget == true
        weaponButton.isHidden = chuting
        reloadButton.isHidden = dead || chuting || !usingPistol || !weapons.permitsManualReload || (weapons.selected != 39 && (magazine>=weapons.current.capacity || reserve==0))
        aimButton.isHidden = dead || chuting || (!canGuard && (!usingPistol || renderer?.supportsFootWeaponAim != true))
        crouchButton.isHidden = chuting || jetpackTouchControls
        attackButton.isHidden = !dead && (chuting ? !deploy : !detonator && !weapons.current.supportsAttack)
        styleControl(crouchButton,icon:nil,fallback:"arrow.down.to.line",accessibility:"Toggle crouch")
        crouchButton.isSelected = renderer?.crouching == true
        crouchButton.backgroundColor = UIColor.black.withAlphaComponent(crouchButton.isSelected ? 0.7:0.3)
        styleControl(aimButton,icon:nil,fallback:"viewfinder",accessibility:canGuard ? "Toggle melee target":"Toggle aim")
        styleControl(attackButton,icon:usingPistol && !dead && !deploy ? "Touch_fire":nil,
                     fallback:dead ? "arrow.clockwise":deploy ? "arrow.up.forward.circle":detonator ? "bolt.circle":usingPistol ? "scope":"hand.raised.fingers.spread.fill",
                     accessibility:dead ? "Respawn":deploy ? "Open parachute":detonator ? "Detonate planted satchels":usingPistol ? "Fire":"Hit")
        attackButton.setTitle(dead ? "RESPAWN":deploy ? "DEPLOY":detonator ? "DETONATE":usingPistol ? "FIRE":"HIT",for:.normal)
    }

    private func vehicleModelName(_ vehicle: RemoteVehicle) -> String {
        let key = String(vehicle.code.split(separator: ".").first ?? "")
        if let name = renderer?.vehicleName(model: key) { return name }
        guard let model = Int(key),
              let catalog = gameplay.state["catalog"] as? [String: Any],
              let cars = catalog["cars"] as? [[String: Any]],
              let entry = cars.first(where: { ($0["model"] as? NSNumber)?.intValue == model }) else {
            return "VEHICLE \(key)"
        }
        return entry["name"] as? String ?? "VEHICLE \(key)"
    }

    private func vehicleModelType(_ vehicle: RemoteVehicle) -> String {
        let key = String(vehicle.code.split(separator: ".").first ?? "")
        if let kind = renderer?.vehicleType(model: key) { return kind }
        guard let model = Int(key),
              let catalog = gameplay.state["catalog"] as? [String: Any],
              let cars = catalog["cars"] as? [[String: Any]],
              let entry = cars.first(where: { ($0["model"] as? NSNumber)?.intValue == model }),
              let type = entry["type"] as? String else { return "car" }
        return type
    }

    private func receiveOriginalHit(_ hit:NativeOriginalWorldVitals.Hit){
        guard network.isReady,network.health>0,network.originalFatal==nil else{return}
        if currentVehicle != nil {
            if network.deferOriginalFatal(hit,drivingCar:renderer?.vehicleKind=="car",speed:Double(renderer?.drivingSpeed ?? 0)){
                resetControls();return
            }
            if network.originalHealth-max(0,hit.damage-network.originalArmour)<1,
               network.deferOriginalImmediateFatal(hit){processOriginalFatal();return}
            var quiet=hit;quiet.quiet=true;_=network.applyOriginalDamage(quiet);return
        }
        _=network.applyOriginalDamage(hit,context:.init(frontMeleeParry:renderer?.canParryOriginalHit(hit)==true,swimming:renderer?.swimming==true))
    }
    private func processOriginalFatal(){
        guard let pending=network.originalFatal else{originalExitToken=nil;return}
        guard originalExitToken != pending.token,
              network.readyOriginalFatal(driving:currentVehicle != nil,wrecked:(renderer?.vehicleHealth ?? 0)<=0) != nil else{return}
        originalExitToken=pending.token
        completeVehicleExit(afterExit:{[weak self] in
            guard let self else{return}
            _=self.network.commitOriginalFatal(pending.token)
            if self.originalExitToken==pending.token{self.originalExitToken=nil}
        })
    }
    private func originalStaffKill(){
        guard network.health>0,network.originalFatal==nil else{return}
        guard currentVehicle != nil else{network.killOriginalPlayer();return}
        if !network.deferOriginalSelfKill(drivingCar:renderer?.vehicleKind=="car",speed:Double(renderer?.drivingSpeed ?? 0)){
            _=network.deferOriginalImmediateSelfKill()
        }
        resetControls();processOriginalFatal()
    }
    private func leaveForOriginalTeleport(){
        audio.cancelReload()
        network.cancelOriginalFatal();originalExitToken=nil
        renderer?.leaveVehicleForOriginalTeleport();currentVehicle=nil
        vehicleButton.setTitle("ENTER CAR",for:.normal);gameHUD.updateVehicle(name:nil,speed:0)
        setDrivingControls(false);radio.stop()
    }
    private func receiveOriginalEvent(_ event:NativeOriginalWorldCommands.Event,packet:[String:Any]){
        guard network.usesOriginalWorldProtocol else{return}
        switch event {
        case .staff(let staff):
            if staff.freeze==true{resetControls()}
            if let hp=staff.health{if hp>=1{network.setOriginalHealth(hp)}else{originalStaffKill()}}
            if let armour=staff.armour{network.setOriginalArmour(armour)}
            _=weapons.applyOriginalStaffWeapons(packet,alive:network.health>0)
            if staff.jetpack,currentVehicle==nil,network.health>0{renderer?.setFlightGear(parachute:weapons.weapons.contains{$0.id==46},jetpack:true)}
            if let skin=staff.skin{_=renderer?.setLocalSkin(skin);network.setLocalSkin(skin)}
            if staff.respawn{network.respawnOriginalPlayer()}
            if staff.clear{network.clearOriginalChat()}
            if let announce=packet["announce"]as?String,!announce.isEmpty{status.text=String(announce.prefix(200))}
        case .repairVehicle:_=renderer?.repairOriginalVehicle()
        case .flipVehicle:_=renderer?.flipOriginalVehicle()
        case .slap(let height):renderer?.liftOriginalPlayer(height)
        case .dress(let skin,let note):
            _=renderer?.setLocalSkin(skin);network.setLocalSkin(skin);if let note{status.text=note}
        case .teleport(let jump):
            guard network.health>0 else{return}
            resetControls();leaveForOriginalTeleport()
            let at = SIMD3(Float(jump.point.x), Float(jump.point.y), Float(jump.point.z))
            _ = placeServerPlayer(at: at, heading: jump.nativeHeading ?? renderer?.cameraDirection, ground: jump.ground)
        case .day(let shift,let hold):renderer?.dayShift=shift;renderer?.dayHold=hold
        case .weather(let weather):renderer?.setWeatherOverride(weather)
        case .cash:gameHUD.updateCash(network.cash)
        case .passive(let on,_):if on{renderer?.cancelWeaponInput()}
        case .shield(let seconds):if seconds>0{status.text="SERVER SPAWN SHIELD: \(Int(ceil(seconds)))S"}
        case .heal(let amount):if currentVehicle==nil,network.health>0{network.setOriginalHealth(network.originalHealth+max(0,amount))}
        case .style:status.text="SERVER FIGHTING STYLE RECEIVED — NATIVE STYLE VARIANTS ARE NOT AVAILABLE YET"
        case .profile:break // A profile view is never a rename of the local actor.
        case .name,.escape,.wake,.vehicleHit:break
        }
    }
    private func stepOriginalGameplay(_ steps:[Double]){
        guard network.usesOriginalWorldProtocol,network.isReady,let renderer else{return}
        for delta in steps{
            if renderer.swimming{originalEffects.extinguish()}
            else if network.health>0,currentVehicle==nil,renderer.hasOriginalWorldFire{_=originalEffects.light()}
            if network.health>0,currentVehicle==nil,!renderer.underwater,renderer.hasOriginalWorldGas{originalEffects.whiff(volume:true)}
            for damage in originalEffects.step(delta:delta){_=network.applyOriginalDamage(.init(damage:damage.amount,weapon:damage.weapon,source:damage.source,quiet:true),context:.init(swimming:renderer.swimming))}
        }
        renderer.setOriginalActorEffects(burning:originalEffects.burning,coughing:originalEffects.coughing)
        processOriginalFatal()
    }
    private func applyLegacyInterior(_ interior: Int?) {
        let previous = renderer?.networkInterior
        renderer?.networkInterior = interior
        if let arrival = pendingLegacySpawn, let interior, previous != interior {
            pendingLegacySpawn = nil
            _ = placeServerPlayer(at: arrival.point, heading: arrival.heading, ground: arrival.ground)
            return
        }
        if let client = (network.legacy as? NativeSAMPWorldConnection)?.client,
           client.state == .selecting || client.state == .spawning { return }
        guard installedWorld == .multiplayer, let interior, interior != 0,
              renderer?.supportsInstalledInterior(interior) != true else { return }
        installedServerPlaced = false
        network.disconnect()
        showInstallationIssue("Server interior " + String(interior) + " is unavailable in this installation.", canImport: false)
    }

    private func installedFirearmPresentation(_ row: NativeISOWeaponModels.Firearm) -> NativeWeaponState.Weapon {
        let pellets = installedWorld == .offline && (25...27).contains(row.id) ? 15
            : (weapons.definition(for: row.id)?.pellets ?? 1)
        return .init(id: row.id, name: row.name, model: row.model, range: row.range,
                     capacity: row.capacity, interval: row.interval, animation: row.animationGroup,
                     fireKind: row.fireKind, damage: row.damage, pellets: pellets, accuracy: row.accuracy)
    }

    private func applyLegacyWeaponSkills(_ levels: [UInt16]) {
        guard installedWorldReady, network.legacy != nil, let renderer else { return }
        let changes = renderer.applyInstalledWeaponSkills(levels)
        for row in changes {
            weapons.updateLegacyFirearm(installedFirearmPresentation(row), slot: row.slot,
                                        reload: renderer.installedReloadDuration(row.id) ?? row.interval)
        }
        if !changes.isEmpty { updateWeaponHUD() }
    }

    private func receiveLegacyEvent(_ event:[String:Any]) {
        switch event["t"]as?String {
        case "sampLocalIdentity":
            renderer?.legacyLocalPlayerID = event["id"] as? UInt16
        case "sampBullet":
            if let bullet = event["bullet"] as? NativeSAMPCombatSync.Remote<NativeSAMPCombatSync.Bullet>,
               let usesFootMarker = event["usesFootMarker"] as? Bool {
                renderer?.receiveLegacyShot(bullet, usesFootMarker: usesFootMarker)
            }
        case "fightingStyle":
            if let style=event["style"] as? UInt8 {renderer?.setNativeFightingStyle(style)}
        case "weaponSkills":
            if let levels = event["levels"] as? [UInt16] { applyLegacyWeaponSkills(levels) }
        case "class":
            if let skin=event["skin"]as?Int{renderer?.setLegacySkin(skin)}
            showLegacyClass(skin:event["skin"]as?Int ?? 7)
        case "spawnInfo":
            if let skin=event["skin"]as?Int{refreshLegacySpawnInfo(skin:skin,selection:event["selection"]as?Bool==true)}
        case "sampTrailers":
            guard let generation = event["generation"] as? UInt64, generation == network.sampGameplayGeneration,
                  let links = event["links"] as? [NativeCouplingLink], let revision = event["revision"] as? Int else { return }
            let connection = "samp-\(generation)"
            renderer?.setVehicleCouplingConnection(connection)
            renderer?.applyVehicleCouplings(links, revision: revision, connection: connection)
            updateAuxiliaryControls()
        case "sampGameplay":
            guard let command=event["event"]as?NativeSAMPGameplayCommands.Event else{return}
            if command.command == .reset { renderer?.setVehicleCouplingConnection(nil) }
            renderer?.receiveLegacyGameplay(command)
            switch command.command {
            case .vehiclePosition(let id,_),.vehicleHeading(let id,_):
                if currentVehicle?.id==String(id) {currentVehicle=network.vehicles[String(id)]}
            default:break
            }
            if network.serverInputBlocked{resetControls()}
        case "spawn":
            legacyAimSender.reset()
            legacyClassSkin=nil;renderer?.cancelActorSelection();updateLegacyClassAdmission()
            if let picker = presentedViewController as? UIAlertController,
               picker.title == "SELECT CHARACTER", !picker.isBeingDismissed {
                picker.dismiss(animated: false)
            }
            renderer?.legacySpawned(generation:network.sampGameplayGeneration)
            weapons.resetClientWeapons();weapons.setClientWeaponReady(true)
            if let skin=event["skin"]as?Int{renderer?.setLegacySkin(skin)}
        case "skin":if let skin=event["id"]as?Int{renderer?.setLegacySkin(skin)}
        case "facing":
            if let facing = event["heading"] as? Float, installedWorld != .multiplayer || installedServerPlaced {
                renderer?.setLegacyPlayerFacing(facing)
            }
        case "interior": applyLegacyInterior(event["id"] as? Int)
        case "specialAction":
            if let action=event["id"]as?Int,let renderer {renderer.setFlightGear(parachute:weapons.weapons.contains{$0.id==46},jetpack:action==2)}
        case "weapon":
            let id=event["id"]as?Int ?? 0,amount=event["amount"]as?Int ?? 0
            switch event["action"]as?String{case "give":_ = weapons.giveClientWeapon(id,amount:amount)
            case "ammo":_ = weapons.setClientAmmo(id,amount:amount)
            case "reset":_ = weapons.resetClientWeapons()
            case "select":_ = weapons.selectOriginalWeapon(id)
            default:break};updateWeaponHUD()
        case "rpc":
            guard let id=event["id"]as?Int,let byte=UInt8(exactly:id),let data=event["data"]as?Data,let bits=event["bits"]as?Int else{return}
            if legacyArtwork?.receive(id:byte,data:data)==true{return}
            do {
                let rpc=NativeSAMPProtocol.RPC(id:byte,data:data,bits:bits)
                if let object=try NativeSAMPObjects.decode(rpc){try renderer?.receiveLegacyObject(object)}
                else if let ui=try NativeSAMPServerUI.decode(rpc){applyLegacyUI(ui)}
            }catch{status.text="INVALID SERVER WORLD OR MENU MESSAGE"}
        case "sampLocalTasksCleared":
            renderer?.clearLegacyActorTasks()
        case "exitForced":
            if currentVehicle != nil {
                renderer?.releaseServerVehicle(useStandingPose: event["useStandingPose"] as? Bool == true)
                currentVehicle = nil
                vehicleButton.setTitle("ENTER CAR", for: .normal)
                gameHUD.updateVehicle(name: nil, speed: 0)
                setDrivingControls(false)
                radio.stop()
            }
        default:break
        }
    }
    private func configureLegacyArtwork() {
        guard let legacy=network.legacy as?NativeSAMPWorldConnection,legacy.client.version == .dl else{return}
        legacy.importedPedestrianAvailable = { [weak self] skin in self?.renderer?.hasImportedLegacyPedestrian(skin) == true }
        do {
            let root=FileManager.default.urls(for:.cachesDirectory,in:.userDomainMask)[0].appendingPathComponent("SAMPModels",isDirectory:true)
            let cache=try NativeSAMPArtworkCache(root:root,namespace:legacy.client.address)
            let session=try NativeSAMPArtworkSession(cache:cache,sendRPC:{[weak legacy] rpc in
                var payload=NativeSAMPProtocol.Writer();payload.bytes(rpc.payload)
                return legacy?.client.sendRPC(rpc.id,payload)==true
            },importer:{[weak self, weak legacy] model,dff,txd,completion in
                guard let renderer=self?.renderer else{completion(.failure(NativeSAMPArtwork.Failure.cancelled));return}
                let source=self?.legacyArtwork?.sourceURL(for:model.txd)
                let dictionary=source?.pathExtension.lowercased()=="txd" ? source?.deletingPathExtension().lastPathComponent:nil
                renderer.importLegacyModel(model,dff:dff,txd:txd,dictionary:dictionary) { result in
                    completion(result)
                    if case .success = result, model.type == 1 { legacy?.refreshImportedPedestrians() }
                }
            })
            session.onWorld = {[weak self]in self?.renderer?.legacyVirtualWorld=$0}
            session.onReset = { [weak self, weak legacy] in
                self?.renderer?.clearLegacyModels()
                legacy?.refreshImportedPedestrians()
            }
            session.onGenerationChanged = {[weak self]_ in self?.renderer?.invalidateLegacyImports()}
            session.onStatus = {[weak self] state in
                guard let self else{return}
                let ready=state.phase == .idle || state.phase == .ready
                self.updateLegacyClassAdmission()
                if let error=state.failure{self.status.text="SERVER MODEL DOWNLOAD FAILED: \(error)"}
                else if !ready{self.status.text="SERVER MODELS: \(state.importedModels) / \(state.requiredModels)"}
            }
            legacyArtwork=session
        }catch{status.text="CANNOT PREPARE SERVER MODEL CACHE: \(error)"}
    }
    private func showLegacyClass(skin:Int){
        legacyClassSkin=skin
        let presentation=UUID();legacyClassPresentation=presentation
        guard view.window != nil, legacyDialog == nil else{return};resetControls()
        let show={ [weak self] in
            guard let self,self.presentedViewController==nil else{return}
            guard self.legacyDialog == nil, self.legacyClassPresentation==presentation,let currentSkin=self.legacyClassSkin else{return}
            let panel=UIAlertController(title:"SELECT CHARACTER",message:self.legacyClassMessage(skin:currentSkin),preferredStyle:.actionSheet)
            let step: (Int) -> Void = { [weak self] delta in
                guard let self, self.legacyClassPresentation == presentation else { return }
                self.sendLegacyClassAction(["t":"classStep", "delta":delta])
            }
            panel.addAction(UIAlertAction(title:"Previous",style:.default){_ in step(-1)})
            let spawn=UIAlertAction(title:"SPAWN",style:.default){[weak self]_ in
                guard let self, self.legacyClassPresentation == presentation, let current=self.legacyClassSkin else{return}
                self.requestLegacyClassSpawn(skin:current)
            }
            spawn.isEnabled=self.legacyClassCanSpawn(skin:currentSkin)
            panel.addAction(spawn)
            panel.addAction(UIAlertAction(title:"Next",style:.default){_ in step(1)})
            panel.addAction(UIAlertAction(title:"Back to servers",style:.cancel){[weak self]_ in self?.dismiss(animated:true)})
            panel.popoverPresentationController?.sourceView=self.view;panel.popoverPresentationController?.sourceRect=CGRect(x:self.view.bounds.midX,y:self.view.bounds.midY,width:1,height:1)
            self.present(panel,animated:false)
        }
        if let current=presentedViewController{current.dismiss(animated:false,completion:show)}else{show()}
    }
    private var legacyClassArtworkReady:Bool {
        guard let phase=legacyArtwork?.status.phase else{return true}
        return phase == .idle || phase == .ready
    }
    private func refreshLegacySpawnInfo(skin:Int,selection:Bool){
        // Only refresh an already owned class choice. Live spawn-data updates
        // neither replace its actor nor open/dismiss menus or reset controls.
        guard selection,legacyClassSkin != nil else{return}
        legacyClassSkin=skin;renderer?.setLegacySkin(skin)
        updateLegacyClassAdmission()
    }
    private func legacyClassCanSpawn(skin:Int)->Bool {
        legacyClassSkin==skin && renderer?.actorSelectionState?.allowsLegacySpawn(skin:skin,artworkReady:legacyClassArtworkReady)==true
    }
    private func legacyClassMessage(skin:Int)->String {
        let model=renderer?.actorSelectionState?.legacyClassMessage(skin:skin) ?? "Skin \(skin)\nWAITING FOR CHARACTER MODEL"
        var lines = [model]
        if let issue = legacyArtwork?.status.failure { lines.append("Server model download failed: " + issue.description) }
        else if !legacyClassArtworkReady { lines.append("WAITING FOR SERVER MODEL DOWNLOADS") }
        if legacyClassScenery == .unavailable { lines.append("Class preview scenery is unavailable in this installation.") }
        return lines.joined(separator: "\n")
    }
    private func updateLegacyClassAdmission(){
        guard let panel=presentedViewController as?UIAlertController,
              panel.title=="SELECT CHARACTER" else{return}
        guard let skin=legacyClassSkin else{
            panel.message="CHARACTER SELECTION DISCONNECTED"
            panel.actions.first(where:{$0.title=="SPAWN"})?.isEnabled=false
            return
        }
        panel.message=legacyClassMessage(skin:skin)
        panel.actions.first(where:{$0.title=="SPAWN"})?.isEnabled=legacyClassCanSpawn(skin:skin)
    }
    private func actorSelectionChanged(_ state:NativeActorSelection.State){
        updateLegacyClassAdmission()
        if state.phase == .unavailable,let message=state.message{status.text=message}
    }
    private func requestLegacyClassSpawn(skin:Int){
        // Recheck at activation: resource/source ownership may change after the
        // action was enabled. Canonical server skin identity remains untouched.
        guard legacyClassCanSpawn(skin:skin) else{
            status.text=legacyClassMessage(skin:skin)
            if legacyClassSkin==skin{DispatchQueue.main.async{[weak self]in
                guard let self,self.legacyClassSkin==skin else{return}
                self.showLegacyClass(skin:skin)
            }}
            return
        }
        sendLegacyClassAction(["t":"spawn"])
    }
    private func sendLegacyClassAction(_ message: [String: Any]) {
        guard legacyDialog == nil, legacyClassSkin != nil else { return }
        guard network.legacy?.send(message) != true else { return }
        status.text = "CHARACTER REQUEST COULD NOT BE SENT"
        if let picker = presentedViewController as? UIAlertController,
           picker.title == "SELECT CHARACTER", !picker.isBeingDismissed {
            picker.dismiss(animated: false) { [weak self] in self?.presentLegacyDialogOrClass() }
        } else {
            presentLegacyDialogOrClass()
        }
    }
    private func replaceLegacyDialog(with model: NativeSAMPServerUI.Dialog?) {
        resetControls()
        let previous = legacyDialog
        let panel = model.map { model in
            NativeSAMPDialogController(dialog: model) { [weak self] data in
                self?.network.legacy?.send(["t": "rpc", "data": data]) == true
            }
        }
        legacyDialog = panel
        panel?.onAnswered = { [weak self, weak panel] in
            guard let self, let panel, self.legacyDialog === panel else { return }
            self.legacyDialog = nil
            self.presentLegacyDialogOrClass()
        }
        if let previous {
            previous.invalidate { [weak self] in self?.presentLegacyDialogOrClass() }
        } else {
            presentLegacyDialogOrClass()
        }
    }

    private func presentLegacyDialogOrClass() {
        guard !gameStopped, view.window != nil else { return }
        if let current = presentedViewController, current.isBeingDismissed {
            if current.transitionCoordinator?.animate(alongsideTransition: nil, completion: { [weak self] _ in self?.presentLegacyDialogOrClass() }) != true {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in self?.presentLegacyDialogOrClass() }
            }
            return
        }
        guard let panel = legacyDialog else {
            if presentedViewController == nil, let skin = legacyClassSkin,
               (network.legacy as? NativeSAMPWorldConnection)?.client.state == .selecting {
                showLegacyClass(skin: skin)
            }
            return
        }
        if let current = presentedViewController {
            if current !== panel {
                current.dismiss(animated: false) { [weak self] in self?.presentLegacyDialogOrClass() }
            }
        } else {
            present(panel, animated: false)
        }
    }

    private func applyLegacyUI(_ event:NativeSAMPServerUI.Event){
        if case .dialog(let model)=event {
            replaceLegacyDialog(with: model)
            return
        }
        if legacyOverlay==nil {
            let overlay=NativeSAMPTextDrawOverlay(onSend:{[weak self]in self?.network.legacy?.send(["t":"rpc","data":$0]) == true})
            overlay.frame=view.bounds;overlay.autoresizingMask=[.flexibleWidth,.flexibleHeight]
            overlay.onSelectionChanged = { [weak self] in self?.legacySelection=$0;self?.resetControls() }
            overlay.onUnsupported = { [weak self] _,reason in self?.status.text="SERVER RESOURCE: \(reason)" }
            legacyOverlay=overlay;view.addSubview(overlay)
        }
        legacyOverlay?.apply(event)
    }

    @objc private func toggleWeapon() {
        guard !offlineDeathRecovery.arrestPending else { return }
        if canUseDriverDriveBy { toggleTouchDriveBy(.right); return }
        if weapons.usesClientOwnedInventory {
            guard currentVehicle==nil,presentedViewController==nil else{return};resetControls()
            let menu=UIAlertController(title:"WEAPONS",message:nil,preferredStyle:.actionSheet)
            for weapon in weapons.weapons {menu.addAction(UIAlertAction(title:weapon.name,style:.default){[weak self]_ in
                guard let self else{return};self.renderer?.cancelWeaponInput();_ = self.weapons.selectOriginalWeapon(weapon.id);self.updateWeaponHUD()
            })}
            if installedWorld == .offline, let renderer,
               let pickup = renderer.nearbyInstalledWeaponPickups(ownsWeapon: weapons.ownsOfflineWeapon).first(where: { weapons.offlinePickupNeedsSwap($0.weapon) }),
               let name = weapons.definition(for: pickup.weapon)?.name {
                menu.addAction(UIAlertAction(title: "Swap for \(name)", style: .default) { [weak self] _ in
                    guard let self else { return }
                    self.renderer?.collectInstalledWeaponPickup(at: ProcessInfo.processInfo.systemUptime,
                                                                matching: pickup.source.id, ownsWeapon: self.weapons.ownsOfflineWeapon) { [weak self] id, ammunition in
                        self?.collectOfflineWeaponPickup(id, amount: ammunition, swap: true) == true
                    }
                })
            }
            menu.addAction(UIAlertAction(title:"Cancel",style:.cancel))
            menu.popoverPresentationController?.sourceView=weaponButton;menu.popoverPresentationController?.sourceRect=weaponButton.bounds
            present(menu,animated:true);return
        }
        if currentVehicle != nil && (renderer?.hasJetNozzle == true || renderer?.hasVehicleWorkingControls == true) { return }
        guard currentVehicle == nil else { status.text = "EXIT THE VEHICLE TO EQUIP"; return }
        guard presentedViewController == nil else { return }
        heldKeys.removeAll(); firePressed = false; setAiming(false)
        let panel = NativeWeaponShopPanel()
        panel.modalPresentationStyle = .overFullScreen
        panel.onAction = { [weak self] action, payload in self?.gameplay.perform(action, payload: payload) }
        panel.onNavigate = { [weak self] point in self?.gameHUD.radar.waypoint = point }
        panel.update(gameplay.state["weaponInventory"] as? [String: Any] ?? [:],
                     cash: (gameplay.state["cash"] as? NSNumber)?.intValue ?? 0, onFoot: true)
        weaponPanel = panel
        present(panel, animated: true)
    }

    @objc private func toggleAim() {
        guard acceptsHeldInput else { return }
        if currentVehicle != nil {
            if renderer?.isPassenger == false { renderer?.vehicleLights.toggle() }
            return
        }
        if renderer?.canNativeFootMeleeTarget == true {
            touchMeleeGuard.toggle();setAiming(false)
            aimButton.backgroundColor=UIColor.black.withAlphaComponent(touchMeleeGuard ? 0.7:0.3)
        } else {setAiming(usingMelee ? false:!aiming)}
    }
    @objc private func toggleGear() {
        guard acceptsHeldInput else { return }
        if renderer?.isPassenger == false, renderer?.hasLandingGear == true { renderer?.toggleLandingGear() }
    }
    @objc private func pressNozzleUp() { if acceptsHeldInput && currentVehicle != nil && (renderer?.hasJetNozzle == true || renderer?.hasVehicleWorkingControls == true) { nozzleUpPressed = true } }
    @objc private func pressNozzleDown() { if acceptsHeldInput && currentVehicle != nil && (renderer?.hasJetNozzle == true || renderer?.hasVehicleWorkingControls == true) { nozzleDownPressed = true } }
    @objc private func releaseNozzleUp() { nozzleUpPressed = false }
    @objc private func releaseNozzleDown() { nozzleDownPressed = false }
    @objc private func pressRudderLeft() {
        guard acceptsHeldInput,network.health>0,bindingContext.controlsVehicle,bindingContext.aircraft else{return}
        rudderLeftPressed=true
    }
    @objc private func pressRudderRight() {
        guard acceptsHeldInput,network.health>0,bindingContext.controlsVehicle,bindingContext.aircraft else{return}
        rudderRightPressed=true
    }
    @objc private func releaseRudderLeft() {rudderLeftPressed=false}
    @objc private func releaseRudderRight() {rudderRightPressed=false}
    private func cancelTouchRudder() {
        rudderLeftPressed=false;rudderRightPressed=false
        rudderLeftButton.cancelTracking(with:nil);rudderRightButton.cancelTracking(with:nil)
    }
    @objc private func toggleCrouch() {
        guard acceptsHeldInput else { return }
        if currentVehicle != nil {if renderer?.canUnhitchVehicle == true {renderer?.releaseVehicleCoupling()}else{toggleGear()};return}
        guard currentVehicle == nil, let renderer, !renderer.wearingJetpack, network.health > 0 else { return }
        legacyCrouchUntil=ProcessInfo.processInfo.systemUptime+0.12
        renderer.toggleCrouch()
        crouchButton.backgroundColor = UIColor.black.withAlphaComponent(renderer.crouching ? 0.7 : 0.3)
    }
    private func setAiming(_ value: Bool) {
        aiming = value && usingPistol && !usingMelee && currentVehicle == nil && renderer?.canMaintainFootAim == true
        renderer?.aiming = aiming
        aimButton.isSelected = aiming
        gameHUD.setAiming(aiming, scoped: weapons.selected == 34)
        aimButton.backgroundColor = UIColor.black.withAlphaComponent(aiming ? 0.7 : 0.3)
        updateSightZoomControls()
    }
    private func reconcileAimOwnership() {
        if aiming && renderer?.canMaintainFootAim != true {setAiming(false)}
    }
    private var canUseDriverDriveBy: Bool {
        installedWorld == .offline && currentVehicle != nil && !network.passive && network.health > 0 &&
            renderer?.hasVehicleWorkingControls != true && renderer?.hasJetNozzle != true && renderer?.canDriverDriveBy == true
    }

    private var driverDriveBySide: NativeDriveByResources.Side? {
        (renderer?.cameraLookDirection ?? touchDriveBySide?.rawValue).flatMap(NativeDriveByResources.Side.init(rawValue:))
    }

    private func toggleTouchDriveBy(_ side: NativeDriveByResources.Side) {
        guard acceptsHeldInput else { return }
        firePressed = false
        hornPressed = false
        touchDriveBySide = touchDriveBySide == side ? nil : side
        renderer?.cameraLookDirection = touchDriveBySide?.rawValue
        updateAuxiliaryControls()
    }

    @objc private func pressFire() {
        guard acceptsHeldInput else { return }
        if currentVehicle != nil && network.health>0 {
            if canUseDriverDriveBy && driverDriveBySide != nil { firePressed = true }
            else if renderer?.vehicleKind == "bicycle" { bunnyHopPressed = true }
            else { hornPressed = true }
            return
        }
        firePressed = true;attack()
    }
    @objc private func releaseFire() { firePressed = false;hornPressed = false;bunnyHopPressed=false }
    @objc private func cancelFirePress() {
        releaseFire()
        if installedWorld == .offline, [16, 17, 18, 39].contains(weapons.selected) { renderer?.cancelWeaponInput() }
    }

    @objc private func reload() {
        guard acceptsHeldInput else{return}
        if canUseDriverDriveBy { toggleTouchDriveBy(.left); return }
        guard currentVehicle == nil,renderer?.isClimbing != true,renderer?.swimming != true,renderer?.isChuting != true else { return }
        if weapons.selected == 39 { detonateSatchels(); return }
        guard usingPistol, weapons.permitsManualReload else { return }
        guard !weapons.reloading, magazine < weapons.current.capacity, reserve > 0 else { return }
        if weapons.usesClientOwnedInventory {
            if weapons.reloadOriginal() {
                renderer?.cancelWeaponInput()
                _ = renderer?.playInstalledReload()
                audio.reload(weapon: weapons.selected)
                updateWeaponHUD()
            }
            return
        }
        let requestID=weapons.beginReloadRequest()
        let connection=network.inventoryConnection
        var dispatchReturned=false,synchronouslyRejected=false
        gameplay.perform("weapon.reload",reportSuccess:false) { [weak self] result in
            guard let self else{return}
            guard self.network.inventoryConnection==connection else{return}
            self.weapons.finishReloadRequest(id:requestID,succeeded:result)
            if result == false {
                if !dispatchReturned {synchronouslyRejected=true}
                self.renderer?.cancelReloadAnimation()
                self.audio.cancelReload()
            }
        }
        dispatchReturned=true
        guard !synchronouslyRejected,acceptsHeldInput,network.inventoryConnection==connection else{return}
        if renderer?.playInstalledReload() != true {
            let clips = NativeWeaponAnimation.forWeapon(weapons.selected)
            renderer?.fireWeapon(clip: renderer?.crouching == true ? clips.crouchReload : clips.reload, duration: 1.8)
        }
        audio.reload(weapon: weapons.selected)
        updateWeaponHUD()
    }

    @objc private func attack() {
        guard acceptsHeldInput, !weaponCycle.busy else { return }
        guard let renderer else { return }
        if currentVehicle != nil && network.health > 0 { return }
        if network.health == 0 {
            if installedWorld == .offline {
                respawnInInstalledWorld()
            } else {
                status.text = "RESPAWN REQUESTED"
                network.respawn()
            }
            return
        }
        if renderer.isChuting {renderer.openParachute();return}
        guard currentVehicle == nil else { status.text = "EXIT THE VEHICLE TO FIGHT"; return }
        guard !network.passive else { status.text = "TURN OFF PASSIVE MODE TO FIGHT"; return }
        guard !renderer.swimming,!renderer.isClimbing else { return }
        if weapons.selected==40 {
            guard weapons.synchronized,renderer.canUseFootUtility else{return}
            detonateSatchels();return
        }
        if usingPistol && renderer.hasNativeFootWeaponTiming {
            _ = renderer.requestFootWeaponFire()
            return
        }
        if weapons.current.isMelee {
            // Damage belongs to the accepted animation's hit marker. A rejected
            // request, missing definition or a buffered press cannot hit early.
            guard (weapons.canFire || canUseOfflineMelee),renderer.hasNativeFootMeleeTiming else{return}
            _ = renderer.requestFootMeleeAttack()
            return
        }
        // Unsupported jetpack weapon types must not fall back to wall-clock
        // firing through the flight animation. Armed flight is capability-gated.
        guard !renderer.wearingJetpack else { return }
        guard renderer.canRequestFootWeaponFire,weapons.current.supportsAttack else{return}
        let now = ProcessInfo.processInfo.systemUptime
        let firedWeapon=weapons.current
        guard now - lastAttackTime >= firedWeapon.interval,let ray=currentShotRay(weapon:weapons.selected,left:false) else { return }
        let ticket = weapons.usesClientOwnedInventory ? nil : network.reserveShot()
        guard (weapons.usesClientOwnedInventory || ticket != nil),weapons.fire(ticket:ticket) else{return}
        lastAttackTime = now
        if firedWeapon.isGun {
            updateWeaponHUD()
            let clips = NativeWeaponAnimation.forWeapon(firedWeapon.id)
            renderer.fireWeapon(clip: firedWeapon.fireKind == "PROJECTILE" ? "grenade/weapon_throw/n/1" : renderer.crouching ? clips.crouchFire : clips.fire,
                                duration: firedWeapon.fireKind == "PROJECTILE" ? 0.8 : Float(firedWeapon.interval))
            emitWeaponShot(weapon: firedWeapon.id, left: false,ticket:ticket,ray:ray)
            return
        }
    }

    private func detonateSatchels() {
        if installedWorld == .offline { renderer?.detonateInstalledSatchels() }
        else { network.detonateSatchels() }
    }

    private var meleeCandidates:[NativeMeleeTargeting.Candidate] {
        // Protection excludes living targets. Fallen bodies remain available
        // to the ground-strike selector using their displayed pose.
        let living=Set((renderer?.livingRemotePlayers ?? network.orderedPlayers.filter{!$0.passive && $0.life>0}).map(\.id))
        let people:[NativeMeleeTargeting.Candidate]=(renderer?.presentedRemotePlayers ?? network.orderedPlayers).filter {
            ($0.life <= 0 || living.contains($0.id)) && $0.code.hasPrefix("s") && $0.ridingVehicleID == nil
        }.map {
            NativeMeleeTargeting.Candidate(id:$0.id,feet:$0.position,heading:$0.heading,crouching:$0.crouching,
                down:$0.down != 0,dead:$0.life <= 0)
        }
        let pedestrians:[NativeMeleeTargeting.Candidate]=(renderer?.presentedAmbientPedestrians ?? []).map{
            NativeMeleeTargeting.Candidate(id:$0.targetID,feet:SIMD3<Float>($0.position),heading:Float($0.heading),
                crouching:$0.state?.crouching ?? false,down:$0.down,dead:$0.dead)
        }
        return people+pedestrians
    }

    private func respawnInInstalledWorld() {
        guard let renderer else { return }
        offlineDeathRecovery = .attempted
        audio.cancelReload()
        resetControls()
        do {
            let atHospital = try renderer.respawnInInstalledWorld()
            if currentVehicle != nil {
                currentVehicle = nil
                setDrivingControls(false)
                vehicleButton.setTitle("ENTER CAR", for: .normal)
                gameHUD.updateVehicle(name: nil, speed: 0)
                radio.stop()
            }
            refreshInstalledParking(renderer)
            weapons.restoreOfflineRounds([], selected: 0)
            applyOfflineVitals(.init(health: 100, armour: 0, damageRemainder: 0))
            offlineDeathRecovery = .arriving(since: offlineActionTime.seconds)
            worldLoading.show(title: "SAN ANDREAS", detail: atHospital ? "Loading the hospital surroundings…" : "Loading the starting area…")
            previousAudioPosition = nil
            saveOfflinePosition()
            status.text = atHospital ? "RECOVERED AT HOSPITAL" : "RECOVERED IN SAN ANDREAS"
        } catch { showInstallationIssue(String(describing: error), canImport: false) }
    }

    private func advanceOfflineArrest(at now: TimeInterval) {
        guard let renderer else { return }
        if renderer.driving && (offlineDeathRecovery.canBeginArrest || offlineDeathRecovery.vehicleCapturePending) {
            renderer.advanceOfflineVehicleCapture(onStart: {
                self.offlineDeathRecovery = .vehicleCapture
                self.audio.cancelReload()
                self.resetControls()
                self.status.text = "POLICE AT DRIVER DOOR"
            }, onReady: { [weak self, weak renderer] in
                guard let self, let renderer, self.renderer === renderer else { return }
                self.completeVehicleExit(afterExit: { [weak self, weak renderer] in
                    guard let self, let renderer, self.renderer === renderer else { return }
                    let pulled = renderer.finishOfflineVehicleCapture()
                    if self.offlineDeathRecovery.vehicleCapturePending {
                        self.offlineDeathRecovery = .alive
                        if !pulled { self.status.text = nil }
                    }
                })
            })
            if offlineDeathRecovery.vehicleCapturePending && !renderer.offlineVehicleCapturePending {
                offlineDeathRecovery = .alive
                status.text = nil
            }
            return
        }
        if offlineDeathRecovery.vehicleCapturePending {
            renderer.cancelOfflineVehicleCapture()
            offlineDeathRecovery = .alive
        }
        if !offlineDeathRecovery.arrestPending {
            guard offlineDeathRecovery.canBeginArrest, network.health > 0, renderer.beginOfflineArrest() else { return }
            offlineDeathRecovery = .arresting(since: now)
            audio.cancelReload()
            resetControls()
            status.text = "BUSTED"
            return
        }
        guard network.health > 0, renderer.offlineArrestIsActive else {
            renderer.cancelOfflineArrest()
            offlineDeathRecovery = .alive
            if network.health > 0 { status.text = nil }
            return
        }
        guard offlineDeathRecovery.arrestIsDue(at: now) else { return }
        do {
            try renderer.finishOfflineArrest()
            refreshInstalledParking(renderer)
            weapons.restoreOfflineRounds([], selected: 0)
            applyOfflineVitals(.init(health: 100, armour: 0, damageRemainder: 0))
            offlineDeathRecovery = .arriving(since: now)
            worldLoading.show(title: "SAN ANDREAS", detail: "Loading the police station surroundings…")
            previousAudioPosition = nil
            saveOfflinePosition()
            status.text = "RELEASED AT POLICE STATION"
        } catch {
            renderer.cancelOfflineArrest()
            offlineDeathRecovery = .alive
            status.text = "The police station entrance is unavailable."
        }
    }

    private func finishRespawn() {
        audio.cancelReload()
        resetControls()
        if network.usesOriginalWorldProtocol{
            leaveForOriginalTeleport()
            if network.originalRespawnWasDead{originalEffects.reset();renderer?.setOriginalActorEffects(burning:false,coughing:false);weapons.reviveOriginalWeapons()}
            let arrival = NativeOriginalWorldProtocol.defaultArrival
            guard placeServerPlayer(at: arrival.point, heading: arrival.heading) else { return }
            status.text="RESPAWNED";return
        }
        if network.positionAcknowledgements {
            // The fenced TP has already placed the actor. A late health ACK
            // must not undo a newer placement or revoke newly acquired roles.
            status.text="RESPAWNED";return
        }
        if currentVehicle != nil {
            currentVehicle=nil
            renderer?.exitVehicle()
            vehicleButton.setTitle("ENTER CAR",for:.normal)
            setDrivingControls(false);radio.stop()
        }
        renderer?.teleport(x:1480,y:-1738,z:13);status.text="RESPAWNED AT THE CITY CENTRE"
    }

    private var canUseOfflineMelee: Bool {
        installedWorld == .offline && installedWorldReady && weapons.current.isMelee && renderer?.hasNativeFootMeleeTiming == true
    }

    private func consumeFootMeleeHit(_ event:NativeMeleeEvent)->Bool {
        guard let renderer,applicationActive,presentedViewController == nil,currentVehicle == nil,!weaponCycle.busy,
              network.health>0,!network.passive,!renderer.swimming,!renderer.isChuting,
              renderer.hasNativeFootMeleeTiming,weapons.selected==event.weapon,weapons.current.isMelee,
              renderer.canEmitFootCombatMarker else{return false}
        if canUseOfflineMelee {
            if recordIsolatedGameplay { isolatedUnarmedStrikes += 1 }
            if renderer.strikeInstalledCivilian(event) { audio.meleeHit(weapon:event.weapon) }
            return true
        }
        guard weapons.canFire, network.recordMeleeStrike(weapon:event.weapon) else { return false }
        // A valid miss still advances the remote animation counter. Damage
        // remains conditional on a selected visible victim and live transport.
        guard let target=NativeMeleeTargeting.select(event:event,candidates:meleeCandidates,visible:renderer.hasClearShot),
              network.sendMeleeHit(to:target.id,weapon:event.weapon,attack:event.attack,aside:event.aside) else{return true}
        audio.meleeHit(weapon:event.weapon)
        status.text="MELEE ATTACK ON \(network.players[target.id]?.name.uppercased() ?? "PEDESTRIAN")"
        return true
    }

    private func consumeFootWeaponShot(weapon: Int, left: Bool)->Bool {
        guard let renderer, applicationActive, presentedViewController == nil, currentVehicle == nil, !weaponCycle.busy,
              network.health > 0, !network.passive, !renderer.swimming, !renderer.isChuting,
              renderer.hasNativeFootWeaponTiming, weapons.selected == weapon, usingPistol,
              renderer.canEmitFootWeaponShot,
              let ray=currentShotRay(weapon:weapon,left:left) else { return false }
        if weapons.usesClientOwnedInventory {
            return NativeWeaponShotDelivery.deliver(weapon:weapon,left:left,inventory:weapons,
                readiness:{renderer.weaponReady=$0},emission:{[self] weapon,left in
                    updateWeaponHUD();emitWeaponShot(weapon:weapon,left:left,ticket:nil,ray:ray)
                })
        }
        guard let ticket=network.reserveShot() else{return false}
        return NativeWeaponShotDelivery.deliver(weapon: weapon, left: left,ticket:ticket, inventory: weapons,
            readiness: { renderer.weaponReady = $0 }, emission: { [self] weapon, left,ticket in
                updateWeaponHUD()
                emitWeaponShot(weapon: weapon, left: left,ticket:ticket,ray:ray)
            })
    }

    /// Freeze valid geometry before reserving/spending a ticket. Emission is
    /// synchronous, so both hands retain their own event-time ray snapshot.
    private struct CapturedWeaponShot {
        let ray:NativeShotTargeting.Ray
        let ordinary:NativeLocalShots.Input?
    }

    private func advanceDriverCombat(delta: Double, side: NativeDriveByResources.Side?, firing: Bool) {
        guard let renderer else { return }
        guard canUseDriverDriveBy, acceptsHeldInput, !weaponCycle.busy else {
            touchDriveBySide = nil
            renderer.cancelDriverDriveBy()
            return
        }
        let weapon = weapons.current
        if firing && magazine == 0 && reserve > 0 && !weapons.reloading,
           weapons.reloadOriginal() {
            audio.reload(weapon: weapon.id)
            updateWeaponHUD()
        }
        measuringShot("driver") {
            renderer.advanceDriverDriveBy(delta: delta, side: side, firing: firing, weapon: weapon, ready: weapons.canFire) { input, ray in
                guard measuringShot("inventory", { weapons.consumeDriverAnimationShot(weapon:weapon.id) }) else{return false}
                updateWeaponHUD()
                emitWeaponShot(weapon:weapon.id,left:false,ticket:nil,ray:.init(ray:ray,ordinary:input))
                return true
            }
        }
    }
    private func currentShotRay(weapon:Int,left:Bool)->CapturedWeaponShot? {
        guard let renderer,let muzzle=renderer.weaponMuzzle(weapon:weapon,left:left),
              let definition=weapons.definition(for:weapon) else{return nil}
        // Do not spawn a shot past a wall merely because an extended barrel
        // crossed it. Retain the existing safe body origin in that case.
        let clear=simd_distance(muzzle.safetyOrigin,muzzle.origin)<0.0001 ||
            renderer.hasClearShot(from:muzzle.safetyOrigin,to:muzzle.origin)
        guard let ray=NativeShotTargeting.Ray(origin:clear ? muzzle.origin:muzzle.safetyOrigin,
                     direction:renderer.aimDirection,range:definition.range)else{return nil}
        let ordinary=renderer.captureLocalShot(weapon:weapon,left:left,range:definition.range,pellets:definition.pellets,
            accuracy:definition.accuracy,damage:Double(definition.damage ?? 0),muzzle:muzzle,barrelClear:clear)
        return CapturedWeaponShot(ray:ray,ordinary:ordinary)
    }

    /// Shared effects/network emission uses the captured event-time hand muzzle.
    /// Unavailable or wall-obstructed poses retain the safe body-origin fallback.
    /// Animation-event firing never restarts a clip here.
    private func emitWeaponShot(weapon: Int, left: Bool,ticket:NativeShotTicket?,ray captured:CapturedWeaponShot) {
        guard let renderer,let definition=weapons.definition(for:weapon) else { return }
        let ray=captured.ray
        renderer.recordWeaponShot(weapon:weapon,origin:ray.origin,direction:ray.direction)
        if installedWorld == .offline, definition.fireKind == "INSTANT_HIT" {
            measuringShot("alert") { renderer.alertInstalledCivilians(from: ray.origin) }
        }
        if definition.fireKind == "PROJECTILE" {
            if installedWorld == .offline {
                renderer.fireInstalledProjectile(weapon: weapon, ray: ray)
                audio.shot(weapon: weapon)
            } else {
                network.sendWeaponShot(weapon: weapon, from: ray.origin,
                    to: ray.point(at:max(5,min(100,ray.range))), player: nil,ticket:ticket)
            }
            return
        }
        if let input=captured.ordinary {
            guard let frame=measuringShot("resolve", { renderer.resolveLocalShot(input) })else{return}
            measuringShot("effects") {
                renderer.presentLocalShot(frame,input:input,left:left,beforePellets:{[audio]in
                    self.measuringShot("audio") {
                        if weapon == 38 { audio.acceptedMinigunShot() } else { audio.shot(weapon:weapon) }
                    }
                })
            }
            if installedWorld == .offline { measuringShot("damage") { renderer.applyInstalledShots(frame, input: input) } }
            else { network.sendOrdinaryShotBatch(weapon:weapon,claims:frame.claims,ticket:ticket) }
            return
        }
        if weapon == 38 { audio.acceptedMinigunShot() } else { audio.shot(weapon: weapon) }
        guard installedWorld != .offline else { return }
        if NativeStreamShotTargets.weapons.contains(weapon) {
            let candidates=renderer.livingRemotePlayers.map {
                NativeShotTargeting.Candidate(id:$0.id,point:$0.position+SIMD3(0,0,0.9))
            } + renderer.presentedAmbientPedestrians.filter{!$0.dead}.map{
                NativeShotTargeting.Candidate(id:$0.targetID,point:SIMD3<Float>($0.position)+SIMD3(0,0,0.9))
            }
            let targets=NativeStreamShotTargets.players(ray:ray,candidates:candidates,
                visible:{renderer.hasClearShot(from:$0,to:$1)})
            network.sendWeaponShot(weapon:weapon,from:ray.origin,to:ray.end,player:nil,ticket:ticket,streamPlayers:targets)
            return
        }
        let candidates=renderer.livingRemotePlayers.map {
            NativeShotTargeting.Candidate(id:$0.id,point:NativeShotTargeting.torso(feet:$0.position))
        } + renderer.presentedAmbientPedestrians.filter{!$0.dead}.map{
            NativeShotTargeting.Candidate(id:$0.targetID,point:NativeShotTargeting.torso(feet:SIMD3<Float>($0.position)))
        }
        let target=NativeShotTargeting.select(ray:ray,aiming:aiming,candidates:candidates,
            visible:{renderer.hasClearShot(from:$0,to:$1)})
        network.sendWeaponShot(weapon:weapon,from:ray.origin,to:target?.point ?? ray.end,player:target?.id,ticket:ticket)
    }

    @objc private func openGameplay() {
        if network.usesClientOwnedWeapons {openChat();return}
        guard presentedViewController == nil else { return }
        heldKeys.removeAll();firePressed=false
        let panel = NativeGameplayPanel()
        panel.modalPresentationStyle = .overFullScreen
        panel.onAction = { [weak self] action, payload in self?.gameplay.perform(action, payload: payload) }
        panel.onAnimations = { [weak self, weak panel] in
            panel?.dismiss(animated: true) { self?.openAnimations() }
        }
        panel.update(gameplay.state)
        gameplayPanel = panel
        present(panel, animated: true)
    }

    @objc private func openAnimations() {
        guard presentedViewController == nil, let renderer else { return }
        heldKeys.removeAll(); firePressed = false
        let panel = NativeAnimationPanel(clips: renderer.animationClips)
        panel.onPlay = { [weak renderer] name, loop in renderer?.playAnimation(name, looping: loop) }
        panel.onStop = { [weak renderer] in renderer?.clearAction() }
        panel.modalPresentationStyle = .overFullScreen
        present(panel, animated: true)
    }

    private var nearbyTrafficVehicleForEntry:NativeAmbientTrafficScene.Frame? {
        guard let renderer else { return nil }
        if installedWorld == .offline { return renderer.stoppedAmbientTrafficForEntry }
        guard network.canRequestTrafficVehicle else { return nil }
        return renderer.presentedAmbientTraffic.filter {
            simd_distance(SIMD3<Float>($0.body.position),renderer.position)<=8
        }.min {
            simd_distance(SIMD3<Float>($0.body.position),renderer.position)<simd_distance(SIMD3<Float>($1.body.position),renderer.position)
        }
    }

    @objc private func toggleVehicle() {
        guard acceptsHeldInput else{return}
        guard let renderer else { return }
        if currentVehicle == nil, bindingContext.guarding, renderer.canNativeFootMeleeAlternate {performBinding(.meleeAlternate);return}
        if renderer.isClimbing {renderer.letGoOfLedge();return}
        if installedWorld == .offline, renderer.wearingJetpack { renderer.dropInstalledJetpack(); return }
        if renderer.canDropJetpack {network.sendChat("/dropjetpack");return}
        if vehicleDoorApproach.pending != nil{vehicleDoorApproach.cancel();status.text="VEHICLE ENTRY CANCELLED";return}
        if trafficVehicleEntry.pending != nil{cancelTrafficApproach();status.text="VEHICLE ENTRY CANCELLED";return}
        if network.pendingVehicleEntry != nil{network.cancelVehicleEntry();status.text="VEHICLE ENTRY CANCELLED";return}
        if let car = currentVehicle {
            if [1,3,5,6].contains(renderer.riderWireAction) {status.text="ENTERING VEHICLE";return}
            var announced = false
            if renderer.beginVehicleExit(onStart: { announced = self.network.beginLegacyVehicleExit(car.id) },
                                         onBlocked: { [weak self] in self?.status.text = "NO ROOM TO EXIT AT THIS DOOR" },
                                         onReady: { [weak self] in self?.completeVehicleExit(notifyLegacyExit: !announced,continueMovement:true) }) {return}
            completeVehicleExit(continueMovement:true);return
        }
        let registered = nearestRegisteredVehicleForEntry(using: renderer)
        if let traffic=nearbyTrafficVehicleForEntry {
            let distance = registered.map { simd_distance($0.position, renderer.position) } ?? .infinity
            if simd_distance(SIMD3<Float>(traffic.body.position),renderer.position)<distance {
                if installedWorld == .offline {
                    if let vehicle = renderer.promoteStoppedTrafficForEntry(traffic) { requestRegisteredVehicle(vehicle) }
                    else { status.text = "MOVE BESIDE THE DRIVER'S DOOR" }
                    return
                }
                if trafficVehicleEntry.request(traffic.identity.id,at:ProcessInfo.processInfo.systemUptime) {
                    if network.requestTrafficVehicle(traffic.identity.id){status.text="APPROACHING VEHICLE"}
                    else{trafficVehicleEntry.cancel();status.text="VEHICLE REQUEST COULD NOT BE SENT"}
                }
                return
            }
        }
        requestRegisteredVehicle(registered)
    }
    private func admitInstalledSeat(_ vehicle: RemoteVehicle, seat: Int) -> Bool {
        guard installedWorld == .multiplayer else { return true }
        guard let renderer else { return false }
        let predicted = renderer.predictedVehicle(vehicle)
        if installedServerPlaced, renderer.registeredVehicleReadyForEntry(predicted, serverDriver: seat == 0 && network.legacy is NativeSAMPWorldConnection) { return true }
        let message = "This vehicle or its road is outside the verified original installation."
        if network.legacy != nil || network.usesOriginalWorldProtocol {
            installedServerPlaced = false
            network.disconnect()
            showInstallationIssue(message, canImport: false)
        } else {
            if seat == 0 { network.releaseUnusableDriverGrant(vehicle.id) }
            else { network.sendPassengerExit(renderer.position, heading: renderer.direction) }
            status.text = message
        }
        return false
    }

    private func enterAsDriver(_ vehicle: RemoteVehicle, serverPlacement: Bool = false) {
        // A held glance remains physical input through the ordinary door
        // approach. Keep only camera keys across the contextual control reset;
        // movement/actions and forced or blocked handoffs still reset normally.
        let entryGlance = !serverPlacement && currentVehicle == nil && acceptsHeldInput && network.health > 0
            ? heldKeys.filter { [NativeGameBindings.Key.q.rawValue, NativeGameBindings.Key.e.rawValue].contains(Int($0.rawValue)) }
            : []
        saveOfflinePosition()
        cancelTrafficApproach()
        currentVehicle = vehicle
        audio.cancelReload()
        let kind = vehicleModelType(vehicle)
        renderer?.enter(vehicle, kind: kind, serverPlacement: serverPlacement)
        vehicleButton.setTitle(kind == "bicycle" ? "DISMOUNT" : kind == "boat" ? "EXIT BOAT" : "EXIT CAR", for: .normal)
        let modelName = vehicleModelName(vehicle)
        status.text = kind == "plane" ? "PILOTING \(modelName.uppercased()) · RIGHT STICK UP TO CLIMB" :
                kind == "helicopter" ? "PILOTING \(modelName.uppercased()) · GAS TO RISE" :
                "\(kind == "bicycle" ? "RIDING" : "DRIVING") \(modelName.uppercased())"
        gameHUD.updateVehicle(name: modelName, speed: 0)
        setDrivingControls(true)
        heldKeys.formUnion(entryGlance)
        if kind == "bicycle" { radio.stop() }
        else { radio.enter(model:Int(vehicle.code.split(separator:".").first ?? "") ?? 0) }
        updateRadioControl()
    }

    private func nearestRegisteredVehicleForEntry(using renderer: NativeWorldRenderer, matching targetID: String? = nil,
                                                 passengerOnly: Bool = false) -> RemoteVehicle? {
        let withinReach = registeredCars.filter { targetID == nil || $0.id == targetID }
            .map(renderer.predictedVehicle)
            .map { (vehicle: $0, distance: simd_distance_squared($0.position, renderer.position)) }
            .filter { candidate in
                guard candidate.distance <= 64 else { return false }
                let model = Int(candidate.vehicle.code.split(separator: ".").first ?? "")
                return model.map(NativeOriginalCarPhysics.isRemoteControlled) != true
            }
            .sorted { $0.distance < $1.distance }
        return withinReach.first {
            (installedWorld == nil || renderer.registeredVehicleReadyForEntry($0.vehicle))
                && (!passengerOnly || renderer.availablePassengerSeat(vehicle: $0.vehicle) != nil)
        }?.vehicle
    }

    private func enterAsPassenger() {
        guard acceptsHeldInput, bindingContext.passengerEntry, network.health > 0,
              network.pendingVehicleEntry == nil, trafficVehicleEntry.pending == nil, let renderer else { return }
        requestRegisteredVehicle(nearestRegisteredVehicleForEntry(using: renderer, passengerOnly: true), passengerOnly: true)
    }

    private func requestRegisteredVehicle(_ candidate: RemoteVehicle?, passengerOnly: Bool = false) {
        guard acceptsHeldInput, currentVehicle == nil, let renderer else { return }
        guard let nearest = candidate else {
            status.text = passengerOnly ? "NO AVAILABLE PASSENGER SEAT WITHIN 8 M" : "NO AVAILABLE VEHICLE WITHIN 8 M"
            return
        }
        if nearest.legacyLocked == true {
            status.text = "VEHICLE LOCKED"
            return
        }
        if installedWorld != nil,
           ["car","bike","bicycle"].contains(vehicleModelType(nearest)) {
            let occupied=nearest.driverID != nil || network.orderedPlayers.contains{$0.vehicleID==nearest.id}
            let seat=(passengerOnly || occupied) ? renderer.availablePassengerSeat(vehicle:nearest):0
            guard let seat,let door=renderer.vehicleEntryDoor(nearest,seat:seat) else {
                status.text="NO SUPPORTED APPROACH TO THIS DOOR";return
            }
            if simd_distance(SIMD2(door.feet.x,door.feet.y),SIMD2(renderer.position.x,renderer.position.y))>0.16 {
                vehicleDoorApproach.begin(vehicle:nearest.id,seat:seat,passengerOnly:passengerOnly,feet:renderer.position,side:door.side)
                renderer.cancelWeaponInput();setAiming(false)
                status.text="APPROACHING VEHICLE";return
            }
        }
        if installedWorld == .offline {
            guard renderer.prepareOfflineDriverEntry(nearest) else {
                status.text = "MOVE BESIDE THE DRIVER'S DOOR"
                return
            }
            enterAsDriver(nearest)
            return
        }
        let occupied=nearest.driverID != nil || network.orderedPlayers.contains{$0.vehicleID==nearest.id}
        if passengerOnly || occupied {
            guard let seat=renderer.availablePassengerSeat(vehicle:nearest)else{status.text="NO PASSENGER SEAT AVAILABLE";return}
            _=network.requestEnter(nearest,seat:seat)
        }else{_=network.requestEnter(nearest)}
    }

    private func advanceVehicleDoorApproach(delta:Double,allowed:Bool,interrupted:Bool)->SIMD2<Float>? {
        guard let task=vehicleDoorApproach.pending else{return nil}
        guard let renderer else{vehicleDoorApproach.cancel();return nil}
        let car=nearestRegisteredVehicleForEntry(using:renderer,matching:task.vehicle)
        let target=car.flatMap{ $0.legacyLocked == true ? nil:renderer.vehicleEntryDoor($0,seat:task.seat,side:task.side) }
        switch vehicleDoorApproach.step(delta:delta,feet:renderer.position,target:target,camera:renderer.cameraHeading,
            allowed:allowed && currentVehicle==nil && network.health>0,interrupted:interrupted) {
        case .waiting(let movement):return movement
        case .arrived(let completed):
            // Reaching a door grants no ownership. The ordinary server
            // request may still fail or find that another player took it.
            // Recheck the latest seat and door too. A driver or passenger
            // can take the previous seat while this walking task is active.
            requestRegisteredVehicle(car,passengerOnly:completed.passengerOnly)
            return .zero
        case .cancelled:status.text="VEHICLE APPROACH CANCELLED";return nil
        }
    }

    private func sendCurrentPosition(moving:Bool,running:Bool,tuck:Double,paused:Bool) {
        guard network.isReady, installedWorld == nil || installedServerPlaced, let renderer else{return}
        if network.legacySpectating {
            if let eye=renderer.legacySpectatorPosition{_=network.sendSpectatorPosition(point:eye,keys:legacyKeys,axes:legacyAxes)}
            return
        }
        if renderer.isPassenger {
            network.sendPassengerPosition(renderer.passengerWirePosition,heading:renderer.direction,action:renderer.riderWireAction,velocity:renderer.passengerVelocity,paused:paused,
                weapon:renderer.effectiveWireWeapon,keys:legacyKeys,axes:legacyAxes,
                boardingFeet:renderer.passengerBoardingFeet, boardingHeading: renderer.boardingFacing,legacyRoot:renderer.legacySeatedPedRoot)
            return
        }
        if network.legacy != nil, let feet = renderer.driverBoardingFeet {
            network.sendPosition(feet, heading: renderer.boardingFacing, moving: false, running: false,
                                 weapon: renderer.effectiveWireWeapon, paused: paused)
            return
        }
        network.sendPosition(currentVehicle == nil ? renderer.position : renderer.vehicleWirePosition, heading: renderer.direction, moving: moving,
                                 running: running,
                                 vehicle: currentVehicle, speed: renderer.drivingSpeed,
                                 steer: renderer.steeringInput,
                                 pitch:currentVehicle == nil ? renderer.personalFlightPitch:renderer.vehicleNose,
                                 roll:currentVehicle == nil ? renderer.personalFlightRoll:renderer.vehicleRoll,
                                 vehicleHealth: renderer.vehicleHealth,
                                 vehicleDamage:renderer.vehicleDamage,lights:renderer.vehicleLights,horn:renderer.vehicleHorn,siren:renderer.vehicleSiren,
                                 airborne: renderer.footWireAirborne, weapon:renderer.effectiveWireWeapon,
                                 firing: renderer.isFiring, animation: network.legacy is NativeSAMPWorldConnection ? renderer.legacyFootWireAnimation : renderer.footWireAnimation,
                                 crouching: renderer.crouching,swimState: renderer.swimmingState,
                                 swimPitch: renderer.swimmingPitch,swimRatio: renderer.swimmingRatio,
                                 movement:renderer.footWireMovementRatio,aim:renderer.footWireAim,
                                 action:currentVehicle != nil ? renderer.riderWireAction:renderer.footWireAction,
                                 velocity:renderer.currentWireVelocity,angularVelocity:renderer.currentWireAngularVelocity,
                                 kit:renderer.vehicleWireKit(tuck:tuck, preciseAircraftNozzle:network.legacy is NativeSAMPWorldConnection),vehicleWork:renderer.vehicleWorkingValue,paused:paused,support:renderer.footWireSupport,down:renderer.footWireDown,legacyRotation:renderer.legacyVehicleQuaternion,legacyKeys:legacyKeys,legacyAxes:legacyAxes,legacySpecialKeys:legacySpecialKeys)
        if let legacy = network.legacy as? NativeSAMPWorldConnection, let currentVehicle,
           let cab = UInt16(currentVehicle.id), let trailer = renderer.legacyTrailerBody {
            legacy.sendTrailerBody(trailer, cab: cab)
        }
    }

    private func requestVehicleCoupling(_ request:NativeVehicleCoupling.Request)->Bool {
        // A broken physical constraint must still be released while a menu
        // covers player input. Attaching a new target remains an input action.
        let detaching=request.trailer==nil
        if let legacy = network.legacy as? NativeSAMPWorldConnection {
            guard detaching || acceptsHeldInput, network.isReady, network.health > 0,
                  request.parent == currentVehicle?.id, let cab = UInt16(request.parent) else { return false }
            if let target = request.trailer {
                guard let trailer = UInt16(target) else { return false }
                return legacy.client.changeDriverTrailer(cab: cab, trailer: trailer)
            }
            return legacy.client.changeDriverTrailer(cab: cab, trailer: nil)
        }
        guard (detaching || acceptsHeldInput),network.isReady,network.health>0,
              network.couplingAcknowledgements,network.couplingRevision != nil,
              let vehicle=currentVehicle,let renderer,let connection=network.inventoryConnection else{return false}
        var moves:[(String,[String:Any])]=[]
        for id in [Optional(request.parent),request.trailer].compactMap({$0}) where id != vehicle.id {
            guard let packet=renderer.vehicleCouplingMovePacket(id) else{return false}
            moves.append((id,packet))
        }
        // Snapshot the current physics frame before any callback can observe
        // a hitch. Ordinary200ms position publication is not acquisition data.
        sendCurrentPosition(moving:renderer.drivingSpeed>0.05,running:false,tuck:vehicleTuck,paused:!acceptsHeldInput)
        for (id,packet) in moves {
            guard (detaching || acceptsHeldInput),network.isReady,network.health>0,
                  network.inventoryConnection==connection,currentVehicle?.id==vehicle.id else{return false}
            network.sendVehicleMove(id,state:packet)
        }
        guard (detaching || acceptsHeldInput),network.isReady,network.health>0,
              network.inventoryConnection==connection,currentVehicle?.id==vehicle.id else{return false}
        return network.requestCoupling(parent:request.parent,trailer:request.trailer,kind:request.kind.rawValue) { [weak self] accepted in
            guard let self,self.network.inventoryConnection==connection else{return}
            if !accepted {self.renderer?.rejectVehicleCoupling(request)}
        }
    }

    private func completeVehicleExit(ejection:NativeBikeEjection.Event?=nil,wrecked:Bool=false,water:Bool=false,
                                     notifyLegacyExit:Bool=true,continueMovement:Bool=false,afterExit:(()->Void)?=nil) {
        guard let renderer,currentVehicle != nil else{return}
        let carryMovement=NativeVehicleExitInput.canContinue(active:acceptsHeldInput,
            voluntary:continueMovement && ejection == nil && !wrecked && !water,alive:network.health>0 && renderer.health>0)
        let movementKeys=heldKeys.filter { NativeVehicleExitInput.movementKeys.contains(Int($0.rawValue)) }
        let movementController:GCController?
        if carryMovement,let owner=admittedInputController,owner === activeGameController,
           let pad=owner.extendedGamepad,
           NativeVehicleExitInput.hasMovement(NativeInputMath.stick(x:pad.leftThumbstick.xAxis.value,
               y:pad.leftThumbstick.yAxis.value,deadzone:Float(appSettings.snapshot.controllerDeadzone))) {
            movementController=owner
        }else{movementController=nil}
        let passenger=renderer.isPassenger
        let parked = renderer.vehicleWirePosition, heading = renderer.direction
        let pitch = renderer.vehicleNose, roll = renderer.vehicleRoll
        let damage = renderer.vehicleDamage,work=renderer.vehicleWorkingValue,health=renderer.vehicleHealth
        let legacyRotation=renderer.legacyVehicleQuaternion
        guard renderer.exitVehicle(ejection:ejection,wrecked:wrecked,water:water) else {
            let vehicleID=currentVehicle?.id
            renderer.deferVehicleExit { [weak self,weak renderer] in
                guard let self,let renderer,self.renderer === renderer,self.currentVehicle?.id==vehicleID else{return}
                self.completeVehicleExit(ejection:ejection,wrecked:wrecked,water:water,notifyLegacyExit:notifyLegacyExit,continueMovement:continueMovement,afterExit:afterExit)
            }
            return
        }
        if installedWorld == .offline, var parkedCar = currentVehicle {
            parkedCar.position = parked
            parkedCar.heading = heading
            parkedCar.pitch = pitch
            parkedCar.roll = roll
            parkedCar.health = health
            parkedCar.damage = damage
            parkedCar.work = work ?? parkedCar.work
            if parkedCar.id.hasPrefix("zgta-original-parked/") { relocatedOfflineVehicles[parkedCar.id] = parkedCar }
            if let index = offlineVehicles.firstIndex(where: { $0.id == parkedCar.id }) {
                offlineVehicles[index] = parkedCar
            }
            renderer.remoteVehicles = registeredCars
        } else if let currentVehicle {
            let notify = notifyLegacyExit && ejection == nil && !wrecked && !water
            if passenger{network.sendPassengerExit(renderer.position,heading:renderer.direction,notifyLegacyExit:notify)}else{network.sendExit(renderer.position, parked: parked, heading: heading, pitch: pitch, roll: roll,
                             vehicle: currentVehicle, vehicleHealth:health,vehicleDamage:damage,vehicleWork:work,
                             footHeading:renderer.direction,legacyRotation:legacyRotation,notifyLegacyExit:notify)}
        }
        currentVehicle = nil
        vehicleButton.setTitle("ENTER CAR", for: .normal)
        gameHUD.updateVehicle(name: nil, speed: 0)
        if carryMovement {
            stick.preserveGesture { setDrivingControls(false) }
            heldKeys.formUnion(movementKeys)
            carriedMovementController=movementController
            exitControllerCarry.begin(admitted:movementController != nil)
        }else{setDrivingControls(false)}
        radio.stop()
        afterExit?()
    }

    /// Sample before advancing the exit queue. Only the currently admitted
    /// physical controller can supply intent; blocked input cannot skip a task.
    private func updateExitMovementIntent() {
        let keyboard=NativeGameBindings.keyboard(Set(heldKeys.map {Int($0.rawValue)}),context:.init())
        var left=SIMD2<Float>.zero,target=false,dpad=false
        if let owner=admittedInputController,owner === activeGameController,let pad=owner.extendedGamepad {
            left=NativeInputMath.stick(x:pad.leftThumbstick.xAxis.value,y:pad.leftThumbstick.yAxis.value,
                                     deadzone:Float(appSettings.snapshot.controllerDeadzone))
            target=controllerPreset == .classic ? pad.rightShoulder.isPressed:pad.leftTrigger.isPressed
            dpad=[pad.dpad.up,pad.dpad.down,pad.dpad.left,pad.dpad.right].contains {$0.isPressed}
        }
        renderer?.exitFootIntent=NativeVehicleExitInput.requested(active:acceptsHeldInput && currentVehicle != nil,
            keyboard:SIMD2(keyboard.sideways,keyboard.forward),keyboardTarget:keyboard.aim,
            touch:SIMD2(Float(stick.value.x),Float(-stick.value.y)),pad:left,padTarget:target,
            padDpad:dpad,mouseTarget:availableMouseInput?.rightButton?.isPressed == true)
    }

    private func showObjective(_ state: [String: Any]) {
        let race = state["race"] as? [String: Any]
        let activeRace = race?["stage"] as? String == "running" && race?["joined"] as? Bool == true
        let job = state["job"] as? [String: Any]
        let exploration = state["exploration"] as? [String: Any]
        let target = activeRace ? race?["target"] as? [String: Any] :
            job?["target"] as? [String: Any] ?? exploration?["tracked"] as? [String: Any]
        let name = activeRace ? "MULTIPLAYER RACE" :
            (job?["name"] as? String ?? (target == nil ? "" : "EXPLORATION")).uppercased()
        let stage = activeRace ? "CHECKPOINT" : (job?["stage"] as? String ?? "").uppercased()
        if let target {
            let x = (target["x"] as? NSNumber)?.floatValue ?? 0
            let y = (target["y"] as? NSNumber)?.floatValue ?? 0
            let position = renderer?.position ?? SIMD3<Float>(1480, -1738, 13)
            let angle = atan2(x - position.x, y - position.y)
            var turn = angle - (renderer?.cameraDirection ?? 0)
            while turn > .pi { turn -= 2 * .pi }
            while turn < -.pi { turn += 2 * .pi }
            let arrow = turn < -.pi / 5 ? "◀" : turn > .pi / 5 ? "▶" : "▲"
            let distance = Int(hypot(x - position.x, y - position.y))
            objective.text = "\(name)  ·  \(stage)\n\(arrow) \(target["name"] as? String ?? "OBJECTIVE")  ·  \(distance) M"
        } else if job != nil {
            objective.text = "\(name)  ·  \(stage)\nOPEN JOBS FOR OBJECTIVE"
        } else { objective.text = "" }
    }

    private func updateRadarTarget(_ state: [String: Any]) {
        let race = state["race"] as? [String: Any]
        let activeRace = race?["stage"] as? String == "running" && race?["joined"] as? Bool == true
        let job = state["job"] as? [String: Any]
        let exploration = state["exploration"] as? [String: Any]
        let target = activeRace ? race?["target"] as? [String: Any] :
            job?["target"] as? [String: Any] ?? exploration?["tracked"] as? [String: Any]
        if let x = (target?["x"] as? NSNumber)?.floatValue,
           let y = (target?["y"] as? NSNumber)?.floatValue {
            gameHUD.radar.target = SIMD2(x, y)
            renderer?.objective = SIMD2(x, y)
        } else {
            gameHUD.radar.target = nil
            renderer?.objective = nil
        }
    }

    private func maybeAdvanceCheckpoint(_ state: [String: Any]) {
        guard state["driving"] as? Bool == true else { return }
        if let race = state["race"] as? [String: Any],
           race["stage"] as? String == "running", race["joined"] as? Bool == true,
           let index = (race["index"] as? NSNumber)?.intValue,
           let total = (race["total"] as? NSNumber)?.intValue,
           let remaining = (race["remaining"] as? NSNumber)?.doubleValue,
           let radius = (race["radius"] as? NSNumber)?.doubleValue,
           remaining <= radius {
            let action = index == total ? "race.finish" : "race.checkpoint"
            let key = "race:\(race["started"] ?? ""): \(index):\(action)"
            let now = Date()
            if now.timeIntervalSince(lastAutomaticCheckpoint[key] ?? .distantPast) >= 5 {
                lastAutomaticCheckpoint[key] = now
                gameplay.perform(action)
            }
            return
        }
        guard
              let job = state["job"] as? [String: Any],
              job["mode"] as? String == "checkpoints",
              let index = (job["index"] as? NSNumber)?.intValue,
              let total = (job["total"] as? NSNumber)?.intValue,
              let remaining = (job["remaining"] as? NSNumber)?.doubleValue,
              let radius = (job["radius"] as? NSNumber)?.doubleValue,
              remaining <= radius else { return }
        let id = job["id"] as? String ?? "route"
        if ["patrol", "pizza"].contains(id),
           (job["vehicleId"] as? String) != (state["drivingVehicle"] as? String) { return }
        let action = index == total ? "job.complete" : "job.checkpoint"
        let key = "\(id):\(job["started"] ?? ""): \(index):\(action)"
        let now = Date()
        if now.timeIntervalSince(lastAutomaticCheckpoint[key] ?? .distantPast) < 5 { return }
        lastAutomaticCheckpoint[key] = now
        gameplay.perform(action)
    }

    @objc private func tick(_ link: CADisplayLink) {
        if networkStarted { network.tickConnection(now:ProcessInfo.processInfo.systemUptime) }
        guard installedWorld == nil || installedWorldReady else { return }
        let active = applicationActive && view.window != nil
        let offline = installedWorld == .offline
        // Offline presentation can render the loaded scene while admission is
        // pending, but its player/vehicle physics must wait for PLAY as well.
        let simulationActive = active && (!offline || (presentedViewController == nil && sessionPlayable))
        let populationActive = simulationActive && (!offline || sessionPlayable)
        renderer?.setOfflinePresentationActive(populationActive)
        let timing = frameClock.advance(timestamp: link.timestamp, active: simulationActive)
        if offline, populationActive {
            offlineActionTime.advance(by: timing.delta)
            renderer?.advanceOfflineClock(by: timing.delta)
        }
        renderer?.advanceRemoteFootPresentation(at:ProcessInfo.processInfo.systemUptime,active:active)
        renderer?.advanceAmbientPedestrians(at: ProcessInfo.processInfo.systemUptime, active: populationActive,
                                            offlineDelta: timing.delta)
        renderer?.advanceAmbientTraffic(at:ProcessInfo.processInfo.systemUptime,active:populationActive)
        if offline, populationActive { advanceOfflineArrest(at: offlineActionTime.seconds) }
        if offline {
            let now = offlineActionTime.seconds
            if populationActive, offlineDeathRecovery.isDue(health: network.health, at: now) {
                respawnInInstalledWorld()
            }
            let opacity = CGFloat(offlineDeathRecovery.blackOpacity(at: now))
            if offlineDeathFade.alpha != opacity { offlineDeathFade.alpha = opacity }
        }
        if trafficVehicleEntry.pending != nil,let renderer {
            if !acceptsHeldInput || currentVehicle != nil{cancelTrafficApproach()}
            else {
                let vehicles=network.orderedVehicles.map{NativeTrafficVehicleEntry.Vehicle(id:$0.id,trafficID:$0.trafficSourceID)}
                let result=trafficVehicleEntry.poll(at:ProcessInfo.processInfo.systemUptime,vehicles:vehicles,ready:{id in
                    self.nearestRegisteredVehicleForEntry(using: renderer, matching: id) != nil
                })
                switch result {
                case .ready(let id):requestRegisteredVehicle(nearestRegisteredVehicleForEntry(using: renderer, matching: id))
                case .expired:status.text="SERVER DID NOT MAKE THIS VEHICLE AVAILABLE"
                case .waiting:break
                }
            }
        }
        if recordIsolatedGameplay { isolatedSimulationSteps += timing.steps.count }
        if timing.discontinuity {
            // A foreground render hitch skips simulation debt, but cannot
            // synthesize releases for a held stick/key or the touch aim latch.
            if timing.invalidatesInput { resetControls() }
            renderer?.rebaseLegacyObjectClock()
        }
        let delta = Float(timing.delta)
        updateExitMovementIntent()
        stepOriginalGameplay(timing.steps)
        weapons.tick()
        if network.usesOriginalWorldProtocol {
            if let rows=weapons.outgoingOriginalGuns(),network.sendOriginalGuns(rows){weapons.originalGunsSent(rows)}
            gameHUD.updateCash(network.cash)
        }
        updateControllerPresentation()
        let controller = activeGameController?.extendedGamepad
        pollControllerMenu(controller)
        var acceptsInput = active && presentedViewController == nil && sessionPlayable && !legacySelection &&
            !network.originalInputBlocked && !offlineDeathRecovery.arrestPending
        if !acceptsInput && inputWasAvailable { resetControls() }
        inputWasAvailable = acceptsInput
        if jetpackTouchControls != (currentVehicle == nil && renderer?.wearingJetpack == true) {
            updateMovementTouchControls(driving: currentVehicle != nil)
        }
        // Over-full-screen panels leave the game visible, so UIKit does not
        // always repeat viewDidAppear when keyboard input should resume.
        if acceptsInput,view.window != nil,!isFirstResponder { becomeFirstResponder() }
        if acceptsInput && firePressed && weapons.selected != 40 && renderer?.hasNativeFootWeaponTiming != true &&
            renderer?.hasNativeFootMeleeTiming != true && currentVehicle == nil { attack() }
        if stick.value != .zero { footMovementFromStick = true }
        var forward = Float(-stick.value.y)
        var sideways = Float(stick.value.x)
        let context=bindingContext
        updateSightZoomControls()
        let analogLook = usesFootLookDrag(in: context.mode) ? CGPoint.zero : lookStick.value
        var steering = Float(analogLook.x)
        var lookVertical = Float(-analogLook.y)
        var cameraLookX: Float = currentVehicle != nil ? steering : 0
        var cameraLookY: Float = currentVehicle != nil ? lookVertical : 0
        if currentVehicle != nil {
            steering = sideways;lookVertical = forward;forward = 0
        }
        var lift: Float = 0
        let keyboard=NativeGameBindings.keyboard(Set(heldKeys.map {Int($0.rawValue)}),context:context)
        var horn = currentVehicle != nil && (hornPressed || keyboard.horn)
        var jets: Float = context.nozzle && !context.working ? (nozzleUpPressed ? 1:0)-(nozzleDownPressed ? 1:0):0
        var working=NativeGameBindings.workingControl(context:context,keyboard:keyboard.working,
            touchRaise:nozzleUpPressed,touchLower:nozzleDownPressed)
        if keyboard.moving {
            forward = keyboard.forward
            if currentVehicle == nil {
                sideways = keyboard.sideways
                footMovementFromStick = false
            }
        }
        if context.aircraft {
            sideways=keyboard.sideways != 0 ? keyboard.sideways:NativeGameBindings.touchAircraftRudder(
                left:rudderLeftPressed,right:rudderRightPressed,context:context)
        }
        if keyboard.steeringKeys {steering=keyboard.steering}
        if keyboard.pitchKeys {lookVertical=keyboard.pitch}
        if context.nozzle,!context.working,keyboard.nozzle != 0 {jets=keyboard.nozzle}
        renderer?.cameraLookDirection=keyboard.look
        let helicopter = currentVehicle != nil && renderer?.vehicleKind == "helicopter"
        if helicopter && keyboard.moving {lift=keyboard.forward;forward=0}
        var gamepadRunning = false
        var gamepadHop=false
        var jetpackPadActive = false
        var gamepadJumping = false
        var gamepadAttacking = keyboard.attack
        var vehiclePadAxes = (steering: false, pitch: false)
        var triggerPedals = SIMD2<Float>.zero
        var padFrame=NativeGameBindings.ControllerFrame()
        var controllerAllowed = false
        if let pad = controller {
            let left=NativeInputMath.stick(x:pad.leftThumbstick.xAxis.value,y:pad.leftThumbstick.yAxis.value,
                                          deadzone:Float(appSettings.snapshot.controllerDeadzone))
            let finitePad=[pad.leftThumbstick.xAxis.value,pad.leftThumbstick.yAxis.value,
                pad.rightThumbstick.xAxis.value,pad.rightThumbstick.yAxis.value,
                pad.leftTrigger.value,pad.rightTrigger.value].allSatisfy(\.isFinite)
            let carrying=exitControllerCarry.acceptsMovement(active:acceptsHeldInput && currentVehicle == nil && finitePad,
                sameOwner:carriedMovementController != nil && carriedMovementController === activeGameController,left:left)
            let pressed = [pad.buttonA,pad.buttonB,pad.buttonX,pad.buttonY,pad.leftShoulder,pad.rightShoulder,
                           pad.dpad.up,pad.dpad.down,pad.dpad.left,pad.dpad.right,pad.buttonMenu].contains { $0.isPressed } ||
                pad.leftThumbstickButton?.isPressed == true || pad.rightThumbstickButton?.isPressed == true || pad.buttonOptions?.isPressed == true
            // Server freezes, selection and connection loss require a fresh
            // neutral state too; blocked polls must not silently rearm input.
            controllerAllowed = controllerGate.accepts(active: acceptsInput,
                left: carrying ? .zero:SIMD2(pad.leftThumbstick.xAxis.value,pad.leftThumbstick.yAxis.value),
                right: SIMD2(pad.rightThumbstick.xAxis.value,pad.rightThumbstick.yAxis.value),
                triggers: SIMD2(pad.leftTrigger.value,pad.rightTrigger.value), pressed: pressed, deadzone:Float(appSettings.snapshot.controllerDeadzone))
            if controllerAllowed {exitControllerCarry.reset();carriedMovementController=nil}
            else if carrying {forward=left.y;sideways=left.x;footMovementFromStick=true}
        } else { controllerGate.reset();exitControllerCarry.reset();carriedMovementController=nil }
        admittedInputController=controllerAllowed ? activeGameController:nil
        if controllerAllowed, let pad = controller {
            let buttons=NativeGameBindings.Pad(a:pad.buttonA.isPressed,b:pad.buttonB.isPressed,x:pad.buttonX.isPressed,y:pad.buttonY.isPressed,
                lb:pad.leftShoulder.isPressed,rb:pad.rightShoulder.isPressed,leftClick:pad.leftThumbstickButton?.isPressed == true,
                rightClick:pad.rightThumbstickButton?.isPressed == true,menu:false,options:pad.buttonOptions?.isPressed == true,
                up:pad.dpad.up.isPressed,down:pad.dpad.down.isPressed,left:pad.dpad.left.isPressed,right:pad.dpad.right.isPressed,
                lt:pad.leftTrigger.isPressed,rt:pad.rightTrigger.isPressed)
            var padContext=context
            // A simultaneous target + zoom press already belongs to the
            // scope, before the next rendered camera frame activates it.
            let padTarget=controllerPreset == .classic ? buttons.rb:buttons.lt
            padContext.sightZoom=(aiming || padTarget) && renderer?.supportsCameraSightZoom == true
            padFrame=NativeGameBindings.controller(buttons,triggers:SIMD2(pad.rightTrigger.value,pad.leftTrigger.value),context:padContext,preset:controllerPreset)
            padContext.guarding=context.melee && (touchMeleeGuard || keyboard.aim || padFrame.aim)
            let actions=NativeGameBindings.padActions(buttons,previous:previousPad,context:padContext,preset:controllerPreset)
            previousPad=buttons
            for action in actions {performBinding(action);if presentedViewController != nil {break}}
            if let direction=NativeGameBindings.padLook(buttons,context:context,preset:controllerPreset) {renderer?.cameraLookDirection=direction}
            working=NativeGameBindings.workingControl(context:context,keyboard:keyboard.working,
                touchRaise:nozzleUpPressed,touchLower:nozzleDownPressed,pad:buttons)
            let left = NativeInputMath.stick(x: pad.leftThumbstick.xAxis.value, y: pad.leftThumbstick.yAxis.value,deadzone:Float(appSettings.snapshot.controllerDeadzone))
            let lx = left.x, ly = left.y
            if currentVehicle == nil, left != .zero {
                forward = ly
                sideways = lx
                footMovementFromStick = true
            }
            let right = NativeInputMath.stick(x: pad.rightThumbstick.xAxis.value, y: pad.rightThumbstick.yAxis.value,deadzone:Float(appSettings.snapshot.controllerDeadzone))
            // The radial filter owns the deadzone. A second per-axis threshold
            // drops valid diagonals and changes their direction. As with the
            // left stick, an engaged stick supplies its complete vector.
            if right != .zero {
                if currentVehicle != nil { cameraLookX = right.x; cameraLookY = right.y }
                else { steering = right.x; lookVertical = right.y }
            }
            gamepadRunning = padFrame.sprint
            gamepadHop = padFrame.hop
            gamepadJumping = padFrame.jump
            jetpackPadActive = left != .zero || right != .zero || gamepadRunning || gamepadJumping || padFrame.aim
            if currentVehicle != nil {
                // A resting axis leaves the touch or keyboard control available.
                // Keep small components of a pad diagonal when that axis is otherwise idle.
                if lx != 0, abs(lx) > 0.05 || (steering == 0 && !keyboard.steeringKeys) {
                    steering = lx
                    vehiclePadAxes.steering = true
                }
                if ly != 0, abs(ly) > 0.05 || (lookVertical == 0 && !keyboard.pitchKeys) {
                    lookVertical = ly
                    vehiclePadAxes.pitch = true
                }
                let rudder=padFrame.rudder
                if rudder != 0 { sideways = rudder }
                horn = horn || padFrame.horn
                if context.nozzle && !context.working && (buttons.left || buttons.down) {
                    jets = (buttons.left ? 1 : 0) - (buttons.down ? 1 : 0)
                }
                let throttle = padFrame.pedals.x
                let braking = padFrame.pedals.y
                triggerPedals = SIMD2(throttle, braking)
                if helicopter {
                    if throttle > 0.05 || braking > 0.05 { lift = throttle - braking }
                } else {
                    if throttle > 0.05 || braking > 0.05 { forward = throttle - braking }
                }
            } else {
                gamepadAttacking = gamepadAttacking || padFrame.attack
            }
        }
        acceptsInput = acceptsInput && presentedViewController == nil
        reconcileAimOwnership()
        let heldAim=acceptsInput && (keyboard.aim || (controllerAllowed && padFrame.aimHeld))
        let guardHeld=acceptsInput && context.melee && (touchMeleeGuard || heldAim)
        let canBlock = guardHeld && context.meleeBlock
        renderer?.meleeGuardHeld=guardHeld
        renderer?.meleeBlockHeld=canBlock && (handbrakePressed || gamepadJumping || keyboard.jump) && !(firePressed || gamepadAttacking)
        let jumpLabel = canBlock ? "Hold to block" : "Jump"
        if jumpButton.accessibilityLabel != jumpLabel {
            styleControl(jumpButton, icon: canBlock ? nil : "Touch_jump", fallback: canBlock ? "shield.fill" : "figure.run",
                         accessibility: jumpLabel)
        }
        if let cameraAim=NativeGameBindings.cameraAimUpdate(held:heldAim,previousHeld:lastGamepadAim,melee:usingMelee,current:aiming) {setAiming(cameraAim)}
        if guardHeld {aimButton.backgroundColor=UIColor.black.withAlphaComponent(0.7)}
        lastGamepadAim=heldAim

        // Opening a panel from a controller during this frame must suppress the
        // same frame's remaining jump/fire/movement commands too.
        acceptsInput = acceptsInput && presentedViewController == nil
        if !acceptsInput {
            gamepadJumping = false; gamepadAttacking = false;gamepadHop=false
            renderer?.cameraLookDirection=nil
        }
        advanceSightZoom(keyboard:keyboard,pad:padFrame,active:acceptsInput,delta:delta)
        let driveBySide = acceptsInput && canUseDriverDriveBy ? driverDriveBySide : nil
        if let driveBySide { renderer?.cameraLookDirection = driveBySide.rawValue }
        let driveByFiring = driveBySide != nil && (firePressed || keyboard.driveByFire ||
            (controllerAllowed && padFrame.driveByFire) || availableMouseInput?.leftButton.isPressed == true)
        // Pad jump edges are dispatched by padActions; keyboard edges by pressesBegan.
        lastJumpButton = gamepadJumping
        let hornVehicle=currentVehicle.flatMap { network.vehicles[$0.id] }
        let hornState=audio.vehicleHornInput(model:currentVehicle.flatMap{Int($0.code.split(separator:".").first ?? "")},
            identity:currentVehicle?.id,pressed:acceptsInput && horn && renderer?.hasVehicleHorn == true,milliseconds:link.timestamp*1000,
            sirenInstalled:hornVehicle?.legacySirenInstalled == true,serverSiren:hornVehicle?.legacySiren)
        renderer?.vehicleHorn=hornState.horn;renderer?.vehicleSiren=hornState.siren
        renderer?.vehicleJetControl = acceptsInput && context.controlsVehicle ? jets:0
        renderer?.vehicleWorkingControl = acceptsInput && context.controlsVehicle && network.health>0 ? working:0
        let hopInput = acceptsInput && context.mode == .vehicle("bicycle") && (bunnyHopPressed || gamepadHop || keyboard.hop)
        renderer?.vehicleHop = context.controlsVehicle && hopInput
        if NativeGameBindings.shouldRequestAttack(held:gamepadAttacking,wasHeld:lastAttackButton,
            nativeGun:renderer?.hasNativeFootWeaponTiming == true,nativeMelee:renderer?.hasNativeFootMeleeTiming == true,
            edgeOnlyUtility:weapons.selected==40) {attack()}
        lastAttackButton = gamepadAttacking
        var roadPedals: SIMD2<UInt8>?
        if acceptsInput, installedWorld == .offline || (installedWorld == .multiplayer && !network.usesOriginalWorldProtocol),
           currentVehicle != nil, let renderer, !renderer.isPassenger, renderer.vehicleKind == "car" {
            let pedals = NativeGameBindings.roadPedals(accelerate: gasPressed || keyboard.accelerate,
                brake: brakePressed || keyboard.brake, triggers: triggerPedals)
            roadPedals = pedals
            forward = Float(Int(pedals.x) - Int(pedals.y)) / 255
        } else if currentVehicle != nil {
            if helicopter {
                if gasPressed { lift = 1 }
                if brakePressed { lift = -1 }
            } else {
                if gasPressed { forward = 1 }
                if brakePressed { forward = -1 }
            }
        }
        if !acceptsInput {
            if rudderLeftPressed || rudderRightPressed {cancelTouchRudder()}
            forward = 0;sideways = 0;steering = 0;lookVertical = 0;lift = 0;cameraLookX = 0;cameraLookY = 0
        }
        if renderer?.originalCoughing == true { forward = 0; sideways = 0; gamepadJumping = false; gamepadAttacking = false }
        let doorMovement=advanceVehicleDoorApproach(delta:Double(delta),allowed:acceptsInput,
            interrupted:abs(forward)+abs(sideways)>0.05 || firePressed || gamepadAttacking || gamepadJumping || heldAim)
        let approachingDoor=doorMovement != nil
        if let movement=doorMovement {sideways=movement.x;forward=movement.y;footMovementFromStick=true}
        let walking = abs(forward) + abs(sideways) > 0.05
        if jetpackTouchControls, acceptsInput {
            let cameraActive = stick.value != .zero || lookStick.value != .zero || gasPressed || brakePressed || handbrakePressed ||
                keyboard.moving || keyboard.sprint || keyboard.jump || keyboard.flightBrake || keyboard.aim ||
                keyboard.steeringKeys || keyboard.pitchKeys
            renderer?.updateJetpackSteering(gamepadActive: jetpackPadActive, cameraActive: cameraActive, targeting: heldAim)
        }
        let touchRun = jetpackTouchControls ? gasPressed : run
        let touchJump = jetpackTouchControls ? brakePressed : handbrakePressed
        let running = acceptsInput && renderer?.originalCoughing != true && (touchRun || gamepadRunning || keyboard.sprint)
        renderer?.walkHeld = acceptsInput && currentVehicle == nil && keyboard.walk && !approachingDoor
        if network.legacy != nil, let vehicle = currentVehicle {
            // Read the current streamed owner, not the value captured at entry.
            renderer?.vehicleEngineRunning = network.vehicles[vehicle.id].map { $0.legacyEngine ?? true } ?? false
        } else { renderer?.vehicleEngineRunning = true }
        if availableMouseInput != nil { updateMouseLook(enabled: acceptsInput && canUseMouseLook) }
        if currentVehicle != nil { renderer?.lookCamera(x:cameraLookX,y:cameraLookY,delta:delta) }
        let handbrakeInput = acceptsInput && currentVehicle != nil && (handbrakePressed || padFrame.handbrake || keyboard.handbrake)
        renderer?.vehicleHandbrake = context.controlsVehicle && (handbrakeInput || network.originalFatal != nil)
        renderer?.vehicleControllerInput = acceptsInput && context.controlsVehicle ? vehiclePadAxes : (false, false)
        renderer?.personalFlightDown=acceptsInput && (touchJump || gamepadJumping || keyboard.jump)
        renderer?.jumpHeld=acceptsInput && renderer?.originalCoughing != true && (touchJump || gamepadJumping || keyboard.jump)
        renderer?.personalFlightBrake=acceptsInput && ((jetpackTouchControls && handbrakePressed) || padFrame.flightBrake || keyboard.flightBrake)
        vehicleTuck=acceptsInput ? Double(lookVertical):0
        let canFight = acceptsInput && !approachingDoor && !weaponCycle.busy && currentVehicle == nil && renderer?.isClimbing != true && renderer?.originalCoughing != true && network.health > 0 && !network.passive &&
            renderer?.swimming != true && renderer?.isChuting != true &&
            (renderer?.wearingJetpack != true || renderer?.hasNativeFootWeaponTiming == true || renderer?.hasNativeFootMeleeTiming == true)
        if !canFight { renderer?.cancelWeaponInput();legacyMeleeAlternateUntil=0 }
        renderer?.weaponTriggerHeld = canFight && (firePressed || gamepadAttacking)
        var legacyInput=NativeSAMPInput.State()
        legacyInput.enabled=acceptsInput;legacyInput.driving=currentVehicle != nil
        legacyInput.helicopter=context.controlsVehicle && helicopter
        legacyInput.plane=context.controlsVehicle && context.mode == .vehicle("plane")
        legacyInput.sideways=sideways;legacyInput.forward=forward;legacyInput.steering=steering;legacyInput.pitch=lookVertical
        let pedal=helicopter ? lift:forward
        if let roadPedals {
            legacyInput.throttle = Float(roadPedals.x) / 255
            legacyInput.brake = Float(roadPedals.y) / 255
        } else {
            legacyInput.throttle = max(0, pedal)
            legacyInput.brake = max(0, -pedal)
        }
        legacyInput.crouch=ProcessInfo.processInfo.systemUptime<legacyCrouchUntil || heldKeys.contains(.keyboardC)
        legacyInput.fire=canFight && (firePressed || gamepadAttacking)
        legacyInput.sprint=running;legacyInput.jump=renderer?.jumpHeld==true
        legacyInput.aim=aiming || (canFight && guardHeld)
        legacyInput.enterExit=canFight && ProcessInfo.processInfo.systemUptime<legacyMeleeAlternateUntil
        legacyInput.handbrake=handbrakeInput || (context.controlsVehicle && network.originalFatal != nil)
        legacyInput.horn=horn;legacyInput.walk=renderer?.walkHeld==true
        legacyInput.look=renderer?.cameraLookDirection
        legacyInput.action=currentVehicle != nil ? hopInput:heldKeys.contains(.keyboardTab)
        legacyInput.special=NativeSAMPInput.specialKey(heldHID:Set(heldKeys.map{Int($0.rawValue)}))
        let legacyFrame=NativeSAMPInput.encode(legacyInput)
        legacyKeys=legacyFrame.keys;legacyAxes=SIMD2(legacyFrame.leftRight,legacyFrame.upDown);legacySpecialKeys=legacyFrame.special
        renderer?.weaponReloading = weapons.reloading
        renderer?.weaponReady = (weapons.canFire || canUseOfflineMelee) && !weaponCycle.busy
        if !acceptsInput || currentVehicle != nil { footMovementFromStick = false }
        let surfaceSwimStick = footMovementFromStick && !mouseOwnsCameraLook
        renderer?.beginGameplayFrame()
        for step in timing.steps {
            renderer?.move(forward: forward, sideways: sideways,
                           turn: steering, delta: Float(step), running: running,
                           lookVertical: lookVertical, lift: lift, roadPedals: roadPedals, surfaceSwimStick: surfaceSwimStick)
            reconcileAimOwnership()
            if currentVehicle != nil { advanceDriverCombat(delta: step, side: driveBySide, firing: driveByFiring) }
        }
        if acceptsInput, installedWorld == .offline {
            if currentVehicle == nil, let renderer {
                do {
                    if try renderer.advanceInstalledInteriorDoor() {
                        refreshInstalledParking(renderer)
                        resetControls()
                        worldLoading.show(title: "LOADING SAN ANDREAS", detail: "Opening the original area…")
                        saveOfflinePosition()
                    }
                } catch {
                    status.text = "The original doorway is unavailable. " + error.localizedDescription
                }
            }
            renderer?.collectInstalledWeaponPickup(at: ProcessInfo.processInfo.systemUptime, ownsWeapon: weapons.ownsOfflineWeapon) { [weak self] weapon, amount in
                self?.collectOfflineWeaponPickup(weapon, amount: amount) == true
            }
            renderer?.updateInstalledDroppedJetpacks()
            renderer?.collectInstalledGoodiePickup(at: ProcessInfo.processInfo.systemUptime) { [weak self] kind in
                self?.collectOfflineGoodie(kind) == true
            }
        }
        if recordIsolatedGameplay, installedWorldReady, let renderer, !renderer.driving, !renderer.installedWalkGrounded {
            airborneFrames += 1
        }
        let triggerHeld=firePressed || gamepadAttacking
        if !triggerHeld || magazine>0 || autoReloadWeapon != weapons.selected {autoReloadWeapon=nil}
        if canFight,triggerHeld,weapons.current.fireKind == "INSTANT_HIT",magazine==0,reserve>0,
           !weapons.reloading,autoReloadWeapon==nil {
            autoReloadWeapon=weapons.selected
            reload()
        }
        if let renderer {
            let streaming = canFight && (renderer.hasNativeFootWeaponTiming ? renderer.nativeWeaponStreamActive :
                (firePressed || gamepadAttacking) && !weapons.reloading && magazine > 0 && [37,38,41,42].contains(weapons.selected))
            renderer.streamWeapon(streaming && [37,41,42].contains(weapons.selected) ? weapons.selected : nil, delta: delta)
            let distance = previousAudioPosition.map { simd_distance($0, renderer.position) } ?? 0
            audio.footsteps(distance: !renderer.hasOriginalFootAnimation && currentVehicle == nil && distance < 3 ? distance : 0,
                           running: running, crouching: renderer.crouching,
                           swimming: renderer.swimming, grounded: !renderer.isAirborne,
                           material:renderer.groundMaterial)
            // Flame/spray/foam share one stream voice. The minigun owns its
            // independent layers and accepted-event lifetime.
            audio.stream(weapon: weapons.selected, active: streaming && weapons.selected != 38)
            audio.updateMinigunAudio(mode: canFight ? renderer.nativeMinigunAudioMode : .inactive, delta: Double(delta))
            audio.fire(active:renderer.hasNearbyFire)
            audio.updateVehicle(model: currentVehicle.flatMap { Int($0.code.split(separator: ".").first ?? "") },
                                kind: renderer.vehicleKind, speed: renderer.drivingSpeed,
                                throttle: forward, health: renderer.vehicleHealth, delta: delta,
                                snapshot:renderer.nativeVehicleAudioSnapshot,hull:renderer.takeVehicleHullAudio(),ear:renderer.audioEar,
                                engineRunning:renderer.vehicleEngineRunning)
            audio.horn(model:currentVehicle.flatMap {Int($0.code.split(separator:".").first ?? "")},
                       active:renderer.vehicleHorn && (renderer.vehicleSiren || hornVehicle?.legacyAlarm != true),
                       siren:renderer.vehicleSiren,sirenInstalled:hornVehicle?.legacySirenInstalled == true)
            audio.updateRemoteVehicles(network.orderedPlayers,traffic:renderer.trafficVehicleAudioSources,ear:renderer.audioEar,forward:renderer.audioForward,
                                       top:{renderer.remoteVehicleAudioTop($0)})
            audio.updateVehicleAlarms(network.orderedVehicles,ear:renderer.audioEar)
            audio.updateSwimmers(renderer.audibleSwimmers(at: ProcessInfo.processInfo.systemUptime), delta: Double(delta))
            audio.updateContacts(delta:Double(delta))
            audio.updateFlightPacks(renderer.flightAudioVoices,delta:Double(delta))
            previousAudioPosition = renderer.position
        }
        if link.timestamp - lastHUD > 0.1, let renderer {
            lastHUD = link.timestamp
            updateWorldLoading(renderer: renderer)
            updateOriginalCameraTrace(renderer: renderer, now: ProcessInfo.processInfo.systemUptime)
            if installedWorld == .offline, sessionPlayable { refreshInstalledParking(renderer) }
            if installedWorldReady, recordIsolatedGameplay {
                let p = renderer.driving ? renderer.vehicleWirePosition : renderer.position
                let mode = renderer.driving ? "driving" : renderer.installedWalkGrounded ? "grounded" : "airborne"
                renderer.view.accessibilityValue = String(format: "%@ %.3f %.3f %.3f speed=%.3f airborneFrames=%d",
                                                           mode, p.x, p.y, p.z, renderer.drivingSpeed, airborneFrames)
                if renderer.driving {
                    renderer.view.accessibilityValue? += " riderAction=\(renderer.riderWireAction) driverAim=\(renderer.driverDriveByClip ?? "none") driverAmmo=\(magazine),\(reserve)"
                } else {
                    let facing = renderer.installedFootHeadings
                    renderer.view.accessibilityValue? += String(format: " actorYaw=%.5f cameraYaw=%.5f cameraPitch=%.5f", facing.actor, facing.camera, facing.pitch)
                }
                renderer.view.accessibilityValue? += " meleeVariant=\(renderer.nativeMeleeVariant ?? -1) footAnimation=\(renderer.nativeFootPoseClip ?? renderer.animationName) weapon=\(weapons.selected) crouching=\(renderer.crouching) worldGravity=\(renderer.nativeWorldGravity ?? .nan)"
                let resident = renderer.installedResidency
                let remoteJetpack = renderer.flightAudioVoices.contains { voice in
                    renderer.remotePlayers.contains { $0.id == voice.id }
                }
                renderer.view.accessibilityValue? += " remoteJetpack=\(remoteJetpack)"
                renderer.view.accessibilityValue? += " serverScenery=\(renderer.submittedHostedScenery.sorted().joined(separator: ","))"
                renderer.view.accessibilityValue? += " gpu=\(renderer.installedGameplayFrameCompleted) actor=\(renderer.installedAvatarEncoded) models=\(resident.models) placements=\(resident.placements) bodies=\(resident.bodies) seatedDriver=\(renderer.installedSeatedDriverEncoded) seatedPassenger=\(renderer.installedSeatedPassengerEncoded) remoteActors=\(renderer.installedRemoteAvatarsEncoded) cars=\(renderer.installedRoadVehiclesEncoded) shadows=\(renderer.installedGroundShadowTriangles) animatedShadow=\(renderer.installedAnimatedShadowEncoded) held=\(renderer.installedHeldWeaponsEncoded.sorted().map(String.init).joined(separator: ",")) playable=\(sessionPlayable)"
                renderer.view.accessibilityValue? += " transportReady=\(network.isReady) admitted=\(installedServerPlaced) serverPlacements=\(isolatedPlacementCount) steps=\(isolatedSimulationSteps) baselines=\(network.connectionBaselineStatus)"
                let keyUsages = heldKeys.map { String($0.rawValue) }.sorted().joined(separator: ",")
                renderer.view.accessibilityValue? += " keyDowns=\(isolatedKeyboardBegan) keyUps=\(isolatedKeyboardEnded) keyLast=\(isolatedLastKeyboardUsage) keyHeld=\(keyUsages.isEmpty ? "none":keyUsages) keyResponder=\(isFirstResponder) keyDriving=\(context.driving) keyLook=\(keyboard.look ?? "none") keyAccepted=\(acceptsInput) keyBlocked=\(network.originalInputBlocked)"
                let costs = isolatedShotCosts.keys.sorted().compactMap { phase -> String? in
                    guard let cost = isolatedShotCosts[phase] else { return nil }
                    return String(format: "%@/%d/%.3f/%.3f", phase, cost.count, cost.total * 1000, cost.maximum * 1000)
                }
                renderer.view.accessibilityValue? += " shotCosts=\(costs.joined(separator: ","))"
                if let failure = (network.legacy as? NativeSAMPWorldConnection)?.client.lastFailure {
                    renderer.view.accessibilityValue? += " legacyFailure64=\(Data(failure.utf8.prefix(2048)).base64EncodedString())"
                }
                if renderer.driving {
                    renderer.view.accessibilityValue? += " engineRunning=\(renderer.vehicleEngineRunning) physicalVehicle=\(renderer.nativeVehicleTransform != nil)"
                    renderer.view.accessibilityValue? += " siren=\(renderer.vehicleSiren) horn=\(renderer.vehicleHorn) addedSiren=\(hornVehicle?.legacySirenInstalled == true)"
                    if let signal=audio.vehicleSignalProbe {
                        renderer.view.accessibilityValue? += String(format:" signal=%@ signalFrame=%.1f signalGain=%.4f",signal.sound,signal.frame,signal.gain)
                    } else { renderer.view.accessibilityValue? += " signal=none" }
                    renderer.view.accessibilityValue? += " signalGraphRunning=\(audio.vehicleSignalGraphRunning)"
                    if let motor=audio.vehicleMotorProbe {
                        renderer.view.accessibilityValue? += String(format:" motor=%@ motorFrame=%.1f motorGain=%.4f",motor.sound,motor.frame,motor.gain)
                    } else { renderer.view.accessibilityValue? += " motor=none" }
                }
                if let audit=renderer.isolatedBoardingCamera {renderer.view.accessibilityValue? += " entryCamera=\(audit)"}
                renderer.view.accessibilityValue? += " shoulderCamera=\(renderer.installedShoulderCamera) audioEvent=\(audio.lastEvent) audioSamples=\(audio.loadedSampleCount)"
                renderer.view.accessibilityValue? += " roadCamera=\(renderer.installedRoadCameraView ?? "none") swimming=\(renderer.swimming) waterDrawn=\(renderer.installedWaterEncoded) civilians=\(renderer.installedCiviliansEncoded) area=\(renderer.installedGameplayArea)"
                if let pose = renderer.installedUnderwaterWeights {
                    renderer.view.accessibilityValue? += String(format: " swimGlide=%.3f swimStroke=%.3f", pose.glide, pose.stroke)
                }
                if !renderer.installedWaterWeather.isEmpty {
                    renderer.view.accessibilityValue? += " originalWeather=\(renderer.installedWaterWeather) lastSwimStroke=\(renderer.installedLastSwimStroke)"
                    let wind=renderer.installedOriginalWind
                    renderer.view.accessibilityValue? += String(format:" originalWind=%.6f,%.6f,%.6f windReady=%@",wind.x,wind.y,wind.z,String(renderer.installedOriginalWindReady))
                }
                if !renderer.installedHostedNPCDraws.isEmpty {
                    renderer.view.accessibilityValue? += " originalHostedNPCs=\(renderer.installedHostedNPCDraws.sorted().joined(separator: ","))"
                }
                if !renderer.installedHostedTrafficDraws.isEmpty {
                    renderer.view.accessibilityValue? += " originalHostedCars=\(renderer.installedHostedTrafficDraws.sorted().joined(separator: ","))"
                }
                if !renderer.installedHostedSeatDraws.isEmpty {
                    renderer.view.accessibilityValue? += " originalHostedSeats=\(renderer.installedHostedSeatDraws.sorted().joined(separator: ","))"
                }
                if let pull=renderer.installedLastTrafficPull {
                    renderer.view.accessibilityValue? += " originalTrafficPull=\(pull)"
                }
                if let recovery=renderer.installedLastDriverRecovery {
                    renderer.view.accessibilityValue? += " originalDriverRecovery=\(recovery)"
                }
                if !renderer.installedVehicleLightingTrace.isEmpty {
                    renderer.view.accessibilityValue? += " vehicleLighting=\(renderer.installedVehicleLightingTrace)"
                }
                renderer.view.accessibilityValue? += " pointLights=\(renderer.installedPointLightTrace)"
                if installedWorld == .offline {
                    renderer.view.accessibilityValue? += " civilianTrace=\(renderer.installedCivilianTrace) civiliansFleeing=\(renderer.installedFleeingCiviliansEncoded) unarmedStrikes=\(isolatedUnarmedStrikes) trafficTrace=\(renderer.installedTrafficTrace) pickupModel=\(renderer.installedPickupModel ?? 0)"
                    renderer.view.accessibilityValue? += " civilianVehicleImpact=\(renderer.installedVehiclePedestrianImpactTrace)"
                    renderer.view.accessibilityValue? += " localTrafficImpact=\(renderer.installedLocalTrafficImpactTrace)"
                    renderer.view.accessibilityValue? += " civilianPositions=\(renderer.isolatedCivilianPositions) worldHeading=\(renderer.direction)"
                    if !renderer.isolatedCivilianHazards.isEmpty {
                        renderer.view.accessibilityValue? += " civilianHazards=\(renderer.isolatedCivilianHazards.joined(separator: "|"))"
                    }
                    renderer.view.accessibilityValue? += " offlineWanted=\(renderer.offlineWantedLevel) policeDraws=\(renderer.isolatedPoliceDraws.joined(separator: "|"))"
                    if !renderer.isolatedPoliceHandoff.isEmpty {
                        renderer.view.accessibilityValue? += " policeHandoff=\(renderer.isolatedPoliceHandoff)"
                    }
                    if !renderer.isolatedPatrolStop.isEmpty {
                        renderer.view.accessibilityValue? += " patrolStop=\(renderer.isolatedPatrolStop)"
                    }
                    if let block = renderer.isolatedRoadblock {
                        renderer.view.accessibilityValue? += " roadblock=\(block)"
                    }
                    if !renderer.isolatedBlastWanted.isEmpty {
                        renderer.view.accessibilityValue? += " blastWanted=\(renderer.isolatedBlastWanted)"
                    }
                    renderer.view.accessibilityValue? += " offlineCustody=\(offlineDeathRecovery.arrestPending)"
                    if let target = renderer.isolatedOfflineVehicleArrestTarget {
                        renderer.view.accessibilityValue? += " offlineVehicleArrestTarget=\(target) offlineVehicleArrestGate=\(renderer.isolatedOfflineVehicleArrestGate)"
                    }
                    let parkedConditions = renderer.isolatedParkedConditions
                    if !parkedConditions.isEmpty { renderer.view.accessibilityValue? += " parkedConditions=\(parkedConditions)" }
                    if !renderer.isolatedMovingTraffic.isEmpty {
                        renderer.view.accessibilityValue? += " movingTraffic=\(renderer.isolatedMovingTraffic.joined(separator: "|"))"
                    }
                    if !renderer.isolatedRoadPursuit.isEmpty {
                        renderer.view.accessibilityValue? += " roadPursuit=\(renderer.isolatedRoadPursuit.joined(separator: "|"))"
                    }
                    if let siren = audio.isolatedTrafficSirenProbe {
                        renderer.view.accessibilityValue? += String(format: " trafficSiren=%@,%.1f,%.4f", siren.sound, siren.frame, siren.gain)
                    }
                    if !renderer.isolatedTrafficBlast.isEmpty {
                        renderer.view.accessibilityValue? += " trafficBlast=\(renderer.isolatedTrafficBlast)"
                    }
                    if !renderer.isolatedTrafficCollision.isEmpty {
                        renderer.view.accessibilityValue? += " trafficCollision=\(renderer.isolatedTrafficCollision)"
                    }
                    let trafficRecovery = renderer.isolatedTrafficRoadDrivers
                    if !trafficRecovery.isEmpty { renderer.view.accessibilityValue? += " trafficRoadDrivers=\(trafficRecovery)" }
                    let trafficStates = renderer.isolatedTrafficRoadStates
                    if !trafficStates.isEmpty { renderer.view.accessibilityValue? += " trafficRoadStates=\(trafficStates)" }
                    if !renderer.isolatedOfflineTrafficDriverDraws.isEmpty {
                        renderer.view.accessibilityValue? += " trafficDrivers=\(renderer.isolatedOfflineTrafficDriverDraws.sorted().joined(separator: "|"))"
                    }
                    if !renderer.isolatedEscapedTrafficDriver.isEmpty {
                        renderer.view.accessibilityValue? += " trafficEscape=\(renderer.isolatedEscapedTrafficDriver)"
                    }
                    if !renderer.isolatedTrafficDriverShot.isEmpty {
                        renderer.view.accessibilityValue? += " trafficDriverShot=\(renderer.isolatedTrafficDriverShot)"
                    }
                    let tearGas = renderer.isolatedTearGasPositions
                    if !tearGas.isEmpty { renderer.view.accessibilityValue? += " tearGas=\(tearGas)" }
                    renderer.view.accessibilityValue? += " personalScenery=\(renderer.submittedPersonalScenery.sorted().map(String.init).joined(separator: ","))"
                    if let vehicle = currentVehicle {
                        let tyres = NativeVehicleDamage.decode(renderer.vehicleDamage)?.wheels.map(String.init).joined() ?? "0000"
                        renderer.view.accessibilityValue? += " localVehicleID=\(vehicle.id) localVehicleModel=\(vehicle.code.split(separator: ".").first ?? "") localVehicleHealth=\(renderer.vehicleHealth) localVehicleTyres=\(tyres)"
                    }
                    renderer.view.accessibilityValue? += " localAmmo=\(weapons.selected),\(magazine),\(reserve)"
                    renderer.view.accessibilityValue? += " localVitals=\(network.health),\(network.armour) actorEffects=\(renderer.footWireAction) blast=\(renderer.installedBlastTrace) throwLaunch=\(renderer.installedThrowTrace)"
                } else if network.legacy != nil {
                    renderer.view.accessibilityValue? += " originalRemoteSeats=\(renderer.installedRemoteSeatDraws.sorted().joined(separator: ","))"
                    renderer.view.accessibilityValue? += " originalDriveBy=\(renderer.installedRemoteDriveByDraws.sorted().joined(separator: ","))"
                    renderer.view.accessibilityValue? += " customObjects=\(renderer.legacyCustomObjectsEncoded.sorted().map(String.init).joined(separator: ","))"
                    renderer.view.accessibilityValue? += " stockObjects=\(renderer.legacyStockObjectsEncoded.sorted().map(String.init).joined(separator: ","))"
                    renderer.view.accessibilityValue? += " customSkins=\(renderer.legacyCustomSkinsEncoded.sorted().map(String.init).joined(separator: ","))"
                }
            }
            if installedWorld == .offline, link.timestamp - lastOfflineSave > 10 {
                saveOfflinePosition()
                lastOfflineSave = link.timestamp
            }
            // Successful/current loads stay cached; only failed or replaced
            // static HUD resources start another bounded request batch.
            gameHUD.loadFont(server:server)
            gameHUD.radar.loadMap(server:server)
            gameHUD.loadWeaponIcon(server:server,weapon:weapons.selected)
            status.expireIfNeeded()
            if !gameHUD.radar.isHidden {
                gameHUD.radar.span = renderer.gameplayRadarSpan(onFoot: CGFloat(appSettings.snapshot.radarSpan))
            }
            gameHUD.radar.showsMapTiles = renderer.installedGameplayArea == 0
            gameHUD.radar.position = SIMD2(renderer.position.x, renderer.position.y)
            gameHUD.radar.heading = renderer.direction
            gameHUD.radar.bearing = CGFloat(renderer.radarDirection)
            gameHUD.radar.players = renderer.presentedRemotePlayers.map { SIMD2($0.position.x, $0.position.y) }
            gameHUD.radar.vehicles = registeredCars.map { SIMD2($0.position.x, $0.position.y) }
            gameHUD.updateVehicle(name: currentVehicle.map(vehicleModelName), speed: renderer.drivingSpeed)
            gameHUD.updateClock(hour: renderer.gameHour)
            if installedWorld == .offline { gameHUD.updateWanted(renderer.offlineWantedLevel) }
            gameHUD.updateBreath(renderer.swimmingBreath)
            updateAuxiliaryControls()
            if currentVehicle != nil, contextActionShown != nil {
                vehicleButton.menu = nil
                contextActionShown = nil
            }
            if currentVehicle == nil {
                let climbing=renderer.isClimbing
                let dropping = installedWorld == .offline ? renderer.canDropInstalledJetpack : renderer.canDropJetpack
                let special=bindingContext.guarding && renderer.canNativeFootMeleeAlternate
                let context=climbing ? "climb":dropping ? "drop":special ? "melee":"enter"
                if context != contextActionShown {
                    contextActionShown=context
                    if context == "enter", bindingContext.passengerEntry {
                        vehicleButton.menu = UIMenu(children: [
                            UIAction(title: "Ride as passenger", image: UIImage(systemName: "person.2")) { [weak self] _ in
                                self?.enterAsPassenger()
                            }
                        ])
                    } else { vehicleButton.menu = nil }
                    styleControl(vehicleButton,icon:context == "enter" ? "Touch_enter_exit":nil,
                        fallback:climbing ? "hand.raised.slash":dropping ? "arrow.down.to.line":special ? "figure.martial.arts":"car.side.fill",
                        accessibility:climbing ? "Let go":dropping ? "Remove jetpack":special ? "Special melee attack":"Enter vehicle")
                }
                vehicleButton.isHidden = !climbing && !dropping && !special &&
                    ((installedWorld == .offline && renderer.wearingJetpack) ||
                     (nearestRegisteredVehicleForEntry(using: renderer) == nil && nearbyTrafficVehicleForEntry == nil))
            }
        }
        let legacyClient=(network.legacy as?NativeSAMPWorldConnection)?.client
        if active, let legacyClient {
            legacyClient.syncWeaponSlots(now: link.timestamp, snapshot: weapons.legacyWeaponSlotSnapshot)
            if legacyClient.state == .spawned, !legacyClient.spectating {
                let generation = legacyClient.gameplayGeneration
                legacyAimSender.update(now: link.timestamp, session: generation, milliseconds: legacyClient.weaponMilliseconds,
                    sample: { self.renderer?.legacyAimSample(clip: self.weapons.rounds, reloading: self.weapons.reloading) },
                    send: { legacyClient.send($0, reliability: 7, channel: 1) && legacyClient.gameplayGeneration == generation })
            }
        }
        let positionInterval=legacyClient.map{Double(currentVehicle != nil ? $0.carMilliseconds:$0.footMilliseconds)/1000} ?? (network.legacy != nil ? 0.03:0.2)
        if network.isReady, link.timestamp - lastNetwork >= positionInterval-0.000001 {
            lastNetwork = link.timestamp
            sendCurrentPosition(moving:walking,running:running,tuck:Double(lookVertical),paused:!acceptsInput)
        } else if active, installedWorld == .multiplayer, installedServerPlaced, network.needsOriginalArrivalPose,
                  link.timestamp - lastNetwork >= positionInterval, let renderer, renderer.installedWalkGrounded {
            // A first-party session can wait for a valid foot pose before it
            // publishes world state. Input still waits for the full baseline.
            lastNetwork = link.timestamp
            network.sendPosition(renderer.position, heading: renderer.direction, moving: false, running: false, originalArrival: true)
        }
        if link.timestamp - lastGameplay > 1.5 {
            lastGameplay = link.timestamp
            radio.synchronize(milliseconds:Date().timeIntervalSince1970*1000+network.serverTimeOffsetMilliseconds)
            gameplay.refresh()
        }
    }
}

private final class NativeTransientStatusLabel: UILabel {
    private var expiresAt: CFTimeInterval = 0
    var restingText: String?

    override var text: String? {
        didSet {
            guard text != oldValue else { return }
            alpha = 1
            expiresAt = ProcessInfo.processInfo.systemUptime + 6
        }
    }

    func expireIfNeeded() {
        guard ProcessInfo.processInfo.systemUptime >= expiresAt else { return }
        if let restingText {
            if text != restingText { text = restingText }
        } else {
            alpha = 0
        }
    }
}

private final class NativeWorldLoadingView: UIView {
    private let heading = UILabel()
    private let artworkView = UIImageView()
    private let detail = UILabel()
    let play = UIButton(type: .system)
    let back = UIButton(type: .system)
    private let activity = UIActivityIndicatorView(style: .medium)
    private let meter = UIProgressView(progressViewStyle: .bar)
    private var centeredStatus: NSLayoutConstraint!
    private var artworkStatus: NSLayoutConstraint!

    override init(frame: CGRect = .zero) {
        super.init(frame: frame)
        backgroundColor = UIColor(red: 0.065, green: 0.058, blue: 0.049, alpha: 1)
        accessibilityViewIsModal = true
        accessibilityIdentifier = "gameplay.worldLoading"
        isHidden = true
        artworkView.translatesAutoresizingMaskIntoConstraints = false
        artworkView.contentMode = .scaleAspectFit
        artworkView.isAccessibilityElement = false
        artworkView.accessibilityIdentifier = "gameplay.originalLoadingArtwork"
        artworkView.isUserInteractionEnabled = false
        addSubview(artworkView)
        let accent = UIColor(red: 0.93, green: 0.72, blue: 0.38, alpha: 1)
        heading.font = .systemFont(ofSize: 32, weight: .black)
        heading.textColor = accent
        heading.accessibilityTraits.insert(.header)
        detail.font = .preferredFont(forTextStyle: .body)
        detail.adjustsFontForContentSizeCategory = true
        detail.textColor = .white
        detail.accessibilityIdentifier = "gameplay.installationProgress"
        for label in [heading, detail] {
            label.textAlignment = .center
            label.numberOfLines = 0
        }
        activity.color = accent
        meter.progressTintColor = accent
        meter.trackTintColor = .darkGray
        meter.accessibilityLabel = "Current loading step"
        meter.accessibilityIdentifier = "gameplay.worldLoadingMeter"
        meter.isHidden = true
        var action = UIButton.Configuration.filled()
        action.title = "PLAY"
        action.baseBackgroundColor = accent
        action.baseForegroundColor = .black
        play.configuration = action
        play.accessibilityIdentifier = "gameplay.playInstalledWorld"
        back.tintColor = .white
        back.accessibilityIdentifier = "gameplay.cancelWorldLoading"
        let stack = UIStackView(arrangedSubviews: [heading, detail, activity, meter, play, back])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        let safe = safeAreaLayoutGuide
        centeredStatus = stack.centerYAnchor.constraint(equalTo: safe.centerYAnchor)
        artworkStatus = stack.bottomAnchor.constraint(equalTo: safe.bottomAnchor, constant: -4)
        NSLayoutConstraint.activate([
            artworkView.topAnchor.constraint(equalTo: safe.topAnchor),
            artworkView.leadingAnchor.constraint(equalTo: safe.leadingAnchor),
            artworkView.trailingAnchor.constraint(equalTo: safe.trailingAnchor),
            artworkView.bottomAnchor.constraint(equalTo: stack.topAnchor, constant: -8),
            stack.centerXAnchor.constraint(equalTo: safe.centerXAnchor),
            centeredStatus,
            stack.widthAnchor.constraint(lessThanOrEqualToConstant: 540),
            meter.widthAnchor.constraint(equalToConstant: 192),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: safe.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: safe.trailingAnchor, constant: -24),
            play.widthAnchor.constraint(greaterThanOrEqualToConstant: 144),
            play.heightAnchor.constraint(greaterThanOrEqualToConstant: 48),
            back.heightAnchor.constraint(greaterThanOrEqualToConstant: 44)
        ])
    }

    required init?(coder: NSCoder) { fatalError("Programmatic loading view") }

    func setArtwork(_ artwork: NativeISOGeographicSection.LoadingArtwork) {
        guard let provider = CGDataProvider(data: artwork.rgba as CFData),
              let image = CGImage(width: artwork.width, height: artwork.height, bitsPerComponent: 8, bitsPerPixel: 32,
                  bytesPerRow: artwork.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue), provider: provider,
                  decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { return }
        artworkView.image = UIImage(cgImage: image)
        centeredStatus.isActive = false
        artworkStatus.isActive = true
    }

    func show(title: String, detail: String) {
        heading.text = title
        play.isHidden = true
        back.setTitle("Cancel", for: .normal)
        report(detail)
        isHidden = false
    }

    func joinFailed(_ message: String) {
        heading.text = "COULD NOT JOIN"
        detail.text = message
        meter.isHidden = true
        activity.stopAnimating()
        play.isHidden = true
        back.setTitle("Back", for: .normal)
    }

    func report(_ text: String, fraction: Float? = nil) {
        detail.text = text
        let fraction = fraction ?? Self.measuredFraction(in: text)
        if let fraction, fraction.isFinite {
            let progress = min(1, max(0, fraction))
            activity.stopAnimating()
            meter.isHidden = false
            meter.setProgress(progress, animated: !isHidden && progress >= meter.progress)
            meter.accessibilityValue = "\(Int(progress * 100)) percent"
        } else {
            meter.isHidden = true
            activity.startAnimating()
        }
    }

    private static func measuredFraction(in text: String) -> Float? {
        let step = text.prefix { $0 != "\n" }
        if step.hasPrefix("Extracting the original world archive · "), step.hasSuffix("%"),
           let percent = step.split(separator: " ").last.flatMap({ Float($0.dropLast()) }) {
            return percent / 100
        }
        let fields = step.split(separator: " ")
        guard fields.count >= 3, fields[fields.count - 2] == "of",
              let count = Float(fields[fields.count - 3]), let total = fields.last.flatMap({ Float($0.dropLast()) }),
              step.hasSuffix("…"), count >= 0, total > 0, count <= total else { return nil }
        return count / total
    }

    func ready() {
        guard play.isHidden else { return }
        heading.text = "READY TO PLAY"
        detail.text = "Your game files are installed on this device."
        activity.stopAnimating()
        meter.isHidden = true
        back.setTitle("Back", for: .normal)
        play.isHidden = false
        UIAccessibility.post(notification: .layoutChanged, argument: play)
    }

    func dismiss() {
        activity.stopAnimating()
        meter.isHidden = true
        isHidden = true
    }
}

private final class NativeIconButton: UIButton {
    override func setTitle(_ title: String?, for state: UIControl.State) {
        if state == .normal { accessibilityLabel = title }
        super.setTitle(nil, for: state)
    }
}

