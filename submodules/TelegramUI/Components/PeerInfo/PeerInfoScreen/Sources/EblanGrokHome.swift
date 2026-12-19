import Foundation
import UIKit
import Display
import TelegramCore
import SwiftSignalKit
import AccountContext
import PhotosUI

// MARK: - API

/// EblanGramm: xAI chat completions shared by the Grok home and chat analysis.
enum EblanGrokAPI {
    static let baseSystemPrompt = "You are Grok, a helpful assistant inside the EblanGramm Telegram client. Answer in the user's language. When the user asks to play, watch, open, or search something on YouTube or in the browser/web (for example \"включи на ютубе ...\", \"найди на ютубе ...\", \"открой в браузере ...\", \"открой сайт ...\"), reply briefly and append ONE command tag at the very end of your message: [EBLAN_YOUTUBE: <exact search query or https:// URL>] or [EBLAN_BROWSER: <exact search query or https:// URL>]. Only include a tag when the user actually wants to open YouTube or a website/browser."
    
    static func complete(messages: [[String: String]], completion: @escaping (String?, String?) -> Void) {
        guard let apiKey = EblanGrokSettings.apiKey() else {
            completion(nil, "Нет API-ключа xAI. Открой меню → «Настроить» → «API-ключ xAI».")
            return
        }
        guard let url = URL(string: "https://api.x.ai/v1/chat/completions") else {
            completion(nil, "Неверный адрес API")
            return
        }
        let payload: [String: Any] = [
            "model": EblanGrokSettings.model,
            "messages": messages,
            "stream": false
        ]
        guard let body = try? JSONSerialization.data(withJSONObject: payload, options: []) else {
            completion(nil, "Не удалось собрать запрос")
            return
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 180.0
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer " + apiKey, forHTTPHeaderField: "Authorization")
        request.httpBody = body
        let task = URLSession.shared.dataTask(with: request) { data, response, error in
            var answer: String?
            var failure: String?
            let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
            if let error = error {
                failure = "Сеть: \(error.localizedDescription)"
            } else if let data = data, let json = (try? JSONSerialization.jsonObject(with: data, options: [])) as? [String: Any] {
                if let choices = json["choices"] as? [[String: Any]], let message = choices.first?["message"] as? [String: Any], let content = message["content"] as? String {
                    answer = content
                } else if let errorObject = json["error"] as? [String: Any], let message = errorObject["message"] as? String {
                    failure = "Ошибка \(statusCode): \(message)"
                } else if let message = json["error"] as? String {
                    failure = "Ошибка \(statusCode): \(message)"
                } else {
                    failure = "Ошибка \(statusCode): непонятный ответ"
                }
            } else {
                failure = "Ошибка \(statusCode): пустой ответ"
            }
            let finalAnswer = answer
            let finalFailure = failure
            DispatchQueue.main.async {
                completion(finalAnswer, finalFailure)
            }
        }
        task.resume()
    }
}

// MARK: - Wallpapers

/// Per-mode wallpapers: bundled defaults for Цундере / Фембойчик / Астольфо, user override per mode (PHPicker).
enum EblanGrokWallpaper {
    static let changedNotification = Notification.Name("EblanGrokWallpaperChanged")
    private static var cache: [String: UIImage] = [:]
    
    static func bundledName(for mode: EblanGrokMode) -> String? {
        switch mode {
        case .tsundere:
            return "EblanGrokBg_tsundere"
        case .femboy:
            return "EblanGrokBg_femboy"
        case .astolfo:
            return "EblanGrokBg_astolfo"
        case .normal, .custom:
            return nil
        }
    }
    
    static func bundledImage(for mode: EblanGrokMode) -> UIImage? {
        guard let name = bundledName(for: mode) else {
            return nil
        }
        if let image = cache[name] {
            return image
        }
        guard let path = Bundle.main.path(forResource: name, ofType: "jpg"), let image = UIImage(contentsOfFile: path) else {
            return nil
        }
        cache[name] = image
        return image
    }
    
    static func hasOverride(for mode: EblanGrokMode) -> Bool {
        guard let url = EblanGrokStore.modeBackgroundUrl(mode: mode.rawValue) else {
            return false
        }
        return FileManager.default.fileExists(atPath: url.path)
    }
    
    /// Custom chat background (legacy, per chat) > custom per-mode wallpaper > bundled mode wallpaper > none.
    static func image(for mode: EblanGrokMode, chat: EblanGrokStore.Chat?) -> UIImage? {
        if let chat = chat, chat.hasCustomBackground, let url = EblanGrokStore.backgroundUrl(chatId: chat.id), FileManager.default.fileExists(atPath: url.path), let image = UIImage(contentsOfFile: url.path) {
            return image
        }
        if let url = EblanGrokStore.modeBackgroundUrl(mode: mode.rawValue), FileManager.default.fileExists(atPath: url.path), let image = UIImage(contentsOfFile: url.path) {
            return image
        }
        return bundledImage(for: mode)
    }
    
    static func setOverride(_ image: UIImage, mode: EblanGrokMode, completion: @escaping (Bool) -> Void) {
        guard let url = EblanGrokStore.modeBackgroundUrl(mode: mode.rawValue) else {
            completion(false)
            return
        }
        DispatchQueue.global(qos: .userInitiated).async {
            let maxSide: CGFloat = 1800.0
            let size = image.size
            let scale = min(1.0, maxSide / max(size.width, size.height, 1.0))
            let target = CGSize(width: max(1.0, floor(size.width * scale)), height: max(1.0, floor(size.height * scale)))
            let format = UIGraphicsImageRendererFormat.default()
            format.scale = 1.0
            let renderer = UIGraphicsImageRenderer(size: target, format: format)
            let scaled = renderer.image { _ in
                image.draw(in: CGRect(origin: .zero, size: target))
            }
            let ok = (try? scaled.jpegData(compressionQuality: 0.85)?.write(to: url, options: .atomic)) != nil
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: EblanGrokWallpaper.changedNotification, object: nil)
                completion(ok)
            }
        }
    }
    
    static func resetOverride(mode: EblanGrokMode, chatId: String?) {
        if let url = EblanGrokStore.modeBackgroundUrl(mode: mode.rawValue) {
            try? FileManager.default.removeItem(at: url)
        }
        if let chatId = chatId {
            var chats = EblanGrokStore.loadChats()
            if let index = chats.firstIndex(where: { $0.id == chatId }), chats[index].hasCustomBackground {
                chats[index].hasCustomBackground = false
                EblanGrokStore.saveChats(chats)
                if let url = EblanGrokStore.backgroundUrl(chatId: chatId) {
                    try? FileManager.default.removeItem(at: url)
                }
            }
        }
        NotificationCenter.default.post(name: changedNotification, object: nil)
    }
}

// MARK: - Shared UI helpers

enum EblanGrokUI {
    static let background = UIColor.black
    static let surface = UIColor(white: 0.13, alpha: 1.0)
    static let pill = UIColor(white: 0.16, alpha: 1.0)
    static let accent = UIColor(red: 0.27, green: 0.56, blue: 1.0, alpha: 1.0)
    static let secondary = UIColor(white: 0.6, alpha: 1.0)
    
    static func symbol(_ names: [String], size: CGFloat = 18.0, weight: UIImage.SymbolWeight = .regular) -> UIImage? {
        let config = UIImage.SymbolConfiguration(pointSize: size, weight: weight)
        for name in names {
            if let image = UIImage(systemName: name, withConfiguration: config) {
                return image
            }
        }
        return nil
    }
    
    static func roundButton(_ names: [String], size: CGFloat = 44.0) -> UIButton {
        let button = UIButton(type: .system)
        button.translatesAutoresizingMaskIntoConstraints = false
        button.setImage(symbol(names, size: 17.0, weight: .medium), for: .normal)
        button.tintColor = .white
        button.backgroundColor = pill
        button.layer.cornerRadius = size / 2.0
        button.clipsToBounds = true
        NSLayoutConstraint.activate([
            button.widthAnchor.constraint(equalToConstant: size),
            button.heightAnchor.constraint(equalToConstant: size)
        ])
        return button
    }
    
    static func modeTitle(_ mode: EblanGrokMode) -> NSAttributedString {
        let result = NSMutableAttributedString(string: "✦ ", attributes: [
            .foregroundColor: accent,
            .font: UIFont.systemFont(ofSize: 16.0, weight: .semibold)
        ])
        result.append(NSAttributedString(string: mode.title, attributes: [
            .foregroundColor: UIColor.white,
            .font: UIFont.systemFont(ofSize: 16.0, weight: .semibold)
        ]))
        return result
    }
    
    static func styleDark(_ controller: UIViewController) {
        controller.overrideUserInterfaceStyle = .dark
        controller.navigationController?.navigationBar.tintColor = .white
        controller.navigationController?.navigationBar.titleTextAttributes = [.foregroundColor: UIColor.white]
    }
    
    static func presentModePicker(from controller: UIViewController, sourceView: UIView?, customPromptRequested: @escaping () -> Void) {
        let current = EblanGrokPersona.mode
        let sheet = UIAlertController(title: "Режим Grok", message: "Сейчас: \(current.title)", preferredStyle: .actionSheet)
        for mode in EblanGrokMode.allCases {
            let title = (mode == current ? "✓ " : "") + mode.title
            sheet.addAction(UIAlertAction(title: title, style: .default, handler: { _ in
                EblanGrokPersona.mode = mode
                if mode == .custom && EblanGrokPersona.customPrompt.isEmpty {
                    customPromptRequested()
                }
            }))
        }
        sheet.addAction(UIAlertAction(title: "Отмена", style: .cancel, handler: nil))
        if let popover = sheet.popoverPresentationController {
            let anchor: UIView = sourceView ?? controller.view
            popover.sourceView = anchor
            popover.sourceRect = anchor.bounds
        }
        controller.present(sheet, animated: true, completion: nil)
    }
}

