import Foundation
import Postbox

/// EblanGramm: local gifts shown only on this device (emoji cards and Fragment/unique gifts).
public struct EblanLocalGift: Codable, Equatable {
    public let id: String
    public let emoji: String?
    public let title: String
    public let slug: String?
    public let fragmentUrl: String?
    public let uniqueGiftData: Data?
    public let createdAt: Int32
    
    public init(id: String, emoji: String?, title: String, slug: String?, fragmentUrl: String?, uniqueGiftData: Data?, createdAt: Int32) {
        self.id = id
        self.emoji = emoji
        self.title = title
        self.slug = slug
        self.fragmentUrl = fragmentUrl
        self.uniqueGiftData = uniqueGiftData
        self.createdAt = createdAt
    }
}

public enum EblanLocalGifts {
    public static let changedNotification = Notification.Name("EblanLocalGiftsChanged")
    
    private static func giftsFile(peerId: Int64) -> URL? {
        guard let directory = EblanFeatures.supportDirectory()?.appendingPathComponent("eblan-local-gifts", isDirectory: true) else {
            return nil
        }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: nil)
        return directory.appendingPathComponent("\(peerId).json")
    }
    
    public static func gifts(peerId: Int64) -> [EblanLocalGift] {
        // Migrate the old emoji-only list once.
        if let file = giftsFile(peerId: peerId), FileManager.default.fileExists(atPath: file.path), let data = try? Data(contentsOf: file), let gifts = try? JSONDecoder().decode([EblanLocalGift].self, from: data) {
            return gifts
        }
        let legacy = EblanFeatures.gifts(peerId: peerId)
        if legacy.isEmpty {
            return []
        }
        let migrated: [EblanLocalGift] = legacy.enumerated().map { index, emoji in
            EblanLocalGift(id: "legacy-\(peerId)-\(index)", emoji: emoji, title: emoji, slug: nil, fragmentUrl: nil, uniqueGiftData: nil, createdAt: Int32(Date().timeIntervalSince1970) - Int32(legacy.count - index))
        }
        setGifts(peerId: peerId, migrated)
        EblanFeatures.setGifts(peerId: peerId, [])
        return migrated
    }
    
    public static func setGifts(peerId: Int64, _ gifts: [EblanLocalGift]) {
        guard let file = giftsFile(peerId: peerId) else {
            return
        }
        if gifts.isEmpty {
            try? FileManager.default.removeItem(at: file)
        } else if let data = try? JSONEncoder().encode(gifts) {
            try? data.write(to: file, options: .atomic)
        }
        NotificationCenter.default.post(name: changedNotification, object: NSNumber(value: peerId))
    }
    
    public static func add(_ gift: EblanLocalGift, peerId: Int64) {
        var gifts = gifts(peerId: peerId)
        gifts.insert(gift, at: 0)
        if gifts.count > 100 {
            gifts = Array(gifts.prefix(100))
        }
        setGifts(peerId: peerId, gifts)
    }
    
    public static func clear(peerId: Int64) {
        setGifts(peerId: peerId, [])
    }
    
    /// fragment.com/gift/SLUG, fragment.com/gift/SLUG-123, t.me/nft/SLUG, telegram.me/nft/SLUG
    public static func parseFragmentSlug(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return nil
        }
        if let url = URL(string: trimmed), let host = url.host?.lowercased() {
            let path = url.path
            if host.contains("fragment.com") {
                if let range = path.range(of: "/gift/") {
                    let slug = String(path[range.upperBound...]).split(separator: "/").first.map(String.init)
                    return cleanSlug(slug)
                }
            }
            if host.contains("t.me") || host.contains("telegram.me") || host.contains("telegram.dog") {
                if let range = path.range(of: "/nft/") {
                    let slug = String(path[range.upperBound...]).split(separator: "/").first.map(String.init)
                    return cleanSlug(slug)
                }
            }
        }
        if trimmed.contains("/") {
            return nil
        }
        return cleanSlug(trimmed)
    }
    
    private static func cleanSlug(_ slug: String?) -> String? {
        guard var slug = slug, !slug.isEmpty else {
            return nil
        }
        if let q = slug.firstIndex(of: "?") {
            slug = String(slug[..<q])
        }
        if let h = slug.firstIndex(of: "#") {
            slug = String(slug[..<h])
        }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        if slug.unicodeScalars.contains(where: { !allowed.contains($0) }) {
            return nil
        }
        return slug
    }
}

func eblanLocalProfileGifts(peerId: PeerId) -> [ProfileGiftsContext.State.StarGift] {
    let local = EblanLocalGifts.gifts(peerId: peerId.toInt64())
    var result: [ProfileGiftsContext.State.StarGift] = []
    for gift in local {
        guard let data = gift.uniqueGiftData, let unique = try? JSONDecoder().decode(StarGift.UniqueGift.self, from: data) else {
            continue
        }
        let reference: StarGiftReference
        if let slug = gift.slug, !slug.isEmpty {
            reference = .slug(slug: slug)
        } else {
            var hasher = Hasher()
            hasher.combine(gift.id)
            reference = .peer(peerId: peerId, id: Int64(truncatingIfNeeded: hasher.finalize()) ^ Int64(gift.createdAt))
        }
        result.append(ProfileGiftsContext.State.StarGift(
            gift: .unique(unique),
            reference: reference,
            fromPeer: nil,
            date: gift.createdAt,
            text: "EblanGramm",
            entities: nil,
            nameHidden: false,
            savedToProfile: true,
            pinnedToTop: true,
            convertStars: nil,
            canUpgrade: false,
            canExportDate: nil,
            upgradeStars: nil,
            transferStars: nil,
            canTransferDate: nil,
            canResaleDate: nil,
            collectionIds: nil,
            prepaidUpgradeHash: nil,
            upgradeSeparate: false,
            dropOriginalDetailsStars: nil,
            number: unique.number,
            isRefunded: false,
            canCraftAt: nil
        ))
    }
    return result
}
