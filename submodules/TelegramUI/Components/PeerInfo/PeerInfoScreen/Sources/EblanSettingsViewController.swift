import Foundation
import UIKit
import PhotosUI
import UniformTypeIdentifiers
import Display
import TelegramCore
import AccountContext
import SwiftSignalKit

/// EblanGramm: settings hub in a dark card style (own branding, not AyuGram).
final class EblanSettingsViewController: UIViewController {
    private let context: AccountContext?
    private let backgroundImageView = UIImageView()
    private let dimView = UIView()
    
    init(context: AccountContext?) {
        self.context = context
        super.init(nibName: nil, bundle: nil)
    }
    
    required init?(coder: NSCoder) {
        return nil
    }
    
    static func present(context: AccountContext? = nil) {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let windows = scenes.flatMap { $0.windows }
        guard let window = windows.first(where: { $0.isKeyWindow }) ?? windows.first else {
            return
        }
        var top: UIViewController? = window.rootViewController
        while let presented = top?.presentedViewController {
            top = presented
        }
        let navigationController = UINavigationController(rootViewController: EblanSettingsViewController(context: context))
        navigationController.navigationBar.prefersLargeTitles = false
        navigationController.overrideUserInterfaceStyle = .dark
        top?.present(navigationController, animated: true, completion: nil)
    }
    
