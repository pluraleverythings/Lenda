import Foundation
import SwiftUI

/// View-facing calendar state. Serves days from any `CalendarSource`, loading them a few
/// weeks at a time. Week 0 is the one the app was launched in, and day 0 is its first day.
@MainActor
final class CalendarStore: ObservableObject {
    enum AccessState: Equatable {
        case unknown
        /// Nobody has been asked yet.
        case unasked
        case granted
        case denied
    }

    @Published private(set) var access: AccessState = .unknown
    @Published private(set) var lastError: String?
    /// What was done last, for as long as it can be undone.
    @Published private(set) var lastChange: Change?
    enum Change: Equatable { case added(SavedEvent), moved(Move), put(Put), ticked(DayEvent) }
    var lastAdded: SavedEvent? { if case .added(let saved) = lastChange { saved } else { nil } }
    /// An event dropped on another time, while it is asked what that is to do.
    @Published var asking: Move?
    /// Why something wasn't done.
    @Published var problem: String?
    /// The event being written, to be sketched on its day.
    @Published var outline: Outline?
    /// An event is being written, wherever it is to go. Nothing else changes meanwhile, because there
    /// is no place for its Undo. Not published: it is asked when something is opened or picked up.
    var isWriting = false
    /// Where on the screen that event is: in its panel, and sketched on the dials. Not published,
    /// because nothing is drawn from it until it is added.
    var places: [Place: CGRect] = [:]
    enum Place { case panel, day, week, month }
    /// Where a finger on a dial asked for a new event.
    @Published var wanted: Slot?
    /// What another event is to be like.
    @Published var copied: NewEvent?
    /// The event whose own screen is open.
    @Published private(set) var opened: DayEvent?
    /// By identifier. Their events are left out everywhere.
    @Published private(set) var hiddenCalendars: Set<String> {
        didSet {
            known = nil
            settings.set(hiddenCalendars.sorted(), forKey: "hiddenCalendars")
        }
    }
    /// What was declined is left out, unless asked for.
    @Published var showsDeclined: Bool {
        didSet {
            settings.set(showsDeclined, forKey: "showsDeclined")
            weeks.removeAll()
        }
    }
    /// The one shown or hidden last, kept at hand to do so again.
    @Published private(set) var quickCalendar: String? {
        didSet { settings.set(quickCalendar, forKey: "quickCalendar") }
    }
    /// When the app was last looked at, for a moment after coming back to it. Not published,
    /// because everything is read again then anyway.
    private(set) var lastLook: Date?
    /// Start of the current day. Moves on when the day changes.
    @Published private(set) var today: Date

    /// Ten years either way.
    let weekIndices = -520...520
    var dayIndices: ClosedRange<Int> { weekIndices.lowerBound * 7...weekIndices.upperBound * 7 + 6 }
    let calendar: Calendar
    let now: () -> Date

    /// Goes up whenever what was read may be out of date.
    private(set) var revision = 0

