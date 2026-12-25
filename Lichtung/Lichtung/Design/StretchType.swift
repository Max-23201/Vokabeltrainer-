import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Dehnschrift: Text füllt jedes Rechteck randlos aus.
///
/// Grundlage sind Umrisse der variablen Schrift „Anybody“ (SIL Open Font License 1.1) an drei Breiten.
/// Dazwischen wird Punkt für Punkt interpoliert. Buchstaben werden also wirklich schmaler oder breiter
/// gezeichnet und nicht einfach verzerrt. Die Daten liegen in `glyphs.json`.
final class StretchType: @unchecked Sendable {
    enum Element: Equatable {
        case move(CGPoint)
        case line(CGPoint)
        case quad(CGPoint, control: CGPoint)
        case close
    }

    /// Breiten eines Textes an den drei Stützstellen, bezogen auf Versalhöhe 1000.
    struct Metrics {
        var offsets: [SIMD3<Double>]
        var left: SIMD3<Double>
        var width: SIMD3<Double>
    }

    private struct Glyph {
        let advance: SIMD3<Double>
        let ops: [UInt8]
        /// Je Punkt sechs Werte: x0 y0 x1 y1 x2 y2
        let points: [Double]
    }

    private struct File: Decodable {
        struct Entry: Decodable {
            let a: [Double]
            let o: String
            let p: [[Double]]
        }
        let glyphs: [String: Entry]
    }

    static let shared: StretchType = {
        guard let url = Bundle.main.url(forResource: "glyphs", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let type = StretchType(json: data)
        else { fatalError("glyphs.json fehlt im App-Paket") }
        return type
    }()

    private let glyphs: [Character: Glyph]
    private let space: Glyph
    private var cache: [String: Metrics] = [:]
    private let lock = NSLock()

    init?(json: Data) {
        guard let file = try? JSONDecoder().decode(File.self, from: json) else { return nil }
        var table: [Character: Glyph] = [:]
        for (key, entry) in file.glyphs {
            guard let character = key.first, entry.a.count == 3 else { return nil }
            table[character] = Glyph(
                advance: SIMD3(entry.a[0], entry.a[1], entry.a[2]),
                ops: Array(entry.o.utf8),
                points: entry.p.flatMap { $0 }
            )
        }
        guard let space = table[" "] else { return nil }
        self.glyphs = table
        self.space = space
    }

    func contains(_ character: Character) -> Bool { glyphs[character] != nil }

    func metrics(for text: String) -> Metrics {
        lock.lock()
        defer { lock.unlock() }
        if let known = cache[text] { return known }

        var pen = SIMD3<Double>(repeating: 0)
        var offsets: [SIMD3<Double>] = []
        var low = SIMD3<Double>(repeating: .greatestFiniteMagnitude)
        var high = SIMD3<Double>(repeating: -.greatestFiniteMagnitude)
        for character in text {
            let glyph = glyphs[character] ?? space
            offsets.append(pen)
            for index in stride(from: 0, to: glyph.points.count, by: 6) {
                let x = pen + SIMD3(glyph.points[index], glyph.points[index + 2], glyph.points[index + 4])
                low = pointwiseMin(low, x)
                high = pointwiseMax(high, x)
            }
            pen += glyph.advance * (character == " " ? 1 : 0.985)
        }
        let result = Metrics(offsets: offsets, left: low, width: high - low)
        cache[text] = result
        return result
    }

    /// Liefert die Umrisse so, dass `text` genau in `rect` passt (y zeigt nach unten).
    func outline(_ text: String, in rect: CGRect, emit: (Element) -> Void) {
        guard rect.width > 0.5, rect.height > 0.5, !text.isEmpty else { return }
        let metrics = metrics(for: text)
        let ratio = Double(rect.width / rect.height) * 1000

        // t = 0 schmal, 1 normal, 2 breit. Außerhalb davon wird waagerecht skaliert.
        let t: Double
        let scaleX: Double
        if ratio <= metrics.width[0] {
            t = 0
            scaleX = Double(rect.width) / metrics.width[0]
        } else if ratio >= metrics.width[2] {
            t = 2
            scaleX = Double(rect.width) / metrics.width[2]
        } else {
            t = ratio < metrics.width[1]
                ? (ratio - metrics.width[0]) / (metrics.width[1] - metrics.width[0])
                : 1 + (ratio - metrics.width[1]) / (metrics.width[2] - metrics.width[1])
            scaleX = Double(rect.height) / 1000
        }
        let master = t < 1 ? 0 : 1
        let blend = t - Double(master)
        let scaleY = Double(rect.height) / 1000
        let left = metrics.left[master] + (metrics.left[master + 1] - metrics.left[master]) * blend
        let originX = Double(rect.minX), baseline = Double(rect.maxY)

        for (position, character) in text.enumerated() {
            let glyph = glyphs[character] ?? space
            let from = metrics.offsets[position]
            let offset = from[master] + (from[master + 1] - from[master]) * blend - left
            var next = 0
            func point() -> CGPoint {
                let i = next + master * 2
                next += 6
                let x = glyph.points[i] + (glyph.points[i + 2] - glyph.points[i]) * blend
                let y = glyph.points[i + 1] + (glyph.points[i + 3] - glyph.points[i + 1]) * blend
                return CGPoint(x: originX + (offset + x) * scaleX, y: baseline - y * scaleY)
            }
            for op in glyph.ops {
                switch op {
                case UInt8(ascii: "M"): emit(.move(point()))
                case UInt8(ascii: "L"): emit(.line(point()))
                case UInt8(ascii: "Q"):
                    let control = point()
                    emit(.quad(point(), control: control))
                default: emit(.close)
                }
            }
        }
    }

    #if canImport(CoreGraphics)
    func add(_ text: String, in rect: CGRect, to path: CGMutablePath) {
        outline(text, in: rect) { element in
            switch element {
            case .move(let point): path.move(to: point)
            case .line(let point): path.addLine(to: point)
            case .quad(let point, let control): path.addQuadCurve(to: point, control: control)
            case .close: path.closeSubpath()
            }
        }
    }

    func path(_ text: String, in rect: CGRect) -> CGPath {
        let path = CGMutablePath()
        add(text, in: rect, to: path)
        return path
    }
    #endif
}
