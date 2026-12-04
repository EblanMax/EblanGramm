import Foundation
import UIKit

/// EblanGramm: optional user photo shown as a soft see-through layer over the chat list and Settings.
/// The file and the strength are set on the EblanGramm settings screen (stored only on this device).
public enum EblanUIBackground {
    public static let alphaKey = "eblan_ui_bg_alpha"
    public static let changedNotification = Notification.Name("EblanUIBackgroundChanged")
    
    public static func fileUrl() -> URL? {
        guard let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        return url.appendingPathComponent("eblan-ui-bg.jpg")
    }
    
    public static func currentAlpha() -> CGFloat {
        if let value = UserDefaults.standard.object(forKey: alphaKey) as? NSNumber {
            return CGFloat(max(0.05, min(0.6, value.doubleValue)))
        }
        return 0.2
    }
    
    public static func apply(to view: UIView) {
        let existing = view.subviews.first(where: { $0 is EblanUIBackgroundOverlayView }) as? EblanUIBackgroundOverlayView
        guard let url = fileUrl(), FileManager.default.fileExists(atPath: url.path) else {
            existing?.removeFromSuperview()
            return
        }
        let overlay: EblanUIBackgroundOverlayView
        if let existing = existing {
            overlay = existing
        } else {
            overlay = EblanUIBackgroundOverlayView(frame: view.bounds)
            view.addSubview(overlay)
        }
        overlay.frame = view.bounds
        overlay.reloadIfNeeded(url: url)
        overlay.alpha = currentAlpha()
        view.bringSubviewToFront(overlay)
    }
}

final class EblanUIBackgroundOverlayView: UIImageView {
    private var loadedStamp: String?
    
    override init(frame: CGRect) {
        super.init(frame: frame)
        self.isUserInteractionEnabled = false
        self.contentMode = .scaleAspectFill
        self.clipsToBounds = true
        self.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    }
    
    required init?(coder: NSCoder) {
        return nil
    }
    
    func reloadIfNeeded(url: URL) {
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        let date = (attributes?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0.0
        let size = (attributes?[.size] as? NSNumber)?.int64Value ?? 0
        let stamp = "\(date)-\(size)"
        if stamp != self.loadedStamp {
            self.loadedStamp = stamp
            self.image = UIImage(contentsOfFile: url.path)
        }
    }
}
