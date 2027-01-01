import SwiftUI

/// One calendar day and what is on it, in reading order: whole-day events, then by time.
struct DayBucket: Identifiable, Equatable {
    let interval: DateInterval
    let allDayEvents: [DayEvent]
    private(set) var timedEvents: [DayEvent]

    var id: Date { interval.start }
    var date: Date { interval.start }
    var events: [DayEvent] { allDayEvents + timedEvents }
    /// What takes time: also something with hours that runs right through the day, but not a
    /// birthday or someone's holiday, something to do, or what was declined.
    var busy: [DayEvent] { events.filter { !$0.isAllDay && $0.takesTime } }

    /// Without what goes on for days, though that has hours too.
    var withoutTravels: DayBucket {
        var day = self
        day.timedEvents.removeAll(where: Month.isBand)
        return day
    }

    /// What each calendar takes of an eight-hour day, always in the same order. At most 1
    /// together.
    let shares: [Share]

    struct Share: Equatable {
        let color: Color
        var amount: Double
    }

    init(interval: DateInterval, sources: [SourceEvent]) {
        self.interval = interval
        let events = sources
            .compactMap { DayEvent.project($0, onto: interval) }
            // One that was declined makes room for another at that time.
            .sorted { ($0.start, $0.isDeclined ? 1 : 0, $0.end, $0.title) < ($1.start, $1.isDeclined ? 1 : 0, $1.end, $1.title) }
        let overdue = events.filter { $0.reminder?.overdue != nil }
        // A backlog would push the day itself off the page.
        allDayEvents = events.filter(\.coversDay).filter { overdue.count <= 3 || $0.reminder?.overdue == nil }
            + (overdue.count <= 3 ? [] : [DayEvent(bundling: overdue)])
        timedEvents = events.filter { !$0.coversDay }

        var shares: [Share] = []
        for event in timedEvents.filter(\.takesTime).sorted(by: { ($0.calendarName ?? "") < ($1.calendarName ?? "") }) {
            let hours = min(event.end, interval.end).timeIntervalSince(max(event.start, interval.start)) / 3600
            let amount = max(0, hours) / 8
            // Calendars of one colour can't be told apart, so they count as one.
            if let index = shares.firstIndex(where: { $0.color == event.color }) {
                shares[index].amount += amount
            } else {
                shares.append(Share(color: event.color, amount: amount))
            }
        }
        let scale = max(1, shares.reduce(0) { $0 + $1.amount })
        self.shares = shares.map { Share(color: $0.color, amount: $0.amount / scale) }
    }
}
