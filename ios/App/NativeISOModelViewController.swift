// SPDX-License-Identifier: AGPL-3.0-only
import MetalKit
import GameController
import UniformTypeIdentifiers

/// Displays the verified local model with the same mesh, material, texture and
/// Metal draw path the world renderer uses for stock objects.
final class NativeISOModelViewController: UIViewController, UIDocumentPickerDelegate, MTKViewDelegate {
    private static let worker = DispatchQueue(label: "org.zgtasa.install-model", qos: .userInitiated)
    var onExploreInstalledWorld: (() -> Void)?
    private let store = NativeResourceStore.shared
    enum Destination { case model, map, walk }
    private let destination: Destination
    private let hostedServer: ServerAddress?
    private let legacyClient: NativeSAMPClient?
    private var legacySkins: NativeSAMPSkinCatalog?
    private weak var legacySection: NativeInstalledWorldSection?
    private var legacyRetryTimer: Timer?
    private var selectedLegacyClass: Int?
    private let legacyClassBar = UIStackView()
    private let legacyClassName = UILabel()
    private let legacySpawn = UIButton(configuration: .filled())
    private let connectionLabel = UILabel()
    private var network: NativeMultiplayerClient?
    private var placedByHost = false
    private var nextReport: TimeInterval = 0
    private var peopleOnline = 0
    private var walkButtonTitle: String { hostedServer == nil ? "Walk here" : "Join server" }
    private var showsRegion: Bool { destination != .model }
    private var walkWhenReady: Bool
    private var isVisible = false
    private var importingDisc = false
    private let displayOwner = UUID()
    private var world: NativeWorldRenderer?
    private lazy var canvas = world?.view ?? MTKView(frame: .zero, device: MTLCreateSystemDefaultDevice())
    private var identifier: String { showsRegion ? "isoRegion" : "isoModel" }
    private let status = UILabel()
    private let choose = UIButton(configuration: .filled())
    private let cancel = UIButton(configuration: .plain())
    private let walk = UIButton(configuration: .tinted())
    private let movementStick = VirtualStick()
    private let installedHUD = NativeInstalledGameplayHUD()
    private let content = UIStackView()
    private let navigation = UIStackView()
    private let close = UIButton(configuration: .plain())
    private var panelConstraints: [NSLayoutConstraint] = []
    private var gameplayConstraints: [NSLayoutConstraint] = []
    private let footButtons = UIStackView()
    private let sprintButton = UIButton(type: .system)
    private var sprintSelected = false
    private var jumpPressed = false
    private let carButton = UIButton(type: .system)
    private let brakeButton = UIButton(type: .system)
    private let stationButton = UIButton(type: .system)
    private var installedRadio: NativeVehicleRadio?
    private lazy var radioSource = NativeLocalRadioProvider(storeFactory: {
        let radio = NativeRawResourceStore.originalRadio
        let state = radio.snapshot
        return state.sourceID != nil || !state.issues.isEmpty ? radio : .shared
    })
    private let hornButton = UIButton(type: .system)
    private var hornHeld = false
    private var installedVehicleSFX: NativeOriginalVehicleSFX.Library?
    private var carAudio: NativeGameAudio?
    private var footOnlyButtons: [UIView] = []
    private var brakeHeld = false
    private var currentCar: RemoteVehicle?
    private var gameplayInputAllowed: Bool {
        guard let network else { return true }
        return placedByHost && network.isReady && network.health > 0 && !network.serverInputBlocked
    }
    private var gameInputContext: NativeGameBindings.Context {
        .init(mode: currentCar == nil ? .foot : .vehicle("car"))
    }
    private var previousPad = NativeGameBindings.Pad()
    private var heldKeys = Set<Int>()
    private var walkOrigin: SIMD3<Float>?
    private var sectionSummary: String?
    private var sectionWarning: String?
    private var avatarName: String?
    private var controllerGate = NativeControllerInputGate()
    private var job: NativeISOExtraction.Cancellation?
    private var scene: InstalledModelScene?
    private var awaitingFrame = false
    private var heading: Float = -0.85
    private var elevation: Float = 0.24
    private var personalPreview: (name: String, load: () throws -> NativeRenderWareModel.Plan)?
    private enum Display {
        case model(InstalledModelScene)
        case region(NativeInstalledWorldSection, NativeInstalledWalkAvatar?, String?)
    }

    init(destination: Destination, hostedServer: ServerAddress? = nil, legacyClient: NativeSAMPClient? = nil) {
        self.destination = destination
        self.hostedServer = hostedServer
        self.legacyClient = legacyClient
        walkWhenReady = destination == .walk
        super.init(nibName: nil, bundle: nil)
    }
    convenience init(showsRegion: Bool = false) {
        self.init(destination: showsRegion ? .map : .model)
    }
    convenience init(personalModel name: String, load: @escaping () throws -> NativeRenderWareModel.Plan) {
        self.init(destination: .model)
        personalPreview = (name, load)
    }
    required init?(coder: NSCoder) { fatalError("Programmatic installation screen") }

