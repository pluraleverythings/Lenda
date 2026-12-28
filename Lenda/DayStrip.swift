import Foundation

/// The to-scale window behind today's strip: 08:00–20:00, stretched to whole hours when
/// something happens outside it.
struct DayStrip: Equatable {
    let window: DateInterval
    /// Every third hour inside the window.
    let ticks: [Date]

    init(day: DayBucket, calendar: Calendar) {
        func hour(_ h: Int) -> Date {
            h >= 24 ? day.interval.end
                : calendar.date(bySettingHour: h, minute: 0, second: 0, of: day.date) ?? day.date
        }
        var first = 8, last = 20
        for event in day.timedEvents {
            first = min(first, event.startsEarlier ? 0 : calendar.component(.hour, from: event.start))
            if event.end >= day.interval.end {
                last = 24
            } else {
                let end = calendar.dateComponents([.hour, .minute], from: event.end)
                last = max(last, (end.hour ?? 0) + ((end.minute ?? 0) > 0 ? 1 : 0))
            }
        }
        window = DateInterval(start: hour(first), end: hour(last))
        ticks = (first...last).filter { $0 % 3 == 0 && $0 < 24 }.map(hour)
    }

    /// 0 at the left edge, 1 at the right, clamped.
    func fraction(_ date: Date) -> Double {
        min(1, max(0, date.timeIntervalSince(window.start) / window.duration))
    }
}
