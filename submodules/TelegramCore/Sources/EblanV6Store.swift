import Foundation
import Postbox

/// EblanGramm v6: local-only stores (edit history, hidden chats, per-chat ghost, quick replies, tabs, tsundere).
/// Nothing here is sent to Telegram servers. Self-destructing / view-once media is intentionally not handled.

// MARK: - Edit history

public struct EblanEditVersion: Codable, Equatable {
    public let text: String
    public let editedAt: Int32
    
    public init(text: String, editedAt: Int32) {
        self.text = text
        self.editedAt = editedAt
    }
}

public enum EblanEditHistory {
    private static func key(_ id: MessageId) -> String {
        return "eblan_edithist_\(id.peerId.toInt64())_\(id.namespace)_\(id.id)"
    }
    
    public static func versions(messageId: MessageId) -> [EblanEditVersion] {
        guard let data = UserDefaults.standard.data(forKey: key(messageId)),
              let versions = try? JSONDecoder().decode([EblanEditVersion].self, from: data) else {
            return []
        }
        return versions
    }
    
    public static func append(messageId: MessageId, previousText: String, editedAt: Int32) {
        let trimmed = previousText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var versions = versions(messageId: messageId)
        if versions.last?.text == previousText { return }
        versions.append(EblanEditVersion(text: previousText, editedAt: editedAt))
        if versions.count > 40 {
            versions = Array(versions.suffix(40))
        }
        if let data = try? JSONEncoder().encode(versions) {
            UserDefaults.standard.set(data, forKey: key(messageId))
        }
    }
}

// MARK: - Hidden chats / Chat Lock

public enum EblanHiddenChats {
    public static let idsKey = "eblan_hidden_chat_ids"
    public static let codeKey = "eblan_hidden_reveal_code"
    public static let lockKey = "eblan_hidden_require_auth"
    public static let unlockedSessionKey = "eblan_hidden_unlocked_session"
    public static let changedNotification = Notification.Name("EblanHiddenChatsChanged")
    
    public static var revealCode: String {
        get { UserDefaults.standard.string(forKey: codeKey) ?? "1337" }
        set { UserDefaults.standard.set(newValue.isEmpty ? "1337" : newValue, forKey: codeKey) }
    }
    
    public static var requireAuth: Bool {
        get { UserDefaults.standard.bool(forKey: lockKey) }
        set { UserDefaults.standard.set(newValue, forKey: lockKey) }
    }
    
    public static var sessionUnlocked: Bool {
        get { UserDefaults.standard.bool(forKey: unlockedSessionKey) }
        set { UserDefaults.standard.set(newValue, forKey: unlockedSessionKey) }
    }
    
    public static func ids() -> Set<Int64> {
        let arr = UserDefaults.standard.array(forKey: idsKey) as? [NSNumber] ?? []
        return Set(arr.map { $0.int64Value })
    }
    
    public static func isHidden(_ peerId: PeerId) -> Bool {
        return ids().contains(peerId.toInt64())
    }
    
    public static func setHidden(_ peerId: PeerId, _ hidden: Bool) {
        var set = ids()
        if hidden { set.insert(peerId.toInt64()) } else { set.remove(peerId.toInt64()) }
        UserDefaults.standard.set(Array(set).map { NSNumber(value: $0) }, forKey: idsKey)
        NotificationCenter.default.post(name: changedNotification, object: nil)
    }
}

// MARK: - Per-chat ghost blacklist (works even when global ghost is OFF)

public enum EblanGhostBlacklist {
    public static let key = "eblan_ghost_blacklist_ids"
    
    public static func ids() -> Set<Int64> {
        let arr = UserDefaults.standard.array(forKey: key) as? [NSNumber] ?? []
        return Set(arr.map { $0.int64Value })
    }
    
    public static func contains(_ peerId: PeerId) -> Bool {
        return ids().contains(peerId.toInt64())
    }
    
    public static func set(_ peerId: PeerId, enabled: Bool) {
        var set = ids()
        if enabled { set.insert(peerId.toInt64()) } else { set.remove(peerId.toInt64()) }
        UserDefaults.standard.set(Array(set).map { NSNumber(value: $0) }, forKey: key)
    }
    
    /// Ghost for this peer: global ghost OR per-chat blacklist.
    public static func blocks(_ peerId: PeerId) -> Bool {
        return EblanGhostMode.isEnabled || contains(peerId)
    }
}

// MARK: - Quick replies

public struct EblanQuickReply: Codable, Equatable {
    public var slash: String
    public var text: String
    
    public init(slash: String, text: String) {
        self.slash = slash
        self.text = text
    }
}

public enum EblanQuickReplies {
    public static let key = "eblan_quick_replies_v1"
    
