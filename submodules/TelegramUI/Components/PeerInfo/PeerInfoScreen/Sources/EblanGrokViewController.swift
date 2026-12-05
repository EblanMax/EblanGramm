import Foundation
import TelegramCore
import UIKit
import Display
import AsyncDisplayKit
import Security
import PhotosUI
import UniformTypeIdentifiers

/// EblanGramm: Grok via xAI API. Key is typed by the user and kept in Keychain only.
enum EblanGrokSettings {
    static let modelKey = "eblan_grok_model"
    static let defaultModel = "grok-4.7"
    
    static var tsundere: Bool {
        get { EblanGrokPersona.tsundere }
        set { EblanGrokPersona.tsundere = newValue }
    }
    
    private static let keychainService = "org.eblangramm.grok"
    private static let keychainAccount = "xai-api-key"
    
    static var model: String {
        get {
            let value = UserDefaults.standard.string(forKey: modelKey)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return value.isEmpty ? defaultModel : value
        }
        set {
            let value = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if value.isEmpty {
                UserDefaults.standard.removeObject(forKey: modelKey)
            } else {
                UserDefaults.standard.set(value, forKey: modelKey)
            }
        }
    }
    
    private static func baseQuery() -> [String: Any] {
        return [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: keychainAccount
        ]
    }
    
    static func apiKey() -> String? {
        var query = baseQuery()
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data, let key = String(data: data, encoding: .utf8), !key.isEmpty else {
            return nil
        }
        return key
    }
    
    static func setApiKey(_ key: String?) {
        _ = SecItemDelete(baseQuery() as CFDictionary)
        guard let key = key?.trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty, let data = key.data(using: .utf8) else {
            return
        }
        var query = baseQuery()
        query[kSecValueData as String] = data
        query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        _ = SecItemAdd(query as CFDictionary, nil)
    }
}

enum EblanGrokPresent {
    static func presentChats() {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let windows = scenes.flatMap { $0.windows }
        guard let window = windows.first(where: { $0.isKeyWindow }) ?? windows.first else {
            return
        }
        var top: UIViewController? = window.rootViewController
        while let presented = top?.presentedViewController {
            top = presented
        }
        let navigation = UINavigationController(rootViewController: EblanGrokChatsViewController())
        top?.present(navigation, animated: true, completion: nil)
    }
}

/// List of Grok chats (history, create, rename, delete).
final class EblanGrokChatsViewController: UITableViewController {
    private var chats: [EblanGrokStore.Chat] = []
    
    init() {
        super.init(style: .insetGrouped)
    }
    
    required init?(coder: NSCoder) {
        return nil
    }
    
