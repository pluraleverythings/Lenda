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

/// An event to be written to a calendar.
struct NewEvent: Equatable {
    var title: String
    var slot: Slot
    var location: String?
    var calendarID: String
}

/// An event this app has written.
struct SavedEvent: Equatable {
    let id: String?
    let event: NewEvent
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
        case .notFound: String(localized: "The event has changed since. Remove it in the Calendar app.")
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
    func add(_ event: NewEvent) throws -> SavedEvent
    /// Removes that one event, or throws and removes nothing.
    func remove(_ saved: SavedEvent) throws
    /// The provider's own screen for an event, to read all of it, change it or answer it.
    /// `start` tells the repeats of one event apart. Nil if it isn't there any more.
    func screen(forEvent id: String, start: Date, close: @escaping () -> Void) -> UIViewController?
}

extension CalendarSource {
    var hasToAsk: Bool { false }
    func screen(forEvent id: String, start: Date, close: @escaping () -> Void) -> UIViewController? { nil }
}
