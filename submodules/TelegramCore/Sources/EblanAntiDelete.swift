import Foundation
import Postbox
import SwiftSignalKit

/// EblanGramm v8: anti-delete for ordinary cloud messages and channel/group posts.
/// Messages deleted on the server (by a person, an admin, a bot or the platform) stay in the local database with a
/// `DeletedMessageAttribute` and get the «удалено» mark in the chat.
/// Disappearing / view-once media, messages in chats with auto-delete and secret chats are never kept.

public extension EblanFeatures {
    static let antiDeleteMessagesKey = "eblan_keep_deleted"
    static let antiDeleteSaveToSavedKey = "eblan_antidelete_save_to_saved"
    
    /// «Сохранять удалённые сообщения». Default: on. Uses the key of the existing v6 switch.
    static var antiDeleteMessages: Bool {
        get {
            if let value = UserDefaults.standard.object(forKey: antiDeleteMessagesKey) as? Bool {
                return value
            }
            return true
        }
        set {
            UserDefaults.standard.set(newValue, forKey: antiDeleteMessagesKey)
        }
    }
    
    /// «Копировать удалённые в Избранное». Default: off.
    static var antiDeleteSaveToSaved: Bool {
        get {
            return UserDefaults.standard.bool(forKey: antiDeleteSaveToSavedKey)
        }
        set {
            UserDefaults.standard.set(newValue, forKey: antiDeleteSaveToSavedKey)
        }
    }
    
    static func markMessagesDeleted(_ ids: [MessageId]) {
        EblanDeletedMessagesStore.markMessagesDeleted(ids)
    }
    
    static func isMessageDeleted(_ id: MessageId) -> Bool {
        return EblanDeletedMessagesStore.isMessageDeleted(id)
    }
}

/// Persistent set of ids of messages kept after a server deletion (JSON file, capped).
public enum EblanDeletedMessagesStore {
    private static let lock = NSLock()
    private static var loaded = false
    private static var order: [String] = []
    private static var set = Set<String>()
    private static let maxEntries = 10000
    
    private static func fileUrl() -> URL? {
        return EblanFeatures.supportDirectory()?.appendingPathComponent("eblan-deleted-ids.json")
    }
    
    private static func key(_ id: MessageId) -> String {
        return "\(id.peerId.toInt64())_\(id.namespace)_\(id.id)"
    }
    
    /// Call with `lock` held.
    private static func loadIfNeeded() {
        if loaded {
            return
        }
        loaded = true
        guard let url = fileUrl(), let data = try? Data(contentsOf: url),
              let array = try? JSONDecoder().decode([String].self, from: data) else {
            return
        }
        for item in array where !set.contains(item) {
            set.insert(item)
            order.append(item)
        }
    }
    
    /// Call with `lock` held.
    private static func save() {
        guard let url = fileUrl(), let data = try? JSONEncoder().encode(order) else {
            return
        }
        try? data.write(to: url, options: [.atomic])
    }
    
    public static func markMessagesDeleted(_ ids: [MessageId]) {
        if ids.isEmpty {
            return
        }
        lock.lock()
        defer { lock.unlock() }
        loadIfNeeded()
        var changed = false
        for id in ids {
            let k = key(id)
            if !set.contains(k) {
                set.insert(k)
                order.append(k)
                changed = true
            }
        }
        if order.count > maxEntries {
            let extra = order.count - maxEntries
            for k in order.prefix(extra) {
                set.remove(k)
            }
            order.removeFirst(extra)
        }
        if changed {
            save()
        }
    }
    
    public static func isMessageDeleted(_ id: MessageId) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        loadIfNeeded()
        return set.contains(key(id))
    }
}

/// Accounts by their Postbox media box, so deletions applied inside a Postbox transaction can later enqueue a copy
/// to Saved Messages (the replay has no `Account`).
final class EblanAntiDeleteAccounts {
    private final class Entry {
        weak var mediaBox: MediaBox?
        weak var account: Account?
        
        init(mediaBox: MediaBox, account: Account) {
            self.mediaBox = mediaBox
            self.account = account
        }
    }
    
