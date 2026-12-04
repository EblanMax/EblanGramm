import Foundation

/// EblanGramm: personal "ghost mode". A global switch kept in UserDefaults (default: ON).
/// When on, read receipts, typing activities and online presence are not sent to the server.
public enum EblanGhostMode {
    public static let defaultsKey = "eblan_ghost_mode"

    public static var isEnabled: Bool {
        get {
            if let value = UserDefaults.standard.object(forKey: EblanGhostMode.defaultsKey) as? Bool {
                return value
            }
            return true
        }
        set {
            UserDefaults.standard.set(newValue, forKey: EblanGhostMode.defaultsKey)
        }
    }
}
