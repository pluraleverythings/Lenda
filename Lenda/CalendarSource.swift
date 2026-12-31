import Foundation
import UIKit

/// Plain-data event from any calendar provider. Decoupled from EventKit so the rest of
/// the app — and tests — never import EventKit.
struct SourceEvent: Equatable {
    let id: String
    let title: String
    let start: Date
    let end: Date
    let isAllDay: Bool
    let location: String?
    let calendarID: String?
    let calendarName: String?
    let cgColor: CGColor?
    /// In a calendar the user can't change, such as a subscription.
    let isReadOnly: Bool
    /// Cancelled.
    var isOff = false
    /// Set on an invitation.
    var answer: Answer?
    /// Set on something to do, which takes no time.
    var reminder: Reminder?
    /// Set on a day of a period, which is drawn and not written: 1 when it was logged, or else how likely it is.
    var ink: Double?

    /// The same for every time of a repeating event. EventKit adds the original date to the
    /// identifier of one that was changed by itself.
    var series: String { Self.series(of: id) }
    static func series(of id: String) -> String { id.components(separatedBy: "/RID=")[0] }
}

/// What was said to an invitation.
enum Answer: Equatable {
    /// Nothing yet, to whoever sent it, if that is known.
    case waiting(from: String?)
    case accepted, maybe, declined

    var isWaiting: Bool { if case .waiting = self { true } else { false } }
}

struct Reminder: Equatable {
    /// When it was due, if that was before today.
    var overdue: Date?
}

extension DateComponents {
    /// A day is that day wherever the phone is. An hour may be one of another time zone.
    func dueDate(in calendar: Calendar) -> Date? {
        hour == nil ? calendar.date(from: DateComponents(year: year, month: month, day: day)) : (self.calendar ?? calendar).date(from: self)
    }
}

extension SourceEvent {
    /// Something to do is on the day it is due, or on today once that has gone by. With an hour it is
    /// a moment on that day.
    init(reminder id: String, title: String, due: Date, hasTime: Bool, list: EventCalendar, now: Date, calendar: Calendar) {
        let today = calendar.startOfDay(for: now), isOverdue = due < today, hasTime = hasTime && !isOverdue
        let start = isOverdue ? today : hasTime ? due : calendar.startOfDay(for: due)
        self.init(id: id, title: title, start: start, end: hasTime ? start : calendar.date(byAdding: .day, value: 1, to: start) ?? start,
                  isAllDay: !hasTime, location: nil, calendarID: list.id, calendarName: list.title, cgColor: list.cgColor, isReadOnly: false,
                  reminder: Reminder(overdue: isOverdue ? due : nil))
    }
}

/// Calendars can be shared or published as availability only. Next to the calendar they
/// were made from, their events are copies with the title replaced by a status.
extension [SourceEvent] {
    /// Drops what is off, and what mirrored calendars add nothing with: free time, a maybe
    /// without a name, and copies of events with a real title. Those that are off count here,
    /// or cancelling one would bring out its copy. Any other "Busy" stays; it's all we know.
    var withoutMirrored: [SourceEvent] {
        let named = Set(filter { $0.status == nil }.map { [$0.start, $0.end] })
        return filter {
            guard let status = $0.status else { return !$0.isOff }
            return !$0.isOff && !["free", "tentative"].contains(status) && !named.contains([$0.start, $0.end])
        }
    }
}

private extension SourceEvent {
    // ponytail: English only; add words when a calendar publishes in another language.
    private static let statuses: Set = ["free", "busy", "tentative", "away", "out of office", "working elsewhere"]

    /// The title, when it is nothing more than an availability.
    var status: String? {
        let title = title.lowercased()
        return isReadOnly && (location ?? "").isEmpty && Self.statuses.contains(title) ? title : nil
    }
}

/// When something is. Whole days run from midnight to the midnight after the last one.
struct Slot: Hashable {
    var start: Date
    var end: Date
    var isAllDay = false

    func wholeDays(in calendar: Calendar) -> Slot {
        let last = calendar.startOfDay(for: max(start, end - 1))
        return Slot(start: calendar.startOfDay(for: start),
                    end: calendar.startOfDay(for: calendar.date(byAdding: .day, value: 1, to: last) ?? end), isAllDay: true)
    }

    /// On its first day, at the hours of another, or else an hour in the morning.
    func timed(like other: Slot?, in calendar: Calendar) -> Slot {
        let clock = other.map { calendar.dateComponents([.hour, .minute], from: $0.start) }
        let start = calendar.date(bySettingHour: clock?.hour ?? 9, minute: clock?.minute ?? 0, second: 0, of: start) ?? start
        return Slot(start: start, end: start + (other.map { $0.end.timeIntervalSince($0.start) } ?? 3600))
    }
}

/// How often an event comes back.
struct Repeats: Hashable {
    enum Unit { case day, week, month, year }
    var unit: Unit
    var every: Int
    /// Those of a week, numbered as `Calendar` does. Empty for the one it starts on.
    var days: Set<Int>
    /// The last day it can fall on.
    var until: Date?

    init(_ unit: Unit, every: Int = 1, days: Set<Int> = [], until: Date? = nil) {
        (self.unit, self.every, self.days, self.until) = (unit, every, days, until)
    }

    static let weekdays: Set = [2, 3, 4, 5, 6], weekend: Set = [7, 1]

    /// The first time it falls on one of its days, because an event always takes place on the day it starts.
    func first(from slot: Slot, in calendar: Calendar) -> Slot { slot.onto(days, in: calendar) }
}

