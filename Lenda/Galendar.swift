import SwiftUI

/// Period tracking, for those who switch it on: the days that were logged, and when the next periods
/// are likely. Kept on this device. The calendars, search and Siri know nothing of it.
@MainActor @Observable
final class Galendar {
    /// Where the choice to have it is kept.
    static let key = "galendar"
    /// Brighter in the dark, where it would sink into the page.
    static let ink = Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(red: 0.95, green: 0.33, blue: 0.47, alpha: 1) : UIColor(cgColor: pigment) })
    fileprivate static let pigment = CGColor(srgbRed: 0.79, green: 0.17, blue: 0.33, alpha: 1)

    /// Days being painted, from the one it began on to where the ink has got to, either way.
    struct Stroke: Equatable {
        let origin: Int
        var end: Int
        var days: ClosedRange<Int> { min(origin, end)...max(origin, end) }
        /// Slid off the knob, where letting go does nothing.
        var isAway = false
    }

    private(set) var isOn: Bool
    var stroke: Stroke?
    /// Counts the times ink was let go of, each of which sends a ripple through the year.
    private(set) var ripples = 0
    /// Called when what is on the days has changed.
    @ObservationIgnored var changed: () -> Void = {}

    private(set) var days: Set<Int> = []
    private(set) var problem: PeriodLog.Problem?
    /// Worked out for one day. The next day it is another.
    @ObservationIgnored private var worked: (today: Int, forecast: CycleForecast?)?
    @ObservationIgnored private lazy var log = PeriodLog(url: url)
    private let url: URL
    private let settings: UserDefaults
    private let calendar: Calendar
    private let now: () -> Date

    init(url: URL = PeriodLog.standardURL, settings: UserDefaults = .standard, calendar: Calendar = .autoupdatingCurrent, now: @escaping () -> Date = Date.init) {
        (self.url, self.settings, self.calendar, self.now) = (url, settings, calendar, now)
        isOn = settings.bool(forKey: Self.key)
        if isOn { take() }
    }

    /// What is in the file is read only while this is on.
    func turn(on isOn: Bool) {
        settings.set(isOn, forKey: Self.key)
        self.isOn = isOn
        if isOn { log.read() }
        take()
        changed()
    }

    /// The phone may have been locked when it was read.
    func becameActive() {
        guard isOn, log.problem != nil else { return }
        log.read()
        take()
        changed()
    }

    private func take() {
        days = isOn ? log.days : []
        problem = isOn ? log.problem : nil
        worked = nil
    }

    // MARK: - Logging

    var today: Int { DayNumber.of(now(), in: calendar) }
    func number(of date: Date) -> Int { DayNumber.of(date, in: calendar) }
    func date(of number: Int) -> Date { DayNumber.date(number, in: calendar) }

    /// Logs a day, or takes it out again.
    func toggle(_ day: Int) throws { try save(days.symmetricDifference([min(day, today)])) }

    /// The logged days as a calendar to mark them in has them, up to today.
    var marked: Set<DateComponents> {
        Set(days.filter { $0 <= today }.map { calendar.dateComponents([.calendar, .era, .year, .month, .day], from: date(of: $0)) })
    }

    func mark(_ marked: Set<DateComponents>) throws {
        let numbers = marked.compactMap(calendar.date).map(number)
        // Logged further east, a day may have yet to come here. It isn't on show, and stays.
        try save(Set(numbers).filter { $0 <= today }.union(days.filter { $0 > today }))
    }

    /// Logs what was painted, as far as it has happened. What lies ahead is only expected.
    func letGo() throws {
        guard let stroke else { return }
        self.stroke = nil
        guard !stroke.isAway, stroke.days.lowerBound <= today else { return }
        try save(days.union(stroke.days.clamped(to: stroke.days.lowerBound...today)))
        ripples += 1
    }

    /// How far ink spreads by itself: as long as a period is expected to take.
    func reach(from day: Int) -> Int {
        let start = CycleForecast.runs(in: days.filter { $0 <= day }.union([day])).last?.lowerBound ?? day
        return max(day, start + (forecast?.length ?? Int(CycleForecast.Assumed.length)) - 1)
    }

    /// Whether there is a file, without reading it.
    var isKept: Bool { FileManager.default.fileExists(atPath: url.path) }

    func deleteAll() throws {
        try log.deleteAll()
        take()
        changed()
    }

    private func save(_ days: Set<Int>) throws {
        try log.save(days)
        take()
        changed()
    }

    // MARK: - Showing

    var forecast: CycleForecast? {
        let today = today, days = days    // read, so that whoever asks hears of a change
        if let worked, worked.today == today { return worked.forecast }
        let forecast = CycleForecast(logged: days, today: today)
        worked = (today, forecast)
        return forecast
    }

    /// How sure a day is, from 0 to 1, which is logged.
    func ink(on day: Int) -> Double {
        if let stroke, !stroke.isAway, stroke.days.contains(day) { return day <= today ? 1 : 0.5 }
        if days.contains(day) { return 1 }
        return likelihood(on: day) ?? 0
    }

    /// Of a day to come that is worth showing, and nil on any other. The knob and the calendar both go
    /// by this, so that a day is inked on one whenever it has a drop on the other.
    private func likelihood(on day: Int) -> Double? {
        guard let forecast, day >= today, !days.contains(day),
              forecast.rest[day] ?? 0 >= CycleForecast.listed || forecast.periods.contains(where: { $0.listed.contains(day) }) else { return nil }
        return min(0.95, forecast.likelihood(on: day))
    }

    /// The furthest day with a drop, or today if none is expected.
    var horizon: Int { max(today, forecast?.periods.flatMap(\.listed).max() ?? today) }

    /// What a drop on a day stands for, in words. Nil where there is none.
    func meaning(of day: Int) -> SourceEvent? { events(from: date(of: day), to: date(of: day)).first }

    /// When the next period is likely to start.
    var nextNote: String? { forecast?.periods.first?.listed.min().flatMap(startNote) }

    /// How dark that is, on the knob and on the days. What is only likely is never as dark as what was logged.
    nonisolated static func strength(_ likelihood: Double) -> Double { likelihood <= 0 ? 0 : likelihood < 1 ? 0.2 + 0.55 * likelihood : 1 }

    static let id = "galendar"

    func events(from start: Date, to end: Date) -> [SourceEvent] {
        guard isOn else { return [] }
        return (number(of: start)...number(of: end)).compactMap { day in
            if days.contains(day) { return event(String(localized: "Period"), on: day, ink: 1) }
            guard let likelihood = likelihood(on: day) else { return nil }
            return event(likelihood >= 0.5 ? String(localized: "Period likely") : String(localized: "Period possible"), on: day, ink: likelihood, note: startNote(for: day))
        }
    }

    /// When the period that a day belongs to is likely to start. Nothing for the one that is on.
    private func startNote(for day: Int) -> String? {
        guard let forecast, let start = forecast.periods.first(where: { $0.listed.contains(day) })?.start else { return nil }
        let first = date(of: start.lowerBound), last = date(of: start.upperBound)
        let span = first == last ? first.formatted(.dateTime.day().month(.abbreviated))
            : Date.IntervalFormatStyle(timeZone: calendar.timeZone).day().month(.abbreviated).format(first..<last)
        return forecast.assumesMissed ? String(localized: "If one wasn’t logged, likely to start: \(span)") : String(localized: "Likely to start: \(span)")
    }

    /// One for each day, because each has its own likelihood.
    private func event(_ title: String, on day: Int, ink: Double, note: String? = nil) -> SourceEvent {
        SourceEvent(id: Self.id, title: title, start: date(of: day), end: date(of: day + 1), isAllDay: true, location: note,
                    calendarID: Self.id, calendarName: "Galendar", cgColor: Self.pigment, isReadOnly: true, ink: ink)
    }
}
