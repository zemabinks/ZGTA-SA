import UIKit
import UniformTypeIdentifiers

/// Independently written SA file management. Only completed resource-store
/// verification enables installed mode; ISO inspection is never installation.
final class NativeGameFilesViewController:NativeDEPanelViewController,UIDocumentPickerDelegate,UITextFieldDelegate {
    private let coordinator:NativeGameFilesCoordinator
    private let column=UIStackView(),statusTitle=UILabel(),statusDetail=UILabel(),issues=UILabel()
    private let progressTitle=UILabel(),progressDetail=UILabel(),result=UILabel(),inspection=UILabel()
    private let rawDetail=UILabel()
    private let progress=UIProgressView(progressViewStyle:.default),spinner=UIActivityIndicatorView(style:.medium)
    private let origin=UITextField(),progressPanel=UIStackView()
    private var sourceButtons:[UIButton]=[],observer:UUID?
    private var developmentButton:UIButton!,installedButton:UIButton!,verifyButton:UIButton!,cancelButton:UIButton!,verifyRawButton:UIButton!,checkNavigationButton:UIButton!
    private var installDiscButton: UIButton!
    private var playDiscButton: UIButton!
    private var finishUpdateButton: UIButton!
    private var finishRoomUpdateButton: UIButton!
    private var finishRadioButton: UIButton!
    private var updateEngineSoundsButton: UIButton!
    private var updateCharactersButton: UIButton!
    private var updateWeatherButton: UIButton!
    private var saveSourceButton:UIButton!
    private let originalSourceDetail=UILabel()
    private var hasRetainedSource=false
    private var sampRetailTexturesButton: UIButton!
    private var active=false,originInitialized=false,pickerKind:PickerKind?
    private enum PickerKind: String {case preparedFolder,iso,extractISO,radioISO,sampFolder,sampRetailISO}
    private weak var pendingPicker: UIDocumentPickerViewController?

