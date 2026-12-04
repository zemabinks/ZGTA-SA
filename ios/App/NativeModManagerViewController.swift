// SPDX-License-Identifier: AGPL-3.0-only
import UIKit
import UniformTypeIdentifiers

final class NativeModManagerViewController: UITableViewController, UIDocumentPickerDelegate {
    private static let worker = DispatchQueue(label: "org.zgtasa.personal-model-mods", qos: .userInitiated)
    private static let library = NativePersonalModLibrary(root: NativeResourceProfile.current.root(.personalMods))
    private let packageID: UUID?
    private var packages: [NativePersonalModLibrary.Package] = []
    private var offline = NativePersonalModLibrary.OfflineProfile()
    private var conflicts: Set<String> = []
    private var package: NativePersonalModLibrary.Package? { packages.first { $0.id == packageID } }
    private var operation: NativeISOExtraction.Cancellation?
    private var busy = true

    init(packageID: UUID? = nil) {
        self.packageID = packageID
        super.init(style: .insetGrouped)
    }
    required init?(coder: NSCoder) { fatalError("Programmatic mod library") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = packageID == nil ? "Mod Library" : "Models"
        view.accessibilityIdentifier = "modLibrary.screen"
        if packageID == nil {
            navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem: .done, primaryAction: UIAction { [weak self] _ in
                self?.dismiss(animated: true)
            })
        }
        reloadLibrary()
    }

    private func reloadLibrary() {
        setBusy(true)
        Self.worker.async { [weak self] in
            let result = Result { try Self.library.overview() }
            DispatchQueue.main.async {
                guard let self, self.operation == nil else { return }
                self.setBusy(false)
                self.apply(result)
            }
        }
    }

    private func setBusy(_ value: Bool) {
        busy = value
        navigationItem.leftBarButtonItem?.isEnabled = !value
        navigationItem.hidesBackButton = value && packageID != nil
        navigationController?.interactivePopGestureRecognizer?.isEnabled = !value
        navigationItem.rightBarButtonItem = nil
        if let operation {
            navigationItem.rightBarButtonItem = UIBarButtonItem(systemItem: .cancel, primaryAction: UIAction { [weak self] _ in
                operation.cancel()
                self?.navigationItem.prompt = "Cancelling import…"
                self?.navigationItem.rightBarButtonItem?.isEnabled = false
            })
        } else if !value {
            let item = UIBarButtonItem(title: packageID == nil ? "Import ZIP" : "Replace ZIP", primaryAction: UIAction { [weak self] _ in
                self?.chooseArchive()
            })
            item.accessibilityIdentifier = "modLibrary.import"
            item.isEnabled = packageID == nil || package != nil
            navigationItem.rightBarButtonItem = item
        }
        tableView.allowsSelection = !value
        tableView.reloadData()
    }

    private func chooseArchive() {
        guard !busy, presentedViewController == nil else { return }
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.zip], asCopy: false)
        picker.allowsMultipleSelection = false
        picker.delegate = self
        present(picker, animated: true)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard !busy, let source = urls.first else { return }
        let job = NativeISOExtraction.Cancellation()
        operation = job
        setBusy(true)
        navigationItem.prompt = "Reading ZIP…"
        Self.worker.async { [weak self, packageID] in
            var notice: String?
            let result = Result { () throws -> NativePersonalModLibrary.Overview in
                let library = Self.library
                let installed = try NativeISOExtraction.withCoordinatedRead(of: source) { url in
                    try library.install(url, replacing: packageID, isCancelled: { job.isCancelled }) { completed, total in
                        DispatchQueue.main.async { [weak self] in
                            guard let self, self.operation === job, !job.isCancelled else { return }
                            self.navigationItem.prompt = "Checking models \(completed) of \(total)…"
                        }
                    }
                }
                let summary = "Imported \(Self.resourceSummary(installed))."
                notice = installed.skippedFiles == 0 ? summary : summary + " Skipped \(installed.skippedFiles) unmatched or unsupported files."
                return try library.overview()
            }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.operation === job else { return }
                self.operation = nil
                self.navigationItem.prompt = nil
                self.setBusy(false)
                self.apply(result, notice: notice)
            }
        }
    }

    private func apply(_ result: Result<NativePersonalModLibrary.Overview, Error>, notice: String? = nil) {
        switch result {
        case .success(let snapshot):
            show(snapshot)
            if let package { title = package.name }
            setBusy(false)
            if packageID != nil, let list = navigationController?.viewControllers.first as? NativeModManagerViewController, list !== self {
                list.show(snapshot)
            }
            if let notice { UIAccessibility.post(notification: .announcement, argument: notice) }
        case .failure(let error):
            showMessage(error.localizedDescription)
        }
    }

    private func show(_ snapshot: NativePersonalModLibrary.Overview) {
        packages = snapshot.packages
        offline = snapshot.offline
        conflicts = snapshot.conflicts
        tableView.reloadData()
    }

    private func changeOffline(_ action: @escaping (NativePersonalModLibrary) throws -> Void) {
        setBusy(true)
        Self.worker.async { [weak self] in
            let result = Result {
                try action(Self.library)
                return try Self.library.overview()
            }
            DispatchQueue.main.async {
                guard let self else { return }
                self.setBusy(false)
                self.apply(result)
            }
        }
    }

    private func showMessage(_ text: String) {
        let alert = UIAlertController(title: "Mod Library", message: text, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        present(alert, animated: true)
    }

    private enum PackageAction { case toggleOffline, raisePriority, remove }

    private static func resourceSummary(_ package: NativePersonalModLibrary.Package) -> String {
        var counts: [String] = []
        if !package.pairs.isEmpty { counts.append("\(package.pairs.count) models") }
        if !package.vehicles.isEmpty { counts.append("\(package.vehicles.count) vehicle models") }
        if !package.pedestrians.isEmpty { counts.append("\(package.pedestrians.count) pedestrian models") }
        if !package.dictionaries.isEmpty { counts.append("\(package.dictionaries.count) texture dictionaries") }
        if !package.collisionFiles.isEmpty { counts.append("\(package.collisionFiles.count) collision archives") }
        if !package.handling.isEmpty { counts.append("\(package.handling.count) handling files") }
        if !package.animations.isEmpty { counts.append("\(package.animations.count) animation blocks") }
        return counts.joined(separator: ", ")
    }

    private var packageActions: [PackageAction] {
        guard let id = packageID else { return [] }
        return offline.priority.contains(id) && offline.priority.first != id
            ? [.toggleOffline, .raisePriority, .remove] : [.toggleOffline, .remove]
    }

    override func numberOfSections(in tableView: UITableView) -> Int { 2 }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        if let package {
            return section == 0 ? packageActions.count
                : package.pairs.count + package.vehicles.count + package.pedestrians.count
                    + package.dictionaries.count + package.collisionFiles.count + package.handling.count
                    + package.animations.count
        }
        if packageID != nil { return 0 }
        return section == 0 ? max(1, packages.count) : 1
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        packageID == nil ? (section == 0 ? "Personal packages" : "Offline play") : nil
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        if let package {
            if section == 0 { return "Changes take effect when you start offline play again." }
            return package.skippedFiles == 0 ? nil : "Skipped \(package.skippedFiles) unmatched or unsupported files."
        }
        if section == 1 {
            guard packageID == nil else { return nil }
            return conflicts.isEmpty ? "Safe mode disables personal modifications." :
                "\(conflicts.count) conflicting resource names. The highest-priority unambiguous package wins."
        }
        return "Import ZIPs with models, texture dictionaries, COL archives, PC ANP3 IFP files or handling.cfg. Enabled packages apply in offline play."
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        cell.textLabel?.numberOfLines = 0
        cell.textLabel?.adjustsFontForContentSizeCategory = true
        cell.detailTextLabel?.adjustsFontForContentSizeCategory = true
        if let package {
            if indexPath.section == 1 {
                let row = indexPath.row
                let vehicleStart = package.pairs.count
                let pedestrianStart = vehicleStart + package.vehicles.count
                let dictionaryStart = pedestrianStart + package.pedestrians.count
                let collisionStart = dictionaryStart + package.dictionaries.count
                let handlingStart = collisionStart + package.collisionFiles.count
                let animationStart = handlingStart + package.handling.count
                if row < vehicleStart {
                    cell.textLabel?.text = package.pairs[row].path
                    cell.accessoryType = .disclosureIndicator
                } else if row < pedestrianStart {
                    cell.textLabel?.text = package.vehicles[row - vehicleStart].path
                    cell.detailTextLabel?.text = "Vehicle replacement"
                    cell.selectionStyle = .none
                } else if row < dictionaryStart {
                    cell.textLabel?.text = package.pedestrians[row - pedestrianStart].path
                    cell.detailTextLabel?.text = "Pedestrian replacement"
                    cell.selectionStyle = .none
                } else if row < collisionStart {
                    cell.textLabel?.text = package.dictionaries[row - dictionaryStart].path
                    cell.detailTextLabel?.text = "Texture dictionary"
                    cell.selectionStyle = .none
                } else if row < handlingStart {
                    cell.textLabel?.text = package.collisionFiles[row - collisionStart].path
                    cell.detailTextLabel?.text = "Collision archive"
                    cell.selectionStyle = .none
                } else if row < animationStart {
                    cell.textLabel?.text = package.handling[row - handlingStart].path
                    cell.detailTextLabel?.text = "Base vehicle handling"
                    cell.selectionStyle = .none
                } else {
                    let animation = package.animations[row - animationStart]
                    cell.textLabel?.text = animation.path
                    cell.detailTextLabel?.text = "\(animation.clips.count) PC animation clips"
                    cell.selectionStyle = .none
                }
            } else {
                switch packageActions[indexPath.row] {
                case .toggleOffline:
                    cell.textLabel?.text = offline.priority.contains(package.id) ? "Disable in offline play" : "Enable in offline play"
                    cell.accessibilityIdentifier = "modLibrary.toggleOffline"
                case .raisePriority:
                    cell.textLabel?.text = "Move to highest priority"
                case .remove:
                    cell.textLabel?.text = "Remove package"
                    cell.textLabel?.textColor = .systemRed
                }
            }
        } else if indexPath.section == 1 {
            cell.textLabel?.text = offline.safeMode ? "Turn safe mode off" : "Turn safe mode on"
            cell.accessibilityIdentifier = "modLibrary.safeMode"
        } else if packages.isEmpty {
            cell.textLabel?.text = busy ? "Loading library…" : "No imported packages"
            cell.selectionStyle = .none
        } else {
            let item = packages[indexPath.row]
            cell.textLabel?.text = item.name
            let size = ByteCountFormatter.string(fromByteCount: Int64(item.byteCount), countStyle: .file)
            let activation = offline.priority.firstIndex(of: item.id).map { "Offline priority \($0 + 1)" } ?? "Disabled"
            cell.detailTextLabel?.text = "\(Self.resourceSummary(item)) · \(size) · \(activation)"
            cell.accessoryType = .disclosureIndicator
        }
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard !busy else { return }
        if let package {
            if indexPath.section == 1 {
                guard indexPath.row < package.pairs.count else { return }
                let pair = package.pairs[indexPath.row]
                let preview = NativeISOModelViewController(personalModel: pair.path) {
                    try Self.worker.sync { try Self.library.model(package: package.id, pair: pair.id) }
                }
                preview.modalPresentationStyle = .fullScreen
                present(preview, animated: true)
            } else {
                switch packageActions[indexPath.row] {
                case .toggleOffline:
                    let enabled = !offline.priority.contains(package.id)
                    changeOffline { try $0.setOfflineEnabled(enabled, for: package.id) }
                case .raisePriority:
                    changeOffline { try $0.moveToHighestOfflinePriority(package.id) }
                case .remove:
                    confirmRemoval(package)
                }
            }
        } else if indexPath.section == 1 {
            let enabled = !offline.safeMode
            changeOffline { try $0.setOfflineSafeMode(enabled) }
        } else if packages.indices.contains(indexPath.row) {
            navigationController?.pushViewController(NativeModManagerViewController(packageID: packages[indexPath.row].id), animated: true)
        }
    }

    private func confirmRemoval(_ package: NativePersonalModLibrary.Package) {
        let alert = UIAlertController(title: "Remove \(package.name)?", message: nil, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: "Remove", style: .destructive) { [weak self] _ in
            guard let self else { return }
            self.setBusy(true)
            Self.worker.async { [weak self] in
                let result = Result { try Self.library.remove(package.id) }
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    switch result {
                    case .success:
                        (self.navigationController?.viewControllers.first as? NativeModManagerViewController)?.reloadLibrary()
                        self.navigationController?.popViewController(animated: true)
                    case .failure(let error):
                        self.setBusy(false)
                        self.showMessage(error.localizedDescription)
                    }
                }
            }
        })
        present(alert, animated: true)
    }
}
