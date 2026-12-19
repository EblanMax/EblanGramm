import Foundation
import UIKit
import LocalAuthentication
import Security
import TelegramCore
import Display
import ChatMessageItemView
import SwiftSignalKit
import AccountContext
import ChatPresentationInterfaceState

/// EblanGramm v6 UI helpers (local-only). Self-destructing / TTL media is intentionally not handled.
enum EblanV6UI {
    static func presentEditHistory(messageId: EngineMessage.Id, from hostView: UIView?) {
        let versions = EblanEditHistory.versions(messageId: messageId)
        let alert = UIAlertController(title: "История правок", message: nil, preferredStyle: .actionSheet)
        let df = DateFormatter()
        df.locale = Locale(identifier: "ru_RU")
        df.dateFormat = "d MMM yyyy, HH:mm:ss"
        if versions.isEmpty {
            alert.message = "Пока нет сохранённых предыдущих версий. Новые правки будут запоминаться локально."
        } else {
            var lines: [String] = []
            for (i, v) in versions.enumerated().reversed() {
                let when = df.string(from: Date(timeIntervalSince1970: TimeInterval(v.editedAt)))
                let preview = v.text.count > 280 ? String(v.text.prefix(280)) + "…" : v.text
                lines.append("\(versions.count - i). \(when)\n\(preview)")
            }
            alert.message = lines.joined(separator: "\n\n")
        }
        alert.addAction(UIAlertAction(title: "Закрыть", style: .cancel))
        present(alert, from: hostView)
    }
    
    static func present(_ alert: UIAlertController, from hostView: UIView?) {
        guard let root = hostView?.window?.rootViewController ?? topViewController() else { return }
        var presenter = root
        while let presented = presenter.presentedViewController {
            presenter = presented
        }
        if let pop = alert.popoverPresentationController, let hostView {
            pop.sourceView = hostView
            pop.sourceRect = CGRect(x: hostView.bounds.midX, y: hostView.bounds.midY, width: 1, height: 1)
        }
        presenter.present(alert, animated: true)
    }
    
    static func topViewController(base: UIViewController? = nil) -> UIViewController? {
        let base = base ?? UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }
            .first { $0.isKeyWindow }?.rootViewController
        if let nav = base as? UINavigationController {
            return topViewController(base: nav.visibleViewController)
        }
        if let tab = base as? UITabBarController {
            return topViewController(base: tab.selectedViewController)
        }
        if let presented = base?.presentedViewController {
            return topViewController(base: presented)
        }
        return base
    }
    
    static func confirm(title: String, message: String, confirmTitle: String, from hostView: UIView?, onConfirm: @escaping () -> Void) {
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Отмена", style: .cancel))
        alert.addAction(UIAlertAction(title: confirmTitle, style: .default, handler: { _ in onConfirm() }))
        present(alert, from: hostView)
    }
    
    static func authenticateIfNeeded(reason: String, completion: @escaping (Bool) -> Void) {
        guard EblanHiddenChats.requireAuth else {
            completion(true)
            return
        }
        let context = LAContext()
        var error: NSError?
        if context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) {
            context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) { ok, _ in
                DispatchQueue.main.async { completion(ok) }
            }
        } else {
            // Fallback password prompt
            let alert = UIAlertController(title: "Скрытые чаты", message: "Введите код доступа", preferredStyle: .alert)
            alert.addTextField { $0.isSecureTextEntry = true; $0.placeholder = "Код" }
            alert.addAction(UIAlertAction(title: "Отмена", style: .cancel, handler: { _ in completion(false) }))
            alert.addAction(UIAlertAction(title: "OK", style: .default, handler: { _ in
                let code = alert.textFields?.first?.text ?? ""
                completion(code == EblanHiddenChats.revealCode)
            }))
            present(alert, from: nil)
        }
    }
    
    static func maybeUnlockHiddenFromSearch(text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed == EblanHiddenChats.revealCode else { return }
        authenticateIfNeeded(reason: "Показать скрытые чаты") { ok in
            guard ok else { return }
            EblanHiddenChats.sessionUnlocked = true
            NotificationCenter.default.post(name: EblanHiddenChats.changedNotification, object: nil)
        }
    }
    
    /// Quick Grok completion using Keychain key (same path as Grok chats).
    enum GrokPersonaUse {
        case plain
        case tone
        case factual
    }
    
    static func grokComplete(system: String, user: String, persona: GrokPersonaUse = .tone, completion: @escaping (String?) -> Void) {
        guard let key = EblanGrokKeychain.apiKey() else {
            completion(nil)
            return
        }
        let model = UserDefaults.standard.string(forKey: "eblan_grok_model")?.trimmingCharacters(in: .whitespacesAndNewlines)
        let modelName = (model?.isEmpty == false) ? model! : "grok-4.7"
        let systemFull: String
        switch persona {
        case .plain:
            systemFull = system
        case .tone:
            systemFull = system + EblanGrokPersona.systemPromptExtra
        case .factual:
            systemFull = system + EblanGrokPersona.systemPromptExtraFactual
        }
        let body: [String: Any] = [
            "model": modelName,
            "messages": [
                ["role": "system", "content": systemFull],
                ["role": "user", "content": user]
            ],
            "temperature": 0.6
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: body) else {
            completion(nil)
            return
        }
        var req = URLRequest(url: URL(string: "https://api.x.ai/v1/chat/completions")!)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        req.httpBody = data
        URLSession.shared.dataTask(with: req) { data, _, _ in
            DispatchQueue.main.async {
                guard let data,
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let choices = json["choices"] as? [[String: Any]],
                      let message = choices.first?["message"] as? [String: Any],
                      let content = message["content"] as? String else {
                    completion(nil)
                    return
                }
                completion(content)
            }
        }.resume()
    }
}

