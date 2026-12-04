import Foundation
import UIKit
import AVFoundation

/// EblanGramm: a user-picked photo or video drawn over the profile header cover (own profile only, local only).
final class EblanProfileBackgroundView: UIView {
    private let imageView = UIImageView()
    private var player: AVQueuePlayer?
    private var looper: AVPlayerLooper?
    private var playerLayer: AVPlayerLayer?
    private var currentUrl: URL?
    
    override init(frame: CGRect) {
        super.init(frame: frame)
        self.clipsToBounds = true
        self.isUserInteractionEnabled = false
        self.imageView.contentMode = .scaleAspectFill
        self.imageView.clipsToBounds = true
        self.addSubview(self.imageView)
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    func setUrl(_ url: URL?) {
        if self.currentUrl == url {
            return
        }
        self.currentUrl = url
        
        self.looper = nil
        self.player?.pause()
        self.player = nil
        self.playerLayer?.removeFromSuperlayer()
        self.playerLayer = nil
        self.imageView.image = nil
        
        guard let url = url else {
            return
        }
        let ext = url.pathExtension.lowercased()
        if ext == "mp4" || ext == "mov" {
            let item = AVPlayerItem(url: url)
            let player = AVQueuePlayer()
            player.isMuted = true
            self.looper = AVPlayerLooper(player: player, templateItem: item)
            let layer = AVPlayerLayer(player: player)
            layer.videoGravity = .resizeAspectFill
            layer.frame = self.bounds
            self.layer.addSublayer(layer)
            self.playerLayer = layer
            self.player = player
            player.play()
        } else {
            self.imageView.image = UIImage(contentsOfFile: url.path)
        }
    }
    
    override func layoutSubviews() {
        super.layoutSubviews()
        self.imageView.frame = self.bounds
        self.playerLayer?.frame = self.bounds
    }
}
