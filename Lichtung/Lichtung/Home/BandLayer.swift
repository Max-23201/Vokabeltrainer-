import UIKit

/// Was in einem Band der Startseite steht
struct BandContent: Equatable {
    var label: String
    var leading = ""
    var trailing = ""
    var color: UIColor
    /// weiße Schrift auf Schwarz
    var isInverse = false
    /// sortierter Anteil, 0 bis 1
    var progress = 0.0
    var isDone = false
    /// zusätzlicher Abstand oben (Statusleiste)
    var topInset = 0.0
}

/// Ein Band: Farbe, sortierter Anteil als helle Fläche mit Staubkante, Schrift, zwei kurze Angaben
final class BandLayer: CALayer {
    struct Pose: Equatable {
        /// 0 = Band in der Liste, 1 = Band füllt den Bildschirm
        var openness = 0.0
        /// 0 = Schrift, 1 = die Schrift ist ausgelaufen und hat alles geschwärzt
        var flood = 0.0
        /// blendet den Abstand zur Statusleiste aus, sobald gescrollt wird
        var inset = 1.0
    }

    private let paper = CALayer()
    private let edge = CALayer()
    private let letters = CAShapeLayer()
    private let leading = CATextLayer()
    private let trailing = CATextLayer()
    /// deckt den letzten Rest ab, wenn die Schrift ausläuft
    private let cover = CALayer()
    private var shown: (content: BandContent, size: CGSize, pose: Pose)?
    private var shownColor: UIColor?

    override init() {
        super.init()
        masksToBounds = true
        paper.backgroundColor = Theme.paper.cgColor
        cover.backgroundColor = Theme.ink.cgColor
        cover.isHidden = true
        edge.contents = Self.crumbs
        edge.magnificationFilter = .nearest
        edge.contentsGravity = .resize
        letters.lineJoin = .round
        for text in [leading, trailing] {
            text.contentsScale = 3
            text.truncationMode = .end
        }
        trailing.alignmentMode = .right
        for layer in [paper, edge, letters, leading, trailing, cover] { addSublayer(layer) }
    }

    override init(layer: Any) { super.init(layer: layer) }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// Staubkante: links dicht, nach rechts immer einzelner werdende Körner
    private static let crumbs: CGImage? = {
        let size = CGSize(width: 40, height: 512)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        var random = SystemRandomNumberGenerator()
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            Theme.paper.setFill()
            for y in 0..<512 {
                for x in 0..<40 {
                    let g = 1 - Double(x) / 39 + 0.16 * sin(Double(y) * 0.2086) + 0.10 * sin(Double(y) * 0.0675 + 1)
                    if g > 0, Double.random(in: 0...1, using: &random) < g * g * 1.02 { context.fill(CGRect(x: x, y: y, width: 1, height: 1)) }
                }
            }
        }.cgImage
    }()

    static func infoFont() -> UIFont { Theme.info }

    private func attributed(_ text: String, _ content: BandContent) -> NSAttributedString {
        NSAttributedString(string: text, attributes: [
            .font: Self.infoFont(),
            .foregroundColor: (content.isInverse ? Theme.paper : Theme.ink).withAlphaComponent(content.isDone ? 0.62 : 1),
        ])
    }

    /// Muss innerhalb von `CATransaction.immediately` laufen.
    func show(_ content: BandContent, in rect: CGRect, pose: Pose = Pose()) {
        frame = CGRect(x: rect.minX, y: rect.minY, width: rect.width + 0.6, height: rect.height + 0.6)
        let isNew = shown?.content != content
        guard isNew || shown?.size != rect.size || shown?.pose != pose else { return }

        if isNew {
            let old = shown?.content
            if old?.leading != content.leading || old?.isInverse != content.isInverse || old?.isDone != content.isDone { leading.string = attributed(content.leading, content) }
            if old?.trailing != content.trailing || old?.isInverse != content.isInverse || old?.isDone != content.isDone { trailing.string = attributed(content.trailing, content) }
            if shownColor != content.color {
                if shownColor != nil, old?.label == content.label {
                    let fade = CABasicAnimation(keyPath: "backgroundColor")
                    fade.fromValue = presentation()?.backgroundColor ?? backgroundColor
                    fade.toValue = content.color.cgColor
                    fade.duration = 0.7
                    fade.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                    add(fade, forKey: "color")
                }
                backgroundColor = content.color.cgColor
                shownColor = content.color
            }
        }
        shown = (content, rect.size, pose)

        let w = Double(rect.width), h = Double(rect.height)
        let closing = smooth(pose.openness * 2.2)
        let lineHeight = Double(Self.infoFont().lineHeight)

        // Sortierter Anteil: Das Band wird von links papierhell.
        let hasLight = content.progress > 0 && !content.isInverse
        paper.isHidden = !hasLight
        edge.isHidden = !hasLight || content.progress >= 1
        if hasLight {
            let crumb = 46.0
            let end = content.progress * (w + (content.progress < 1 ? 0 : crumb))
            paper.opacity = Float(1 - closing)
            edge.opacity = Float(1 - closing)
            paper.frame = CGRect(x: 0, y: 0, width: max(0, end - (content.progress < 1 ? crumb / 2 : 0)) + 0.3, height: h + 0.6)
            let part = min(1, h / (512 * crumb / 40))
            edge.frame = CGRect(x: end - crumb / 2, y: 0, width: crumb, height: h + 0.6)
            edge.contentsRect = CGRect(x: 0, y: 0, width: 1, height: part)
        }

        // Kurze Angaben erscheinen erst, wenn das Band hoch genug ist.
        let padX = min(14, w * 0.06), padY = mix(2, 11, smooth((h - 14) / 60))
        let room = smooth((h - 47 - lineHeight * 0.8) / 20) * (1 - closing)
        let infoAlpha = smooth((room - 0.62) / 0.38)
        let inset = content.topInset * pose.inset * room
        for text in [leading, trailing] {
            text.isHidden = infoAlpha < 0.01
            text.opacity = Float(infoAlpha)
        }
        if infoAlpha >= 0.01 {
            let y = padY - 2.5 + inset
            leading.frame = CGRect(x: padX + 1, y: y, width: w * 0.62 - padX, height: lineHeight + 1)
            trailing.frame = CGRect(x: w * 0.55, y: y, width: w * 0.45 - padX - 1, height: lineHeight + 1)
        }

        cover.isHidden = pose.flood < 0.78
        cover.opacity = Float(smooth((pose.flood - 0.78) / 0.2))
        cover.frame = CGRect(x: 0, y: 0, width: w + 1, height: h + 1)

        let infoHeight = room * (lineHeight + 3.5) + inset
        let area = CGRect(x: padX, y: padY + infoHeight, width: w - 2 * padX, height: h - 2 * padY - infoHeight)
        letters.isHidden = area.height < 1
        guard !letters.isHidden else { return }
        let ink = content.isInverse ? Theme.paper : Theme.ink
        letters.path = StretchType.shared.path(content.label, in: area)
        letters.fillColor = ink.cgColor
        letters.opacity = content.isInverse ? Float(1 - pose.flood) : (content.isDone && pose.openness == 0 ? 0.22 : 1)
        if pose.flood > 0, !content.isInverse {
            letters.strokeColor = ink.cgColor
            letters.lineWidth = pose.flood * pose.flood * w * 0.62
        } else {
            letters.strokeColor = nil
            letters.lineWidth = 0
        }
    }

    /// Bereitet das Band darauf vor, einen anderen Inhalt zu zeigen.
    func reuse() {
        shown = nil
        shownColor = nil
        removeAllAnimations()
    }
}
