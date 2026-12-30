import Foundation

/// How much of what is on the days can be seen. Only all of it can call a time free.
enum Knowledge {
    case all, some, none

    /// What a day says that looks empty.
    var note: String? {
        switch self {
        case .all: String(localized: "Free")
        case .some: String(localized: "Nothing shown")
        case .none: nil
        }
    }

    var spoken: String { self == .some ? String(localized: "Nothing shown") : String(localized: "No events") }
}

/// A stretch of a day with nothing on it that takes time. What is spent doesn't count.
struct FreeTime: Equatable {
    let start: Date
    let end: Date
    private let day: DateInterval

    /// Nil where something is on, or for less than a quarter of an hour.
    init?(around date: Date, in day: DayBucket, now: Date) {
        guard date >= now else { return nil }
        let before = day.busy.filter { $0.start <= date }, after = day.busy.filter { $0.start > date }
        start = max(now, day.interval.start, before.map(\.end).max() ?? day.interval.start)
        end = min(day.interval.end, after.map(\.start).min() ?? day.interval.end)
        self.day = day.interval
        guard start <= date, end.timeIntervalSince(start) >= 15 * 60 else { return nil }
    }

    var title: String {
        switch (start == day.start, end == day.end) {
        case (true, true): String(localized: "Free all day")
        case (true, false): String(localized: "Free until \(end.formatted(.clockTime))")
        case (false, true): String(localized: "Free from \(start.formatted(.clockTime))")
        case (false, false): String(localized: "\(length) free")
        }
    }

    /// From when to when, unless the title has said it.
    var detail: String? {
        start == day.start || end == day.end ? nil : "\(start.formatted(.clockTime))–\(end.formatted(.clockTime))"
    }

    private var length: String {
        Duration.seconds(end.timeIntervalSince(start)).formatted(.units(allowed: [.hours, .minutes], width: .narrow))
    }

    /// Until when nothing takes time, looking two weeks ahead from the end of today, as "until
    /// Thu, 09:00". Nil when something runs through all of today.
    static func until(today: DayBucket, later: some Sequence<DayBucket>, calendar: Calendar) -> String? {
        guard !today.busy.contains(where: \.coversDay) else { return nil }
        let next = later.lazy.compactMap { day in day.busy.map(\.start).min() }.first
        guard let next else { return String(localized: "for two weeks") }
        let days = calendar.dateComponents([.day], from: today.date, to: calendar.startOfDay(for: next)).day ?? 0
        let day = days == 1 ? String(localized: "tomorrow")
            : next.formatted(days < 7 ? .dateTime.weekday(.abbreviated) : .dateTime.weekday(.abbreviated).day().month(.abbreviated))
        return String(localized: "until \(day), \(next.formatted(.clockTime))")
    }
}
