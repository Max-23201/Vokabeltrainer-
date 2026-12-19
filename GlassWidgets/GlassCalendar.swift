import Foundation

/// Datums- und Zeitlogik der Glas-Widgets.
///
/// Zeitzone und Kalender folgen immer den aktuellen Geräteeinstellungen,
/// die Wochentage werden aber bewusst auf Englisch ausgegeben.
enum GlassCalendar {

    /// Gregorianischer Kalender in der aktuellen Zeitzone des Geräts.
    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = .autoupdatingCurrent
        calendar.timeZone = .autoupdatingCurrent
        return calendar
    }

    /// Anzahl der Tage, die in der Kalenderzeile vor dem heutigen Tag stehen
    /// (wie in der Vorlage: 15 16 (17) 18 19 20 21).
    static let leadingDays = 2

    /// Anzahl der Tage in der Kalenderzeile.
    static let visibleDays = 7

    // MARK: - Text

    /// Uhrzeit im 24-Stunden-Format, z. B. „17:23“.
    static func digitalTime(for date: Date, calendar: Calendar = calendar) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "de_DE")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }

    /// Englischer Wochentag, z. B. „Monday“.
    static func weekdayName(for date: Date, calendar: Calendar = calendar) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "EEEE"
        return formatter.string(from: date)
    }

    // MARK: - Kalenderzeile

    struct Day: Identifiable, Hashable {
        /// Abstand zu heute in Tagen (0 = heute).
        let id: Int
        let number: Int
        var isToday: Bool { id == 0 }
    }

    /// Sieben aufeinanderfolgende Tage rund um `date`.
    /// Monats- und Jahreswechsel ergeben sich direkt aus dem Kalender
    /// (z. B. 30 31 (1) 2 3 4 5).
    static func days(around date: Date, calendar: Calendar = calendar) -> [Day] {
        let today = calendar.startOfDay(for: date)
        return (0..<visibleDays).compactMap { index in
            let offset = index - leadingDays
            guard let day = calendar.date(byAdding: .day, value: offset, to: today) else { return nil }
            return Day(id: offset, number: calendar.component(.day, from: day))
        }
    }

    // MARK: - Analoge Uhr

    /// Zeigerwinkel in Grad, im Uhrzeigersinn ab 12 Uhr.
    static func handAngles(for date: Date, calendar: Calendar = calendar) -> (hour: Double, minute: Double) {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        let hour = Double((parts.hour ?? 0) % 12)
        let minute = Double(parts.minute ?? 0)
        return (hour: hour * 30 + minute * 0.5, minute: minute * 6)
    }

    // MARK: - Timeline-Hilfen

    /// Beginn der aktuellen Minute.
    static func startOfMinute(for date: Date, calendar: Calendar = calendar) -> Date {
        calendar.dateInterval(of: .minute, for: date)?.start ?? date
    }
}
