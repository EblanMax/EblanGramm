import Foundation
import UIKit

/// EblanGramm: persisted Grok chats (history, titles, backgrounds) on this device only.
enum EblanGrokStore {
    struct Message: Codable, Equatable {
        let role: String
        let content: String
        let createdAt: TimeInterval
    }
    
    struct Chat: Codable, Equatable {
        var id: String
        var title: String
        var updatedAt: TimeInterval
        var messages: [Message]
        var hasCustomBackground: Bool
        /// Hidden context for analysis chats (Telegram transcript), sent as a system message.
        var hiddenContext: String? = nil
    }
    
    private static func rootDirectory() -> URL? {
        guard let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        let url = support.appendingPathComponent("eblan-grok", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true, attributes: nil)
        return url
    }
    
    private static func indexUrl() -> URL? {
        return rootDirectory()?.appendingPathComponent("chats.json")
    }
    
    static func backgroundUrl(chatId: String) -> URL? {
        return rootDirectory()?.appendingPathComponent("bg-\(chatId).jpg")
    }
    
    static func modeBackgroundUrl(mode: String) -> URL? {
        return rootDirectory()?.appendingPathComponent("bg-mode-\(mode).jpg")
    }
    
    static func loadChats() -> [Chat] {
        guard let url = indexUrl(), let data = try? Data(contentsOf: url), let chats = try? JSONDecoder().decode([Chat].self, from: data) else {
            return []
        }
        return chats.sorted { $0.updatedAt > $1.updatedAt }
    }
    
    static func saveChats(_ chats: [Chat]) {
        guard let url = indexUrl(), let data = try? JSONEncoder().encode(chats) else {
            return
        }
        try? data.write(to: url, options: .atomic)
    }
    
    static func createChat(title: String = "Новый чат") -> Chat {
        var chats = loadChats()
        let chat = Chat(id: UUID().uuidString, title: title, updatedAt: Date().timeIntervalSince1970, messages: [], hasCustomBackground: false)
        chats.insert(chat, at: 0)
        saveChats(chats)
        return chat
    }
    
    static func updateChat(_ chat: Chat) {
        var chats = loadChats()
        if let index = chats.firstIndex(where: { $0.id == chat.id }) {
            chats[index] = chat
        } else {
            chats.insert(chat, at: 0)
        }
        saveChats(chats)
    }
    
    static func deleteChat(id: String) {
        var chats = loadChats()
        chats.removeAll { $0.id == id }
        saveChats(chats)
        if let url = backgroundUrl(chatId: id) {
            try? FileManager.default.removeItem(at: url)
        }
    }
    
    static func renameChat(id: String, title: String) {
        var chats = loadChats()
        guard let index = chats.firstIndex(where: { $0.id == id }) else {
            return
        }
        chats[index].title = title
        chats[index].updatedAt = Date().timeIntervalSince1970
        saveChats(chats)
    }
}
