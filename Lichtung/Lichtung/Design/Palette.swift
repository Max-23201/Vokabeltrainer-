import Foundation

/// Eine Farbe im OKLCH-Raum: Helligkeit, Buntheit, Farbton.
struct Swatch: Equatable, Codable {
    var l: Double
    var c: Double
    var h: Double

    /// Linear in Display P3. Passt der Ton nicht in den Farbraum, sinkt die Buntheit, bis er passt.
    private var linearP3: SIMD3<Double> {
        var chroma = c
        while true {
            let a = chroma * cos(h * .pi / 180), b = chroma * sin(h * .pi / 180)
            let x = pow(l + 0.3963377774 * a + 0.2158037573 * b, 3)
            let y = pow(l - 0.1055613458 * a - 0.0638541728 * b, 3)
            let z = pow(l - 0.0894841775 * a - 1.2914855480 * b, 3)
            let srgb = SIMD3(
                4.0767416621 * x - 3.3077115913 * y + 0.2309699292 * z,
                -1.2684380046 * x + 2.6097574011 * y - 0.3413193965 * z,
                -0.0041960863 * x - 0.7034186147 * y + 1.7076147010 * z
            )
            let p3 = SIMD3(
                0.8224621 * srgb.x + 0.1775380 * srgb.y,
                0.0331941 * srgb.x + 0.9668058 * srgb.y,
                0.0170827 * srgb.x + 0.0723974 * srgb.y + 0.9105199 * srgb.z
            )
            if chroma < 0.005 || (p3.min() > -0.004 && p3.max() < 1.004) { return p3 }
            chroma *= 0.96
        }
    }

    /// Display-P3-Werte zwischen 0 und 1
    var displayP3: (red: Double, green: Double, blue: Double) {
        func encode(_ value: Double) -> Double {
            let v = value <= 0.0031308 ? value * 12.92 : 1.055 * pow(value, 1 / 2.4) - 0.055
            return min(1, max(0, v))
        }
        let v = linearP3
        return (encode(v.x), encode(v.y), encode(v.z))
    }

    /// Wie verschieden zwei Flächen wirken, wenn sie direkt aneinanderstoßen
    func distance(to other: Swatch) -> Double {
        func lab(_ s: Swatch) -> (Double, Double, Double) {
            (s.l, s.c * cos(s.h * .pi / 180), s.c * sin(s.h * .pi / 180))
        }
        let p = lab(self), q = lab(other)
        let dl = (p.0 - q.0) * 1.1, da = p.1 - q.1, db = p.2 - q.2
        return (dl * dl + da * da + db * db).squareRoot()
    }
}

/// Bestimmt die Farbe eines Jahres aus seinen Fotos. Die Töne sind bewusst ruhig, damit die Übersicht übersichtlich bleibt.
enum Palette {
    struct Peak: Codable, Equatable {
        var hue: Double
        var lightness: Double
        var chroma: Double
        var weight: Double
    }

    struct Reading: Codable, Equatable {
        var peaks: [Peak]
        var colorfulness: Double
    }

    static func oklch(_ red: UInt8, _ green: UInt8, _ blue: UInt8) -> Swatch {
        func linear(_ value: UInt8) -> Double {
            let v = Double(value) / 255
            return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
        }
        let r = linear(red), g = linear(green), b = linear(blue)
        let x = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
        let y = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
        let z = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
        let l = 0.2104542553 * x + 0.7936177850 * y - 0.0040720468 * z
        let a = 1.9779984951 * x - 2.4285922050 * y + 0.4505937099 * z
        let c = 0.0259040371 * x + 0.7827717662 * y - 0.8086757660 * z
        let hue = atan2(c, a) * 180 / .pi
        return Swatch(l: l, c: (a * a + c * c).squareRoot(), h: hue < 0 ? hue + 360 : hue)
    }

    /// Farbton-Histogramm über RGBA-Pixel, gewichtet nach Buntheit
    static func read(rgba: [UInt8]) -> Reading {
        var bins = [Double](repeating: 0, count: 36), light = bins, chroma = bins
        var count = 0.0
        for i in stride(from: 0, to: rgba.count - 3, by: 4) {
            let color = oklch(rgba[i], rgba[i + 1], rgba[i + 2])
            count += 1
            if color.l < 0.12 { continue }
            let weight = pow(max(0, color.c - 0.025), 1.15) * (color.l > 0.2 && color.l < 0.97 ? 1 : 0.3)
            let bin = Int(color.h / 10) % 36
            bins[bin] += weight
            light[bin] += color.l * weight
            chroma[bin] += color.c * weight
        }
        func at(_ k: Int) -> Int { (k + 72) % 36 }
        let smoothed = (0..<36).map { k in
            bins[k] + 0.7 * (bins[at(k - 1)] + bins[at(k + 1)]) + 0.25 * (bins[at(k - 2)] + bins[at(k + 2)])
        }
        let top = smoothed.max() ?? 0
        guard top > 0, count > 0 else { return Reading(peaks: [], colorfulness: 0) }

        var peaks: [Peak] = []
        for k in 0..<36 where smoothed[k] >= smoothed[at(k - 1)] && smoothed[k] > smoothed[at(k + 1)] && smoothed[k] > top * 0.12 {
            var w = 0.0, x = 0.0, y = 0.0, l = 0.0, c = 0.0
            for d in -2...2 {
                let q = at(k + d), angle = (Double(q) * 10 + 5) * .pi / 180
                w += bins[q]
                x += bins[q] * cos(angle)
                y += bins[q] * sin(angle)
                l += light[q]
                c += chroma[q]
            }
            guard w > 0 else { continue }
            let hue = atan2(y, x) * 180 / .pi
            peaks.append(Peak(hue: hue < 0 ? hue + 360 : hue, lightness: l / w, chroma: c / w, weight: smoothed[k] / top))
        }
        peaks.sort { $0.weight > $1.weight }
        return Reading(peaks: Array(peaks.prefix(5)), colorfulness: top / count)
    }