    deinit {
        job?.cancel()
        let owner = displayOwner
        DispatchQueue.main.async {
            NativeGameplayIdleTimer.shared.release(owner)
            NativeGameplayIdleTimer.shared.setResourceActive(owner, false)
        }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.accessibilityIdentifier = "\(identifier).screen"
        view.backgroundColor = .systemBackground
        if showsRegion { world = NativeWorldRenderer() }
        canvas.colorPixelFormat = .bgra8Unorm
        canvas.depthStencilPixelFormat = .depth32Float
        if !showsRegion { canvas.clearColor = MTLClearColorMake(0.11, 0.13, 0.15, 1) }
        canvas.isPaused = true
        canvas.enableSetNeedsDisplay = true
        if !showsRegion { canvas.delegate = self }
        canvas.isAccessibilityElement = true
        canvas.accessibilityIdentifier = "\(identifier).render"
        canvas.accessibilityLabel = personalPreview?.name ?? (showsRegion ? "East Los Santos map section" : "Original model")
        canvas.accessibilityTraits = .image
        canvas.addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(orbit(_:))))
        if showsRegion { canvas.addGestureRecognizer(UIPinchGestureRecognizer(target: self, action: #selector(zoom(_:)))) }

        status.numberOfLines = 0
        status.font = .preferredFont(forTextStyle: .subheadline)
        status.accessibilityIdentifier = "\(identifier).status"
        status.text = showsRegion ? "Checking installed map section…" : "Checking installed model…"
        choose.setTitle(showsRegion ? "Select map ISO" : "Select model ISO", for: .normal)
        choose.accessibilityIdentifier = "\(identifier).choose"
        choose.isEnabled = false
        choose.isHidden = personalPreview != nil
        choose.addAction(UIAction { [weak self] _ in self?.showPicker() }, for: .touchUpInside)
        cancel.accessibilityIdentifier = "\(identifier).cancel"
        cancel.setTitle("Cancel import", for: .normal)
        cancel.isHidden = true
        walk.setTitle(walkButtonTitle, for: .normal)
        walk.accessibilityIdentifier = "isoRegion.walk"
        walk.isHidden = true
        walk.addAction(UIAction { [weak self] _ in self?.toggleWalk() }, for: .touchUpInside)
        cancel.addAction(UIAction { [weak self] _ in
            self?.job?.cancel()
            self?.cancel.isEnabled = false
            self?.status.text = "Cancelling import…"
        }, for: .touchUpInside)
        close.setTitle("Close", for: .normal)
        close.accessibilityIdentifier = "\(identifier).close"
        close.addAction(UIAction { [weak self] _ in
            self?.job?.cancel()
            self?.dismiss(animated: true)
        }, for: .touchUpInside)
        for button in [choose, cancel, walk, close] { navigation.addArrangedSubview(button) }
        navigation.spacing = 12
        for row in [status, canvas, navigation] as [UIView] { content.addArrangedSubview(row) }
        if legacyClient != nil { configureLegacyClassBar() }
        content.axis = .vertical
        content.spacing = 8
        content.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(content)
        let guide = view.safeAreaLayoutGuide
        panelConstraints = [content.topAnchor.constraint(equalTo: guide.topAnchor, constant: 8),
                            content.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: 16),
                            content.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -16),
                            content.bottomAnchor.constraint(equalTo: guide.bottomAnchor, constant: -8)]
        NSLayoutConstraint.activate(panelConstraints)
        if hostedServer != nil {
            connectionLabel.textColor = .white
            connectionLabel.backgroundColor = UIColor.black.withAlphaComponent(0.65)
            connectionLabel.font = .preferredFont(forTextStyle: .caption1)
            connectionLabel.accessibilityIdentifier = "isoRegion.connection"
            connectionLabel.isHidden = true
            connectionLabel.isUserInteractionEnabled = true
            connectionLabel.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(requestHostedRespawn)))
            connectionLabel.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(connectionLabel)
            NSLayoutConstraint.activate([connectionLabel.topAnchor.constraint(equalTo: guide.topAnchor, constant: 8),
                                         connectionLabel.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: 8),
                                         connectionLabel.widthAnchor.constraint(lessThanOrEqualTo: guide.widthAnchor, multiplier: 0.55)])
        }
        if showsRegion {
            installedHUD.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(installedHUD)
            NSLayoutConstraint.activate([
                installedHUD.leadingAnchor.constraint(equalTo: view.leadingAnchor), installedHUD.trailingAnchor.constraint(equalTo: view.trailingAnchor),
                installedHUD.topAnchor.constraint(equalTo: view.topAnchor), installedHUD.bottomAnchor.constraint(equalTo: view.bottomAnchor)
            ])
            NotificationCenter.default.addObserver(installedHUD, selector: #selector(NativeInstalledGameplayHUD.applySettings),
                                                   name: NativeAppSettings.didChange, object: NativeAppSettings.shared)
            movementStick.isHidden = true
            movementStick.isAccessibilityElement = true
            movementStick.accessibilityIdentifier = "isoRegion.movement"
            movementStick.accessibilityLabel = "Movement stick"
            movementStick.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(movementStick)
            footButtons.spacing = 6
            footButtons.isHidden = true
            footButtons.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(footButtons)
            func addControl(_ button: UIButton, symbol: String, label: String, id: String, event: UIControl.Event = .touchUpInside, action: @escaping () -> Void) {
                var configuration = UIButton.Configuration.filled()
                configuration.cornerStyle = .capsule
                configuration.baseBackgroundColor = .black.withAlphaComponent(0.65)
                configuration.baseForegroundColor = .white
                configuration.image = UIImage(systemName: symbol)
                button.configuration = configuration
                button.accessibilityLabel = label
                button.accessibilityIdentifier = "isoRegion." + id
                button.addAction(UIAction { _ in action() }, for: event)
                footButtons.addArrangedSubview(button)
                button.widthAnchor.constraint(equalToConstant: 44).isActive = true
            }
            addControl(sprintButton, symbol: "figure.run", label: "Toggle sprint", id: "sprint") { [weak self] in
                guard let self, self.gameplayInputAllowed else { return }
                self.sprintSelected.toggle()
                self.sprintButton.isSelected = self.sprintSelected
            }
            addControl(UIButton(type: .system), symbol: "arrow.down", label: "Crouch or stand", id: "crouch") { [weak self] in
                guard let self, self.gameplayInputAllowed else { return }
                self.world?.toggleCrouch()
            }
            let jump = UIButton(type: .system)
            addControl(jump, symbol: "arrow.up", label: "Jump", id: "jump", event: .touchDown) { [weak self] in
                guard let self, self.gameplayInputAllowed else { return }
                self.jumpPressed = true
                self.world?.jump()
            }
            jump.addAction(UIAction { [weak self] _ in self?.jumpPressed = false },
                           for: [.touchUpInside, .touchUpOutside, .touchCancel])
            footOnlyButtons = footButtons.arrangedSubviews
            addControl(carButton, symbol: "car.side", label: "Enter car", id: "vehicle") { [weak self] in self?.toggleHostedCar() }
            addControl(brakeButton, symbol: "p.circle.fill", label: "Handbrake", id: "handbrake", event: .touchDown) { [weak self] in self?.brakeHeld = true }
            addControl(stationButton, symbol: "radio", label: "Next radio station", id: "radio") { [weak self] in self?.installedRadio?.next() }
            stationButton.isHidden = true
            addControl(hornButton, symbol: "speaker.wave.2", label: "Horn", id: "horn", event: .touchDown) { [weak self] in self?.hornHeld = true }
            hornButton.addAction(UIAction { [weak self] _ in self?.hornHeld = false },for:[.touchUpInside,.touchUpOutside,.touchCancel])
            hornButton.isHidden = true
            brakeButton.addAction(UIAction { [weak self] _ in self?.brakeHeld = false }, for: [.touchUpInside, .touchUpOutside, .touchCancel])
            carButton.isHidden = true
            brakeButton.isHidden = true
            NSLayoutConstraint.activate([
                footButtons.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -8),
                footButtons.bottomAnchor.constraint(equalTo: guide.bottomAnchor, constant: -8),
                footButtons.heightAnchor.constraint(equalToConstant: 44),
                movementStick.leadingAnchor.constraint(equalTo: canvas.leadingAnchor),
                movementStick.bottomAnchor.constraint(equalTo: canvas.bottomAnchor),
                movementStick.widthAnchor.constraint(equalTo: canvas.widthAnchor, multiplier: 0.42),
                movementStick.heightAnchor.constraint(equalTo: canvas.heightAnchor, multiplier: 0.80)
            ])
            world?.onInstalledWalkTick = { [weak self] delta in self?.walkTick(delta) }
        }
        NotificationCenter.default.addObserver(self, selector: #selector(suspendWalk), name: UIApplication.willResignActiveNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(enterWalkWhenReady), name: UIApplication.didBecomeActiveNotification, object: nil)
        loadModel(from: nil)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        isVisible = true
        enterWalkWhenReady()
        canvas.setNeedsDisplay()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        isVisible = false
        updateImportDisplay()
        stopWalk()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        if let world, !world.view.autoResizeDrawable { world.updateSettingsViewport() }
    }

    private func showPicker() {
        guard job == nil, presentedViewController == nil else { return }
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [UTType(filenameExtension: "iso") ?? .data], asCopy: false)
        picker.view.accessibilityIdentifier = "\(identifier).picker"
        picker.delegate = self
        present(picker, animated: true)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        if let url = urls.first { loadModel(from: url) }
    }

    private func loadModel(from url: URL?) {
        guard job == nil else { return }
        let operation = NativeISOExtraction.Cancellation()
        job = operation
        importingDisc = url != nil
        updateImportDisplay()
        choose.isEnabled = false
        walk.isEnabled = false
        cancel.isEnabled = true
        cancel.isHidden = url == nil
        if url != nil {
            status.text = "Opening disc image…"
            walkWhenReady = destination == .walk
        }
        let device = canvas.device
        let region = showsRegion
        let needsPlayableRegion = onExploreInstalledWorld != nil
        let preview = personalPreview
        Self.worker.async { [weak self, store] in
            let progress: (String) -> Void = { [weak self] text in
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.job === operation, !operation.isCancelled else { return }
                    self.status.text = text
                }
            }
            let result = Result { () throws -> Display? in
                if let preview {
                    let plan = try preview.load()
                    guard !operation.isCancelled else { throw NativeISOExtraction.Failure.cancelled }
                    guard let device else { throw NativeRenderWareModel.Failure.gpu("Metal is unavailable on this device") }
                    return .model(try InstalledModelScene(plan: plan, name: preview.name, device: device))
                }
                if region {
                    let installed: NativeISORegionInstallation.Region
                    let avatar: Result<NativeISOAvatarInstallation.Avatar?, Error>
                    var warning: String?
                    if let url {
                        let result = try NativeISOWalkingWorldInstallation.install(from: url, store: store, cancellation: operation,
                                                                                  requirePlayableAvatar: needsPlayableRegion, progress: progress)
                        installed = result.region
                        avatar = result.avatar.map { Optional($0) }
                    } else {
                        guard let saved = try NativeISORegionInstallation.loadWalkingCoverage(from: store, onMissingExtension: { error in
                            warning = "Some streets are unavailable. Select the ISO to repair the installation. " + Self.describe(error)
                        }) else { return nil }
                        installed = saved
                        avatar = Result { try installed.walkingAvatarReceipt.map(NativeISOAvatarInstallation.restore) }
                    }
                    guard !operation.isCancelled else { throw NativeISOExtraction.Failure.cancelled }
                    guard let device else { throw NativeRenderWareModel.Failure.gpu("Metal is unavailable on this device") }
                    let section = try NativeInstalledWorldSection(region: installed, device: device)
                    do { return .region(section, try avatar.get().map { try NativeInstalledWalkAvatar(source: $0, device: device) }, warning) }
                    catch {
                        let message = [warning, "Character unavailable: \(Self.describe(error))"].compactMap { $0 }.joined(separator: "\n")
                        return .region(section, nil, message)
                    }
                }
                let asset: NativeISOModelInstallation.Asset
                if let url {
                    asset = try NativeISOModelInstallation.install(from: url, store: store, cancellation: operation, progress: progress)
                } else {
                    guard let saved = try NativeISOModelInstallation.load(from: store) else { return nil }
                    asset = saved
                }
                guard !operation.isCancelled else { throw NativeISOExtraction.Failure.cancelled }
                guard let device else { throw NativeRenderWareModel.Failure.gpu("Metal is unavailable on this device") }
                return .model(try InstalledModelScene(asset: asset, device: device))
            }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.job === operation else { return }
                self.job = nil
                self.importingDisc = false
                self.updateImportDisplay()
                self.choose.isEnabled = true
                self.walk.isEnabled = true
                self.cancel.isHidden = true
                switch result {
                case .success(.model(let saved)):
                    self.scene = saved
                    self.awaitingFrame = true
                    self.status.text = "Rendering installed model…"
                    self.canvas.setNeedsDisplay()
                case .success(.region(let section, let avatar, let warning)):
                    guard let world = self.world else { self.status.text = "The native world renderer could not start."; return }
                    self.status.text = "Rendering installed map section…"
                    world.showInstalledSection(section, avatar: avatar) { [weak self] result in
                        guard let self, self.job == nil else { return }
                        switch result {
                        case .success:
                            self.installedHUD.showMap(section.radarTiles)
                            self.installedVehicleSFX = section.installedVehicleSFX
                            self.avatarName = avatar?.source.modelName
                            if self.legacyClient != nil, let avatar {
                                var models = avatar.source.peers.mapValues(\.modelName)
                                models[avatar.source.modelID] = avatar.source.modelName
                                self.legacySkins = try? NativeSAMPSkinCatalog(installedModels: models, hasCompositePlayer: avatar.source.peers[0]?.modelName == "null")
                                self.legacySection = section
                            }
                            self.sectionWarning = warning
                            self.sectionSummary = [section.summary, warning].compactMap { $0 }.joined(separator: "\n")
                            self.status.text = self.sectionSummary
                            self.canvas.accessibilityLabel = section.summary
                            self.walk.isHidden = self.world?.canWalkInstalledSection != true
                            if self.destination == .walk && (self.walk.isHidden || avatar == nil) {
                                self.walkWhenReady = false
                                self.walk.isHidden = true
                                self.status.text = [self.sectionSummary, "Select your original PC ISO here to install the walking character and collision for this section."].compactMap { $0 }.joined(separator: "\n")
                            } else {
                                self.enterWalkWhenReady()
                            }
                        case .failure(let error): self.status.text = Self.describe(error)
                        }
                    }
                case .success(nil):
                    self.walkWhenReady = false
                    self.status.text = region ? "Select your original San Andreas PC ISO to install an East Los Santos map section."
                                             : "Select your original San Andreas PC ISO to install the plant model and its texture."
                case .failure(let error):
                    self.walkWhenReady = false
                    let message = Self.describe(error)
                    self.status.text = region && url == nil ? "\(message) Select your original PC ISO here to repair the local section." : message
                }
            }
        }
    }

    nonisolated private static func describe(_ error: Error) -> String {
        if let rendering = error as? NativeRenderWareModel.Failure { return rendering.description }
        if let physics = error as? NativeRenderWareCollisionWorld.Failure { return physics.description }
        if let actor = error as? NativeRenderWarePedModel.Failure { return actor.description }
        return error.localizedDescription
    }

    private func updateImportDisplay() {
        NativeGameplayIdleTimer.shared.setResourceActive(displayOwner, importingDisc && isVisible && UIApplication.shared.applicationState == .active)
    }

    @objc private func enterWalkWhenReady() {
        updateImportDisplay()
        guard walkWhenReady, isVisible, UIApplication.shared.applicationState == .active,
              presentedViewController == nil, job == nil, walkOrigin == nil, (avatarName != nil || destination != .walk),
              sectionSummary != nil, world?.canWalkInstalledSection == true else { return }
        walkWhenReady = false
        beginWalk()
    }

    @objc private func suspendWalk() {
        NativeGameplayIdleTimer.shared.setResourceActive(displayOwner, false)
        if walkOrigin != nil || network != nil {
            walkWhenReady = true
            stopWalk()
        }
    }

    private func toggleWalk() {
        walkWhenReady = false
        if walkOrigin != nil || network != nil { stopWalk(); return }
        beginWalk()
    }

    private func beginWalk() {
        guard let world, job == nil else { return }
        if let onExploreInstalledWorld {
            onExploreInstalledWorld()
            return
        }
        do {
            world.applySettings(NativeAppSettings.shared.snapshot, maximumFPS: view.window?.screen.maximumFramesPerSecond ?? 60)
            if let hostedServer {
                startHostedWalk(server: hostedServer)
            } else {
                let saved = NativeInstalledWalkResume.load(from: store.root, slot: .preview)
                    ?? NativeInstalledWalkResume.load(from: store.root)
                walkOrigin = try world.beginInstalledWalk(resuming: saved)
                showWalkControls()
            }
        } catch { status.text = Self.describe(error) }
    }

    private func showWalkControls() {
        installedHUD.applySettings()
        installedHUD.isHidden = false
        NativeGameplayIdleTimer.shared.claim(displayOwner, active: isVisible && UIApplication.shared.applicationState == .active)
        movementStick.reset()
        controllerGate.reset()
        if movementStick.isHidden {
            movementStick.isHidden = false
            footButtons.isHidden = false
            setWalkingLayout(true)
        }
        becomeFirstResponder()
        choose.isEnabled = false
        status.text = ["Walk with the left stick. Drag on the right to look around.", sectionWarning].compactMap { $0 }.joined(separator: "\n")
    }

    private func startHostedWalk(server: ServerAddress) {
        guard network == nil, let world, avatarName != nil else { return }
        var connection: NativeSAMPWorldConnection?
        if let legacyClient {
            guard let legacySkins, let legacySection, let legacyVehicleOrigins = try? NativeSAMPVehicleCoordinates(installedOrigins: legacySection.initialVehicleOrigins) else {
                status.text = "The installed ISO section has no verified legacy character or vehicle catalog. Select the ISO to repair it."
                return
            }
            let session = NativeSAMPWorldConnection(client: legacyClient, vehicleCoordinates: legacyVehicleOrigins, skinCatalog: legacySkins)
            session.onRequestedVehicleExit = { [weak world] release in
                world?.requestServerVehicleExit(release) ?? false
            }
            legacySection.trackVehicleOrigins(in: session)
            connection = session
        }
        let client = NativeMultiplayerClient(server: server, legacy: connection)
        network = client
        if legacyClient == nil { client.setLocalSkin(7) }
        placedByHost = false
        nextReport = 0
        choose.isEnabled = false
        status.text = "Joining " + (legacyClient?.address ?? server.url.host ?? "your server") + " with the installed East Los Santos section…"
        walk.setTitle("Cancel connection", for: .normal)
        client.onPlayers = { [weak world] in world?.remotePlayers = $0 }
        client.onVehicles = { [weak world] in world?.remoteVehicles = $0 }
        client.onEnter = { [weak self, weak client] id, accepted in
            guard let self, let client, self.network === client else { return }
            self.finishHostedBoarding(id: id, seat: 0, accepted: accepted, client: client)
        }
        client.onPassengerEnter = { [weak self, weak client] id, seat, accepted in
            guard let self, let client, self.network === client else { return }
            self.finishHostedBoarding(id: id, seat: seat, accepted: accepted, client: client)
        }
        client.onVehicleRemoved = { [weak self, weak client] id in
            guard let self, self.network === client else { return }
            if self.world?.removeVehicle(id: id) == true { self.recoverHostedFoot() }
        }
        world.onVehicleWrecked = { [weak self] in self?.finishHostedExit(wrecked: true) }
        world.onVehicleLostInWater = { [weak self] in self?.finishHostedExit(water: true) }
        client.onPresence = { [weak self] count, _ in
            self?.peopleOnline = count
            self?.updateHostedLabel()
        }
        let place: (SIMD3<Float>, Float?, Bool) -> Void = { [weak self, weak client] feet, facing, ground in
            guard let self, let client, self.network === client, let world = self.world else { return }
            do {
                if world.driving { world.revokeVehicleForServerPlacement() }
                self.recoverHostedFoot(restorePosition: false)
                self.walkOrigin = try world.beginInstalledWalk(serverFeet: feet, serverHeading: facing, ground: ground)
                self.placedByHost = true
                self.nextReport = 0
                if client.isReady { self.showWalkControls(); self.updateHostedLabel() }
            } catch {
                // End this socket before its placement callback can commit an unsupported position.
                self.stopWalk()
                self.status.text = Self.describe(error)
            }
        }
        client.onTeleport = { place($0, $1, false) }
        client.onGroundTeleport = { place($0, $1, true) }
        client.onConnectionState = { [weak self, weak client] state in
            guard let self, let client, self.network === client else { return }
            switch state {
            case .ready:
                if self.placedByHost { self.showWalkControls(); self.updateHostedLabel() }
            case .connecting, .reconnecting:
                self.recoverHostedFoot()
                world.resetMultiplayerSession()
                self.selectedLegacyClass = nil
                self.legacyClassBar.isHidden = true
                self.placedByHost = false
                self.movementStick.reset()
                self.connectionLabel.text = state == .connecting ? "Connecting…" : "Reconnecting…"
            case .stopped: break
            }
        }
        client.onStatus = { [weak self] message in
            guard let self, self.walkOrigin == nil else { return }
            if self.legacyClient?.state == .selecting, let skin = self.selectedLegacyClass {
                self.legacySpawn.isEnabled = self.legacySkins?.nativeSkin(forLegacy: skin) != nil
            }
            self.status.text = message
        }
        client.onVitals = { [weak self] health, _ in
            self?.world?.health = health
            if health == 0 {
                self?.network?.cancelVehicleEntry()
                self?.recoverHostedFoot()
            }
            self?.updateHostedLabel()
        }
        if legacyClient != nil {
            client.onLegacyEvent = { [weak self, weak client] event in
                guard let self, let client, self.network === client else { return }
                self.receiveInstalledLegacyEvent(event, client: client)
            }
            client.onEnvironment = { [weak world] weather, shift, hold in
                if let weather { world?.setWeatherOverride(weather) }
                if let shift { world?.dayShift = shift }
                world?.dayHold = hold
            }
            legacyRetryTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak client] _ in
                client?.tickConnection(now: ProcessInfo.processInfo.systemUptime)
            }
        }
        client.connect()
    }

    private func configureLegacyClassBar() {
        legacyClassBar.axis = .horizontal
        legacyClassBar.spacing = 7
        legacyClassName.numberOfLines = 2
        legacyClassName.font = .preferredFont(forTextStyle: .caption1)
        legacyClassBar.addArrangedSubview(legacyClassName)
        for (title, step) in [("Previous class", -1), ("Next class", 1)] {
            let button = UIButton(configuration: .tinted())
            button.setTitle(title, for: .normal)
            button.addAction(UIAction { [weak self] _ in
                guard let self, let legacy = self.network?.legacy else { return }
                self.selectedLegacyClass = nil
                self.legacySpawn.isEnabled = false
                _ = legacy.send(["t": "classStep", "delta": step])
            }, for: .touchUpInside)
            legacyClassBar.addArrangedSubview(button)
        }
        legacySpawn.setTitle("Spawn", for: .normal)
        legacySpawn.accessibilityIdentifier = "isoRegion.legacySpawn"
        legacySpawn.addAction(UIAction { [weak self] _ in
            guard let self, let skin = self.selectedLegacyClass, self.legacySkins?.model(forLegacy: skin) != nil else { return }
            if self.network?.legacy?.send(["t": "spawn"]) == true { self.legacySpawn.isEnabled = false }
        }, for: .touchUpInside)
        legacyClassBar.addArrangedSubview(legacySpawn)
        legacyClassBar.isHidden = true
        content.insertArrangedSubview(legacyClassBar, at: 1)
    }

    private func receiveInstalledLegacyEvent(_ event: [String: Any], client: NativeMultiplayerClient) {
        guard let world, let catalog = legacySkins, let transport = legacyClient else { return }
        switch event["t"] as? String {
        case "class", "spawnInfo":
            if event["t"] as? String == "spawnInfo", event["selection"] as? Bool != true { return }
            guard let skin = event["skin"] as? Int else { return }
            selectedLegacyClass = skin
            legacyClassName.text = "Class " + String(transport.classIndex + 1) + " · " + (catalog.model(forLegacy: skin) ?? "Skin " + String(skin) + " unavailable")
            legacySpawn.isEnabled = catalog.nativeSkin(forLegacy: skin) != nil
            legacyClassBar.isHidden = false
        case "spawn", "skin":
            guard let skin = (event["skin"] ?? event["id"]) as? Int, world.selectInstalledLegacySkin(skin, catalog: catalog) else {
                stopWalk()
                status.text = "The server requested a character outside the installed original ISO roster."
                return
            }
            avatarName = catalog.model(forLegacy: skin)
            client.setLocalSkin(skin)
            if event["t"] as? String == "spawn" {
                selectedLegacyClass = nil
                legacyClassBar.isHidden = true
                world.legacySpawned(generation: client.sampGameplayGeneration)
            }
        case "sampGameplay":
            if let command = event["event"] as? NativeSAMPGameplayCommands.Event { world.receiveLegacyGameplay(command) }
        case "interior":
            if let id = event["id"] as? Int, id != 0 {
                stopWalk()
                status.text = "This server interior is outside your installed East Los Santos section."
            }
        case "sampLocalTasksCleared":
            world.clearLegacyActorTasks()
        case "exitForced":
            world.releaseServerVehicle(useStandingPose: event["useStandingPose"] as? Bool == true)
            recoverHostedFoot(restorePosition: false)
            refreshCarControls()
        default: break
        }
    }

    private func nearbyHostedCar() -> RemoteVehicle? {
        guard let client = network, let world, client.isReady, placedByHost, client.health > 0 else { return nil }
        return client.orderedVehicles.map(world.predictedVehicle).filter {
            simd_distance($0.position, world.position) <= 8 && world.registeredVehicleReadyForEntry($0)
        }.min { simd_distance_squared($0.position, world.position) < simd_distance_squared($1.position, world.position) }
    }

    private func refreshCarControls() {
        let seated = currentCar != nil
        footOnlyButtons.forEach { $0.isHidden = seated }
        carButton.isHidden = !seated && network?.pendingVehicleEntry == nil && nearbyHostedCar() == nil
        carButton.accessibilityLabel = seated ? "Exit car" : network?.pendingVehicleEntry != nil ? "Cancel boarding" : "Enter car"
        brakeButton.isHidden = !seated || world?.isPassenger == true
        stationButton.isHidden = !seated
        hornButton.isHidden = !seated || world?.hasVehicleHorn != true
    }

    private func recoverHostedFoot(restorePosition: Bool = true) {
        if restorePosition && (currentCar != nil || world?.driving == true) { world?.recoverInstalledFootPosition() }
        installedRadio?.stop()
        installedRadio = nil
        carAudio?.stop()
        carAudio = nil
        hornHeld = false
        currentCar = nil
        brakeHeld = false
        world?.vehicleHandbrake = false
        world?.vehicleHorn = false
    }

    private func toggleHostedCar() {
        guard gameplayInputAllowed, let client = network, let world else { return }
        if client.pendingVehicleEntry != nil { client.cancelVehicleEntry(); refreshCarControls(); return }
        if let car = currentCar {
            guard ![1,3].contains(world.riderWireAction) else { return }
            var announced = false
            let exit = { [weak self, weak client] in
                guard let self, self.network === client, self.currentCar?.id == car.id else { return }
                self.finishHostedExit(notifyLegacyExit: !announced)
            }
            if !world.beginVehicleExit(onStart: { announced = client.beginLegacyVehicleExit(car.id) },
                                       onBlocked: { [weak self] in self?.connectionLabel.text = "No room to exit at this door" },
                                       onReady: exit) { exit() }
            return
        }
        guard let car = nearbyHostedCar() else { return }
        let driverPresent = car.driverID != nil || client.orderedPlayers.contains { $0.vehicleID == car.id }
        guard let seat = driverPresent ? world.availablePassengerSeat(vehicle: car) : 0 else {
            connectionLabel.text = "All seats are occupied"
            return
        }
        if client.requestEnter(car, seat: seat) { connectionLabel.text = seat == 0 ? "Requesting driver seat…" : "Requesting passenger seat…" }
        refreshCarControls()
    }

    private func finishHostedBoarding(id: String, seat: Int, accepted: Bool, client: NativeMultiplayerClient) {
        guard let world else { return }
        guard accepted else {
            if currentCar?.id == id, seat > 0, world.passengerSeat == seat { recoverHostedFoot() }
            connectionLabel.text = "Seat unavailable"
            refreshCarControls()
            return
        }
        let placed = seat == 0 ? client.serverPlacingLegacyDriver : client.serverPlacedLegacyPassenger
        if placed, world.finishServerSeatPlacement(vehicle: id, seat: seat) { return }
        guard client.isReady, placedByHost, client.health > 0, placed || (currentCar == nil && !world.driving),
              let source = client.vehicles[id], world.registeredVehicleReadyForEntry(world.predictedVehicle(source), serverDriver: placed && seat == 0),
              placed || simd_distance(world.position, world.predictedVehicle(source).position) <= 8 else {
            if legacyClient != nil {
                stopWalk()
                status.text = "The server assigned a vehicle outside the available local driving area or original fleet."
            } else if seat == 0 { client.releaseUnusableDriverGrant(id) }
            else { client.sendPassengerExit(world.position, heading: world.direction) }
            return
        }
        let car = world.predictedVehicle(source)
        if placed, currentCar != nil {
            world.revokeVehicleForServerPlacement()
            installedRadio?.stop()
            carAudio?.stop()
            currentCar = nil
        }
        if seat == 0 { world.enter(car, kind: "car", serverPlacement: placed) }
        else if !world.enterPassenger(car, seat: seat, kind: "car", serverPlacement: placed) {
            client.sendPassengerExit(world.position, heading: world.direction, notifyLegacyExit: false)
            return
        }
        currentCar = source
        movementStick.reset()
        brakeHeld = false
        sprintSelected = false
        sprintButton.isSelected = false
        jumpPressed = false
        nextReport = 0
        connectionLabel.text = seat == 0 ? "Driving · Steer and accelerate with the left stick" : "Front passenger"
        if let hostedServer, let code = source.code.split(separator: ".").first, let model = Int(code) {
            let radio = NativeVehicleRadio(server: hostedServer, local: radioSource, installedPacksOnly: true)
            installedRadio = radio
            radio.onStatus = { [weak self] value in
                self?.stationButton.accessibilityValue = value
                if value != "RADIO OFF" { self?.connectionLabel.text = value }
            }
            radio.applySettings(NativeAppSettings.shared.snapshot)
            radio.synchronize(milliseconds: Date().timeIntervalSince1970 * 1000 + client.serverTimeOffsetMilliseconds)
            radio.enter(model: model)
            if let installedVehicleSFX {
                let effects = NativeGameAudio(server:hostedServer,installedVehicleSFX:installedVehicleSFX)
                effects.applySettings(NativeAppSettings.shared.snapshot)
                effects.prepare()
                carAudio=effects
            }
        }
        refreshCarControls()
    }

    private func finishHostedExit(wrecked: Bool = false, water: Bool = false, notifyLegacyExit: Bool = true) {
        guard let client = network, client.isReady, let world, let car = currentCar, world.currentVehicleID == car.id else { return }
        let passenger = world.isPassenger, parked = world.vehicleWirePosition, heading = world.direction
        let pitch = world.vehicleNose, roll = world.vehicleRoll, health = world.vehicleHealth
        let damage = world.vehicleDamage, work = world.vehicleWorkingValue
        guard world.exitVehicle(wrecked: wrecked, water: water) else {
            world.deferVehicleExit { [weak self, weak client] in
                guard let self, self.network === client, self.currentCar?.id == car.id else { return }
                self.finishHostedExit(wrecked: wrecked, water: water, notifyLegacyExit: notifyLegacyExit)
            }
            return
        }
        let notify = notifyLegacyExit && !wrecked && !water
        if passenger { client.sendPassengerExit(world.position, heading: world.direction, notifyLegacyExit: notify) }
        else {
            client.sendExit(world.position, parked: parked, heading: heading, pitch: pitch, roll: roll,
                            vehicle: car, vehicleHealth: health, vehicleDamage: damage, vehicleWork: work, footHeading: world.direction,
                            notifyLegacyExit: notify)
        }
        installedRadio?.stop()
        installedRadio = nil
        carAudio?.stop()
        carAudio = nil
        hornHeld = false
        currentCar = nil
        brakeHeld = false
        world.vehicleHandbrake = false
        movementStick.reset()
        nextReport = 0
        updateHostedLabel()
        refreshCarControls()
    }

    private func updateHostedLabel() {
        guard let network, network.state == .ready else { return }
        connectionLabel.text = network.health == 0 ? "Defeated · Tap to respawn" : "East Los Santos · \(peopleOnline) online"
    }

    @objc private func requestHostedRespawn() {
        guard let network, network.isReady, network.health == 0 else { return }
        network.respawn()
    }

    @objc private func stopWalk() {
        legacyRetryTimer?.invalidate()
        legacyRetryTimer = nil
        selectedLegacyClass = nil
        legacyClassBar.isHidden = true
        installedHUD.isHidden = true
        NativeGameplayIdleTimer.shared.release(displayOwner)
        let old = network
        if old != nil {
            recoverHostedFoot()
            world?.resetMultiplayerSession()
            world?.onVehicleWrecked = nil
            world?.onVehicleLostInWater = nil
        }
        network = nil
        old?.disconnect()
        placedByHost = false
        connectionLabel.isHidden = true
        guard walkOrigin != nil else {
            if old != nil {
                choose.isEnabled = job == nil
                walk.setTitle(walkButtonTitle, for: .normal)
                status.text = sectionSummary
            }
            return
        }
        var saveError: Error?
        if hostedServer == nil, let state = world?.installedWalkResume {
            do { try state.save(in: store.root, slot: .preview) } catch { saveError = error }
        }
        world?.endInstalledWalk()
        movementStick.reset()
        controllerGate.reset()
        movementStick.isHidden = true
        footButtons.isHidden = true
        if !gameplayConstraints.isEmpty { setWalkingLayout(false) }
        sprintSelected = false
        jumpPressed = false
        sprintButton.isSelected = false
        previousPad = NativeGameBindings.Pad()
        heldKeys.removeAll()
        resignFirstResponder()
        walkOrigin = nil
        choose.isEnabled = job == nil
        walk.setTitle(walkButtonTitle, for: .normal)
        status.text = saveError.map { "Could not save this position. \($0.localizedDescription)" } ?? sectionSummary
        canvas.accessibilityValue = nil
    }

    private func walkTick(_ delta: Float) {
        guard let origin = walkOrigin, let world else { return }
        if let network, !placedByHost || !network.isReady { return }
        var movement = SIMD2(Float(movementStick.value.x), -Float(movementStick.value.y))
        let keyboard = NativeGameBindings.keyboard(heldKeys, context: gameInputContext)
        if currentCar == nil {
            if keyboard.moving { movement = SIMD2(keyboard.sideways, keyboard.forward) }
        } else {
            if keyboard.moving { movement.y = keyboard.forward }
            if keyboard.steeringKeys { movement.x = keyboard.steering }
        }
        var handbrake = brakeHeld || keyboard.handbrake
        var horn = hornHeld || keyboard.horn
        var running = sprintSelected || keyboard.sprint
        var jumpHeld = jumpPressed || keyboard.jump
        var look = SIMD2<Float>.zero
        if let pad = GCController.current?.extendedGamepad {
            let left = NativeInputMath.stick(x: pad.leftThumbstick.xAxis.value, y: pad.leftThumbstick.yAxis.value)
            let right = NativeInputMath.stick(x: pad.rightThumbstick.xAxis.value, y: pad.rightThumbstick.yAxis.value)
            var buttons = NativeGameBindings.Pad()
            buttons.a = pad.buttonA.isPressed
            buttons.x = pad.buttonX.isPressed
            buttons.y = pad.buttonY.isPressed
            buttons.leftClick = pad.leftThumbstickButton?.isPressed == true
            buttons.up = pad.dpad.up.isPressed
            buttons.down = pad.dpad.down.isPressed
            if controllerGate.accepts(active: true, left: left, right: right, triggers: SIMD2(pad.leftTrigger.value, pad.rightTrigger.value), pressed: buttons.a || buttons.x || buttons.y || buttons.leftClick || buttons.up || buttons.down) {
                if currentCar == nil {
                    if left != .zero { movement = left }
                } else {
                    if left.x != 0 { movement.x = left.x }
                    let pedals = pad.rightTrigger.value - pad.leftTrigger.value
                    if pedals != 0 { movement.y = pedals }
                    handbrake = handbrake || buttons.x
                    horn = horn || buttons.leftClick
                }
                look = right
                running = running || buttons.a
                jumpHeld = jumpHeld || buttons.x
                for action in NativeGameBindings.padActions(buttons, previous: previousPad, context: gameInputContext) {
                    performFootAction(action)
                }
            }
            previousPad = buttons
        } else {
            controllerGate.reset()
            previousPad = NativeGameBindings.Pad()
        }
        if network?.health == 0 || network?.serverInputBlocked == true {
            movement = .zero; running = false; jumpHeld = false; handbrake = false
        }
        world.vehicleHandbrake = currentCar != nil && world.isPassenger == false && handbrake
        world.walkHeld = keyboard.walk
        world.jumpHeld = jumpHeld
        world.advanceInstalledWalk(movement: movement, look: look, delta: delta, running: running)
        world.vehicleHorn = world.hasVehicleHorn && horn && network?.health != 0
        if let audio=carAudio, let car=currentCar, let code=car.code.split(separator:".").first, let model=Int(code) {
            if world.isPassenger, let network {
                audio.updateRemoteVehicles(network.orderedPlayers.filter { $0.vehicleID == car.id },traffic:[],
                                           ear:world.audioEar,forward:world.audioForward,top:{world.remoteVehicleAudioTop($0)})
            } else {
                audio.updateVehicle(model:model,kind:"car",speed:world.drivingSpeed,throttle:movement.y,health:world.vehicleHealth,
                                    delta:delta,snapshot:world.nativeVehicleAudioSnapshot,ear:world.audioEar)
                audio.horn(model:model,active:world.vehicleHorn)
            }
        }
        if let network, world.isPassenger, !world.installedRideHasCoverage {
            // A remote driver can leave our installed geography. Release only
            // the passenger claim and resume on the last verified local support.
            recoverHostedFoot()
            network.sendPassengerExit(world.position, heading: world.direction, notifyLegacyExit: false)
            connectionLabel.text = "Vehicle left the installed map section"
            refreshCarControls()
        }
        if let network {
            let now = ProcessInfo.processInfo.systemUptime
            if now >= nextReport {
                nextReport = now + 0.05
                if world.isPassenger {
                    network.sendPassengerPosition(world.passengerWirePosition, heading: world.direction, action: world.riderWireAction,
                                                  velocity: world.passengerVelocity, paused: false, boardingFeet: world.passengerBoardingFeet,
                                                  boardingHeading: world.boardingFacing)
                } else if network.legacy != nil, let feet = world.driverBoardingFeet {
                    network.sendPosition(feet, heading: world.boardingFacing, moving: false, running: false,
                                         weapon: world.effectiveWireWeapon)
                } else if let car = currentCar {
                    network.sendPosition(world.vehicleWirePosition, heading: world.direction, moving: abs(world.drivingSpeed) > 0.05,
                                         running: false, vehicle: car, speed: world.drivingSpeed, steer: world.steeringInput,
                                         pitch: world.vehicleNose, roll: world.vehicleRoll, vehicleHealth: world.vehicleHealth,
                                         vehicleDamage: world.vehicleDamage, lights: world.vehicleLights, horn: world.vehicleHorn,
                                         action: world.riderWireAction, velocity: world.currentWireVelocity, angularVelocity: world.currentWireAngularVelocity,
                                         kit: world.vehicleWireKit(tuck: 0), vehicleWork: world.vehicleWorkingValue)
                } else {
                    network.sendPosition(world.position, heading: world.direction, moving: movement != .zero, running: running,
                                         airborne: world.footWireAirborne, animation: legacyClient != nil ? world.legacyFootWireAnimation : world.footWireAnimation, crouching: world.crouching,
                                         movement: world.footWireMovementRatio, action: world.footWireAction, velocity: world.currentWireVelocity,
                                         down: world.footWireDown)
                }
                refreshCarControls()
            }
        }
        installedHUD.update(world: world, client: network)
        let distance = simd_distance(origin, world.position)
        let state = world.installedWalkGrounded ? "grounded" : "in air"
        var value = String(format: "%.1f m from entry, %@", distance, state)
        if let car = currentCar { value += world.isPassenger ? ", passenger in " + car.id : ", driving " + car.id }
        if world.crouching { value += ", crouched" }
        if world.installedAvatarEncoded, let name = avatarName { value += ", \(name)" }
        if network != nil {
            value += ", \(world.remotePlayers.count) remote players, \(world.installedRemoteAvatarsEncoded) remote characters drawn, \(world.remoteVehicles.count) vehicles, \(world.installedRoadVehiclesEncoded) original cars drawn"
        }
        if canvas.accessibilityValue != value { canvas.accessibilityValue = value }
    }

    override var canBecomeFirstResponder: Bool { walkOrigin != nil }

    private func setWalkingLayout(_ active: Bool) {
        status.isHidden = active
        connectionLabel.isHidden = !active || hostedServer == nil
        choose.isHidden = active
        if active {
            content.removeArrangedSubview(navigation)
            view.addSubview(navigation)
            navigation.translatesAutoresizingMaskIntoConstraints = false
            let safeArea = view.safeAreaLayoutGuide
            gameplayConstraints = [
                content.leadingAnchor.constraint(equalTo: view.leadingAnchor), content.trailingAnchor.constraint(equalTo: view.trailingAnchor),
                content.topAnchor.constraint(equalTo: view.topAnchor), content.bottomAnchor.constraint(equalTo: view.bottomAnchor),
                navigation.trailingAnchor.constraint(equalTo: safeArea.trailingAnchor, constant: -8),
                navigation.topAnchor.constraint(equalTo: safeArea.topAnchor, constant: 6)
            ]
            NSLayoutConstraint.deactivate(panelConstraints)
            NSLayoutConstraint.activate(gameplayConstraints)
        } else {
            NSLayoutConstraint.deactivate(gameplayConstraints)
            gameplayConstraints.removeAll()
            navigation.removeFromSuperview()
            content.addArrangedSubview(navigation)
            NSLayoutConstraint.activate(panelConstraints)
        }
        for (button, symbol, title) in [(walk, "map", active ? (hostedServer == nil ? "Map view" : "Leave server") : walkButtonTitle), (close, "xmark", "Close")] {
            var configuration = active ? UIButton.Configuration.filled() : (button === walk ? .tinted() : .plain())
            if active {
                configuration.image = UIImage(systemName: symbol)
                configuration.baseForegroundColor = .white
                configuration.baseBackgroundColor = .black.withAlphaComponent(0.65)
                configuration.cornerStyle = .capsule
                configuration.contentInsets = .init(top: 12, leading: 12, bottom: 12, trailing: 12)
            } else {
                configuration.title = title
            }
            button.setTitle(active ? nil : title, for: .normal)
            button.configuration = configuration
            button.accessibilityLabel = title
        }
        canvas.accessibilityHint = active ? "Use the left stick to move and drag on the right to look around." : nil
    }

    private func performFootAction(_ action: NativeGameBindings.Action) {
        if let network, !placedByHost || !network.isReady || network.health == 0 || network.serverInputBlocked { return }
        switch action {
        case .enter: toggleHostedCar()
        case .jump where currentCar == nil: world?.jump()
        case .crouch where currentCar == nil: world?.toggleCrouch()
        case .radioNext: installedRadio?.next()
        case .radioPrevious: installedRadio?.previous()
        default: break
        }
    }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        guard walkOrigin != nil else { super.pressesBegan(presses, with: event); return }
        for press in presses {
            guard let key = press.key?.keyCode.rawValue, heldKeys.insert(key).inserted else { continue }
            if let action = NativeGameBindings.keyAction(key, context: gameInputContext) { performFootAction(action) }
        }
        super.pressesBegan(presses.filter { $0.key == nil }, with: event)
    }

    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        for press in presses { if let key = press.key?.keyCode.rawValue { heldKeys.remove(key) } }
        super.pressesEnded(presses, with: event)
    }

    override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        for press in presses { if let key = press.key?.keyCode.rawValue { heldKeys.remove(key) } }
        super.pressesCancelled(presses, with: event)
    }

    @objc private func orbit(_ sender: UIPanGestureRecognizer) {
        guard sender.state == .changed else { return }
        let delta = sender.translation(in: canvas)
        sender.setTranslation(.zero, in: canvas)
        if walkOrigin != nil { world?.lookInstalledWalk(delta: delta); return }
        if showsRegion {
            world?.orbitInstalledSection(horizontal: Float(delta.x) * 0.009, vertical: Float(delta.y) * 0.009)
            return
        }
        guard scene != nil else { return }
        heading -= Float(delta.x) * 0.009
        elevation = min(1.4, max(-1.4, elevation + Float(delta.y) * 0.009))
        canvas.setNeedsDisplay()
    }

    @objc private func zoom(_ sender: UIPinchGestureRecognizer) {
        guard sender.state == .changed, walkOrigin == nil else { return }
        world?.zoomInstalledSection(by: Float(sender.scale))
        sender.scale = 1
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) { view.setNeedsDisplay() }

    func draw(in view: MTKView) {
        guard let scene, let pass = view.currentRenderPassDescriptor, let drawable = view.currentDrawable else { return }
        guard let buffer = scene.queue.makeCommandBuffer(), let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else {
            status.text = "Metal could not start a frame."
            return
        }
        let aspect = Float(drawable.texture.width) / Float(drawable.texture.height)
        let viewProjection = scene.camera(aspect: aspect, heading: heading, elevation: elevation)
        do {
            for index in scene.drawOrder {
                try scene.model.encode(drawIndex: index, encoder: encoder, pipelines: scene.pipelines,
                                       viewProjection: viewProjection, modelTransform: matrix_identity_float4x4)
            }
        } catch {
            encoder.endEncoding()
            status.text = Self.describe(error)
            return
        }
        encoder.endEncoding()
        if awaitingFrame {
            awaitingFrame = false
            buffer.addCompletedHandler { [weak self] command in
                let failure = command.error?.localizedDescription
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.scene === scene, self.job == nil else { return }
                    self.status.text = failure ?? scene.summary
                    if failure == nil { self.canvas.accessibilityLabel = scene.summary }
                }
            }
        }
        buffer.present(drawable)
        buffer.commit()
    }
}

