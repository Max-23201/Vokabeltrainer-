import UIKit

/// Runde Knöpfe in der Kopfzeile. Ab iOS 26 aus Glas.
enum RoundButton {
    static func style(_ button: UIButton, symbol: String, label: String, identifier: String) {
        var style = base()
        style.image = UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 18, weight: .semibold))
        style.baseForegroundColor = .white
        style.cornerStyle = .capsule
        style.contentInsets = .zero
        button.configuration = style
        button.overrideUserInterfaceStyle = .dark
        button.accessibilityLabel = label
        button.accessibilityIdentifier = identifier
    }

    private static func base() -> UIButton.Configuration {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) { return .glass() }
        #endif
        var plain = UIButton.Configuration.gray()
        plain.background.backgroundColor = UIColor.white.withAlphaComponent(0.14)
        return plain
    }
}