    /// Helligkeit, bei der ein Farbton am kräftigsten wirkt
    private static let cusp: [(hue: Double, lightness: Double)] = [
        (0, 0.67), (29, 0.64), (60, 0.77), (85, 0.85), (110, 0.92), (142, 0.85), (165, 0.83),
        (195, 0.86), (230, 0.76), (264, 0.64), (300, 0.66), (328, 0.70), (360, 0.67),
    ]

    private static func cuspLightness(_ hue: Double) -> Double {
        for i in 1..<cusp.count where hue <= cusp[i].hue {
            let a = cusp[i - 1], b = cusp[i]
            return mix(a.lightness, b.lightness, (hue - a.hue) / (b.hue - a.hue))
        }
        return cusp[0].lightness
    }

    private struct Option {
        var color: Swatch
        var score: Double
    }

    private static func options(for reading: Reading) -> [Option] {
        guard !reading.peaks.isEmpty, reading.colorfulness >= 0.0006 else {
            return [Option(color: Swatch(l: 0.87, c: 0.018, h: 80), score: 0), Option(color: Swatch(l: 0.79, c: 0.018, h: 80), score: -0.1)]
        }
        return reading.peaks.flatMap { peak -> [Option] in
            let l = clamp((peak.lightness * 0.45 + 0.42) * 0.4 + cuspLightness(peak.hue) * 0.3 + 0.27, 0.80, 0.89)
            let c = clamp(0.035 + 0.36 * peak.chroma, 0.045, 0.082)
            let score = peak.weight * (0.35 + 5 * peak.chroma)
            return [(0.0, 0.0), (0.06, 0.10), (-0.06, 0.14)].map { shift, cost in
                Option(color: Swatch(l: clamp(l + shift, 0.755, 0.93), c: shift > 0 ? c * 0.82 : c, h: peak.hue), score: score - cost)
            }
        }
    }

    /// Wählt für jedes Jahr eine Farbe aus seinen Fotos, sodass sich benachbarte Schichten klar unterscheiden.
    /// `above` sind bereits feststehende Farben direkt darüber (oberste zuerst).
    static func strata(_ readings: [Reading], above: [Swatch] = []) -> [Swatch] {
        guard !readings.isEmpty else { return [] }
        let fixed = above.suffix(2).map { [Option(color: $0, score: 0)] }
        let choices = fixed + readings.map(options)
        func clash(_ a: Swatch, _ b: Swatch, _ weight: Double) -> Double {
            let d = a.distance(to: b)
            return d < 0.12 ? weight * (1 - d / 0.12) : 0
        }

        // Zustand: (Farbe dieses Jahres, Farbe des Jahres darüber)
        var best: [[Double]] = choices[0].map { [$0.score] }
        var trail: [[[Int]]] = [choices[0].map { _ in [0] }]
        for i in 1..<max(1, choices.count) where i < choices.count {
            let now = choices[i], before = choices[i - 1], earlier = i > 1 ? choices[i - 2] : []
            var score = now.map { _ in [Double](repeating: -.infinity, count: before.count) }
            var from = now.map { _ in [Int](repeating: 0, count: before.count) }
            for (a, option) in now.enumerated() {
                let second = earlier.map { clash(option.color, $0.color, 0.55) }
                for (b, neighbour) in before.enumerated() {
                    let own = option.score - clash(option.color, neighbour.color, 1.7)
                    for (e, value) in best[b].enumerated() {
                        let total = value + own - (second.isEmpty ? 0 : second[e])
                        if total > score[a][b] {
                            score[a][b] = total
                            from[a][b] = e
                        }
                    }
                }
            }
            best = score
            trail.append(from)
        }

        var a = 0, b = 0, top = -Double.infinity
        for (i, row) in best.enumerated() {
            for (j, value) in row.enumerated() where value > top {
                top = value
                a = i
                b = j
            }
        }
        var result = [Swatch](repeating: Swatch(l: 0.8, c: 0, h: 0), count: choices.count)
        for i in stride(from: choices.count - 1, through: 0, by: -1) {
            result[i] = choices[i][a].color
            let e = trail[i][a][b]
            a = b
            b = e
        }
        return Array(result.dropFirst(fixed.count))
    }

    /// Ruhige Farbe, bis die Fotos eines Jahres ausgewertet sind
    static func provisional(year: Int) -> Swatch {
        // Der goldene Winkel legt aufeinanderfolgende Jahre weit auseinander.
        Swatch(l: year % 2 == 0 ? 0.88 : 0.82, c: 0.05, h: (Double(year) * 137.508).truncatingRemainder(dividingBy: 360))
    }

    /// Farbton für den Monat an Stelle `index` von `count` eines aufgeklappten Jahres: dieselbe Farbe, nach unten etwas dunkler
    static func shade(of year: Swatch, index: Int, count: Int) -> Swatch {
        let t = count > 1 ? Double(index) / Double(count - 1) : 0
        return Swatch(l: clamp(year.l + 0.055 - 0.085 * t, 0.68, 0.95), c: year.c * mix(0.55, 0.95, t), h: year.h)
    }
}