// MARK: - Bubble cell

private final class EblanGrokBubbleCell: UITableViewCell {
    static let reuseId = "EblanGrokBubbleCell"
    
    let bubble = UIView()
    let label = UILabel()
    private var userConstraints: [NSLayoutConstraint] = []
    private var assistantConstraints: [NSLayoutConstraint] = []
    
    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        self.backgroundColor = .clear
        self.contentView.backgroundColor = .clear
        self.selectionStyle = .none
        
        self.bubble.translatesAutoresizingMaskIntoConstraints = false
        self.bubble.layer.cornerRadius = 20.0
        self.bubble.clipsToBounds = true
        self.contentView.addSubview(self.bubble)
        
        self.label.translatesAutoresizingMaskIntoConstraints = false
        self.label.numberOfLines = 0
        self.label.font = UIFont.systemFont(ofSize: 17.0)
        self.label.textColor = .white
        self.bubble.addSubview(self.label)
        
        NSLayoutConstraint.activate([
            self.bubble.topAnchor.constraint(equalTo: self.contentView.topAnchor, constant: 6.0),
            self.bubble.bottomAnchor.constraint(equalTo: self.contentView.bottomAnchor, constant: -6.0),
            self.label.topAnchor.constraint(equalTo: self.bubble.topAnchor, constant: 10.0),
            self.label.bottomAnchor.constraint(equalTo: self.bubble.bottomAnchor, constant: -10.0),
            self.label.leadingAnchor.constraint(equalTo: self.bubble.leadingAnchor, constant: 14.0),
            self.label.trailingAnchor.constraint(equalTo: self.bubble.trailingAnchor, constant: -14.0)
        ])
        self.userConstraints = [
            self.bubble.trailingAnchor.constraint(equalTo: self.contentView.trailingAnchor, constant: -14.0),
            self.bubble.leadingAnchor.constraint(greaterThanOrEqualTo: self.contentView.leadingAnchor, constant: 64.0)
        ]
        self.assistantConstraints = [
            self.bubble.leadingAnchor.constraint(equalTo: self.contentView.leadingAnchor, constant: 4.0),
            self.bubble.trailingAnchor.constraint(lessThanOrEqualTo: self.contentView.trailingAnchor, constant: -4.0)
        ]
    }
    
    required init?(coder: NSCoder) {
        return nil
    }
    
    func configure(text: String, isUser: Bool, isNotice: Bool) {
        self.label.text = text
        NSLayoutConstraint.deactivate(self.userConstraints + self.assistantConstraints)
        if isUser {
            NSLayoutConstraint.activate(self.userConstraints)
            self.bubble.backgroundColor = UIColor(white: 0.2, alpha: 0.92)
            self.label.textColor = .white
            self.label.font = UIFont.systemFont(ofSize: 17.0)
        } else {
            NSLayoutConstraint.activate(self.assistantConstraints)
            self.bubble.backgroundColor = .clear
            self.label.textColor = isNotice ? EblanGrokUI.secondary : .white
            self.label.font = isNotice ? UIFont.italicSystemFont(ofSize: 15.0) : UIFont.systemFont(ofSize: 17.0)
        }
    }
}

// MARK: - Home (tab + settings)

/// EblanGramm v7: single Grok screen used by the Grok tab and by Settings → Grok.
final class EblanGrokHomeViewController: UIViewController, UITableViewDataSource, UITableViewDelegate, UITextFieldDelegate, PHPickerViewControllerDelegate {
    private enum Row {
        case user(String)
        case assistant(String)
        case notice(String)
        case typing
    }
    
    private enum PickerPurpose {
        case analysis
        case summary
    }
    
    private let context: AccountContext?
    private let showsClose: Bool
    private var chat: EblanGrokStore.Chat?
    private var rows: [Row] = []
    private var isSending = false
    private var drawerOpen = false
    private var ownInitial = "Я"
    
    private let contentView = UIView()
    private let backgroundView = UIImageView()
    private let backgroundDim = UIView()
    private let menuButton = EblanGrokUI.roundButton(["line.2.horizontal", "line.horizontal.3"])
    private let modePill = UIControl()
    private let modeLabel = UILabel()
    private let newChatButton = EblanGrokUI.roundButton(["square.and.pencil"])
    private let infoLabel = UILabel()
    private let tableView = UITableView(frame: .zero, style: .plain)
    private let greetingLabel = UILabel()
    private let suggestionsStack = UIStackView()
    private let inputPill = UIView()
    private let plusButton = UIButton(type: .system)
    private let inputField = UITextField()
    private let micButton = UIButton(type: .system)
    private let sendButton = UIButton(type: .system)
    private var inputBottomConstraint: NSLayoutConstraint?
    private let contentOverlay = UIControl()
    
    private let drawerView = UIView()
    private let drawerHistoryStack = UIStackView()
    private let drawerModeValue = UILabel()
    private let avatarLabel = UILabel()
    
    private var historyDisposable: Disposable?
    private var peerDisposable: Disposable?
    
    init(context: AccountContext?, showsClose: Bool) {
        self.context = context
        self.showsClose = showsClose
        super.init(nibName: nil, bundle: nil)
    }
    
    required init?(coder: NSCoder) {
        return nil
    }
    
    deinit {
        NotificationCenter.default.removeObserver(self)
        self.historyDisposable?.dispose()
        self.peerDisposable?.dispose()
    }
    
    private var drawerWidth: CGFloat {
        return min(330.0, floor(self.view.bounds.width * 0.82))
    }
    