    static let shared = EblanAntiDeleteAccounts()
    
    private let lock = NSLock()
    private var entries: [Entry] = []
    
    func register(_ account: Account) {
        self.lock.lock()
        self.entries.removeAll(where: { $0.mediaBox == nil || $0.account == nil })
        self.entries.append(Entry(mediaBox: account.postbox.mediaBox, account: account))
        self.lock.unlock()
    }
    
    func account(for mediaBox: MediaBox) -> Account? {
        self.lock.lock()
        defer { self.lock.unlock() }
        for entry in self.entries {
            if let box = entry.mediaBox, box === mediaBox {
                return entry.account
            }
        }
        return nil
    }
}

enum EblanAntiDeleteMediaKind {
    case image(dimensions: PixelDimensions)
    case file(mimeType: String, attributes: [TelegramMediaFileAttribute])
}

struct EblanAntiDeleteMediaSnapshot {
    let resourceId: MediaResourceId
    let path: String
    let kind: EblanAntiDeleteMediaKind
}

struct EblanAntiDeleteSnapshot {
    let id: MessageId
    let text: String
    let chatTitle: String
    let authorTitle: String?
    let media: EblanAntiDeleteMediaSnapshot?
    let hasMedia: Bool
    let canCopyToSaved: Bool
}

enum EblanAntiDelete {
    static let maxSavedCopiesPerBatch = 5
    static let maxProtectedMediaSize: Int64 = 200 * 1024 * 1024
    static let queue = DispatchQueue.global(qos: .utility)
    
    /// True if this stored message may be kept when the server deletes it.
    static func canKeep(_ message: Message) -> Bool {
        if message.id.peerId.namespace == Namespaces.Peer.SecretChat {
            return false
        }
        if message.id.namespace != Namespaces.Message.Cloud {
            return false
        }
        if message.attributes.contains(where: { $0 is AutoremoveTimeoutMessageAttribute }) {
            return false
        }
        if message.minAutoremoveOrClearTimeout != nil {
            return false
        }
        if message.containsSecretMedia {
            return false
        }
        return true
    }
    
    static func downloadedMedia(message: Message, mediaBox: MediaBox) -> EblanAntiDeleteMediaSnapshot? {
        for media in message.media {
            if let image = media as? TelegramMediaImage {
                for representation in image.representations.reversed() {
                    if let path = mediaBox.completedResourcePath(representation.resource) {
                        return EblanAntiDeleteMediaSnapshot(resourceId: representation.resource.id, path: path, kind: .image(dimensions: representation.dimensions))
                    }
                }
            } else if let file = media as? TelegramMediaFile {
                if let path = mediaBox.completedResourcePath(file.resource) {
                    return EblanAntiDeleteMediaSnapshot(resourceId: file.resource.id, path: path, kind: .file(mimeType: file.mimeType, attributes: file.attributes))
                }
            }
        }
        return nil
    }
    
    /// Only private 1-on-1 chats with real human users (no groups, channels, secret chats, bots, or Telegram 777000).
    static func canCopyToSaved(peerId: PeerId, transaction: Transaction) -> Bool {
        guard peerId.namespace == Namespaces.Peer.CloudUser else {
            return false
        }
        if peerId.id._internalGetInt64Value() == 777000 {
            return false
        }
        guard let user = transaction.getPeer(peerId) as? TelegramUser else {
            return false
        }
        if user.botInfo != nil {
            return false
        }
        return true
    }
    
    static func snapshot(message: Message, transaction: Transaction, mediaBox: MediaBox) -> EblanAntiDeleteSnapshot {
        let chatTitle = transaction.getPeer(message.id.peerId)?.debugDisplayTitle ?? ""
        var authorTitle: String?
        if let author = message.author, author.id != message.id.peerId {
            authorTitle = author.debugDisplayTitle
        }
        let hasMedia = message.media.contains(where: { $0 is TelegramMediaImage || $0 is TelegramMediaFile })
        let copyEligible = canCopyToSaved(peerId: message.id.peerId, transaction: transaction)
        return EblanAntiDeleteSnapshot(id: message.id, text: message.text, chatTitle: chatTitle, authorTitle: authorTitle, media: downloadedMedia(message: message, mediaBox: mediaBox), hasMedia: hasMedia, canCopyToSaved: copyEligible)
    }
    
