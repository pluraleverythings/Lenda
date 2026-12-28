import Foundation

/// One calendar day and what is on it, in reading order: whole-day events, then by time.
struct DayBucket: Identifiable, Equatable {
    let interval: DateInterval
    let allDayEvents: [DayEvent]
    let timedEvents: [DayEvent]

    var id: Date { interval.start }
    var date: Date { interval.start }
    var events: [DayEvent] { allDayEvents + timedEvents }

    init(interval: DateInterval, sources: [SourceEvent]) {
        self.interval = interval
        let events = sources
            .compactMap { DayEvent.project($0, onto: interval) }
            .sorted { ($0.start, $0.end, $0.title) < ($1.start, $1.end, $1.title) }
        allDayEvents = events.filter(\.coversDay)
        timedEvents = events.filter { !$0.coversDay }
    }
}