/// Thin Keychain reader matching EblanGrokSettings without importing PeerInfoScreen.
enum EblanGrokKeychain {
    private static let service = "org.eblangramm.grok"
    private static let account = "xai-api-key"
    
    static func apiKey() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data, let s = String(data: data, encoding: .utf8), !s.isEmpty else {
            return nil
        }
        return s
    }
}


enum EblanV6AntiMisclickBypass {
    private static var armed = false
    static func arm() { armed = true }
    static func consume() -> Bool {
        if armed {
            armed = false
            return true
        }
        return false
    }
}


enum EblanV6Summarize {
    private static let tag = 92077
    
    static func attachIfNeeded(to controller: ChatControllerImpl, unread: Int) {
        let view = controller.view!
        if unread < 50 {
            view.viewWithTag(tag)?.removeFromSuperview()
            return
        }
        if view.viewWithTag(tag) != nil { return }
        let button = UIButton(type: .system)
        button.tag = tag
        button.setTitle("  Пересказать  ", for: .normal)
        button.titleLabel?.font = UIFont.systemFont(ofSize: 14, weight: .semibold)
        button.setTitleColor(.white, for: .normal)
        button.backgroundColor = UIColor(red: 0.45, green: 0.20, blue: 0.95, alpha: 0.95)
        button.layer.cornerRadius = 18
        button.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(button)
        NSLayoutConstraint.activate([
            button.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -16),
            button.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -120),
            button.heightAnchor.constraint(equalToConstant: 36)
        ])
        button.addAction(UIAction { [weak controller] _ in
            guard let controller else { return }
            run(controller: controller)
        }, for: .touchUpInside)
    }
    
    private static func run(controller: ChatControllerImpl) {
        let loading = UIAlertController(title: "Grok", message: "Собираю выжимку непрочитанных…", preferredStyle: .alert)
        EblanV6UI.present(loading, from: controller.view)
        let title = controller.presentationInterfaceState.renderedPeer?.peer?.debugDisplayTitle ?? "чат"
        let unread = Int(controller.chatDisplayNode.navigateButtons.unreadCount)
        var lines: [String] = []
        controller.chatDisplayNode.historyNode.forEachItemNode { node in
            if let itemNode = node as? ChatMessageItemView, let item = itemNode.item {
                let text = item.message.text.trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty {
                    let author = item.message.author.map { EnginePeer($0).compactDisplayTitle } ?? "?"
                    lines.append("\(author): \(text)")
                }
            }
        }
        let body: String
        if lines.isEmpty {
            body = "В чате «\(title)» накопилось \(unread) непрочитанных. Дай краткую выжимку в 3–4 буллета на русском."
        } else {
            let joined = lines.suffix(80).joined(separator: "\n")
            body = "Чат «\(title)», непрочитанных ~\(unread). Сообщения:\n\(joined)\n\nСделай краткую выжимку в 3–4 буллета на русском."
        }
        EblanV6UI.grokComplete(system: "You summarize Telegram chats for the user. Be concise and factual.", user: body, persona: .factual) { text in
            loading.dismiss(animated: true) {
                let result = UIAlertController(title: "Выжимка", message: text ?? "Не удалось получить ответ. Проверь ключ xAI в Grok.", preferredStyle: .alert)
                result.addAction(UIAlertAction(title: "OK", style: .cancel))
                EblanV6UI.present(result, from: controller.view)
            }
        }
    }
}



