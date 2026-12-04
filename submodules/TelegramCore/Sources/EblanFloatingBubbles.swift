import Foundation
import UIKit

/// EblanGramm: floating photo bubbles around the profile avatar (this device only).
public enum EblanFloatingBubbles {
    public static let changedNotification = Notification.Name("EblanFloatingBubblesChanged")
    public static let maxCount = 8
    
    public static func directory() -> URL? {
        guard let url = EblanFeatures.supportDirectory()?.appendingPathComponent("eblan-bubbles", isDirectory: true) else {
            return nil
        }
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true, attributes: nil)
        return url
    }
    
    public static func ids() -> [String] {
        guard let directory = directory(), let names = try? FileManager.default.contentsOfDirectory(atPath: directory.path) else {
            return []
        }
        return names.filter { $0.hasSuffix(".jpg") }.map { String($0.dropLast(4)) }.sorted()
    }
    
    public static func url(id: String) -> URL? {
        return directory()?.appendingPathComponent("\(id).jpg")
    }
    
    public static func images() -> [UIImage] {
        return ids().compactMap { id in
            guard let url = url(id: id) else { return nil }
            return UIImage(contentsOfFile: url.path)
        }
    }
    
    @discardableResult
    public static func add(image: UIImage) -> Bool {
        guard let directory = directory() else { return false }
        var current = ids()
        if current.count >= maxCount {
            if let oldest = current.first, let url = url(id: oldest) {
                try? FileManager.default.removeItem(at: url)
            }
            current = ids()
        }
        let id = String(Int(Date().timeIntervalSince1970 * 1000.0))
        let size = image.size
        guard size.width > 0.0, size.height > 0.0 else { return false }
        let side = min(size.width, size.height)
        let crop = CGRect(x: (size.width - side) / 2.0, y: (size.height - side) / 2.0, width: side, height: side)
        let target: CGFloat = 256.0
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: target, height: target), format: format)
        let scaled = renderer.image { _ in
            let scale = target / side
            image.draw(in: CGRect(x: -crop.minX * scale, y: -crop.minY * scale, width: size.width * scale, height: size.height * scale))
        }
        guard let data = scaled.jpegData(compressionQuality: 0.88) else { return false }
        let destination = directory.appendingPathComponent("\(id).jpg")
        let ok = (try? data.write(to: destination, options: .atomic)) != nil
        if ok {
            NotificationCenter.default.post(name: changedNotification, object: nil)
        }
        return ok
    }
    
    public static func remove(id: String) {
        if let url = url(id: id) {
            try? FileManager.default.removeItem(at: url)
            NotificationCenter.default.post(name: changedNotification, object: nil)
        }
    }
    
    public static func clear() {
        guard let directory = directory() else { return }
        if let names = try? FileManager.default.contentsOfDirectory(atPath: directory.path) {
            for name in names {
                try? FileManager.default.removeItem(at: directory.appendingPathComponent(name))
            }
        }
        NotificationCenter.default.post(name: changedNotification, object: nil)
    }
}
