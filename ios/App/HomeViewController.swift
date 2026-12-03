import UIKit
import Security
import GameController

final class HomeViewController: NativeDEPanelViewController, UITextFieldDelegate {
    private let serverPreferences: UserDefaults? = NativeResourceProfile.current.isolated
        ? UserDefaults(suiteName: "com.zema.zgtasa.discqa.discovery") : .standard
    private let address = UITextField()
    private let code = UITextField()
    private let status = UILabel()
    private let play = UIButton(type: .system)
    private let alternateHost = UIButton(type: .system)
    private let alternateLegacy = UIButton(type: .system)
    private var useISOForPrimary = false
    private var checking = false
    private var connection:NativeMenuProfileClient?
    private var active=false

    init() {super.init(title:"MULTIPLAYER")}
    required init?(coder:NSCoder) {fatalError("Programmatic menu")}

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        buildLayout()
        address.text = serverPreferences?.string(forKey: "serverAddress") ?? ""
        address.delegate = self
        code.delegate = self
        play.addTarget(self, action: #selector(connect), for: .touchUpInside)
    }

    private func buildLayout() {
        let scroll=NativeMenuScrollView()
        scroll.keyboardDismissMode = .interactive
        scroll.translatesAutoresizingMaskIntoConstraints=false;contentView.addSubview(scroll)
        let content=scroll.column;content.axis = .vertical;content.spacing=12
        content.addArrangedSubview(label("CONNECT TO YOUR SERVER. DISCORD SIGN IN IS OPTIONAL.",size:16,color:.white))
        configureField(address,placeholder:"192.168.1.10:8766",secure:false)
        address.keyboardType = .URL;address.textContentType = .URL
        configureField(code,placeholder:"Join code, if required",secure:true)
        address.accessibilityLabel="Server address";code.accessibilityLabel="Join code"
        let row=UIStackView();row.axis = .horizontal;row.spacing=12;row.distribution = .fill
        for (name,field) in [("SERVER ADDRESS",address),("JOIN CODE",code)] {
            let column=UIStackView(arrangedSubviews:[label(name,size:15,color:.white),field])
            column.axis = .vertical;column.spacing=6;row.addArrangedSubview(column)
            registerMenuControl(field,activate:{field.becomeFirstResponder()})
        }
        address.widthAnchor.constraint(equalTo:row.widthAnchor,multiplier:0.6,constant:-6).isActive=true
        content.addArrangedSubview(row)
        play.setTitle("PLAY ON THIS SERVER",for:.normal);play.setTitleColor(.black,for:.normal)
        play.titleLabel?.font=menuFont(size:27);play.backgroundColor = .white
        play.heightAnchor.constraint(greaterThanOrEqualToConstant:48).isActive=true
        registerMenuControl(play);content.addArrangedSubview(play)
        alternateHost.titleLabel?.font = bodyFont(size: 17)
        alternateHost.addTarget(self, action: #selector(connectAlternateHost), for: .touchUpInside)
        registerMenuControl(alternateHost); content.addArrangedSubview(alternateHost)
        let original=UIButton(type:.system)
        original.setTitle("JOIN ORIGINAL BROWSER WORLD",for:.normal);original.titleLabel?.font=bodyFont(size:17)
        original.addTarget(self,action:#selector(connectOriginalWorld),for:.touchUpInside)
        registerMenuControl(original);content.addArrangedSubview(original)
        let legacy=UIButton(type:.system);legacy.setTitle("JOIN SA-MP / OPEN.MP",for:.normal);legacy.titleLabel?.font=bodyFont(size:17)
        legacy.addTarget(self,action:#selector(connectLegacyWorld),for:.touchUpInside)
        registerMenuControl(legacy);content.addArrangedSubview(legacy)
        alternateLegacy.titleLabel?.font = bodyFont(size: 17)
        alternateLegacy.addTarget(self, action: #selector(connectAlternateLegacy), for: .touchUpInside)
        registerMenuControl(alternateLegacy); content.addArrangedSubview(alternateLegacy)
        status.text="ENTER THE ADDRESS SHOWN BY ZGTA:SA SHARE ON YOUR MAC."
        status.textColor=UIColor.white.withAlphaComponent(0.8);status.font=bodyFont(size:15);status.numberOfLines=0
        status.accessibilityTraits.insert(.updatesFrequently);content.addArrangedSubview(status)
        let preferredBottom=scroll.bottomAnchor.constraint(equalTo:contentView.bottomAnchor);preferredBottom.priority = .defaultHigh
        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo:contentView.leadingAnchor),scroll.trailingAnchor.constraint(equalTo:contentView.trailingAnchor),
            scroll.topAnchor.constraint(equalTo:contentView.topAnchor),preferredBottom,
            scroll.bottomAnchor.constraint(lessThanOrEqualTo:contentView.bottomAnchor),
            scroll.bottomAnchor.constraint(lessThanOrEqualTo:view.keyboardLayoutGuide.topAnchor)
        ])
    }

    private func label(_ text: String, size: CGFloat, color: UIColor, bold: Bool = false) -> UILabel {
        let result = UILabel()
        result.text = text
        result.textColor = color
        result.font = bodyFont(size:size)
        result.numberOfLines = 0
        return result
    }

    private func configureField(_ field: UITextField, placeholder: String, secure: Bool) {
        field.placeholder = placeholder
        field.attributedPlaceholder = NSAttributedString(string: placeholder,
            attributes: [.foregroundColor: UIColor.white.withAlphaComponent(0.5)])
        field.textColor = .white
        field.tintColor = .white
        field.backgroundColor = UIColor.white.withAlphaComponent(0.12)
        field.font = bodyFont(size:17)
        field.autocapitalizationType = .none
        field.autocorrectionType = .no
        field.smartDashesType = .no
        field.smartQuotesType = .no
        field.isSecureTextEntry = secure
        field.returnKeyType = .done
        field.heightAnchor.constraint(equalToConstant: 45).isActive = true
        field.leftView = UIView(frame: CGRect(x: 0, y: 0, width: 10, height: 45))
        field.leftViewMode = .always
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        textField.resignFirstResponder()
        if textField === address { code.becomeFirstResponder() }
        return true
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        active = true
        let store = NativeResourceStore.shared
        let resources = store.snapshot
        let receipt = store.root.appendingPathComponent(NativeISORegionInstallation.receiptName)
        let hasISO = FileManager.default.fileExists(atPath: receipt.path)
        useISOForPrimary = hasISO && !(resources.mode == .installed && resources.hasPlayableInstallation)
        let alternate = useISOForPrimary ? "GAME FILES SERVER" : "INSTALLED ISO"
        alternateHost.setTitle("PLAY USING " + alternate, for: .normal)
        alternateLegacy.setTitle("SA-MP / OPEN.MP · " + alternate, for: .normal)
        let showAlternate = hasISO && (!useISOForPrimary || resources.mode == .development)
        alternateHost.isHidden = !showAlternate
        alternateLegacy.isHidden = !showAlternate
    }
    override func viewWillDisappear(_ animated:Bool) {
        active=false;connection?.cancelPendingRequests();checking=false;play.isEnabled=true
        view.endEditing(true);super.viewWillDisappear(animated)
    }
    @objc private func connectLegacyWorld() { presentLegacyWorld(usingISO: useISOForPrimary) }
    @objc private func connectAlternateLegacy() { presentLegacyWorld(usingISO: !useISOForPrimary) }

    private func presentLegacyWorld(usingISO: Bool) {
        if !usingISO { presentLegacyAssetServerForm(); return }
        guard active, !checking, presentedViewController == nil else { return }
        let form = NativeSAMPConnectViewController(assets: .installedResources, joinCode: "", installed: true, isoSection: true)
        form.modalPresentationStyle = .fullScreen
        form.onISOConnection = { [weak self, weak form] client in
            guard let self, let form, self.presentedViewController === form else { return }
            form.dismiss(animated: false) { [weak self] in
                guard let self, self.active, self.presentedViewController == nil else { return }
                let session = NativeSAMPWorldConnection(client: client, requiresInstalledResources: true)
                let game = NativeGameViewController(server: .installedResources, legacy: session, installedWorld: .multiplayer)
                game.modalPresentationStyle = .fullScreen
                self.present(game, animated: !self.menuMotionReduced)
            }
        }
        present(form, animated: !menuMotionReduced)
    }
    private func presentLegacyAssetServerForm() {
        guard active,!checking,presentedViewController==nil else{return}
        guard requireInstalledResources() else{return}
        let installed = NativeResourceStore.shared.snapshot.mode == .installed
        guard let assets = installed ? ServerAddress.installedResources : ServerAddress(address.text ?? "") else {
            status.text = "ENTER YOUR MAC'S GAME FILES SERVER ABOVE FIRST."
            return
        }
        let form = NativeSAMPConnectViewController(assets: assets, joinCode: code.text ?? "", installed: installed)
        form.modalPresentationStyle = .fullScreen
        form.onConnection = { [weak self,weak form] connection in
            guard let self,let form,self.presentedViewController === form else{return}
            form.dismiss(animated:false){[weak self]in
                guard let self,self.active,self.presentedViewController==nil else{return}
                let game=NativeGameViewController(server:assets,legacy:connection);game.modalPresentationStyle = .fullScreen
                self.present(game,animated:!self.menuMotionReduced)
            }
        }
        present(form,animated:!menuMotionReduced)
    }
    @objc private func connectOriginalWorld() {
        guard active,!checking,presentedViewController==nil else{return}
        let store = NativeResourceStore.shared
        let resources = store.snapshot
        if resources.mode == .installed, resources.hasPlayableInstallation {
            presentOriginalWorld(assets: .installedResources)
            return
        }
        if FileManager.default.fileExists(atPath: store.root.appendingPathComponent(NativeISORegionInstallation.receiptName).path) {
            if resources.mode == .development, let origin = ServerAddress(address.text ?? ""), origin.url.host?.lowercased() != "play.samp.directory" {
                let choice = UIAlertController(title: "Game files", message: "Choose which streets to use for the original browser world.", preferredStyle: .alert)
                choice.addAction(UIAlertAction(title: "Installed original map", style: .default) { [weak self, weak choice] _ in
                    choice?.dismiss(animated: false) { self?.presentOriginalWorld(assets: .installedResources, installedWorld: .multiplayer) }
                })
                choice.addAction(UIAlertAction(title: "Game files server", style: .default) { [weak self, weak choice] _ in
                    choice?.dismiss(animated: false) { self?.connectOriginalDevelopmentFiles() }
                })
                choice.addAction(UIAlertAction(title: "Cancel", style: .cancel))
                present(choice, animated: !menuMotionReduced)
            } else {
                presentOriginalWorld(assets: .installedResources, installedWorld: .multiplayer)
            }
            return
        }
        connectOriginalDevelopmentFiles()
    }

    private func connectOriginalDevelopmentFiles() {
        guard requireInstalledResources() else{return}
        guard let assets=ServerAddress(address.text ?? ""),assets.url.host?.lowercased() != "play.samp.directory" else{
            status.text="ENTER YOUR MAC'S GAME FILES SERVER ABOVE. THE ORIGINAL WORLD USES ITS OWN SIGN IN.";return
        }
        checking=true;play.isEnabled=false;status.text="CONNECTING TO YOUR GAME FILES SERVER…"
        let client=NativeMenuProfileClient(server:assets);connection=client
        client.connect(joinCode:code.text ?? ""){[weak self,weak client]result in
            guard let self,self.active,self.connection === client,self.presentedViewController==nil else{return}
            self.checking=false;self.play.isEnabled=true
            switch result{case .failure(let error):self.status.text=error.message
            case .success:self.presentOriginalWorld(assets:assets)}
        }
    }
    private func presentOriginalWorld(assets: ServerAddress, installedWorld: NativeGameViewController.InstalledWorld? = nil) {
        let login=NativeOriginalWorldSignInController();login.modalPresentationStyle = .fullScreen
        login.onConnection = { [weak self,weak login] connection in
            guard let self,let login,self.presentedViewController === login else{return}
            let deviceKey="originalWorld.device"
            let device=NativeOriginalWorldSignInController.preferences?.string(forKey:deviceKey) ?? UUID().uuidString.replacingOccurrences(of:"-",with:"").lowercased()
            NativeOriginalWorldSignInController.preferences?.set(device,forKey:deviceKey)
            login.dismiss(animated:false){[weak self] in
                guard let self,self.active,self.presentedViewController==nil,let origin=ServerAddress("https://play.samp.directory")else{return}
                let game=NativeGameViewController(server:assets,networkServer:origin,networkSession:connection.session,
                    flavor:.originalWorld(build:connection.build,deviceID:device), installedWorld: installedWorld)
                game.modalPresentationStyle = .fullScreen;self.present(game,animated:!self.menuMotionReduced)
            }
        }
        present(login,animated:!menuMotionReduced)
    }
    @objc private func connect() { connectToHost(installedSection: useISOForPrimary) }
    @objc private func connectAlternateHost() { connectToHost(installedSection: !useISOForPrimary) }

    private func connectToHost(installedSection: Bool) {
        guard active,!checking else{return}
        guard installedSection || requireInstalledResources() else{return}
        guard let server=ServerAddress(address.text ?? "") else{
            status.text="ENTER A VALID SERVER ADDRESS.";status.textColor = .systemOrange;return
        }
        checking=true;play.isEnabled=false;status.text="CONNECTING…";status.textColor = .white
        view.endEditing(true)
        let isolatedSession = installedSection && NativeResourceProfile.current.isolated
            ? URLSession(configuration: .ephemeral) : nil
        let client=NativeMenuProfileClient(server:server, isolatedSession: isolatedSession);connection=client
        client.connect(joinCode:code.text ?? "") { [weak self,weak client] result in
            guard let self,self.active,self.connection === client,self.presentedViewController==nil else{return}
            self.checking=false;self.play.isEnabled=true
            switch result {
            case .failure(let error):self.status.text=error.message;self.status.textColor = .systemOrange
            case .success:
                self.serverPreferences?.set(server.url.absoluteString,forKey:"serverAddress")
                self.status.text="CONNECTED. LOADING NATIVE GAME…"
                let game = installedSection
                    ? NativeGameViewController(server: .installedResources, networkServer: server,
                                               networkSession: isolatedSession ?? .shared, installedWorld: .multiplayer)
                    : NativeGameViewController(server: server)
                game.modalPresentationStyle = .fullScreen
                NativeMenuKeyState.reset()
                self.present(game,animated:!self.menuMotionReduced)
            }
        }
    }

    private func requireInstalledResources()->Bool {
        let resources=NativeResourceStore.shared.snapshot
        guard resources.mode == .installed,!resources.hasPlayableInstallation else{return true}
        guard presentedViewController==nil else{return false}
        view.endEditing(true)
        let files=NativeGameFilesViewController(coordinator:.shared)
        files.modalPresentationStyle = .fullScreen
        present(files,animated:!menuMotionReduced)
        return false
    }

}

/// HTTP cookies are shared between ports and session cookies can disappear on
/// app restart. Keep each Mac server's anonymous player token in the Keychain.
/// An unsigned Simulator build uses app preferences when Keychain is unavailable.
enum LocalGuestSession {
    private static let service = "com.zema.zgtasa.localGuest"
    private static let cookieName = "zgta_local"

