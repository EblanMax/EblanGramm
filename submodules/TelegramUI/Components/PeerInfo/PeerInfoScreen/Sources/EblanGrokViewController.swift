import Foundation
import UIKit
import Security

/// EblanGramm: simple chat with Grok through the xAI API (OpenAI-compatible chat completions).
/// The API key is typed in by the user and kept in the device Keychain; it is never part of the app or the repo.
enum EblanGrokSettings {
    static let modelKey = "eblan_grok_model"
    static let defaultModel = "grok-4.7"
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
        query[kSecReturnData as String] = kCFBooleanTrue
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

final class EblanGrokViewController: UIViewController, UITextFieldDelegate {
    private let transcriptView = UITextView()
    private let inputField = UITextField()
    private let sendButton = UIButton(type: .system)
    private var bottomConstraint: NSLayoutConstraint?
    private var history: [[String: String]] = []
    private var isSending = false
    private let transcript = NSMutableAttributedString()
    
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
        let navigationController = UINavigationController(rootViewController: EblanGrokViewController())
        top?.present(navigationController, animated: true, completion: nil)
    }
    
    override func viewDidLoad() {
        super.viewDidLoad()
        
        self.title = "Grok"
        self.view.backgroundColor = UIColor.systemBackground
        self.navigationItem.leftBarButtonItem = UIBarButtonItem(title: "Ключ", style: .plain, target: self, action: #selector(self.settingsPressed))
        self.navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .done, target: self, action: #selector(self.donePressed))
        
        self.transcriptView.translatesAutoresizingMaskIntoConstraints = false
        self.transcriptView.isEditable = false
        self.transcriptView.alwaysBounceVertical = true
        self.transcriptView.keyboardDismissMode = .interactive
        self.transcriptView.textContainerInset = UIEdgeInsets(top: 12.0, left: 12.0, bottom: 12.0, right: 12.0)
        self.view.addSubview(self.transcriptView)
        
        let inputBar = UIView()
        inputBar.translatesAutoresizingMaskIntoConstraints = false
        inputBar.backgroundColor = UIColor.secondarySystemBackground
        self.view.addSubview(inputBar)
        
        self.inputField.translatesAutoresizingMaskIntoConstraints = false
        self.inputField.borderStyle = .roundedRect
        self.inputField.placeholder = "Спросить Grok…"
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
        
        if EblanGrokSettings.apiKey() == nil {
            self.appendLine(author: "EblanGramm", text: "Нажми «Ключ» слева сверху и вставь свой API-ключ xAI (console.x.ai). Ключ хранится только в связке ключей этого устройства. Модель сейчас: \(EblanGrokSettings.model).", color: UIColor.secondaryLabel)
        } else {
            self.appendLine(author: "EblanGramm", text: "Модель: \(EblanGrokSettings.model). Пиши вопрос внизу.", color: UIColor.secondaryLabel)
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
    
    @objc private func donePressed() {
        self.view.endEditing(true)
        self.dismiss(animated: true, completion: nil)
    }
    
    @objc private func settingsPressed() {
        let alert = UIAlertController(title: "Grok", message: "API-ключ xAI и модель. Ключ хранится только на этом устройстве.", preferredStyle: .alert)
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
        alert.addAction(UIAlertAction(title: "Удалить ключ", style: .destructive, handler: { [weak self] _ in
            EblanGrokSettings.setApiKey(nil)
            self?.appendLine(author: "EblanGramm", text: "Ключ удалён.", color: UIColor.secondaryLabel)
        }))
        alert.addAction(UIAlertAction(title: "Сохранить", style: .default, handler: { [weak self, weak alert] _ in
            let key = alert?.textFields?.first?.text
            let model = alert?.textFields?.last?.text ?? ""
            EblanGrokSettings.setApiKey(key)
            EblanGrokSettings.model = model
            self?.appendLine(author: "EblanGramm", text: "Сохранено. Модель: \(EblanGrokSettings.model).", color: UIColor.secondaryLabel)
        }))
        self.present(alert, animated: true, completion: nil)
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
            self.settingsPressed()
            return
        }
        guard let url = URL(string: "https://api.x.ai/v1/chat/completions") else {
            return
        }
        self.inputField.text = nil
        self.appendLine(author: "Я", text: text, color: UIColor.systemBlue)
        self.history.append(["role": "user", "content": text])
        if self.history.count > 30 {
            self.history.removeFirst(self.history.count - 30)
        }
        
        var messages: [[String: String]] = [["role": "system", "content": "You are Grok, a helpful assistant inside the EblanGramm Telegram client. Answer in the user's language."]]
        messages.append(contentsOf: self.history)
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
                self.title = "Grok"
                if let answer = finalAnswer {
                    self.history.append(["role": "assistant", "content": answer])
                    self.appendLine(author: "Grok", text: answer, color: UIColor.systemPurple)
                } else {
                    self.appendLine(author: "EblanGramm", text: finalFailure ?? "Ошибка", color: UIColor.systemRed)
                }
            }
        }
        task.resume()
    }
}