    static func sanitized(_ string: String) -> String {
        var result = ""
        for scalar in string.unicodeScalars {
            if CharacterSet.alphanumerics.contains(scalar) || scalar == "-" || scalar == "_" {
                result.unicodeScalars.append(scalar)
            } else {
                result.append("_")
            }
        }
        return result
    }
    
    static func protectedMediaDirectory() -> URL? {
        guard let directory = EblanFeatures.supportDirectory()?.appendingPathComponent("eblan-deleted-media", isDirectory: true) else {
            return nil
        }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: nil)
        return directory
    }
    
    static func protectedPath(directory: URL, id: MessageId, resourceId: MediaResourceId) -> String {
        return directory.appendingPathComponent("\(id.peerId.toInt64())_\(id.id)_\(sanitized(resourceId.stringRepresentation))").path
    }
    
    /// Copies already downloaded media out of Telegram's cache, on a background queue.
    static func protectMedia(_ snapshots: [EblanAntiDeleteSnapshot]) {
        let items = snapshots.compactMap { snapshot -> (MessageId, EblanAntiDeleteMediaSnapshot)? in
            if let media = snapshot.media {
                return (snapshot.id, media)
            }
            return nil
        }
        if items.isEmpty {
            return
        }
        queue.async {
            guard let directory = protectedMediaDirectory() else {
                return
            }
            for (id, media) in items {
                let destination = protectedPath(directory: directory, id: id, resourceId: media.resourceId)
                if FileManager.default.fileExists(atPath: destination) {
                    continue
                }
                guard let attributes = try? FileManager.default.attributesOfItem(atPath: media.path),
                      let size = (attributes[.size] as? NSNumber)?.int64Value, size <= maxProtectedMediaSize else {
                    continue
                }
                try? FileManager.default.copyItem(atPath: media.path, toPath: destination)
            }
        }
    }
    
    static func header(for snapshot: EblanAntiDeleteSnapshot) -> String {
        var header = "🗑 Удалено"
        var names: [String] = []
        if !snapshot.chatTitle.isEmpty {
            names.append(snapshot.chatTitle)
        }
        if let authorTitle = snapshot.authorTitle, !authorTitle.isEmpty, authorTitle != snapshot.chatTitle {
            names.append(authorTitle)
        }
        if !names.isEmpty {
            header += " · " + names.joined(separator: " · ")
        }
        return header
    }
    
    /// After the transaction commits: copy to Saved Messages (at most `maxSavedCopiesPerBatch`).
    static func scheduleSavedCopies(_ snapshots: [EblanAntiDeleteSnapshot], mediaBox: MediaBox) {
        let eligible = snapshots.filter { $0.canCopyToSaved }
        if eligible.isEmpty {
            return
        }
        let batch = Array(eligible.prefix(maxSavedCopiesPerBatch))
        queue.async {
            guard let account = EblanAntiDeleteAccounts.shared.account(for: mediaBox) else {
                return
            }
            var outgoing: [EnqueueMessage] = []
            for snapshot in batch {
                if snapshot.id.peerId == account.peerId {
                    continue
                }
                var text = header(for: snapshot)
                if !snapshot.text.isEmpty {
                    text += "\n\n" + snapshot.text
                }
                var mediaReference: AnyMediaReference?
                if let media = snapshot.media {
                    var sourcePath = media.path
                    if let directory = protectedMediaDirectory() {
                        let candidate = protectedPath(directory: directory, id: snapshot.id, resourceId: media.resourceId)
                        if FileManager.default.fileExists(atPath: candidate) {
                            sourcePath = candidate
                        }
                    }
                    let size = ((try? FileManager.default.attributesOfItem(atPath: sourcePath))?[.size] as? NSNumber)?.int64Value
                    if let size = size, size <= maxProtectedMediaSize {
                        let resource = LocalFileMediaResource(fileId: Int64.random(in: Int64.min ... Int64.max), size: size)
                        if account.postbox.mediaBox.copyResourceData(resource.id, fromTempPath: sourcePath, synchronous: true) {
                            switch media.kind {
                            case let .image(dimensions):
                                let representation = TelegramMediaImageRepresentation(dimensions: dimensions, resource: resource, progressiveSizes: [], immediateThumbnailData: nil, hasVideo: false, isPersonal: false)
                                let image = TelegramMediaImage(imageId: MediaId(namespace: Namespaces.Media.LocalImage, id: Int64.random(in: Int64.min ... Int64.max)), representations: [representation], immediateThumbnailData: nil, reference: nil, partialReference: nil, flags: [])
                                mediaReference = .standalone(media: image)
                            case let .file(mimeType, attributes):
                                let file = TelegramMediaFile(fileId: MediaId(namespace: Namespaces.Media.LocalFile, id: Int64.random(in: Int64.min ... Int64.max)), partialReference: nil, resource: resource, previewRepresentations: [], videoThumbnails: [], immediateThumbnailData: nil, mimeType: mimeType, size: size, attributes: attributes, alternativeRepresentations: [])
                                mediaReference = .standalone(media: file)
                            }
                        }
                    }
                }
                if snapshot.text.isEmpty && mediaReference == nil {
                    if snapshot.hasMedia {
                        text += "\n\n(медиа не было скачано)"
                    }
                }
                outgoing.append(.message(text: text, attributes: [], inlineStickers: [:], mediaReference: mediaReference, threadId: nil, replyToMessageId: nil, replyToStoryId: nil, localGroupingKey: nil, correlationId: nil, bubbleUpEmojiOrStickersets: []))
            }
            if !outgoing.isEmpty {
                let _ = enqueueMessages(account: account, peerId: account.peerId, messages: outgoing).start()
            }
        }
    }
    
    /// Marks the eligible messages among `ids` as deleted and returns the ids that must stay stored.
    /// Newly marked messages get media protection and, if enabled, a copy to Saved Messages.
    static func keepDeletedMessages(transaction: Transaction, mediaBox: MediaBox, ids: [MessageId]) -> Set<MessageId> {
        var kept = Set<MessageId>()
        if !EblanFeatures.antiDeleteMessages {
            return kept
        }
        let now = Int32(CFAbsoluteTimeGetCurrent() + NSTimeIntervalSince1970)
        var newlyMarked: [MessageId] = []
        var snapshots: [EblanAntiDeleteSnapshot] = []
        for id in ids {
            if kept.contains(id) {
                continue
            }
            if id.peerId.namespace == Namespaces.Peer.SecretChat || id.namespace != Namespaces.Message.Cloud {
                continue
            }
            guard let message = transaction.getMessage(id), canKeep(message) else {
                continue
            }
            kept.insert(id)
            if message.isMarkedDeletedLocally {
                continue
            }
            transaction.updateMessage(id, update: { currentMessage in
                let storeForwardInfo = currentMessage.forwardInfo.flatMap(StoreMessageForwardInfo.init)
                var attributes = currentMessage.attributes
                attributes.append(DeletedMessageAttribute(deletedAt: now))
                return .update(StoreMessage(id: currentMessage.id, customStableId: nil, globallyUniqueId: currentMessage.globallyUniqueId, groupingKey: currentMessage.groupingKey, threadId: currentMessage.threadId, timestamp: currentMessage.timestamp, flags: StoreMessageFlags(currentMessage.flags), tags: currentMessage.tags, globalTags: currentMessage.globalTags, localTags: currentMessage.localTags, forwardInfo: storeForwardInfo, authorId: currentMessage.author?.id, text: currentMessage.text, attributes: attributes, media: currentMessage.media))
            })
            newlyMarked.append(id)
            snapshots.append(snapshot(message: message, transaction: transaction, mediaBox: mediaBox))
        }
        if !newlyMarked.isEmpty {
            EblanFeatures.markMessagesDeleted(newlyMarked)
            let saveToSaved = EblanFeatures.antiDeleteSaveToSaved
            transaction.afterCommit {
                protectMedia(snapshots)
                if saveToSaved {
                    scheduleSavedCopies(snapshots, mediaBox: mediaBox)
                }
            }
        }
        return kept
    }
}

