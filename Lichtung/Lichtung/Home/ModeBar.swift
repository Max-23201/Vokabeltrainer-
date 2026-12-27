import UIKit

/// Die beiden Arbeitsweisen der App
enum Mode { case swipe, duplicates }

/// Zwei getrennte Knöpfe am oberen Rand: wischen oder doppelte Fotos aufräumen
final class ModeBar: UIView {
    var onSelect: ((Mode) -> Void)?
    private(set) var mode = Mode.swipe

    let swipe = ModeButton(title: "Wischen", picture: ModePicture.swipe, identifier: "modus-wischen")
    let duplicates = ModeButton(title: "Doppelte", picture: ModePicture.duplicates, identifier: "modus-doppelte")

    static let buttonHeight: CGFloat = 62
    /// Gesamte Höhe unterhalb der Statusleiste
    static let height: CGFloat = buttonHeight + 16

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = Theme.paper
        swipe.addAction(UIAction { [weak self] _ in self?.onSelect?(.swipe) }, for: .touchUpInside)
        duplicates.addAction(UIAction { [weak self] _ in self?.onSelect?(.duplicates) }, for: .touchUpInside)
        addSubview(swipe)
        addSubview(duplicates)
        select(.swipe, animated: false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        let margin: CGFloat = 14, gap: CGFloat = 10, width = (bounds.width - 2 * margin - gap) / 2, y = bounds.height - Self.buttonHeight - 11
        for (button, x) in [(swipe, margin), (duplicates, margin + width + gap)] {
            button.bounds.size = CGSize(width: width, height: Self.buttonHeight)
            button.center = CGPoint(x: x + width / 2, y: y + Self.buttonHeight / 2)
        }
    }

    func select(_ mode: Mode, animated: Bool) {
        self.mode = mode
        let changes = {
            self.swipe.isSelected = mode == .swipe
            self.duplicates.isSelected = mode == .duplicates
        }
        if animated { UIView.animate(withDuration: 0.25, delay: 0, options: .allowUserInteraction, animations: changes) } else { changes() }
    }
}

final class ModeButton: UIControl {
    /// Kleine zweite Zeile, zum Beispiel wie viele Fotos es sind
    var detail = "" { didSet { if detail != oldValue { detailLabel.text = detail; accessibilityValue = detail; setNeedsLayout() } } }

    private let titleLabel = UILabel()
    private let detailLabel = UILabel()
    private let picture = UIImageView()

