import Foundation
import Postbox

/// EblanGramm: a message the server reported as deleted, kept locally with a mark.
public final class DeletedMessageAttribute: MessageAttribute {
    public let deletedAt: Int32

    public init(deletedAt: Int32) {
        self.deletedAt = deletedAt
    }

    required public init(decoder: PostboxDecoder) {
        self.deletedAt = decoder.decodeInt32ForKey("d", orElse: 0)
    }

    public func encode(_ encoder: PostboxEncoder) {
        encoder.encodeInt32(self.deletedAt, forKey: "d")
    }
}

public extension Message {
    var isMarkedDeletedLocally: Bool {
        for attribute in self.attributes {
            if attribute is DeletedMessageAttribute {
                return true
            }
        }
        return false
    }
}

/// Switch for keeping server-deleted messages (UserDefaults `eblan_keep_deleted`, default: on).
public enum EblanKeepDeletedMessages {
    public static var isEnabled: Bool {
        if let value = UserDefaults.standard.object(forKey: "eblan_keep_deleted") as? Bool {
            return value
        }
        return true
    }
}