private final class InstalledModelScene {
    let model: NativeRenderWareModel.Uploaded
    let pipelines: NativeRenderWareModel.Pipelines
    let queue: MTLCommandQueue
    let drawOrder: [Int]
    let summary: String
    private let center: SIMD3<Float>
    private let radius: Float

    convenience init(asset: NativeISOModelInstallation.Asset, device: MTLDevice) throws {
        let filename = URL(fileURLWithPath: asset.manifest.modelPath).lastPathComponent
        let dictionary = URL(fileURLWithPath: asset.manifest.texturePath).lastPathComponent
        try self.init(plan: asset.plan, name: "\(filename) · \(dictionary)", device: device)
    }

    init(plan: NativeRenderWareModel.Plan, name: String, device: MTLDevice) throws {
        guard !plan.textures.isEmpty, !plan.draws.isEmpty,
              !plan.diagnostics.contains(where: { if case .missingTexture = $0 { return true }; return false }) else {
            throw NativeRenderWareModel.Failure.malformed("the installed material has no matching texture")
        }
        guard let library = device.makeDefaultLibrary(), let commands = device.makeCommandQueue() else {
            throw NativeRenderWareModel.Failure.gpu("the app shader library or command queue is unavailable")
        }
        queue = commands
        pipelines = try .init(device: device, library: library, color: .bgra8Unorm)
        model = try .init(plan: plan, device: device)
        let bound = try NativeRenderWareModel.Bounds(plan: plan)
        center = bound.center
        radius = bound.radius
        var opaque: [Int] = [], blended: [Int] = []
        for (index, draw) in plan.draws.enumerated() {
            let geometry = plan.geometries[plan.instances[draw.instance].geometry]
            if geometry.materials[geometry.parts[draw.part].material].usesBlending { blended.append(index) }
            else { opaque.append(index) }
        }
        drawOrder = opaque + blended
        let textures = plan.textures.map(\.name).joined(separator: ", ")
        summary = "Rendered \(name) · \(textures)"
    }

    func camera(aspect: Float, heading: Float, elevation: Float) -> simd_float4x4 {
        let halfFov = Float.pi / 8
        let fit = atan(tan(halfFov) * min(1, aspect))
        let distance = radius * 1.05 / sin(fit)
        let direction = SIMD3(cos(heading) * cos(elevation), sin(heading) * cos(elevation), sin(elevation))
        let view = NativeWorldRenderer.lookAt(eye: center + direction * distance, target: center)
        return NativeWorldRenderer.perspective(aspect: aspect, verticalFov: 45,
                                               near: distance - radius * 1.1, far: distance + radius * 1.1) * view
    }
}
