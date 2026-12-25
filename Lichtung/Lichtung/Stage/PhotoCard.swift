import CoreGraphics
import Foundation

/// Ein Foto auf der Bühne mit allem, was sich daran bewegt
final class PhotoCard {
    let item: PhotoItem
    let seed = Double.random(in: 0...40)
    /// 0 = liegt im Stapel, 1 = liegt oben
    var rise = Spring(0, stiffness: 170, damping: 19)
    var x = Spring(0, stiffness: 230, damping: 24)
    var y = Spring(0, stiffness: 230, damping: 24)
    var zoom = Spring(1, stiffness: 260, damping: 26)
    /// 0 = heil, 1 = Staub
    var dust = 0.0
    /// Ob das Foto oben oder unten angefasst wurde. Davon hängt ab, wohin es kippt.
    var grip = 1.0

    /// Zeitpunkt, seit dem sich das Foto wieder zusammensetzt
    var healsSince: Double?
    /// Antippen von WEG oder BLEIBT zieht das Foto kurz an, bevor es entschieden ist.
    var nudge: (direction: Int, start: Double)?

    // Nach der Entscheidung
    var decision = 0
    var decidedAt = 0.0
    var speed = 0.0

    init(_ item: PhotoItem) { self.item = item }

    var isAtRest: Bool { x.isAtRest && y.isAtRest && rise.isAtRest && zoom.isAtRest && healsSince == nil && nudge == nil }

    /// Wie weit das Foto zerfällt, wenn der Finger es um `d` Wischbreiten zieht
    static func dust(forPull d: Double) -> Double { d >= 0 ? 0 : smooth((-d - 0.10) / 1.15) * 0.50 }
}
