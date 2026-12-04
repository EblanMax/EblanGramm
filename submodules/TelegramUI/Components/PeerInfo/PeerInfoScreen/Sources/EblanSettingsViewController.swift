import Foundation
import UIKit
import PhotosUI
import UniformTypeIdentifiers
import TelegramCore

/// EblanGramm: a plain UIKit settings screen (ghost mode, keep deleted messages, local profile overrides).
final class EblanSettingsViewController: UIViewController, UITextFieldDelegate, PHPickerViewControllerDelegate {
    private let ghostSwitch = UISwitch()
    private let keepDeletedSwitch = UISwitch()
    private let levelField = UITextField()
    private let starsField = UITextField()
    private let tonField = UITextField()
    private let statusLabel = UILabel()
    
    static func present() {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let windows = scenes.flatMap { $0.windows }
        guard let window = windows.first(where: { $0.isKeyWindow }) ?? windows.first else {
            return
        }
        var top: UIViewController? = window.rootViewController
        while let presented = top?.presentedViewController {
            top = presented
        }
        let navigationController = UINavigationController(rootViewController: EblanSettingsViewController())
        top?.present(navigationController, animated: true, completion: nil)
    }
    
    override func viewDidLoad() {
        super.viewDidLoad()
        
        self.title = "EblanGramm"
        self.view.backgroundColor = UIColor.systemBackground
        self.navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .done, target: self, action: #selector(self.donePressed))
        
        let scrollView = UIScrollView()
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.keyboardDismissMode = .interactive
        self.view.addSubview(scrollView)
        
        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = 14.0
        stack.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(stack)
        
        NSLayoutConstraint.activate([
            scrollView.leadingAnchor.constraint(equalTo: self.view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: self.view.trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: self.view.safeAreaLayoutGuide.topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: self.view.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor, constant: 16.0),
            stack.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor, constant: -16.0),
            stack.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor, constant: 16.0),
            stack.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor, constant: -16.0),
            stack.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor, constant: -32.0)
        ])
        
        self.ghostSwitch.isOn = EblanGhostMode.isEnabled
        self.ghostSwitch.addTarget(self, action: #selector(self.ghostChanged), for: .valueChanged)
        stack.addArrangedSubview(self.makeSwitchRow(title: "Режим призрака", subtitle: "Не отправлять «прочитано», «печатает» и «в сети»", control: self.ghostSwitch))
        
        let keepDeleted = UserDefaults.standard.object(forKey: "eblan_keep_deleted") as? Bool ?? true
        self.keepDeletedSwitch.isOn = keepDeleted
        self.keepDeletedSwitch.addTarget(self, action: #selector(self.keepDeletedChanged), for: .valueChanged)
        stack.addArrangedSubview(self.makeSwitchRow(title: "Сохранять удалённые сообщения", subtitle: "Показывать их с пометкой «удалено»", control: self.keepDeletedSwitch))
        
        let header = UILabel()
        header.text = "Мой профиль (только на этом устройстве)"
        header.font = UIFont.preferredFont(forTextStyle: .footnote)
        header.textColor = UIColor.secondaryLabel
        header.numberOfLines = 0
        stack.addArrangedSubview(header)
        
        self.configure(field: self.levelField, placeholder: "Уровень, например 50", keyboard: .numberPad, value: EblanProfileOverrides.level.map { String($0) })
        self.configure(field: self.starsField, placeholder: "Баланс Stars, например 100000", keyboard: .decimalPad, value: EblanProfileOverrides.starsBalance.map { EblanSettingsViewController.format($0) })
        self.configure(field: self.tonField, placeholder: "Баланс TON, например 25.5", keyboard: .decimalPad, value: EblanProfileOverrides.tonBalance.map { EblanSettingsViewController.format($0) })
        stack.addArrangedSubview(self.levelField)
        stack.addArrangedSubview(self.starsField)
        stack.addArrangedSubview(self.tonField)
        
        stack.addArrangedSubview(self.makeButton(title: "Сохранить значения", action: #selector(self.savePressed)))
        stack.addArrangedSubview(self.makeButton(title: "Сбросить значения", action: #selector(self.resetPressed)))
        stack.addArrangedSubview(self.makeButton(title: "Выбрать фон профиля (фото или видео)", action: #selector(self.pickBackgroundPressed)))
        stack.addArrangedSubview(self.makeButton(title: "Убрать фон профиля", action: #selector(self.removeBackgroundPressed)))
        
        self.statusLabel.font = UIFont.preferredFont(forTextStyle: .footnote)
        self.statusLabel.textColor = UIColor.secondaryLabel
        self.statusLabel.numberOfLines = 0
        self.statusLabel.text = "Изменения профиля видны после повторного открытия профиля или перезапуска. Другие люди этого не видят."
        stack.addArrangedSubview(self.statusLabel)
    }
    
    private static func format(_ value: Double) -> String {
        if value.truncatingRemainder(dividingBy: 1.0) == 0.0 {
            return String(Int64(value))
        } else {
            return String(value)
        }
    }
    
    private func makeSwitchRow(title: String, subtitle: String, control: UISwitch) -> UIView {
        let titleLabel = UILabel()
        titleLabel.text = title
        titleLabel.font = UIFont.preferredFont(forTextStyle: .body)
        titleLabel.numberOfLines = 0
        let subtitleLabel = UILabel()
        subtitleLabel.text = subtitle
        subtitleLabel.font = UIFont.preferredFont(forTextStyle: .footnote)
        subtitleLabel.textColor = UIColor.secondaryLabel
        subtitleLabel.numberOfLines = 0
        let labels = UIStackView(arrangedSubviews: [titleLabel, subtitleLabel])
        labels.axis = .vertical
        labels.spacing = 2.0
        let row = UIStackView(arrangedSubviews: [labels, control])
        row.axis = .horizontal
        row.alignment = .center
        row.spacing = 12.0
        return row
    }
    
    private func configure(field: UITextField, placeholder: String, keyboard: UIKeyboardType, value: String?) {
        field.placeholder = placeholder
        field.keyboardType = keyboard
        field.borderStyle = .roundedRect
        field.text = value
        field.delegate = self
        field.clearButtonMode = .whileEditing
    }
    
    private func makeButton(title: String, action: Selector) -> UIButton {
        let button = UIButton(type: .system)
        button.setTitle(title, for: .normal)
        button.contentHorizontalAlignment = .leading
        button.titleLabel?.numberOfLines = 0
        button.addTarget(self, action: action, for: .touchUpInside)
        return button
    }
    
    @objc private func donePressed() {
        self.view.endEditing(true)
        self.dismiss(animated: true, completion: nil)
    }
    
    @objc private func ghostChanged() {
        EblanGhostMode.isEnabled = self.ghostSwitch.isOn
    }
    
    @objc private func keepDeletedChanged() {
        UserDefaults.standard.set(self.keepDeletedSwitch.isOn, forKey: "eblan_keep_deleted")
    }
    
    private func parse(_ field: UITextField) -> Double? {
        guard let text = field.text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else {
            return nil
        }
        guard let value = Double(text.replacingOccurrences(of: ",", with: ".")), value.isFinite else {
            return nil
        }
        return max(0.0, min(value, 1.0e12))
    }
    
    @objc private func savePressed() {
        self.view.endEditing(true)
        EblanProfileOverrides.level = self.parse(self.levelField).map { Int32(min($0, 100000.0)) }
        EblanProfileOverrides.starsBalance = self.parse(self.starsField)
        EblanProfileOverrides.tonBalance = self.parse(self.tonField)
        self.statusLabel.text = "Сохранено. Откройте профиль заново или перезапустите приложение."
    }
    
    @objc private func resetPressed() {
        self.view.endEditing(true)
        EblanProfileOverrides.level = nil
        EblanProfileOverrides.starsBalance = nil
        EblanProfileOverrides.tonBalance = nil
        self.levelField.text = nil
        self.starsField.text = nil
        self.tonField.text = nil
        self.statusLabel.text = "Значения сброшены."
    }
    
    private static func removeBackgroundFiles() {
        guard let supportUrl = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return
        }
        for fileName in ["eblan-profile-bg.mp4", "eblan-profile-bg.mov", "eblan-profile-bg.jpg"] {
            try? FileManager.default.removeItem(at: supportUrl.appendingPathComponent(fileName))
        }
    }
    
    @objc private func removeBackgroundPressed() {
        EblanSettingsViewController.removeBackgroundFiles()
        self.statusLabel.text = "Фон убран. Откройте профиль заново."
    }
    
    @objc private func pickBackgroundPressed() {
        var configuration = PHPickerConfiguration()
        configuration.selectionLimit = 1
        configuration.filter = PHPickerFilter.any(of: [.images, .videos])
        let picker = PHPickerViewController(configuration: configuration)
        picker.delegate = self
        self.present(picker, animated: true, completion: nil)
    }
    
    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true, completion: nil)
        guard let result = results.first else {
            return
        }
        guard let supportUrl = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return
        }
        let provider = result.itemProvider
        if provider.hasItemConformingToTypeIdentifier(UTType.movie.identifier) {
            provider.loadFileRepresentation(forTypeIdentifier: UTType.movie.identifier) { [weak self] url, _ in
                var success = false
                if let url = url {
                    let ext = url.pathExtension.lowercased() == "mp4" ? "mp4" : "mov"
                    EblanSettingsViewController.removeBackgroundFiles()
                    let destination = supportUrl.appendingPathComponent("eblan-profile-bg." + ext)
                    success = (try? FileManager.default.copyItem(at: url, to: destination)) != nil
                }
                DispatchQueue.main.async {
                    self?.statusLabel.text = success ? "Видео-фон выбран. Откройте профиль заново." : "Не удалось сохранить видео."
                }
            }
        } else if provider.canLoadObject(ofClass: UIImage.self) {
            provider.loadObject(ofClass: UIImage.self) { [weak self] object, _ in
                var success = false
                if let image = object as? UIImage, let data = image.jpegData(compressionQuality: 0.9) {
                    EblanSettingsViewController.removeBackgroundFiles()
                    let destination = supportUrl.appendingPathComponent("eblan-profile-bg.jpg")
                    success = (try? data.write(to: destination)) != nil
                }
                DispatchQueue.main.async {
                    self?.statusLabel.text = success ? "Фото-фон выбран. Откройте профиль заново." : "Не удалось сохранить фото."
                }
            }
        }
    }
    
    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        textField.resignFirstResponder()
        return true
    }
}
