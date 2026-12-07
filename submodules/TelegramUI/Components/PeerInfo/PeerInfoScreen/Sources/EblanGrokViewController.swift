import Foundation
import TelegramCore
import UIKit
import Display
import AsyncDisplayKit
import Security
import AccountContext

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
    
    static func presentKeyAlert(from controller: UIViewController, completion: (() -> Void)? = nil) {
        let alert = UIAlertController(title: "Grok", message: "API-ключ xAI и модель. Ключ только на этом устройстве (Keychain).", preferredStyle: .alert)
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
            completion?()
        }))
        alert.addAction(UIAlertAction(title: "Сохранить", style: .default, handler: { [weak alert] _ in
            EblanGrokSettings.setApiKey(alert?.textFields?.first?.text)
            EblanGrokSettings.model = alert?.textFields?.last?.text ?? ""
            completion?()
        }))
        controller.present(alert, animated: true, completion: nil)
    }
}

/// EblanGramm v7: Settings → Grok and the Grok tab both show EblanGrokHomeViewController.
enum EblanGrokPresent {
    static func makeNavigation(context: AccountContext?, showsClose: Bool) -> UINavigationController {
        let navigation = UINavigationController(rootViewController: EblanGrokHomeViewController(context: context, showsClose: showsClose))
        navigation.overrideUserInterfaceStyle = .dark
        navigation.setNavigationBarHidden(true, animated: false)
        navigation.navigationBar.barStyle = .black
        navigation.navigationBar.tintColor = .white
        return navigation
    }
    
    static func presentChats(context: AccountContext? = nil, from controller: UIViewController? = nil) {
        var top: UIViewController? = controller
        if top == nil {
            let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            let windows = scenes.flatMap { $0.windows }
            guard let window = windows.first(where: { $0.isKeyWindow }) ?? windows.first else {
                return
            }
            top = window.rootViewController
        }
        while let presented = top?.presentedViewController {
            top = presented
        }
        let navigation = makeNavigation(context: context, showsClose: true)
        navigation.modalPresentationStyle = .fullScreen
        top?.present(navigation, animated: true, completion: nil)
    }
}

/// Tab-bar host that replaces the News tab with the Grok home (same UI as Settings → Grok).
public final class EblanGrokTabController: ViewController {
    private let embeddedNavigation: UINavigationController
    private var lastBottomInset: CGFloat = 0.0
    
    public init(context: AccountContext?) {
        self.embeddedNavigation = EblanGrokPresent.makeNavigation(context: context, showsClose: false)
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
        node.backgroundColor = UIColor.black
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
        self.lastBottomInset = layout.intrinsicInsets.bottom
        self.updateBottomInset()
    }
    
    override public func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        self.updateBottomInset()
    }
    
    /// Keep the input pill above Telegram's custom tab bar.
    private func updateBottomInset() {
        guard let window = self.displayNode.view.window else {
            return
        }
        let extraBottom = max(0.0, self.lastBottomInset - window.safeAreaInsets.bottom)
        self.embeddedNavigation.additionalSafeAreaInsets = UIEdgeInsets(top: 0.0, left: 0.0, bottom: extraBottom, right: 0.0)
    }
}