    /// What is on the days besides the calendars. Nil for Siri, who would say it aloud.
    let galendar: Galendar?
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
         settings: UserDefaults = .standard,
         galendar: Galendar? = nil) {
        self.source = source
        self.galendar = galendar
        self.settings = settings
        hiddenCalendars = Set(settings.stringArray(forKey: "hiddenCalendars") ?? [])
        showsDeclined = settings.bool(forKey: "showsDeclined")
        quickCalendar = settings.string(forKey: "quickCalendar")
        self.calendar = calendar
        self.now = now
        let today = calendar.startOfDay(for: now())
        self.today = today
        launchDay = calendar.dateComponents([.year, .month, .day], from: today)
        source.onChange = { [weak self] in
            MainActor.assumeIsolated { self?.invalidate() }
        }
        // The calendars are still as they were read, which takes a while.
        galendar?.changed = { [weak self] in
            self?.weeks.removeAll()
            self?.objectWillChange.send()
        }
    }

    // MARK: - Lifecycle

    /// Call whenever the app comes to the front, including at launch.
    func becameActive() async {
        if let last = settings.object(forKey: "lastLook") as? Date, now().timeIntervalSince(last) >= 600 {
            lastLook = last
            // Only for what is on screen now, not for a day that is scrolled to later.
            Task { try? await Task.sleep(for: .seconds(1)); lastLook = nil }
        }
        galendar?.becameActive()
        dayChanged()
        if source.hasToAsk { access = .unasked } else { await connect() }
    }

    /// Call when the app leaves the front.
    func lookedAway() { settings.set(now(), forKey: "lastLook") }

    /// Asks for the calendars the first time, and from then on finds out what was answered.
    func connect() async {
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
        guard settings.bool(forKey: "showsReminders") else { return }
        showsReminders = await source.showReminders(true, asking: false)    // may have been taken back since
        invalidate()
    }

    func dayChanged() {
        let current = calendar.startOfDay(for: now())
        if current != today { today = current }
        invalidate()    // a new time zone moves every midnight
    }

    private func invalidate() {
        known = nil
        revision += 1
        blocks.removeAll()
        weeks.removeAll()
        objectWillChange.send()
    }

    // MARK: - Calendars

    var calendars: [EventCalendar] { source.calendars }

    /// Kept, because it is asked for all the time and the calendars take a while to list. A
    /// calendar that was hidden and has since gone from the phone hides nothing.
    var knowledge: Knowledge {
        if let known { return known }
        let result: Knowledge = !hiddenCalendars.isEmpty && calendars.contains { !$0.isList && hiddenCalendars.contains($0.id) } ? .some : .all
        known = result
        return result
    }
    private var known: Knowledge?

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
    func usualAlerts(in calendar: EventCalendar?, isAllDay: Bool) -> [Int] {
        calendar.map { source.usualAlerts(in: $0.id, isAllDay: isAllDay) } ?? []
    }

    /// The hidden calendar that the last event added, or put on it, made visible.
    private var broughtOut: String?

    func add(_ event: NewEvent) throws {
        lastChange = .added(try source.add(event))
        broughtOut = hiddenCalendars.remove(event.calendarID)    // what was just added has to be in sight
        invalidate()    // the source's own notice may take a while
    }

    /// Only ever removes what `add` put there.
    func undo() throws {
        switch lastChange {
        case .added(let saved):
            try source.remove(saved)
            hideAgain()
        case .moved(let move):
            _ = try source.move(event: move.id, start: move.slot.start, to: Slot(start: move.event.start, end: move.event.end), andLater: move.andLater)
        case .put(let put):
            _ = try source.put(event: put.id, start: put.event.start, on: put.event.calendarID ?? "")
            hideAgain()
        case .ticked(let event):
            try source.untick(reminder: event.sourceID)
        case nil: return
        }
        lastChange = nil
        invalidate()
    }

    private func hideAgain() { if let broughtOut { hiddenCalendars.insert(broughtOut) } }

    func forgetChange() { if lastChange != nil { lastChange = nil } }

    /// To be finished on the provider's screen.
    func editor(for event: NewEvent, close: @escaping (Bool) -> Void) -> UIViewController? {
        source.editor(for: event) { [weak self] calendar in
            if let calendar {
                self?.hiddenCalendars.remove(calendar)
                self?.invalidate()
            }
            close(calendar != nil)
        }
    }

    func duplicate(_ event: DayEvent) {
        copied = source.copy(ofEvent: event.sourceID, start: event.start)
        if copied == nil { problem = CalendarWriteError.notFound.localizedDescription }
    }

    // MARK: - Reminders

    @Published private(set) var showsReminders = false

    /// Returns false when they may not be read.
    func showReminders(_ isOn: Bool) async -> Bool {
        showsReminders = await source.showReminders(isOn, asking: true)
        settings.set(showsReminders, forKey: "showsReminders")
        invalidate()
        return showsReminders == isOn
    }

    func tick(_ event: DayEvent) {
        do {
            try source.tick(reminder: event.sourceID, due: event.reminder?.overdue ?? event.start)
            lastChange = .ticked(event)
        } catch {
            problem = error.localizedDescription
        }
        invalidate()
    }

    // MARK: - Moving

    struct Move: Equatable {
        let event: DayEvent
        let slot: Slot
        let grip: Grip
        var andLater = false
        /// What it is called once it has moved.
        var id: String

        func canTakeLater(in calendar: Calendar) -> Bool {
            switch grip.later {
            case .no: false
            case .atOtherHours: calendar.isDate(slot.start, inSameDayAs: event.start)
            case .anywhere: true
            }
        }
    }

    /// Nil when it isn't one to pick up and drop at another time.
    func grip(on event: DayEvent) -> Grip? {
        event.coversDay || event.startsEarlier || isWriting ? nil : source.grip(onEvent: event.sourceID, start: event.start)
    }

    /// What can be done with it, whenever it is. Nil if it can only be read, and answered if it is an invitation.
    func hold(on event: DayEvent) -> Grip? { source.grip(onEvent: event.sourceID, start: event.start) }

    /// At once, unless others would move or be told.
    func drop(_ event: DayEvent, at slot: Slot, _ grip: Grip) {
        guard slot.start != event.start else { return }
        let move = Move(event: event, slot: slot, grip: grip, id: event.sourceID)
        if grip.repeats || grip.hasGuests { asking = move } else { carryOut(move) }
    }

    func carryOut(_ move: Move, andLater: Bool = false) {
        do {
            var move = move
            move.andLater = andLater
            move.id = try source.move(event: move.id, start: move.event.start, to: move.slot, andLater: andLater)
            lastChange = .moved(move)
        } catch {
            problem = error.localizedDescription
        }
        invalidate()
    }

    struct Put: Equatable {
        let event: DayEvent
        let calendar: EventCalendar
        /// All of a series went along.
        let repeats: Bool
        /// What it is called there.
        let id: String
    }

    func put(_ event: DayEvent, on calendar: EventCalendar, repeats: Bool) {
        guard calendar.id != event.calendarID else { return }
        do {
            lastChange = .put(Put(event: event, calendar: calendar, repeats: repeats, id: try source.put(event: event.sourceID, start: event.start, on: calendar.id)))
            broughtOut = hiddenCalendars.remove(calendar.id)    // or it would seem to be gone
        } catch {
            problem = error.localizedDescription
        }
        invalidate()
    }

    // MARK: - Opening

    /// It may be changed there, so what was added can't simply be undone any more.
    func open(_ event: DayEvent) {
        forgetChange()
        opened = event
    }

    func closeOpened() { opened = nil }

    /// - Parameter reply: The answer that will be given on it, if that is known.
    func screen(for event: DayEvent, giving reply: Answer? = nil, close: @escaping () -> Void) -> UIViewController? {
        source.screen(forEvent: event.sourceID, start: event.start) { [weak self] isAnswered in
            if isAnswered { self?.took(reply, to: event) }
            close()
        }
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

    /// Only if its calendars were read already, for what must not wait for them.
    func dayIfRead(at index: Int) -> DayBucket? { blocks[firstWeek(ofBlockHolding: Int((Double(index) / 7).rounded(.down)))] == nil ? nil : day(at: index) }

    /// Until when today is free once nothing is left on it, if that can be known.
    var freeUntil: String? {
        let index = dayIndex(for: today)
        guard knowledge == .all, let today = day(at: index) else { return nil }
        let later = (index + 1...index + 14).lazy.filter { self.dayIndices.contains($0) }.compactMap { self.day(at: $0) }
        return FreeTime.until(today: today, later: later, calendar: calendar)
    }

    /// Today in words. Nil without access to the calendar.
    var report: String? {
        let now = now(), index = dayIndex(for: now)
        return day(at: index).map { DayReport(today: $0, tomorrow: day(at: index + 1), now: now, knowledge: knowledge).text }
    }

    // MARK: - Search

    /// All there is to search, from a year back to two years ahead. Nil when called off.
    func readIndex() async -> EventIndex? {
        await Self.readIndex(of: source, from: today, calendar: calendar, without: hiddenCalendars, showsDeclined: showsDeclined)
    }

    /// Off the main thread, and a few weeks at a time, so that a day that has to be read
    /// meanwhile doesn't wait for all of it.
    nonisolated private static func readIndex(of source: CalendarSource, from today: Date, calendar: Calendar,
                                              without hidden: Set<String>, showsDeclined: Bool) async -> EventIndex? {
        await read(-12..<24, of: source, from: today, calendar: calendar).map { EventIndex($0.filter { !hidden.contains($0.calendarID ?? "") && (showsDeclined || $0.answer != .declined) }) }
    }

    nonisolated private static func read(_ months: Range<Int>, of source: CalendarSource, from today: Date, calendar: Calendar) async -> [SourceEvent]? {
        var events: [SourceEvent] = []
        for month in stride(from: months.lowerBound, to: months.upperBound, by: 2) {
            guard !Task.isCancelled, let start = calendar.date(byAdding: .month, value: month, to: today),
                  let end = calendar.date(byAdding: .month, value: month + 2, to: today) else { return nil }
            events += source.events(from: start - 1, to: end)    // a second early, as for the days
        }
        return events.withoutMirrored
    }

    // MARK: - Invitations

    /// Those in the coming year that wait for an answer, soonest first. One that repeats counts once.
    var invitations: [DayEvent] { asked.filter { !hiddenCalendars.contains($0.calendarID ?? "") }.compactMap(onItsDay) }
    /// Hidden calendars included, so that switching one reads nothing.
    @Published private var asked: [SourceEvent] = []

    func readInvitations() async {
        guard access == .granted, let events = await Self.read(0..<12, of: source, from: today, calendar: calendar) else { return }
        var series = Set<String>()
        let found = events.filter { $0.answer?.isWaiting == true && $0.end > now() }.sorted { $0.start < $1.start }.filter { series.insert($0.series).inserted }
        if found != asked { asked = found }
        let known = answered.map { said($0, in: events) ?? $0 }
        if known != answered { answered = known }
    }

    /// Those answered since the list of invitations was opened, as they are now.
    @Published private(set) var answered: [DayEvent] = []
    func forgetAnswers() { answered = [] }

    /// The calendar can take a moment to know of it.
    private func took(_ reply: Answer?, to event: DayEvent) {
        var new = said(event, in: source.events(from: event.start, to: event.start + 1)) ?? event
        if reply != nil || new.answer?.isWaiting == true { new.answer = reply }
        answered.removeAll { $0.id == event.id }
        answered.append(new)
        asked.removeAll { $0.id == event.sourceID }    // at once, until they are read again
    }

    /// The same one with its answer. An answer to only one of a series gives that another identifier.
    private func said(_ event: DayEvent, in events: [SourceEvent]) -> DayEvent? {
        let same = events.filter { $0.start == event.start && $0.series == SourceEvent.series(of: event.sourceID) }
        return (same.first { $0.id == event.sourceID } ?? same.first).flatMap(onItsDay).flatMap { $0.answer?.isWaiting == true ? nil : $0 }
    }

    private func onItsDay(_ event: SourceEvent) -> DayEvent? {
        calendar.dateInterval(of: .day, for: event.start).flatMap { DayEvent.project(event, onto: $0) }
    }

    // MARK: - Months

    /// Month 0 is the one the app was launched in. The ten years either way hold this many whole ones.
    let monthIndices = -118...118

    func monthIndex(for date: Date) -> Int {
        // Of days without an hour, because one can start at 01:00.
        func day(_ date: Date) -> DateComponents { calendar.dateComponents([.era, .year, .month, .day], from: date) }
        let months = calendar.dateComponents([.month], from: day(firstMonth), to: day(monthStart(containing: date))).month ?? 0
        return min(monthIndices.upperBound, max(monthIndices.lowerBound, months))
    }

    /// With the whole of its first and last week.
    func month(at index: Int) -> Month {
        func start(_ index: Int) -> Date { startOfDay(calendar.date(byAdding: .month, value: index, to: firstMonth) ?? firstMonth) }
        let interval = DateInterval(start: start(index), end: start(index + 1))
        return Month(interval: interval, weeks: (weekIndex(for: interval.start)...weekIndex(for: interval.end - 1)).map { days(inWeek: $0) }.filter { !$0.isEmpty }, calendar: calendar)
    }

    /// The day a month stands for when none in it was chosen.
    func mainDay(inMonth index: Int) -> Int {
        dayIndex(for: index == monthIndex(for: today) ? today : calendar.date(byAdding: .month, value: index, to: firstMonth) ?? today)
    }

    private var firstMonth: Date { monthStart(containing: calendar.date(from: launchDay) ?? today) }
    private func monthStart(containing date: Date) -> Date { calendar.dateInterval(of: .month, for: date)?.start ?? startOfDay(date) }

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

    private static let blockSize = 8
    private func firstWeek(ofBlockHolding week: Int) -> Int { Int((Double(week) / Double(Self.blockSize)).rounded(.down)) * Self.blockSize }

    /// The year knob shows months at once, so weeks are fetched eight to a query.
    private func load(blockHolding index: Int) {
        let size = Self.blockSize, first = firstWeek(ofBlockHolding: index)
        // A second early, or a zero-length event right at the start could be left out.
        let all = blocks[first] ?? source.events(from: weekStart(at: first) - 1, to: weekStart(at: first + size)).withoutMirrored
        blocks[first] = all
        // After leaving out copies, or hiding a calendar would bring out the "Busy" ones of it.
        let events = all.filter { !hiddenCalendars.contains($0.calendarID ?? "") && (showsDeclined || $0.answer != .declined) }
            + (galendar?.events(from: weekStart(at: first), to: weekStart(at: first + size)) ?? [])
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
