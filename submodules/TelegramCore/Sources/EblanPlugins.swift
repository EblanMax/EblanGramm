import Foundation
import JavaScriptCore

/// EblanGramm: very small local plugin runtime on top of the system JavaScriptCore.
///
/// A plugin is a `.js` file in `Application Support/eblan-plugins`. It may define:
///   function onOutgoingMessage(text) { return text; }   // may return a changed text (string)
///   function onIncomingMessage(text, peerId) { }        // notification only
/// and may call `console.log(...)`. There is no network, file or UI access from plugins.
public enum EblanPlugins {
    public static let disabledKey = "eblan_plugins_disabled"
    public static let exampleFileName = "example-eblan.js"
    
    private static let queue = DispatchQueue(label: "org.eblangramm.plugins")
    private static var contexts: [(name: String, context: JSContext)] = []
    private static var loadedStamp: String?
    private static var logLines: [String] = []
    private static let logLock = NSLock()
    
    // MARK: Files
    
    public static func directory() -> URL? {
        guard let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        let url = support.appendingPathComponent("eblan-plugins", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true, attributes: nil)
        return url
    }
    
    public static func pluginFileNames() -> [String] {
        guard let directory = directory(), let names = try? FileManager.default.contentsOfDirectory(atPath: directory.path) else {
            return []
        }
        return names.filter { $0.lowercased().hasSuffix(".js") }.sorted()
    }
    
    public static func disabledNames() -> Set<String> {
        return Set(UserDefaults.standard.stringArray(forKey: disabledKey) ?? [])
    }
    
    public static func isEnabled(name: String) -> Bool {
        return !disabledNames().contains(name)
    }
    
    public static func setEnabled(name: String, _ enabled: Bool) {
        var names = disabledNames()
        if enabled {
            names.remove(name)
        } else {
            names.insert(name)
        }
        UserDefaults.standard.set(Array(names).sorted(), forKey: disabledKey)
    }
    
    @discardableResult
    public static func importPlugin(from url: URL) -> Bool {
        guard let directory = directory() else {
            return false
        }
        let accessing = url.startAccessingSecurityScopedResource()
        defer {
            if accessing {
                url.stopAccessingSecurityScopedResource()
            }
        }
        guard let data = try? Data(contentsOf: url), data.count < 1024 * 1024, String(data: data, encoding: .utf8) != nil else {
            return false
        }
        var name = url.lastPathComponent
        if !name.lowercased().hasSuffix(".js") {
            name += ".js"
        }
        let destination = directory.appendingPathComponent(name)
        try? FileManager.default.removeItem(at: destination)
        return (try? data.write(to: destination)) != nil
    }
    
    public static func removePlugin(name: String) {
        guard let directory = directory() else {
            return
        }
        try? FileManager.default.removeItem(at: directory.appendingPathComponent(name))
    }
    
    public static func installExampleIfNeeded() {
        let key = "eblan_plugins_example_installed"
        if UserDefaults.standard.bool(forKey: key) {
            return
        }
        guard let directory = directory() else {
            return
        }
        let source = """
        // Пример плагина EblanGramm.
        // onOutgoingMessage(text) может вернуть изменённый текст исходящего сообщения.
        // onIncomingMessage(text, peerId) только получает входящие (менять их нельзя).
        // console.log(...) пишет в журнал на экране «Плагины».
        
        function onOutgoingMessage(text) {
            if (text.indexOf(":eblan:") !== -1) {
                console.log("заменяю :eblan:");
                return text.split(":eblan:").join("EblanGramm 😎");
            }
            return text;
        }
        
        function onIncomingMessage(text, peerId) {
            console.log("входящее от " + peerId + ", длина " + text.length);
        }
        """
        let destination = directory.appendingPathComponent(exampleFileName)
        if (try? source.data(using: .utf8)?.write(to: destination)) != nil {
            // The example is off by default, so nothing changes until the user turns it on.
            setEnabled(name: exampleFileName, false)
            UserDefaults.standard.set(true, forKey: key)
        }
    }
    
    // MARK: Log
    
    public static func log() -> String {
        logLock.lock()
        let result = logLines.joined(separator: "\n")
        logLock.unlock()
        return result
    }
    
    public static func clearLog() {
        logLock.lock()
        logLines.removeAll()
        logLock.unlock()
    }
    
    static func appendLog(_ line: String) {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        let stamped = formatter.string(from: Date()) + " " + line
        logLock.lock()
        logLines.append(stamped)
        if logLines.count > 300 {
            logLines.removeFirst(logLines.count - 300)
        }
        logLock.unlock()
    }
    
    // MARK: Runtime (only on `queue`)
    
