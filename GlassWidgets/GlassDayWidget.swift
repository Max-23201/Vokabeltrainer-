import SwiftUI
import WidgetKit

// MARK: - Timeline

struct DayEntry: TimelineEntry {
    let date: Date
}

struct DayProvider: TimelineProvider {
    func placeholder(in context: Context) -> DayEntry {
        DayEntry(date: .now)
    }

    func getSnapshot(in context: Context, completion: @escaping (DayEntry) -> Void) {
        completion(DayEntry(date: .now))
    }

    /// Ein Eintrag jetzt und je einer zu Beginn der nächsten Tage (Mitternacht),
    /// damit Wochentag und Markierung pünktlich wechseln. Alle drei Stunden
    /// wird neu geladen, um Zeitzonenwechsel auf Reisen zu übernehmen.
    func getTimeline(in context: Context, completion: @escaping (Timeline<DayEntry>) -> Void) {
        let calendar = GlassCalendar.calendar
        let now = Date()
        let today = calendar.startOfDay(for: now)

        var entries = [DayEntry(date: now)]
        for offset in 1...3 {
            if let midnight = calendar.date(byAdding: .day, value: offset, to: today) {
                entries.append(DayEntry(date: midnight))
            }
        }

        let reload = calendar.date(byAdding: .hour, value: 3, to: now) ?? now.addingTimeInterval(3 * 3600)
        completion(Timeline(entries: entries, policy: .after(reload)))
    }
}

// MARK: - Ansicht

struct GlassDayWidgetView: View {
    let entry: DayEntry

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let height = geo.size.height
            let fontSize = height * 0.52
            // Grundlinie des Wochentags bei 48 % der Höhe.
            let weekdayCenterY = height * 0.48 - fontSize * (GlassTypography.baseline - GlassTypography.lineCenter)

            ZStack {
                ScriptText(GlassCalendar.weekdayName(for: entry.date), size: fontSize)
                    .frame(width: width * 0.88)
                    .position(x: width / 2, y: weekdayCenterY)

                CalendarStrip(days: GlassCalendar.days(around: entry.date), size: geo.size)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(entry.date, format: .dateTime.weekday(.wide).day().month(.wide)))
        .containerBackground(for: .widget) {
            GlassBackground()
        }
    }
}

/// Horizontale Zeile mit sieben Tageszahlen über die volle Breite;
/// der heutige Tag ist mit einem dünnen Kreis markiert.
struct CalendarStrip: View {
    let days: [GlassCalendar.Day]
    let size: CGSize

    var body: some View {
        let height = size.height
        let firstX = size.width * 0.113
        let lastX = size.width * 0.887
        let step = days.count > 1 ? (lastX - firstX) / CGFloat(days.count - 1) : 0
        let y = height * 0.755
        let circle = height * 0.245

        ZStack {
            ForEach(Array(days.enumerated()), id: \.element.id) { index, day in
                let x = firstX + CGFloat(index) * step
                ZStack {
                    if day.isToday {
                        Circle()
                            .strokeBorder(.white, lineWidth: max(1, height * 0.008))
                            .frame(width: circle, height: circle)
                    }
                    Text(verbatim: "\(day.number)")
                        .font(.system(size: height * 0.105, weight: .regular))
                        .monospacedDigit()
                        .foregroundStyle(.white.opacity(day.isToday ? 1 : 0.92))
                        .fixedSize()
                }
                .position(x: x, y: y)
            }
        }
        .shadow(color: .white.opacity(0.2), radius: 1.5)
    }
}

// MARK: - Widget

struct GlassDayWidget: Widget {
    let kind = "GlassDayWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: DayProvider()) { entry in
            GlassDayWidgetView(entry: entry)
        }
        .configurationDisplayName("Wochentag")
        .description("Wochentag und Kalenderzeile im Glas-Look.")
        .supportedFamilies([.systemMedium])
        .contentMarginsDisabled()
    }
}

#Preview(as: .systemMedium) {
    GlassDayWidget()
} timeline: {
    DayEntry(date: .now)
    DayEntry(date: DateComponents(calendar: GlassCalendar.calendar, year: 2026, month: 12, day: 31).date!)
}