    override func viewDidLoad() {
        super.viewDidLoad()
        self.title = "Grok"
        self.overrideUserInterfaceStyle = .dark
        self.view.backgroundColor = UIColor(red: 0.05, green: 0.05, blue: 0.07, alpha: 1.0)
        self.tableView.backgroundColor = .clear
        self.navigationController?.navigationBar.tintColor = .white
        self.navigationController?.navigationBar.titleTextAttributes = [.foregroundColor: UIColor.white]
        self.navigationItem.leftBarButtonItem = UIBarButtonItem(title: "Ключ", style: .plain, target: self, action: #selector(self.keyPressed))
        self.navigationItem.rightBarButtonItems = [
            UIBarButtonItem(barButtonSystemItem: .add, target: self, action: #selector(self.addPressed)),
            UIBarButtonItem(barButtonSystemItem: .done, target: self, action: #selector(self.donePressed))
        ]
        self.tableView.register(UITableViewCell.self, forCellReuseIdentifier: "cell")
        self.reload()
    }
    
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        self.reload()
    }
    
    private func reload() {
        self.chats = EblanGrokStore.loadChats()
        self.tableView.reloadData()
    }
    
    override func numberOfSections(in tableView: UITableView) -> Int {
        return 1
    }
    
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return max(1, self.chats.count)
    }
    
    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        return "История чатов хранится только на этом устройстве. API-ключ xAI — в «Ключ». Модель: \(EblanGrokSettings.model)."
    }
    
    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: "cell")
        if self.chats.isEmpty {
            cell.textLabel?.text = "Нет чатов — нажми «+»"
            cell.textLabel?.textColor = UIColor.secondaryLabel
            cell.detailTextLabel?.text = nil
            cell.accessoryType = .none
            cell.selectionStyle = .none
        } else {
            let chat = self.chats[indexPath.row]
            cell.textLabel?.text = chat.title
            cell.textLabel?.textColor = UIColor.label
            let formatter = DateFormatter()
            formatter.dateStyle = .short
            formatter.timeStyle = .short
            cell.detailTextLabel?.text = formatter.string(from: Date(timeIntervalSince1970: chat.updatedAt))
            cell.accessoryType = .disclosureIndicator
            cell.selectionStyle = .default
        }
        return cell
    }
    
    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard indexPath.row < self.chats.count else {
            return
        }
        self.navigationController?.pushViewController(EblanGrokChatViewController(chatId: self.chats[indexPath.row].id), animated: true)
    }
    
    override func tableView(_ tableView: UITableView, canEditRowAt indexPath: IndexPath) -> Bool {
        return !self.chats.isEmpty
    }
    
    override func tableView(_ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        guard indexPath.row < self.chats.count else {
            return nil
        }
        let chat = self.chats[indexPath.row]
        let rename = UIContextualAction(style: .normal, title: "Имя") { [weak self] _, _, done in
            self?.rename(chat)
            done(true)
        }
        let delete = UIContextualAction(style: .destructive, title: "Удалить") { [weak self] _, _, done in
            EblanGrokStore.deleteChat(id: chat.id)
            self?.reload()
            done(true)
        }
        return UISwipeActionsConfiguration(actions: [delete, rename])
    }
    
    private func rename(_ chat: EblanGrokStore.Chat) {
        let alert = UIAlertController(title: "Название чата", message: nil, preferredStyle: .alert)
        alert.addTextField { field in
            field.text = chat.title
        }
        alert.addAction(UIAlertAction(title: "Отмена", style: .cancel, handler: nil))
        alert.addAction(UIAlertAction(title: "Сохранить", style: .default, handler: { [weak self, weak alert] _ in
            let title = alert?.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !title.isEmpty {
                EblanGrokStore.renameChat(id: chat.id, title: title)
                self?.reload()
            }
        }))
        self.present(alert, animated: true, completion: nil)
    }
    
    @objc private func addPressed() {
        let chat = EblanGrokStore.createChat()
        self.reload()
        self.navigationController?.pushViewController(EblanGrokChatViewController(chatId: chat.id), animated: true)
    }
    
    @objc private func donePressed() {
        if self.presentingViewController != nil, self.navigationController?.viewControllers.first === self {
            self.dismiss(animated: true, completion: nil)
        } else {
            self.navigationController?.popViewController(animated: true)
        }
    }
    
    @objc private func keyPressed() {
        EblanGrokChatViewController.presentKeyAlert(from: self)
    }
}

/// One Grok chat with persisted history and optional photo background.
final class EblanGrokChatViewController: UIViewController, UITextFieldDelegate, PHPickerViewControllerDelegate {
    private let chatId: String
    private var chat: EblanGrokStore.Chat
    private let transcriptView = UITextView()
    private let inputField = UITextField()
    private let sendButton = UIButton(type: .system)
    private let backgroundView = UIImageView()
    private var bottomConstraint: NSLayoutConstraint?
    private var isSending = false
    private let transcript = NSMutableAttributedString()
    
    init(chatId: String) {
        self.chatId = chatId
        self.chat = EblanGrokStore.loadChats().first(where: { $0.id == chatId }) ?? EblanGrokStore.Chat(id: chatId, title: "Чат", updatedAt: Date().timeIntervalSince1970, messages: [], hasCustomBackground: false)
        super.init(nibName: nil, bundle: nil)
    }
    
