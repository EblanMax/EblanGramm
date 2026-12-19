import Foundation
import UIKit
@preconcurrency import WebKit

/// EblanGramm v11: Smooth in-app floating video window (YouTube + Browser) hosted in a dedicated
/// passthrough UIWindow so touches never conflict with Telegram's NativeWindow.hitTest.
/// Supports dragging, corner drag-resize + size presets, minimize to floating pill, close/unload,
/// hide/show chrome («скрыть интерфейс»), and Grok command integration.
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

    private var overlayWindow: EblanFloatingOverlayWindow?
    private var overlayRootController: EblanFloatingOverlayRootViewController?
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
            guard let container = self.ensureOverlayContainer() else {
                return
            }
            self.ensureIcon(in: container)
            self.iconView?.isHidden = true

            let panel = self.ensurePanel(in: container)
            panel.isHidden = false
            container.bringSubviewToFront(panel)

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
        guard EblanFloatingVideoManager.isEnabled, let container = self.ensureOverlayContainer() else {
            return
        }
        self.ensureIcon(in: container)
        if let panel = self.panelView, !panel.isHidden {
            container.bringSubviewToFront(panel)
        } else if let icon = self.iconView {
            icon.isHidden = false
            container.bringSubviewToFront(icon)
        }
    }

    public func minimizePanel() {
        self.releaseKeyWindowToMain()
        self.panelView?.isHidden = true
        guard let container = self.ensureOverlayContainer() else {
            return
        }
        self.ensureIcon(in: container)
        if let icon = self.iconView {
            icon.isHidden = false
            container.bringSubviewToFront(icon)
        }
    }

    public func closePanelAndUnload() {
        self.releaseKeyWindowToMain()
        self.panelView?.unloadAndTeardown()
        self.panelView?.removeFromSuperview()
        self.panelView = nil

        if EblanFloatingVideoManager.isEnabled, let container = self.ensureOverlayContainer() {
            self.ensureIcon(in: container)
            if let icon = self.iconView {
                icon.isHidden = false
                container.bringSubviewToFront(icon)
            }
        } else {
            self.tearDownOverlayWindow()
        }
    }

    public func tearDownCompletely() {
        self.releaseKeyWindowToMain()
        self.panelView?.unloadAndTeardown()
        self.panelView?.removeFromSuperview()
        self.panelView = nil

        self.iconView?.removeFromSuperview()
        self.iconView = nil

        self.tearDownOverlayWindow()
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

    private func activeWindowScene() -> UIWindowScene? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.first(where: { $0.activationState == .foregroundActive })
            ?? scenes.first(where: { $0.activationState == .foregroundInactive })
            ?? scenes.first
    }

    private func activeMainWindow() -> UIWindow? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let normalWindows = scenes.flatMap { $0.windows }.filter {
            $0 !== self.overlayWindow && !$0.isHidden && $0.windowLevel == .normal
        }
        return normalWindows.first(where: { $0.isKeyWindow }) ?? normalWindows.first
    }

    private func makeOverlayKeyWindow() {
        if let overlay = self.overlayWindow, !overlay.isKeyWindow {
            overlay.makeKey()
        }
    }

    private func releaseKeyWindowToMain() {
        self.overlayWindow?.endEditing(true)
        if self.overlayWindow?.isKeyWindow == true {
            self.activeMainWindow()?.makeKey()
        }
    }

    private func tearDownOverlayWindow() {
        self.overlayWindow?.isHidden = true
        self.overlayWindow?.rootViewController = nil
        self.overlayWindow = nil
        self.overlayRootController = nil
    }

    private func ensureOverlayContainer() -> UIView? {
        guard let scene = self.activeWindowScene() else {
            return nil
        }
        if let existing = self.overlayWindow, existing.windowScene === scene, let rootView = self.overlayRootController?.view {
            if existing.isHidden {
                existing.isHidden = false
            }
            return rootView
        }

        // Scene changed or first creation.
        self.iconView?.removeFromSuperview()
        self.panelView?.removeFromSuperview()
        self.tearDownOverlayWindow()

        let window = EblanFloatingOverlayWindow(windowScene: scene)
        window.onTouchOutsideWhileKey = { [weak self] in
            self?.releaseKeyWindowToMain()
        }
        window.shouldBecomeKeyForTouchView = { [weak self] view in
            guard let panel = self?.panelView, !panel.isHidden, let view = view else {
                return false
            }
            return panel.needsKeyWindow(for: view)
        }

        let rootVC = EblanFloatingOverlayRootViewController()
        rootVC.onLayout = { [weak self] in
            self?.iconView?.clampToSafeArea()
            self?.panelView?.clampToSafeArea()
        }
        window.rootViewController = rootVC
        rootVC.view.frame = window.bounds
        rootVC.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        window.isHidden = false

        self.overlayWindow = window
        self.overlayRootController = rootVC

        guard let rootView = rootVC.view else {
            return nil
        }
        if let icon = self.iconView {
            rootView.addSubview(icon)
            icon.clampToSafeArea()
        }
        if let panel = self.panelView {
            rootView.addSubview(panel)
            panel.clampToSafeArea()
        }
        return rootView
    }

    private func ensureIcon(in container: UIView) {
        if let existing = self.iconView {
            if existing.superview !== container {
                existing.removeFromSuperview()
                container.addSubview(existing)
                existing.clampToSafeArea()
            }
            return
        }
        let safe = container.safeAreaInsets
        let size: CGFloat = 52.0
        let startFrame = CGRect(
            x: max(safe.left + 12.0, container.bounds.width - safe.right - size - 12.0),
            y: max(safe.top + 84.0, container.bounds.height * 0.34),
            width: size,
            height: size
        )
        let icon = EblanFloatingVideoIconView(frame: startFrame)
        icon.onTap = { [weak self] in
            self?.openExpanded()
        }
        container.addSubview(icon)
        self.iconView = icon
    }

    private func ensurePanel(in container: UIView) -> EblanFloatingVideoPanelView {
        if let existing = self.panelView {
            if existing.superview !== container {
                existing.removeFromSuperview()
                container.addSubview(existing)
                existing.clampToSafeArea()
            }
            return existing
        }
        let panel = EblanFloatingVideoPanelView(in: container)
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
        panel.onRequestKeyWindow = { [weak self] in
            self?.makeOverlayKeyWindow()
        }
        panel.onReleaseKeyWindow = { [weak self] in
            self?.releaseKeyWindowToMain()
        }
        container.addSubview(panel)
        self.panelView = panel
        return panel
    }
}

