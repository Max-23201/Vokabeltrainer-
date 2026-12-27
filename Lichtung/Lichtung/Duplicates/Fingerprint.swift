import Foundation

/// Kurzbeschreibung eines Fotos. Damit lassen sich Zehntausende Aufnahmen vergleichen, ohne sie noch einmal zu öffnen.
struct Fingerprint: Equatable, Sendable {
    /// Raster, aus dem der Fingerabdruck entsteht
    static let columns = 36, rows = 32
    /// 6 × 8 Felder mit Helligkeit und zwei Farbwerten
    static let layoutLength = 6 * 8 * 3
    static let sketchLength = 96

    /// Hell-Dunkel-Muster von links nach rechts
    var hash: UInt64 = 0
    var layout: [UInt8] = []
    /// Streuung der Helligkeit. Fast einfarbige Bilder taugen nicht zum Wiedererkennen.
    var contrast: UInt8 = 0
    /// Verdichtete Beschreibung des Motivs. Fehlt, wenn iOS sie nicht liefert oder niemand sie braucht.
    var sketch: [Int8] = []
    /// Ob das Motiv schon einmal beschrieben werden sollte
    var isSketched = false
    /// Schärfe und Gesichter. Wird nur gemessen, wenn es ähnliche Fotos gibt.
    var shot: Shot?

    /// `rgba`: Raster aus `columns` × `rows` Punkten, zeilenweise von oben links
    init?(rgba: [UInt8]) {
        let columns = Self.columns, rows = Self.rows
        guard rgba.count == columns * rows * 4 else { return nil }
        var light = [Double](repeating: 0, count: 9 * 8), cells = [Double](repeating: 0, count: Self.layoutLength)
        var sum = 0.0, squares = 0.0
        for y in 0..<rows {
            for x in 0..<columns {
                let i = (y * columns + x) * 4
                let r = Double(rgba[i]), g = Double(rgba[i + 1]), b = Double(rgba[i + 2])
                let luma = 0.299 * r + 0.587 * g + 0.114 * b
                sum += luma
                squares += luma * luma
                light[y / 4 * 9 + x / 4] += luma / 16
                let cell = (y / 4 * 6 + x / 6) * 3
                cells[cell] += luma / 24
                cells[cell + 1] += (128 + 0.564 * (b - luma)) / 24
                cells[cell + 2] += (128 + 0.713 * (r - luma)) / 24
            }
        }
        for y in 0..<8 {
            for x in 0..<8 {
                // Die kleine Schwelle hält das Muster ruhig, wenn ein Foto verkleinert oder neu gepackt wurde.
                hash = hash << 1 | (light[y * 9 + x] + 1 < light[y * 9 + x + 1] ? 1 : 0)
            }
        }
        layout = cells.map { UInt8(clamp($0.rounded(), 0, 255)) }
        let count = Double(columns * rows), mean = sum / count
        contrast = UInt8(clamp(max(0, squares / count - mean * mean).squareRoot(), 0, 255))
    }

    fileprivate init() {}

    /// Unterschied der Bildaufteilung. 0 = gleich, etwa bis 15 dieselbe Szene, ab 28 ein anderes Motiv.
    func layoutDistance(to other: Fingerprint, ignoringExposure: Bool) -> Double {
        guard layout.count == Self.layoutLength, other.layout.count == Self.layoutLength else { return .infinity }
        return layout.withUnsafeBufferPointer { a in
            other.layout.withUnsafeBufferPointer { b in
                var shift = 0
                if ignoringExposure {
                    for i in stride(from: 0, to: Self.layoutLength, by: 3) { shift += Int(a[i]) - Int(b[i]) }
                    // Eine etwas andere Belichtung zählt nicht, Tag gegen Nacht schon.
                    shift = min(14, max(-14, shift / (Self.layoutLength / 3)))
                }
                var sum = 0
                for i in stride(from: 0, to: Self.layoutLength, by: 3) {
                    sum += abs(Int(a[i]) - Int(b[i]) - shift) + abs(Int(a[i + 1]) - Int(b[i + 1])) + abs(Int(a[i + 2]) - Int(b[i + 2]))
                }
                return Double(sum) / Double(Self.layoutLength / 3)
            }
        }
    }

    /// Unterschied der Motive, 0 bis 2. `nil`, wenn eines davon nicht beschrieben ist.
    func sketchDistance(to other: Fingerprint) -> Double? { Self.distance(sketch, other.sketch) }

