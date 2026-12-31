import Foundation
import EventKit
import UIKit

final class EventKitCalendarSource: CalendarSource {
    var onChange: (() -> Void)?

    private let store = EKEventStore()
    private var observer: NSObjectProtocol?

    init() {
        observer = NotificationCenter.default.addObserver(
            forName: .EKEventStoreChanged, object: store, queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            onChange?()
            if showsReminders { Task { @MainActor in if await self.readReminders() { self.onChange?() } } }
        }
    }

    deinit {
        observer.map(NotificationCenter.default.removeObserver)
    }

    /// With leave only to add events, it asks for the rest.
    var hasToAsk: Bool { [.notDetermined, .writeOnly].contains(EKEventStore.authorizationStatus(for: .event)) }

    func requestAccess() async throws -> Bool {
        try await store.requestFullAccessToEvents()
    }

    /// Without this, a CalDAV/iCloud account added after launch is silently absent from
    /// queries. Kept out of `events(from:to:)` because it can itself post a change.
    func refresh() {
        store.refreshSourcesIfNecessary()
    }

    func events(from start: Date, to end: Date) -> [SourceEvent] {
        // `calendars: nil` is documented as "all calendars" but in practice
        // quietly skips some subscribed/remote calendars in mixed setups.
        // Enumerate every event-type calendar the app has access to and pass
        // the explicit list so nothing gets dropped.
        let due = reminders.filter { $0.start < end && $0.end > start }
        let calendars = store.calendars(for: .event)
        guard !calendars.isEmpty else { return due }

        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: calendars)
        return store.events(matching: predicate).map { ek in
            SourceEvent(
                id: Self.id(of: ek),
                title: ek.title.flatMap { $0.allSatisfy(\.isWhitespace) ? nil : $0 } ?? String(localized: "(No title)"),
                start: ek.startDate,
                end: ek.endDate,
                isAllDay: ek.isAllDay,
                location: ek.location,
                calendarID: ek.calendar?.calendarIdentifier,
                calendarName: ek.calendar?.title,
                cgColor: ek.calendar?.cgColor,
                isReadOnly: ek.calendar?.allowsContentModifications == false,
                isOff: ek.status == .canceled,
                answer: Self.answer(to: ek)
            )
        } + due
    }

    var calendars: [EventCalendar] {
        func sorted(_ calendars: [EKCalendar]) -> [EventCalendar] {
            calendars.map(EventCalendar.init).sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        }
        return sorted(store.calendars(for: .event)) + (showsReminders ? sorted(store.calendars(for: .reminder)) : [])
    }

    // MARK: - Reminders

    private var showsReminders = false
    /// Those still to do that have a date. They can't be read while someone waits, so they are kept.
    private var kept: [Due] = []
    /// Events are also read off the main thread.
    private let lock = NSLock()

    private struct Due: Equatable {
        let id, title: String
        /// Not as a date, which would be another day in another time zone.
        let when: DateComponents
        let list: EventCalendar

        var date: Date? { when.dueDate(in: .current) }
    }

    /// Made anew each time, because what is overdue moves along with today.
    private var reminders: [SourceEvent] {
        lock.withLock { kept }.compactMap { due in
            due.date.map { SourceEvent(reminder: due.id, title: due.title, due: $0, hasTime: due.when.hour != nil, list: due.list, now: .now, calendar: .current) }
        }
    }

    @MainActor func showReminders(_ isOn: Bool, asking: Bool) async -> Bool {
        var isAllowed = EKEventStore.authorizationStatus(for: .reminder) == .fullAccess
        if isOn, !isAllowed, asking { isAllowed = (try? await store.requestFullAccessToReminders()) ?? false }
        showsReminders = isOn && isAllowed
        if showsReminders { _ = await readReminders() } else { lock.withLock { kept = [] } }
        return showsReminders
    }

    /// Returns whether anything is different.
    @MainActor private func readReminders() async -> Bool {
        let predicate = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)
        let found: [Due]? = await withCheckedContinuation { done in
            store.fetchReminders(matching: predicate) { reminders in
                done.resume(returning: reminders?.compactMap { reminder in
                    guard let due = reminder.dueDateComponents, let list = reminder.calendar else { return nil }
                    return Due(id: reminder.calendarItemIdentifier, title: reminder.title.flatMap { $0.allSatisfy(\.isWhitespace) ? nil : $0 } ?? String(localized: "(No title)"), when: due, list: EventCalendar(list))
                })
            }
        }
        return lock.withLock {
            guard showsReminders, let found, kept != found else { return false }
            kept = found
            return true
        }
    }

    /// The dates of the one ticked last. One that repeats goes on to its next.
    private var ticked: (id: String, start: DateComponents?, due: DateComponents?, alarms: [EKAlarm]?)?

    func tick(reminder id: String, due: Date) throws {
        guard let reminder = store.calendarItem(withIdentifier: id) as? EKReminder, !reminder.isCompleted,
              reminder.dueDateComponents?.dueDate(in: .current) == due else { throw CalendarWriteError.notFound }
        let before = (id, reminder.startDateComponents, reminder.dueDateComponents, reminder.alarms?.compactMap { $0.copy() as? EKAlarm })
        reminder.isCompleted = true
        try save(reminder)
        ticked = before
        lock.withLock { kept.removeAll { $0.id == id } }    // the next one follows with the store's notice
    }

    func untick(reminder id: String) throws {
        guard let ticked, ticked.id == id, let reminder = store.calendarItem(withIdentifier: id) as? EKReminder else { throw CalendarWriteError.notFound }
        reminder.isCompleted = false
        if reminder.dueDateComponents != ticked.due {
            reminder.startDateComponents = ticked.start
            reminder.dueDateComponents = ticked.due
            reminder.alarms = ticked.alarms
        }
        try save(reminder)
    }

    private func save(_ reminder: EKReminder) throws {
        do { try store.save(reminder, commit: true) } catch {
            reminder.reset()
            throw error
        }
    }

    var writableCalendars: [EventCalendar] { writable().map(EventCalendar.init) }

    private func writable() -> [EKCalendar] {
        let standard = store.defaultCalendarForNewEvents?.calendarIdentifier
        return store.calendars(for: .event).filter(\.allowsContentModifications)
            .sorted {
                ($0.calendarIdentifier == standard ? 0 : 1, $0.title) < ($1.calendarIdentifier == standard ? 0 : 1, $1.title)
            }
    }

    /// An event that is never saved has those the user chose in Settings, for its account.
    func usualAlerts(in calendarID: String, isAllDay: Bool) -> [Int] {
        guard let calendar = store.calendar(withIdentifier: calendarID) else { return [] }
        let event = EKEvent(eventStore: store)
        event.calendar = calendar
        event.isAllDay = isAllDay
        event.startDate = .now
        event.endDate = .now
        return Self.alerts(of: event)
    }

    func add(_ new: NewEvent) throws -> SavedEvent {
        let event = try make(new)
        try store.save(event, span: .thisEvent, commit: true)
        return SavedEvent(id: event.eventIdentifier, event: new)
    }

    func editor(for new: NewEvent, close: @escaping (String?) -> Void) -> UIViewController? {
        (try? make(new)).map { EditScreen(event: $0, store: store, close: close) }
    }

    func copy(ofEvent id: String, start: Date) -> NewEvent? {
        guard let event = find(id, start) else { return nil }
        let slot = Slot(start: event.startDate, end: event.endDate)
        return NewEvent(title: event.title ?? "", slot: event.isAllDay ? slot.wholeDays(in: .current) : slot, location: event.location,
                        calendarID: event.calendar?.calendarIdentifier ?? "", alerts: Self.alerts(of: event), notes: event.notes, url: event.url)
    }

    private static func alerts(of event: EKEvent) -> [Int] {
        event.alarms?.filter { $0.absoluteDate == nil && $0.structuredLocation == nil }.map { Int(-$0.relativeOffset / 60) } ?? []
    }

    private func make(_ new: NewEvent) throws -> EKEvent {
        guard let calendar = store.calendar(withIdentifier: new.calendarID), calendar.allowsContentModifications else {
            throw CalendarWriteError.noCalendar
        }
        let event = EKEvent(eventStore: store)
        event.calendar = calendar
        event.title = new.title
        event.location = new.location
        event.notes = new.notes
        event.url = new.url
        event.isAllDay = new.slot.isAllDay
        event.timeZone = new.slot.isAllDay ? nil : .current
        event.startDate = new.slot.start
        // EventKit's whole days end within the last one, not at the midnight after it.
        event.endDate = new.slot.isAllDay ? new.slot.end - 1 : new.slot.end
        if let repeats = new.repeats { event.recurrenceRules = [EKRecurrenceRule(repeats)] }
        // Left alone, it keeps the usual ones.
        // ponytail: an account that takes only one (Exchange) drops the second without a word; compare after saving if that is missed.
        if let alerts = new.alerts { event.alarms = alerts.map { EKAlarm(relativeOffset: Double($0) * -60) } }
        return event
    }

    func remove(_ saved: SavedEvent) throws {
        // A sync can change the identifier. Never look for one like it: it could be another event.
        guard let event = saved.id.flatMap(store.event(withIdentifier:)) else {
            throw CalendarWriteError.notFound
        }
        // By its identifier that is the first one, so this takes all of them.
        try store.remove(event, span: .futureEvents, commit: true)
    }

    func grip(onEvent id: String, start: Date) -> Grip? {
        guard let event = find(id, start), Self.canChange(event) else { return nil }
        return Grip(repeats: event.hasRecurrenceRules || event.isDetached, later: Self.later(isDetached: event.isDetached, rules: event.recurrenceRules ?? [], isHere: event.timeZone.map { $0.secondsFromGMT(for: start) == TimeZone.current.secondsFromGMT(for: start) } ?? true),
                    hasGuests: event.hasAttendees,
                    // Guests were invited from an account, and can't be taken along to another.
                    calendars: writable().filter { !event.hasAttendees || $0.source?.sourceIdentifier == event.calendar?.source?.sourceIdentifier }.map(EventCalendar.init))
    }

    /// As tried out on iOS 26: moved past the date it ends on, a series loses its last ones for good.
    /// One that was changed by itself doesn't lead the others, and of several weekdays they collide.
    /// In another time zone the same day here can be two there.
    static func later(isDetached: Bool, rules: [EKRecurrenceRule], isHere: Bool) -> Grip.Later {
        guard !isDetached, isHere, rules.count == 1, rules[0].recurrenceEnd?.endDate == nil else { return .no }
        return rules[0].frequency == .weekly && rules[0].daysOfTheWeek?.count ?? 1 <= 1 ? .anywhere : .atOtherHours
    }

    func move(event id: String, start: Date, to slot: Slot, andLater: Bool) throws -> String {
        guard let event = find(id, start) else { throw CalendarWriteError.notFound }
        event.startDate = slot.start
        event.endDate = slot.end
        do {
            // The days it repeats on move along with it.
            try store.save(event, span: andLater ? .futureEvents : .thisEvent, commit: true)
        } catch {
            event.reset()    // or it would still look moved
            throw error
        }
        return Self.id(of: event)
    }

    /// As tried out on iOS 26: whichever one of a series is saved, and with either span, all of it goes
    /// along, those that were changed or taken out by themselves too.
    func put(event id: String, start: Date, on calendarID: String) throws -> String {
        guard let event = find(id, start) else { throw CalendarWriteError.notFound }
        guard let calendar = store.calendar(withIdentifier: calendarID), calendar.allowsContentModifications else { throw CalendarWriteError.noCalendar }
        if calendar.source?.sourceIdentifier != event.calendar?.source?.sourceIdentifier, hasGuests(event) { throw CalendarWriteError.guests }
        event.calendar = calendar
        do { try store.save(event, span: .thisEvent, commit: true) } catch {
            event.reset()    // or it would still look moved
            throw error
        }
        return Self.id(of: event)
    }

    /// They may be invited to only one of a series.
    // ponytail: looks two years either way, as far as one query goes. Past that, guests go unnoticed.
    private func hasGuests(_ event: EKEvent) -> Bool {
        guard !event.hasAttendees, event.hasRecurrenceRules || event.isDetached, let calendar = event.calendar else { return event.hasAttendees }
        let years = 2.0 * 365 * 86_400, series = SourceEvent.series(of: Self.id(of: event))
        return store.events(matching: store.predicateForEvents(withStart: event.startDate - years, end: event.startDate + years, calendars: [calendar]))
            .contains { $0.hasAttendees && SourceEvent.series(of: Self.id(of: $0)) == series }
    }

    func screen(forEvent id: String, start: Date, close: @escaping (_ isAnswered: Bool) -> Void) -> UIViewController? {
        find(id, start).map { event in
            Self.canChange(event) ? EditScreen(event: event, store: store) { _ in close(false) } : EventScreen(event: event, close: close)
        }
    }

    private static func answer(to event: EKEvent) -> Answer? {
        switch event.attendees?.first(where: \.isCurrentUser)?.participantStatus {
        case .pending: event.organizer?.isCurrentUser == true ? nil : .waiting(from: event.organizer?.name)
        case .accepted: .accepted
        case .tentative: .maybe
        case .declined: .declined
        default: nil
        }
    }

    /// Not an invitation, where that is up to who sent it.
    private static func canChange(_ event: EKEvent) -> Bool {
        event.calendar?.allowsContentModifications == true
            && (event.organizer?.isCurrentUser ?? !(event.attendees ?? []).contains(where: \.isCurrentUser))
    }

    /// Looking it up by identifier alone gives the first of a repeating event.
    private func find(_ id: String, _ start: Date) -> EKEvent? {
        let around = store.predicateForEvents(withStart: start - 1, end: start + 1, calendars: store.calendars(for: .event))
        let events = store.events(matching: around).filter { $0.startDate == start }
        // It has another identifier once it was changed by itself, as by an answer to only this one.
        return events.first { Self.id(of: $0) == id } ?? events.first { SourceEvent.series(of: Self.id(of: $0)) == SourceEvent.series(of: id) }
    }

    private static func id(of event: EKEvent) -> String { event.eventIdentifier ?? event.calendarItemIdentifier }
}

private extension EKRecurrenceRule {
    convenience init(_ repeats: Repeats) {
        let unit: EKRecurrenceFrequency = switch repeats.unit {
        case .day: .daily
        case .week: .weekly
        case .month: .monthly
        case .year: .yearly
        }
        let days = repeats.days.sorted().compactMap(EKWeekday.init).map { EKRecurrenceDayOfWeek($0) }
        // Up to the end of that day.
        let end = repeats.until.flatMap { Calendar.current.dateInterval(of: .day, for: $0) }.map { EKRecurrenceEnd(end: $0.end - 1) }
        self.init(recurrenceWith: unit, interval: repeats.every, daysOfTheWeek: days.isEmpty ? nil : days, daysOfTheMonth: nil,
                  monthsOfTheYear: nil, weeksOfTheYear: nil, daysOfTheYear: nil, setPositions: nil, end: end)
    }
}

private extension EventCalendar {
    init(_ calendar: EKCalendar) {
        self.init(id: calendar.calendarIdentifier, title: calendar.title, cgColor: calendar.cgColor, isList: calendar.allowedEntityTypes == .reminder,
                  isOutlook: calendar.source?.sourceType == .exchange && calendar.allowedEntityTypes.contains(.event), account: calendar.source?.title)
    }
}