    private static func account(for server: ServerAddress) -> String {
        server.url.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }

    private static func fallbackKey(for server: ServerAddress) -> String {
        "localGuest.\(account(for: server))"
    }

    private static func valid(_ value: String) -> Bool {
        value.range(of: "^[0-9a-f]{32}$", options: .regularExpression) != nil
    }

    static func restore(for server: ServerAddress) {
        let storage = HTTPCookieStorage.shared
        for cookie in storage.cookies(for: server.url) ?? [] where cookie.name == cookieName {
            storage.deleteCookie(cookie)
        }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account(for: server),
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        let lookup = SecItemCopyMatching(query as CFDictionary, &item)
        let saved = lookup == errSecSuccess ? (item as? Data).flatMap {
            String(data: $0, encoding: .ascii)
        } : UserDefaults.standard.string(forKey: fallbackKey(for: server))
        guard let token = saved, valid(token),
              let host = server.url.host,
              let cookie = HTTPCookie(properties: [
                .name: cookieName, .value: token, .domain: host, .path: "/",
                .expires: Date().addingTimeInterval(365 * 24 * 60 * 60)
              ]) else { return }
        storage.setCookie(cookie)
    }

    static func remember(_ response: HTTPURLResponse, for server: ServerAddress) {
        guard let header = response.value(forHTTPHeaderField: "Set-Cookie"),
              let first = header.split(separator: ";", maxSplits: 1).first,
              first.hasPrefix("\(cookieName)="),
              let token = first.split(separator: "=", maxSplits: 1).last.map(String.init),
              valid(token) else { return }
        let key: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account(for: server)
        ]
        let data = Data(token.utf8)
        let updated = SecItemUpdate(key as CFDictionary,
                                    [kSecValueData as String: data] as CFDictionary)
        var saved = updated == errSecSuccess
        if updated == errSecItemNotFound {
            var entry = key
            entry[kSecValueData as String] = data
            entry[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            saved = SecItemAdd(entry as CFDictionary, nil) == errSecSuccess
        }
        if saved { UserDefaults.standard.removeObject(forKey: fallbackKey(for: server)) }
        else { UserDefaults.standard.set(token, forKey: fallbackKey(for: server)) }
    }
}


/// The viewport content has a required width independent of label/field
/// intrinsic sizes. Re-presenting after a fullscreen game/keyboard transition
/// therefore cannot solve the form as an arbitrarily narrow vertical column.
final class NativeMenuScrollView: UIScrollView {
    let column = UIStackView()
    private let viewportContent = UIView()
    private var columnWidth: NSLayoutConstraint!
    override init(frame: CGRect) {
        super.init(frame: frame)
        contentInsetAdjustmentBehavior = .never
        keyboardDismissMode = .interactive
        showsHorizontalScrollIndicator = false
        viewportContent.translatesAutoresizingMaskIntoConstraints = false
        column.translatesAutoresizingMaskIntoConstraints = false
        addSubview(viewportContent); viewportContent.addSubview(column)
        columnWidth = column.widthAnchor.constraint(equalToConstant: 940)
        NSLayoutConstraint.activate([
            viewportContent.leadingAnchor.constraint(equalTo: contentLayoutGuide.leadingAnchor),
            viewportContent.trailingAnchor.constraint(equalTo: contentLayoutGuide.trailingAnchor),
            viewportContent.topAnchor.constraint(equalTo: contentLayoutGuide.topAnchor),
            viewportContent.bottomAnchor.constraint(equalTo: contentLayoutGuide.bottomAnchor),
            viewportContent.widthAnchor.constraint(equalTo: frameLayoutGuide.widthAnchor),
            column.centerXAnchor.constraint(equalTo: viewportContent.centerXAnchor),
            column.topAnchor.constraint(equalTo: viewportContent.topAnchor, constant: 8),
            column.bottomAnchor.constraint(equalTo: viewportContent.bottomAnchor, constant: -8),
            columnWidth
        ])
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
    override func layoutSubviews() {
        if bounds.width > 24 {
            let width = min(940, bounds.width - 24)
            if abs(columnWidth.constant - width) > 0.25 { columnWidth.constant = width }
        }
        super.layoutSubviews()
    }
}