// MARK: - v8: local edit history ("Изменено с … на …")

public struct EblanEditChange: Codable, Equatable {
    public let oldText: String
    public let newText: String
    public let timestamp: Int32
    
    public init(oldText: String, newText: String, timestamp: Int32) {
        self.oldText = oldText
        self.newText = newText
        self.timestamp = timestamp
    }
}

public extension EblanFeatures {
    static let saveEditHistoryKey = "eblan_save_edit_history"
    
    /// «Сохранять историю правок». Default: on.
    static var saveEditHistory: Bool {
        get {
            if let value = UserDefaults.standard.object(forKey: saveEditHistoryKey) as? Bool {
                return value
            }
            return true
        }
        set {
            UserDefaults.standard.set(newValue, forKey: saveEditHistoryKey)
        }
    }
    
    /// Concise Russian note about the latest edits of a message, or nil.
    static func editHistorySummary(for id: MessageId) -> String? {
        return EblanEditChangeStore.summary(for: id)
    }
}

public enum EblanEditChangeStore {
    private struct FileContent: Codable {
        var order: [String]
        var entries: [String: [EblanEditChange]]
    }
    
    private static let lock = NSLock()
    private static var loaded = false
    private static var order: [String] = []
    private static var entries: [String: [EblanEditChange]] = [:]
    private static let maxMessages = 2000
    private static let maxEditsPerMessage = 5
    
