import Foundation
import UIKit
@preconcurrency import WebKit

/// EblanGramm v9: Smooth in-app floating video window (YouTube + Browser) with an anti-lag
/// draggable floating icon and Grok command integration.
public final class EblanFloatingVideoManager: NSObject {
    public enum Mode: Int {
        case youtube = 0
        case browser = 1
    }

    public static let shared = EblanFloatingVideoManager()
    public static let enabledKey = "eblan_floating_video_enabled"
    public static let changedNotification = Notification.Name("EblanFloatingVideoChanged")

    private static let youtubeHomeUrl = "https://m.youtube.com"
    private static let browserHomeUrl = "https://www.google.com"

    private var iconView: EblanFloatingVideoIconView?
    private var panelView: EblanFloatingVideoPanelView?
    private var currentMode: Mode = .youtube
    private var lastYouTubeUrl: String = EblanFloatingVideoManager.youtubeHomeUrl
    private var lastBrowserUrl: String = EblanFloatingVideoManager.browserHomeUrl

    private override init() {
        super.init()
        NotificationCenter.default.addObserver(self, selector: #selector(self.appDidBecomeActive), name: UIApplication.didBecomeActiveNotification, object: nil)
    }

    public static var isEnabled: Bool {
        get {
            return UserDefaults.standard.bool(forKey: enabledKey)
        }
        set {
            UserDefaults.standard.set(newValue, forKey: enabledKey)
            DispatchQueue.main.async {
                if newValue {
                    EblanFloatingVideoManager.shared.showFloatingIconIfNeeded()
                } else {
                    EblanFloatingVideoManager.shared.tearDownCompletely()
                }
                NotificationCenter.default.post(name: changedNotification, object: nil)
            }
        }
    }

    public func restoreIfEnabled() {
        DispatchQueue.main.async {
            if EblanFloatingVideoManager.isEnabled {
                self.showFloatingIconIfNeeded()
            }
        }
    }

    public func openExpanded(mode: Mode? = nil, urlString: String? = nil) {
        DispatchQueue.main.async {
            if !UserDefaults.standard.bool(forKey: EblanFloatingVideoManager.enabledKey) {
                UserDefaults.standard.set(true, forKey: EblanFloatingVideoManager.enabledKey)
                NotificationCenter.default.post(name: EblanFloatingVideoManager.changedNotification, object: nil)
            }
            guard let window = self.activeMainWindow() else {
                return
            }
            self.ensureIcon(in: window)
            self.iconView?.isHidden = true

            let panel = self.ensurePanel(in: window)
            panel.isHidden = false
            window.bringSubviewToFront(panel)

            let targetMode = mode ?? self.currentMode
            self.currentMode = targetMode
            panel.setMode(targetMode)

            if let urlString = urlString, !urlString.isEmpty {
                self.rememberUrl(urlString, for: targetMode)
                panel.load(urlString: urlString)
            } else if !panel.hasLoadedContent {
                let fallback = targetMode == .youtube ? self.lastYouTubeUrl : self.lastBrowserUrl
                panel.load(urlString: fallback)
            }
        }
    }

    public func openYouTube(queryOrUrl: String) {
        let trimmed = queryOrUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        let target: String
        if trimmed.isEmpty {
            target = EblanFloatingVideoManager.youtubeHomeUrl
        } else if trimmed.lowercased().hasPrefix("http://") || trimmed.lowercased().hasPrefix("https://") {
            target = trimmed
        } else {
            let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? trimmed
            target = "https://m.youtube.com/results?search_query=\(encoded)"
        }
        self.openExpanded(mode: .youtube, urlString: target)
    }

    public func openBrowser(queryOrUrl: String) {
        let trimmed = queryOrUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        let target = EblanFloatingVideoManager.resolveBrowserUrl(trimmed)
        self.openExpanded(mode: .browser, urlString: target)
    }

    /// Parses and strips [EBLAN_YOUTUBE: ...] or [EBLAN_BROWSER: ...] command tags from Grok replies.
    public func processGrokReply(_ rawReply: String) -> (cleanedText: String, triggered: Bool) {
        let pattern = #"\[(EBLAN_YOUTUBE|EBLAN_BROWSER)\s*:\s*([^\]]+)\]"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return (rawReply, false)
        }
        let nsRange = NSRange(rawReply.startIndex..<rawReply.endIndex, in: rawReply)
        let matches = regex.matches(in: rawReply, options: [], range: nsRange)
        guard !matches.isEmpty else {
            return (rawReply, false)
        }

        var triggeredAction: (Mode, String)?
        for match in matches {
            if match.numberOfRanges >= 3,
               let kindRange = Range(match.range(at: 1), in: rawReply),
               let payloadRange = Range(match.range(at: 2), in: rawReply) {
                let kind = rawReply[kindRange].uppercased()
                let payload = String(rawReply[payloadRange]).trimmingCharacters(in: .whitespacesAndNewlines)
                if !payload.isEmpty {
                    triggeredAction = (kind == "EBLAN_YOUTUBE" ? .youtube : .browser, payload)
                }
            }
        }

        let stripped = regex.stringByReplacingMatches(in: rawReply, options: [], range: nsRange, withTemplate: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        if let action = triggeredAction {
            DispatchQueue.main.async {
                switch action.0 {
                case .youtube:
                    self.openYouTube(queryOrUrl: action.1)
                case .browser:
                    self.openBrowser(queryOrUrl: action.1)
                }
            }
            let displayText = stripped.isEmpty ? (action.0 == .youtube ? "Открываю YouTube…" : "Открываю в браузере…") : stripped
            return (displayText, true)
        }
        return (stripped.isEmpty ? rawReply : stripped, false)
    }

    /// Lightweight fallback if the user explicitly asked to open YouTube or Browser and Grok omitted the tag.
    @discardableResult
    public func handleDirectUserCommandIfNeeded(userText: String) -> Bool {
        let trimmed = userText.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = trimmed.lowercased()

        let youtubePrefixes = [
            "включи на ютубе ",
            "включи в ютубе ",
            "открой на ютубе ",
            "открой в ютубе ",
            "найди на ютубе ",
            "найди в ютубе ",
            "покажи на ютубе ",
            "включи на youtube ",
            "открой на youtube ",
            "найди на youtube ",
            "play on youtube ",
            "open on youtube ",
            "search youtube "
        ]
        for prefix in youtubePrefixes {
            if lower.hasPrefix(prefix) {
                let query = String(trimmed.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
                if !query.isEmpty {
                    self.openYouTube(queryOrUrl: query)
                    return true
                }
            }
        }

        let browserPrefixes = [
            "открой в браузере ",
            "найди в браузере ",
            "погугли ",
            "открой сайт ",
            "open in browser ",
            "search in browser "
        ]
        for prefix in browserPrefixes {
            if lower.hasPrefix(prefix) {
                let query = String(trimmed.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
                if !query.isEmpty {
                    self.openBrowser(queryOrUrl: query)
                    return true
                }
            }
        }
        return false
    }

    public func showFloatingIconIfNeeded() {
        guard EblanFloatingVideoManager.isEnabled, let window = self.activeMainWindow() else {
            return
        }
        self.ensureIcon(in: window)
        if let panel = self.panelView, !panel.isHidden {
            window.bringSubviewToFront(panel)
        } else if let icon = self.iconView {
            icon.isHidden = false
            window.bringSubviewToFront(icon)
        }
    }

    public func minimizePanel() {
        guard let window = self.activeMainWindow() else {
            return
        }
        self.panelView?.endEditing(true)
        self.panelView?.isHidden = true
        self.ensureIcon(in: window)
        if let icon = self.iconView {
            icon.isHidden = false
            window.bringSubviewToFront(icon)
        }
    }

    public func closePanelAndUnload() {
        self.panelView?.unloadAndTeardown()
        self.panelView?.removeFromSuperview()
        self.panelView = nil

        if EblanFloatingVideoManager.isEnabled, let window = self.activeMainWindow() {
            self.ensureIcon(in: window)
            if let icon = self.iconView {
                icon.isHidden = false
                window.bringSubviewToFront(icon)
            }
        }
    }

    public func tearDownCompletely() {
        self.panelView?.unloadAndTeardown()
        self.panelView?.removeFromSuperview()
        self.panelView = nil

        self.iconView?.removeFromSuperview()
        self.iconView = nil
    }

    @objc private func appDidBecomeActive() {
        if EblanFloatingVideoManager.isEnabled {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                self?.showFloatingIconIfNeeded()
            }
        }
    }

    fileprivate func switchMode(to mode: Mode) {
        self.currentMode = mode
        guard let panel = self.panelView else {
            return
        }
        panel.setMode(mode)
        let target = mode == .youtube ? self.lastYouTubeUrl : self.lastBrowserUrl
        panel.load(urlString: target)
    }

    fileprivate func rememberUrl(_ urlString: String, for mode: Mode) {
        if mode == .youtube {
            self.lastYouTubeUrl = urlString
        } else {
            self.lastBrowserUrl = urlString
        }
    }

    fileprivate static func resolveBrowserUrl(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return EblanFloatingVideoManager.browserHomeUrl
        }
        let lower = trimmed.lowercased()
        if lower.hasPrefix("http://") || lower.hasPrefix("https://") {
            return trimmed
        }
        if !trimmed.contains(" ") && trimmed.contains(".") {
            return "https://\(trimmed)"
        }
        let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? trimmed
        return "https://www.google.com/search?q=\(encoded)"
    }

    private func activeMainWindow() -> UIWindow? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let normalWindows = scenes.flatMap { $0.windows }.filter { !$0.isHidden && $0.windowLevel == .normal }
        return normalWindows.first(where: { $0.isKeyWindow }) ?? normalWindows.first
    }