    required init?(coder: NSCoder) {
        return nil
    }
    
    static func present() {
        EblanGrokPresent.presentChats()
    }
    
    override func viewDidLoad() {
        super.viewDidLoad()
        self.title = self.chat.title
        self.overrideUserInterfaceStyle = .dark
        self.view.backgroundColor = UIColor(red: 0.05, green: 0.05, blue: 0.07, alpha: 1.0)
        self.navigationController?.navigationBar.tintColor = .white
        self.navigationController?.navigationBar.titleTextAttributes = [.foregroundColor: UIColor.white]
        self.navigationItem.rightBarButtonItem = UIBarButtonItem(title: "Фон", style: .plain, target: self, action: #selector(self.backgroundPressed))
        
        self.backgroundView.translatesAutoresizingMaskIntoConstraints = false
        self.backgroundView.contentMode = .scaleAspectFill
        self.backgroundView.clipsToBounds = true
        self.backgroundView.isUserInteractionEnabled = false
        self.view.addSubview(self.backgroundView)
        
        self.transcriptView.translatesAutoresizingMaskIntoConstraints = false
        self.transcriptView.isEditable = false
        self.transcriptView.alwaysBounceVertical = true
        self.transcriptView.keyboardDismissMode = .interactive
        self.transcriptView.backgroundColor = UIColor.clear
        self.transcriptView.textContainerInset = UIEdgeInsets(top: 12.0, left: 12.0, bottom: 12.0, right: 12.0)
        self.view.addSubview(self.transcriptView)
        
        let inputBar = UIView()
        inputBar.translatesAutoresizingMaskIntoConstraints = false
        inputBar.backgroundColor = UIColor.clear
        self.view.addSubview(inputBar)
        
        self.inputField.translatesAutoresizingMaskIntoConstraints = false
        self.inputField.borderStyle = .none
        self.inputField.backgroundColor = UIColor(white: 0.14, alpha: 1.0)
        self.inputField.layer.cornerRadius = 22.0
        self.inputField.clipsToBounds = true
        self.inputField.leftView = UIView(frame: CGRect(x: 0, y: 0, width: 14, height: 1))
        self.inputField.leftViewMode = .always
        self.inputField.rightView = UIView(frame: CGRect(x: 0, y: 0, width: 14, height: 1))
        self.inputField.rightViewMode = .always
        self.inputField.textColor = .white
        self.inputField.attributedPlaceholder = NSAttributedString(string: "Введите запрос", attributes: [.foregroundColor: UIColor.white.withAlphaComponent(0.35)])
        self.inputField.returnKeyType = .send
        self.inputField.delegate = self
        inputBar.addSubview(self.inputField)
        
        self.sendButton.translatesAutoresizingMaskIntoConstraints = false
        self.sendButton.setTitle("Отпр.", for: .normal)
        self.sendButton.addTarget(self, action: #selector(self.sendPressed), for: .touchUpInside)
        inputBar.addSubview(self.sendButton)
        
        let bottomConstraint = inputBar.bottomAnchor.constraint(equalTo: self.view.safeAreaLayoutGuide.bottomAnchor)
        self.bottomConstraint = bottomConstraint
        
        NSLayoutConstraint.activate([
            self.backgroundView.leadingAnchor.constraint(equalTo: self.view.leadingAnchor),
            self.backgroundView.trailingAnchor.constraint(equalTo: self.view.trailingAnchor),
            self.backgroundView.topAnchor.constraint(equalTo: self.view.topAnchor),
            self.backgroundView.bottomAnchor.constraint(equalTo: self.view.bottomAnchor),
            self.transcriptView.leadingAnchor.constraint(equalTo: self.view.leadingAnchor),
            self.transcriptView.trailingAnchor.constraint(equalTo: self.view.trailingAnchor),
            self.transcriptView.topAnchor.constraint(equalTo: self.view.safeAreaLayoutGuide.topAnchor),
            self.transcriptView.bottomAnchor.constraint(equalTo: inputBar.topAnchor),
            inputBar.leadingAnchor.constraint(equalTo: self.view.leadingAnchor),
            inputBar.trailingAnchor.constraint(equalTo: self.view.trailingAnchor),
            bottomConstraint,
            self.inputField.leadingAnchor.constraint(equalTo: inputBar.leadingAnchor, constant: 10.0),
            self.inputField.topAnchor.constraint(equalTo: inputBar.topAnchor, constant: 8.0),
            self.inputField.bottomAnchor.constraint(equalTo: inputBar.bottomAnchor, constant: -8.0),
            self.inputField.heightAnchor.constraint(equalToConstant: 38.0),
            self.sendButton.leadingAnchor.constraint(equalTo: self.inputField.trailingAnchor, constant: 8.0),
            self.sendButton.trailingAnchor.constraint(equalTo: inputBar.trailingAnchor, constant: -10.0),
            self.sendButton.centerYAnchor.constraint(equalTo: self.inputField.centerYAnchor)
        ])
        self.sendButton.setContentHuggingPriority(.required, for: .horizontal)
        self.sendButton.setContentCompressionResistancePriority(.required, for: .horizontal)
        
        NotificationCenter.default.addObserver(self, selector: #selector(self.keyboardWillChange(_:)), name: UIResponder.keyboardWillChangeFrameNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(self.keyboardWillChange(_:)), name: UIResponder.keyboardWillHideNotification, object: nil)
        
        self.reloadBackground()
        self.reloadTranscriptFromStore()
        if self.chat.messages.isEmpty {
            let greet = UILabel()
            greet.tag = 92001
            greet.translatesAutoresizingMaskIntoConstraints = false
            greet.textAlignment = .center
            greet.numberOfLines = 0
            greet.textColor = .white
            greet.font = UIFont.systemFont(ofSize: 28.0, weight: .semibold)
            if EblanGrokSettings.tsundere {
                greet.text = "✨\nЧ-что надо? Не то чтобы я ждала…"
            } else {
                greet.text = "✨\nПривет! За дело?"
            }
            self.view.insertSubview(greet, belowSubview: self.transcriptView)
            NSLayoutConstraint.activate([
                greet.centerXAnchor.constraint(equalTo: self.view.centerXAnchor),
                greet.centerYAnchor.constraint(equalTo: self.view.centerYAnchor, constant: -40.0),
                greet.leadingAnchor.constraint(equalTo: self.view.leadingAnchor, constant: 24.0),
                greet.trailingAnchor.constraint(equalTo: self.view.trailingAnchor, constant: -24.0)
            ])
        }
        if EblanGrokSettings.apiKey() == nil {
            self.appendLine(author: "EblanGramm", text: "Сначала нажми «Ключ» в списке чатов и вставь API-ключ xAI (console.x.ai).", color: UIColor.secondaryLabel)
        }
    }
    
    private func reloadBackground() {
        if self.chat.hasCustomBackground, let url = EblanGrokStore.backgroundUrl(chatId: self.chatId), FileManager.default.fileExists(atPath: url.path) {
            self.backgroundView.image = UIImage(contentsOfFile: url.path)
            self.backgroundView.alpha = 0.28
        } else {
            self.backgroundView.image = nil
            self.backgroundView.alpha = 0.0
        }
    }
    
    private func reloadTranscriptFromStore() {
        self.transcript.setAttributedString(NSAttributedString())
        self.transcriptView.attributedText = self.transcript
        for message in self.chat.messages {
            if message.role == "user" {
                self.appendLine(author: "Я", text: message.content, color: UIColor.systemBlue)
            } else if message.role == "assistant" {
                self.appendLine(author: "Grok", text: message.content, color: UIColor.systemPurple)
            }
        }
    }
    
    private func persist() {
        self.chat.updatedAt = Date().timeIntervalSince1970
        EblanGrokStore.updateChat(self.chat)
        if self.chat.title == "Новый чат", let first = self.chat.messages.first(where: { $0.role == "user" }) {
            let title = String(first.content.prefix(40))
            self.chat.title = title
            self.title = title
            EblanGrokStore.updateChat(self.chat)
        }
    }
    
    @objc private func keyboardWillChange(_ notification: Notification) {
        guard let bottomConstraint = self.bottomConstraint else {
            return
        }
        var overlap: CGFloat = 0.0
        if notification.name != UIResponder.keyboardWillHideNotification, let frameValue = notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue {
            let keyboardFrame = self.view.convert(frameValue.cgRectValue, from: nil)
            overlap = max(0.0, self.view.bounds.maxY - keyboardFrame.minY - self.view.safeAreaInsets.bottom)
        }
        bottomConstraint.constant = -overlap
        let duration = (notification.userInfo?[UIResponder.keyboardAnimationDurationUserInfoKey] as? NSNumber)?.doubleValue ?? 0.25
        UIView.animate(withDuration: duration, animations: {
            self.view.layoutIfNeeded()
        })
    }
    
    @objc private func backgroundPressed() {
        let alert = UIAlertController(title: "Фон чата", message: nil, preferredStyle: .actionSheet)
        alert.addAction(UIAlertAction(title: "Выбрать фото", style: .default, handler: { [weak self] _ in
            var configuration = PHPickerConfiguration()
            configuration.selectionLimit = 1
            configuration.filter = .images
            let picker = PHPickerViewController(configuration: configuration)
            picker.delegate = self
            self?.present(picker, animated: true, completion: nil)
        }))
        alert.addAction(UIAlertAction(title: "Убрать фон", style: .destructive, handler: { [weak self] _ in
            guard let self = self else { return }
            if let url = EblanGrokStore.backgroundUrl(chatId: self.chatId) {
                try? FileManager.default.removeItem(at: url)
            }
            self.chat.hasCustomBackground = false
            self.persist()
            self.reloadBackground()
        }))
        alert.addAction(UIAlertAction(title: "Отмена", style: .cancel, handler: nil))
        self.present(alert, animated: true, completion: nil)
    }
    
    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true, completion: nil)
        guard let provider = results.first?.itemProvider, provider.canLoadObject(ofClass: UIImage.self) else {
            return
        }
        provider.loadObject(ofClass: UIImage.self) { [weak self] object, _ in
            guard let self = self, let image = object as? UIImage, let url = EblanGrokStore.backgroundUrl(chatId: self.chatId) else {
                return
            }
            let size = image.size
            let scale = min(1.0, 1600.0 / max(size.width, size.height))
            let target = CGSize(width: floor(size.width * scale), height: floor(size.height * scale))
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1.0
            let renderer = UIGraphicsImageRenderer(size: target, format: format)
            let scaled = renderer.image { _ in
                image.draw(in: CGRect(origin: .zero, size: target))
            }
            let ok = (try? scaled.jpegData(compressionQuality: 0.85)?.write(to: url, options: .atomic)) != nil
            DispatchQueue.main.async {
                if ok {
                    self.chat.hasCustomBackground = true
                    self.persist()
                    self.reloadBackground()
                }
            }
        }
    }
    
    static func presentKeyAlert(from controller: UIViewController) {
        let alert = UIAlertController(title: "Grok", message: "API-ключ xAI и модель. Ключ только на этом устройстве.", preferredStyle: .alert)
        alert.addTextField { field in
            field.placeholder = "xai-…"
            field.isSecureTextEntry = true
            field.autocorrectionType = .no
            field.autocapitalizationType = .none
            field.text = EblanGrokSettings.apiKey()
        }
        alert.addTextField { field in
            field.placeholder = "Модель, по умолчанию \(EblanGrokSettings.defaultModel)"
            field.autocorrectionType = .no
            field.autocapitalizationType = .none
            field.text = EblanGrokSettings.model
        }
        alert.addAction(UIAlertAction(title: "Отмена", style: .cancel, handler: nil))
        alert.addAction(UIAlertAction(title: "Удалить ключ", style: .destructive, handler: { _ in
            EblanGrokSettings.setApiKey(nil)
        }))
        alert.addAction(UIAlertAction(title: "Сохранить", style: .default, handler: { [weak alert] _ in
            EblanGrokSettings.setApiKey(alert?.textFields?.first?.text)
            EblanGrokSettings.model = alert?.textFields?.last?.text ?? ""
        }))
        controller.present(alert, animated: true, completion: nil)
    }
    
    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        self.sendPressed()
        return true
    }
    
