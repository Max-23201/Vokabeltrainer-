import UIKit

enum Theme {
    static let ink = UIColor(red: 0x0B / 255, green: 0x0B / 255, blue: 0x0C / 255, alpha: 1)
    static let paper = UIColor(red: 0xFB / 255, green: 0xFA / 255, blue: 0xF7 / 255, alpha: 1)
    /// WEG
    static let gone = UIColor(displayP3Red: 1.0, green: 0.33, blue: 0.19, alpha: 1)
    /// BLEIBT
    static let light = UIColor(displayP3Red: 1.0, green: 0.945, blue: 0.74, alpha: 1)

    /// Kleine Texte in der Systemschrift. Wachsen mit der eingestellten Textgröße, aber nur so weit, wie Platz ist.
    static func text(_ size: CGFloat, _ weight: UIFont.Weight = .regular, max: CGFloat? = nil) -> UIFont {
        UIFontMetrics(forTextStyle: .footnote).scaledFont(for: .systemFont(ofSize: size, weight: weight), maximumPointSize: max ?? size * 1.45)
    }

    static var info: UIFont { text(13, .semibold, max: 18) }

    /// Höhe der randlosen Knöpfe am unteren Rand, ohne den Bereich des Home-Balkens
    static func bandHeight(in height: CGFloat) -> CGFloat { min(112, Swift.max(88, height * 0.128)).rounded() }
}

extension Swatch {
    var uiColor: UIColor {
        let c = displayP3
        return UIColor(displayP3Red: c.red, green: c.green, blue: c.blue, alpha: 1)
    }
}

enum Motion {
    /// Auf Wunsch ohne Staub, Linse und Überflutung
    static var isReduced: Bool { UIAccessibility.isReduceMotionEnabled }
}

/// Zeitangaben für ein Bild
struct Beat {
    let now: Double
    let dt: Double
}

extension CATransaction {
    /// Ändert Ebenen ohne die üblichen Überblendungen.
    static func immediately(_ changes: () -> Void) {
        begin()
        setDisableActions(true)
        changes()
        commit()
    }
}