    private func ensureIcon(in window: UIWindow) {
        if let existing = self.iconView {
            if existing.superview !== window {
                existing.removeFromSuperview()
                window.addSubview(existing)
                existing.clampToSafeArea()
            }
            return
        }
        let safe = window.safeAreaInsets
        let size: CGFloat = 52.0
        let startFrame = CGRect(
            x: window.bounds.width - size - 12.0,
            y: max(safe.top + 84.0, window.bounds.height * 0.34),
            width: size,
            height: size
        )
        let icon = EblanFloatingVideoIconView(frame: startFrame)
        icon.onTap = { [weak self] in
            self?.openExpanded()
        }
        window.addSubview(icon)
        self.iconView = icon
    }

    private func ensurePanel(in window: UIWindow) -> EblanFloatingVideoPanelView {
        if let existing = self.panelView {
            if existing.superview !== window {
                existing.removeFromSuperview()
                window.addSubview(existing)
                existing.clampToSafeArea()
            }
            return existing
        }
        let panel = EblanFloatingVideoPanelView(in: window)
        panel.onModeSelected = { [weak self] mode in
            self?.switchMode(to: mode)
        }
        panel.onUrlChanged = { [weak self] urlString, mode in
            self?.rememberUrl(urlString, for: mode)
        }
        panel.onMinimize = { [weak self] in
            self?.minimizePanel()
        }
        panel.onClose = { [weak self] in
            self?.closePanelAndUnload()
        }
        window.addSubview(panel)
        self.panelView = panel
        return panel
    }
}

