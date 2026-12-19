import Foundation
import UIKit
import AVFoundation

/// EblanGramm: optional user photo or looping muted video shown as a soft see-through layer
/// over the chat list and Settings. Stored only on this device.
public enum EblanUIBackground {
    public static let alphaKey = "eblan_ui_bg_alpha"
    public static let changedNotification = Notification.Name("EblanUIBackgroundChanged")

    private static func supportDirectory() -> URL? {
        guard let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true, attributes: nil)
        return url
    }

    public static func fileUrl() -> URL? {
        guard let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        return url.appendingPathComponent("eblan-ui-bg.jpg")
    }

    public static func videoFileUrl() -> URL? {
        guard let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        for ext in ["mp4", "mov"] {
            let candidate = dir.appendingPathComponent("eblan-ui-bg-video.\(ext)")
            if FileManager.default.fileExists(atPath: candidate.path) {
                return candidate
            }
        }
        return nil
    }

    public static func videoDestinationUrl(ext: String) -> URL? {
        let normalized = ext.lowercased() == "mp4" ? "mp4" : "mov"
        return supportDirectory()?.appendingPathComponent("eblan-ui-bg-video.\(normalized)")
    }

    public static func removeVideoFiles() {
        guard let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return
        }
        for ext in ["mp4", "mov"] {
            let candidate = dir.appendingPathComponent("eblan-ui-bg-video.\(ext)")
            try? FileManager.default.removeItem(at: candidate)
        }
    }

    public static func removeAllFiles() {
        if let imgUrl = fileUrl() {
            try? FileManager.default.removeItem(at: imgUrl)
        }
        removeVideoFiles()
    }

    public static func currentAlpha() -> CGFloat {
        if let value = UserDefaults.standard.object(forKey: alphaKey) as? NSNumber {
            return CGFloat(max(0.05, min(0.6, value.doubleValue)))
        }
        return 0.2
    }

    private static func activeMediaUrl() -> (url: URL, isVideo: Bool)? {
        if let videoUrl = videoFileUrl() {
            return (videoUrl, true)
        }
        if let imageUrl = fileUrl(), FileManager.default.fileExists(atPath: imageUrl.path) {
            return (imageUrl, false)
        }
        return nil
    }

    public static func apply(to view: UIView) {
        let existing = view.subviews.first(where: { $0 is EblanUIBackgroundOverlayView }) as? EblanUIBackgroundOverlayView
        guard let media = activeMediaUrl() else {
            existing?.teardownPlayer()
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
        overlay.reloadIfNeeded(url: media.url, isVideo: media.isVideo)
        overlay.alpha = currentAlpha()
        view.bringSubviewToFront(overlay)
    }
}

final class EblanUIBackgroundOverlayView: UIView {
    private let imageView = UIImageView()
    private var loadedStamp: String?
    private var player: AVQueuePlayer?
    private var looper: AVPlayerLooper?
    private var playerLayer: AVPlayerLayer?

    override init(frame: CGRect) {
        super.init(frame: frame)
        self.isUserInteractionEnabled = false
        self.clipsToBounds = true
        self.autoresizingMask = [.flexibleWidth, .flexibleHeight]

        self.imageView.contentMode = .scaleAspectFill
        self.imageView.clipsToBounds = true
        self.imageView.frame = self.bounds
        self.addSubview(self.imageView)

        NotificationCenter.default.addObserver(self, selector: #selector(self.appDidEnterBackground), name: UIApplication.didEnterBackgroundNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(self.appWillEnterForeground), name: UIApplication.willEnterForegroundNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(self.backgroundSettingChanged), name: EblanUIBackground.changedNotification, object: nil)
    }

    required init?(coder: NSCoder) {
        return nil
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
        self.teardownPlayer()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        self.imageView.frame = self.bounds
        self.playerLayer?.frame = self.bounds
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if self.window == nil {
            self.player?.pause()
        } else {
            self.player?.play()
        }
    }

    func teardownPlayer() {
        self.looper = nil
        self.player?.pause()
        self.player = nil
        self.playerLayer?.removeFromSuperlayer()
        self.playerLayer = nil
    }

    func reloadIfNeeded(url: URL, isVideo: Bool) {
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        let date = (attributes?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0.0
        let size = (attributes?[.size] as? NSNumber)?.int64Value ?? 0
        let stamp = "\(isVideo ? "v" : "i")-\(url.lastPathComponent)-\(date)-\(size)"
        if stamp == self.loadedStamp {
            if isVideo && self.window != nil {
                self.player?.play()
            }
            return
        }
        self.loadedStamp = stamp

        self.teardownPlayer()
        self.imageView.image = nil

        if isVideo {
            // Ensure muted background video never interrupts music or YouTube audio.
            let session = AVAudioSession.sharedInstance()
            if session.category == .soloAmbient {
                try? session.setCategory(.ambient, options: [.mixWithOthers])
            }
            let item = AVPlayerItem(url: url)
            let queuePlayer = AVQueuePlayer()
            queuePlayer.isMuted = true
            queuePlayer.preventsDisplaySleepDuringVideoPlayback = false
            queuePlayer.actionAtItemEnd = .none
            self.looper = AVPlayerLooper(player: queuePlayer, templateItem: item)

            let layer = AVPlayerLayer(player: queuePlayer)
            layer.videoGravity = .resizeAspectFill
            layer.frame = self.bounds
            self.layer.addSublayer(layer)

            self.playerLayer = layer
            self.player = queuePlayer
            if self.window != nil {
                queuePlayer.play()
            }
        } else {
            self.imageView.image = UIImage(contentsOfFile: url.path)
        }
    }

    @objc private func appDidEnterBackground() {
        self.player?.pause()
    }

    @objc private func appWillEnterForeground() {
        if self.window != nil {
            self.player?.play()
        }
    }

    @objc private func backgroundSettingChanged() {
        guard let parent = self.superview else {
            return
        }
        EblanUIBackground.apply(to: parent)
    }
}