enum EblanV6AIInput {
    static func presentQuickMenu(hostView: UIView?, currentText: String, completion: @escaping (String?) -> Void) {
        let text = currentText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            let alert = UIAlertController(title: "Grok", message: "Сначала напиши текст в поле ввода.", preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "OK", style: .cancel))
            EblanV6UI.present(alert, from: hostView)
            completion(nil)
            return
        }
        let sheet = UIAlertController(title: "Grok", message: "Что сделать с текстом?", preferredStyle: .actionSheet)
        var actions: [(String, String, EblanV6UI.GrokPersonaUse)] = [
            ("Исправить ошибки", "Fix spelling and grammar. Keep the same language. Return only the corrected text.", .plain),
            ("Перевести на английский", "Translate to natural English. Return only the translation.", .plain),
            ("Сделать агрессивнее", "Rewrite more aggressive and blunt, same language. Return only the rewritten text.", .plain),
            ("Сделать вежливее", "Rewrite more polite and soft, same language. Return only the rewritten text.", .plain)
        ]
        let mode = EblanGrokPersona.mode
        if mode != .normal && !EblanGrokPersona.systemPromptExtra.isEmpty {
            actions.append(("В стиле режима «\(mode.title)»", "Rewrite the user's message in the persona's voice and style described below, same language, keep the meaning. Return only the rewritten message text, no comments.", .tone))
        }
        for (title, system, persona) in actions {
            sheet.addAction(UIAlertAction(title: title, style: .default, handler: { _ in
                let loading = UIAlertController(title: "Grok", message: "Думаю…", preferredStyle: .alert)
                EblanV6UI.present(loading, from: hostView)
                EblanV6UI.grokComplete(system: system, user: text, persona: persona) { result in
                    loading.dismiss(animated: true) {
                        completion(result)
                        if result == nil {
                            let fail = UIAlertController(title: "Grok", message: "Не удалось. Проверь ключ xAI.", preferredStyle: .alert)
                            fail.addAction(UIAlertAction(title: "OK", style: .cancel))
                            EblanV6UI.present(fail, from: hostView)
                        }
                    }
                }
            }))
        }
        sheet.addAction(UIAlertAction(title: "Отмена", style: .cancel, handler: { _ in completion(nil) }))
        EblanV6UI.present(sheet, from: hostView)
    }
}


/// EblanGramm v8: «Защита» — Grok drafts a reply defending the user against the selected message(s).
enum EblanDefense {
    static func line(for message: EngineRawMessage) -> String? {
        var text = message.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty {
            let hasMedia = message.media.contains(where: { !($0 is TelegramMediaWebpage) })
            if hasMedia {
                text = "[медиа]"
            } else {
                return nil
            }
        }
        let name: String
        if message.flags.contains(.Incoming) {
            name = message.author?.debugDisplayTitle ?? "Собеседник"
        } else {
            name = "Я"
        }
        return "\(name): \(text)"
    }
    
    static func findChatController(from view: UIView?) -> ChatControllerImpl? {
        var responder: UIResponder? = view
        while let current = responder {
            if let controller = current as? ChatControllerImpl {
                return controller
            }
            responder = current.next
        }
        return nil
    }
    
