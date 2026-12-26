import Foundation

/// Ein Stapel Fotos, also ein Band auf der Startseite
final class Stack {
    enum Kind: Hashable {
        case month(Int)
        /// Aufnahmen ohne brauchbares Datum
        case undated
        case today, recent, random, screens, videos, large
    }

    let kind: Kind
    /// kurzer Name in Dehnschrift
    let label: String
    /// ausgeschriebener Name für Texte und VoiceOver
    let name: String
    let items: [PhotoItem]
    var color: Swatch?

    init(kind: Kind, label: String, name: String, items: [PhotoItem], color: Swatch? = nil) {
        self.kind = kind
        self.label = label
        self.name = name
        self.items = items
        self.color = color
    }

    var openItems: [PhotoItem] { items.filter { $0.verdict == .open } }
    var openCount: Int { items.reduce(0) { $0 + ($1.verdict == .open ? 1 : 0) } }
}

/// Teilt die Mediathek in Stapel auf
enum Stacks {
    static let monthLabels = ["JAN", "FEB", "MÄR", "APR", "MAI", "JUN", "JUL", "AUG", "SEP", "OKT", "NOV", "DEZ"]

    /// Die App zählt immer zwölf Monate, auch wenn auf dem iPhone ein anderer Kalender eingestellt ist.
    static var gregorian: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        return calendar
    }

    /// Älter ist kein Foto. Frühere Angaben stammen aus beschädigten Dateien.
    static let firstPhoto = Date(timeIntervalSince1970: -4_544_000_000)

    /// `items` muss absteigend nach Datum sortiert sein.
    static func months(_ items: [PhotoItem], calendar: Calendar = gregorian) -> [Stack] {
        var result: [Stack] = []
        var start = 0
        // Aufnahmen ohne brauchbares Datum stehen am Ende der Liste und bekommen einen eigenen Stapel.
        let dated = slice(items, in: DateInterval(start: firstPhoto, end: .distantFuture)).endIndex
        while start < dated {
            let date = items[start].date
            guard let interval = calendar.dateInterval(of: .month, for: date) else { break }
            var end = start + 1
            while end < dated, items[end].date >= interval.start { end += 1 }
            let parts = calendar.dateComponents([.year, .month], from: date)
            let year = parts.year ?? 0, month = (parts.month ?? 1) - 1
            let short = String(format: "%02d", ((year % 100) + 100) % 100)
            result.append(Stack(
                kind: .month(year * 12 + month),
                label: "\(monthLabels[month]) \(short)",
                name: Format.month(date),
                items: Array(items[start..<end]),
                color: Palette.seasonal(month: month)
            ))
            start = end
        }
        if start < items.count {
            result.append(Stack(kind: .undated, label: "OHNE DATUM", name: "Ohne Datum", items: Array(items[start...]), color: Swatch(l: 0.80, c: 0.018, h: 80)))
        }
        return result
    }

    static func largest(_ items: [PhotoItem]) -> Stack {
        Stack(kind: .large, label: "GROSS", name: "Größte Dateien", items: Array(items.sorted { $0.bytes > $1.bytes }.prefix(30)))
    }

    /// Aufnahmen vom selben Tag in früheren Jahren
    static func today(_ items: [PhotoItem], now: Date, calendar: Calendar = gregorian) -> [PhotoItem] {
        let today = calendar.dateComponents([.year, .month, .day], from: now)
        guard let year = today.year, let oldest = items.last?.date else { return [] }
        var result: [PhotoItem] = []
        var back = 1
        while back < 200 {
            var day = today
            day.year = year - back
            back += 1
            guard let date = calendar.date(from: day) else { continue }
            guard let interval = calendar.dateInterval(of: .day, for: date) else { continue }
            if interval.end < oldest { break }
            // Der 29. Februar fällt in anderen Jahren auf den 1. März. Das gilt nicht als derselbe Tag.
            guard calendar.component(.day, from: date) == today.day else { continue }
            result += slice(items, in: interval)
        }
        return result
    }

    /// Binäre Suche in der absteigend sortierten Liste
    static func slice(_ items: [PhotoItem], in interval: DateInterval) -> ArraySlice<PhotoItem> {
        func firstIndex(where isPast: (Date) -> Bool) -> Int {
            var low = 0, high = items.count
            while low < high {
                let middle = (low + high) / 2
                if isPast(items[middle].date) { high = middle } else { low = middle + 1 }
            }
            return low
        }
        let from = firstIndex { $0 < interval.end }
        let to = firstIndex { $0 < interval.start }
        return items[from..<max(from, to)]
    }

    static func special(_ items: [PhotoItem], now: Date, calendar: Calendar = gregorian,
                        shuffle: ([PhotoItem]) -> [PhotoItem] = { $0.shuffled() }) -> [Stack] {
        let candidates: [Stack] = [
            Stack(kind: .today, label: "HEUTE", name: "An diesem Tag", items: today(items, now: now, calendar: calendar)),
            Stack(kind: .recent, label: "NEU", name: "Zuletzt aufgenommen", items: Array(items.prefix(40))),
            Stack(kind: .random, label: "ZUFALL", name: "Zufällige Auswahl", items: Array(shuffle(items.filter { $0.verdict == .open }).prefix(25))),
            Stack(kind: .screens, label: "SCREENS", name: "Bildschirmfotos", items: items.filter(\.isScreenshot)),
            Stack(kind: .videos, label: "VIDEOS", name: "Videos", items: items.filter(\.isVideo)),
            largest(items),
        ]
        return candidates.filter { !$0.items.isEmpty }
    }
}
