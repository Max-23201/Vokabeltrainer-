import UIKit

/// Foto, dessen Rand bröckelt, wenn es gelöscht werden soll. Bleibt es, wächst der Rand wieder zu.
final class CrumblePhoto: UIView {
    let photo = UIImageView()
    let badge = UILabel()
    private let crumble = CALayer()
    private(set) var isDoomed = false

    private static let cells = 26
    /// vom heilen Foto (0) bis zum bröckelnden Rand
    private static let edge = masks(steps: 11, from: 0, to: 0.30)
    /// vom bröckelnden Rand bis zum letzten Korn
    private static let away = masks(steps: 16, from: 0.30, to: 1.75)

    private static let order: [Double] = {
        var order: [Double] = []
        for y in 0..<cells {
            for x in 0..<cells {
                let u = (Double(x) + 0.5) / Double(cells), v = (Double(y) + 0.5) / Double(cells)
                let edge = min(1 - u, (1 - v) * 1.3)
                order.append(edge * 1.15 + 0.08 * sin(Double(x) * 0.9 + Double(y) * 0.5) + Double.random(in: 0...0.34))
            }
        }
        return order
    }()

    private static func masks(steps: Int, from: Double, to: Double) -> [CGImage] {
        (0..<steps).compactMap { step in
            let threshold = mix(from, to, Double(step) / Double(steps - 1))
            var bytes = [UInt8](repeating: 0, count: cells * cells * 4)
            for i in 0..<cells * cells where threshold <= 0 || order[i] >= threshold { bytes[i * 4 + 3] = 255 }
            guard let provider = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
            return CGImage(width: cells, height: cells, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: cells * 4,
                           space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                           provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true
        photo.contentMode = .scaleAspectFill
        photo.clipsToBounds = true
        photo.backgroundColor = UIColor(white: 0.5, alpha: 0.25)
        addSubview(photo)
        crumble.magnificationFilter = .nearest
        crumble.contentsGravity = .resize
        photo.layer.mask = crumble

        badge.text = "Bleibt"
        badge.font = Theme.text(13, .semibold)
        badge.textColor = Theme.ink
        badge.backgroundColor = Theme.light
        badge.textAlignment = .center
        badge.clipsToBounds = true
        addSubview(badge)
        setDoomed(false, animated: false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// Gespiegelte Masken, damit nicht jede Kachel gleich bröckelt
    var isFlipped = false { didSet { crumble.transform = CATransform3DMakeScale(1, isFlipped ? -1 : 1, 1) } }

    override func layoutSubviews() {
        super.layoutSubviews()
        photo.bounds.size = bounds.size
        photo.center = CGPoint(x: bounds.midX, y: bounds.midY)
        CATransaction.immediately { crumble.frame = photo.bounds }
        let size = badge.sizeThatFits(bounds.size)
        badge.bounds.size = CGSize(width: min(size.width + 18, max(40, bounds.width - 16)), height: size.height + 6)
        badge.layer.cornerRadius = badge.bounds.height / 2
        badge.center = CGPoint(x: 8 + badge.bounds.width / 2, y: bounds.height - 8 - badge.bounds.height / 2)
    }

    private func run(_ masks: [CGImage], duration: Double) {
        let steps = CAKeyframeAnimation(keyPath: "contents")
        steps.values = masks
        steps.calculationMode = .discrete
        steps.duration = duration
        crumble.add(steps, forKey: "crumble")
    }

    func setDoomed(_ isDoomed: Bool, animated: Bool) {
        self.isDoomed = isDoomed
        if animated, !Motion.isReduced { run(isDoomed ? Self.edge : Self.edge.reversed(), duration: 0.38) }
        CATransaction.immediately { crumble.contents = isDoomed ? Self.edge.last : Self.edge.first }
        let changes = {
            self.photo.alpha = isDoomed ? 0.62 : 1
            self.badge.transform = isDoomed ? CGAffineTransform(translationX: 0, y: 48) : .identity
        }
        if animated {
            photo.transform = CGAffineTransform(scaleX: 0.93, y: 0.93)
            UIView.animate(springDuration: 0.45, bounce: 0.35) {
                changes()
                self.photo.transform = .identity
            }
        } else {
            changes()
        }
    }

    /// Das Foto zerfällt ganz.
    func dissolve(duration: Double = 0.55) {
        if !Motion.isReduced { run(Self.away, duration: duration) }
        CATransaction.immediately { crumble.contents = Self.away.last }
    }

    func reset() {
        crumble.removeAllAnimations()
        photo.layer.removeAllAnimations()
        photo.image = nil
        photo.transform = .identity
    }
}
