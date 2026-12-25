import Foundation

/// Linse der Startseite: Der Inhalt liegt wie auf einer Trommel.
/// In der Mitte ist alles groß, zum oberen und unteren Rand hin werden die Bänder flacher.
struct Lens {
    var height: Double
    /// Stärke am oberen und unteren Rand (0 bis 1). Am Anfang und Ende der Liste ist die Trommel flach.
    var top: Double
    var bottom: Double
    /// Nachschwingen beim Scrollen, in Punkten
    var wobble: Double

    init(height: Double, offset: Double, contentHeight: Double, wobble: Double, isFlat: Bool) {
        self.height = height
        let start = max(0, offset)
        let rest = max(0, contentHeight - height - start)
        top = isFlat ? 0 : smooth(start / 170)
        bottom = isFlat ? 0 : smooth(rest / 170)
        self.wobble = isFlat ? 0 : wobble
    }

    /// Bildet eine Position der flachen Liste (0 = Oberkante des Bildschirms) auf den Bildschirm ab.
    func map(_ position: Double) -> Double {
        let y = position - height / 2
        let radius = height * 0.60
        let curved = radius * sin(clamp(y / radius, -.pi / 2, .pi / 2))
        var v = y + (curved - y) * (y < 0 ? top : bottom)
        if abs(v) < height / 2 { v += wobble * cos(.pi * v / height) }
        return v + height / 2
    }
}