    override func viewDidLoad() {
        super.viewDidLoad()
        self.overrideUserInterfaceStyle = .dark
        self.view.backgroundColor = EblanGrokUI.background
        self.view.clipsToBounds = true
        
        self.buildDrawer()
        self.buildContent()
        
        NotificationCenter.default.addObserver(self, selector: #selector(self.keyboardWillChange(_:)), name: UIResponder.keyboardWillChangeFrameNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(self.keyboardWillChange(_:)), name: UIResponder.keyboardWillHideNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(self.personaChanged), name: EblanGrokPersona.changedNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(self.wallpaperChanged), name: EblanGrokWallpaper.changedNotification, object: nil)
        
        self.loadOwnInitial()
        self.refreshMode()
        self.reloadRows()
    }
    
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        self.navigationController?.setNavigationBarHidden(true, animated: animated)
        if let chat = self.chat {
            self.chat = EblanGrokStore.loadChats().first(where: { $0.id == chat.id })
            self.reloadRows()
        }
        self.reloadDrawer()
    }
    
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let bounds = self.view.bounds
        self.drawerView.frame = CGRect(x: 0.0, y: 0.0, width: self.drawerWidth, height: bounds.height)
        self.contentView.bounds = CGRect(origin: .zero, size: bounds.size)
        self.contentView.center = CGPoint(x: bounds.midX, y: bounds.midY)
        self.contentView.transform = self.drawerOpen ? CGAffineTransform(translationX: self.drawerWidth, y: 0.0) : .identity
    }
    
    // MARK: Content
    
    private func buildContent() {
        self.contentView.backgroundColor = EblanGrokUI.background
        self.contentView.clipsToBounds = true
        self.view.addSubview(self.contentView)
        
        self.backgroundView.translatesAutoresizingMaskIntoConstraints = false
        self.backgroundView.contentMode = .scaleAspectFill
        self.backgroundView.clipsToBounds = true
        self.backgroundView.isUserInteractionEnabled = false
        self.contentView.addSubview(self.backgroundView)
        
        self.backgroundDim.translatesAutoresizingMaskIntoConstraints = false
        self.backgroundDim.backgroundColor = UIColor(white: 0.0, alpha: 0.52)
        self.backgroundDim.isUserInteractionEnabled = false
        self.contentView.addSubview(self.backgroundDim)
        
        self.menuButton.addTarget(self, action: #selector(self.menuPressed), for: .touchUpInside)
        self.contentView.addSubview(self.menuButton)
        
        self.modePill.translatesAutoresizingMaskIntoConstraints = false
        self.modePill.backgroundColor = EblanGrokUI.pill
        self.modePill.layer.cornerRadius = 22.0
        self.modePill.clipsToBounds = true
        self.modePill.addTarget(self, action: #selector(self.modePillPressed), for: .touchUpInside)
        self.contentView.addSubview(self.modePill)
        self.modeLabel.translatesAutoresizingMaskIntoConstraints = false
        self.modeLabel.isUserInteractionEnabled = false
        self.modePill.addSubview(self.modeLabel)
        
        self.newChatButton.addTarget(self, action: #selector(self.newChatPressed), for: .touchUpInside)
        self.contentView.addSubview(self.newChatButton)
        
        self.infoLabel.translatesAutoresizingMaskIntoConstraints = false
        self.infoLabel.text = "История только на устройстве"
        self.infoLabel.font = UIFont.systemFont(ofSize: 12.0, weight: .medium)
        self.infoLabel.textColor = EblanGrokUI.accent
        self.contentView.addSubview(self.infoLabel)
        
        self.tableView.translatesAutoresizingMaskIntoConstraints = false
        self.tableView.backgroundColor = .clear
        self.tableView.separatorStyle = .none
        self.tableView.keyboardDismissMode = .interactive
        self.tableView.dataSource = self
        self.tableView.delegate = self
        self.tableView.rowHeight = UITableView.automaticDimension
        self.tableView.estimatedRowHeight = 60.0
        self.tableView.register(EblanGrokBubbleCell.self, forCellReuseIdentifier: EblanGrokBubbleCell.reuseId)
        self.tableView.contentInset = UIEdgeInsets(top: 8.0, left: 0.0, bottom: 8.0, right: 0.0)
        self.contentView.addSubview(self.tableView)
        
        self.greetingLabel.translatesAutoresizingMaskIntoConstraints = false
        self.greetingLabel.textAlignment = .center
        self.greetingLabel.numberOfLines = 0
        self.greetingLabel.textColor = .white
        self.greetingLabel.font = UIFont.systemFont(ofSize: 26.0, weight: .semibold)
        self.greetingLabel.isUserInteractionEnabled = false
        self.contentView.addSubview(self.greetingLabel)
        
        self.suggestionsStack.translatesAutoresizingMaskIntoConstraints = false
        self.suggestionsStack.axis = .vertical
        self.suggestionsStack.spacing = 2.0
        let suggestions: [([String], String, Selector)] = [
            (["pencil.line", "pencil"], "Напиши или отредактируй", #selector(self.suggestionWritePressed)),
            (["text.alignleft", "doc.plaintext"], "Пересказать чат", #selector(self.suggestionSummaryPressed)),
            (["lightbulb"], "Объясни простыми словами", #selector(self.suggestionExplainPressed))
        ]
        for (icons, title, action) in suggestions {
            self.suggestionsStack.addArrangedSubview(self.makeSuggestionRow(icons: icons, title: title, action: action))
        }
        self.contentView.addSubview(self.suggestionsStack)
        
        self.inputPill.translatesAutoresizingMaskIntoConstraints = false
        self.inputPill.backgroundColor = EblanGrokUI.pill
        self.inputPill.layer.cornerRadius = 26.0
        self.inputPill.clipsToBounds = true
        self.contentView.addSubview(self.inputPill)
        
        self.plusButton.translatesAutoresizingMaskIntoConstraints = false
        self.plusButton.setImage(EblanGrokUI.symbol(["plus"], size: 20.0, weight: .regular), for: .normal)
        self.plusButton.tintColor = .white
        self.plusButton.addTarget(self, action: #selector(self.plusPressed), for: .touchUpInside)
        self.inputPill.addSubview(self.plusButton)
        
        self.inputField.translatesAutoresizingMaskIntoConstraints = false
        self.inputField.borderStyle = .none
        self.inputField.textColor = .white
        self.inputField.font = UIFont.systemFont(ofSize: 17.0)
        self.inputField.attributedPlaceholder = NSAttributedString(string: "Спросить Grok", attributes: [.foregroundColor: EblanGrokUI.secondary])
        self.inputField.returnKeyType = .send
        self.inputField.delegate = self
        self.inputPill.addSubview(self.inputField)
        
        self.micButton.translatesAutoresizingMaskIntoConstraints = false
        self.micButton.setImage(EblanGrokUI.symbol(["mic"], size: 18.0, weight: .regular), for: .normal)
        self.micButton.tintColor = EblanGrokUI.secondary
        self.micButton.addTarget(self, action: #selector(self.micPressed), for: .touchUpInside)
        self.inputPill.addSubview(self.micButton)
        
        self.sendButton.translatesAutoresizingMaskIntoConstraints = false
        self.sendButton.setImage(EblanGrokUI.symbol(["arrow.up"], size: 17.0, weight: .bold), for: .normal)
        self.sendButton.tintColor = .white
        self.sendButton.backgroundColor = EblanGrokUI.accent
        self.sendButton.layer.cornerRadius = 19.0
        self.sendButton.clipsToBounds = true
        self.sendButton.addTarget(self, action: #selector(self.sendPressed), for: .touchUpInside)
        self.inputPill.addSubview(self.sendButton)
        
        self.contentOverlay.translatesAutoresizingMaskIntoConstraints = false
        self.contentOverlay.backgroundColor = UIColor(white: 0.0, alpha: 0.55)
        self.contentOverlay.alpha = 0.0
        self.contentOverlay.isHidden = true
        self.contentOverlay.addTarget(self, action: #selector(self.closeDrawer), for: .touchUpInside)
        self.contentView.addSubview(self.contentOverlay)
        
        let swipeOpen = UISwipeGestureRecognizer(target: self, action: #selector(self.openDrawerGesture))
        swipeOpen.direction = .right
        self.contentView.addGestureRecognizer(swipeOpen)
        let swipeClose = UISwipeGestureRecognizer(target: self, action: #selector(self.closeDrawer))
        swipeClose.direction = .left
        self.contentOverlay.addGestureRecognizer(swipeClose)
        
        let safe = self.contentView.safeAreaLayoutGuide
        let bottom = self.inputPill.bottomAnchor.constraint(equalTo: safe.bottomAnchor, constant: -8.0)
        self.inputBottomConstraint = bottom
        NSLayoutConstraint.activate([
            self.backgroundView.leadingAnchor.constraint(equalTo: self.contentView.leadingAnchor),
            self.backgroundView.trailingAnchor.constraint(equalTo: self.contentView.trailingAnchor),
            self.backgroundView.topAnchor.constraint(equalTo: self.contentView.topAnchor),
            self.backgroundView.bottomAnchor.constraint(equalTo: self.contentView.bottomAnchor),
            self.backgroundDim.leadingAnchor.constraint(equalTo: self.contentView.leadingAnchor),
            self.backgroundDim.trailingAnchor.constraint(equalTo: self.contentView.trailingAnchor),
            self.backgroundDim.topAnchor.constraint(equalTo: self.contentView.topAnchor),
            self.backgroundDim.bottomAnchor.constraint(equalTo: self.contentView.bottomAnchor),
            
            self.menuButton.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 14.0),
            self.menuButton.topAnchor.constraint(equalTo: safe.topAnchor, constant: 6.0),
            self.modePill.leadingAnchor.constraint(equalTo: self.menuButton.trailingAnchor, constant: 10.0),
            self.modePill.centerYAnchor.constraint(equalTo: self.menuButton.centerYAnchor),
            self.modePill.heightAnchor.constraint(equalToConstant: 44.0),
            self.modePill.trailingAnchor.constraint(lessThanOrEqualTo: self.newChatButton.leadingAnchor, constant: -10.0),
            self.modeLabel.leadingAnchor.constraint(equalTo: self.modePill.leadingAnchor, constant: 16.0),
            self.modeLabel.trailingAnchor.constraint(equalTo: self.modePill.trailingAnchor, constant: -16.0),
            self.modeLabel.centerYAnchor.constraint(equalTo: self.modePill.centerYAnchor),
            self.newChatButton.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -14.0),
            self.newChatButton.centerYAnchor.constraint(equalTo: self.menuButton.centerYAnchor),
            self.infoLabel.topAnchor.constraint(equalTo: self.menuButton.bottomAnchor, constant: 6.0),
            self.infoLabel.leadingAnchor.constraint(equalTo: self.menuButton.leadingAnchor, constant: 4.0),
            
            self.tableView.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 6.0),
            self.tableView.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -6.0),
            self.tableView.topAnchor.constraint(equalTo: self.infoLabel.bottomAnchor, constant: 4.0),
            self.tableView.bottomAnchor.constraint(equalTo: self.inputPill.topAnchor, constant: -6.0),
            
            self.greetingLabel.centerXAnchor.constraint(equalTo: self.contentView.centerXAnchor),
            self.greetingLabel.centerYAnchor.constraint(equalTo: self.tableView.centerYAnchor, constant: -50.0),
            self.greetingLabel.leadingAnchor.constraint(equalTo: self.contentView.leadingAnchor, constant: 28.0),
            self.greetingLabel.trailingAnchor.constraint(equalTo: self.contentView.trailingAnchor, constant: -28.0),
            
            self.suggestionsStack.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 14.0),
            self.suggestionsStack.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -14.0),
            self.suggestionsStack.bottomAnchor.constraint(equalTo: self.inputPill.topAnchor, constant: -10.0),
            
            self.inputPill.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 12.0),
            self.inputPill.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -12.0),
            self.inputPill.heightAnchor.constraint(equalToConstant: 52.0),
            bottom,
            self.plusButton.leadingAnchor.constraint(equalTo: self.inputPill.leadingAnchor, constant: 8.0),
            self.plusButton.centerYAnchor.constraint(equalTo: self.inputPill.centerYAnchor),
            self.plusButton.widthAnchor.constraint(equalToConstant: 36.0),
            self.plusButton.heightAnchor.constraint(equalToConstant: 36.0),
            self.inputField.leadingAnchor.constraint(equalTo: self.plusButton.trailingAnchor, constant: 4.0),
            self.inputField.centerYAnchor.constraint(equalTo: self.inputPill.centerYAnchor),
            self.inputField.heightAnchor.constraint(equalToConstant: 40.0),
            self.micButton.leadingAnchor.constraint(equalTo: self.inputField.trailingAnchor, constant: 4.0),
            self.micButton.centerYAnchor.constraint(equalTo: self.inputPill.centerYAnchor),
            self.micButton.widthAnchor.constraint(equalToConstant: 32.0),
            self.micButton.heightAnchor.constraint(equalToConstant: 32.0),
            self.sendButton.leadingAnchor.constraint(equalTo: self.micButton.trailingAnchor, constant: 4.0),
            self.sendButton.trailingAnchor.constraint(equalTo: self.inputPill.trailingAnchor, constant: -7.0),
            self.sendButton.centerYAnchor.constraint(equalTo: self.inputPill.centerYAnchor),
            self.sendButton.widthAnchor.constraint(equalToConstant: 38.0),
            self.sendButton.heightAnchor.constraint(equalToConstant: 38.0),
            
            self.contentOverlay.leadingAnchor.constraint(equalTo: self.contentView.leadingAnchor),
            self.contentOverlay.trailingAnchor.constraint(equalTo: self.contentView.trailingAnchor),
            self.contentOverlay.topAnchor.constraint(equalTo: self.contentView.topAnchor),
            self.contentOverlay.bottomAnchor.constraint(equalTo: self.contentView.bottomAnchor)
        ])
    }
    
    private func makeSuggestionRow(icons: [String], title: String, action: Selector) -> UIControl {
        let row = UIControl()
        row.translatesAutoresizingMaskIntoConstraints = false
        row.addTarget(self, action: action, for: .touchUpInside)
        let icon = UIImageView(image: EblanGrokUI.symbol(icons, size: 17.0, weight: .regular))
        icon.translatesAutoresizingMaskIntoConstraints = false
        icon.tintColor = .white
        icon.contentMode = .center
        icon.isUserInteractionEnabled = false
        row.addSubview(icon)
        let label = UILabel()
        label.translatesAutoresizingMaskIntoConstraints = false
        label.text = title
        label.textColor = .white
        label.font = UIFont.systemFont(ofSize: 17.0)
        label.isUserInteractionEnabled = false
        row.addSubview(label)
        NSLayoutConstraint.activate([
            row.heightAnchor.constraint(equalToConstant: 46.0),
            icon.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 6.0),
            icon.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 26.0),
            label.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 14.0),
            label.trailingAnchor.constraint(lessThanOrEqualTo: row.trailingAnchor, constant: -6.0),
            label.centerYAnchor.constraint(equalTo: row.centerYAnchor)
        ])
        return row
    }
    
    // MARK: Drawer
    
    private func makeDrawerRow(icons: [String], title: String, action: Selector, value: UILabel?) -> UIControl {
        let row = UIControl()
        row.translatesAutoresizingMaskIntoConstraints = false
        row.addTarget(self, action: action, for: .touchUpInside)
        let icon = UIImageView(image: EblanGrokUI.symbol(icons, size: 18.0, weight: .regular))
        icon.translatesAutoresizingMaskIntoConstraints = false
        icon.tintColor = .white
        icon.contentMode = .center
        icon.isUserInteractionEnabled = false
        row.addSubview(icon)
        let label = UILabel()
        label.translatesAutoresizingMaskIntoConstraints = false
        label.text = title
        label.textColor = .white
        label.font = UIFont.systemFont(ofSize: 17.0)
        label.numberOfLines = 1
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.8
        label.isUserInteractionEnabled = false
        row.addSubview(label)
        var constraints: [NSLayoutConstraint] = [
            row.heightAnchor.constraint(equalToConstant: 48.0),
            icon.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 4.0),
            icon.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 26.0),
            label.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 14.0),
            label.centerYAnchor.constraint(equalTo: row.centerYAnchor)
        ]
        if let value = value {
            value.translatesAutoresizingMaskIntoConstraints = false
            value.textColor = EblanGrokUI.accent
            value.font = UIFont.systemFont(ofSize: 14.0, weight: .medium)
            value.isUserInteractionEnabled = false
            value.setContentCompressionResistancePriority(.required, for: .horizontal)
            row.addSubview(value)
            constraints.append(value.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -4.0))
            constraints.append(value.centerYAnchor.constraint(equalTo: row.centerYAnchor))
            constraints.append(label.trailingAnchor.constraint(lessThanOrEqualTo: value.leadingAnchor, constant: -8.0))
        } else {
            constraints.append(label.trailingAnchor.constraint(lessThanOrEqualTo: row.trailingAnchor, constant: -4.0))
        }
        NSLayoutConstraint.activate(constraints)
        return row
    }
    
    private func buildDrawer() {
        self.drawerView.backgroundColor = UIColor(white: 0.06, alpha: 1.0)
        self.view.addSubview(self.drawerView)
        
        let safe = self.drawerView.safeAreaLayoutGuide
        
        let titleLabel = UILabel()
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.text = "Grok"
        titleLabel.textColor = .white
        titleLabel.font = UIFont.systemFont(ofSize: 30.0, weight: .bold)
        self.drawerView.addSubview(titleLabel)
        
        let searchButton = EblanGrokUI.roundButton(["magnifyingglass"])
        searchButton.addTarget(self, action: #selector(self.searchPressed), for: .touchUpInside)
        self.drawerView.addSubview(searchButton)
        
        let menuStack = UIStackView()
        menuStack.translatesAutoresizingMaskIntoConstraints = false
        menuStack.axis = .vertical
        menuStack.spacing = 0.0
        menuStack.addArrangedSubview(self.makeDrawerRow(icons: ["sparkles", "star"], title: "Текущий режим", action: #selector(self.drawerModePressed), value: self.drawerModeValue))
        menuStack.addArrangedSubview(self.makeDrawerRow(icons: ["books.vertical", "book"], title: "Анализ выбранного чата (ЛС)", action: #selector(self.drawerAnalysisPressed), value: nil))
        menuStack.addArrangedSubview(self.makeDrawerRow(icons: ["slider.horizontal.3", "gearshape"], title: "Настроить", action: #selector(self.drawerSettingsPressed), value: nil))
        menuStack.addArrangedSubview(self.makeDrawerRow(icons: ["safari", "doc.text"], title: "System prompt", action: #selector(self.drawerPromptPressed), value: nil))
        self.drawerView.addSubview(menuStack)
        
        let divider = UIView()
        divider.translatesAutoresizingMaskIntoConstraints = false
        divider.backgroundColor = UIColor(white: 1.0, alpha: 0.12)
        self.drawerView.addSubview(divider)
        
        let historyScroll = UIScrollView()
        historyScroll.translatesAutoresizingMaskIntoConstraints = false
        historyScroll.alwaysBounceVertical = true
        historyScroll.showsVerticalScrollIndicator = false
        self.drawerView.addSubview(historyScroll)
        
        self.drawerHistoryStack.translatesAutoresizingMaskIntoConstraints = false
        self.drawerHistoryStack.axis = .vertical
        self.drawerHistoryStack.spacing = 0.0
        historyScroll.addSubview(self.drawerHistoryStack)
        
        let chatButton = UIButton(type: .system)
        chatButton.translatesAutoresizingMaskIntoConstraints = false
        chatButton.setTitle("✎ Чат", for: .normal)
        chatButton.setTitleColor(.white, for: .normal)
        chatButton.titleLabel?.font = UIFont.systemFont(ofSize: 17.0, weight: .semibold)
        chatButton.backgroundColor = EblanGrokUI.accent
        chatButton.layer.cornerRadius = 24.0
        chatButton.clipsToBounds = true
        chatButton.addTarget(self, action: #selector(self.drawerNewChatPressed), for: .touchUpInside)
        self.drawerView.addSubview(chatButton)
        
        let avatar = UIView()
        avatar.translatesAutoresizingMaskIntoConstraints = false
        avatar.backgroundColor = UIColor(red: 0.42, green: 0.36, blue: 0.9, alpha: 1.0)
        avatar.layer.cornerRadius = 24.0
        avatar.clipsToBounds = true
        self.drawerView.addSubview(avatar)
        self.avatarLabel.translatesAutoresizingMaskIntoConstraints = false
        self.avatarLabel.textColor = .white
        self.avatarLabel.font = UIFont.systemFont(ofSize: 20.0, weight: .semibold)
        self.avatarLabel.textAlignment = .center
        avatar.addSubview(self.avatarLabel)
        
        var constraints: [NSLayoutConstraint] = [
            titleLabel.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 20.0),
            titleLabel.topAnchor.constraint(equalTo: safe.topAnchor, constant: 10.0),
            searchButton.trailingAnchor.constraint(equalTo: self.drawerView.trailingAnchor, constant: -16.0),
            searchButton.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),
            menuStack.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 18.0),
            menuStack.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 16.0),
            menuStack.trailingAnchor.constraint(equalTo: self.drawerView.trailingAnchor, constant: -16.0),
            divider.topAnchor.constraint(equalTo: menuStack.bottomAnchor, constant: 10.0),
            divider.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 20.0),
            divider.trailingAnchor.constraint(equalTo: self.drawerView.trailingAnchor, constant: -20.0),
            divider.heightAnchor.constraint(equalToConstant: 1.0),
            historyScroll.topAnchor.constraint(equalTo: divider.bottomAnchor, constant: 8.0),
            historyScroll.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 20.0),
            historyScroll.trailingAnchor.constraint(equalTo: self.drawerView.trailingAnchor, constant: -16.0),
            historyScroll.bottomAnchor.constraint(equalTo: chatButton.topAnchor, constant: -12.0),
            self.drawerHistoryStack.topAnchor.constraint(equalTo: historyScroll.contentLayoutGuide.topAnchor),
            self.drawerHistoryStack.bottomAnchor.constraint(equalTo: historyScroll.contentLayoutGuide.bottomAnchor),
            self.drawerHistoryStack.leadingAnchor.constraint(equalTo: historyScroll.contentLayoutGuide.leadingAnchor),
            self.drawerHistoryStack.trailingAnchor.constraint(equalTo: historyScroll.contentLayoutGuide.trailingAnchor),
            self.drawerHistoryStack.widthAnchor.constraint(equalTo: historyScroll.frameLayoutGuide.widthAnchor),
            chatButton.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 16.0),
            chatButton.bottomAnchor.constraint(equalTo: safe.bottomAnchor, constant: -10.0),
            chatButton.heightAnchor.constraint(equalToConstant: 48.0),
            chatButton.widthAnchor.constraint(equalToConstant: 110.0),
            avatar.trailingAnchor.constraint(equalTo: self.drawerView.trailingAnchor, constant: -16.0),
            avatar.centerYAnchor.constraint(equalTo: chatButton.centerYAnchor),
            avatar.widthAnchor.constraint(equalToConstant: 48.0),
            avatar.heightAnchor.constraint(equalToConstant: 48.0),
            self.avatarLabel.centerXAnchor.constraint(equalTo: avatar.centerXAnchor),
            self.avatarLabel.centerYAnchor.constraint(equalTo: avatar.centerYAnchor)
        ]
        if self.showsClose {
            let closeButton = EblanGrokUI.roundButton(["xmark"])
            closeButton.addTarget(self, action: #selector(self.closePressed), for: .touchUpInside)
            self.drawerView.addSubview(closeButton)
            constraints.append(closeButton.trailingAnchor.constraint(equalTo: searchButton.leadingAnchor, constant: -10.0))
            constraints.append(closeButton.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor))
        }
        NSLayoutConstraint.activate(constraints)
    }
    
    private func reloadDrawer() {
        self.drawerModeValue.text = EblanGrokPersona.mode.title
        self.avatarLabel.text = self.ownInitial
        for view in self.drawerHistoryStack.arrangedSubviews {
            self.drawerHistoryStack.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
        let chats = EblanGrokStore.loadChats()
        if chats.isEmpty {
            let empty = UILabel()
            empty.text = "Пока нет чатов"
            empty.textColor = EblanGrokUI.secondary
            empty.font = UIFont.systemFont(ofSize: 16.0)
            empty.heightAnchor.constraint(equalToConstant: 40.0).isActive = true
            self.drawerHistoryStack.addArrangedSubview(empty)
            return
        }
        for chat in chats.prefix(12) {
            let button = UIButton(type: .system)
            button.contentHorizontalAlignment = .leading
            button.setTitle(chat.title, for: .normal)
            button.setTitleColor(chat.id == self.chat?.id ? EblanGrokUI.accent : .white, for: .normal)
            button.titleLabel?.font = UIFont.systemFont(ofSize: 16.0)
            button.titleLabel?.lineBreakMode = .byTruncatingTail
            button.accessibilityIdentifier = chat.id
            button.addTarget(self, action: #selector(self.drawerHistoryPressed(_:)), for: .touchUpInside)
            button.heightAnchor.constraint(equalToConstant: 42.0).isActive = true
            self.drawerHistoryStack.addArrangedSubview(button)
        }
        let showAll = UIButton(type: .system)
        showAll.contentHorizontalAlignment = .leading
        showAll.setTitle("Показать все…", for: .normal)
        showAll.setTitleColor(EblanGrokUI.secondary, for: .normal)
        showAll.titleLabel?.font = UIFont.systemFont(ofSize: 16.0)
        showAll.addTarget(self, action: #selector(self.searchPressed), for: .touchUpInside)
        showAll.heightAnchor.constraint(equalToConstant: 42.0).isActive = true
        self.drawerHistoryStack.addArrangedSubview(showAll)
    }
    
    private func setDrawer(open: Bool) {
        if open {
            self.view.endEditing(true)
            self.reloadDrawer()
        }
        self.drawerOpen = open
        self.contentOverlay.isHidden = false
        UIView.animate(withDuration: 0.28, delay: 0.0, options: [.curveEaseInOut], animations: {
            self.contentView.transform = open ? CGAffineTransform(translationX: self.drawerWidth, y: 0.0) : .identity
            self.contentOverlay.alpha = open ? 1.0 : 0.0
        }, completion: { _ in
            self.contentOverlay.isHidden = !self.drawerOpen
        })
    }
    
    @objc private func menuPressed() {
        self.setDrawer(open: !self.drawerOpen)
    }
    
    @objc private func openDrawerGesture() {
        if !self.drawerOpen {
            self.setDrawer(open: true)
        }
    }
    
    @objc private func closeDrawer() {
        if self.drawerOpen {
            self.setDrawer(open: false)
        }
    }
    
    @objc private func closePressed() {
        self.dismiss(animated: true, completion: nil)
    }
    
    @objc private func drawerModePressed() {
        EblanGrokUI.presentModePicker(from: self, sourceView: self.drawerModeValue, customPromptRequested: { [weak self] in
            self?.openPromptEditor()
        })
    }
    
    @objc private func drawerAnalysisPressed() {
        self.openChatPicker(purpose: .analysis)
    }
    
    @objc private func drawerSettingsPressed() {
        self.closeDrawer()
        let controller = EblanGrokModesViewController(pickWallpaper: { [weak self] in
            self?.presentWallpaperPicker()
        }, resetWallpaper: { [weak self] in
            self?.resetWallpaper()
        }, editPrompt: { [weak self] in
            self?.openPromptEditor()
        })
        self.navigationController?.pushViewController(controller, animated: true)
    }
    
    @objc private func drawerPromptPressed() {
        self.openPromptEditor()
    }
    
    private func openPromptEditor() {
        self.closeDrawer()
        self.navigationController?.pushViewController(EblanGrokPromptEditorViewController(), animated: true)
    }
    
    @objc private func drawerNewChatPressed() {
        self.startNewChat()
        self.closeDrawer()
    }
    
    @objc private func drawerHistoryPressed(_ sender: UIButton) {
        guard let chatId = sender.accessibilityIdentifier else {
            return
        }
        self.openChat(id: chatId)
        self.closeDrawer()
    }
    
    @objc private func searchPressed() {
        self.closeDrawer()
        let controller = EblanGrokHistoryViewController(selected: { [weak self] chatId in
            guard let self = self else {
                return
            }
            self.openChat(id: chatId)
            self.navigationController?.popToViewController(self, animated: true)
        })
        self.navigationController?.pushViewController(controller, animated: true)
    }
    
    // MARK: State
    
    private func loadOwnInitial() {
        guard let context = self.context else {
            return
        }
        self.peerDisposable = (context.engine.data.get(TelegramEngine.EngineData.Item.Peer.Peer(id: context.account.peerId))
        |> deliverOnMainQueue).start(next: { [weak self] peer in
            guard let self = self, let peer = peer else {
                return
            }
            let title = EblanGrokChatPickerViewController.displayTitle(for: peer)
            if let first = title.first {
                self.ownInitial = String(first).uppercased()
                self.avatarLabel.text = self.ownInitial
            }
        })
    }
    
    @objc private func personaChanged() {
        self.refreshMode()
    }
    
    @objc private func wallpaperChanged() {
        self.refreshWallpaper()
    }
    
    private func refreshMode() {
        self.modeLabel.attributedText = EblanGrokUI.modeTitle(EblanGrokPersona.mode)
        self.drawerModeValue.text = EblanGrokPersona.mode.title
        self.refreshGreeting()
        self.refreshWallpaper()
    }
    
    private func refreshWallpaper() {
        if let image = EblanGrokWallpaper.image(for: EblanGrokPersona.mode, chat: self.chat) {
            self.backgroundView.image = image
            self.backgroundView.isHidden = false
            self.backgroundDim.isHidden = false
        } else {
            self.backgroundView.image = nil
            self.backgroundView.isHidden = true
            self.backgroundDim.isHidden = true
        }
    }
    
    private func refreshGreeting() {
        switch EblanGrokPersona.mode {
        case .normal, .custom:
            self.greetingLabel.text = "Чем могу помочь?"
        case .tsundere:
            self.greetingLabel.text = "Ч-что надо? Не то чтобы я ждала…"
        case .astolfo:
            self.greetingLabel.text = "Я Астольфо! ☆\nЧем займёмся, Мастер?"
        case .femboy:
            self.greetingLabel.text = "Приветик ✨💅\nЧем помочь, зайка?"
        }
    }
    
    private func reloadRows() {
        var rows: [Row] = []
        if let chat = self.chat {
            for message in chat.messages {
                if message.role == "user" {
                    rows.append(.user(message.content))
                } else {
                    rows.append(.assistant(message.content))
                }
            }
        }
        if self.isSending {
            rows.append(.typing)
        }
        self.rows = rows
        self.tableView.reloadData()
        let isEmpty = (self.chat?.messages.isEmpty ?? true) && !self.isSending
        self.greetingLabel.isHidden = !isEmpty
        self.suggestionsStack.isHidden = !isEmpty
        self.refreshWallpaper()
        self.scrollToBottom()
    }
    
    private func appendNotice(_ text: String) {
        self.rows.append(.notice(text))
        self.tableView.reloadData()
        self.greetingLabel.isHidden = true
        self.suggestionsStack.isHidden = true
        self.scrollToBottom()
    }
    
    private func scrollToBottom() {
        guard !self.rows.isEmpty else {
            return
        }
        let indexPath = IndexPath(row: self.rows.count - 1, section: 0)
        DispatchQueue.main.async {
            if self.tableView.numberOfRows(inSection: 0) > indexPath.row {
                self.tableView.scrollToRow(at: indexPath, at: .bottom, animated: true)
            }
        }
    }
    
    private func startNewChat() {
        self.chat = nil
        self.inputField.text = nil
        self.reloadRows()
    }
    
    private func openChat(id: String) {
        self.chat = EblanGrokStore.loadChats().first(where: { $0.id == id })
        self.reloadRows()
    }
    
    @objc private func newChatPressed() {
        self.startNewChat()
    }
    
    @objc private func modePillPressed() {
        EblanGrokUI.presentModePicker(from: self, sourceView: self.modePill, customPromptRequested: { [weak self] in
            self?.openPromptEditor()
        })
    }
    
    // MARK: Suggestions / input
    
    @objc private func suggestionWritePressed() {
        self.inputField.text = "Помоги написать: "
        self.inputField.becomeFirstResponder()
    }
    
    @objc private func suggestionSummaryPressed() {
        self.openChatPicker(purpose: .summary)
    }
    
    @objc private func suggestionExplainPressed() {
        self.inputField.text = "Объясни простыми словами: "
        self.inputField.becomeFirstResponder()
    }
    
    @objc private func micPressed() {
        self.inputField.becomeFirstResponder()
    }
    
    @objc private func plusPressed() {
        let mode = EblanGrokPersona.mode
        let sheet = UIAlertController(title: "Grok", message: nil, preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: "Сменить обои (режим «\(mode.title)»)", style: .default, handler: { [weak self] _ in
            self?.presentWallpaperPicker()
        }))
        if EblanGrokWallpaper.hasOverride(for: mode) || (self.chat?.hasCustomBackground ?? false) {
            let resetTitle = EblanGrokWallpaper.bundledName(for: mode) == nil ? "Убрать свои обои" : "Сбросить на обои режима"
            sheet.addAction(UIAlertAction(title: resetTitle, style: .destructive, handler: { [weak self] _ in
                self?.resetWallpaper()
            }))
        }
        sheet.addAction(UIAlertAction(title: "Анализ выбранного чата (ЛС)", style: .default, handler: { [weak self] _ in
            self?.openChatPicker(purpose: .analysis)
        }))
        sheet.addAction(UIAlertAction(title: "Отмена", style: .cancel, handler: nil))
        if let popover = sheet.popoverPresentationController {
            popover.sourceView = self.plusButton
            popover.sourceRect = self.plusButton.bounds
        }
        self.present(sheet, animated: true, completion: nil)
    }
    
    private func resetWallpaper() {
        EblanGrokWallpaper.resetOverride(mode: EblanGrokPersona.mode, chatId: self.chat?.id)
        if let chat = self.chat {
            self.chat = EblanGrokStore.loadChats().first(where: { $0.id == chat.id })
        }
        self.refreshWallpaper()
    }
    
    private func presentWallpaperPicker() {
        var configuration = PHPickerConfiguration()
        configuration.filter = .images
        configuration.selectionLimit = 1
        let picker = PHPickerViewController(configuration: configuration)
        picker.delegate = self
        self.present(picker, animated: true, completion: nil)
    }
    
    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true, completion: nil)
        guard let provider = results.first?.itemProvider, provider.canLoadObject(ofClass: UIImage.self) else {
            return
        }
        let mode = EblanGrokPersona.mode
        provider.loadObject(ofClass: UIImage.self) { [weak self] object, _ in
            guard let image = object as? UIImage else {
                return
            }
            DispatchQueue.main.async {
                EblanGrokWallpaper.setOverride(image, mode: mode, completion: { ok in
                    guard let self = self else {
                        return
                    }
                    if ok {
                        self.refreshWallpaper()
                    } else {
                        self.appendNotice("Не удалось сохранить обои.")
                    }
                })
            }
        }
    }
    
    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        self.sendPressed()
        return true
    }
    
    @objc private func keyboardWillChange(_ notification: Notification) {
        guard let userInfo = notification.userInfo, let endFrame = (userInfo[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue)?.cgRectValue else {
            return
        }
        let duration = (userInfo[UIResponder.keyboardAnimationDurationUserInfoKey] as? NSNumber)?.doubleValue ?? 0.25
        var overlap: CGFloat = 0.0
        if notification.name != UIResponder.keyboardWillHideNotification {
            let local = self.view.convert(endFrame, from: nil)
            overlap = max(0.0, self.view.bounds.maxY - local.minY - self.view.safeAreaInsets.bottom)
        }
        self.inputBottomConstraint?.constant = -8.0 - overlap
        UIView.animate(withDuration: duration) {
            self.view.layoutIfNeeded()
        }
    }
    
    // MARK: Sending
    
    private func systemMessages(factual: Bool) -> [[String: String]] {
        let extra = factual ? EblanGrokPersona.systemPromptExtraFactual : EblanGrokPersona.systemPromptExtra
        var result: [[String: String]] = [["role": "system", "content": EblanGrokAPI.baseSystemPrompt + extra]]
        if let hidden = self.chat?.hiddenContext, !hidden.isEmpty {
            result.append(["role": "system", "content": "Контекст (переписка пользователя из Telegram, только для анализа):\n" + hidden])
        }
        return result
    }
    
    @objc private func sendPressed() {
        guard !self.isSending else {
            return
        }
        guard let text = self.inputField.text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else {
            return
        }
        guard EblanGrokSettings.apiKey() != nil else {
            EblanGrokSettings.presentKeyAlert(from: self)
            return
        }
        self.inputField.text = nil
        var chat: EblanGrokStore.Chat
        if let current = self.chat {
            chat = current
        } else {
            let title = String(text.prefix(40))
            chat = EblanGrokStore.createChat(title: title.isEmpty ? "Новый чат" : title)
        }
        chat.messages.append(EblanGrokStore.Message(role: "user", content: text, createdAt: Date().timeIntervalSince1970))
        if chat.messages.count > 120 {
            chat.messages = Array(chat.messages.suffix(120))
        }
        chat.updatedAt = Date().timeIntervalSince1970
        EblanGrokStore.updateChat(chat)
        self.chat = chat
        self.request(factual: chat.hiddenContext != nil)
    }
    
    private func request(factual: Bool) {
        guard let chat = self.chat else {
            return
        }
        var messages = self.systemMessages(factual: factual)
        for message in chat.messages.suffix(40) {
            messages.append(["role": message.role, "content": message.content])
        }
        self.isSending = true
        self.sendButton.isEnabled = false
        self.reloadRows()
        let chatId = chat.id
        let lastUserText = chat.messages.last(where: { $0.role == "user" })?.content ?? ""
        EblanGrokAPI.complete(messages: messages, completion: { [weak self] answer, failure in
            guard let self = self else {
                return
            }
            self.isSending = false
            self.sendButton.isEnabled = true
            guard var current = EblanGrokStore.loadChats().first(where: { $0.id == chatId }) else {
                self.reloadRows()
                return
            }
            if let answer = answer {
                let processed = EblanFloatingVideoManager.shared.processGrokReply(answer)
                if !processed.triggered && !lastUserText.isEmpty {
                    _ = EblanFloatingVideoManager.shared.handleDirectUserCommandIfNeeded(userText: lastUserText)
                }
                current.messages.append(EblanGrokStore.Message(role: "assistant", content: processed.cleanedText, createdAt: Date().timeIntervalSince1970))
                current.updatedAt = Date().timeIntervalSince1970
                EblanGrokStore.updateChat(current)
            }
            if self.chat?.id == chatId {
                self.chat = current
                self.reloadRows()
                if answer == nil {
                    self.appendNotice(failure ?? "Ошибка")
                }
            }
        })
    }
    
    // MARK: Chat analysis (private 1:1 chats)
    
    private func openChatPicker(purpose: PickerPurpose) {
        self.closeDrawer()
        guard let context = self.context else {
            let alert = UIAlertController(title: "Grok", message: "Анализ чатов недоступен здесь. Открой вкладку Grok.", preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "OK", style: .cancel, handler: nil))
            self.present(alert, animated: true, completion: nil)
            return
        }
        let title = purpose == .analysis ? "Анализ чата (ЛС)" : "Пересказать чат"
        let controller = EblanGrokChatPickerViewController(context: context, title: title, selected: { [weak self] peerId, peerTitle in
            guard let self = self else {
                return
            }
            self.navigationController?.popToViewController(self, animated: true)
            self.runAnalysis(peerId: peerId, peerTitle: peerTitle, purpose: purpose)
        })
        self.navigationController?.pushViewController(controller, animated: true)
    }
    
    private func runAnalysis(peerId: EnginePeer.Id, peerTitle: String, purpose: PickerPurpose) {
        guard let context = self.context else {
            return
        }
        guard EblanGrokSettings.apiKey() != nil else {
            EblanGrokSettings.presentKeyAlert(from: self)
            return
        }
        self.chat = nil
        self.isSending = true
        self.reloadRows()
        self.historyDisposable?.dispose()
        self.historyDisposable = (context.account.viewTracker.aroundMessageHistoryViewForLocation(.peer(peerId: peerId, threadId: nil), index: .upperBound, anchorIndex: .upperBound, count: 200, fixedCombinedReadStates: nil)
        |> filter { view in
            return !view.0.isLoading
        }
        |> take(1)
        |> deliverOnMainQueue).start(next: { [weak self] view in
            guard let self = self else {
                return
            }
            var lines: [String] = []
            for entry in view.0.entries {
                let message = EngineMessage(entry.message)
                let text = message.text.trimmingCharacters(in: .whitespacesAndNewlines)
                if text.isEmpty {
                    continue
                }
                let author = message.flags.contains(.Incoming) ? peerTitle : "Я"
                lines.append("\(author): \(text)")
            }
            self.isSending = false
            if lines.isEmpty {
                self.reloadRows()
                self.appendNotice("В чате «\(peerTitle)» нет текстовых сообщений для анализа.")
                return
            }
            var transcript = lines.joined(separator: "\n")
            if transcript.count > 24000 {
                transcript = String(transcript.suffix(24000))
            }
            let prefix = purpose == .analysis ? "Анализ: " : "Пересказ: "
            var chat = EblanGrokStore.createChat(title: prefix + peerTitle)
            chat.hiddenContext = transcript
            let ask: String
            switch purpose {
            case .analysis:
                ask = "Проанализируй мою личную переписку с «\(peerTitle)» (последние \(lines.count) сообщений): о чём общаемся, настроение и тон каждого, важные договорённости и даты, что стоит ответить или учесть."
            case .summary:
                ask = "Перескажи мою переписку с «\(peerTitle)» (последние \(lines.count) сообщений) коротко: 4–6 пунктов, главное и договорённости."
            }
            chat.messages.append(EblanGrokStore.Message(role: "user", content: ask, createdAt: Date().timeIntervalSince1970))
            EblanGrokStore.updateChat(chat)
            self.chat = chat
            self.request(factual: true)
        })
    }
    
    // MARK: Table
    
    func numberOfSections(in tableView: UITableView) -> Int {
        return 1
    }
    
    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return self.rows.count
    }
    
    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: EblanGrokBubbleCell.reuseId, for: indexPath)
        guard let bubbleCell = cell as? EblanGrokBubbleCell, indexPath.row < self.rows.count else {
            return cell
        }
        switch self.rows[indexPath.row] {
        case let .user(text):
            bubbleCell.configure(text: text, isUser: true, isNotice: false)
        case let .assistant(text):
            bubbleCell.configure(text: text, isUser: false, isNotice: false)
        case let .notice(text):
            bubbleCell.configure(text: text, isUser: false, isNotice: true)
        case .typing:
            bubbleCell.configure(text: "Grok думает…", isUser: false, isNotice: true)
        }
        return bubbleCell
    }
    
    func tableView(_ tableView: UITableView, contextMenuConfigurationForRowAt indexPath: IndexPath, point: CGPoint) -> UIContextMenuConfiguration? {
        guard indexPath.row < self.rows.count else {
            return nil
        }
        let text: String
        switch self.rows[indexPath.row] {
        case let .user(value), let .assistant(value), let .notice(value):
            text = value
        case .typing:
            return nil
        }
        return UIContextMenuConfiguration(identifier: nil, previewProvider: nil, actionProvider: { _ in
            let copy = UIAction(title: "Копировать", image: UIImage(systemName: "doc.on.doc"), handler: { _ in
                UIPasteboard.general.string = text
            })
            return UIMenu(title: "", children: [copy])
        })
    }
}

