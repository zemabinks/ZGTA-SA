import UIKit
import GameController

/// Compact native in-game menu. The multiplayer world keeps running while
/// the presenting controller suppresses gameplay input behind this overlay.
final class NativePausePanel: UIViewController {
    var cameraName: (() -> String)?
    var onCamera: (() -> Void)?
    var onJobs: (() -> Void)?
    var onMap: (() -> Void)?
    var onChat: (() -> Void)?
    var onContextAction: (() -> Void)?
    var onLights: (() -> Void)?
    var onGear: (() -> Void)?
    var onUnhitch: (() -> Void)?
    var onOptions: (() -> Void)?
    var onAnimations: (() -> Void)?
    var onRadio: (() -> Void)?
    var onFlightGear: (() -> Void)?
    var onLeave: (() -> Void)?
    var weatherName: (() -> String)?
    var onWeather: (() -> Void)?
    var driving = false
    var controlsHint:String?
    var escapeHandoff=NativeModalKeyHandoff()
    private var cameraButton: NativeHUDButton?
    private var weatherButton: NativeHUDButton?
    private var menuHandlers:[(GCControllerButtonInput,GCControllerButtonValueChangedHandler?)]=[]
    private var controllerObservers:[NSObjectProtocol]=[]
    private var menuButtons:[NativeHUDButton]=[]
    private var selectedButton=0
    override var canBecomeFirstResponder:Bool {true}
    override func viewDidAppear(_ animated:Bool) {
        super.viewDidAppear(animated);becomeFirstResponder()
        installMenuHandlers()
        controllerObservers=[.GCControllerDidConnect,.GCControllerDidDisconnect,UIApplication.didBecomeActiveNotification].map { name in
            NotificationCenter.default.addObserver(forName:name,object:nil,queue:.main) { [weak self] _ in self?.installMenuHandlers() }
        }
    }
    override func viewDidDisappear(_ animated:Bool) {
        super.viewDidDisappear(animated)
        restoreMenuHandlers()
        controllerObservers.forEach{NotificationCenter.default.removeObserver($0)};controllerObservers=[]
    }
    private func restoreMenuHandlers() {
        for (button,handler) in menuHandlers {button.pressedChangedHandler=handler};menuHandlers=[]
    }
    private func selectMenuButton(_ index:Int) {
        guard !menuButtons.isEmpty else{return}
        selectedButton=(index % menuButtons.count + menuButtons.count) % menuButtons.count
        for (i,button) in menuButtons.enumerated() {
            button.backgroundColor=UIColor.white.withAlphaComponent(i==selectedButton ? 0.3:0.09)
            if i==selectedButton {(button.superview?.superview as? UIScrollView)?.scrollRectToVisible(button.convert(button.bounds,to:button.superview?.superview),animated:false)}
        }
    }
    private func installMenuHandlers() {
        restoreMenuHandlers()
        guard let owner=NativePhysicalController.active(),let pad=owner.extendedGamepad else{return}
        func bind(_ button:GCControllerButtonInput,_ action:@escaping(NativePausePanel)->Void) {
            menuHandlers.append((button,button.pressedChangedHandler))
            var menuEdge=NativeReleaseEdge(pressed:button.isPressed)
            button.pressedChangedHandler = { [weak self] _,_,pressed in
                DispatchQueue.main.async {
                    guard let self,owner === NativePhysicalController.active(),self.view.window != nil,self.presentedViewController==nil,UIApplication.shared.applicationState == .active else{return}
                    if menuEdge.update(pressed:pressed) {action(self)}
                }
            }
        }
        bind(pad.buttonMenu,{$0.dismiss(animated:true)})
        bind(pad.buttonB,{$0.dismiss(animated:true)})
        bind(pad.dpad.up,{$0.selectMenuButton($0.selectedButton-1)})
        bind(pad.dpad.down,{$0.selectMenuButton($0.selectedButton+1)})
        bind(pad.buttonA,{panel in
            guard panel.menuButtons.indices.contains(panel.selectedButton) else{return}
            panel.menuButtons[panel.selectedButton].sendActions(for:.touchUpInside)
        })
        selectMenuButton(selectedButton)
    }
    override func pressesBegan(_ presses:Set<UIPress>,with event:UIPressesEvent?) {
        if presses.contains(where:{$0.key?.keyCode == .keyboardEscape}) {
            if escapeHandoff.press() {dismiss(animated:true)}
            return
        }
        super.pressesBegan(presses,with:event)
    }
    override func pressesEnded(_ presses:Set<UIPress>,with event:UIPressesEvent?) {
        if presses.contains(where:{$0.key?.keyCode == .keyboardEscape}) {escapeHandoff.release()}
        super.pressesEnded(presses,with:event)
    }
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor.black.withAlphaComponent(0.78)
        let stack = UIStackView();stack.axis = .vertical;stack.spacing = 8
        let scroll=UIScrollView();scroll.translatesAutoresizingMaskIntoConstraints=false;view.addSubview(scroll)
        stack.translatesAutoresizingMaskIntoConstraints = false;scroll.addSubview(stack)
        let preferred = scroll.widthAnchor.constraint(equalToConstant:520);preferred.priority = .defaultHigh
        let fittingHeight=scroll.heightAnchor.constraint(equalTo:stack.heightAnchor);fittingHeight.priority = .defaultHigh
        NSLayoutConstraint.activate([
            scroll.centerXAnchor.constraint(equalTo:view.safeAreaLayoutGuide.centerXAnchor),
            scroll.centerYAnchor.constraint(equalTo:view.safeAreaLayoutGuide.centerYAnchor),
            preferred,scroll.widthAnchor.constraint(lessThanOrEqualTo:view.safeAreaLayoutGuide.widthAnchor,multiplier:0.78),
            scroll.heightAnchor.constraint(lessThanOrEqualTo:view.safeAreaLayoutGuide.heightAnchor,constant:-24),fittingHeight,
            stack.leadingAnchor.constraint(equalTo:scroll.contentLayoutGuide.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo:scroll.contentLayoutGuide.trailingAnchor),
            stack.topAnchor.constraint(equalTo:scroll.contentLayoutGuide.topAnchor),
            stack.bottomAnchor.constraint(equalTo:scroll.contentLayoutGuide.bottomAnchor),
            stack.widthAnchor.constraint(equalTo:scroll.frameLayoutGuide.widthAnchor)
        ])
        let title = NativeHUDTextLabel();title.text = "ZGTA: SAN ANDREAS"
        title.menuFont = true;title.font = .systemFont(ofSize:26);title.textColor = .white;title.textAlignment = .center
        title.heightAnchor.constraint(equalToConstant:38).isActive = true;stack.addArrangedSubview(title)
        func button(_ name: String,_ action: @escaping () -> Void) -> NativeHUDButton {
            let result = NativeHUDButton(frame:.zero)
            result.setTitle(name,for:.normal);result.setTitleColor(.white,for:.normal)
            result.backgroundColor = UIColor.white.withAlphaComponent(0.09)
            result.layer.borderColor = UIColor.white.withAlphaComponent(0.25).cgColor;result.layer.borderWidth = 1
            result.heightAnchor.constraint(equalToConstant:38).isActive = true
            result.addAction(UIAction { _ in action() },for:.touchUpInside)
            menuButtons.append(result);stack.addArrangedSubview(result);return result
        }
        _ = button("RESUME") { [weak self] in self?.dismiss(animated:true) }
        if onJobs != nil { _ = button("JOBS / GARAGE") { [weak self] in self?.dismiss(animated:true,completion:self?.onJobs) } }
        if onMap != nil { _ = button("MAP") { [weak self] in self?.dismiss(animated:true,completion:self?.onMap) } }
        if onOptions != nil { _ = button("OPTIONS") { [weak self] in self?.dismiss(animated:true,completion:self?.onOptions) } }
        if onChat != nil { _ = button("CHAT") { [weak self] in self?.dismiss(animated:true,completion:self?.onChat) } }
        if onContextAction != nil { _ = button("NEARBY ACTION") { [weak self] in self?.dismiss(animated:true,completion:self?.onContextAction) } }
        if onLights != nil { _ = button("HEADLIGHTS") { [weak self] in self?.dismiss(animated:true,completion:self?.onLights) } }
        if onGear != nil { _ = button("LANDING GEAR") { [weak self] in self?.dismiss(animated:true,completion:self?.onGear) } }
        if onUnhitch != nil { _ = button("UNHITCH") { [weak self] in self?.dismiss(animated:true,completion:self?.onUnhitch) } }
        _ = button("PROJECT SOURCE · AGPL") {
            if let url = URL(string:"https://github.com/zemabinks/ZGTA-SA") {
                UIApplication.shared.open(url)
            }
        }
        cameraButton = button("CAMERA: \(cameraName?().uppercased() ?? "MIDDLE")") { [weak self] in
            guard let self else { return };self.onCamera?()
            self.cameraButton?.setTitle("CAMERA: \(self.cameraName?().uppercased() ?? "MIDDLE")",for:.normal)
        }
        if driving { _ = button("NEXT RADIO STATION") { [weak self] in self?.dismiss(animated:true,completion:self?.onRadio) } }
        else { _ = button("ANIMATIONS") { [weak self] in self?.dismiss(animated:true,completion:self?.onAnimations) } }
        if !driving, onFlightGear != nil {_ = button("FLIGHT EQUIPMENT") { [weak self] in self?.dismiss(animated:true,completion:self?.onFlightGear) }}
        if onWeather != nil {
            weatherButton = button("WEATHER: \(weatherName?().uppercased() ?? "SERVER")") { [weak self] in
                guard let self else { return };self.onWeather?()
                self.weatherButton?.setTitle("WEATHER: \(self.weatherName?().uppercased() ?? "SERVER")",for:.normal)
            }
        }
        _ = button("RETURN TO MAIN MENU") { [weak self] in self?.dismiss(animated:true,completion:self?.onLeave) }
        let hint = NativeHUDTextLabel();hint.text = controlsHint ?? NativeGameBindings.legend(.init(mode:driving ? .vehicle("car"):.foot))
        hint.numberOfLines=0
        hint.font = .systemFont(ofSize:13);hint.textColor = .white;hint.textAlignment = .center
        hint.heightAnchor.constraint(greaterThanOrEqualToConstant:60).isActive = true;stack.addArrangedSubview(hint)
    }
}