    private func appendLine(author: String, text: String, color: UIColor) {
        let header = NSAttributedString(string: author + "\n", attributes: [
            .font: UIFont.boldSystemFont(ofSize: 15.0),
            .foregroundColor: color
        ])
        let body = NSAttributedString(string: text + "\n\n", attributes: [
            .font: UIFont.systemFont(ofSize: 16.0),
            .foregroundColor: UIColor.label
        ])
        self.transcript.append(header)
        self.transcript.append(body)
        self.transcriptView.attributedText = self.transcript
        let length = self.transcript.length
        if length > 0 {
            self.transcriptView.scrollRangeToVisible(NSRange(location: length - 1, length: 1))
        }
    }
    
    @objc private func sendPressed() {
        guard !self.isSending else {
            return
        }
        guard let text = self.inputField.text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else {
            return
        }
        guard let apiKey = EblanGrokSettings.apiKey() else {
            EblanGrokChatViewController.presentKeyAlert(from: self)
            return
        }
        guard let url = URL(string: "https://api.x.ai/v1/chat/completions") else {
            return
        }
        self.inputField.text = nil
        self.view.viewWithTag(92001)?.removeFromSuperview()
        self.appendLine(author: "Я", text: text, color: UIColor.systemBlue)
        self.chat.messages.append(EblanGrokStore.Message(role: "user", content: text, createdAt: Date().timeIntervalSince1970))
        if self.chat.messages.count > 80 {
            self.chat.messages = Array(self.chat.messages.suffix(80))
        }
        self.persist()
        
        let system = "You are Grok, a helpful assistant inside the EblanGramm Telegram client. Answer in the user's language." + EblanGrokPersona.systemPromptExtra
        var messages: [[String: String]] = [["role": "system", "content": system]]
        for message in self.chat.messages.suffix(40) {
            messages.append(["role": message.role, "content": message.content])
        }
        let payload: [String: Any] = [
            "model": EblanGrokSettings.model,
            "messages": messages,
            "stream": false
        ]
        guard let body = try? JSONSerialization.data(withJSONObject: payload, options: []) else {
            return
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 120.0
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer " + apiKey, forHTTPHeaderField: "Authorization")
        request.httpBody = body
        
        self.isSending = true
        self.sendButton.isEnabled = false
        self.title = "Grok думает…"
        
        let task = URLSession.shared.dataTask(with: request) { [weak self] data, response, error in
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
                guard let self = self else {
                    return
                }
                self.isSending = false
                self.sendButton.isEnabled = true
                self.title = self.chat.title
                if let answer = finalAnswer {
                    self.chat.messages.append(EblanGrokStore.Message(role: "assistant", content: answer, createdAt: Date().timeIntervalSince1970))
                    self.persist()
                    self.appendLine(author: "Grok", text: answer, color: UIColor.systemPurple)
                } else {
                    self.appendLine(author: "EblanGramm", text: finalFailure ?? "Ошибка", color: UIColor.systemRed)
                }
            }
        }
        task.resume()
    }
}

