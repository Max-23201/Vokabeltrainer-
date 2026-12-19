import SwiftUI
import WidgetKit

// MARK: - Schrift

enum GlassTypography {
    /// PostScript-Name der mitgelieferten Schreibschrift (Ms Madi, SIL OFL 1.1).
    static let scriptFontName = "MsMadi-Regular"

    /// Vertikale Lage der Glyphen innerhalb der Textzeile, in em.
    /// Ms Madi: Ascender 0.90, Descender 0.42 → Zeilenmitte bei 0.66 em.
    static let lineCenter: CGFloat = 0.66
    static let baseline: CGFloat = 0.90
}

/// Weiße, dünne Schreibschrift mit leichtem Glanz wie in der Vorlage.
struct ScriptText: View {
    let text: String
    let size: CGFloat

    init(_ text: String, size: CGFloat) {
        self.text = text
        self.size = size
    }

    var body: some View {
        Text(text)
            .font(.custom(GlassTypography.scriptFontName, fixedSize: size))
            .foregroundStyle(.white)
            .lineLimit(1)
            .minimumScaleFactor(0.55)
            .shadow(color: .white.opacity(0.35), radius: size * 0.045)
    }
}

// MARK: - Liquid-Glass-Hintergrund

/// Hintergrund im Vollfarb-Modus: mattiertes, dunkelgraues Glas mit
/// feiner Lichtkante. Im iOS-26-Modus „Klar“ bzw. „Getönt“ ersetzt das
/// System diesen Hintergrund automatisch durch echtes Liquid Glass.
struct GlassBackground: View {
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(white: 0.40), Color(white: 0.31)],
                startPoint: .top,
                endPoint: .bottom
            )

            // Weiche, unscharfe Hell-Dunkel-Flecken wie bei mattiertem Glas.
            RadialGradient(
                colors: [.white.opacity(0.13), .clear],
                center: UnitPoint(x: 0.78, y: 0.12),
                startRadius: 0,
                endRadius: 150
            )
            RadialGradient(
                colors: [.black.opacity(0.20), .clear],
                center: UnitPoint(x: 0.22, y: 0.72),
                startRadius: 0,
                endRadius: 130
            )
            RadialGradient(
                colors: [.white.opacity(0.07), .clear],
                center: UnitPoint(x: 0.95, y: 0.95),
                startRadius: 0,
                endRadius: 110
            )

            // Glanz an der Oberkante.
            LinearGradient(
                colors: [.white.opacity(0.16), .white.opacity(0.0)],
                startPoint: .top,
                endPoint: UnitPoint(x: 0.5, y: 0.45)
            )

            // Lichtkante.
            ContainerRelativeShape()
                .strokeBorder(
                    LinearGradient(
                        colors: [.white.opacity(0.55), .white.opacity(0.10), .white.opacity(0.30)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1
                )
        }
    }
}