    override func viewDidLoad() {
        super.viewDidLoad()
        self.overrideUserInterfaceStyle = .dark
        self.title = "Eblangram"
        self.view.backgroundColor = UIColor(red: 0.07, green: 0.07, blue: 0.09, alpha: 1.0)
        self.navigationItem.leftBarButtonItem = UIBarButtonItem(image: UIImage(systemName: "chevron.left"), style: .plain, target: self, action: #selector(self.donePressed))
        self.navigationController?.navigationBar.tintColor = .white
        self.navigationController?.navigationBar.titleTextAttributes = [.foregroundColor: UIColor.white]
        
        self.backgroundImageView.translatesAutoresizingMaskIntoConstraints = false
        self.backgroundImageView.contentMode = .scaleAspectFill
        self.backgroundImageView.clipsToBounds = true
        self.view.addSubview(self.backgroundImageView)
        
        self.dimView.translatesAutoresizingMaskIntoConstraints = false
        self.dimView.backgroundColor = UIColor.black.withAlphaComponent(0.55)
        self.dimView.isUserInteractionEnabled = false
        self.view.addSubview(self.dimView)
        
        let scrollView = UIScrollView()
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.alwaysBounceVertical = true
        self.view.addSubview(scrollView)
        
        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = 16.0
        stack.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(stack)
        
        NSLayoutConstraint.activate([
            self.backgroundImageView.leadingAnchor.constraint(equalTo: self.view.leadingAnchor),
            self.backgroundImageView.trailingAnchor.constraint(equalTo: self.view.trailingAnchor),
            self.backgroundImageView.topAnchor.constraint(equalTo: self.view.topAnchor),
            self.backgroundImageView.bottomAnchor.constraint(equalTo: self.view.bottomAnchor),
            self.dimView.leadingAnchor.constraint(equalTo: self.view.leadingAnchor),
            self.dimView.trailingAnchor.constraint(equalTo: self.view.trailingAnchor),
            self.dimView.topAnchor.constraint(equalTo: self.view.topAnchor),
            self.dimView.bottomAnchor.constraint(equalTo: self.view.bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: self.view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: self.view.trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: self.view.safeAreaLayoutGuide.topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: self.view.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor, constant: 16.0),
            stack.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor, constant: -16.0),
            stack.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor, constant: 8.0),
            stack.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor, constant: -24.0),
            stack.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor, constant: -32.0)
        ])
        
        stack.addArrangedSubview(self.makeHeroCard())
        stack.addArrangedSubview(self.makeMenuCard())
        stack.addArrangedSubview(self.makeAuthorFooter())
        self.reloadBackground()
    }
    
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        self.reloadBackground()
        // Refresh hero subtitle if ghost toggled in a child screen
        if let hero = self.view.viewWithTag(91001) as? UILabel {
            hero.text = EblanGhostMode.isEnabled ? "Режим призрака включён" : "Режим призрака выключен"
        }
        if let badge = self.view.viewWithTag(91002) as? UILabel {
            badge.text = EblanGhostMode.isEnabled ? "  👁 Скрыто  " : "  👁 Видно  "
        }
    }
    
    private func reloadBackground() {
        if let url = EblanFeatures.uiBackgroundUrl(), FileManager.default.fileExists(atPath: url.path) {
            self.backgroundImageView.image = UIImage(contentsOfFile: url.path)
            self.dimView.alpha = CGFloat(1.0 - EblanFeatures.uiBackgroundAlpha)
        } else {
            self.backgroundImageView.image = nil
            self.dimView.alpha = 1.0
            // Soft starfield-like noise via solid dark; no third-party assets
            self.view.backgroundColor = UIColor(red: 0.06, green: 0.06, blue: 0.08, alpha: 1.0)
        }
    }
    
    private func makeAuthorFooter() -> UIView {
        let version = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? ""
        let button = UIButton(type: .system)
        button.titleLabel?.numberOfLines = 0
        button.titleLabel?.textAlignment = .center
        button.titleLabel?.font = UIFont.systemFont(ofSize: 13.0, weight: .medium)
        button.setTitleColor(UIColor.white.withAlphaComponent(0.6), for: .normal)
        button.setTitle("Eblangram \(version) · автор eblanmax\nhttps://t.me/EblanMax", for: .normal)
        button.addTarget(self, action: #selector(self.authorLinkPressed), for: .touchUpInside)
        return button
    }
    
    @objc private func authorLinkPressed() {
        if let url = URL(string: "https://t.me/EblanMax") {
            UIApplication.shared.open(url, options: [:], completionHandler: nil)
        }
    }
    
    private func makeHeroCard() -> UIView {
        let card = EblanGradientView()
        card.translatesAutoresizingMaskIntoConstraints = false
        card.layer.cornerRadius = 22.0
        card.clipsToBounds = true
        card.heightAnchor.constraint(equalToConstant: 132.0).isActive = true
        
        let icon = UIImageView(image: UIImage(systemName: "paperplane.circle.fill"))
        icon.translatesAutoresizingMaskIntoConstraints = false
        icon.tintColor = .white
        icon.contentMode = .scaleAspectFit
        icon.backgroundColor = UIColor.white.withAlphaComponent(0.15)
        icon.layer.cornerRadius = 16.0
        icon.clipsToBounds = true
        
        let title = UILabel()
        title.translatesAutoresizingMaskIntoConstraints = false
        title.text = "Eblangram"
        title.font = UIFont.systemFont(ofSize: 24.0, weight: .bold)
        title.textColor = .white
        
        let subtitle = UILabel()
        subtitle.translatesAutoresizingMaskIntoConstraints = false
        subtitle.tag = 91001
        subtitle.text = EblanGhostMode.isEnabled ? "Режим призрака включён" : "Режим призрака выключен"
        subtitle.font = UIFont.systemFont(ofSize: 14.0, weight: .medium)
        subtitle.textColor = UIColor.white.withAlphaComponent(0.85)
        
        let badge = UILabel()
        badge.translatesAutoresizingMaskIntoConstraints = false
        badge.tag = 91002
        badge.text = EblanGhostMode.isEnabled ? "  👁 Скрыто  " : "  👁 Видно  "
        badge.font = UIFont.systemFont(ofSize: 12.0, weight: .semibold)
        badge.textColor = .white
        badge.backgroundColor = UIColor.black.withAlphaComponent(0.35)
        badge.layer.cornerRadius = 11.0
        badge.clipsToBounds = true
        
        card.addSubview(icon)
        card.addSubview(title)
        card.addSubview(subtitle)
        card.addSubview(badge)
        
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 16.0),
            icon.topAnchor.constraint(equalTo: card.topAnchor, constant: 18.0),
            icon.widthAnchor.constraint(equalToConstant: 56.0),
            icon.heightAnchor.constraint(equalToConstant: 56.0),
            title.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 14.0),
            title.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -16.0),
            title.topAnchor.constraint(equalTo: icon.topAnchor, constant: 4.0),
            subtitle.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            subtitle.trailingAnchor.constraint(equalTo: title.trailingAnchor),
            subtitle.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 4.0),
            badge.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 16.0),
            badge.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -14.0),
            badge.heightAnchor.constraint(equalToConstant: 22.0)
        ])
        return card
    }
    
    private func makeMenuCard() -> UIView {
        let card = UIView()
        card.backgroundColor = UIColor(red: 0.12, green: 0.12, blue: 0.14, alpha: 0.92)
        card.layer.cornerRadius = 22.0
        card.clipsToBounds = true
        
        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = 0.0
        stack.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: card.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: card.trailingAnchor),
            stack.topAnchor.constraint(equalTo: card.topAnchor, constant: 6.0),
            stack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -6.0)
        ])
        
        let rows: [(String, String, UIColor, EblanSettingsSection)] = [
            ("Призрак и приватность", "eye.slash.fill", UIColor(red: 0.56, green: 0.27, blue: 0.97, alpha: 1.0), .ghost),
            ("Чаты и сообщения", "bubble.left.and.bubble.right.fill", UIColor(red: 0.20, green: 0.48, blue: 1.0, alpha: 1.0), .chats),
            ("Grok и ИИ", "sparkles", UIColor(red: 0.95, green: 0.30, blue: 0.45, alpha: 1.0), .grok),
            ("Оформление", "paintbrush.fill", UIColor(red: 1.0, green: 0.58, blue: 0.20, alpha: 1.0), .appearance),
            ("Проигрыватель", "music.note.list", UIColor(red: 0.95, green: 0.35, blue: 0.70, alpha: 1.0), .player),
            ("Функционал и клиент", "wrench.and.screwdriver.fill", UIColor(red: 0.30, green: 0.78, blue: 0.45, alpha: 1.0), .client)
        ]
        
        for (index, row) in rows.enumerated() {
            let button = self.makeMenuRow(title: row.0, systemImage: row.1, color: row.2, section: row.3, showStatus: index == 0)
            stack.addArrangedSubview(button)
            if index < rows.count - 1 {
                let sep = UIView()
                sep.backgroundColor = UIColor.white.withAlphaComponent(0.08)
                sep.translatesAutoresizingMaskIntoConstraints = false
                sep.heightAnchor.constraint(equalToConstant: 1.0 / UIScreen.main.scale).isActive = true
                let wrap = UIView()
                wrap.addSubview(sep)
                NSLayoutConstraint.activate([
                    sep.leadingAnchor.constraint(equalTo: wrap.leadingAnchor, constant: 58.0),
                    sep.trailingAnchor.constraint(equalTo: wrap.trailingAnchor),
                    sep.topAnchor.constraint(equalTo: wrap.topAnchor),
                    sep.bottomAnchor.constraint(equalTo: wrap.bottomAnchor),
                    wrap.heightAnchor.constraint(equalToConstant: 1.0 / UIScreen.main.scale)
                ])
                stack.addArrangedSubview(wrap)
            }
        }
        return card
    }
    
    private func makeMenuRow(title: String, systemImage: String, color: UIColor, section: EblanSettingsSection, showStatus: Bool) -> UIControl {
        let control = UIControl()
        control.translatesAutoresizingMaskIntoConstraints = false
        control.heightAnchor.constraint(equalToConstant: 54.0).isActive = true
        
        let iconBg = UIView()
        iconBg.translatesAutoresizingMaskIntoConstraints = false
        iconBg.backgroundColor = color
        iconBg.layer.cornerRadius = 10.0
        
        let icon = UIImageView(image: UIImage(systemName: systemImage))
        icon.translatesAutoresizingMaskIntoConstraints = false
        icon.tintColor = .white
        icon.contentMode = .scaleAspectFit
        iconBg.addSubview(icon)
        
        let label = UILabel()
        label.translatesAutoresizingMaskIntoConstraints = false
        label.text = title
        label.font = UIFont.systemFont(ofSize: 17.0, weight: .regular)
        label.textColor = .white
        
        let status = UILabel()
        status.translatesAutoresizingMaskIntoConstraints = false
        status.font = UIFont.systemFont(ofSize: 14.0)
        status.textColor = UIColor.white.withAlphaComponent(0.45)
        status.textAlignment = .right
        if showStatus {
            status.text = EblanGhostMode.isEnabled ? "вкл" : "выкл"
        }
        
        let chevron = UIImageView(image: UIImage(systemName: "chevron.right"))
        chevron.translatesAutoresizingMaskIntoConstraints = false
        chevron.tintColor = UIColor.white.withAlphaComponent(0.35)
        chevron.contentMode = .scaleAspectFit
        
        control.addSubview(iconBg)
        control.addSubview(label)
        control.addSubview(status)
        control.addSubview(chevron)
        
        NSLayoutConstraint.activate([
            iconBg.leadingAnchor.constraint(equalTo: control.leadingAnchor, constant: 14.0),
            iconBg.centerYAnchor.constraint(equalTo: control.centerYAnchor),
            iconBg.widthAnchor.constraint(equalToConstant: 30.0),
            iconBg.heightAnchor.constraint(equalToConstant: 30.0),
            icon.centerXAnchor.constraint(equalTo: iconBg.centerXAnchor),
            icon.centerYAnchor.constraint(equalTo: iconBg.centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 16.0),
            icon.heightAnchor.constraint(equalToConstant: 16.0),
            label.leadingAnchor.constraint(equalTo: iconBg.trailingAnchor, constant: 12.0),
            label.centerYAnchor.constraint(equalTo: control.centerYAnchor),
            chevron.trailingAnchor.constraint(equalTo: control.trailingAnchor, constant: -14.0),
            chevron.centerYAnchor.constraint(equalTo: control.centerYAnchor),
            chevron.widthAnchor.constraint(equalToConstant: 12.0),
            status.trailingAnchor.constraint(equalTo: chevron.leadingAnchor, constant: -8.0),
            status.centerYAnchor.constraint(equalTo: control.centerYAnchor),
            status.leadingAnchor.constraint(greaterThanOrEqualTo: label.trailingAnchor, constant: 8.0)
        ])
        
        control.addAction(UIAction { [weak self] _ in
            self?.openSection(section)
        }, for: .touchUpInside)
        return control
    }
    
    private func openSection(_ section: EblanSettingsSection) {
        let controller = EblanSettingsSectionController(section: section, context: self.context)
        self.navigationController?.pushViewController(controller, animated: true)
    }
    
    @objc private func donePressed() {
        self.dismiss(animated: true, completion: nil)
    }
}