extension Slot {
    /// As it is, or moved on to the first of some days of the week.
    func onto(_ days: Set<Int>, in calendar: Calendar) -> Slot {
        func moved(_ date: Date, _ wait: Int) -> Date { calendar.date(byAdding: .day, value: wait, to: date) ?? date }
        guard let wait = (0..<7).first(where: { days.contains(calendar.component(.weekday, from: moved(start, $0))) }) else { return self }
        return Slot(start: moved(start, wait), end: moved(end, wait), isAllDay: isAllDay)
    }
}

/// An event to be written to a calendar.
struct NewEvent: Equatable {
    var title: String
    var slot: Slot
    var location: String?
    var calendarID: String
    var repeats: Repeats?
    /// As `Alert` has them. Nil for what is usual in that calendar.
    var alerts: [Int]?
    var notes: String?
    var url: URL?
}

/// An event this app has written.
struct SavedEvent: Equatable {
    let id: String?
    let event: NewEvent
}

/// What moving an event would do besides.
struct Grip: Equatable {
    enum Later { case no, atOtherHours, anywhere }
    /// There are others like it.
    var repeats = false
    /// Where the ones after it can go along without any being lost.
    var later = Later.no
    /// They are told.
    var hasGuests = false
    /// Where it can be, with the one it is on.
    var calendars: [EventCalendar] = []
}

struct EventCalendar: Identifiable, Equatable {
    let id: String
    let title: String
    let cgColor: CGColor?
    /// Of reminders.
    var isList = false
    /// It loses what is declined.
    var isOutlook = false
    var account: String?
}

extension [EventCalendar] {
    /// With its account, where another one is called the same.
    func name(of calendar: EventCalendar) -> String {
        guard let account = calendar.account, contains(where: { $0.title == calendar.title && $0.id != calendar.id }) else { return calendar.title }
        return "\(calendar.title) · \(account)"
    }
}

enum CalendarWriteError: LocalizedError {
    case noCalendar, notFound, guests

    var errorDescription: String? {
        switch self {
        case .noCalendar: String(localized: "That calendar can't be added to any more. Choose another one.")
        case .guests: String(localized: "Some of its repeats have guests, so it can only go to another calendar of the same account.")
        case .notFound: String(localized: "The event has changed since. Open it in the Calendar app.")
        }
    }
}

/// "The user's calendar". The production implementation lives in
/// `EventKitCalendarSource`; tests pass a fake.
protocol CalendarSource: AnyObject {
    /// Called on the main thread when events may have changed.
    var onChange: (() -> Void)? { get set }
    /// Whether asking for access would bring up the system's question.
    var hasToAsk: Bool { get }
    func requestAccess() async throws -> Bool
    /// Ask the provider to look for new accounts and calendars. May lead to `onChange`.
    func refresh()
    func events(from start: Date, to end: Date) -> [SourceEvent]
    var calendars: [EventCalendar] { get }
    /// Those that events can be added to, the user's default first.
    var writableCalendars: [EventCalendar] { get }
    /// The alerts a new event gets there when nothing is said about them.
    func usualAlerts(in calendarID: String, isAllDay: Bool) -> [Int]
    func add(_ event: NewEvent) throws -> SavedEvent
    /// Removes that event, with all its repeats, or throws and removes nothing.
    func remove(_ saved: SavedEvent) throws
    /// Nil for one that isn't the user's to move, or isn't there any more.
    func grip(onEvent id: String, start: Date) -> Grip?
    /// Moves that one, and all after it if asked. Returns what it is called from then on.
    func move(event id: String, start: Date, to slot: Slot, andLater: Bool) throws -> String
    /// Puts it on another calendar, with all its repeats. Returns what it is called from then on.
    func put(event id: String, start: Date, on calendarID: String) throws -> String
    /// Whether reminders are among the events from now on, and their lists among the calendars. Asks
    /// for them only if told to.
    func showReminders(_ isOn: Bool, asking: Bool) async -> Bool
    /// The one that was due then, because a repeating one keeps its identifier.
    func tick(reminder id: String, due: Date) throws
    /// Takes back the last tick.
    func untick(reminder id: String) throws
    /// What a new event like that one would be.
    func copy(ofEvent id: String, start: Date) -> NewEvent?
    /// The provider's own screen to finish a new event on, with what an app can't set, such as
    /// guests. Closes with the calendar it was saved to, if it was.
    func editor(for event: NewEvent, close: @escaping (String?) -> Void) -> UIViewController?
    /// The provider's own screen for an event, to read all of it, change it or answer it.
    /// `start` tells the repeats of one event apart. Nil if it isn't there any more.
    func screen(forEvent id: String, start: Date, close: @escaping (_ isAnswered: Bool) -> Void) -> UIViewController?
}

extension CalendarSource {
    var hasToAsk: Bool { false }
    func showReminders(_ isOn: Bool, asking: Bool) async -> Bool { false }
    func tick(reminder id: String, due: Date) throws { throw CalendarWriteError.notFound }
    func untick(reminder id: String) throws { throw CalendarWriteError.notFound }
    func copy(ofEvent id: String, start: Date) -> NewEvent? { nil }
    func editor(for event: NewEvent, close: @escaping (String?) -> Void) -> UIViewController? { nil }
    func grip(onEvent id: String, start: Date) -> Grip? { nil }
    func move(event id: String, start: Date, to slot: Slot, andLater: Bool) throws -> String { throw CalendarWriteError.notFound }
    func put(event id: String, start: Date, on calendarID: String) throws -> String { throw CalendarWriteError.notFound }
    func usualAlerts(in calendarID: String, isAllDay: Bool) -> [Int] { [] }
    func screen(forEvent id: String, start: Date, close: @escaping (_ isAnswered: Bool) -> Void) -> UIViewController? { nil }
}
