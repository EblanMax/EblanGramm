import Foundation
import UIKit
import TelegramCore

/// Softly floating circular photo bubbles around the profile avatar.
final class EblanFloatingBubblesView: UIView {
    private var bubbleViews: [UIImageView] = []
    private var displayLink: CADisplayLink?
    private var startTime: CFTimeInterval = 0
    private var avatarCenter: CGPoint = .zero
    private var avatarRadius: CGFloat = 40.0
    
    override init(frame: CGRect) {
        super.init(frame: frame)
        self.isUserInteractionEnabled = false
        self.clipsToBounds = false
        NotificationCenter.default.addObserver(self, selector: #selector(self.reload), name: EblanFloatingBubbles.changedNotification, object: nil)
        self.reload()
    }
    
    required init?(coder: NSCoder) {
        return nil
    }
    
    deinit {
        self.displayLink?.invalidate()
        NotificationCenter.default.removeObserver(self)
    }
    
    @objc func reload() {
        for view in self.bubbleViews {
            view.removeFromSuperview()
        }
        self.bubbleViews.removeAll()
        let images = EblanFloatingBubbles.images()
        for image in images {
            let view = UIImageView(image: image)
            view.contentMode = .scaleAspectFill
            view.clipsToBounds = true
            view.layer.borderWidth = 2.0
            view.layer.borderColor = UIColor.white.withAlphaComponent(0.85).cgColor
            view.layer.shadowColor = UIColor.black.cgColor
            view.layer.shadowOpacity = 0.25
            view.layer.shadowRadius = 4.0
            view.layer.shadowOffset = CGSize(width: 0.0, height: 2.0)
            self.addSubview(view)
            self.bubbleViews.append(view)
        }
        self.setNeedsLayout()
        if self.bubbleViews.isEmpty {
            self.displayLink?.invalidate()
            self.displayLink = nil
        } else if self.displayLink == nil {
            self.startTime = CACurrentMediaTime()
            let link = CADisplayLink(target: self, selector: #selector(self.tick))
            link.add(to: .main, forMode: .common)
            self.displayLink = link
        }
    }
    
    func update(around avatarFrame: CGRect, alpha: CGFloat) {
        self.avatarCenter = CGPoint(x: avatarFrame.midX, y: avatarFrame.midY)
        self.avatarRadius = max(24.0, min(avatarFrame.width, avatarFrame.height) * 0.5)
        self.alpha = alpha
        self.isHidden = self.bubbleViews.isEmpty || alpha < 0.02
        self.tick()
    }
    
    @objc private func tick() {
        guard !self.bubbleViews.isEmpty else {
            return
        }
        let t = CACurrentMediaTime() - self.startTime
        let count = self.bubbleViews.count
        for (index, view) in self.bubbleViews.enumerated() {
            let baseAngle = (CGFloat(index) / CGFloat(count)) * CGFloat.pi * 2.0 - CGFloat.pi / 2.0
            let orbit = self.avatarRadius + 28.0 + CGFloat(index % 3) * 10.0
            let wobble = sin(t * (0.7 + Double(index) * 0.13) + Double(index)) * 6.0
            let angle = baseAngle + CGFloat(t * 0.25)
            let size: CGFloat = 34.0 + CGFloat(index % 3) * 4.0
            let x = self.avatarCenter.x + cos(angle) * (orbit + CGFloat(wobble)) - size * 0.5
            let y = self.avatarCenter.y + sin(angle) * (orbit + CGFloat(wobble) * 0.6) - size * 0.5
            view.frame = CGRect(x: x, y: y, width: size, height: size)
            view.layer.cornerRadius = size * 0.5
        }
    }
}
