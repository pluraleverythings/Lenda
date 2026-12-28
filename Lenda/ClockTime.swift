import Foundation

/// A clock time split up for display: "9", "9" + "30", or "9" + "30" + "PM".
struct ClockTime: Equatable {
    let hour: String
    /// Nil on the hour.
    let minute: String?
    /// Nil with a 24-hour clock.
    let period: String?

    init(_ date: Date, calendar: Calendar = .autoupdatingCurrent, locale: Locale = .autoupdatingCurrent) {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        let (h, m) = (parts.hour ?? 0, parts.minute ?? 0)
        let is24Hour = locale.uses24HourClock
        hour = (is24Hour ? h : (h + 11) % 12 + 1).formatted(.number.locale(locale))
        minute = m == 0 ? nil : m.formatted(.number.precision(.integerLength(2)).locale(locale))
        period = is24Hour ? nil : (h < 12 ? calendar.amSymbol : calendar.pmSymbol)
    }
}