// MARK: - History (Показать все… / поиск)

final class EblanGrokHistoryViewController: UITableViewController, UISearchResultsUpdating {
    private let selected: (String) -> Void
    private var chats: [EblanGrokStore.Chat] = []
    private var filtered: [EblanGrokStore.Chat] = []
    private let searchController = UISearchController(searchResultsController: nil)
    
    init(selected: @escaping (String) -> Void) {
        self.selected = selected
        super.init(style: .plain)
    }
    
    required init?(coder: NSCoder) {
        return nil
    }
    
    override func viewDidLoad() {
        super.viewDidLoad()
        self.title = "Чаты Grok"
        self.overrideUserInterfaceStyle = .dark
        self.tableView.backgroundColor = UIColor(white: 0.06, alpha: 1.0)
        self.tableView.register(UITableViewCell.self, forCellReuseIdentifier: "c")
        self.searchController.searchResultsUpdater = self
        self.searchController.obscuresBackgroundDuringPresentation = false
        self.searchController.searchBar.placeholder = "Поиск по истории"
        self.navigationItem.searchController = self.searchController
        self.navigationItem.hidesSearchBarWhenScrolling = false
        self.definesPresentationContext = true
    }
    
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        self.navigationController?.setNavigationBarHidden(false, animated: animated)
        EblanGrokUI.styleDark(self)
        self.reload()
    }
    
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        DispatchQueue.main.async {
            self.searchController.searchBar.becomeFirstResponder()
        }
    }
    
    private func reload() {
        self.chats = EblanGrokStore.loadChats()
        self.applyFilter()
    }
    
    private func applyFilter() {
        let query = (self.searchController.searchBar.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if query.isEmpty {
            self.filtered = self.chats
        } else {
            self.filtered = self.chats.filter { chat in
                if chat.title.lowercased().contains(query) {
                    return true
                }
                return chat.messages.contains(where: { $0.content.lowercased().contains(query) })
            }
        }
        self.tableView.reloadData()
    }
    
    func updateSearchResults(for searchController: UISearchController) {
        self.applyFilter()
    }
    
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return max(1, self.filtered.count)
    }
    
    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "c", for: indexPath)
        cell.backgroundColor = .clear
        cell.textLabel?.lineBreakMode = .byTruncatingTail
        if self.filtered.isEmpty {
            cell.textLabel?.text = "Ничего не найдено"
            cell.textLabel?.textColor = EblanGrokUI.secondary
            cell.selectionStyle = .none
        } else {
            cell.textLabel?.text = self.filtered[indexPath.row].title
            cell.textLabel?.textColor = .white
            cell.selectionStyle = .default
        }
        return cell
    }
    
    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard indexPath.row < self.filtered.count else {
            return
        }
        let chatId = self.filtered[indexPath.row].id
        if self.searchController.isActive {
            self.searchController.isActive = false
        }
        self.selected(chatId)
    }
    
    override func tableView(_ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        guard indexPath.row < self.filtered.count else {
            return nil
        }
        let chat = self.filtered[indexPath.row]
        let rename = UIContextualAction(style: .normal, title: "Имя") { [weak self] _, _, done in
            let alert = UIAlertController(title: "Название", message: nil, preferredStyle: .alert)
            alert.addTextField { $0.text = chat.title }
            alert.addAction(UIAlertAction(title: "Отмена", style: .cancel, handler: nil))
            alert.addAction(UIAlertAction(title: "OK", style: .default, handler: { [weak self, weak alert] _ in
                let title = alert?.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                if !title.isEmpty {
                    EblanGrokStore.renameChat(id: chat.id, title: title)
                    self?.reload()
                }
            }))
            self?.present(alert, animated: true, completion: nil)
            done(true)
        }
        let delete = UIContextualAction(style: .destructive, title: "Удалить") { [weak self] _, _, done in
            EblanGrokStore.deleteChat(id: chat.id)
            self?.reload()
            done(true)
        }
        return UISwipeActionsConfiguration(actions: [delete, rename])
    }
}

