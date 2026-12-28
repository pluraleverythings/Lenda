import SwiftUI

/// Where an event that isn't saved yet would go.
struct Outline: Equatable {
    let start: Date
    let end: Date
    let color: Color
}

/// The to-scale window behind a day's dial: 08:00–20:00, stretched to whole hours when
/// something happens outside it, or when it is now outside it. An outline counts too.
struct DayStrip: Equatable {
    let window: DateInterval
    /// Every third hour inside the window.
    let ticks: [Date]

    init(day: DayBucket, calendar: Calendar, now: Date? = nil, outline: Outline? = nil) {
        func hour(_ h: Int) -> Date {
            h >= 24 ? day.interval.end
                : calendar.date(bySettingHour: h, minute: 0, second: 0, of: day.date) ?? day.date
        }
        var first = 8, last = 20
        for (start, end) in day.timedEvents.map({ ($0.start, $0.end) }) + (outline.map { [($0.start, $0.end)] } ?? []) {
            first = min(first, start < day.interval.start ? 0 : calendar.component(.hour, from: start))
            if end >= day.interval.end {
                last = 24
            } else {
                let end = calendar.dateComponents([.hour, .minute], from: end)
                last = max(last, (end.hour ?? 0) + ((end.minute ?? 0) > 0 ? 1 : 0))
            }
        }
        if let now, now >= day.interval.start, now < day.interval.end {
            first = min(first, calendar.component(.hour, from: now))
            last = max(last, calendar.component(.hour, from: now) + 1)
        }
        window = DateInterval(start: hour(first), end: hour(last))
        ticks = (first...last).filter { $0 % 3 == 0 && $0 < 24 }.map(hour)
    }

    /// 0 at the start, 1 at the end, clamped.
    func fraction(_ date: Date) -> Double {
        min(1, max(0, date.timeIntervalSince(window.start) / window.duration))
    }
}