// MARK: - Anti-lag Floating Icon (no live blur, precomputed shadowPath, direct center pan)

private final class EblanFloatingVideoIconView: UIView {
    var onTap: (() -> Void)?

    private let iconImageView = UIImageView()
    private var lastShadowBounds: CGRect = .zero

    override init(frame: CGRect) {
        super.init(frame: frame)
        self.translatesAutoresizingMaskIntoConstraints = true
        self.backgroundColor = UIColor(white: 0.12, alpha: 0.94)
        self.layer.cornerRadius = 26.0
        self.layer.borderWidth = 1.0
        self.layer.borderColor = UIColor.white.withAlphaComponent(0.18).cgColor
        self.layer.shadowColor = UIColor.black.cgColor
        self.layer.shadowOpacity = 0.38
        self.layer.shadowRadius = 8.0
        self.layer.shadowOffset = CGSize(width: 0.0, height: 4.0)

        let config = UIImage.SymbolConfiguration(pointSize: 20.0, weight: .semibold)
        self.iconImageView.image = UIImage(systemName: "play.tv.fill", withConfiguration: config)
        self.iconImageView.tintColor = UIColor(red: 1.0, green: 0.27, blue: 0.27, alpha: 1.0)
        self.iconImageView.contentMode = .scaleAspectFit
        self.iconImageView.isUserInteractionEnabled = false
        self.addSubview(self.iconImageView)

        let tap = UITapGestureRecognizer(target: self, action: #selector(self.handleTap))
        self.addGestureRecognizer(tap)

        let pan = UIPanGestureRecognizer(target: self, action: #selector(self.handlePan(_:)))
        pan.maximumNumberOfTouches = 1
        self.addGestureRecognizer(pan)
    }

    required init?(coder: NSCoder) {
        return nil
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        self.iconImageView.frame = self.bounds.insetBy(dx: 12.0, dy: 12.0)
        if self.bounds != self.lastShadowBounds {
            self.lastShadowBounds = self.bounds
            self.layer.shadowPath = UIBezierPath(roundedRect: self.bounds, cornerRadius: self.layer.cornerRadius).cgPath
        }
    }

    func clampToSafeArea() {
        guard let parent = self.superview else { return }
        let safe = parent.safeAreaInsets
        let halfW = self.bounds.width * 0.5
        let halfH = self.bounds.height * 0.5
        let minX = safe.left + halfW + 8.0
        let maxX = max(minX, parent.bounds.width - safe.right - halfW - 8.0)
        let minY = safe.top + halfH + 8.0
        let maxY = max(minY, parent.bounds.height - safe.bottom - halfH - 8.0)
        self.center = CGPoint(
            x: min(max(self.center.x, minX), maxX),
            y: min(max(self.center.y, minY), maxY)
        )
    }

    @objc private func handleTap() {
        self.onTap?()
    }

    @objc private func handlePan(_ gesture: UIPanGestureRecognizer) {
        guard let parent = self.superview else { return }
        let translation = gesture.translation(in: parent)
        gesture.setTranslation(.zero, in: parent)

        let safe = parent.safeAreaInsets
        let halfW = self.bounds.width * 0.5
        let halfH = self.bounds.height * 0.5
        let minX = safe.left + halfW + 8.0
        let maxX = max(minX, parent.bounds.width - safe.right - halfW - 8.0)
        let minY = safe.top + halfH + 8.0
        let maxY = max(minY, parent.bounds.height - safe.bottom - halfH - 8.0)

        switch gesture.state {
        case .changed:
            // Direct center mutation without Auto Layout for 60/120fps smoothness.
            self.center = CGPoint(
                x: min(max(self.center.x + translation.x, minX), maxX),
                y: min(max(self.center.y + translation.y, minY), maxY)
            )
        case .ended, .cancelled:
            let snapX = (self.center.x < parent.bounds.width * 0.5) ? minX : maxX
            let targetY = min(max(self.center.y, minY), maxY)
            UIView.animate(
                withDuration: 0.28,
                delay: 0.0,
                usingSpringWithDamping: 0.82,
                initialSpringVelocity: 0.3,
                options: [.allowUserInteraction, .beginFromCurrentState],
                animations: {
                    self.center = CGPoint(x: snapX, y: targetY)
                },
                completion: nil
            )
        default:
            break
        }
    }
}

// MARK: - Floating Video & Browser Panel

private final class EblanFloatingVideoPanelView: UIView, WKNavigationDelegate, UITextFieldDelegate {
    private enum SizePreset: Int {
        case compact = 0
        case medium = 1
        case large = 2

        func next() -> SizePreset {
            return SizePreset(rawValue: (self.rawValue + 1) % 3) ?? .compact
        }
    }

    var onModeSelected: ((EblanFloatingVideoManager.Mode) -> Void)?
    var onUrlChanged: ((String, EblanFloatingVideoManager.Mode) -> Void)?
    var onMinimize: (() -> Void)?
    var onClose: (() -> Void)?

    private(set) var hasLoadedContent: Bool = false

    private let headerView = UIView()
    private let modeControl = UISegmentedControl(items: ["YouTube", "Браузер"])
    private let backButton = UIButton(type: .system)
    private let reloadButton = UIButton(type: .system)
    private let sizeButton = UIButton(type: .system)
    private let externalButton = UIButton(type: .system)
    private let minimizeButton = UIButton(type: .system)
    private let closeButton = UIButton(type: .system)

    private let addressBarContainer = UIView()
    private let addressField = UITextField()
    private let webContainer = UIView()
    private var webView: WKWebView?

    private var mode: EblanFloatingVideoManager.Mode = .youtube
    private var sizePreset: SizePreset = .compact
    private var lastShadowBounds: CGRect = .zero

    init(in window: UIWindow) {
        let initialFrame = EblanFloatingVideoPanelView.frame(for: .compact, in: window)
        super.init(frame: initialFrame)
        self.translatesAutoresizingMaskIntoConstraints = true
        self.backgroundColor = UIColor(white: 0.10, alpha: 0.97)
        self.layer.cornerRadius = 16.0
        self.layer.borderWidth = 1.0
        self.layer.borderColor = UIColor.white.withAlphaComponent(0.14).cgColor
        self.layer.shadowColor = UIColor.black.cgColor
        self.layer.shadowOpacity = 0.45
        self.layer.shadowRadius = 14.0
        self.layer.shadowOffset = CGSize(width: 0.0, height: 6.0)

        self.headerView.backgroundColor = UIColor(white: 0.14, alpha: 1.0)
        self.headerView.layer.cornerRadius = 16.0
        self.headerView.layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
        self.addSubview(self.headerView)

        self.modeControl.selectedSegmentIndex = 0
        self.modeControl.overrideUserInterfaceStyle = .dark
        self.modeControl.setTitleTextAttributes([.font: UIFont.systemFont(ofSize: 12.0, weight: .semibold)], for: .normal)
        self.modeControl.addTarget(self, action: #selector(self.modeChanged), for: .valueChanged)
        self.headerView.addSubview(self.modeControl)

        self.configureHeaderButton(self.backButton, symbol: "chevron.left", action: #selector(self.backPressed))
        self.configureHeaderButton(self.reloadButton, symbol: "arrow.clockwise", action: #selector(self.reloadPressed))
        self.configureHeaderButton(self.sizeButton, symbol: "arrow.up.left.and.arrow.down.right", action: #selector(self.sizePressed))
        self.configureHeaderButton(self.externalButton, symbol: "arrow.up.forward.app", action: #selector(self.openExternalPressed))
        self.configureHeaderButton(self.minimizeButton, symbol: "minus", action: #selector(self.minimizePressed))
        self.configureHeaderButton(self.closeButton, symbol: "xmark", action: #selector(self.closePressed))

        self.addressBarContainer.backgroundColor = UIColor(white: 0.13, alpha: 1.0)
        self.addressBarContainer.isHidden = true
        self.addSubview(self.addressBarContainer)

        self.addressField.backgroundColor = UIColor(white: 0.20, alpha: 1.0)
        self.addressField.textColor = .white
        self.addressField.font = UIFont.systemFont(ofSize: 13.0)
        self.addressField.layer.cornerRadius = 8.0
        self.addressField.leftView = UIView(frame: CGRect(x: 0.0, y: 0.0, width: 8.0, height: 1.0))
        self.addressField.leftViewMode = .always
        self.addressField.clearButtonMode = .whileEditing
        self.addressField.autocapitalizationType = .none
        self.addressField.autocorrectionType = .no
        self.addressField.keyboardType = .webSearch
        self.addressField.returnKeyType = .go
        self.addressField.overrideUserInterfaceStyle = .dark
        self.addressField.attributedPlaceholder = NSAttributedString(
            string: "URL или поиск в Google",
            attributes: [.foregroundColor: UIColor(white: 0.65, alpha: 1.0)]
        )
        self.addressField.delegate = self
        self.addressBarContainer.addSubview(self.addressField)

        self.webContainer.backgroundColor = .black
        self.webContainer.clipsToBounds = true
        self.webContainer.layer.cornerRadius = 16.0
        self.webContainer.layer.maskedCorners = [.layerMinXMaxYCorner, .layerMaxXMaxYCorner]
        self.addSubview(self.webContainer)

        let dragPan = UIPanGestureRecognizer(target: self, action: #selector(self.handleDrag(_:)))
        dragPan.maximumNumberOfTouches = 1
        self.headerView.addGestureRecognizer(dragPan)
    }

    required init?(coder: NSCoder) {
        return nil
    }

    private func configureHeaderButton(_ button: UIButton, symbol: String, action: Selector) {
        let config = UIImage.SymbolConfiguration(pointSize: 13.0, weight: .semibold)
        button.setImage(UIImage(systemName: symbol, withConfiguration: config), for: .normal)
        button.tintColor = UIColor(white: 0.92, alpha: 1.0)
        button.addTarget(self, action: action, for: .touchUpInside)
        self.headerView.addSubview(button)
    }

    private static func frame(for preset: SizePreset, in window: UIWindow) -> CGRect {
        let safe = window.safeAreaInsets
        let availW = window.bounds.width - safe.left - safe.right
        let availH = window.bounds.height - safe.top - safe.bottom
        let width: CGFloat
        let height: CGFloat
        switch preset {
        case .compact:
            width = min(availW - 16.0, 420.0)
            height = min(286.0, availH * 0.45)
        case .medium:
            width = min(availW - 12.0, 480.0)
            height = min(430.0, availH * 0.62)
        case .large:
            width = availW - 10.0
            height = max(360.0, availH * 0.78)
        }
        let x = safe.left + (availW - width) * 0.5
        let y = safe.top + 12.0
        return CGRect(x: x, y: y, width: width, height: height)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let w = self.bounds.width
        let h = self.bounds.height
        let headerH: CGFloat = 42.0
        self.headerView.frame = CGRect(x: 0.0, y: 0.0, width: w, height: headerH)

        let btnW: CGFloat = 28.0
        let btnSpacing: CGFloat = 2.0
        let rightPad: CGFloat = 6.0
        let buttons = [self.backButton, self.reloadButton, self.sizeButton, self.externalButton, self.minimizeButton, self.closeButton]
        let buttonsTotalW = CGFloat(buttons.count) * btnW + CGFloat(buttons.count - 1) * btnSpacing
        let segX: CGFloat = 8.0
        let segW = max(116.0, min(158.0, w - segX - buttonsTotalW - rightPad - 8.0))
        self.modeControl.frame = CGRect(x: segX, y: 7.0, width: segW, height: 28.0)

        var bx = w - rightPad - buttonsTotalW
        for btn in buttons {
            btn.frame = CGRect(x: bx, y: 5.0, width: btnW, height: 32.0)
            bx += btnW + btnSpacing
        }

        let showAddressBar = (self.mode == .browser)
        self.addressBarContainer.isHidden = !showAddressBar
        let addrH: CGFloat = showAddressBar ? 40.0 : 0.0
        if showAddressBar {
            self.addressBarContainer.frame = CGRect(x: 0.0, y: headerH, width: w, height: addrH)
            self.addressField.frame = CGRect(x: 8.0, y: 5.0, width: w - 16.0, height: 30.0)
        }

        let webY = headerH + addrH
        self.webContainer.frame = CGRect(x: 0.0, y: webY, width: w, height: max(0.0, h - webY))
        self.webView?.frame = self.webContainer.bounds

        if self.bounds != self.lastShadowBounds {
            self.lastShadowBounds = self.bounds
            self.layer.shadowPath = UIBezierPath(roundedRect: self.bounds, cornerRadius: self.layer.cornerRadius).cgPath
        }
    }

    func setMode(_ mode: EblanFloatingVideoManager.Mode) {
        self.mode = mode
        self.modeControl.selectedSegmentIndex = mode.rawValue
        self.setNeedsLayout()
        self.layoutIfNeeded()
    }

    private func ensureWebView() -> WKWebView {
        if let existing = self.webView {
            return existing
        }
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.allowsPictureInPictureMediaPlayback = true
        config.websiteDataStore = .default()

        let wv = WKWebView(frame: self.webContainer.bounds, configuration: config)
        wv.translatesAutoresizingMaskIntoConstraints = true
        wv.backgroundColor = .black
        wv.isOpaque = true
        wv.scrollView.backgroundColor = .black
        wv.allowsBackForwardNavigationGestures = true
        wv.navigationDelegate = self
        self.webContainer.addSubview(wv)
        self.webView = wv
        return wv
    }

    func load(urlString: String) {
        guard let url = URL(string: urlString) else {
            return
        }
        let wv = self.ensureWebView()
        self.hasLoadedContent = true
        self.addressField.text = urlString
        wv.load(URLRequest(url: url))
    }

    func unloadAndTeardown() {
        self.endEditing(true)
        if let wv = self.webView {
            wv.stopLoading()
            wv.navigationDelegate = nil
            wv.loadHTMLString("", baseURL: nil)
            wv.removeFromSuperview()
        }
        self.webView = nil
        self.hasLoadedContent = false
    }

    func clampToSafeArea() {
        guard let parent = self.superview else { return }
        let safe = parent.safeAreaInsets
        let halfW = self.bounds.width * 0.5
        let halfH = self.bounds.height * 0.5
        let minX = safe.left + halfW + 4.0
        let maxX = max(minX, parent.bounds.width - safe.right - halfW - 4.0)
        let minY = safe.top + halfH + 4.0
        let maxY = max(minY, parent.bounds.height - safe.bottom - halfH - 4.0)
        self.center = CGPoint(
            x: min(max(self.center.x, minX), maxX),
            y: min(max(self.center.y, minY), maxY)
        )
    }

    @objc private func modeChanged() {
        let selected = EblanFloatingVideoManager.Mode(rawValue: self.modeControl.selectedSegmentIndex) ?? .youtube
        self.onModeSelected?(selected)
    }

    @objc private func backPressed() {
        if self.webView?.canGoBack == true {
            self.webView?.goBack()
        }
    }

    @objc private func reloadPressed() {
        self.webView?.reload()
    }

    @objc private func sizePressed() {
        guard let window = self.superview as? UIWindow else { return }
        self.sizePreset = self.sizePreset.next()
        let nextFrame = EblanFloatingVideoPanelView.frame(for: self.sizePreset, in: window)
        UIView.animate(withDuration: 0.22, delay: 0.0, options: [.curveEaseInOut, .allowUserInteraction], animations: {
            self.frame = nextFrame
            self.layoutIfNeeded()
        }, completion: nil)
    }

    @objc private func openExternalPressed() {
        let current = self.webView?.url?.absoluteString ?? (self.mode == .youtube ? "https://m.youtube.com" : "https://www.google.com")
        if self.mode == .youtube {
            let appUrlString = current
                .replacingOccurrences(of: "https://", with: "youtube://")
                .replacingOccurrences(of: "http://", with: "youtube://")
            if let appUrl = URL(string: appUrlString), UIApplication.shared.canOpenURL(appUrl) {
                UIApplication.shared.open(appUrl, options: [:], completionHandler: nil)
                return
            }
        } else {
            let chromeUrlString: String
            if current.lowercased().hasPrefix("https://") {
                chromeUrlString = "googlechromes://" + current.dropFirst("https://".count)
            } else if current.lowercased().hasPrefix("http://") {
                chromeUrlString = "googlechrome://" + current.dropFirst("http://".count)
            } else {
                chromeUrlString = current
            }
            if let chromeScheme = URL(string: "googlechrome://"), UIApplication.shared.canOpenURL(chromeScheme), let chromeUrl = URL(string: chromeUrlString) {
                UIApplication.shared.open(chromeUrl, options: [:], completionHandler: nil)
                return
            }
        }
        if let fallbackUrl = URL(string: current) {
            UIApplication.shared.open(fallbackUrl, options: [:], completionHandler: nil)
        }
    }

    @objc private func minimizePressed() {
        self.onMinimize?()
    }

    @objc private func closePressed() {
        self.onClose?()
    }

    @objc private func handleDrag(_ gesture: UIPanGestureRecognizer) {
        guard let parent = self.superview else { return }
        let translation = gesture.translation(in: parent)
        gesture.setTranslation(.zero, in: parent)

        let safe = parent.safeAreaInsets
        let halfW = self.bounds.width * 0.5
        let halfH = self.bounds.height * 0.5
        let minX = safe.left + halfW + 4.0
        let maxX = max(minX, parent.bounds.width - safe.right - halfW - 4.0)
        let minY = safe.top + halfH + 4.0
        let maxY = max(minY, parent.bounds.height - safe.bottom - halfH - 4.0)

        if gesture.state == .changed {
            self.center = CGPoint(
                x: min(max(self.center.x + translation.x, minX), maxX),
                y: min(max(self.center.y + translation.y, minY), maxY)
            )
        }
    }

    // MARK: WKNavigationDelegate

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        if let urlString = webView.url?.absoluteString {
            if !self.addressField.isFirstResponder {
                self.addressField.text = urlString
            }
            self.onUrlChanged?(urlString, self.mode)
        }
    }

    // MARK: UITextFieldDelegate

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        textField.resignFirstResponder()
        let raw = textField.text ?? ""
        let resolved = EblanFloatingVideoManager.resolveBrowserUrl(raw)
        self.onUrlChanged?(resolved, .browser)
        self.load(urlString: resolved)
        return true
    }
}