// MARK: - Настроить (modes, wallpaper, key)

final class EblanGrokModesViewController: UITableViewController {
    private let pickWallpaper: () -> Void
    private let resetWallpaper: () -> Void
    private let editPrompt: () -> Void
    
    init(pickWallpaper: @escaping () -> Void, resetWallpaper: @escaping () -> Void, editPrompt: @escaping () -> Void) {
        self.pickWallpaper = pickWallpaper
        self.resetWallpaper = resetWallpaper
        self.editPrompt = editPrompt
        super.init(style: .insetGrouped)
    }
    
    required init?(coder: NSCoder) {
        return nil
    }
    
    override func viewDidLoad() {
        super.viewDidLoad()
        self.title = "Настроить"
        self.overrideUserInterfaceStyle = .dark
        self.tableView.backgroundColor = UIColor(white: 0.04, alpha: 1.0)
        NotificationCenter.default.addObserver(self, selector: #selector(self.refresh), name: EblanGrokPersona.changedNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(self.refresh), name: EblanGrokWallpaper.changedNotification, object: nil)
    }
    
    deinit {
        NotificationCenter.default.removeObserver(self)
    }
    
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        self.navigationController?.setNavigationBarHidden(false, animated: animated)
        EblanGrokUI.styleDark(self)
        self.tableView.reloadData()
    }
    