    static func run(messages: [EngineRawMessage], hostView: UIView?, chatController: ChatControllerImpl?) {
        let sorted = messages.sorted(by: { $0.index < $1.index })
        var lines: [String] = []
        for message in sorted {
            if let line = line(for: message) {
                lines.append(line)
            }
        }
        guard !lines.isEmpty else {
            let alert = UIAlertController(title: "Защита", message: "В выбранных сообщениях нет текста.", preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "OK", style: .cancel))
            EblanV6UI.present(alert, from: hostView)
            return
        }
        let loading = UIAlertController(title: "🛡 Защита", message: "Grok готовит ответ…", preferredStyle: .alert)
        EblanV6UI.present(loading, from: hostView)
        let user = "Сообщения из переписки (по порядку):\n" + lines.joined(separator: "\n") + "\n\nПодготовь ответ в защиту моей позиции."
        EblanV6UI.grokComplete(system: EblanFeatures.defenseSystemPrompt, user: user, persona: .plain) { text in
            loading.dismiss(animated: true) {
                guard let text = text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else {
                    let fail = UIAlertController(title: "Защита", message: "Не удалось получить ответ. Проверь ключ xAI в настройках Grok.", preferredStyle: .alert)
                    fail.addAction(UIAlertAction(title: "OK", style: .cancel))
                    EblanV6UI.present(fail, from: hostView)
                    return
                }
                let result = UIAlertController(title: "🛡 Защита", message: text, preferredStyle: .alert)
                if let chatController = chatController {
                    result.addAction(UIAlertAction(title: "Вставить в чат", style: .default, handler: { [weak chatController] _ in
                        guard let chatController = chatController else {
                            UIPasteboard.general.string = text
                            return
                        }
                        let current = chatController.presentationInterfaceState.interfaceState.effectiveInputState.inputText.string
                        let combined = current.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? text : current + "\n" + text
                        chatController.updateTextInputState(ChatTextInputState(inputText: NSAttributedString(string: combined)))
                    }))
                }
                result.addAction(UIAlertAction(title: "Скопировать", style: .default, handler: { _ in
                    UIPasteboard.general.string = text
                }))
                result.addAction(UIAlertAction(title: "Закрыть", style: .cancel))
                EblanV6UI.present(result, from: hostView)
            }
        }
    }
    
    static func runSelected(ids: [EngineMessage.Id], context: AccountContext, hostView: UIView?, chatController: ChatControllerImpl?) {
        let _ = (context.engine.messages.getMessagesLoadIfNecessary(ids, strategy: .local)
        |> deliverOnMainQueue).start(next: { result in
            if case let .result(messages) = result {
                run(messages: messages, hostView: hostView, chatController: chatController)
            }
        })
    }
}


/// EblanGramm v8: floating «Защита» button shown while messages are selected in a chat.
enum EblanDefenseSelectionButton {
    static let tag = 92078
    
    static func update(controller: ChatControllerImpl?, state: ChatPresentationInterfaceState) {
        guard let controller = controller, controller.isNodeLoaded else {
            return
        }
        let view = controller.view!
        let selected = state.interfaceState.selectionState?.selectedIds ?? Set<EngineMessage.Id>()
        let isSecret = selected.first?.peerId.namespace == Namespaces.Peer.SecretChat
        guard !selected.isEmpty, !isSecret else {
            view.viewWithTag(tag)?.removeFromSuperview()
            return
        }
        if view.viewWithTag(tag) != nil {
            view.bringSubviewToFront(view.viewWithTag(tag)!)
            return
        }
        let button = UIButton(type: .system)
        button.tag = tag
        button.setTitle("  🛡 Защита  ", for: .normal)
        button.titleLabel?.font = UIFont.systemFont(ofSize: 14.0, weight: .semibold)
        button.setTitleColor(.white, for: .normal)
        button.backgroundColor = UIColor(red: 0.45, green: 0.20, blue: 0.95, alpha: 0.95)
        button.layer.cornerRadius = 18.0
        button.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(button)
        NSLayoutConstraint.activate([
            button.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            button.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -120.0),
            button.heightAnchor.constraint(equalToConstant: 36.0)
        ])
        button.addAction(UIAction { [weak controller] _ in
            guard let controller = controller else {
                return
            }
            let ids = Array(controller.presentationInterfaceState.interfaceState.selectionState?.selectedIds ?? Set<EngineMessage.Id>())
            guard !ids.isEmpty else {
                return
            }
            EblanDefense.runSelected(ids: ids, context: controller.context, hostView: controller.view, chatController: controller)
        }, for: .touchUpInside)
    }
}