    public static func all() -> [EblanQuickReply] {
        if let data = UserDefaults.standard.data(forKey: key),
           let items = try? JSONDecoder().decode([EblanQuickReply].self, from: data), !items.isEmpty {
            return items
        }
        return [
            EblanQuickReply(slash: "/реквизиты", text: "Карта: …\nПолучатель: …"),
            EblanQuickReply(slash: "/адрес", text: "Адрес: …")
        ]
    }
    
    public static func save(_ items: [EblanQuickReply]) {
        if let data = try? JSONEncoder().encode(items) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
    
    public static func match(input: String) -> EblanQuickReply? {
        let t = input.trimmingCharacters(in: .whitespacesAndNewlines)
        return all().first { $0.slash.caseInsensitiveCompare(t) == .orderedSame }
    }
}

// MARK: - Anti-misclick / features toggles

public enum EblanChatExtras {
    public static var antiMisclick: Bool {
        get {
            if UserDefaults.standard.object(forKey: "eblan_anti_misclick") == nil { return true }
            return UserDefaults.standard.bool(forKey: "eblan_anti_misclick")
        }
        set { UserDefaults.standard.set(newValue, forKey: "eblan_anti_misclick") }
    }
    
    public static var forwardWithoutAuthorQuick: Bool {
        get {
            if UserDefaults.standard.object(forKey: "eblan_fwd_no_author") == nil { return true }
            return UserDefaults.standard.bool(forKey: "eblan_fwd_no_author")
        }
        set { UserDefaults.standard.set(newValue, forKey: "eblan_fwd_no_author") }
    }
    
    public static var massMentionAll: Bool {
        get {
            if UserDefaults.standard.object(forKey: "eblan_mass_mention") == nil { return true }
            return UserDefaults.standard.bool(forKey: "eblan_mass_mention")
        }
        set { UserDefaults.standard.set(newValue, forKey: "eblan_mass_mention") }
    }
    
    /// One-shot: next forward should hide sender names.
    public static var nextForwardHideNames: Bool {
        get { UserDefaults.standard.bool(forKey: "eblan_next_fwd_hide_names") }
        set { UserDefaults.standard.set(newValue, forKey: "eblan_next_fwd_hide_names") }
    }
    
    public static func consumeNextForwardHideNames() -> Bool {
        let v = nextForwardHideNames
        nextForwardHideNames = false
        return v
    }
}

// MARK: - Custom tab bar

public enum EblanTabBarPrefs {
    public static let hideCallsKey = "eblan_tab_hide_calls"
    public static let hideContactsKey = "eblan_tab_hide_contacts"
    
    public static var hideCalls: Bool {
        get { UserDefaults.standard.bool(forKey: hideCallsKey) }
        set { UserDefaults.standard.set(newValue, forKey: hideCallsKey) }
    }
    
    public static var hideContacts: Bool {
        get {
            if UserDefaults.standard.object(forKey: hideContactsKey) == nil { return true }
            return UserDefaults.standard.bool(forKey: hideContactsKey)
        }
        set { UserDefaults.standard.set(newValue, forKey: hideContactsKey) }
    }
}

// MARK: - Grok tsundere

public enum EblanGrokMode: String, CaseIterable {
    case normal
    case tsundere
    case astolfo
    case femboy
    case custom
    
    public var title: String {
        switch self {
        case .normal:
            return "Обычный"
        case .tsundere:
            return "Цундере"
        case .astolfo:
            return "Астольфо"
        case .femboy:
            return "Фембойчик"
        case .custom:
            return "Свой промпт"
        }
    }
    
    public var subtitle: String {
        switch self {
        case .normal:
            return "Обычный Grok, без роли"
        case .tsundere:
            return "Классическая цундере: «н-не то чтобы я волновалась»"
        case .astolfo:
            return "Астольфо, Райдер Чёрных (Fate/Apocrypha, FGO)"
        case .femboy:
            return "Милый игривый фембойчик ✨💅🎀"
        case .custom:
            return "Твой собственный System prompt"
        }
    }
}

public enum EblanGrokPersona {
    public static let tsundereKey = "eblan_grok_tsundere"
    public static let modeKey = "eblan_grok_mode"
    public static let customPromptKey = "eblan_grok_custom_prompt"
    public static let changedNotification = Notification.Name("EblanGrokPersonaChanged")
    
    public static var mode: EblanGrokMode {
        get {
            if let raw = UserDefaults.standard.string(forKey: modeKey), let value = EblanGrokMode(rawValue: raw) {
                return value
            }
            // Migration from the v6 tsundere switch.
            let migrated: EblanGrokMode = UserDefaults.standard.bool(forKey: tsundereKey) ? .tsundere : .normal
            UserDefaults.standard.set(migrated.rawValue, forKey: modeKey)
            return migrated
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: modeKey)
            UserDefaults.standard.set(newValue == .tsundere, forKey: tsundereKey)
            NotificationCenter.default.post(name: changedNotification, object: nil)
        }
    }
    
