import Foundation

enum Verdict: UInt8 {
    /// noch nicht entschieden
    case open
    /// bleibt in der Mediathek
    case keep
    /// zum Löschen vorgemerkt
    case drop
}

/// Ein Foto oder Video der Mediathek. Bewusst ohne PhotoKit, damit sich die Logik einzeln testen lässt.
final class PhotoItem: Hashable, @unchecked Sendable {
    /// `PHAsset.localIdentifier`
    let id: String
    /// Kurzform der Kennung, unter der Entscheidungen gespeichert werden
    let key: String
    let date: Date
    let width: Int
    let height: Int
    let duration: Double
    let isVideo: Bool
    let isScreenshot: Bool
    let isFavorite: Bool

    var bytes: Int64
    var isMeasured = false
    var verdict: Verdict = .open

    init(id: String, date: Date, width: Int, height: Int, duration: Double = 0, isVideo: Bool = false,
         isScreenshot: Bool = false, isFavorite: Bool = false, bytes: Int64? = nil) {
        self.id = id
        self.key = String(id.prefix(36))
        self.date = date
        self.width = max(1, width)
        self.height = max(1, height)
        self.duration = duration.isFinite ? max(0, duration) : 0
        self.isVideo = isVideo
        self.isScreenshot = isScreenshot
        self.isFavorite = isFavorite
        self.bytes = bytes ?? Self.estimate(width: width, height: height, duration: duration, isVideo: isVideo, isScreenshot: isScreenshot)
        self.isMeasured = bytes != nil
    }

    /// Grobe Schätzung, bis die echte Dateigröße gelesen ist
    static func estimate(width: Int, height: Int, duration: Double, isVideo: Bool, isScreenshot: Bool) -> Int64 {
        let pixels = Double(width) * Double(height)
        if isVideo { return Int64(pixels * 0.42 * (duration.isFinite ? clamp(duration, 1, 86_400) : 1)) }
        return Int64(pixels * (isScreenshot ? 0.30 : 0.17))
    }

    static func == (a: PhotoItem, b: PhotoItem) -> Bool { a === b }
    func hash(into hasher: inout Hasher) { hasher.combine(ObjectIdentifier(self)) }
}

struct Tally: Equatable {
    var count = 0
    var videos = 0
    var open = 0
    var bytes: Int64 = 0

    static func + (a: Tally, b: Tally) -> Tally {
        Tally(count: a.count + b.count, videos: a.videos + b.videos, open: a.open + b.open, bytes: a.bytes + b.bytes)
    }
}

extension Collection where Element == PhotoItem {
    var totalBytes: Int64 { reduce(0) { $0 + $1.bytes } }

    /// Alles Zählbare in einem Durchgang
    var tally: Tally {
        reduce(into: Tally()) { sum, item in
            sum.count += 1
            sum.bytes += item.bytes
            if item.isVideo { sum.videos += 1 }
            if item.verdict == .open { sum.open += 1 }
        }
    }
}
