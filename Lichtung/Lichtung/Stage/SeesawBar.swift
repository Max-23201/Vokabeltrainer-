import UIKit

/// WEG | BLEIBT. Die Grenze folgt dem Finger, die Buchstaben dehnen sich mit.
final class SeesawBar: UIView {
    var onTap: ((_ direction: Int) -> Void)?

    private let goneArea = CALayer()
    private let stayArea = CALayer()
    private let goneLetters = CAShapeLayer()
    private let stayLetters = CAShapeLayer()
    private let goneInfo = UILabel()
    private let stayInfo = UILabel()
    private let goneButton = UIButton()
    private let stayButton = UIButton()
    private var shown = (balance: Double.nan, size: CGSize.zero, bottom: CGFloat.zero)

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true
        goneArea.backgroundColor = Theme.gone.cgColor
        goneArea.masksToBounds = true
        stayArea.backgroundColor = Theme.light.cgColor
        for letters in [goneLetters, stayLetters] { letters.fillColor = Theme.ink.cgColor }
        layer.addSublayer(stayArea)
        layer.addSublayer(goneArea)
        layer.addSublayer(goneLetters)
        layer.addSublayer(stayLetters)
        for label in [goneInfo, stayInfo] {
            label.font = Theme.info
            label.textColor = Theme.ink
            addSubview(label)
        }
        stayInfo.textAlignment = .right
        goneButton.accessibilityLabel = "Weg"
        goneButton.accessibilityIdentifier = "weg"
        stayButton.accessibilityLabel = "Bleibt"
        stayButton.accessibilityIdentifier = "bleibt"
        goneButton.addAction(UIAction { [weak self] _ in self?.onTap?(-1) }, for: .touchUpInside)
        stayButton.addAction(UIAction { [weak self] _ in self?.onTap?(1) }, for: .touchUpInside)
        addSubview(goneButton)
        addSubview(stayButton)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func setInfo(gone: String, stay: String) {
        goneInfo.text = gone
        stayInfo.text = stay
        goneButton.accessibilityValue = gone
        stayButton.accessibilityValue = stay
    }

    /// `balance`: −1 = WEG füllt fast alles, 1 = BLEIBT füllt fast alles
    func update(balance: Double) {
        let bottom = safeAreaInsets.bottom
        guard bounds.width > 0, shown.balance != balance || shown.size != bounds.size || shown.bottom != bottom else { return }
        shown = (balance, bounds.size, bottom)
        let width = Double(bounds.width), height = Double(bounds.height)
        let split = width * clamp(0.5 - clamp(balance, -1.2, 1.2) * 0.42)
        let line = Double(goneInfo.font.lineHeight)
        let top = 14 + line, letterHeight = height - Double(bottom) - top - 11
        let padLeft = min(14, split * 0.1), padRight = min(14, (width - split) * 0.1)

        CATransaction.immediately {
            goneArea.frame = CGRect(x: 0, y: 0, width: split, height: height)
            stayArea.frame = CGRect(x: split, y: 0, width: width - split, height: height)
            goneLetters.path = StretchType.shared.path("WEG", in: CGRect(x: padLeft, y: top, width: split - 2 * padLeft, height: letterHeight))
            stayLetters.path = StretchType.shared.path("BLEIBT", in: CGRect(x: split + padRight, y: top, width: width - split - 2 * padRight, height: letterHeight))
        }
        goneInfo.alpha = smooth((split - 74) / 40)
        stayInfo.alpha = smooth((width - split - 74) / 40)
        goneInfo.frame = CGRect(x: 15, y: 8, width: max(0, split - 22), height: line)
        stayInfo.frame = CGRect(x: split + 7, y: 8, width: max(0, width - split - 22), height: line)
        goneButton.frame = CGRect(x: 0, y: 0, width: width / 2, height: height)
        stayButton.frame = CGRect(x: width / 2, y: 0, width: width / 2, height: height)
    }
}
