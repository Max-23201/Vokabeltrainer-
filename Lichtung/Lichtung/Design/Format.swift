import Foundation

/// Zahlen und Datumsangaben, wie sie in der App stehen
enum Format {
    private static let locale = Locale(identifier: "de_DE")

    private static let numbers = [0, 1].map { digits in
        let formatter = NumberFormatter()
        formatter.locale = locale
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = digits
        return formatter
    }

    private static func number(_ value: Double, digits: Int) -> String {
        numbers[min(1, digits)].string(from: NSNumber(value: value)) ?? String(value)
    }

    /// Speichergröße, getrennt in Zahl und Einheit (dezimal wie in den iOS-Einstellungen)
    static func sizeParts(_ bytes: Int64) -> (value: String, unit: String) {
        let mb = Double(max(0, bytes)) / 1_000_000
        if bytes > 0, mb < 0.95 { return (number(max(1, mb * 1000), digits: 0), "KB") }
        if mb >= 999.5 {
            let gb = mb / 1000
            return (number(gb, digits: gb < 100 ? 1 : 0), "GB")
        }
        return (number(mb, digits: mb < 99.95 ? 1 : 0), "MB")
    }

    static func size(_ bytes: Int64) -> String {
        let parts = sizeParts(bytes)
        return "\(parts.value) \(parts.unit)"
    }

    static func integer(_ value: Int) -> String { number(Double(value), digits: 0) }

    static func count(_ items: [PhotoItem]) -> String {
        let videos = items.reduce(0) { $0 + ($1.isVideo ? 1 : 0) }
        return count(items.count, videos: videos)
    }

    static func count(_ total: Int, videos: Int = 0) -> String {
        let word: String
        if videos == 0 {
            word = total == 1 ? "Foto" : "Fotos"
        } else if videos == total {
            word = total == 1 ? "Video" : "Videos"
        } else {
            word = "Aufnahmen"
        }
        return "\(integer(total)) \(word)"
    }

    /// Auflösung in Megapixeln
    static func megapixels(_ item: PhotoItem) -> String {
        let value = Double(item.width) * Double(item.height) / 1_000_000
        return "\(number(max(0.1, value), digits: value < 9.95 ? 1 : 0)) MP"
    }

    static func duration(_ seconds: Double) -> String {
        let total = Int(seconds.rounded())
        let hours = total / 3600, minutes = total / 60 % 60, rest = total % 60
        return hours > 0 ? String(format: "%d:%02d:%02d", hours, minutes, rest) : String(format: "%d:%02d", minutes, rest)
    }

    private static func formatter(_ template: String) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.setLocalizedDateFormatFromTemplate(template)
        return formatter
    }

    private static let dayFormatter = formatter("EEEdMMMyyyy")
    private static let timeFormatter = formatter("Hmm")
    private static let monthFormatter = formatter("MMMMyyyy")

    static func moment(_ date: Date) -> String { date < Stacks.firstPhoto ? "Ohne Datum" : "\(dayFormatter.string(from: date)), \(timeFormatter.string(from: date))" }
    static func day(_ date: Date) -> String { date < Stacks.firstPhoto ? "Ohne Datum" : dayFormatter.string(from: date) }
    static func month(_ date: Date) -> String { monthFormatter.string(from: date) }
}
