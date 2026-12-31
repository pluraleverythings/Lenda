import UIKit
import Foundation
@testable import Lenda

final class FakeCalendarSource: CalendarSource {
    enum AccessOutcome {
        case grant
        case deny
        case throwError(Error)
    }

    var accessOutcome: AccessOutcome = .grant
    var events: [SourceEvent] = []
    var hasToAsk = false

    var onChange: (() -> Void)?
    private(set) var refreshCount = 0
    /// How often events were asked for.
    var queryCount = 0
    /// How often everything else waited for them.
    var blockingCount = 0
    private(set) var lastQueryWasOnMain = false
    /// Called in the middle of a query.
    var onQuery: (() -> Void)?

    func requestAccess() async throws -> Bool {
        switch accessOutcome {
        case .grant: return true
        case .deny: return false
        case .throwError(let e): throw e
        }
    }

    func refresh() { refreshCount += 1 }

    var calendars: [EventCalendar] { writableCalendars }
    var writableCalendars = [EventCalendar(id: "home", title: "Home", cgColor: nil)]
    var writeError: Error?

    func add(_ event: NewEvent) throws -> SavedEvent {
        if let writeError { throw writeError }
        let new = SourceEvent.make(title: event.title, start: event.slot.start, end: event.slot.end,
                                   isAllDay: event.slot.isAllDay, location: event.location, calendar: event.calendarID)
        events.append(new)
        return SavedEvent(id: new.id, event: event)
    }

    func remove(_ saved: SavedEvent) throws {
        if let writeError { throw writeError }
        events.removeAll { $0.id == saved.id }
    }

    var allowsReminders = true
    var ticked: [String] = []
    func showReminders(_ isOn: Bool, asking: Bool) async -> Bool { isOn && allowsReminders }
    func tick(reminder id: String, due: Date) throws { if let writeError { throw writeError } else { ticked.append(id) } }
    func untick(reminder id: String) throws { ticked.removeAll { $0 == id } }

    var grip: Grip? = Grip()
    private(set) var moves: [(id: String, andLater: Bool)] = []

    func grip(onEvent id: String, start: Date) -> Grip? { grip }

    func move(event id: String, start: Date, to slot: Slot, andLater: Bool) throws -> String {
        if let writeError { throw writeError }
        guard let index = events.firstIndex(where: { $0.id == id && $0.start == start }) else { throw CalendarWriteError.notFound }
        moves.append((id, andLater))
        let new = SourceEvent.make(id: id + "'", title: events[index].title, start: slot.start, end: slot.end)
        events[index] = new
        return new.id
    }

    func put(event id: String, start: Date, on calendarID: String) throws -> String {
        if let writeError { throw writeError }
        guard let old = events.first(where: { $0.id == id && $0.start == start }) else { throw CalendarWriteError.notFound }
        // All of a series, which is called something else there.
        events = events.map { $0.id == id ? .make(id: id + "'", title: old.title, start: $0.start, end: $0.end, calendar: calendarID) : $0 }
        return id + "'"
    }

    private(set) var opened: (id: String, start: Date)?
    /// As the screen does, saying whether an answer was given.
    private(set) var closeOpened: (Bool) -> Void = { _ in }

    func screen(forEvent id: String, start: Date, close: @escaping (Bool) -> Void) -> UIViewController? {
        opened = (id, start)
        closeOpened = close
        return UIViewController()
    }

    func events(from start: Date, to end: Date) -> [SourceEvent] {
        queryCount += 1
        if Thread.isMainThread { blockingCount += 1 }
        lastQueryWasOnMain = Thread.isMainThread
        onQuery?()
        return events.filter { $0.start < end && $0.end > start }
    }
}

extension SourceEvent {
    /// Convenience builder used by tests.
    static func make(
        id: String = UUID().uuidString,
        title: String = "Event",
        start: Date,
        end: Date,
        isAllDay: Bool = false,
        location: String? = nil,
        isReadOnly: Bool = false,
        calendar: String? = nil,
        color: CGColor? = nil
    ) -> SourceEvent {
        SourceEvent(
            id: id,
            title: title,
            start: start,
            end: end,
            isAllDay: isAllDay,
            location: location,
            calendarID: calendar,
            calendarName: calendar,
            cgColor: color,
            isReadOnly: isReadOnly
        )
    }
}

enum TestDate {
    static let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    static let mondayCalendar: Calendar = {
        var c = calendar
        c.firstWeekday = 2
        return c
    }()

    /// `2025-03-10 09:00:00 UTC` — a known wall-clock Monday for stability.
    static let referenceToday: Date = {
        var comps = DateComponents()
        comps.year = 2025; comps.month = 3; comps.day = 10
        comps.hour = 9; comps.minute = 0
        return calendar.date(from: comps)!
    }()

    static func date(year: Int = 2025, month: Int = 3, day: Int = 10,
                     hour: Int = 0, minute: Int = 0) -> Date {
        var comps = DateComponents()
        comps.year = year; comps.month = month; comps.day = day
        comps.hour = hour; comps.minute = minute
        return calendar.date(from: comps)!
    }
}
