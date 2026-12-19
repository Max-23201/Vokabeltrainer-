import SwiftUI
import WidgetKit

// MARK: - Timeline

struct ClockEntry: TimelineEntry {
    let date: Date
}

struct ClockProvider: TimelineProvider {
    /// Einträge pro Timeline: einer pro Minute für die nächste Stunde.
    /// Danach erstellt WidgetKit eine neue Timeline (≈ 24 Aktualisierungen
    /// pro Tag, deutlich innerhalb des iOS-Budgets). Dabei werden auch
    /// Zeitzonenwechsel spätestens nach einer Stunde übernommen.
    private let minutesPerTimeline = 60

    func placeholder(in context: Context) -> ClockEntry {
        ClockEntry(date: .now)
    }

    func getSnapshot(in context: Context, completion: @escaping (ClockEntry) -> Void) {
        completion(ClockEntry(date: .now))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ClockEntry>) -> Void) {
        let calendar = GlassCalendar.calendar
        let firstMinute = GlassCalendar.startOfMinute(for: .now, calendar: calendar)
        let entries = (0..<minutesPerTimeline).compactMap { offset in
            calendar.date(byAdding: .minute, value: offset, to: firstMinute).map(ClockEntry.init)
        }
        completion(Timeline(entries: entries, policy: .atEnd))
    }
}

// MARK: - Ansicht

struct GlassClockWidgetView: View {
    let entry: ClockEntry

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let height = geo.size.height
            let side = min(width, height)
            let fontSize = side * 0.285
            let clockSize = side * 0.555

            ZStack {
                // Digitale Uhrzeit: Glyphenmitte bei ~20 % der Höhe.
                ScriptText(GlassCalendar.digitalTime(for: entry.date), size: fontSize)
                    .frame(width: width * 0.86)
                    .position(x: width / 2, y: height * 0.205 + fontSize * 0.04)

                AnalogClockFace(date: entry.date)
                    .frame(width: clockSize, height: clockSize)
                    .position(x: width / 2, y: height * 0.66)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(entry.date, style: .time))
        .containerBackground(for: .widget) {
            GlassBackground()
        }
    }
}

// MARK: - Analoge Uhr

struct AnalogClockFace: View {
    let date: Date

    var body: some View {
        GeometryReader { geo in
            let diameter = min(geo.size.width, geo.size.height)
            let radius = diameter / 2
            let angles = GlassCalendar.handAngles(for: date)

            ZStack {
                ClockTicks(kind: .minute)
                    .stroke(.white.opacity(0.55), style: StrokeStyle(lineWidth: max(0.6, radius * 0.012)))
                ClockTicks(kind: .hour)
                    .stroke(.white.opacity(0.95), style: StrokeStyle(lineWidth: radius * 0.026, lineCap: .round))
                ClockTicks(kind: .quarter)
                    .stroke(.white, style: StrokeStyle(lineWidth: radius * 0.034, lineCap: .round))

                ClockHand(length: 0.56)
                    .stroke(.white, style: StrokeStyle(lineWidth: radius * 0.045, lineCap: .round))
                    .rotationEffect(.degrees(angles.hour))
                ClockHand(length: 0.80)
                    .stroke(.white, style: StrokeStyle(lineWidth: radius * 0.032, lineCap: .round))
                    .rotationEffect(.degrees(angles.minute))

                Circle()
                    .fill(.white)
                    .frame(width: radius * 0.12, height: radius * 0.12)
            }
            .frame(width: diameter, height: diameter)
            .shadow(color: .white.opacity(0.25), radius: radius * 0.03)
            .position(x: geo.size.width / 2, y: geo.size.height / 2)
        }
    }
}

/// Markierungen des Zifferblatts (60 Positionen).
struct ClockTicks: Shape {
    enum Kind {
        /// 12, 3, 6 und 9 Uhr – am längsten.
        case quarter
        /// Übrige Stunden.
        case hour
        /// Feine Minutenstriche.
        case minute
    }

    let kind: Kind

    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let radius = min(rect.width, rect.height) / 2
        let outer = radius * 0.97

        let length: CGFloat
        switch kind {
        case .quarter: length = radius * 0.19
        case .hour: length = radius * 0.13
        case .minute: length = radius * 0.06
        }

        var path = Path()
        for index in 0..<60 where matches(index) {
            let angle = Double(index) * .pi / 30
            let direction = CGVector(dx: sin(angle), dy: -cos(angle))
            path.move(to: CGPoint(x: center.x + direction.dx * outer,
                                  y: center.y + direction.dy * outer))
            path.addLine(to: CGPoint(x: center.x + direction.dx * (outer - length),
                                     y: center.y + direction.dy * (outer - length)))
        }
        return path
    }

    private func matches(_ index: Int) -> Bool {
        switch kind {
        case .quarter: return index % 15 == 0
        case .hour: return index % 5 == 0 && index % 15 != 0
        case .minute: return index % 5 != 0
        }
    }
}

/// Zeiger, der von der Mitte senkrecht nach oben zeigt (12 Uhr).
/// Die Drehung erfolgt über `rotationEffect` um die Mitte.
struct ClockHand: Shape {
    /// Länge relativ zum Radius.
    let length: CGFloat

    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let radius = min(rect.width, rect.height) / 2
        var path = Path()
        path.move(to: center)
        path.addLine(to: CGPoint(x: center.x, y: center.y - radius * length))
        return path
    }
}

// MARK: - Widget

struct GlassClockWidget: Widget {
    let kind = "GlassClockWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: ClockProvider()) { entry in
            GlassClockWidgetView(entry: entry)
        }
        .configurationDisplayName("Uhr")
        .description("Digitale und analoge Uhrzeit im Glas-Look.")
        .supportedFamilies([.systemSmall])
        .contentMarginsDisabled()
    }
}

#Preview(as: .systemSmall) {
    GlassClockWidget()
} timeline: {
    ClockEntry(date: .now)
    ClockEntry(date: Calendar.current.date(bySettingHour: 17, minute: 23, second: 0, of: .now)!)
}
