import Foundation
import EventKit

final class EventKitCalendarSource: CalendarSource {
    var onChange: (() -> Void)?

    private let store = EKEventStore()
    private var observer: NSObjectProtocol?

    init() {
        observer = NotificationCenter.default.addObserver(
            forName: .EKEventStoreChanged, object: store, queue: .main
        ) { [weak self] _ in self?.onChange?() }
    }

    deinit {
        observer.map(NotificationCenter.default.removeObserver)
    }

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
        let calendars = store.calendars(for: .event)
        guard !calendars.isEmpty else { return [] }

        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: calendars)
        return store.events(matching: predicate).filter(Self.isHappening).map { ek in
            SourceEvent(
                id: ek.eventIdentifier ?? ek.calendarItemIdentifier,
                title: ek.title ?? "(No title)",
                start: ek.startDate,
                end: ek.endDate,
                isAllDay: ek.isAllDay,
                location: ek.location,
                calendarName: ek.calendar?.title,
                cgColor: ek.calendar?.cgColor,
                isReadOnly: ek.calendar?.allowsContentModifications == false
            )
        }
    }

    /// Cancelled events and invitations the user declined aren't part of their day.
    private static func isHappening(_ event: EKEvent) -> Bool {
        event.status != .canceled
            && event.attendees?.first(where: \.isCurrentUser)?.participantStatus != .declined
    }
}