    @objc private func refresh() {
        self.tableView.reloadData()
    }
    
    override func numberOfSections(in tableView: UITableView) -> Int {
        return 3
    }
    
    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        switch section {
        case 0:
            return "Режим Grok"
        case 1:
            return "Обои"
        default:
            return "Grok"
        }
    }
    
    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        switch section {
        case 1:
            return "У Цундере, Астольфо и Фембойчика свои обои. Свои обои заменяют обои текущего режима."
        case 2:
            return "Ключ хранится только в Keychain этого устройства. Модель по умолчанию: \(EblanGrokSettings.defaultModel)."
        default:
            return nil
        }
    }
    
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch section {
        case 0:
            return EblanGrokMode.allCases.count
        case 1:
            return 2
        default:
            return 2
        }
    }
    
    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        cell.backgroundColor = UIColor(white: 0.11, alpha: 1.0)
        cell.textLabel?.textColor = .white
        cell.detailTextLabel?.textColor = EblanGrokUI.secondary
        cell.detailTextLabel?.numberOfLines = 2
        cell.tintColor = EblanGrokUI.accent
        switch indexPath.section {
        case 0:
            let mode = EblanGrokMode.allCases[indexPath.row]
            cell.textLabel?.text = mode.title
            cell.detailTextLabel?.text = mode.subtitle
            cell.accessoryType = mode == EblanGrokPersona.mode ? .checkmark : .none
        case 1:
            if indexPath.row == 0 {
                cell.textLabel?.text = "Сменить обои"
                cell.detailTextLabel?.text = "Для режима «\(EblanGrokPersona.mode.title)», из галереи"
            } else {
                let mode = EblanGrokPersona.mode
                cell.textLabel?.text = EblanGrokWallpaper.bundledName(for: mode) == nil ? "Убрать свои обои" : "Сбросить на обои режима"
                cell.detailTextLabel?.text = EblanGrokWallpaper.hasOverride(for: mode) ? "Сейчас стоят свои обои" : "Сейчас стоят обои режима"
                cell.textLabel?.textColor = UIColor.systemRed
            }
        default:
            if indexPath.row == 0 {
                cell.textLabel?.text = "API-ключ xAI и модель"
                cell.detailTextLabel?.text = (EblanGrokSettings.apiKey() == nil ? "Ключ не задан" : "Ключ сохранён") + " · " + EblanGrokSettings.model
            } else {
                cell.textLabel?.text = "System prompt"
                let prompt = EblanGrokPersona.customPrompt
                cell.detailTextLabel?.text = prompt.isEmpty ? "Свой промпт не задан" : prompt
            }
            cell.accessoryType = .disclosureIndicator
        }
        return cell
    }
    
    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        switch indexPath.section {
        case 0:
            let mode = EblanGrokMode.allCases[indexPath.row]
            EblanGrokPersona.mode = mode
            if mode == .custom && EblanGrokPersona.customPrompt.isEmpty {
                self.editPrompt()
            }
        case 1:
            if indexPath.row == 0 {
                self.pickWallpaper()
            } else {
                self.resetWallpaper()
            }
        default:
            if indexPath.row == 0 {
                EblanGrokSettings.presentKeyAlert(from: self, completion: { [weak self] in
                    self?.tableView.reloadData()
                })
            } else {
                self.editPrompt()
            }
        }
    }
}