    init(title: String, picture image: UIImage, identifier: String) {
        super.init(frame: .zero)
        layer.cornerRadius = 19
        layer.cornerCurve = .continuous
        picture.image = image
        picture.contentMode = .scaleAspectFit
        titleLabel.text = title
        titleLabel.font = Theme.text(17, .bold, max: 20)
        detailLabel.font = Theme.text(12, .medium, max: 14)
        for label in [titleLabel, detailLabel] {
            label.adjustsFontSizeToFitWidth = true
            label.minimumScaleFactor = 0.7
            addSubview(label)
        }
        addSubview(picture)
        isAccessibilityElement = true
        accessibilityLabel = title
        accessibilityIdentifier = identifier
        addTarget(self, action: #selector(pressDown), for: [.touchDown, .touchDragEnter])
        addTarget(self, action: #selector(letGo), for: [.touchUpInside, .touchUpOutside, .touchDragExit, .touchCancel])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isSelected: Bool {
        didSet {
            backgroundColor = isSelected ? Theme.ink : Theme.ink.withAlphaComponent(0.075)
            titleLabel.textColor = isSelected ? Theme.paper : Theme.ink
            detailLabel.textColor = (isSelected ? Theme.paper : Theme.ink).withAlphaComponent(0.68)
            accessibilityTraits = isSelected ? [.button, .selected] : .button
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let side: CGFloat = 42
        picture.frame = CGRect(x: 10, y: (bounds.height - side) / 2, width: side, height: side)
        let x = picture.frame.maxX + 9, width = bounds.width - x - 10
        let title = titleLabel.font.lineHeight, line = detail.isEmpty ? 0 : detailLabel.font.lineHeight, y = (bounds.height - title - line) / 2
        titleLabel.frame = CGRect(x: x, y: y, width: width, height: title)
        detailLabel.frame = CGRect(x: x, y: y + title, width: width, height: line)
    }

    private func scale(to value: CGFloat) {
        UIView.animate(springDuration: 0.35, bounce: 0.35, options: [.allowUserInteraction, .beginFromCurrentState]) {
            self.transform = CGAffineTransform(scaleX: value, y: value)
        }
    }

    @objc private func pressDown() { scale(to: 0.95) }
    @objc private func letGo() { scale(to: 1) }
}

/// Kleine gezeichnete Bilder für die beiden Arbeitsweisen
enum ModePicture {
    /// Ein Foto, das nach links zerfällt
    static let swipe = draw(42, paintSwipe)
    /// Drei gleiche Fotos, das vorderste ist ausgewählt
    static let duplicates = draw(42, paintDuplicates)

    static func draw(_ side: CGFloat, _ body: (CGContext) -> Void) -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).image { context in
            context.cgContext.scaleBy(x: side / 42, y: side / 42)
            body(context.cgContext)
        }
    }

    /// Ein kleines Landschaftsbild mit hellem Rand
    private static func photo(_ rect: CGRect, in context: CGContext) {
        let card = UIBezierPath(roundedRect: rect, cornerRadius: 5)
        UIColor.white.setFill()
        card.fill()
        context.saveGState()
        let inner = rect.insetBy(dx: 2, dy: 2)
        UIBezierPath(roundedRect: inner, cornerRadius: 3.4).addClip()
        landscape(inner, in: context)
        context.restoreGState()
        UIColor.black.withAlphaComponent(0.22).setStroke()
        card.lineWidth = 0.6
        card.stroke()
    }

    /// Himmel, Sonne und zwei Hügel. Gezeichnet für etwa 21 × 28 Punkte.
    static func landscape(_ inner: CGRect, in context: CGContext) {
        Swatch(l: 0.80, c: 0.075, h: 232).uiColor.setFill()
        context.fill(inner)
        Swatch(l: 0.90, c: 0.11, h: 88).uiColor.setFill()
        context.fillEllipse(in: CGRect(x: inner.maxX - 9.5, y: inner.minY + 3.5, width: 6, height: 6))
        Swatch(l: 0.62, c: 0.09, h: 155).uiColor.setFill()
        context.fillEllipse(in: CGRect(x: inner.minX - 7, y: inner.maxY - 10, width: 25, height: 22))
        Swatch(l: 0.50, c: 0.08, h: 160).uiColor.setFill()
        context.fillEllipse(in: CGRect(x: inner.minX + 7, y: inner.maxY - 6.5, width: 27, height: 20))
    }

    static func paintSwipe(_ context: CGContext) {
        context.saveGState()
        context.translateBy(x: 25, y: 21)
        context.rotate(by: -0.14)
        photo(CGRect(x: -12.5, y: -16, width: 25, height: 32), in: context)
        // Der linke Rand ist schon abgebröckelt.
        context.setBlendMode(.clear)
        for (x, y, size) in [(-13.5, -8.0, 4.0), (-13.5, -1, 6), (-13.5, 6, 5), (-9, 2, 3), (-10, -5.5, 2.5), (-13.5, 11.5, 3)] {
            context.fill(CGRect(x: x, y: y, width: size, height: size))
        }
        context.restoreGState()
        Theme.gone.setFill()
        for (x, y, size) in [(8.5, 15.0, 3.4), (5.5, 21.5, 4), (9, 27.5, 3), (2.5, 16.5, 2.4), (1, 24, 2), (4.8, 30.5, 2)] {
            context.fill(CGRect(x: x, y: y, width: size, height: size))
        }
    }

    static func paintDuplicates(_ context: CGContext) {
        for (x, y, angle, alpha) in [(27.0, 17.5, 0.20, 0.55), (22.0, 19.5, 0.06, 0.8), (17.0, 22.0, -0.08, 1.0)] {
            context.saveGState()
            context.setAlpha(alpha)
            context.beginTransparencyLayer(auxiliaryInfo: nil)
            context.translateBy(x: x, y: y)
            context.rotate(by: angle)
            photo(CGRect(x: -11.5, y: -15, width: 23, height: 30), in: context)
            context.endTransparencyLayer()
            context.restoreGState()
        }
        let badge = CGRect(x: 23.5, y: 26, width: 15, height: 15)
        Theme.light.setFill()
        context.fillEllipse(in: badge)
        let check = UIBezierPath()
        check.move(to: CGPoint(x: badge.minX + 4, y: badge.midY + 0.3))
        check.addLine(to: CGPoint(x: badge.minX + 6.7, y: badge.midY + 3))
        check.addLine(to: CGPoint(x: badge.maxX - 3.9, y: badge.midY - 2.7))
        check.lineWidth = 2
        check.lineCapStyle = .round
        check.lineJoinStyle = .round
        Theme.ink.setStroke()
        check.stroke()
    }
}