// MARK: - Dedicated Passthrough Overlay Window

private final class EblanFloatingOverlayWindow: UIWindow {
    var onTouchOutsideWhileKey: (() -> Void)?
    var shouldBecomeKeyForTouchView: ((UIView?) -> Bool)?

    override init(windowScene: UIWindowScene) {
        super.init(windowScene: windowScene)
        self.backgroundColor = .clear
        self.isOpaque = false
        self.windowLevel = UIWindow.Level(rawValue: UIWindow.Level.normal.rawValue + 50.0)
    }

    required init?(coder: NSCoder) {
        return nil
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard let hit = super.hitTest(point, with: event) else {
            if event?.type == .touches, self.isKeyWindow {
                DispatchQueue.main.async { [weak self] in
                    self?.onTouchOutsideWhileKey?()
                }
            }
            return nil
        }
        if hit === self || hit === self.rootViewController?.view {
            if event?.type == .touches, self.isKeyWindow {
                DispatchQueue.main.async { [weak self] in
                    self?.onTouchOutsideWhileKey?()
                }
            }
            return nil
        }
        return hit
    }

    override func sendEvent(_ event: UIEvent) {
        if event.type == .touches, !self.isKeyWindow, let touches = event.allTouches {
            for touch in touches where touch.phase == .began {
                if self.shouldBecomeKeyForTouchView?(touch.view) == true {
                    self.makeKey()
                    break
                }
            }
        }
        super.sendEvent(event)
    }
}

private final class EblanFloatingOverlayRootViewController: UIViewController {
    var onLayout: (() -> Void)?