    private static func fileUrl() -> URL? {
        return EblanFeatures.supportDirectory()?.appendingPathComponent("eblan-edit-history.json")
    }
    
    private static func key(_ id: MessageId) -> String {
        return "\(id.peerId.toInt64())_\(id.namespace)_\(id.id)"
    }
    
    /// Call with `lock` held.
    private static func loadIfNeeded() {
        if loaded {
            return
        }
        loaded = true
        guard let url = fileUrl(), let data = try? Data(contentsOf: url),
              let content = try? JSONDecoder().decode(FileContent.self, from: data) else {
            return
        }
        entries = content.entries
        order = content.order.filter { entries[$0] != nil }
    }
    
    /// Call with `lock` held.
    private static func save() {
        guard let url = fileUrl(), let data = try? JSONEncoder().encode(FileContent(order: order, entries: entries)) else {
            return
        }
        try? data.write(to: url, options: [.atomic])
    }
    
    public static func append(messageId: MessageId, oldText: String, newText: String, timestamp: Int32) {
        lock.lock()
        defer { lock.unlock() }
        loadIfNeeded()
        let k = key(messageId)
        var list = entries[k] ?? []
        if let last = list.last, last.oldText == oldText, last.newText == newText {
            return
        }
        list.append(EblanEditChange(oldText: oldText, newText: newText, timestamp: timestamp))
        if list.count > maxEditsPerMessage {
            list = Array(list.suffix(maxEditsPerMessage))
        }
        entries[k] = list
        order.removeAll(where: { $0 == k })
        order.append(k)
        if order.count > maxMessages {
            let extra = order.count - maxMessages
            for old in order.prefix(extra) {
                entries.removeValue(forKey: old)
            }
            order.removeFirst(extra)
        }
        save()
    }
    
    public static func changes(messageId: MessageId) -> [EblanEditChange] {
        lock.lock()
        defer { lock.unlock() }
        loadIfNeeded()
        return entries[key(messageId)] ?? []
    }
    
    private static func shorten(_ text: String) -> String {
        let collapsed = text.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        if collapsed.isEmpty {
            return "(пусто)"
        }
        if collapsed.count > 160 {
            return String(collapsed.prefix(160)) + "…"
        }
        return collapsed
    }
    
