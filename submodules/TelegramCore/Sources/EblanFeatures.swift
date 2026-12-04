import Foundation
import Postbox

/// EblanGramm: local, visual-only features (premium look, local avatars, local gifts, UI background).
/// Everything is stored on this device only; nothing is sent to the server.
public enum EblanFeatures {
    public static let premiumVisualKey = "eblan_premium_visual"
    public static let ownPeerIdKey = "eblan_own_peer_id"
    public static let lastPeerIdKey = "eblan_last_peer_id"
    public static let lastPeerTitleKey = "eblan_last_peer_title"
    public static let uiBackgroundAlphaKey = "eblan_ui_bg_alpha"
    public static let saveProtectedMediaKey = "eblan_save_protected_media"
    
    public static func supportDirectory() -> URL? {
        guard let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true, attributes: nil)
        return url
    }
    
    // MARK: Save media from channels/groups that forbid copying (client-side only)
    
    /// When on, the client ignores channel/group "restrict saving content" for Save/Share/Copy.
    /// Does NOT unlock view-once / self-destructing media.
    public static var saveProtectedMedia: Bool {
        get {
            if UserDefaults.standard.object(forKey: saveProtectedMediaKey) == nil {
                return true
            }
            return UserDefaults.standard.bool(forKey: saveProtectedMediaKey)
        }
        set {
            UserDefaults.standard.set(newValue, forKey: saveProtectedMediaKey)
        }
    }
    
    // MARK: Premium look
    
    public static var premiumVisual: Bool {
        get {
            return UserDefaults.standard.bool(forKey: premiumVisualKey)
        }
        set {
            UserDefaults.standard.set(newValue, forKey: premiumVisualKey)
        }
    }
    
    public static var ownPeerId: Int64? {
        get {
            return (UserDefaults.standard.object(forKey: ownPeerIdKey) as? NSNumber)?.int64Value
        }
        set {
            if let newValue = newValue {
                UserDefaults.standard.set(NSNumber(value: newValue), forKey: ownPeerIdKey)
            } else {
                UserDefaults.standard.removeObject(forKey: ownPeerIdKey)
            }
        }
    }
    
    static func isPremiumVisual(peerId: PeerId) -> Bool {
        guard UserDefaults.standard.bool(forKey: premiumVisualKey), let ownPeerId = EblanFeatures.ownPeerId else {
            return false
        }
        return peerId.toInt64() == ownPeerId
    }
    
    // MARK: Local avatars
    
    public static func avatarOverrideUrl(rawPeerId: Int64) -> URL? {
        guard let directory = supportDirectory()?.appendingPathComponent("eblan-avatars", isDirectory: true) else {
            return nil
        }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: nil)
        return directory.appendingPathComponent("avatar-\(rawPeerId).jpg")
    }
    
    public static func avatarOverrideUrl(peerId: PeerId) -> URL? {
        return avatarOverrideUrl(rawPeerId: peerId.toInt64())
    }
    
    public static func avatarOverrideData(peerId: PeerId) -> Data? {
        guard let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        let url = support.appendingPathComponent("eblan-avatars", isDirectory: true).appendingPathComponent("avatar-\(peerId.toInt64()).jpg")
        guard FileManager.default.fileExists(atPath: url.path) else {
            return nil
        }
        return try? Data(contentsOf: url)
    }
    
    // MARK: Local gifts (emoji), per peer
    
    public static let availableGiftEmoji: [String] = ["🧸", "🎁", "🌹", "💎", "🚀", "🏆", "💍", "🎂", "🍾", "🐸", "⭐️", "❤️"]
    
    private static func giftsKey(_ peerId: Int64) -> String {
        return "eblan_gifts_\(peerId)"
    }
    
    public static func gifts(peerId: Int64) -> [String] {
        return UserDefaults.standard.stringArray(forKey: giftsKey(peerId)) ?? []
    }
    
    public static func setGifts(peerId: Int64, _ gifts: [String]) {
        if gifts.isEmpty {
            UserDefaults.standard.removeObject(forKey: giftsKey(peerId))
        } else {
            UserDefaults.standard.set(gifts, forKey: giftsKey(peerId))
        }
    }
    
    // MARK: Last opened profile (to give a gift or set an avatar for it)
    
    public static func setLastOpenedPeer(id: Int64, title: String) {
        UserDefaults.standard.set(NSNumber(value: id), forKey: lastPeerIdKey)
        UserDefaults.standard.set(title, forKey: lastPeerTitleKey)
    }
    
    public static var lastOpenedPeerId: Int64? {
        return (UserDefaults.standard.object(forKey: lastPeerIdKey) as? NSNumber)?.int64Value
    }
    
    public static var lastOpenedPeerTitle: String? {
        return UserDefaults.standard.string(forKey: lastPeerTitleKey)
    }
    
    // MARK: Background for the chat list and Settings
    
    public static func uiBackgroundUrl() -> URL? {
        return supportDirectory()?.appendingPathComponent("eblan-ui-bg.jpg")
    }
    
    public static func uiBackgroundImageExists() -> Bool {
        guard let url = uiBackgroundUrl() else {
            return false
        }
        return FileManager.default.fileExists(atPath: url.path)
    }
    
    /// How visible the background image is over the list (0.05...0.6), default 0.2.
    public static var uiBackgroundAlpha: Double {
        get {
            if let value = UserDefaults.standard.object(forKey: uiBackgroundAlphaKey) as? NSNumber {
                return max(0.05, min(0.6, value.doubleValue))
            }
            return 0.2
        }
        set {
            UserDefaults.standard.set(NSNumber(value: max(0.05, min(0.6, newValue))), forKey: uiBackgroundAlphaKey)
        }
    }
}
