import Foundation
import CoreGraphics

/// Plain-data event from any calendar provider. Decoupled from EventKit so the rest of
/// the app — and tests — never import EventKit.
struct SourceEvent: Equatable {
    let id: String
    let title: String
    let start: Date
    let end: Date
    let isAllDay: Bool
    let location: String?
    let calendarName: String?
    let cgColor: CGColor?
}

/// A read-only view of "the user's calendar". The production implementation lives in
/// `EventKitCalendarSource`; tests pass a fake.
protocol CalendarSource: AnyObject {
    /// Called on the main thread when events may have changed.
    var onChange: (() -> Void)? { get set }
    func requestAccess() async throws -> Bool
    /// Ask the provider to look for new accounts and calendars. May lead to `onChange`.
    func refresh()
    func events(from start: Date, to end: Date) -> [SourceEvent]
}