// MARK: - System prompt editor

final class EblanGrokPromptEditorViewController: UIViewController {
    private let textView = UITextView()
    
    override func viewDidLoad() {
        super.viewDidLoad()
        self.title = "System prompt"
        self.overrideUserInterfaceStyle = .dark
        self.view.backgroundColor = UIColor(white: 0.04, alpha: 1.0)
        self.navigationItem.rightBarButtonItem = UIBarButtonItem(title: "Сохранить", style: .done, target: self, action: #selector(self.savePressed))
        
        let hint = UILabel()
        hint.translatesAutoresizingMaskIntoConstraints = false
        hint.numberOfLines = 0
        hint.font = UIFont.systemFont(ofSize: 13.0)
        hint.textColor = EblanGrokUI.secondary
        hint.text = "Свой промпт добавляется к Grok в режиме «Свой промпт». После сохранения этот режим включится. Только на устройстве."
        self.view.addSubview(hint)
        
        self.textView.translatesAutoresizingMaskIntoConstraints = false
        self.textView.backgroundColor = UIColor(white: 0.11, alpha: 1.0)
        self.textView.textColor = .white
        self.textView.font = UIFont.systemFont(ofSize: 16.0)
        self.textView.layer.cornerRadius = 14.0
        self.textView.textContainerInset = UIEdgeInsets(top: 12.0, left: 10.0, bottom: 12.0, right: 10.0)
        self.textView.text = EblanGrokPersona.customPrompt
        self.view.addSubview(self.textView)
        
        let clearButton = UIButton(type: .system)
        clearButton.translatesAutoresizingMaskIntoConstraints = false
        clearButton.setTitle("Очистить", for: .normal)
        clearButton.setTitleColor(UIColor.systemRed, for: .normal)
        clearButton.addTarget(self, action: #selector(self.clearPressed), for: .touchUpInside)
        self.view.addSubview(clearButton)
        
        let safe = self.view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            hint.topAnchor.constraint(equalTo: safe.topAnchor, constant: 12.0),
            hint.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 18.0),
            hint.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -18.0),
            self.textView.topAnchor.constraint(equalTo: hint.bottomAnchor, constant: 12.0),
            self.textView.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 14.0),
            self.textView.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -14.0),
            self.textView.heightAnchor.constraint(equalTo: safe.heightAnchor, multiplier: 0.5),
            clearButton.topAnchor.constraint(equalTo: self.textView.bottomAnchor, constant: 10.0),
            clearButton.leadingAnchor.constraint(equalTo: self.textView.leadingAnchor)
        ])
    }
    
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        self.navigationController?.setNavigationBarHidden(false, animated: animated)
        EblanGrokUI.styleDark(self)
    }
    
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        self.textView.becomeFirstResponder()
    }
    
    @objc private func clearPressed() {
        self.textView.text = ""
    }
    
    @objc private func savePressed() {
        let text = self.textView.text ?? ""
        EblanGrokPersona.customPrompt = text
        if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            EblanGrokPersona.mode = .custom
        } else if EblanGrokPersona.mode == .custom {
            EblanGrokPersona.mode = .normal
        }
        self.navigationController?.popViewController(animated: true)
    }
}