    private static func currentStamp(names: [String], disabled: Set<String>) -> String {
        guard let directory = directory() else {
            return ""
        }
        var parts: [String] = []
        for name in names where !disabled.contains(name) {
            let attributes = try? FileManager.default.attributesOfItem(atPath: directory.appendingPathComponent(name).path)
            let date = (attributes?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0.0
            parts.append("\(name):\(date)")
        }
        return parts.joined(separator: "|")
    }
    
    private static func ensureLoadedOnQueue() {
        let names = pluginFileNames()
        let disabled = disabledNames()
        let stamp = currentStamp(names: names, disabled: disabled)
        if stamp == loadedStamp {
            return
        }
        loadedStamp = stamp
        contexts.removeAll()
        guard let directory = directory() else {
            return
        }
        for name in names where !disabled.contains(name) {
            guard let source = try? String(contentsOf: directory.appendingPathComponent(name), encoding: .utf8) else {
                continue
            }
            guard let context = JSContext() else {
                continue
            }
            let pluginName = name
            context.exceptionHandler = { _, exception in
                EblanPlugins.appendLog("[\(pluginName)] ошибка: \(exception?.toString() ?? "?")")
            }
            let logBlock: @convention(block) () -> Void = {
                let arguments = (JSContext.currentArguments() as? [JSValue]) ?? []
                let text = arguments.map { $0.toString() ?? "" }.joined(separator: " ")
                EblanPlugins.appendLog("[\(pluginName)] \(text)")
            }
            if let console = JSValue(newObjectIn: context) {
                console.setObject(unsafeBitCast(logBlock, to: AnyObject.self), forKeyedSubscript: "log" as NSString)
                context.setObject(console, forKeyedSubscript: "console" as NSString)
            }
            _ = context.evaluateScript(source)
            contexts.append((name: pluginName, context: context))
            appendLog("[\(pluginName)] загружен")
        }
    }
    
    private static func function(_ name: String, in context: JSContext) -> JSValue? {
        guard let value = context.objectForKeyedSubscript(name as NSString), value.isObject else {
            return nil
        }
        return value
    }
    
    // MARK: Hooks
    
    static func hasEnabledPlugins() -> Bool {
        let disabled = disabledNames()
        return pluginFileNames().contains(where: { !disabled.contains($0) })
    }
    
    /// Runs `onOutgoingMessage` of every enabled plugin. Gives up after 0.5 s and keeps the original text.
    static func transformOutgoing(_ text: String) -> String {
        if !hasEnabledPlugins() {
            return text
        }
        let semaphore = DispatchSemaphore(value: 0)
        let resultBox = EblanPluginsResultBox(text)
        queue.async {
            ensureLoadedOnQueue()
            var current = text
            for (_, context) in contexts {
                if let fn = function("onOutgoingMessage", in: context), let result = fn.call(withArguments: [current]), result.isString, let string = result.toString() {
                    current = string
                }
            }
            resultBox.set(current)
            semaphore.signal()
        }
        if semaphore.wait(timeout: .now() + 0.5) == .timedOut {
            appendLog("плагины не ответили за 0.5 с, текст отправлен без изменений")
            return text
        }
        return resultBox.get()
    }
    
    static func notifyIncoming(text: String, peerId: Int64) {
        if !hasEnabledPlugins() {
            return
        }
        queue.async {
            ensureLoadedOnQueue()
            for (_, context) in contexts {
                if let fn = function("onIncomingMessage", in: context) {
                    _ = fn.call(withArguments: [text, NSNumber(value: peerId)])
                }
            }
        }
    }
}

private final class EblanPluginsResultBox {
    private let lock = NSLock()
    private var value: String
    
    init(_ value: String) {
        self.value = value
    }
    
    func set(_ value: String) {
        self.lock.lock()
        self.value = value
        self.lock.unlock()
    }
    
    func get() -> String {
        self.lock.lock()
        let result = self.value
        self.lock.unlock()
        return result
    }
}

func eblanTransformOutgoingMessages(_ messages: [EnqueueMessage]) -> [EnqueueMessage] {
    let hasPlugins = EblanPlugins.hasEnabledPlugins()
    return messages.map { message -> EnqueueMessage in
        switch message {
        case let .message(text, attributes, inlineStickers, mediaReference, threadId, replyToMessageId, replyToStoryId, localGroupingKey, correlationId, bubbleUpEmojiOrStickersets):
            if text.isEmpty {
                return message
            }
            // EblanGramm: slash quick replies before plugins
            var working = text
            if let reply = EblanQuickReplies.match(input: working) {
                working = reply.text
            }
            let updatedText = hasPlugins ? EblanPlugins.transformOutgoing(working) : working
            if updatedText == text {
                return message
            }
            // Formatting ranges would not match the changed text any more, so they are dropped.
            let updatedAttributes = attributes.filter { !($0 is TextEntitiesMessageAttribute) }
            return .message(text: updatedText, attributes: updatedAttributes, inlineStickers: inlineStickers, mediaReference: mediaReference, threadId: threadId, replyToMessageId: replyToMessageId, replyToStoryId: replyToStoryId, localGroupingKey: localGroupingKey, correlationId: correlationId, bubbleUpEmojiOrStickersets: bubbleUpEmojiOrStickersets)
        case .forward:
            return message
        }
    }
}