    override func viewDidLoad() {
        super.viewDidLoad()
        self.view.backgroundColor = .clear
        self.view.isOpaque = false
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        self.onLayout?()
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

        let pan = UIPanGestureRecognizer(target: self, action: #selector(self.handlePan(_:)))
        pan.maximumNumberOfTouches = 1
        self.addGestureRecognizer(pan)

        let tap = UITapGestureRecognizer(target: self, action: #selector(self.handleTap))
        tap.require(toFail: pan)
        self.addGestureRecognizer(tap)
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

private final class EblanFloatingVideoPanelView: UIView, WKNavigationDelegate, UITextFieldDelegate, UIGestureRecognizerDelegate {
    private enum SizePreset: Int {
        case mini = 0
        case medium = 1
        case large = 2

        func next() -> SizePreset {
            return SizePreset(rawValue: (self.rawValue + 1) % 3) ?? .mini
        }
    }

    private static let minWidth: CGFloat = 180.0
    private static let minHeight: CGFloat = 120.0

    var onModeSelected: ((EblanFloatingVideoManager.Mode) -> Void)?
    var onUrlChanged: ((String, EblanFloatingVideoManager.Mode) -> Void)?
    var onMinimize: (() -> Void)?
    var onClose: (() -> Void)?
    var onRequestKeyWindow: (() -> Void)?
    var onReleaseKeyWindow: (() -> Void)?

    private(set) var hasLoadedContent: Bool = false

    private let headerView = UIView()
    private let dragHandleBar = UIView()
    private let modeControl = UISegmentedControl(items: ["YouTube", "Браузер"])
    private let backButton = UIButton(type: .system)
    private let reloadButton = UIButton(type: .system)
    private let externalButton = UIButton(type: .system)
    private let hideUIButton = UIButton(type: .system)
    private let sizeButton = UIButton(type: .system)
    private let minimizeButton = UIButton(type: .system)
    private let closeButton = UIButton(type: .system)

    private let addressBarContainer = UIView()
    private let addressField = UITextField()
    private let goButton = UIButton(type: .system)
    private let webContainer = UIView()
    private var webView: WKWebView?

    private let hiddenUIControlPill = UIView()
    private let hiddenMoveIcon = UIImageView()
    private let hiddenEyeIcon = UIImageView()

    private let resizeHandleView = UIView()
    private let resizeBadgeView = UIView()
    private let resizeIconView = UIImageView()

    private var headerDragPan: UIPanGestureRecognizer?

    private var mode: EblanFloatingVideoManager.Mode = .youtube
    private var sizePreset: SizePreset = .medium
    private var isInterfaceHidden: Bool = false
    private var isUsingCompactSegmentTitles: Bool = false
    private var lastShadowBounds: CGRect = .zero

    init(in container: UIView) {
        let initialFrame = EblanFloatingVideoPanelView.frame(for: .medium, in: container)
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
        self.headerView.clipsToBounds = true
        self.headerView.layer.cornerRadius = 16.0
        self.headerView.layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
        self.addSubview(self.headerView)

        self.dragHandleBar.backgroundColor = UIColor.white.withAlphaComponent(0.32)
        self.dragHandleBar.layer.cornerRadius = 2.0
        self.dragHandleBar.isUserInteractionEnabled = false
        self.headerView.addSubview(self.dragHandleBar)

        self.modeControl.selectedSegmentIndex = 0
        self.modeControl.overrideUserInterfaceStyle = .dark
        self.modeControl.setTitleTextAttributes([.font: UIFont.systemFont(ofSize: 11.5, weight: .semibold)], for: .normal)
        self.modeControl.addTarget(self, action: #selector(self.modeChanged), for: .valueChanged)
        self.headerView.addSubview(self.modeControl)

        self.configureHeaderButton(self.hideUIButton, symbol: "eye.slash", action: #selector(self.toggleInterfacePressed))
        self.configureHeaderButton(self.sizeButton, symbol: "arrow.up.left.and.arrow.down.right", action: #selector(self.sizePressed))
        self.configureHeaderButton(self.minimizeButton, symbol: "minus", action: #selector(self.minimizePressed))
        self.configureHeaderButton(self.closeButton, symbol: "xmark", action: #selector(self.closePressed))

        self.configureHeaderButton(self.backButton, symbol: "chevron.left", action: #selector(self.backPressed))
        self.configureHeaderButton(self.reloadButton, symbol: "arrow.clockwise", action: #selector(self.reloadPressed))
        self.configureHeaderButton(self.externalButton, symbol: "arrow.up.forward.app", action: #selector(self.openExternalPressed))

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

        let goConfig = UIImage.SymbolConfiguration(pointSize: 16.0, weight: .semibold)
        self.goButton.setImage(UIImage(systemName: "arrow.right.circle.fill", withConfiguration: goConfig), for: .normal)
        self.goButton.tintColor = UIColor(red: 0.28, green: 0.65, blue: 1.0, alpha: 1.0)
        self.goButton.addTarget(self, action: #selector(self.goPressed), for: .touchUpInside)
        self.addressBarContainer.addSubview(self.goButton)

        self.webContainer.backgroundColor = .black
        self.webContainer.clipsToBounds = true
        self.webContainer.layer.cornerRadius = 16.0
        self.webContainer.layer.maskedCorners = [.layerMinXMaxYCorner, .layerMaxXMaxYCorner]
        self.addSubview(self.webContainer)

        // Subtle floating pill shown only when interface chrome is hidden: tap restores UI, drag moves window.
        self.hiddenUIControlPill.backgroundColor = UIColor(white: 0.08, alpha: 0.66)
        self.hiddenUIControlPill.layer.cornerRadius = 14.0
        self.hiddenUIControlPill.layer.borderWidth = 1.0
        self.hiddenUIControlPill.layer.borderColor = UIColor.white.withAlphaComponent(0.24).cgColor
        self.hiddenUIControlPill.isHidden = true
        self.addSubview(self.hiddenUIControlPill)

        let pillIconConfig = UIImage.SymbolConfiguration(pointSize: 12.0, weight: .semibold)
        self.hiddenMoveIcon.image = UIImage(systemName: "arrow.up.and.down.and.arrow.left.and.arrow.right", withConfiguration: pillIconConfig)
        self.hiddenMoveIcon.tintColor = UIColor.white.withAlphaComponent(0.75)
        self.hiddenMoveIcon.contentMode = .scaleAspectFit
        self.hiddenMoveIcon.isUserInteractionEnabled = false
        self.hiddenUIControlPill.addSubview(self.hiddenMoveIcon)

        self.hiddenEyeIcon.image = UIImage(systemName: "eye", withConfiguration: pillIconConfig)
        self.hiddenEyeIcon.tintColor = .white
        self.hiddenEyeIcon.contentMode = .scaleAspectFit
        self.hiddenEyeIcon.isUserInteractionEnabled = false
        self.hiddenUIControlPill.addSubview(self.hiddenEyeIcon)

        let hiddenDragPan = UIPanGestureRecognizer(target: self, action: #selector(self.handleDrag(_:)))
        hiddenDragPan.maximumNumberOfTouches = 1
        self.hiddenUIControlPill.addGestureRecognizer(hiddenDragPan)

        let hiddenTap = UITapGestureRecognizer(target: self, action: #selector(self.toggleInterfacePressed))
        hiddenTap.require(toFail: hiddenDragPan)
        self.hiddenUIControlPill.addGestureRecognizer(hiddenTap)

        // Dedicated bottom-right corner resize grip.
        self.resizeHandleView.backgroundColor = .clear
        self.addSubview(self.resizeHandleView)

        self.resizeBadgeView.backgroundColor = UIColor(white: 0.12, alpha: 0.82)
        self.resizeBadgeView.layer.cornerRadius = 6.0
        self.resizeBadgeView.layer.borderWidth = 1.0
        self.resizeBadgeView.layer.borderColor = UIColor.white.withAlphaComponent(0.22).cgColor
        self.resizeBadgeView.isUserInteractionEnabled = false
        self.resizeHandleView.addSubview(self.resizeBadgeView)

        let resizeConfig = UIImage.SymbolConfiguration(pointSize: 9.0, weight: .bold)
        self.resizeIconView.image = UIImage(systemName: "arrow.up.left.and.arrow.down.right", withConfiguration: resizeConfig)
        self.resizeIconView.tintColor = UIColor.white.withAlphaComponent(0.85)
        self.resizeIconView.contentMode = .scaleAspectFit
        self.resizeIconView.isUserInteractionEnabled = false
        self.resizeBadgeView.addSubview(self.resizeIconView)

        let resizePan = UIPanGestureRecognizer(target: self, action: #selector(self.handleResize(_:)))
        resizePan.maximumNumberOfTouches = 1
        self.resizeHandleView.addGestureRecognizer(resizePan)

        // Header drag pan — delegate ignores UIControl touches so buttons/segmented control never miss taps.
        let dragPan = UIPanGestureRecognizer(target: self, action: #selector(self.handleDrag(_:)))
        dragPan.maximumNumberOfTouches = 1
        dragPan.cancelsTouchesInView = false
        dragPan.delegate = self
        self.headerView.addGestureRecognizer(dragPan)
        self.headerDragPan = dragPan
    }

    required init?(coder: NSCoder) {
        return nil
    }

    func needsKeyWindow(for view: UIView) -> Bool {
        if view.isDescendant(of: self.addressField) {
            return true
        }
        if view.isDescendant(of: self.webContainer) {
            return true
        }
        return false
    }

    private func configureHeaderButton(_ button: UIButton, symbol: String, action: Selector) {
        let config = UIImage.SymbolConfiguration(pointSize: 13.0, weight: .semibold)
        button.setImage(UIImage(systemName: symbol, withConfiguration: config), for: .normal)
        button.tintColor = UIColor(white: 0.92, alpha: 1.0)
        button.addTarget(self, action: action, for: .touchUpInside)
        self.headerView.addSubview(button)
    }

    private static func size(for preset: SizePreset, in container: UIView) -> CGSize {
        let safe = container.safeAreaInsets
        let availW = max(minWidth, container.bounds.width - safe.left - safe.right)
        let availH = max(minHeight, container.bounds.height - safe.top - safe.bottom)
        switch preset {
        case .mini:
            return CGSize(
                width: min(availW - 20.0, 210.0),
                height: min(148.0, availH * 0.30)
            )
        case .medium:
            return CGSize(
                width: min(availW - 16.0, 360.0),
                height: min(310.0, availH * 0.48)
            )
        case .large:
            return CGSize(
                width: availW - 10.0,
                height: max(340.0, availH * 0.76)
            )
        }
    }

    private static func frame(for preset: SizePreset, in container: UIView) -> CGRect {
        let safe = container.safeAreaInsets
        let availW = container.bounds.width - safe.left - safe.right
        let targetSize = self.size(for: preset, in: container)
        let x = safe.left + (availW - targetSize.width) * 0.5
        let y = safe.top + 12.0
        return CGRect(x: x, y: y, width: targetSize.width, height: targetSize.height)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let w = self.bounds.width
        let h = self.bounds.height

        if self.isInterfaceHidden {
            self.headerView.isHidden = true
            self.addressBarContainer.isHidden = true
            self.webContainer.layer.maskedCorners = [
                .layerMinXMinYCorner, .layerMaxXMinYCorner,
                .layerMinXMaxYCorner, .layerMaxXMaxYCorner
            ]
            self.webContainer.frame = self.bounds
            self.webView?.frame = self.webContainer.bounds

            self.hiddenUIControlPill.isHidden = false
            let pillW: CGFloat = 60.0
            let pillH: CGFloat = 28.0
            self.hiddenUIControlPill.frame = CGRect(x: max(6.0, w - pillW - 8.0), y: 8.0, width: pillW, height: pillH)
            self.hiddenMoveIcon.frame = CGRect(x: 9.0, y: 6.0, width: 16.0, height: 16.0)
            self.hiddenEyeIcon.frame = CGRect(x: 34.0, y: 6.0, width: 18.0, height: 16.0)
            self.bringSubviewToFront(self.hiddenUIControlPill)

            self.resizeHandleView.alpha = 0.45
        } else {
            self.headerView.isHidden = false
            self.hiddenUIControlPill.isHidden = true

            let row1H: CGFloat = 32.0
            let row2H: CGFloat = 34.0
            let headerH: CGFloat = row1H + row2H
            self.headerView.frame = CGRect(x: 0.0, y: 0.0, width: w, height: headerH)

            // Row 1: drag handle bar + 4 window controls (hide UI, size, minimize, close)
            let topButtons = [self.hideUIButton, self.sizeButton, self.minimizeButton, self.closeButton]
            let topBtnW: CGFloat = 28.0
            let topBtnSpacing: CGFloat = 2.0
            let rightPad: CGFloat = 6.0
            let topTotalW = CGFloat(topButtons.count) * topBtnW + CGFloat(topButtons.count - 1) * topBtnSpacing
            var bx = w - rightPad - topTotalW
            for btn in topButtons {
                btn.frame = CGRect(x: bx, y: 2.0, width: topBtnW, height: 28.0)
                bx += topBtnW + topBtnSpacing
            }
            let dragAreaW = max(24.0, w - rightPad - topTotalW - 16.0)
            let barW = min(36.0, max(20.0, dragAreaW - 8.0))
            self.dragHandleBar.frame = CGRect(x: 10.0, y: (row1H - 4.0) * 0.5, width: barW, height: 4.0)

            // Row 2: modeControl + 3 nav controls (back, reload, external)
            let useCompactTitles = w < 245.0
            if useCompactTitles != self.isUsingCompactSegmentTitles {
                self.isUsingCompactSegmentTitles = useCompactTitles
                self.modeControl.setTitle(useCompactTitles ? "YT" : "YouTube", forSegmentAt: 0)
                self.modeControl.setTitle(useCompactTitles ? "Веб" : "Браузер", forSegmentAt: 1)
            }
            let navButtons = [self.backButton, self.reloadButton, self.externalButton]
            let navBtnW: CGFloat = 26.0
            let navSpacing: CGFloat = 2.0
            let navTotalW = CGFloat(navButtons.count) * navBtnW + CGFloat(navButtons.count - 1) * navSpacing
            let segX: CGFloat = 8.0
            let segW = max(72.0, min(156.0, w - segX - navTotalW - rightPad - 8.0))
            self.modeControl.frame = CGRect(x: segX, y: row1H + 3.0, width: segW, height: 26.0)

            var nx = w - rightPad - navTotalW
            for btn in navButtons {
                btn.frame = CGRect(x: nx, y: row1H + 2.0, width: navBtnW, height: 28.0)
                nx += navBtnW + navSpacing
            }

            let showAddressBar = (self.mode == .browser)
            self.addressBarContainer.isHidden = !showAddressBar
            let addrH: CGFloat = showAddressBar ? 38.0 : 0.0
            if showAddressBar {
                self.addressBarContainer.frame = CGRect(x: 0.0, y: headerH, width: w, height: addrH)
                let goW: CGFloat = 28.0
                self.addressField.frame = CGRect(x: 8.0, y: 4.0, width: max(40.0, w - 20.0 - goW), height: 30.0)
                self.goButton.frame = CGRect(x: w - 8.0 - goW, y: 5.0, width: goW, height: 28.0)
            }

            let webY = headerH + addrH
            self.webContainer.layer.maskedCorners = [.layerMinXMaxYCorner, .layerMaxXMaxYCorner]
            self.webContainer.frame = CGRect(x: 0.0, y: webY, width: w, height: max(0.0, h - webY))
            self.webView?.frame = self.webContainer.bounds

            self.resizeHandleView.alpha = 0.80
        }

        // Bottom-right corner resize handle stays above webContainer.
        let handleSize: CGFloat = 28.0
        self.resizeHandleView.frame = CGRect(x: w - handleSize, y: h - handleSize, width: handleSize, height: handleSize)
        self.resizeBadgeView.frame = CGRect(x: handleSize - 20.0, y: handleSize - 20.0, width: 18.0, height: 18.0)
        self.resizeIconView.frame = self.resizeBadgeView.bounds.insetBy(dx: 3.5, dy: 3.5)
        self.bringSubviewToFront(self.resizeHandleView)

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
        let maxW = max(EblanFloatingVideoPanelView.minWidth, parent.bounds.width - safe.left - safe.right - 8.0)
        let maxH = max(EblanFloatingVideoPanelView.minHeight, parent.bounds.height - safe.top - safe.bottom - 8.0)
        let clampedW = min(max(self.frame.width, EblanFloatingVideoPanelView.minWidth), maxW)
        let clampedH = min(max(self.frame.height, EblanFloatingVideoPanelView.minHeight), maxH)

        let minX = safe.left + 4.0
        let maxX = max(minX, parent.bounds.width - safe.right - clampedW - 4.0)
        let minY = safe.top + 4.0
        let maxY = max(minY, parent.bounds.height - safe.bottom - clampedH - 4.0)

        let x = min(max(self.frame.origin.x, minX), maxX)
        let y = min(max(self.frame.origin.y, minY), maxY)
        self.frame = CGRect(x: x, y: y, width: clampedW, height: clampedH)
    }

    // MARK: Actions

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

    @objc private func toggleInterfacePressed() {
        self.isInterfaceHidden.toggle()
        if self.isInterfaceHidden {
            self.endEditing(true)
            self.onReleaseKeyWindow?()
        }
        UIView.animate(withDuration: 0.18, delay: 0.0, options: [.curveEaseInOut, .allowUserInteraction], animations: {
            self.setNeedsLayout()
            self.layoutIfNeeded()
        }, completion: nil)
    }

    @objc private func sizePressed() {
        guard let parent = self.superview else { return }
        self.sizePreset = self.sizePreset.next()
        let nextSize = EblanFloatingVideoPanelView.size(for: self.sizePreset, in: parent)
        let safe = parent.safeAreaInsets
        let minX = safe.left + 4.0
        let maxX = max(minX, parent.bounds.width - safe.right - nextSize.width - 4.0)
        let minY = safe.top + 4.0
        let maxY = max(minY, parent.bounds.height - safe.bottom - nextSize.height - 4.0)

        let proposedX = self.center.x - nextSize.width * 0.5
        let proposedY = self.frame.origin.y
        let targetFrame = CGRect(
            x: min(max(proposedX, minX), maxX),
            y: min(max(proposedY, minY), maxY),
            width: nextSize.width,
            height: nextSize.height
        )
        UIView.animate(withDuration: 0.22, delay: 0.0, options: [.curveEaseInOut, .allowUserInteraction], animations: {
            self.frame = targetFrame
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

    @objc private func goPressed() {
        self.submitAddressField()
    }

    private func submitAddressField() {
        self.addressField.resignFirstResponder()
        let raw = self.addressField.text ?? ""
        let resolved = EblanFloatingVideoManager.resolveBrowserUrl(raw)
        self.onUrlChanged?(resolved, .browser)
        self.load(urlString: resolved)
    }

    @objc private func handleDrag(_ gesture: UIPanGestureRecognizer) {
        guard let parent = self.superview else { return }
        let translation = gesture.translation(in: parent)
        gesture.setTranslation(.zero, in: parent)

        let safe = parent.safeAreaInsets
        let minX = safe.left + 4.0
        let maxX = max(minX, parent.bounds.width - safe.right - self.frame.width - 4.0)
        let minY = safe.top + 4.0
        let maxY = max(minY, parent.bounds.height - safe.bottom - self.frame.height - 4.0)

        if gesture.state == .changed {
            self.frame.origin = CGPoint(
                x: min(max(self.frame.origin.x + translation.x, minX), maxX),
                y: min(max(self.frame.origin.y + translation.y, minY), maxY)
            )
        }
    }

    @objc private func handleResize(_ gesture: UIPanGestureRecognizer) {
        guard let parent = self.superview else { return }
        let translation = gesture.translation(in: parent)
        gesture.setTranslation(.zero, in: parent)

        if gesture.state == .changed {
            let safe = parent.safeAreaInsets
            let maxW = max(EblanFloatingVideoPanelView.minWidth, parent.bounds.width - safe.right - 4.0 - self.frame.origin.x)
            let maxH = max(EblanFloatingVideoPanelView.minHeight, parent.bounds.height - safe.bottom - 4.0 - self.frame.origin.y)
            let newW = min(max(self.frame.width + translation.x, EblanFloatingVideoPanelView.minWidth), maxW)
            let newH = min(max(self.frame.height + translation.y, EblanFloatingVideoPanelView.minHeight), maxH)
            self.frame = CGRect(origin: self.frame.origin, size: CGSize(width: newW, height: newH))
            self.layoutIfNeeded()
        }
    }

    // MARK: UIGestureRecognizerDelegate

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        if gestureRecognizer === self.headerDragPan {
            var current: UIView? = touch.view
            while let view = current, view !== self.headerView {
                if view is UIControl {
                    return false
                }
                current = view.superview
            }
        }
        return true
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

    func textFieldShouldBeginEditing(_ textField: UITextField) -> Bool {
        self.onRequestKeyWindow?()
        return true
    }

    func textFieldDidEndEditing(_ textField: UITextField) {
        self.onReleaseKeyWindow?()
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        self.submitAddressField()
        return true
    }
}
