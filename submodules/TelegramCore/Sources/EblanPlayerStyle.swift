import Foundation
import UIKit

/// EblanGramm: local look for the music player (full overlay + mini panel).
public enum EblanPlayerStyle {
    public static let accentKey = "eblan_player_accent"
    public static let changedNotification = Notification.Name("EblanPlayerStyleChanged")
    
    public static func backgroundUrl() -> URL? {
        return EblanFeatures.supportDirectory()?.appendingPathComponent("eblan-player-bg.jpg")
    }
    
    public static func backgroundExists() -> Bool {
        guard let url = backgroundUrl() else { return false }
        return FileManager.default.fileExists(atPath: url.path)
    }
    
    /// Hex like #A855F7 or A855F7; nil = theme default.
    public static var accentHex: String? {
        get {
            let value = UserDefaults.standard.string(forKey: accentKey)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return value.isEmpty ? nil : value
        }
        set {
            if let newValue = newValue?.trimmingCharacters(in: .whitespacesAndNewlines), !newValue.isEmpty {
                UserDefaults.standard.set(newValue, forKey: accentKey)
            } else {
                UserDefaults.standard.removeObject(forKey: accentKey)
            }
            NotificationCenter.default.post(name: changedNotification, object: nil)
        }
    }
    
    public static func accentColor(fallback: UIColor) -> UIColor {
        guard let hex = accentHex else {
            return fallback
        }
        return color(from: hex) ?? fallback
    }
    
    public static func color(from hex: String) -> UIColor? {
        var s = hex.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if s.hasPrefix("#") {
            s.removeFirst()
        }
        guard s.count == 6, let value = UInt32(s, radix: 16) else {
            return nil
        }
        let r = CGFloat((value >> 16) & 0xff) / 255.0
        let g = CGFloat((value >> 8) & 0xff) / 255.0
        let b = CGFloat(value & 0xff) / 255.0
        return UIColor(red: r, green: g, blue: b, alpha: 1.0)
    }
}