    public static func summary(for id: MessageId) -> String? {
        guard EblanFeatures.saveEditHistory else {
            return nil
        }
        let list = changes(messageId: id)
        if list.isEmpty {
            return nil
        }
        let recent = Array(list.suffix(2))
        var lines: [String] = []
        for change in recent {
            lines.append("Изменено с «\(shorten(change.oldText))» на «\(shorten(change.newText))»")
        }
        return lines.joined(separator: "\n")
    }
}

// MARK: - v8: separate ghost options (all default off; the global «Режим призрака» still covers all of them)

public extension EblanFeatures {
    static let ghostHideTypingKey = "eblan_ghost_hide_typing"
    static let ghostForceOfflineKey = "eblan_ghost_force_offline"
    static let ghostDontReadMessagesKey = "eblan_ghost_dont_read"
    
    /// «Скрывать статус «печатает…»». Default: off.
    static var ghostHideTyping: Bool {
        get { return UserDefaults.standard.bool(forKey: ghostHideTypingKey) }
        set { UserDefaults.standard.set(newValue, forKey: ghostHideTypingKey) }
    }
    
    /// «Всегда офлайн (блокировать updateStatus)». Default: off.
    static var ghostForceOffline: Bool {
        get { return UserDefaults.standard.bool(forKey: ghostForceOfflineKey) }
        set { UserDefaults.standard.set(newValue, forKey: ghostForceOfflineKey) }
    }
    
    /// «Не отмечать сообщения прочитанными». Default: off.
    static var ghostDontReadMessages: Bool {
        get { return UserDefaults.standard.bool(forKey: ghostDontReadMessagesKey) }
        set { UserDefaults.standard.set(newValue, forKey: ghostDontReadMessagesKey) }
    }
}

enum EblanGhostOptions {
    static func hideTyping(peerId: PeerId) -> Bool {
        if EblanGhostBlacklist.blocks(peerId) {
            return true
        }
        if peerId.namespace == Namespaces.Peer.SecretChat {
            return false
        }
        return EblanFeatures.ghostHideTyping
    }
    
    static func dontRead(peerId: PeerId) -> Bool {
        if EblanGhostBlacklist.blocks(peerId) {
            return true
        }
        if peerId.namespace == Namespaces.Peer.SecretChat {
            return false
        }
        return EblanFeatures.ghostDontReadMessages
    }
    
    static var forceOffline: Bool {
        return EblanGhostMode.isEnabled || EblanFeatures.ghostForceOffline
    }
    
    static var dontReadAnywhere: Bool {
        return EblanGhostMode.isEnabled || EblanFeatures.ghostDontReadMessages
    }
}

// MARK: - v8: «Защита» — Grok drafts a firm reply defending the user

public extension EblanFeatures {
    static let defenseCustomPromptKey = "eblan_defense_custom_prompt"
    
    /// «Свой промпт для «Защиты»». Empty: the built-in prompt is used.
    static var defenseCustomPrompt: String {
        get { return UserDefaults.standard.string(forKey: defenseCustomPromptKey) ?? "" }
        set {
            let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                UserDefaults.standard.removeObject(forKey: defenseCustomPromptKey)
            } else {
                UserDefaults.standard.set(trimmed, forKey: defenseCustomPromptKey)
            }
        }
    }
    
    static let defenseDefaultPrompt = """
    Ты — помощник пользователя в Telegram. Тебе показывают одно или несколько сообщений из переписки. \
    Твоя задача — защитить позицию пользователя от агрессивных, грубых или манипулятивных сообщений: \
    уверенно, твёрдо и с остроумием разобрать слабые аргументы собеседника, обозначить чёткие границы \
    и подготовить короткий готовый к отправке ответ на русском языке от лица пользователя. \
    Без мата, оскорблений, унижений и перехода на личности. Верни только текст ответа, без пояснений и кавычек.
    """
    
    static var defenseSystemPrompt: String {
        let custom = EblanFeatures.defenseCustomPrompt
        return custom.isEmpty ? EblanFeatures.defenseDefaultPrompt : custom
    }
}