    static func distance(_ a: [Int8], _ b: [Int8]) -> Double? {
        guard a.count == sketchLength, b.count == sketchLength else { return nil }
        var dot = 0, own = 0, foreign = 0
        for i in 0..<sketchLength {
            let x = Int(a[i]), y = Int(b[i])
            dot += x * y
            own += x * x
            foreign += y * y
        }
        guard own > 0, foreign > 0 else { return nil }
        let cosine = Double(dot) / (Double(own) * Double(foreign)).squareRoot()
        return max(0, 2 - 2 * cosine).squareRoot()
    }

    /// Verdichtet eine lange Beschreibung auf wenige Werte. Abstände bleiben dabei fast gleich.
    static func sketch(of values: [Float]) -> [Int8] {
        guard !values.isEmpty else { return [] }
        var sums = [Float](repeating: 0, count: sketchLength)
        for (i, value) in values.enumerated() {
            // Fester Zufall: Jeder Wert geht mit Plus oder Minus in jede Summe ein.
            var bits = mixed(UInt64(i) &* 2), more = mixed(UInt64(i) &* 2 &+ 1)
            for k in 0..<sketchLength {
                if k < 64 {
                    sums[k] += bits & 1 == 1 ? value : -value
                    bits >>= 1
                } else {
                    sums[k] += more & 1 == 1 ? value : -value
                    more >>= 1
                }
            }
        }
        let top = sums.reduce(0) { max($0, abs($1)) }
        guard top > 0, top.isFinite else { return [] }
        return sums.map { Int8(($0 / top * 127).rounded()) }
    }

