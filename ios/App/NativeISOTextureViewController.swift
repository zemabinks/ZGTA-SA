// SPDX-License-Identifier: AGPL-3.0-only
import UIKit
import UniformTypeIdentifiers

final class NativeISOTextureViewController: UIViewController, UIDocumentPickerDelegate {
    private static let worker = DispatchQueue(label: "org.zgtasa.iso-texture", qos: .utility)
    private let store = NativeResourceStore.shared
    private let preview = UIImageView()
    private let status = UILabel()
    private let choose = UIButton(configuration: .filled())
    private let cancel = UIButton(configuration: .plain())
    private var operation: NativeISOExtraction.Cancellation?
    private var beganImport = false

    deinit { operation?.cancel() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.accessibilityIdentifier = "isoTexture.screen"
        view.backgroundColor = .systemBackground
        let close = UIButton(configuration: .plain())
        close.setTitle("Close", for: .normal)
        close.addAction(UIAction { [weak self] _ in
            self?.operation?.cancel()
            self?.dismiss(animated: true)
        }, for: .touchUpInside)
        choose.setTitle("Select texture ISO", for: .normal)
        choose.accessibilityIdentifier = "isoTexture.choose"
        choose.addAction(UIAction { [weak self] _ in self?.chooseISO() }, for: .touchUpInside)
        cancel.setTitle("Cancel import", for: .normal)
        cancel.addAction(UIAction { [weak self] _ in
            self?.operation?.cancel()
            self?.cancel.isEnabled = false
            self?.status.text = "Cancelling…"
        }, for: .touchUpInside)
        cancel.isHidden = true
        status.numberOfLines = 0
        status.text = "Choose an ISO with a TEXTURE.BMP file at its root."
        status.accessibilityIdentifier = "isoTexture.status"
        preview.contentMode = .scaleAspectFit
        preview.accessibilityIdentifier = "isoTexture.preview"
        preview.accessibilityLabel = "Installed texture"
        preview.isAccessibilityElement = true
        let buttons = UIStackView(arrangedSubviews: [choose, cancel, close])
        buttons.spacing = 10
        let stack = UIStackView(arrangedSubviews: [status, preview, buttons])
        stack.axis = .vertical
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        let guide = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: guide.topAnchor, constant: 16),
            stack.bottomAnchor.constraint(equalTo: guide.bottomAnchor, constant: -16),
            stack.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -16)
        ])
        Self.worker.async { [weak self, store] in
            let saved = Result { try store.readTexturePreview() }
            DispatchQueue.main.async { [weak self] in
                guard let self, !self.beganImport else { return }
                switch saved {
                case .success(let data):
                    if let data { self.show(data) }
                case .failure(let error): self.status.text = error.localizedDescription
                }
            }
        }
    }

    private func chooseISO() {
        guard operation == nil, presentedViewController == nil else { return }
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [UTType(filenameExtension: "iso") ?? .data],
                                                    asCopy: false)
        picker.view.accessibilityIdentifier = "isoTexture.picker"
        picker.delegate = self
        picker.allowsMultipleSelection = false
        present(picker, animated: true)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let url = urls.first, operation == nil else { return }
        let job = NativeISOExtraction.Cancellation()
        beganImport = true
        operation = job
        choose.isEnabled = false
        cancel.isEnabled = true
        cancel.isHidden = false
        status.text = "Opening the disc image…"
        Self.worker.async { [weak self, store] in
            let result = Result {
                try NativeISOTextureImport.install(from: url, store: store, cancellation: job) { message in
                    DispatchQueue.main.async { [weak self] in
                        guard let self, self.operation === job, !job.isCancelled else { return }
                        self.status.text = message
                    }
                }
            }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.operation === job else { return }
                self.operation = nil
                self.choose.isEnabled = true
                self.cancel.isHidden = true
                switch result {
                case .success(let png): self.show(png)
                case .failure(let error): self.status.text = error.localizedDescription
                }
            }
        }
    }

    private func show(_ png: Data) {
        guard let image = UIImage(data: png), image.size.width > 0, image.size.height > 0 else {
            status.text = "Could not display the installed texture."
            return
        }
        preview.image = image
        status.text = "Texture installed locally · \(Int(image.size.width)) × \(Int(image.size.height))"
    }
}
