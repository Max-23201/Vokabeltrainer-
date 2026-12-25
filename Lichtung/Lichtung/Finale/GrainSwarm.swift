import Metal
import UIKit

/// Zehntausende Körner, die sich zu Zahlen oder Wörtern sammeln
final class GrainSwarm {
    struct Source {
        var frame: CGRect
        var color: (_ u: Double, _ v: Double) -> SIMD3<Float>
    }

    let buffer: MTLBuffer
    let count: Int
    let grainSize: Double

    private init(buffer: MTLBuffer, count: Int, grainSize: Double) {
        self.buffer = buffer
        self.count = count
        self.grainSize = grainSize
    }

    /// Verteilt die Körner aus `sources` auf die Fläche der Buchstaben in `lines`.
    static func make(renderer: DustRenderer, size: CGSize, lines: [(text: String, rect: CGRect)], sources: [Source], darkens: Bool) -> GrainSwarm? {
        guard !sources.isEmpty, let spots = spots(size: size, lines: lines), !spots.isEmpty else { return nil }
        let area = Double(size.width * size.height)
        let count = Int(clamp(area * 0.125, 26_000, 46_000))
        var values = [Float]()
        values.reserveCapacity(count * 11)
        for i in 0..<count {
            let source = sources[i % sources.count], u = Double.random(in: 0...1), v = Double.random(in: 0...1)
            let spot = spots[(i &* 7919 &+ Int.random(in: 0..<13)) % spots.count]
            var color = source.color(u, v)
            if darkens {
                // Auf hellem Grund müssen auch helle Fotos lesbare Körner ergeben.
                let light = 0.30 * color.x + 0.59 * color.y + 0.11 * color.z
                let factor: Float = light > 0.62 ? 0.62 / light : 1
                color = (SIMD3(repeating: light) + (color - light) * 1.35) * factor
                color = color.clamped(lowerBound: .zero, upperBound: .one)
            }
            values.append(Float(source.frame.minX + u * source.frame.width))
            values.append(Float(source.frame.minY + v * source.frame.height))
            values.append(Float(spot.x) + .random(in: 0...1))
            values.append(Float(spot.y) + .random(in: 0...1))
            values.append(contentsOf: [color.x, color.y, color.z])
            for _ in 0..<4 { values.append(.random(in: 0...1)) }
        }
        guard let buffer = renderer.makeBuffer(values) else { return nil }
        return GrainSwarm(buffer: buffer, count: count, grainSize: (area / 335_000).squareRoot() * 2.5)
    }

    /// Alle Bildpunkte innerhalb der Buchstaben
    private static func spots(size: CGSize, lines: [(text: String, rect: CGRect)]) -> [(x: Int, y: Int)]? {
        let width = Int(size.width), height = Int(size.height)
        guard width > 0, height > 0,
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
                                      bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        let path = CGMutablePath()
        for line in lines { StretchType.shared.add(line.text, in: line.rect, to: path) }
        context.addPath(path)
        context.setFillColor(gray: 1, alpha: 1)
        context.fillPath()
        guard let data = context.data else { return nil }
        let bytes = data.bindMemory(to: UInt8.self, capacity: width * height)
        var result: [(x: Int, y: Int)] = []
        for i in 0..<width * height where bytes[i] > 120 { result.append((i % width, i / width)) }
        return result
    }
}

/// Finger, die durch die Körner fahren. Jede Spur schwingt kurz nach.
struct Wake {
    private var springs = (0..<6).map { _ in Spring(0, stiffness: 26, damping: 7) }
    private var places = [CGPoint](repeating: CGPoint(x: -999, y: -999), count: 6)
    private var next = 0
    private var last = CGPoint(x: -999, y: -999)

    mutating func touch(_ point: CGPoint, isNew: Bool) {
        guard isNew || hypot(point.x - last.x, point.y - last.y) > 14 else { return }
        last = point
        next = (next + 1) % 6
        places[next] = point
        springs[next].value = max(springs[next].value, 0.2)
        springs[next].velocity = 9
    }

    mutating func step(_ dt: Double) {
        for i in springs.indices { springs[i].step(dt) }
    }

    var fingers: [DustRenderer.Finger] { zip(places, springs).map { DustRenderer.Finger(position: $0, strength: $1.value) } }
}