private enum EblanSettingsSection {
    case ghost
    case chats
    case grok
    case appearance
    case player
    case client
}

private final class EblanGradientView: UIView {
    override class var layerClass: AnyClass {
        return CAGradientLayer.self
    }
    
    override init(frame: CGRect) {
        super.init(frame: frame)
        if let gradient = self.layer as? CAGradientLayer {
            gradient.colors = [
                UIColor(red: 0.45, green: 0.20, blue: 0.95, alpha: 1.0).cgColor,
                UIColor(red: 0.28, green: 0.10, blue: 0.70, alpha: 1.0).cgColor
            ]
            gradient.startPoint = CGPoint(x: 0.0, y: 0.0)
            gradient.endPoint = CGPoint(x: 1.0, y: 1.0)
        }
    }
    
    required init?(coder: NSCoder) {
        return nil
    }
}

/// Detail pages for each EblanGramm settings group.
final class EblanSettingsSectionController: UIViewController, UITextFieldDelegate, PHPickerViewControllerDelegate {
    private let section: EblanSettingsSection
    private let context: AccountContext?
    private let ghostSwitch = UISwitch()
    private let ghostHideTypingSwitch = UISwitch()
    private let ghostForceOfflineSwitch = UISwitch()
    private let ghostDontReadSwitch = UISwitch()
    private let keepDeletedSwitch = UISwitch()
    private let saveDeletedToSavedSwitch = UISwitch()
    private let saveEditHistorySwitch = UISwitch()
    private let saveProtectedSwitch = UISwitch()
    private let premiumSwitch = UISwitch()
    private let hideAuthSwitch = UISwitch()
    private let antiMisclickSwitch = UISwitch()
    private let fwdNoAuthorSwitch = UISwitch()
    private let massMentionSwitch = UISwitch()
    private let hideCallsSwitch = UISwitch()
    private let hideContactsSwitch = UISwitch()
    private let floatingVideoSwitch = UISwitch()
    private var grokModeButton: UIButton?
    private let revealCodeField = UITextField()
    private let levelField = UITextField()
    private let starsField = UITextField()
    private let tonField = UITextField()
    private let fragmentField = UITextField()
    private let accentField = UITextField()
    private let backgroundAlphaSlider = UISlider()
    private let statusLabel = UILabel()
    private var pickerPurpose: EblanPickerPurpose = .profileBackground
    private var disposable: Disposable?
    
    fileprivate init(section: EblanSettingsSection, context: AccountContext?) {
        self.section = section
        self.context = context
        super.init(nibName: nil, bundle: nil)
    }
    
    required init?(coder: NSCoder) {
        return nil
    }
    
    deinit {
        self.disposable?.dispose()
    }
    