// MARK: - Private chat picker

final class EblanGrokChatPickerViewController: UITableViewController, UISearchResultsUpdating {
    private struct Entry {
        let peerId: EnginePeer.Id
        let title: String
        let preview: String
    }
    
    private let context: AccountContext
    private let selected: (EnginePeer.Id, String) -> Void
    private var entries: [Entry] = []
    private var filtered: [Entry] = []
    private var isLoaded = false
    private var disposable: Disposable?
    private let searchController = UISearchController(searchResultsController: nil)
    
    static func displayTitle(for peer: EnginePeer) -> String {
        if case let .user(user) = peer {
            let parts = [user.firstName ?? "", user.lastName ?? ""].filter { !$0.isEmpty }
            if !parts.isEmpty {
                return parts.joined(separator: " ")
            }
        }
        return "Без имени"
    }
    
    init(context: AccountContext, title: String, selected: @escaping (EnginePeer.Id, String) -> Void) {
        self.context = context
        self.selected = selected
        super.init(style: .plain)
        self.title = title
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
        self.tableView.backgroundColor = UIColor(white: 0.06, alpha: 1.0)
        self.searchController.searchResultsUpdater = self
        self.searchController.obscuresBackgroundDuringPresentation = false
        self.searchController.searchBar.placeholder = "Поиск чата"
        self.navigationItem.searchController = self.searchController
        self.navigationItem.hidesSearchBarWhenScrolling = false
        self.definesPresentationContext = true
        
        let accountPeerId = self.context.account.peerId
        self.disposable = (self.context.engine.messages.chatList(group: .root, count: 300)
        |> take(1)
        |> deliverOnMainQueue).start(next: { [weak self] chatList in
            guard let self = self else {
                return
            }
            var entries: [Entry] = []
            for item in chatList.items.reversed() {
                guard let peer = item.renderedPeer.peer, case let .user(user) = peer, user.botInfo == nil, peer.id != accountPeerId else {
                    continue
                }
                let preview = item.messages.last?.text.replacingOccurrences(of: "\n", with: " ") ?? ""
                entries.append(Entry(peerId: peer.id, title: EblanGrokChatPickerViewController.displayTitle(for: peer), preview: preview))
            }
            self.entries = entries
            self.isLoaded = true
            self.applyFilter()
        })
    }
    
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        self.navigationController?.setNavigationBarHidden(false, animated: animated)
        EblanGrokUI.styleDark(self)
    }
    
    private func applyFilter() {
        let query = (self.searchController.searchBar.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if query.isEmpty {
            self.filtered = self.entries
        } else {
            self.filtered = self.entries.filter { $0.title.lowercased().contains(query) }
        }
        self.tableView.reloadData()
    }
    
    func updateSearchResults(for searchController: UISearchController) {
        self.applyFilter()
    }
    
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return max(1, self.filtered.count)
    }
    
    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        cell.backgroundColor = .clear
        cell.textLabel?.textColor = .white
        cell.detailTextLabel?.textColor = EblanGrokUI.secondary
        cell.detailTextLabel?.lineBreakMode = .byTruncatingTail
        if self.filtered.isEmpty {
            cell.textLabel?.text = self.isLoaded ? "Нет личных чатов" : "Загрузка…"
            cell.textLabel?.textColor = EblanGrokUI.secondary
            cell.selectionStyle = .none
        } else {
            let entry = self.filtered[indexPath.row]
            cell.textLabel?.text = entry.title
            cell.detailTextLabel?.text = entry.preview
        }
        return cell
    }
    
    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard indexPath.row < self.filtered.count else {
            return
        }
        let entry = self.filtered[indexPath.row]
        if self.searchController.isActive {
            self.searchController.isActive = false
        }
        self.selected(entry.peerId, entry.title)
    }
}
