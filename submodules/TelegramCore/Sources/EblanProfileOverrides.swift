import Foundation

/// EblanGramm: local, visual-only overrides for the user's own profile. Nothing here is sent to the server.
public enum EblanProfileOverrides {
    public static let levelKey = "eblan_profile_level"
    public static let starsKey = "eblan_stars_balance"
    public static let tonKey = "eblan_ton_balance"

    private static func optionalDouble(_ key: String) -> Double? {
        guard let value = UserDefaults.standard.object(forKey: key) as? NSNumber else {
            return nil
        }
        return value.doubleValue
    }

    private static func setOptionalDouble(_ key: String, _ value: Double?) {
        if let value = value {
            UserDefaults.standard.set(value, forKey: key)
        } else {
            UserDefaults.standard.removeObject(forKey: key)
        }
    }

    public static var level: Int32? {
        get {
            return optionalDouble(levelKey).map { Int32(clamping: Int64($0)) }
        }
        set {
            setOptionalDouble(levelKey, newValue.map { Double($0) })
        }
    }

    /// Stars, in whole stars.
    public static var starsBalance: Double? {
        get {
            return optionalDouble(starsKey)
        }
        set {
            setOptionalDouble(starsKey, newValue)
        }
    }

    /// TON, in whole TON (the stored balance is in nanoTON).
    public static var tonBalance: Double? {
        get {
            return optionalDouble(tonKey)
        }
        set {
            setOptionalDouble(tonKey, newValue)
        }
    }

    static func overriddenBalance(isTon: Bool) -> StarsAmount? {
        if isTon {
            guard let ton = tonBalance else {
                return nil
            }
            return StarsAmount(value: Int64(max(0.0, ton) * 1_000_000_000.0), nanos: 0)
        } else {
            guard let stars = starsBalance else {
                return nil
            }
            return StarsAmount(value: Int64(max(0.0, stars)), nanos: 0)
        }
    }

    /// Where the profile background picked by the user is kept (a copy inside the app sandbox).
    public static func profileBackgroundUrl() -> URL? {
        guard let supportUrl = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        for fileName in ["eblan-profile-bg.mp4", "eblan-profile-bg.mov", "eblan-profile-bg.jpg"] {
            let url = supportUrl.appendingPathComponent(fileName)
            if FileManager.default.fileExists(atPath: url.path) {
                return url
            }
        }
        return nil
    }
}