    init(coordinator:NativeGameFilesCoordinator = .shared){self.coordinator=coordinator;super.init(title:"GAME FILES")}
    required init?(coder:NSCoder){fatalError("Programmatic menu")}
    deinit {if let observer{coordinator.removeObserver(observer)}}
    override func viewDidLoad(){
        super.viewDidLoad()
        view.accessibilityIdentifier = "gamefiles.screen"
        let scroll=UIScrollView();scroll.keyboardDismissMode = .interactive;scroll.alwaysBounceVertical=true
        scroll.accessibilityIdentifier = "gamefiles.controls"
        scroll.translatesAutoresizingMaskIntoConstraints=false;contentView.addSubview(scroll)
        column.axis = .vertical;column.spacing=14;column.translatesAutoresizingMaskIntoConstraints=false;scroll.addSubview(column)
        let preferredBottom=scroll.bottomAnchor.constraint(equalTo:contentView.bottomAnchor);preferredBottom.priority = .defaultHigh
        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo:contentView.leadingAnchor),scroll.trailingAnchor.constraint(equalTo:contentView.trailingAnchor),
            scroll.topAnchor.constraint(equalTo:contentView.topAnchor),preferredBottom,
            scroll.bottomAnchor.constraint(lessThanOrEqualTo:contentView.bottomAnchor),scroll.bottomAnchor.constraint(lessThanOrEqualTo:view.keyboardLayoutGuide.topAnchor),
            scroll.contentLayoutGuide.widthAnchor.constraint(equalTo:scroll.frameLayoutGuide.widthAnchor),
            column.centerXAnchor.constraint(equalTo:scroll.frameLayoutGuide.centerXAnchor),
            column.leadingAnchor.constraint(greaterThanOrEqualTo:scroll.contentLayoutGuide.leadingAnchor,constant:8),
            column.trailingAnchor.constraint(lessThanOrEqualTo:scroll.contentLayoutGuide.trailingAnchor,constant:-8),
            column.widthAnchor.constraint(lessThanOrEqualToConstant:800),
            column.topAnchor.constraint(equalTo:scroll.contentLayoutGuide.topAnchor,constant:6),
            column.bottomAnchor.constraint(equalTo:scroll.contentLayoutGuide.bottomAnchor,constant:-24)])
        let wide=column.widthAnchor.constraint(equalTo:scroll.frameLayoutGuide.widthAnchor,constant:-16);wide.priority = .defaultHigh;wide.isActive=true
        statusTitle.font=menuFont(size:26);statusTitle.textColor = .white;statusTitle.numberOfLines=0
        statusTitle.accessibilityIdentifier="gamefiles.status"
        configure(statusDetail);configure(issues);issues.textColor=UIColor(red:1,green:0.78,blue:0.36,alpha:1)
        installDiscButton = menuButton("IMPORT ORIGINAL ISO") { [weak self] in
            self?.openInstalledGame(selectDisc: true)
        }
        installDiscButton.accessibilityIdentifier = "gamefiles.importOriginalDisc"
        sourceButtons.append(installDiscButton)
        playDiscButton = menuButton("PLAY OFFLINE") { [weak self] in self?.openInstalledGame() }
        playDiscButton.accessibilityIdentifier = "gamefiles.playOriginalDisc"
        playDiscButton.isHidden = true
        sourceButtons.append(playDiscButton)
        finishUpdateButton = menuButton("FINISH OFFLINE UPDATE") { [weak self] in self?.openInstalledGame(finishUpdate: true) }
        finishUpdateButton.accessibilityIdentifier = "gamefiles.finishOriginalUpdate"
        finishUpdateButton.isHidden = true
        sourceButtons.append(finishUpdateButton)
        finishRoomUpdateButton = menuButton("FINISH ROOM UPDATE") { [weak self] in self?.openInstalledGame(finishRooms: true) }
        finishRoomUpdateButton.accessibilityIdentifier = "gamefiles.finishRoomUpdate"
        finishRoomUpdateButton.isHidden = true
        sourceButtons.append(finishRoomUpdateButton)
        updateCharactersButton = menuButton("UPDATE ORIGINAL GAMEPLAY FILES") { [weak self] in self?.openInstalledGame(updateCharacters: true) }
        updateCharactersButton.accessibilityIdentifier = "gamefiles.updateOriginalCharacters"
        updateCharactersButton.isHidden = true
        sourceButtons.append(updateCharactersButton)
        updateEngineSoundsButton = menuButton("UPDATE ORIGINAL SOUNDS") { [weak self] in self?.openInstalledGame(updateSounds:true) }
        updateEngineSoundsButton.accessibilityIdentifier = "gamefiles.updateOriginalEngineSounds"
        updateEngineSoundsButton.isHidden = true
        sourceButtons.append(updateEngineSoundsButton)
        updateWeatherButton = menuButton("UPDATE ORIGINAL WEATHER") { [weak self] in self?.openInstalledGame(updateWeather:true) }
        updateWeatherButton.accessibilityIdentifier = "gamefiles.updateOriginalWeather"
        updateWeatherButton.isHidden = true
        sourceButtons.append(updateWeatherButton)
        saveSourceButton=menuButton("SAVE ORIGINAL SOURCE") { [weak self] in self?.openInstalledGame(saveSource:true) }
        saveSourceButton.accessibilityIdentifier="gamefiles.saveOriginalSource"
        saveSourceButton.isHidden=true
        sourceButtons.append(saveSourceButton)
        configure(originalSourceDetail)
        originalSourceDetail.accessibilityIdentifier="gamefiles.originalSourceStatus"
        let model=menuButton("MODEL DIAGNOSTICS"){[weak self] in
            guard let self,self.active,!self.coordinator.state.busy,self.presentedViewController==nil else{return}
            let screen=NativeISOModelViewController()
            screen.modalPresentationStyle = .fullScreen
            self.present(screen,animated:!self.menuMotionReduced)
        }
        model.accessibilityIdentifier="gamefiles.installISOModel";sourceButtons.append(model)
        let region=menuButton("WORLD DIAGNOSTICS"){[weak self] in
            guard let self,self.active,!self.coordinator.state.busy,self.presentedViewController==nil else{return}
            let screen=NativeISOModelViewController(showsRegion:true)
            screen.onExploreInstalledWorld = { [weak self, weak screen] in
                guard let self, let screen, self.presentedViewController === screen else { return }
                screen.dismiss(animated: false) { [weak self] in
                    guard let self, self.active, self.presentedViewController == nil else { return }
                    let game = NativeGameViewController(server: .installedResources, installedWorld: .offline)
                    game.modalPresentationStyle = .fullScreen
                    self.present(game, animated: !self.menuMotionReduced)
                }
            }
            screen.modalPresentationStyle = .fullScreen
            self.present(screen,animated:!self.menuMotionReduced)
        }
        region.accessibilityIdentifier="gamefiles.installISORegion";sourceButtons.append(region)
        let radio = menuButton("REPAIR VEHICLE RADIO") { [weak self] in self?.choose(.radioISO) }
        radio.accessibilityIdentifier = "gamefiles.installRadio"
        finishRadioButton = menuButton("FINISH VEHICLE RADIO") { [weak self] in self?.coordinator.finishVehicleRadio() }
        finishRadioButton.accessibilityIdentifier = "gamefiles.finishRadio"
        finishRadioButton.isHidden = true
        sourceButtons += [radio, finishRadioButton]
        column.addArrangedSubview(panel("INSTALL FROM ORIGINAL ISO", [
            playDiscButton, finishUpdateButton, finishRoomUpdateButton, installDiscButton, saveSourceButton, originalSourceDetail, updateCharactersButton, updateEngineSoundsButton, updateWeatherButton,
            note("Choose your original San Andreas PC disc image in Files. The playable installation stays on this iPhone."), finishRadioButton, radio
        ]))
        let samp = menuButton("IMPORT SA-MP ADD-ON") { [weak self] in self?.choose(.sampFolder) }
        samp.accessibilityIdentifier = "gamefiles.importSAMPAddOn"
        sampRetailTexturesButton = menuButton("ADD SA-MP RETAIL TEXTURES FROM ISO") { [weak self] in self?.choose(.sampRetailISO) }
        sampRetailTexturesButton.accessibilityIdentifier = "gamefiles.importSAMPRetailTextures"
        sourceButtons += [samp, sampRetailTexturesButton]
        column.addArrangedSubview(panel("SA-MP RESOURCES", [
            note("Choose the folder containing SAMP.ide, SAMP.img and SAMPCOL.img. Add retail textures from your original ISO for objects that need them."),
            samp, sampRetailTexturesButton
        ]))
        column.addArrangedSubview(panel("PREPARED RESOURCE STATUS",[statusTitle,statusDetail,issues]))

        developmentButton=menuButton("USE DEVELOPMENT RESOURCES"){[weak self] in self?.coordinator.setMode(.development)}
        installedButton=menuButton("USE INSTALLED RESOURCES"){[weak self] in self?.coordinator.setMode(.installed)}
        sourceButtons += [developmentButton,installedButton]
        column.addArrangedSubview(panel("ACTIVE SOURCE",[note("Development uses your prepared Mac resources and reusable cache. Installed mode uses a verified local installation; multiplayer still needs a reachable game server."),developmentButton,installedButton]))

        let importButton=menuButton("IMPORT / REPAIR PREPARED FOLDER"){[weak self] in self?.choose(.preparedFolder)}
        importButton.accessibilityIdentifier="gamefiles.import"
        verifyButton=menuButton("VERIFY INSTALLED FILES"){[weak self] in self?.coordinator.verifyInstalled()}
        sourceButtons += [importButton,verifyButton]
        column.addArrangedSubview(panel("LOCAL INSTALLATION",[
            note("Choose a prepared ZGTA:SA folder containing zgta-resources.json and its blobs folder. Only matching, verified resources are activated. Reimporting reuses verified content and repairs missing files."),importButton,verifyButton]))

        origin.placeholder="http://192.168.1.10:8766";origin.font=bodyFont(size:17);origin.textColor = .white;origin.tintColor = .white
        origin.backgroundColor=UIColor.white.withAlphaComponent(0.12);origin.keyboardType = .URL;origin.textContentType = .URL
        origin.autocapitalizationType = .none;origin.autocorrectionType = .no;origin.smartDashesType = .no;origin.smartQuotesType = .no
        origin.returnKeyType = .done;origin.delegate=self;origin.heightAnchor.constraint(greaterThanOrEqualToConstant:46).isActive=true
        origin.accessibilityLabel="Mac resource server origin"
        let inset=UIView(frame:CGRect(x:0,y:0,width:10,height:46));origin.leftView=inset;origin.leftViewMode = .always
        registerMenuControl(origin,activate:{[weak self] in self?.origin.becomeFirstResponder()})
        let cacheButton=menuButton("CACHE / REPAIR FROM MAC"){[weak self] in guard let self else{return};self.view.endEditing(true);self.coordinator.cacheDevelopment(self.origin.text ?? "")}
        cacheButton.accessibilityIdentifier="gamefiles.cache";sourceButtons.append(cacheButton)
        column.addArrangedSubview(panel("DEVELOPMENT RESOURCES",[
            note("Reuse the prepared resource package exposed by your Mac. Only missing or changed verified content is transferred. Cached files survive normal app updates; deleting or resetting the app removes its private cache."),origin,cacheButton]))

        let inspect=menuButton("INSPECT ORIGINAL ISO"){[weak self] in self?.choose(.iso)}
        inspect.accessibilityIdentifier="gamefiles.inspectISO";sourceButtons.append(inspect)
        let extract=menuButton("EXTRACT RAW RESOURCES FROM ISO"){[weak self] in self?.choose(.extractISO)}
        extract.accessibilityIdentifier="gamefiles.extractRawISO";sourceButtons.append(extract)
        verifyRawButton=menuButton("VERIFY SAVED RAW RESOURCES"){[weak self] in self?.coordinator.verifyRawResources()}
        verifyRawButton.accessibilityIdentifier="gamefiles.verifyRaw";sourceButtons.append(verifyRawButton)
        checkNavigationButton=menuButton("CHECK ORIGINAL NAVIGATION"){[weak self] in self?.coordinator.validateOriginalNavigation()}
        checkNavigationButton.accessibilityIdentifier="gamefiles.checkNavigation";sourceButtons.append(checkNavigationButton)
        configure(rawDetail);rawDetail.accessibilityIdentifier="gamefiles.rawStatus"
        configure(inspection);inspection.isHidden=true
        column.addArrangedSubview(panel("ORIGINAL GAME SOURCE",[
            note("Inspect original game files and verify local resources."),model,region,extract,verifyRawButton,checkNavigationButton,rawDetail,inspect,inspection]))

        let texture = menuButton("IMPORT ISO TEXTURE"){[weak self] in
            guard let self, self.active, !self.coordinator.state.busy, self.presentedViewController == nil else { return }
            let preview = NativeISOTextureViewController()
            preview.modalPresentationStyle = .formSheet
            self.present(preview, animated: !self.menuMotionReduced)
        }
        texture.accessibilityIdentifier = "gamefiles.importISOTexture"
        sourceButtons.append(texture)
        column.addArrangedSubview(texture)

        progressPanel.axis = .vertical;progressPanel.spacing=8
        progressTitle.font=menuFont(size:23);progressTitle.textColor = .white;progressTitle.numberOfLines=0
        configure(progressDetail);progressDetail.font = .monospacedDigitSystemFont(ofSize:13,weight:.regular)
        progressDetail.accessibilityTraits.insert(.updatesFrequently)
        progress.progressTintColor=UIColor(red:1,green:0.84,blue:0.22,alpha:1)
        spinner.color = .white;spinner.hidesWhenStopped=true
        let heading=UIStackView(arrangedSubviews:[spinner,progressTitle]);heading.spacing=10;heading.alignment = .center
        cancelButton=menuButton("CANCEL CURRENT OPERATION"){[weak self] in self?.coordinator.cancel()}
        cancelButton.accessibilityIdentifier="gamefiles.cancel"
        progressPanel.addArrangedSubview(heading);progressPanel.addArrangedSubview(progress)
        progressPanel.addArrangedSubview(progressDetail);progressPanel.addArrangedSubview(cancelButton)
        column.addArrangedSubview(progressPanel)
        configure(result);result.accessibilityIdentifier="gamefiles.result";result.accessibilityTraits.insert(.updatesFrequently);column.addArrangedSubview(result)
        column.addArrangedSubview(note("You may leave this screen while an operation runs. Return here for progress. Resources, source files and multiplayer account settings are kept separate."))
    }
    override func viewWillAppear(_ animated:Bool){
        super.viewWillAppear(animated);active=true
        updateCharactersButton.isHidden = true
        updateEngineSoundsButton.isHidden = true
        updateWeatherButton.isHidden = true
        finishRoomUpdateButton.isHidden = true
        let root = NativeResourceStore.shared.root
        DispatchQueue.global(qos: .utility).async {
            let pendingStockObjects = (try? NativeSAMPInstalledAddOn.RetailStock().requestedIDs())?.isEmpty == false
            let available = pendingStockObjects || NativeISOGeographicSection.hasOlderInstalledCharacterCatalog(in: root)
            let sounds = NativeISOGeographicSection.hasOlderInstalledEngineSounds(in: root)
            let rooms = NativeISOGeographicSection.hasStagedRoomUpdates(in: root)
            let weather = NativeISOGeographicSection.hasOlderInstalledWeather(in:root)
            let source:NativeOriginalSourceStore.Retained? = {
                let store=NativeOriginalSourceStore(root:NativeResourceProfile.current.root(.originalSources))
                if let id=try? NativeISOGeographicSection.installedOriginalSourceID(in:root) {
                    return try? store.retained(sourceID:id)
                }
                return nil
            }()
            DispatchQueue.main.async { [weak self] in
                guard let self, self.active else { return }
                self.updateCharactersButton.isHidden = !available
                self.updateEngineSoundsButton.isHidden = !sounds
                self.updateWeatherButton.isHidden = !weather
                self.finishRoomUpdateButton.isHidden = !rooms
                self.hasRetainedSource=source != nil
                let worldExists=FileManager.default.fileExists(atPath:root.appendingPathComponent(NativeISORegionInstallation.receiptName).path)
                self.saveSourceButton.isHidden = !worldExists || self.hasRetainedSource
                self.originalSourceDetail.text=source.map{"ORIGINAL SOURCE SAVED · \(ByteCountFormatter.string(fromByteCount:$0.bytes,countStyle:.file))\nFuture resource updates use this local image. No computer or ISO reselection is needed."}
                    ?? "Save your original ISO once for future local resource updates. This keeps one complete source image on this device without rebuilding your installed world."
            }
        }
        if observer==nil {observer=coordinator.observe{[weak self] state in self?.render(state)}}
    }
    override func viewWillDisappear(_ animated:Bool){
        active=false;view.endEditing(true)
        if let observer{coordinator.removeObserver(observer);self.observer=nil}
        super.viewWillDisappear(animated)
    }
    func textFieldShouldReturn(_ textField:UITextField)->Bool{textField.resignFirstResponder();return true}
    private func configure(_ label:UILabel){label.font=bodyFont(size:15);label.textColor=UIColor.white.withAlphaComponent(0.88);label.numberOfLines=0}
    private func note(_ text:String)->UILabel{let label=UILabel();configure(label);label.text=text;return label}
    private func panel(_ title:String,_ items:[UIView])->UIView{
        let label=UILabel();label.text=title;label.font=menuFont(size:24);label.textColor=UIColor(red:1,green:0.84,blue:0.22,alpha:1);label.numberOfLines=0
        let inside=UIStackView(arrangedSubviews:[label]+items);inside.axis = .vertical;inside.spacing=8;inside.translatesAutoresizingMaskIntoConstraints=false
        let box=UIView();box.backgroundColor=UIColor.black.withAlphaComponent(0.4);box.layer.cornerRadius=12;box.addSubview(inside)
        NSLayoutConstraint.activate([inside.leadingAnchor.constraint(equalTo:box.leadingAnchor,constant:14),inside.trailingAnchor.constraint(equalTo:box.trailingAnchor,constant:-14),inside.topAnchor.constraint(equalTo:box.topAnchor,constant:12),inside.bottomAnchor.constraint(equalTo:box.bottomAnchor,constant:-12)])
        return box
    }
    private func render(_ state:NativeGameFilesCoordinator.State){
        guard isViewLoaded else{return};let resources=state.resources
        if !originInitialized {origin.text=state.suggestedOrigin;originInitialized=true}
        let bytes:(Int64)->String={ByteCountFormatter.string(fromByteCount:max(0,$0),countStyle:.file)}
        statusTitle.text=resources.mode == .installed ? (resources.hasPlayableInstallation ? "PREPARED FOLDER VERIFIED":"PREPARED FOLDER REQUIRED") : "DEVELOPMENT RESOURCES"
        let installation=resources.installedContentID.map{"Installed identity: \($0)"} ?? "Import a prepared resource folder to use this mode."
        statusDetail.text="\(installation)\nInstalled: \(resources.installedFiles) files · \(bytes(resources.installedBytes))\nReusable cache: \(resources.cachedFiles) files · \(bytes(resources.cachedBytes))" + (resources.developmentOrigin.map{"\nMac resource origin: \($0)"} ?? "")
        issues.text=resources.issues.prefix(12).joined(separator:"\n") + (resources.issues.count>12 ? "\nAnd \(resources.issues.count-12) more issues.":"")
        issues.isHidden=resources.issues.isEmpty
        let root = NativeResourceStore.shared.root
        let world = root.appendingPathComponent(NativeISORegionInstallation.receiptName)
        let installedWorld = FileManager.default.fileExists(atPath: world.path)
        let pending = state.busy ? .none : NativeISOGeographicSection.pendingInstallation(in: root)
        let resumableWorld = !installedWorld && pending == .readyToPublish
        installDiscButton.setTitle(pending == .needsOriginalDisc ? "RESUME WITH ORIGINAL ISO" : "IMPORT ORIGINAL ISO", for: .normal)
        playDiscButton.setTitle(resumableWorld ? "RESUME INSTALLATION" : "PLAY OFFLINE", for: .normal)
        playDiscButton.isHidden = !installedWorld && !resumableWorld
        saveSourceButton.isHidden = !installedWorld || hasRetainedSource
        finishUpdateButton.isHidden = !installedWorld || pending != .readyToPublish
        finishRadioButton.isHidden = !coordinator.canFinishVehicleRadio
        for button in sourceButtons {button.isEnabled = !state.busy}
        sampRetailTexturesButton.isHidden = !NativeSAMPInstalledAddOn.hasSavedAddOn
        installedButton.isEnabled = !state.busy && resources.hasPlayableInstallation
        verifyButton.isEnabled = !state.busy && resources.installedContentID != nil
        verifyRawButton.isEnabled = !state.busy && state.raw.sourceID != nil
        checkNavigationButton.isEnabled = !state.busy && state.raw.sourceID != nil
        if let source=state.raw.sourceID {
            rawDetail.text="SAVED RAW RESOURCES · \(state.raw.files) files · \(bytes(state.raw.bytes))\n\(state.raw.sourceName ?? "Original ISO")\nSource identity: \(source)\n\(state.raw.verified ? "Raw file checks completed.":"Retained across restarts; verify to recheck raw file contents.") Supported radio packs are checked again when used. Other raw resources still require native conversion."
        }else{rawDetail.text="No saved raw resource set. Prepared native installations and raw ISO extraction are separate."}
        if !state.raw.issues.isEmpty{rawDetail.text=(rawDetail.text ?? "")+"\n"+state.raw.issues.prefix(6).joined(separator:"\n")}
        if state.radio.sourceID != nil {
            rawDetail.text=(rawDetail.text ?? "")+"\nVehicle radio · \(state.radio.files) files · \(bytes(state.radio.bytes))"
        }
        if !state.radio.issues.isEmpty { rawDetail.text=(rawDetail.text ?? "")+"\n"+state.radio.issues.prefix(3).joined(separator:"\n") }
        origin.isEnabled = !state.busy
        developmentButton.accessibilityValue=resources.mode == .development ? "Selected":""
        installedButton.accessibilityValue=resources.mode == .installed ? "Selected":""
        progressPanel.isHidden = !state.busy
        if let activity=state.activity {
            progressTitle.text=activity.cancelling ? "CANCELLING…":activity.kind.rawValue.uppercased()
            cancelButton.isEnabled = !activity.cancelling
            if let value=activity.progress {
                let fraction=value.totalBytes>0 ? Double(value.completedBytes)/Double(value.totalBytes):value.totalFiles>0 ? Double(value.completedFiles)/Double(value.totalFiles):0
                progress.progress=Float(min(1,max(0,fraction.isFinite ? fraction:0)))
                progressDetail.text="\(value.phase) · \(value.completedFiles) / \(value.totalFiles) files\n\(bytes(value.completedBytes)) / \(bytes(value.totalBytes))" + (value.currentPath.map{"\n\($0)"} ?? "")
                progress.isHidden=false;spinner.stopAnimating()
            }else{progress.isHidden=true;progressDetail.text=activity.kind == .inspecting ? "Reading bounded disc metadata. Original game bytes remain unchanged.":"Preparing verification…";spinner.startAnimating()}
        }else{spinner.stopAnimating()}
        result.text=state.message;result.isHidden=state.message==nil
        result.textColor=state.failed ? UIColor(red:1,green:0.65,blue:0.55,alpha:1):.white
        inspection.text=state.inspection?.detail;inspection.isHidden=state.inspection==nil
    }
    private func openInstalledGame(selectDisc: Bool = false, updateCharacters: Bool = false,
                                   updateSounds: Bool = false, updateWeather: Bool = false, finishUpdate: Bool = false, finishRooms: Bool = false,saveSource:Bool=false) {
        guard active, !coordinator.state.busy, presentedViewController == nil else { return }
        let game = NativeGameViewController(server: .installedResources, installedWorld: .offline,
                                            selectDiscOnOpen: selectDisc, updateCharactersFromDisc: updateCharacters,
                                            updateEngineSoundsFromDisc: updateSounds, updateWeatherFromDisc:updateWeather, finishStagedUpdate: finishUpdate,
                                            finishStagedRoomUpdate: finishRooms,saveOriginalSourceFromDisc:saveSource)
        game.modalPresentationStyle = .fullScreen
        present(game, animated: !menuMotionReduced)
    }
    private func choose(_ kind:PickerKind){
        guard active,!coordinator.state.busy,presentedViewController==nil else{return}
        pickerKind=kind
        let types:[UTType]=kind == .preparedFolder || kind == .sampFolder ? [.folder]:[UTType(filenameExtension:"iso") ?? .data]
        let picker=UIDocumentPickerViewController(forOpeningContentTypes:types,asCopy:false)
        picker.view.accessibilityIdentifier = "gamefiles.picker." + kind.rawValue
        pendingPicker = picker
        picker.delegate=self;picker.allowsMultipleSelection=false
        present(picker,animated:!menuMotionReduced)
    }
    func documentPickerWasCancelled(_ controller:UIDocumentPickerViewController){
        guard pendingPicker === controller else { return }
        pendingPicker=nil;pickerKind=nil
    }
    func documentPicker(_ controller:UIDocumentPickerViewController,didPickDocumentsAt urls:[URL]){
        guard pendingPicker === controller, let kind=pickerKind else{return}
        pendingPicker=nil;pickerKind=nil
        guard let source=urls.first,!coordinator.state.busy else{return}
        // The shared coordinator, rather than this temporary picker/screen,
        // retains security-scoped access for the complete asynchronous job.
        switch kind {
        case .preparedFolder:coordinator.importPreparedFolder(source)
        case .iso:coordinator.inspectISO(source)
        case .extractISO:coordinator.extractRawISO(source)
        case .radioISO:coordinator.extractRawISO(source, radioOnly:true)
        case .sampFolder:coordinator.importSAMPAddOn(source)
        case .sampRetailISO:coordinator.importSAMPRetailTextures(source)
        }
    }
}
