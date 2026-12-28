import Foundation
import SwiftUI

/// View-facing calendar state. Serves days from any `CalendarSource`, loading them a few
/// weeks at a time. Week 0 is the one the app was launched in, and day 0 is its first day.
@MainActor
final class CalendarStore: ObservableObject {
    enum AccessState: Equatable {
        case unknown
        case granted
        case denied
    }

    @Published private(set) var access: AccessState = .unknown
    @Published private(set) var lastError: String?
    /// What was added last, for as long as it can be undone.
    @Published private(set) var lastAdded: SavedEvent?
    /// The event being written, to be sketched on its day.
    @Published var outline: Outline?
    /// The event whose own screen is open.
    @Published private(set) var opened: DayEvent?
    /// By identifier. Their events are left out everywhere.
    @Published private(set) var hiddenCalendars: Set<String> {
        didSet { settings.set(hiddenCalendars.sorted(), forKey: "hiddenCalendars") }
    }
    /// The one shown or hidden last, kept at hand to do so again.
    @Published private(set) var quickCalendar: String? {
        didSet { settings.set(quickCalendar, forKey: "quickCalendar") }
    }
    /// Start of the current day. Moves on when the day changes.
    @Published private(set) var today: Date

    /// Ten years either way.
    let weekIndices = -520...520
    var dayIndices: ClosedRange<Int> { weekIndices.lowerBound * 7...weekIndices.upperBound * 7 + 6 }
    let calendar: Calendar
    let now: () -> Date

    private let source: CalendarSource
    private let settings: UserDefaults
    /// Year, month and day, so that week 0 stays the same week in another time zone.
    private let launchDay: DateComponents
    /// What was read, by block of weeks, hidden calendars included.
    private var blocks: [Int: [SourceEvent]] = [:]
    private var weeks: [Int: [DayBucket]] = [:]

    init(source: CalendarSource = EventKitCalendarSource(),
         calendar: Calendar = .autoupdatingCurrent,
         now: @escaping () -> Date = Date.init,
         settings: UserDefaults = .standard) {
        self.source = source
        self.settings = settings
        hiddenCalendars = Set(settings.stringArray(forKey: "hiddenCalendars") ?? [])
        quickCalendar = settings.string(forKey: "quickCalendar")
        self.calendar = calendar
        self.now = now
        let today = calendar.startOfDay(for: now())
        self.today = today
        launchDay = calendar.dateComponents([.year, .month, .day], from: today)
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
        invalidate()    // a new time zone moves every midnight
    }

    private func invalidate() {
        blocks.removeAll()
        weeks.removeAll()
        objectWillChange.send()
    }

    // MARK: - Calendars

    var calendars: [EventCalendar] { source.calendars }

    func toggle(_ calendar: EventCalendar) {
        if hiddenCalendars.remove(calendar.id) == nil { hiddenCalendars.insert(calendar.id) }
        quickCalendar = calendar.id
        weeks.removeAll()
    }

    func showAllCalendars() {
        hiddenCalendars = []
        weeks.removeAll()
    }

    // MARK: - Adding

    var writableCalendars: [EventCalendar] { source.writableCalendars }

    /// The hidden calendar that the last event added made visible.
    private var broughtOut: String?

    func add(_ event: NewEvent) throws {
        lastAdded = try source.add(event)
        broughtOut = hiddenCalendars.remove(event.calendarID)    // what was just added has to be in sight
        invalidate()    // the source's own notice may take a while
    }

    /// Only ever removes what `add` put there.
    func undoAdd() throws {
        guard let saved = lastAdded else { return }
        try source.remove(saved)
        lastAdded = nil
        if let broughtOut { hiddenCalendars.insert(broughtOut) }
        invalidate()
    }

    func forgetAdded() { if lastAdded != nil { lastAdded = nil } }

    // MARK: - Opening