    private static func mixed(_ seed: UInt64) -> UInt64 {
        var z = seed &+ 0x9E37_79B9_7F4A_7C15
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// Wie gut eine Aufnahme gelungen ist
struct Shot: Equatable, Sendable {
    /// Stärke feiner Kanten
    var sharpness: Float = 0
    /// Kantenlänge, bei der die Schärfe gemessen wurde. Verglichen werden nur gleich große Fassungen.
    var side: UInt16 = 0
    /// Zahl der Gesichter
    var faces: UInt8 = 0
    /// Wie gut die Gesichter getroffen sind, 0 bis 1
    var faceScore: Float = 0
    /// Stärke feiner Kanten in den Gesichtern. Scharfer Hintergrund hilft nicht, wenn die Leute verwackelt sind.
    var faceSharpness: Float = 0
}

/// Ein Gesicht, wie es die Bildanalyse von iOS beschreibt
struct FaceLook {
    /// Gesamteindruck laut iOS, 0 bis 1
    var quality = 0.5
    /// Drehung zur Seite und nach oben oder unten, in Bogenmaß
    var yaw = 0.0
    var pitch = 0.0
    /// Höhe der offenen Augen im Verhältnis zu ihrer Breite
    var eyeOpening: Double?
    /// Versatz der Pupille aus der Augenmitte im Verhältnis zur Augenbreite
    var gaze: Double?
    /// Fläche im Bild, 0 bis 1
    var area = 0.0
    /// Lage im Bild als Anteil von Breite und Höhe, gemessen von unten links
    var frame = CGRect.zero

    /// Hoch, wenn die Person in die Kamera schaut und die Augen offen sind
    var score: Double {
        let facing = (1 - smooth(abs(yaw) / 0.9)) * (1 - 0.6 * smooth(abs(pitch) / 0.8))
        let open = eyeOpening.map { smooth(($0 - 0.10) / 0.16) } ?? 0.6
        let looking = gaze.map { 1 - smooth((abs($0) - 0.05) / 0.22) } ?? 0.6
        return clamp(0.30 * clamp(quality) + 0.25 * facing + 0.32 * open + 0.13 * looking)
    }

    /// Vermisst ein Auge anhand seines Umrisses. Die Lage des Kopfes spielt dabei keine Rolle.
    static func eye(outline: [CGPoint], pupil: CGPoint?) -> (opening: Double, gaze: Double?)? {
        guard outline.count >= 4 else { return nil }
        var from = outline[0], to = outline[0], width = 0.0
        for (i, a) in outline.enumerated() {
            for b in outline[(i + 1)...] {
                let distance = hypot(Double(a.x - b.x), Double(a.y - b.y))
                if distance > width { (from, to, width) = (a, b, distance) }
            }
        }
        guard width > 0.5 else { return nil }
        let axis = (x: Double(to.x - from.x) / width, y: Double(to.y - from.y) / width)
        func along(_ p: CGPoint) -> Double { Double(p.x - from.x) * axis.x + Double(p.y - from.y) * axis.y }
        let heights = outline.map { Double($0.y - from.y) * axis.x - Double($0.x - from.x) * axis.y }
        let opening = ((heights.max() ?? 0) - (heights.min() ?? 0)) / width
        return (opening, pupil.map { along($0) / width - 0.5 })
    }

    /// Fasst alle Gesichter eines Fotos zusammen. Große Gesichter zählen mehr, winzige im Hintergrund gar nicht.
    static func summary(_ faces: [FaceLook]) -> (count: Int, score: Double) {
        let largest = faces.map(\.area).max() ?? 0
        let relevant = faces.filter { $0.area > 0.0008 && $0.area > largest * 0.06 }
        let weight = relevant.reduce(0) { $0 + $1.area.squareRoot() }
        guard weight > 0 else { return (0, 0) }
        return (relevant.count, relevant.reduce(0) { $0 + $1.score * $1.area.squareRoot() } / weight)
    }
}

/// Bewahrt die Fingerabdrücke zwischen zwei Starts auf, damit jedes Foto nur einmal untersucht wird.
enum FingerprintFile {
    private static let magic: [UInt8] = Array("LFA1".utf8)
    private static let keyLength = 36
    private static let recordLength = keyLength + 8 + Fingerprint.layoutLength + 2 + Fingerprint.sketchLength + 15

    static func encode(_ prints: [String: Fingerprint]) -> Data {
        var bytes = magic
        bytes.reserveCapacity(4 + prints.count * recordLength)
        for (key, print) in prints {
            let name = Array(key.utf8)
            guard name.count <= keyLength, print.layout.count == Fingerprint.layoutLength else { continue }
            bytes += name
            bytes += [UInt8](repeating: 0, count: keyLength - name.count)
            append(print.hash, to: &bytes)
            bytes += print.layout
            bytes.append(print.contrast)
            bytes.append((print.isSketched ? 1 : 0) | (print.sketch.isEmpty ? 0 : 2) | (print.shot == nil ? 0 : 4))
            bytes += print.sketch.isEmpty ? [UInt8](repeating: 0, count: Fingerprint.sketchLength) : print.sketch.map { UInt8(bitPattern: $0) }
            let shot = print.shot ?? Shot()
            append(shot.sharpness.bitPattern, to: &bytes)
            append(shot.side, to: &bytes)
            bytes.append(shot.faces)
            append(shot.faceScore.bitPattern, to: &bytes)
            append(shot.faceSharpness.bitPattern, to: &bytes)
        }
        return Data(bytes)
    }

    static func decode(_ data: Data) -> [String: Fingerprint] {
        let bytes = [UInt8](data)
        guard bytes.count >= 4, Array(bytes[0..<4]) == magic, (bytes.count - 4) % recordLength == 0 else { return [:] }
        var result: [String: Fingerprint] = [:]
        result.reserveCapacity((bytes.count - 4) / recordLength)
        for start in stride(from: 4, to: bytes.count, by: recordLength) {
            var at = start
            func take(_ count: Int) -> ArraySlice<UInt8> {
                defer { at += count }
                return bytes[at..<at + count]
            }
            func number(_ count: Int) -> UInt64 { take(count).reduce(0) { $0 << 8 | UInt64($1) } }
            let key = String(decoding: take(keyLength).prefix { $0 != 0 }, as: UTF8.self)
            var print = Fingerprint()
            print.hash = number(8)
            print.layout = Array(take(Fingerprint.layoutLength))
            print.contrast = UInt8(number(1))
            let flags = number(1), sketch = take(Fingerprint.sketchLength)
            print.isSketched = flags & 1 != 0
            if flags & 2 != 0 { print.sketch = sketch.map { Int8(bitPattern: $0) } }
            let sharpness = Float(bitPattern: UInt32(number(4))), side = UInt16(number(2)), faces = UInt8(number(1))
            let faceScore = Float(bitPattern: UInt32(number(4))), faceSharpness = Float(bitPattern: UInt32(number(4)))
            if flags & 4 != 0, sharpness.isFinite, faceScore.isFinite, faceSharpness.isFinite {
                print.shot = Shot(sharpness: sharpness, side: side, faces: faces, faceScore: faceScore, faceSharpness: faceSharpness)
            }
            result[key] = print
        }
        return result
    }

    private static func append<Number: FixedWidthInteger>(_ value: Number, to bytes: inout [UInt8]) {
        withUnsafeBytes(of: value.bigEndian) { bytes.append(contentsOf: $0) }
    }
}
