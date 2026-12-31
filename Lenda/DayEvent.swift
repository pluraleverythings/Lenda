import SwiftUI

/// A `SourceEvent` as seen from one day. Multi-day events become one `DayEvent` per day
/// they touch. `start` and `end` stay the event's real dates; `day` says which part of
/// it this entry is about.
struct DayEvent: Identifiable, Equatable {
    private(set) var sourceID: String
    private(set) var title: String
    let start: Date
    let end: Date
    let day: DateInterval
    private(set) var color: Color
    let isAllDay: Bool
    /// With any link shortened to its site.
    let location: String?
    /// The link in the location, such as a video call.
    let link: URL?
    private(set) var calendarID: String?
    private(set) var calendarName: String?
    /// Set on an invitation.
    var answer: Answer?
    /// Set on something to do.
    var reminder: Reminder?
    /// Set on a day of a period. It is from no calendar, so there is nothing to open or copy.
    var ink: Double?
    /// Those that this one stands for.
    var bundled: [DayEvent] = []

    /// The same on every day the event touches. Repeats share an identifier, so the start
    /// is part of it.
    var occurrence: String { "\(sourceID)#\(start.timeIntervalSince1970)" }
    var id: String { "\(occurrence)#\(day.start.timeIntervalSince1970)" }

    /// How long until it starts, as "in 40m".
    func wait(from now: Date) -> String {
        let wait = Duration.seconds(start.timeIntervalSince(now).rounded(.up))
            .formatted(.units(allowed: [.days, .hours, .minutes], width: .narrow, maximumUnitCount: 2))
        return String(localized: "in \(wait)")
    }

    /// Returns nil if the event doesn't touch the day.
    static func project(_ source: SourceEvent, onto day: DateInterval) -> DayEvent? {
        // The second half keeps zero-length events that sit exactly on midnight.
        guard source.start < day.end,
              source.end > day.start || source.start >= day.start else { return nil }
        let link = source.location?.firstMatch(of: linkPattern).flatMap { URL(string: String($0.output)) }
        return DayEvent(
            sourceID: source.id,
            title: source.title,
            start: source.start,
            end: source.end,
            day: day,
            color: source.answer == .declined ? DR.inkSecondary : source.cgColor.map(Color.init(cgColor:)) ?? .gray,
            isAllDay: source.isAllDay,
            location: shortened(source.location),
            link: link,
            calendarID: source.calendarID,
            calendarName: source.calendarName,
            answer: source.answer,
            reminder: source.reminder,
            ink: source.ink
        )
    }

    /// A location with any link in it cut down to its site.
    static func shortened(_ location: String?) -> String? {
        location.flatMap { $0.isEmpty ? nil : $0 }?.replacing(linkPattern) { match in
            URL(string: String(match.output)).flatMap(site) ?? String(match.output)
        }
    }

    /// Punctuation after a link isn't part of it.
    nonisolated(unsafe) private static let linkPattern = #/https?://[^\s<>]*[^\s<>,;.)]/#

    static func site(_ link: URL) -> String? {
        link.host().map { $0.hasPrefix("www.") ? String($0.dropFirst(4)) : $0 }
    }

    /// Something to do isn't, however late, until it is done.
    func isOver(at now: Date) -> Bool { end <= now && reminder == nil }

    var isDeclined: Bool { answer == .declined }
    /// It may or may not take place for the user.
    var isUnsure: Bool { answer == .maybe || answer?.isWaiting == true }
    /// Not something to do, or something that goes on without the user.
    var takesTime: Bool { reminder == nil && !isDeclined }

    var startsEarlier: Bool { start < day.start }
    /// Runs through the whole day, whether or not it was entered as all-day.
    var coversDay: Bool { isAllDay || (start <= day.start && end >= day.end) }

    /// Back to back: `next` starts the moment this one ends.
    func leads(into next: DayEvent) -> Bool {
        !coversDay && !next.coversDay && !isDeclined && !next.isDeclined && end > start && end == next.start
    }

    // MARK: - Text