    /// It may be changed there, so what was added can't simply be undone any more.
    func open(_ event: DayEvent) {
        forgetAdded()
        opened = event
    }

    func closeOpened() { opened = nil }

    func screen(for event: DayEvent, close: @escaping () -> Void) -> UIViewController? {
        source.screen(forEvent: event.sourceID, start: event.start, close: close)
    }

    // MARK: - Days

    func dayIndex(for date: Date) -> Int {
        let week = weekIndex(for: date)
        let days = (startOfDay(date).timeIntervalSince(weekStart(at: week)) / 86_400).rounded()
        return week * 7 + min(6, max(0, Int(days)))
    }

    /// The day a week stands for when none in it was chosen: today, or else the first shown.
    func mainDay(inWeek week: Int, showsWeekend: Bool) -> Int {
        if week == weekIndex(for: today) { return dayIndex(for: today) }
        return week * 7 + (days(inWeek: week).firstIndex { showsWeekend || !calendar.isDateInWeekend($0.date) } ?? 0)
    }

    func date(at index: Int) -> Date {
        let first = weekStart(at: 0)
        return startOfDay(calendar.date(byAdding: .day, value: index, to: first) ?? first)
    }

    /// Nil without access to the calendar.
    func day(at index: Int) -> DayBucket? {
        let week = Int((Double(index) / 7).rounded(.down))
        let days = days(inWeek: week)
        return days.isEmpty ? nil : days[index - week * 7]
    }

    // MARK: - Weeks

    /// The page holding `date`, limited to the pages that exist.
    func weekIndex(for date: Date) -> Int {
        // Rounded, because a clock change makes some weeks an hour short or long.
        let distance = weekStart(containing: date).timeIntervalSince(firstWeek)
        let weeks = Int((distance / (7 * 86_400)).rounded())
        return min(weekIndices.upperBound, max(weekIndices.lowerBound, weeks))
    }

    func weekStart(at index: Int) -> Date {
        startOfDay(calendar.date(byAdding: .weekOfYear, value: index, to: firstWeek) ?? firstWeek)
    }

    /// The seven days of a week. Loaded on first use and kept until something changes.
    func days(inWeek index: Int) -> [DayBucket] {
        guard access == .granted else { return [] }
        if weeks[index] == nil { load(blockHolding: index) }
        return weeks[index] ?? []
    }

    /// The year knob shows months at once, so weeks are fetched eight to a query.
    private func load(blockHolding index: Int) {
        let size = 8
        let first = Int((Double(index) / Double(size)).rounded(.down)) * size
        // A second early, or a zero-length event right at the start could be left out.
        let all = blocks[first] ?? source.events(from: weekStart(at: first) - 1, to: weekStart(at: first + size)).withoutMirrored
        blocks[first] = all
        // After leaving out copies, or hiding a calendar would bring out the "Busy" ones of it.
        let events = all.filter { !hiddenCalendars.contains($0.calendarID ?? "") }
        for week in first..<first + size {
            let start = weekStart(at: week)
            let bounds = (0...7).map { startOfDay(calendar.date(byAdding: .day, value: $0, to: start) ?? start) }
            let inWeek = events.filter { $0.start < bounds[7] && $0.end >= bounds[0] }
            weeks[week] = (0..<7).map {
                DayBucket(interval: DateInterval(start: bounds[$0], end: bounds[$0 + 1]), sources: inWeek)
            }
        }
    }

    /// Where clocks change at midnight, a day can start at 01:00. Adding days to such a
    /// start keeps the 01:00, so every computed day goes through here.
    private func startOfDay(_ date: Date) -> Date { calendar.startOfDay(for: date) }

    private var firstWeek: Date { weekStart(containing: calendar.date(from: launchDay) ?? today) }

    private func weekStart(containing date: Date) -> Date {
        calendar.dateInterval(of: .weekOfYear, for: date)?.start ?? calendar.startOfDay(for: date)
    }
}
