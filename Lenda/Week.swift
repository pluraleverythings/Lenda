import Foundation

/// A week as one page: its days on a shared scale, and each event written once.
struct Week {
    /// A whole-day event drawn across the days it covers.
    struct Span: Identifiable {
        let event: DayEvent
        var columns: ClosedRange<Int>
        let line: Int
        var id: String { event.id }
    }

    /// The days shown.
    let days: [DayBucket]
    /// The events to write under each day. One that runs over several is under its first.
    let entries: [[DayEvent]]
    let spans: [Span]
    /// The hours every day's dial runs over, so that heights compare across the week.
    let hours: ClosedRange<Int>
    /// The first event still to start, in the week that now is in.
    let next: DayEvent?
    /// Events that are only on the hidden weekend. A period is none.
    let hiddenCount: Int

    private let calendar: Calendar

    init(days all: [DayBucket], calendar: Calendar, showsWeekend: Bool, now: Date, outline: Outline? = nil) {
        let days = showsWeekend ? all : all.filter { !calendar.isDateInWeekend($0.date) }
        self.days = days
        self.calendar = calendar

        var written = Set<String>()
        entries = days.map { day in day.events.filter { written.insert($0.occurrence).inserted } }
        hiddenCount = Set(all.flatMap(\.events).filter { !$0.isDeclined && $0.ink == nil }.map(\.occurrence)).subtracting(written).count

        let isThisWeek = all.contains { $0.interval.start <= now && now < $0.interval.end }
        next = isThisWeek ? entries.joined().first { !$0.coversDay && !$0.isDeclined && $0.start > now } : nil

        var spans: [Span] = []
        for (column, day) in days.enumerated() {
            for event in day.allDayEvents {
                if let index = spans.firstIndex(where: { $0.event.occurrence == event.occurrence }) {
                    spans[index].columns = spans[index].columns.lowerBound...column
                } else {
                    // Of the earlier ones, only those that reach this day are in the way.
                    let taken = Set(spans.filter { $0.event.end > day.date }.map(\.line))
                    let line = (0...spans.count).first { !taken.contains($0) } ?? spans.count
                    spans.append(Span(event: event, columns: column...column, line: line))
                }
            }
        }
        self.spans = spans

        let hours = days.map { DayStrip.hours(of: $0, calendar: calendar, now: now, outline: outline, ignoresNightBefore: true) }
        self.hours = (hours.map(\.lowerBound).min() ?? 8)...(hours.map(\.upperBound).max() ?? 20)
    }

    func strip(for day: DayBucket) -> DayStrip { DayStrip(day: day, hours: hours, calendar: calendar) }
}