    /// Its title, with a mark on one that waits for an answer or to be ticked, or that is a maybe, and
    /// crossed out if it was declined.
    var marked: Text {
        let mark = reminder != nil ? "circle" : answer?.isWaiting == true ? "envelope" : answer == .maybe ? "questionmark" : nil
        return mark.map { Text("\(Image(systemName: $0)) \(title)") } ?? Text(title).strikethrough(isDeclined)
    }

    /// Nil on an event.
    var dueText: String? {
        reminder.map { $0.overdue.map { String(localized: "Reminder, due since \($0.formatted(.dateTime.day().month(.abbreviated)))") } ?? String(localized: "Reminder") }
    }

    /// What there is to say of one, unless it is simply on.
    var invitation: String? {
        switch answer {
        case nil, .accepted: nil
        case .waiting(let sender): sender.map { String(localized: "\($0) invited you, not answered yet") } ?? String(localized: "Not answered yet")
        case .maybe: String(localized: "You said maybe")
        case .declined: String(localized: "You declined")
        }
    }

    func timeText(_ style: Date.FormatStyle = .clockTime) -> String {
        if coversDay { return String(localized: "All day") }
        if startsEarlier { return String(localized: "until \(end.formatted(style))") }
        if end <= start { return start.formatted(style) }
        if end.timeIntervalSince(start) >= 86_400 {
            return String(localized: "from \(start.formatted(style))")
        }
        return "\(start.formatted(style))–\(end.formatted(style))"
    }

    /// In words, whether it is over or what comes next.
    func relation(to now: Date, next: DayEvent?) -> String? {
        id == next?.id ? String(localized: "next, \(wait(from: now))") : isOver(at: now) ? String(localized: "past") : nil
    }

    /// All of it in one breath.
    func spoken(_ relation: String? = nil) -> String {
        [title, timeText(), relation, invitation, dueText, location, calendarName].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
    }

    /// For detail views: `timeText`, or the full span when it runs over several days.
    var spanText: String {
        let last = max(start, end.addingTimeInterval(-1))    // all-day events end at midnight
        guard start < day.start || last >= day.end else { return timeText() }
        return isAllDay
            ? Date.IntervalFormatStyle(date: .abbreviated, time: .omitted).format(start..<last)
            : Date.IntervalFormatStyle(date: .abbreviated, time: .shortened).format(start..<end)
    }

    /// "until 12:30". Nil when the badge already says it, or it ends on another day.
    var endText: String? {
        guard !coversDay, !startsEarlier, end > start, end.timeIntervalSince(start) < 86_400 else { return nil }
        return String(localized: "until \(end.formatted(.clockTime))")
    }

    /// The small line under a title: when it ends and where it is.
    var detailText: String? {
        let parts = [endText, location].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

extension DayEvent {
    /// Reminders that are overdue, as one.
    init(bundling overdue: [DayEvent]) {
        self = overdue[0]
        sourceID = "overdue"
        title = String(localized: "\(overdue.count) overdue")
        color = DR.inkSecondary
        (calendarID, calendarName) = (nil, nil)
        bundled = overdue.sorted { ($0.reminder?.overdue ?? $0.start) < ($1.reminder?.overdue ?? $1.start) }
    }
}

extension FormatStyle where Self == Date.FormatStyle {
    static var clockTime: Date.FormatStyle { clockTime(in: .autoupdatingCurrent) }

    /// Hours and minutes, following the user's 12/24-hour setting. 24-hour times are
    /// padded ("09:30") so they line up in a column; `.shortened` leaves the zero out.
    static func clockTime(in locale: Locale) -> Date.FormatStyle {
        return Date.FormatStyle(locale: locale)
            .hour(locale.uses24HourClock ? .twoDigits(amPM: .abbreviated) : .defaultDigits(amPM: .abbreviated))
            .minute(.twoDigits)
    }
}

extension Locale {
    var uses24HourClock: Bool { [.zeroToTwentyThree, .oneToTwentyFour].contains(hourCycle) }
}