/// Tab-bar host that replaces the News tab with Grok chats.
public final class EblanGrokTabController: ViewController {
    private let embeddedNavigation: UINavigationController
    
    public init() {
        self.embeddedNavigation = UINavigationController(rootViewController: EblanGrokChatsTabRoot())
        super.init(navigationBarPresentationData: nil)
        self.title = "Grok"
        self.tabBarItem.title = "Grok"
        let icon = UIImage(systemName: "sparkles")
        self.tabBarItem.image = icon
        self.tabBarItem.selectedImage = icon
    }
    
    required public init(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    override public func loadDisplayNode() {
        let node = ASDisplayNode()
        node.backgroundColor = UIColor.systemBackground
        self.displayNode = node
        self.displayNodeDidLoad()
    }
    
    override public func displayNodeDidLoad() {
        super.displayNodeDidLoad()
        self.addChild(self.embeddedNavigation)
        self.embeddedNavigation.view.frame = self.displayNode.bounds
        self.embeddedNavigation.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        self.displayNode.view.addSubview(self.embeddedNavigation.view)
        self.embeddedNavigation.didMove(toParent: self)
    }
    
    override public func containerLayoutUpdated(_ layout: ContainerViewLayout, transition: ContainedViewLayoutTransition) {
        super.containerLayoutUpdated(layout, transition: transition)
        self.embeddedNavigation.view.frame = CGRect(origin: CGPoint(), size: layout.size)
    }
}

/// Root of the Grok tab (no Done button — it's a tab).
final class EblanGrokChatsTabRoot: UITableViewController {
    private var chats: [EblanGrokStore.Chat] = []
    
