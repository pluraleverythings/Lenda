import Foundation
import SwiftUI

/// View-facing calendar state. Serves one week at a time from any `CalendarSource`,
/// addressed by a page index: 0 is the week the app was launched in.
@MainActor
final class CalendarStore: ObservableObject {
    enum AccessState: Equatable {
        case unknown
        case granted
        case denied
    }

    @Published private(set) var access: AccessState = .unknown
    @Published private(set) var lastError: String?
    /// Start of the current day. Moves on when the day changes.
    @Published private(set) var today: Date

    /// Ten years either way.
    let weekIndices = -520...520
    let calendar: Calendar
    let now: () -> Date

    private let source: CalendarSource
    private let launchDate: Date
    private var weeks: [Int: [DayBucket]] = [:]

    init(source: CalendarSource = EventKitCalendarSource(),
         calendar: Calendar = .autoupdatingCurrent,
         now: @escaping () -> Date = Date.init) {
        self.source = source
        self.calendar = calendar
        self.now = now
        launchDate = now()
        today = calendar.startOfDay(for: launchDate)
        source.onChange = { [weak self] in
            MainActor.assumeIsolated { self?.invalidate() }
        }
    }

    // MARK: - Lifecycle

    /// Call whenever the app comes to the front, including at launch.
    func becameActive() async {
        dayChanged()
        do {
            let state: AccessState = try await source.requestAccess() ? .granted : .denied
            lastError = nil
            if access != state { access = state }
        } catch {
            // A hiccup on the way back in is no reason to take away a planner that works.
            if access != .granted { access = .denied }
            lastError = error.localizedDescription
        }
        guard access == .granted else { return }
        source.refresh()
        invalidate()
    }

    func dayChanged() {
        let current = calendar.startOfDay(for: now())
        if current != today { today = current }
    }

    private func invalidate() {
        weeks.removeAll()
        objectWillChange.send()
    }

    // MARK: - Weeks

    /// The page holding `date`, limited to the pages that exist.
    func weekIndex(for date: Date) -> Int {
        // Rounded, because a clock change makes some weeks an hour short or long.
        let distance = weekStart(containing: date).timeIntervalSince(weekStart(containing: launchDate))
        let weeks = Int((distance / (7 * 86_400)).rounded())
        return min(weekIndices.upperBound, max(weekIndices.lowerBound, weeks))
    }

    func weekStart(at index: Int) -> Date {
        let first = weekStart(containing: launchDate)
        return startOfDay(calendar.date(byAdding: .weekOfYear, value: index, to: first) ?? first)
    }

    /// The seven days of a week. Loaded on first use and kept until something changes.
    func days(inWeek index: Int) -> [DayBucket] {
        guard access == .granted else { return [] }
        if let cached = weeks[index] { return cached }

        let first = weekStart(at: index)
        let bounds = (0...7).map { startOfDay(calendar.date(byAdding: .day, value: $0, to: first) ?? first) }
        let events = source.events(from: bounds[0], to: bounds[7])
        let days = (0..<7).map {
            DayBucket(interval: DateInterval(start: bounds[$0], end: bounds[$0 + 1]), sources: events)
        }
        weeks[index] = days
        return days
    }

    /// Where clocks change at midnight, a day can start at 01:00. Adding days to such a
    /// start keeps the 01:00, so every computed day goes through here.
    private func startOfDay(_ date: Date) -> Date { calendar.startOfDay(for: date) }

    private func weekStart(containing date: Date) -> Date {
        calendar.dateInterval(of: .weekOfYear, for: date)?.start ?? calendar.startOfDay(for: date)
    }
}
