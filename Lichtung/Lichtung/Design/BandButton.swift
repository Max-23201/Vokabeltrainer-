import UIKit

/// Randloser Knopf in Dehnschrift
final class BandButton: UIControl {
    var title: String { didSet { if title != oldValue { refresh() } } }
    var leading: String = "" { didSet { leadingLabel.text = leading } }
    var trailing: String = "" { didSet { trailingLabel.text = trailing } }
    /// Ob der Knopf bis unter den Home-Balken reicht
    var coversBottom = true

    private let letters = CAShapeLayer()
    private let leadingLabel = UILabel()
    private let trailingLabel = UILabel()

    init(title: String, color: UIColor) {
        self.title = title
        super.init(frame: .zero)
        backgroundColor = color
        letters.fillColor = Theme.ink.cgColor
        layer.addSublayer(letters)
        for label in [leadingLabel, trailingLabel] {
            label.font = Theme.info
            label.textColor = Theme.ink
            label.adjustsFontForContentSizeCategory = true
            addSubview(label)
        }
        trailingLabel.textAlignment = .right
        isAccessibilityElement = true
        accessibilityTraits = .button
        addTarget(self, action: #selector(pressDown), for: [.touchDown, .touchDragEnter])
        addTarget(self, action: #selector(letGo), for: [.touchUpInside, .touchUpOutside, .touchDragExit, .touchCancel])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var accessibilityLabel: String? {
        get { super.accessibilityLabel ?? title.capitalized }
        set { super.accessibilityLabel = newValue }
    }

    override var accessibilityValue: String? {
        get { [leading, trailing].filter { !$0.isEmpty }.joined(separator: ", ") }
        set {}
    }

    override var isEnabled: Bool { didSet { alpha = isEnabled ? 1 : 0.4 } }

    private func rect(pressed: Bool) -> CGRect {
        let info: CGFloat = leading.isEmpty && trailing.isEmpty ? 14 : 14 + leadingLabel.font.lineHeight
        let bottom = coversBottom ? safeAreaInsets.bottom : 0
        let full = CGRect(x: 14, y: info, width: bounds.width - 28, height: bounds.height - bottom - info - 11)
        // Gedrückt weicht die Schrift nach unten aus und wird dabei breiter gezeichnet.
        return pressed ? CGRect(x: full.minX, y: full.minY + full.height * 0.30, width: full.width, height: full.height * 0.70) : full
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let height = leadingLabel.font.lineHeight
        leadingLabel.frame = CGRect(x: 15, y: 8, width: bounds.width * 0.6, height: height)
        trailingLabel.frame = CGRect(x: bounds.width * 0.6, y: 8, width: bounds.width * 0.4 - 15, height: height)
        refresh()
    }

    override func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()
        setNeedsLayout()
    }

    private func refresh() {
        guard bounds.width > 40, bounds.height > 40 else { return }
        CATransaction.immediately { letters.path = StretchType.shared.path(title, in: rect(pressed: false)) }
    }

    private func bend(pressed: Bool) {
        guard bounds.width > 40 else { return }
        let goal = StretchType.shared.path(title, in: rect(pressed: pressed))
        let animation = CASpringAnimation(keyPath: "path")
        animation.fromValue = letters.presentation()?.path ?? letters.path
        animation.toValue = goal
        animation.stiffness = 420
        animation.damping = pressed ? 34 : 17
        animation.duration = animation.settlingDuration
        letters.add(animation, forKey: "bend")
        CATransaction.immediately { letters.path = goal }
    }

    @objc private func pressDown() { bend(pressed: true) }
    @objc private func letGo() { bend(pressed: false) }
}