    init() {
        super.init(style: .insetGrouped)
    }
    
    required init?(coder: NSCoder) {
        return nil
    }
    
    override func viewDidLoad() {
        super.viewDidLoad()
        self.title = "Grok"
        self.overrideUserInterfaceStyle = .dark
        self.view.backgroundColor = UIColor(red: 0.05, green: 0.05, blue: 0.07, alpha: 1.0)
        self.tableView.backgroundColor = .clear
        self.navigationController?.navigationBar.tintColor = .white
        self.navigationController?.navigationBar.titleTextAttributes = [.foregroundColor: UIColor.white]
        self.navigationItem.leftBarButtonItem = UIBarButtonItem(title: "Ключ", style: .plain, target: self, action: #selector(self.keyPressed))
        self.navigationItem.rightBarButtonItem = UIBarButtonItem(title: "Новый чат", style: .plain, target: self, action: #selector(self.addPressed))
        self.tableView.register(UITableViewCell.self, forCellReuseIdentifier: "cell")
        self.reload()
    }
    
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        self.reload()
    }
    
    private func reload() {
        self.chats = EblanGrokStore.loadChats()
        self.tableView.reloadData()
    }
    
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return max(1, self.chats.count)
    }
    
    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        return "Вместо вкладки «Новости». История только на устройстве. Модель: \(EblanGrokSettings.model)."
    }
    
    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "cell", for: indexPath)
        if self.chats.isEmpty {
            cell.textLabel?.text = "Нет чатов — нажми «+»"
            cell.textLabel?.textColor = UIColor.secondaryLabel
            cell.accessoryType = .none
            cell.selectionStyle = .none
        } else {
            let chat = self.chats[indexPath.row]
            cell.textLabel?.text = chat.title
            cell.textLabel?.textColor = UIColor.label
            cell.accessoryType = .disclosureIndicator
            cell.selectionStyle = .default
        }
        return cell
    }
    
    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard indexPath.row < self.chats.count else {
            return
        }
        self.navigationController?.pushViewController(EblanGrokChatViewController(chatId: self.chats[indexPath.row].id), animated: true)
    }
    
    override func tableView(_ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        guard indexPath.row < self.chats.count else {
            return nil
        }
        let chat = self.chats[indexPath.row]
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
    
    @objc private func addPressed() {
        let chat = EblanGrokStore.createChat()
        self.reload()
        self.navigationController?.pushViewController(EblanGrokChatViewController(chatId: chat.id), animated: true)
    }
    
    @objc private func keyPressed() {
        EblanGrokChatViewController.presentKeyAlert(from: self)
    }
}