    override func viewDidLoad() {
        super.viewDidLoad()
        self.overrideUserInterfaceStyle = .dark
        self.view.backgroundColor = UIColor(red: 0.07, green: 0.07, blue: 0.09, alpha: 1.0)
        self.navigationController?.navigationBar.tintColor = .white
        self.navigationController?.navigationBar.titleTextAttributes = [.foregroundColor: UIColor.white]
        
        switch self.section {
        case .ghost:
            self.title = "Призрак и приватность"
        case .chats:
            self.title = "Чаты и сообщения"
        case .grok:
            self.title = "Grok и ИИ"
        case .appearance:
            self.title = "Оформление"
        case .player:
            self.title = "Проигрыватель"
        case .client:
            self.title = "Функционал и клиент"
        }
        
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
            stack.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor, constant: -24.0),
            stack.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor, constant: -32.0)
        ])
        
        let lastTitle = EblanFeatures.lastOpenedPeerTitle ?? "—"
        
        switch self.section {
        case .ghost:
            self.ghostSwitch.isOn = EblanGhostMode.isEnabled
            self.ghostSwitch.addTarget(self, action: #selector(self.ghostChanged), for: .valueChanged)
            stack.addArrangedSubview(self.makeSwitchRow(title: "Режим призрака", subtitle: "Не отправлять «прочитано», «печатает» и «в сети»", control: self.ghostSwitch))
            stack.addArrangedSubview(self.makeHeader("Режим призрака — отдельные опции"))
            self.ghostHideTypingSwitch.isOn = EblanFeatures.ghostHideTyping
            self.ghostHideTypingSwitch.addTarget(self, action: #selector(self.ghostHideTypingChanged), for: .valueChanged)
            stack.addArrangedSubview(self.makeSwitchRow(title: "Скрывать статус «печатает…»", subtitle: "Собеседник не видит, что ты печатаешь, записываешь голосовое и т.п.", control: self.ghostHideTypingSwitch))
            self.ghostForceOfflineSwitch.isOn = EblanFeatures.ghostForceOffline
            self.ghostForceOfflineSwitch.addTarget(self, action: #selector(self.ghostForceOfflineChanged), for: .valueChanged)
            stack.addArrangedSubview(self.makeSwitchRow(title: "Всегда офлайн", subtitle: "Не отправлять «в сети» (блокировать updateStatus)", control: self.ghostForceOfflineSwitch))
            self.ghostDontReadSwitch.isOn = EblanFeatures.ghostDontReadMessages
            self.ghostDontReadSwitch.addTarget(self, action: #selector(self.ghostDontReadChanged), for: .valueChanged)
            stack.addArrangedSubview(self.makeSwitchRow(title: "Не отмечать сообщения прочитанными", subtitle: "Прочтение остаётся только у тебя, собеседник не видит «прочитано»", control: self.ghostDontReadSwitch))
            stack.addArrangedSubview(self.note("Эти три опции работают независимо друг от друга и от общего «Режима призрака» выше. Если общий режим включён, скрывается всё сразу. Секретные чаты не затрагиваются."))
            stack.addArrangedSubview(self.note("Точечный призрак: в профиле чата кнопка «Призрак только для этого чата» — работает даже когда глобальный призрак выключен."))
            stack.addArrangedSubview(self.makeHeader("Скрытые чаты"))
            self.hideAuthSwitch.isOn = EblanHiddenChats.requireAuth
            self.hideAuthSwitch.addTarget(self, action: #selector(self.hideAuthChanged), for: .valueChanged)
            stack.addArrangedSubview(self.makeSwitchRow(title: "Face ID / пароль", subtitle: "Спрашивать при открытии скрытого чата", control: self.hideAuthSwitch))
            self.configure(field: self.revealCodeField, placeholder: "Секретный код (поиск)", keyboard: .asciiCapable, value: EblanHiddenChats.revealCode)
            stack.addArrangedSubview(self.revealCodeField)
            stack.addArrangedSubview(self.makeButton(title: "Сохранить код раскрытия", action: #selector(self.saveRevealCodePressed)))
            stack.addArrangedSubview(self.note("Скрыть чат — из профиля. Показать снова: введи код в поиске чатов. Самоуничтожающиеся медиа не трогаем."))
            stack.addArrangedSubview(self.makeButton(title: "Спрятать скрытые снова", action: #selector(self.lockHiddenPressed)))
        case .chats:
            stack.addArrangedSubview(self.makeHeader("Анти-удаление и правки"))
            self.keepDeletedSwitch.isOn = EblanFeatures.antiDeleteMessages
            self.keepDeletedSwitch.addTarget(self, action: #selector(self.keepDeletedChanged), for: .valueChanged)
            stack.addArrangedSubview(self.makeSwitchRow(title: "Сохранять удалённые сообщения", subtitle: "Показывать их с пометкой «удалено»", control: self.keepDeletedSwitch))
            
            self.saveDeletedToSavedSwitch.isOn = EblanFeatures.antiDeleteSaveToSaved
            self.saveDeletedToSavedSwitch.addTarget(self, action: #selector(self.saveDeletedToSavedChanged), for: .valueChanged)
            stack.addArrangedSubview(self.makeSwitchRow(title: "Копировать удалённые в Избранное", subtitle: "Только из личных чатов (без групп, каналов и ботов); до 5 за раз", control: self.saveDeletedToSavedSwitch))
            stack.addArrangedSubview(self.note("Удалённые сообщения остаются в чате с пометкой «удалено», а скачанные медиа копируются в защищённую папку. Исчезающие и одноразовые медиа, чаты с автоудалением и секретные чаты не затрагиваются — они удаляются как обычно."))
            
            self.saveEditHistorySwitch.isOn = EblanFeatures.saveEditHistory
            self.saveEditHistorySwitch.addTarget(self, action: #selector(self.saveEditHistoryChanged), for: .valueChanged)
            stack.addArrangedSubview(self.makeSwitchRow(title: "Сохранять историю правок", subtitle: "Под изменённым сообщением — заметка «Изменено с … на …»", control: self.saveEditHistorySwitch))
            
            self.saveProtectedSwitch.isOn = EblanFeatures.saveProtectedMedia
            self.saveProtectedSwitch.addTarget(self, action: #selector(self.saveProtectedChanged), for: .valueChanged)
            stack.addArrangedSubview(self.makeSwitchRow(title: "Сохранять из запрещённых чатов", subtitle: "Каналы и группы с запретом копирования: Save / Share / Copy. Самоуничтожающиеся фото не обходим.", control: self.saveProtectedSwitch))
            self.antiMisclickSwitch.isOn = EblanChatExtras.antiMisclick
            self.antiMisclickSwitch.addTarget(self, action: #selector(self.antiMisclickChanged), for: .valueChanged)
            stack.addArrangedSubview(self.makeSwitchRow(title: "Анти-мисклик", subtitle: "Подтверждение перед звонком и записью голоса/кружка", control: self.antiMisclickSwitch))
            self.fwdNoAuthorSwitch.isOn = EblanChatExtras.forwardWithoutAuthorQuick
            self.fwdNoAuthorSwitch.addTarget(self, action: #selector(self.fwdNoAuthorChanged), for: .valueChanged)
            stack.addArrangedSubview(self.makeSwitchRow(title: "Переслать без автора", subtitle: "Пункт в меню сообщения", control: self.fwdNoAuthorSwitch))
            self.massMentionSwitch.isOn = EblanChatExtras.massMentionAll
            self.massMentionSwitch.addTarget(self, action: #selector(self.massMentionChanged), for: .valueChanged)
            stack.addArrangedSubview(self.makeSwitchRow(title: "@all / @admins", subtitle: "В группе набери @all и выбери любого — подставятся все", control: self.massMentionSwitch))
            stack.addArrangedSubview(self.note("История правок: тап по «изменено» в меню сообщения. Быстрые ответы: отправь /реквизиты или /адрес. В начало чата — кнопка в профиле."))
            stack.addArrangedSubview(self.makeHeader("Вкладки"))
            self.hideCallsSwitch.isOn = EblanTabBarPrefs.hideCalls
            self.hideCallsSwitch.addTarget(self, action: #selector(self.hideCallsChanged), for: .valueChanged)
            stack.addArrangedSubview(self.makeSwitchRow(title: "Скрыть «Звонки»", subtitle: "Перезапуск вкладок при следующем открытии", control: self.hideCallsSwitch))
            self.hideContactsSwitch.isOn = EblanTabBarPrefs.hideContacts
            self.hideContactsSwitch.addTarget(self, action: #selector(self.hideContactsChanged), for: .valueChanged)
            stack.addArrangedSubview(self.makeSwitchRow(title: "Скрыть «Контакты»", subtitle: "Оставить Чаты, Grok и Настройки", control: self.hideContactsSwitch))
        case .grok:
            stack.addArrangedSubview(self.makeButton(title: "Открыть чаты Grok", action: #selector(self.grokPressed)))
            let modeButton = self.makeButton(title: "Режим Grok: \(EblanGrokPersona.mode.title)", action: #selector(self.grokModePressed))
            self.grokModeButton = modeButton
            stack.addArrangedSubview(modeButton)
            let defensePrompt = EblanFeatures.defenseCustomPrompt
            let defensePreview = defensePrompt.isEmpty ? "Встроенный" : (defensePrompt.count > 40 ? String(defensePrompt.prefix(40)) + "…" : defensePrompt)
            stack.addArrangedSubview(self.makeButton(title: "Свой промпт для «Защиты»: \(defensePreview)", action: #selector(self.defensePromptPressed)))
            stack.addArrangedSubview(self.note("«Защита» — в меню зажатого сообщения или кнопкой при выделении нескольких сообщений. Grok подготовит ответ в твою защиту. Пустой свой промпт = встроенный."))
            stack.addArrangedSubview(self.note("История, несколько чатов и тёмный UI — внутри Grok. Ключ xAI в связке ключей. «Пересказать» и умная кнопка ИИ — в чатах Telegram при 50+ непрочитанных / через меню ввода."))
        case .appearance:
            self.premiumSwitch.isOn = EblanFeatures.premiumVisual
            self.premiumSwitch.addTarget(self, action: #selector(self.premiumChanged), for: .valueChanged)
            stack.addArrangedSubview(self.makeSwitchRow(title: "Eblangram Premium (визуально)", subtitle: "Только вид Premium на этом устройстве", control: self.premiumSwitch))
            
            stack.addArrangedSubview(self.makeHeader("Профиль"))
            self.configure(field: self.levelField, placeholder: "Уровень, например 50", keyboard: .numberPad, value: EblanProfileOverrides.level.map { String($0) })
            self.configure(field: self.starsField, placeholder: "Баланс Stars", keyboard: .decimalPad, value: EblanProfileOverrides.starsBalance.map { EblanSettingsSectionController.format($0) })
            self.configure(field: self.tonField, placeholder: "Баланс TON", keyboard: .decimalPad, value: EblanProfileOverrides.tonBalance.map { EblanSettingsSectionController.format($0) })
            stack.addArrangedSubview(self.levelField)
            stack.addArrangedSubview(self.starsField)
            stack.addArrangedSubview(self.tonField)
            stack.addArrangedSubview(self.makeButton(title: "Сохранить значения", action: #selector(self.savePressed)))
            stack.addArrangedSubview(self.makeButton(title: "Сбросить значения", action: #selector(self.resetPressed)))
            stack.addArrangedSubview(self.makeButton(title: "Фон профиля (фото или видео)", action: #selector(self.pickBackgroundPressed)))
            stack.addArrangedSubview(self.makeButton(title: "Убрать фон профиля", action: #selector(self.removeBackgroundPressed)))
            
            stack.addArrangedSubview(self.makeHeader("Подарки (только у тебя)"))
            stack.addArrangedSubview(self.makeButton(title: "Emoji-подарок себе", action: #selector(self.giftSelfPressed)))
            stack.addArrangedSubview(self.makeButton(title: "Emoji последнему профилю: \(lastTitle)", action: #selector(self.giftLastPressed)))
            self.configure(field: self.fragmentField, placeholder: "Ссылка Fragment / slug", keyboard: .URL, value: nil)
            self.fragmentField.autocapitalizationType = .none
            self.fragmentField.autocorrectionType = .no
            stack.addArrangedSubview(self.fragmentField)
            stack.addArrangedSubview(self.makeButton(title: "Fragment-подарок себе", action: #selector(self.fragmentSelfPressed)))
            stack.addArrangedSubview(self.makeButton(title: "Fragment последнему: \(lastTitle)", action: #selector(self.fragmentLastPressed)))
            stack.addArrangedSubview(self.makeButton(title: "Убрать мои подарки", action: #selector(self.clearSelfGiftsPressed)))
            stack.addArrangedSubview(self.makeButton(title: "Убрать подарки у: \(lastTitle)", action: #selector(self.clearLastGiftsPressed)))
            
            stack.addArrangedSubview(self.makeHeader("Аватарки"))
            stack.addArrangedSubview(self.makeButton(title: "Своё фото на аватар: \(lastTitle)", action: #selector(self.avatarLastPressed)))
            stack.addArrangedSubview(self.makeButton(title: "Своё фото на мой аватар", action: #selector(self.avatarSelfPressed)))
            stack.addArrangedSubview(self.makeButton(title: "Вернуть аватар: \(lastTitle)", action: #selector(self.removeAvatarLastPressed)))
            stack.addArrangedSubview(self.makeButton(title: "Вернуть мой аватар", action: #selector(self.removeAvatarSelfPressed)))
            
            stack.addArrangedSubview(self.makeHeader("Плавающие фото вокруг авы"))
            stack.addArrangedSubview(self.makeButton(title: "Добавить фото-пузырёк", action: #selector(self.addBubblePressed)))
            stack.addArrangedSubview(self.makeButton(title: "Убрать все пузырьки (\(EblanFloatingBubbles.ids().count))", action: #selector(self.clearBubblesPressed)))
            stack.addArrangedSubview(self.note("Круглые фото слегка плавают вокруг аватарки на профиле. Только у тебя."))
            
            stack.addArrangedSubview(self.makeHeader("Фон списка чатов и настроек"))
            stack.addArrangedSubview(self.makeButton(title: "Выбрать фото для фона", action: #selector(self.pickUIBackgroundPressed)))
            stack.addArrangedSubview(self.makeButton(title: "Выбрать видео для фона", action: #selector(self.pickUIBackgroundVideoPressed)))
            stack.addArrangedSubview(self.makeButton(title: "Убрать видеофон", action: #selector(self.removeUIBackgroundVideoPressed)))
            stack.addArrangedSubview(self.makeButton(title: "Убрать фон", action: #selector(self.removeUIBackgroundPressed)))
            let alphaLabel = UILabel()
            alphaLabel.text = "Яркость фона"
            alphaLabel.font = UIFont.preferredFont(forTextStyle: .footnote)
            alphaLabel.textColor = UIColor.secondaryLabel
            stack.addArrangedSubview(alphaLabel)
            self.backgroundAlphaSlider.minimumValue = 0.05
            self.backgroundAlphaSlider.maximumValue = 0.6
            self.backgroundAlphaSlider.value = Float(EblanFeatures.uiBackgroundAlpha)
            self.backgroundAlphaSlider.addTarget(self, action: #selector(self.backgroundAlphaChanged), for: .valueChanged)
            stack.addArrangedSubview(self.backgroundAlphaSlider)
        case .player:
            stack.addArrangedSubview(self.note("Фон и акцентный цвет для полного и мини-проигрывателя музыки. Только на этом устройстве."))
            stack.addArrangedSubview(self.makeButton(title: "Фон проигрывателя (фото)", action: #selector(self.pickPlayerBackgroundPressed)))
            stack.addArrangedSubview(self.makeButton(title: "Убрать фон проигрывателя", action: #selector(self.removePlayerBackgroundPressed)))
            self.configure(field: self.accentField, placeholder: "Акцент, например #A855F7", keyboard: .asciiCapable, value: EblanPlayerStyle.accentHex)
            self.accentField.autocapitalizationType = .allCharacters
            self.accentField.autocorrectionType = .no
            stack.addArrangedSubview(self.accentField)
            stack.addArrangedSubview(self.makeButton(title: "Сохранить цвет акцента", action: #selector(self.saveAccentPressed)))
            stack.addArrangedSubview(self.makeButton(title: "Сбросить цвет акцента", action: #selector(self.resetAccentPressed)))
        case .client:
            stack.addArrangedSubview(self.makeHeader("Плавающее видео‑окно (YouTube / Браузер)"))
            self.floatingVideoSwitch.isOn = EblanFloatingVideoManager.isEnabled
            self.floatingVideoSwitch.addTarget(self, action: #selector(self.floatingVideoChanged), for: .valueChanged)
            stack.addArrangedSubview(self.makeSwitchRow(title: "Плавающее видео‑окно", subtitle: "Лёгкая иконка поверх чатов для YouTube и браузера. Можно просить Grok включить видео или открыть сайт.", control: self.floatingVideoSwitch))
            stack.addArrangedSubview(self.makeButton(title: "Открыть YouTube / Браузер", action: #selector(self.openFloatingVideoPressed)))
            stack.addArrangedSubview(self.makeHeader("Плагины"))
            stack.addArrangedSubview(self.makeButton(title: "Плагины (JavaScript)", action: #selector(self.pluginsPressed)))
            stack.addArrangedSubview(self.note("Плагины — локальные .js без сети и UI. Пример выключен по умолчанию."))
        }
        
        self.statusLabel.font = UIFont.preferredFont(forTextStyle: .footnote)
        self.statusLabel.textColor = UIColor.secondaryLabel
        self.statusLabel.numberOfLines = 0
        self.statusLabel.text = "Всё только на этом устройстве. Другие люди этого не видят."
        stack.addArrangedSubview(self.statusLabel)
    }
    
    private func makeHeader(_ text: String) -> UILabel {
        let header = UILabel()
        header.text = text
        header.font = UIFont.preferredFont(forTextStyle: .headline)
        header.textColor = .white
        header.numberOfLines = 0
        return header
    }
    
    private func note(_ text: String) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = UIFont.preferredFont(forTextStyle: .footnote)
        label.textColor = UIColor.secondaryLabel
        label.numberOfLines = 0
        return label
    }
    
    private func makeSwitchRow(title: String, subtitle: String, control: UISwitch) -> UIView {
        let titleLabel = UILabel()
        titleLabel.text = title
        titleLabel.font = UIFont.preferredFont(forTextStyle: .body)
        titleLabel.textColor = .white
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
        field.overrideUserInterfaceStyle = .dark
    }
    
    private func makeButton(title: String, action: Selector) -> UIButton {
        let button = UIButton(type: .system)
        button.setTitle(title, for: .normal)
        button.contentHorizontalAlignment = .leading
        button.titleLabel?.numberOfLines = 0
        button.addTarget(self, action: action, for: .touchUpInside)
        return button
    }
    
    private static func format(_ value: Double) -> String {
        if value.truncatingRemainder(dividingBy: 1.0) == 0.0 {
            return String(Int64(value))
        } else {
            return String(value)
        }
    }
    
    @objc private func ghostChanged() {
        EblanGhostMode.isEnabled = self.ghostSwitch.isOn
        self.statusLabel.text = "Режим призрака \(self.ghostSwitch.isOn ? "включён" : "выключен")."
    }

    @objc private func hideAuthChanged() {
        EblanHiddenChats.requireAuth = self.hideAuthSwitch.isOn
    }
    
    @objc private func saveRevealCodePressed() {
        let code = self.revealCodeField.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        EblanHiddenChats.revealCode = code.isEmpty ? "1337" : code
        self.statusLabel.text = "Код сохранён: \(EblanHiddenChats.revealCode)"
    }
    
    @objc private func lockHiddenPressed() {
        EblanHiddenChats.sessionUnlocked = false
        NotificationCenter.default.post(name: EblanHiddenChats.changedNotification, object: nil)
    }
    
    @objc private func antiMisclickChanged() {
        EblanChatExtras.antiMisclick = self.antiMisclickSwitch.isOn
    }
    
    @objc private func fwdNoAuthorChanged() {
        EblanChatExtras.forwardWithoutAuthorQuick = self.fwdNoAuthorSwitch.isOn
    }
    
    @objc private func massMentionChanged() {
        EblanChatExtras.massMentionAll = self.massMentionSwitch.isOn
    }
    
    @objc private func hideCallsChanged() {
        EblanTabBarPrefs.hideCalls = self.hideCallsSwitch.isOn
    }
    
    @objc private func hideContactsChanged() {
        EblanTabBarPrefs.hideContacts = self.hideContactsSwitch.isOn
    }
    
    @objc private func grokModePressed() {
        let current = EblanGrokPersona.mode
        let sheet = UIAlertController(title: "Режим Grok", message: "Сейчас: \(current.title)", preferredStyle: .actionSheet)
        for mode in EblanGrokMode.allCases {
            sheet.addAction(UIAlertAction(title: (mode == current ? "✓ " : "") + mode.title, style: .default, handler: { [weak self] _ in
                EblanGrokPersona.mode = mode
                self?.grokModeButton?.setTitle("Режим Grok: \(mode.title)", for: .normal)
                if mode == .custom && EblanGrokPersona.customPrompt.isEmpty {
                    self?.statusLabel.text = "Свой промпт пуст: открой Grok → меню → «System prompt»."
                }
            }))
        }
        sheet.addAction(UIAlertAction(title: "Отмена", style: .cancel, handler: nil))
        if let popover = sheet.popoverPresentationController {
            let anchor: UIView = self.grokModeButton ?? self.view
            popover.sourceView = anchor
            popover.sourceRect = anchor.bounds
        }
        self.present(sheet, animated: true, completion: nil)
    }

    
    @objc private func keepDeletedChanged() {
        UserDefaults.standard.set(self.keepDeletedSwitch.isOn, forKey: "eblan_keep_deleted")
    }
    
    @objc private func saveDeletedToSavedChanged() {
        EblanFeatures.antiDeleteSaveToSaved = self.saveDeletedToSavedSwitch.isOn
    }
    
    @objc private func saveEditHistoryChanged() {
        EblanFeatures.saveEditHistory = self.saveEditHistorySwitch.isOn
    }
    
    @objc private func ghostHideTypingChanged() {
        EblanFeatures.ghostHideTyping = self.ghostHideTypingSwitch.isOn
    }
    
    @objc private func ghostForceOfflineChanged() {
        EblanFeatures.ghostForceOffline = self.ghostForceOfflineSwitch.isOn
    }
    
    @objc private func defensePromptPressed() {
        let alert = UIAlertController(title: "Свой промпт для «Защиты»", message: "Оставь пустым, чтобы использовать встроенный промпт.", preferredStyle: .alert)
        alert.addTextField { field in
            field.placeholder = "Встроенный"
            field.text = EblanFeatures.defenseCustomPrompt
        }
        alert.addAction(UIAlertAction(title: "Отмена", style: .cancel))
        alert.addAction(UIAlertAction(title: "Сбросить", style: .destructive, handler: { [weak self] _ in
            EblanFeatures.defenseCustomPrompt = ""
            self?.statusLabel.text = "Промпт «Защиты»: встроенный."
        }))
        alert.addAction(UIAlertAction(title: "Сохранить", style: .default, handler: { [weak self, weak alert] _ in
            EblanFeatures.defenseCustomPrompt = alert?.textFields?.first?.text ?? ""
            self?.statusLabel.text = "Промпт «Защиты» сохранён. Переоткрой раздел, чтобы увидеть его."
        }))
        self.present(alert, animated: true)
    }
    
    @objc private func ghostDontReadChanged() {
        EblanFeatures.ghostDontReadMessages = self.ghostDontReadSwitch.isOn
    }
    
    @objc private func saveProtectedChanged() {
        EblanFeatures.saveProtectedMedia = self.saveProtectedSwitch.isOn
        self.statusLabel.text = "Сохранено. Переоткрой галерею/чат, если кнопки не появились сразу."
    }
    
    @objc private func premiumChanged() {
        EblanFeatures.premiumVisual = self.premiumSwitch.isOn
        self.statusLabel.text = "Сохранено. Перезапусти приложение, чтобы вид Premium обновился везде."
    }
    
    @objc private func grokPressed() {
        EblanGrokPresent.presentChats(context: self.context, from: self)
    }
    
    @objc private func pluginsPressed() {
        self.navigationController?.pushViewController(EblanPluginsViewController(style: .insetGrouped), animated: true)
    }
    
    private func chooseGift(for peerId: Int64?, name: String) {
        guard let peerId = peerId else {
            self.statusLabel.text = "Сначала открой нужный профиль, потом вернись сюда."
            return
        }
        let alert = UIAlertController(title: "Подарок для: \(name)", message: "Видно только тебе", preferredStyle: .alert)
        for emoji in EblanFeatures.availableGiftEmoji {
            alert.addAction(UIAlertAction(title: emoji, style: .default, handler: { [weak self] _ in
                let gift = EblanLocalGift(id: UUID().uuidString, emoji: emoji, title: emoji, slug: nil, fragmentUrl: nil, uniqueGiftData: nil, createdAt: Int32(Date().timeIntervalSince1970))
                EblanLocalGifts.add(gift, peerId: peerId)
                self?.statusLabel.text = "Подарено \(emoji) → \(name). Открой профиль заново."
            }))
        }
        alert.addAction(UIAlertAction(title: "Отмена", style: .cancel, handler: nil))
        self.present(alert, animated: true, completion: nil)
    }
    
    @objc private func giftSelfPressed() {
        self.chooseGift(for: EblanFeatures.ownPeerId, name: "я")
    }
    
    @objc private func giftLastPressed() {
        self.chooseGift(for: EblanFeatures.lastOpenedPeerId, name: EblanFeatures.lastOpenedPeerTitle ?? "профиль")
    }
    
    @objc private func clearSelfGiftsPressed() {
        if let peerId = EblanFeatures.ownPeerId {
            EblanLocalGifts.clear(peerId: peerId)
        }
        self.statusLabel.text = "Мои подарки убраны. Переоткрой профиль."
    }
    
    @objc private func clearLastGiftsPressed() {
        if let peerId = EblanFeatures.lastOpenedPeerId {
            EblanLocalGifts.clear(peerId: peerId)
        }
        self.statusLabel.text = "Подарки убраны. Переоткрой профиль."
    }
    
    @objc private func fragmentSelfPressed() {
        self.giveFragmentGift(peerId: EblanFeatures.ownPeerId, name: "я")
    }
    
    @objc private func fragmentLastPressed() {
        self.giveFragmentGift(peerId: EblanFeatures.lastOpenedPeerId, name: EblanFeatures.lastOpenedPeerTitle ?? "профиль")
    }
    
    private func giveFragmentGift(peerId: Int64?, name: String) {
        guard let peerId = peerId else {
            self.statusLabel.text = "Сначала открой нужный профиль."
            return
        }
        guard let slug = EblanLocalGifts.parseFragmentSlug(self.fragmentField.text ?? "") else {
            self.statusLabel.text = "Вставь ссылку fragment.com/gift/… или t.me/nft/… или slug."
            return
        }
        guard let context = self.context else {
            let gift = EblanLocalGift(id: UUID().uuidString, emoji: "🎁", title: slug, slug: slug, fragmentUrl: self.fragmentField.text, uniqueGiftData: nil, createdAt: Int32(Date().timeIntervalSince1970))
            EblanLocalGifts.add(gift, peerId: peerId)
            self.statusLabel.text = "Сохранён slug \(slug) → \(name)."
            return
        }
        self.statusLabel.text = "Загружаю подарок \(slug)…"
        self.disposable?.dispose()
        self.disposable = (context.engine.payments.getUniqueStarGift(slug: slug)
        |> map { Optional($0) }
        |> `catch` { _ -> Signal<StarGift.UniqueGift?, NoError> in
            return .single(nil)
        }
        |> deliverOnMainQueue).start(next: { [weak self] unique in
            guard let self = self else { return }
            if let unique = unique {
                let data = try? JSONEncoder().encode(unique)
                let gift = EblanLocalGift(id: UUID().uuidString, emoji: "🎁", title: "\(unique.title) #\(unique.number)", slug: unique.slug.isEmpty ? slug : unique.slug, fragmentUrl: self.fragmentField.text, uniqueGiftData: data, createdAt: Int32(Date().timeIntervalSince1970))
                EblanLocalGifts.add(gift, peerId: peerId)
                self.statusLabel.text = "Подарок \(gift.title) → \(name). Открой вкладку «Подарки» на профиле."
            } else {
                let gift = EblanLocalGift(id: UUID().uuidString, emoji: "🎁", title: slug, slug: slug, fragmentUrl: self.fragmentField.text, uniqueGiftData: nil, createdAt: Int32(Date().timeIntervalSince1970))
                EblanLocalGifts.add(gift, peerId: peerId)
                self.statusLabel.text = "Не удалось скачать с сервера. Сохранён slug \(slug)."
            }
        })
    }
    
    private func presentImagePicker(purpose: EblanPickerPurpose) {
        self.pickerPurpose = purpose
        var configuration = PHPickerConfiguration()
        configuration.selectionLimit = 1
        configuration.filter = PHPickerFilter.images
        let picker = PHPickerViewController(configuration: configuration)
        picker.delegate = self
        self.present(picker, animated: true, completion: nil)
    }
    
    @objc private func avatarLastPressed() {
        guard let peerId = EblanFeatures.lastOpenedPeerId else {
            self.statusLabel.text = "Сначала открой нужный профиль или чат."
            return
        }
        self.presentImagePicker(purpose: .avatar(peerId))
    }
    
    @objc private func avatarSelfPressed() {
        guard let peerId = EblanFeatures.ownPeerId else {
            return
        }
        self.presentImagePicker(purpose: .avatar(peerId))
    }
    
    private func removeAvatar(_ peerId: Int64?) {
        if let peerId = peerId, let url = EblanFeatures.avatarOverrideUrl(rawPeerId: peerId) {
            try? FileManager.default.removeItem(at: url)
        }
        self.statusLabel.text = "Аватар возвращён. Перезапусти приложение."
    }
    
    @objc private func removeAvatarLastPressed() {
        self.removeAvatar(EblanFeatures.lastOpenedPeerId)
    }
    
    @objc private func removeAvatarSelfPressed() {
        self.removeAvatar(EblanFeatures.ownPeerId)
    }
    
    @objc private func pickUIBackgroundPressed() {
        self.presentImagePicker(purpose: .uiBackground)
    }

    @objc private func pickUIBackgroundVideoPressed() {
        self.pickerPurpose = .uiBackgroundVideo
        var configuration = PHPickerConfiguration()
        configuration.selectionLimit = 1
        configuration.filter = PHPickerFilter.videos
        let picker = PHPickerViewController(configuration: configuration)
        picker.delegate = self
        self.present(picker, animated: true, completion: nil)
    }

    @objc private func removeUIBackgroundVideoPressed() {
        EblanUIBackground.removeVideoFiles()
        NotificationCenter.default.post(name: EblanUIBackground.changedNotification, object: nil)
        self.statusLabel.text = "Видеофон убран."
    }
    
    @objc private func removeUIBackgroundPressed() {
        EblanUIBackground.removeAllFiles()
        NotificationCenter.default.post(name: EblanUIBackground.changedNotification, object: nil)
        self.statusLabel.text = "Фон убран."
    }
    
    @objc private func backgroundAlphaChanged() {
        EblanFeatures.uiBackgroundAlpha = Double(self.backgroundAlphaSlider.value)
        NotificationCenter.default.post(name: EblanUIBackground.changedNotification, object: nil)
    }

    @objc private func floatingVideoChanged() {
        EblanFloatingVideoManager.isEnabled = self.floatingVideoSwitch.isOn
        self.statusLabel.text = self.floatingVideoSwitch.isOn ? "Плавающее окно включено." : "Плавающее окно выключено."
    }

    @objc private func openFloatingVideoPressed() {
        self.floatingVideoSwitch.isOn = true
        EblanFloatingVideoManager.shared.openExpanded()
    }
    
    private static func scaledImage(_ image: UIImage, maxSide: CGFloat, square: Bool) -> UIImage {
        let size = image.size
        guard size.width > 0.0, size.height > 0.0 else {
            return image
        }
        var cropRect = CGRect(origin: CGPoint(), size: size)
        if square {
            let side = min(size.width, size.height)
            cropRect = CGRect(x: (size.width - side) / 2.0, y: (size.height - side) / 2.0, width: side, height: side)
        }
        let scale = min(1.0, maxSide / max(cropRect.width, cropRect.height))
        let targetSize = CGSize(width: floor(cropRect.width * scale), height: floor(cropRect.height * scale))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
        return renderer.image { _ in
            image.draw(in: CGRect(x: -cropRect.minX * scale, y: -cropRect.minY * scale, width: size.width * scale, height: size.height * scale))
        }
    }
    
    @objc private func addBubblePressed() {
        self.presentImagePicker(purpose: .bubble)
    }
    
    @objc private func clearBubblesPressed() {
        EblanFloatingBubbles.clear()
        self.statusLabel.text = "Пузырьки убраны. Открой профиль заново."
    }
    
    @objc private func pickPlayerBackgroundPressed() {
        self.presentImagePicker(purpose: .playerBackground)
    }
    
    @objc private func removePlayerBackgroundPressed() {
        if let url = EblanPlayerStyle.backgroundUrl() {
            try? FileManager.default.removeItem(at: url)
        }
        NotificationCenter.default.post(name: EblanPlayerStyle.changedNotification, object: nil)
        self.statusLabel.text = "Фон проигрывателя убран."
    }
    
    @objc private func saveAccentPressed() {
        let text = self.accentField.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if text.isEmpty {
            EblanPlayerStyle.accentHex = nil
            self.statusLabel.text = "Акцент сброшен."
            return
        }
        if EblanPlayerStyle.color(from: text) == nil {
            self.statusLabel.text = "Нужен цвет вида #A855F7."
            return
        }
        EblanPlayerStyle.accentHex = text
        self.statusLabel.text = "Акцент сохранён. Открой плеер заново."
    }
    
    @objc private func resetAccentPressed() {
        EblanPlayerStyle.accentHex = nil
        self.accentField.text = nil
        self.statusLabel.text = "Акцент сброшен."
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
        self.statusLabel.text = "Сохранено. Открой профиль заново."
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
        EblanSettingsSectionController.removeBackgroundFiles()
        self.statusLabel.text = "Фон убран. Открой профиль заново."
    }
    
    @objc private func pickBackgroundPressed() {
        self.pickerPurpose = .profileBackground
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
        let purpose = self.pickerPurpose
        switch purpose {
        case .profileBackground:
            break
        case .uiBackgroundVideo:
            if provider.hasItemConformingToTypeIdentifier(UTType.movie.identifier) {
                provider.loadFileRepresentation(forTypeIdentifier: UTType.movie.identifier) { [weak self] url, _ in
                    var success = false
                    if let url = url {
                        let ext = url.pathExtension.lowercased() == "mp4" ? "mp4" : "mov"
                        EblanUIBackground.removeAllFiles()
                        if let destination = EblanUIBackground.videoDestinationUrl(ext: ext) {
                            success = (try? FileManager.default.copyItem(at: url, to: destination)) != nil
                        }
                    }
                    let succeeded = success
                    DispatchQueue.main.async {
                        if succeeded {
                            NotificationCenter.default.post(name: EblanUIBackground.changedNotification, object: nil)
                        }
                        self?.statusLabel.text = succeeded ? "Видеофон установлен." : "Не удалось сохранить видео."
                    }
                }
            }
            return
        case .avatar, .uiBackground, .playerBackground, .bubble:
            guard provider.canLoadObject(ofClass: UIImage.self) else {
                return
            }
            provider.loadObject(ofClass: UIImage.self) { [weak self] object, _ in
                var success = false
                if let image = object as? UIImage {
                    switch purpose {
                    case let .avatar(peerId):
                        let scaled = EblanSettingsSectionController.scaledImage(image, maxSide: 640.0, square: true)
                        if let url = EblanFeatures.avatarOverrideUrl(rawPeerId: peerId), let data = scaled.jpegData(compressionQuality: 0.9) {
                            success = (try? data.write(to: url, options: .atomic)) != nil
                        }
                    case .uiBackground:
                        let scaled = EblanSettingsSectionController.scaledImage(image, maxSide: 1600.0, square: false)
                        if let url = EblanFeatures.uiBackgroundUrl(), let data = scaled.jpegData(compressionQuality: 0.85) {
                            EblanUIBackground.removeVideoFiles()
                            success = (try? data.write(to: url, options: .atomic)) != nil
                            if success {
                                DispatchQueue.main.async {
                                    NotificationCenter.default.post(name: EblanUIBackground.changedNotification, object: nil)
                                }
                            }
                        }
                    case .playerBackground:
                        let scaled = EblanSettingsSectionController.scaledImage(image, maxSide: 1600.0, square: false)
                        if let url = EblanPlayerStyle.backgroundUrl(), let data = scaled.jpegData(compressionQuality: 0.85) {
                            success = (try? data.write(to: url, options: .atomic)) != nil
                            if success {
                                NotificationCenter.default.post(name: EblanPlayerStyle.changedNotification, object: nil)
                            }
                        }
                    case .bubble:
                        success = EblanFloatingBubbles.add(image: image)
                    case .profileBackground, .uiBackgroundVideo:
                        break
                    }
                }
                let succeeded = success
                DispatchQueue.main.async {
                    self?.statusLabel.text = succeeded ? "Фото сохранено." : "Не удалось сохранить фото."
                }
            }
            return
        }
        if provider.hasItemConformingToTypeIdentifier(UTType.movie.identifier) {
            provider.loadFileRepresentation(forTypeIdentifier: UTType.movie.identifier) { [weak self] url, _ in
                var success = false
                if let url = url {
                    let ext = url.pathExtension.lowercased() == "mp4" ? "mp4" : "mov"
                    EblanSettingsSectionController.removeBackgroundFiles()
                    let destination = supportUrl.appendingPathComponent("eblan-profile-bg." + ext)
                    success = (try? FileManager.default.copyItem(at: url, to: destination)) != nil
                }
                DispatchQueue.main.async {
                    self?.statusLabel.text = success ? "Видео-фон выбран." : "Не удалось сохранить видео."
                }
            }
        } else if provider.canLoadObject(ofClass: UIImage.self) {
            provider.loadObject(ofClass: UIImage.self) { [weak self] object, _ in
                var success = false
                if let image = object as? UIImage, let data = image.jpegData(compressionQuality: 0.9) {
                    EblanSettingsSectionController.removeBackgroundFiles()
                    let destination = supportUrl.appendingPathComponent("eblan-profile-bg.jpg")
                    success = (try? data.write(to: destination)) != nil
                }
                DispatchQueue.main.async {
                    self?.statusLabel.text = success ? "Фото-фон выбран." : "Не удалось сохранить фото."
                }
            }
        }
    }
    
    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        textField.resignFirstResponder()
        return true
    }
}

enum EblanPickerPurpose {
    case profileBackground
    case avatar(Int64)
    case uiBackground
    case uiBackgroundVideo
    case playerBackground
    case bubble
}