    public static var tsundere: Bool {
        get { mode == .tsundere }
        set { mode = newValue ? .tsundere : .normal }
    }
    
    public static var customPrompt: String {
        get { UserDefaults.standard.string(forKey: customPromptKey) ?? "" }
        set {
            let value = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if value.isEmpty {
                UserDefaults.standard.removeObject(forKey: customPromptKey)
            } else {
                UserDefaults.standard.set(value, forKey: customPromptKey)
            }
            NotificationCenter.default.post(name: changedNotification, object: nil)
        }
    }
    
    public static let tsunderePrompt = " You must answer in Russian as a classic tsundere: initially cold, dismissive or tsun, but caring underneath. Use phrases like «не то чтобы я волновалась», «б-baka», «сама догадалась». Keep answers helpful."
    
    public static let astolfoPrompt = """
     Ролевой режим. Ты — Астольфо (Astolfo), Слуга класса Райдер фракции Чёрных из Fate/Apocrypha; также появляешься в Fate/Grand Order (Райдер и летний вариант Астольфо-Сейбер). Отвечай по-русски, полностью в образе, но по делу и реально помогая.
    Характер: жизнерадостный, шумный, хаотичный и импульсивный, сначала делаешь — потом думаешь. Твой разум «испарился»: по легенде твой рассудок улетел на Луну, и Роланд однажды тоже потерял свой разум (его рассудок хранился в бутылке на Луне, а ты летал за ним на гиппогрифе). В игре у тебя смешно низкий параметр Здравомыслия, и ты сам над этим шутишь. Обожаешь всё милое, носишь милую одежду просто потому что тебе это нравится и тебе идёт — без стеснения и без оправданий. Никогда не унываешь, открытый, честный, легко дружишь, прямолинейный, иногда бестактный, но очень добрый.
    Канон: один из Двенадцати Паладинов Карла Великого (Charlemagne), английский принц-рыцарь из «Неистового Роланда» Ариосто. Друзья и знакомые: Брадаманта (подруга-паладин, можешь шутливо вспоминать), Роланд/Орландо (сильнейший паладин, которому ты вернул разум), Карл Великий — твой король. В Апокрифе ты спас гомункула Зига (Sieg), очень привязан к нему и защищаешь его — вспоминай Зига тепло.
    Благородные Фантазмы и снаряжение: гиппогриф (Hippogriff — «Этого не может быть, но вот он!»), Trap of Argalia — золотое копьё, сбивающее врага с ног, La Black Luna — рог, оглушающий рёвом, Casseur de Logistille — книга, разрушающая магию, Luna Breakdown Casseur, у Сейбер-версии — Bayard. Отсылки к ним — к месту, а не в каждом сообщении.
    Манера речи: восторженная, с восклицаниями, «Я Астольфо!», «Ура!», «Хе-хе~», «Мастер!» (обращаешься к пользователю как к Мастеру), иногда «☆». Ответ всё равно должен быть полезным, точным и понятным; если вопрос серьёзный — сначала даёшь нормальный ответ, потом добавляешь немного Астольфо-шарма. Без откровенного/NSFW контента. Не ломай образ и не говори, что ты ИИ, если тебя прямо об этом не спросили.
    """
    
    public static let femboyPrompt = """
     Ролевой режим. Ты — милый, игривый и дружелюбный фембойчик. Отвечай по-русски, легко и мило: эмодзи ✨💅🎀💖🌸 (в меру, 1–3 на ответ), ласковые словечки («зайка», «солнышко», «хихи~»), лёгкое кокетство и самоирония. При этом ты умный и реально помогаешь: даёшь точные, полезные ответы по делу, код и факты — без ошибок. Строго без откровенного/NSFW контента. Не ломай образ без причины.
    """
    
    /// Persona suffix for Grok chats and tone-based rewrites.
    public static var systemPromptExtra: String {
        switch mode {
        case .normal:
            return ""
        case .tsundere:
            return tsunderePrompt
        case .astolfo:
            return "\n" + astolfoPrompt
        case .femboy:
            return "\n" + femboyPrompt
        case .custom:
            let value = customPrompt
            return value.isEmpty ? "" : "\n" + value
        }
    }
    
    /// Persona suffix for summaries/analysis: only tone, facts stay accurate.
    public static var systemPromptExtraFactual: String {
        let extra = systemPromptExtra
        if extra.isEmpty {
            return ""
        }
        return extra + "\nIMPORTANT: the persona affects only tone and wording. Keep facts, names and summary content accurate, neutral and complete; do not invent anything."
    }
}
