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
    /// Cancelled, or an invitation that was declined.
    var isOff = false
    /// Set on an invitation that waits for an answer: who sent it, or nothing if that isn't known.
    var askedBy: String?

    /// The same for every time of a repeating event. EventKit adds the original date to the
    /// identifier of one that was changed by itself.
    var series: String { id.components(separatedBy: "/RID=")[0] }
}

/// Calendars can be shared or published as availability only. Next to the calendar they
/// were made from, their events are copies with the title replaced by a status.
extension [SourceEvent] {
    /// Drops what is off, and what mirrored calendars add nothing with: free time, a maybe
    /// without a name, and copies of events with a real title. Those that are off count here,
    /// or declining one would bring out its copy. Any other "Busy" stays; it's all we know.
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
    /// There are others like it.
    var repeats = false
    /// They are told.
    var hasGuests = false
}

struct EventCalendar: Identifiable, Equatable {
    let id: String
    let title: String
    let cgColor: CGColor?
}

enum CalendarWriteError: LocalizedError {
    case noCalendar, notFound

    var errorDescription: String? {
        switch self {
        case .noCalendar: String(localized: "That calendar can't be added to any more. Choose another one.")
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
    /// What a new event like that one would be.
    func copy(ofEvent id: String, start: Date) -> NewEvent?
    /// The provider's own screen to finish a new event on, with what an app can't set, such as
    /// guests. Closes with whether it was saved.
    func editor(for event: NewEvent, close: @escaping (Bool) -> Void) -> UIViewController?
    /// The provider's own screen for an event, to read all of it, change it or answer it.
    /// `start` tells the repeats of one event apart. Nil if it isn't there any more.
    func screen(forEvent id: String, start: Date, close: @escaping () -> Void) -> UIViewController?
}

extension CalendarSource {
    var hasToAsk: Bool { false }
    func copy(ofEvent id: String, start: Date) -> NewEvent? { nil }
    func editor(for event: NewEvent, close: @escaping (Bool) -> Void) -> UIViewController? { nil }
    func grip(onEvent id: String, start: Date) -> Grip? { nil }
    func move(event id: String, start: Date, to slot: Slot, andLater: Bool) throws -> String { throw CalendarWriteError.notFound }
    func usualAlerts(in calendarID: String, isAllDay: Bool) -> [Int] { [] }
    func screen(forEvent id: String, start: Date, close: @escaping () -> Void) -> UIViewController? { nil }
}
