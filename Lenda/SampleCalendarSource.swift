#if DEBUG
import CoreGraphics
import Foundation

/// Deterministic calendar for screenshots and manual checks, so the UI can be judged
/// without touching a real calendar. Launch with
/// `-sampleCalendar YES -now 2026-12-30T10:20`.
///
/// Relative to the week of `now`: this week is typical, next week is very busy, the one
/// after is empty, and every other week has a weekday standup and now and then a travel. Add `-sampleOffset 1`
/// to make this week the busy one, or `2` for the empty one.
final class SampleCalendarSource: CalendarSource {
    /// Also on while unit tests run, so the host app never raises the calendar prompt.
    static var isRequested: Bool {
        UserDefaults.standard.bool(forKey: "sampleCalendar")
            || ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }

    /// The `-now` launch argument, read as local time.
    static var requestedNow: Date? {
        guard let text = UserDefaults.standard.string(forKey: "now") else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm"
        return formatter.date(from: text)
    }

    /// A file of its own, so that nothing real is touched. With `-galendar YES -sampleCycles 4` there
    /// are that many periods in it.
    static func periods(before now: Date) -> URL {
        let url = URL.temporaryDirectory.appending(path: "SamplePeriods.json")
        try? FileManager.default.removeItem(at: url)
        let last = DayNumber.of(now, in: .current) - 12, count = UserDefaults.standard.integer(forKey: "sampleCycles")
        if count > 0 { try? PeriodLog(url: url).save(Set((0..<count).flatMap { cycle in (0..<5).map { last - cycle * 28 - cycle % 2 + $0 } })) }
        return url
    }

    private let calendar = Calendar.current
    private let thisWeek: Date

    private let offset: Int

    init(now: Date, offset: Int = UserDefaults.standard.integer(forKey: "sampleOffset")) {
        self.offset = offset
        self.now = now
        thisWeek = Calendar.current.dateInterval(of: .weekOfYear, for: now)!.start
    }

    var onChange: (() -> Void)?
    func requestAccess() async throws -> Bool { true }
    func refresh() {}

    func events(from start: Date, to end: Date) -> [SourceEvent] {
        var result: [SourceEvent] = []
        var week = calendar.dateInterval(of: .weekOfYear, for: start)!.start
        while week < end {
            result += events(inWeek: week)
            week = calendar.date(byAdding: .weekOfYear, value: 1, to: week)!
        }
        if showsReminders { result += due.filter { !done.contains($0.id) } }
        return (result.map(moved) + added.map(moved)).filter { $0.start < end && $0.end > start }.map {
            var event = $0
            event.answer = answers[event.title]
            return event
        }
    }

    private let answers: [String: Answer] = [
        "Hiring debrief": .waiting(from: "Priya Shah"), "Lunch at Rosa's": .waiting(from: nil), "Design review": .accepted, "Climbing": .maybe,
        "Vendor call": .maybe, "Offsite": .maybe, "All hands": .declined, "Pub quiz": .declined, "Fire drill": .declined, "Kai OOTO | 12/21 - 12/31": .waiting(from: nil)]

    // MARK: - Reminders

    private let now: Date
    private var showsReminders = false
    private var done = Set<String>()
    private static let list = EventCalendar(id: "list", title: "Errands", cgColor: CGColor(red: 0.85, green: 0.55, blue: 0.10, alpha: 1), isList: true)
    private var due: [SourceEvent] {
        let today = calendar.startOfDay(for: now)
        return [("Renew passport", -18.0 * 24, false), ("Buy milk", 0, false), ("Book the vet", -24, false), ("Return the drill", -96, false), ("Pay the gas bill", -240, false), ("Call Mum", 17.5, true), ("Water the plants", 48, false)].map {
            SourceEvent(reminder: $0, title: $0, due: today + $1 * 3600, hasTime: $2, list: Self.list, now: now, calendar: calendar)
        }
    }

    func showReminders(_ isOn: Bool, asking: Bool) async -> Bool { showsReminders = isOn; return isOn }
    func tick(reminder id: String, due: Date) throws { done.insert(id) }
    func untick(reminder id: String) throws { done.remove(id) }

    // MARK: - Adding

    private var added: [SourceEvent] = []

    var calendars: [EventCalendar] { writableCalendars + [EventCalendar(id: "Mirror", title: "Mirror", cgColor: Self.home)] + (showsReminders ? [Self.list] : []) }
    var writableCalendars: [EventCalendar] {
        [Self.home, Self.work, Self.family].map { EventCalendar(id: Self.name(of: $0), title: Self.name(of: $0), cgColor: $0) }
    }

    func add(_ event: NewEvent) throws -> SavedEvent {
        let id = "added-\(added.count)"
        added.append(SourceEvent(id: id, title: event.title, start: event.slot.start, end: event.slot.end,
                                 isAllDay: event.slot.isAllDay, location: event.location, calendarID: event.calendarID, calendarName: event.calendarID,
                                 cgColor: writableCalendars.first { $0.id == event.calendarID }?.cgColor, isReadOnly: false))
        return SavedEvent(id: id, event: event)
    }

    func remove(_ saved: SavedEvent) throws { added.removeAll { $0.id == saved.id } }

    /// By what it is called and when it was there first.
    private var moves: [String: Slot] = [:]
    private func key(_ id: String, _ start: Date) -> String { "\(id)#\(start)" }
    private func moved(_ event: SourceEvent) -> SourceEvent {
        guard let slot = moves[key(event.id, event.start)] ?? homes[event.id].map({ _ in Slot(start: event.start, end: event.end) }) else { return event }
        let home = homes[event.id]
        return SourceEvent(id: event.id, title: event.title, start: slot.start, end: slot.end, isAllDay: event.isAllDay, location: event.location,
                           calendarID: home?.id ?? event.calendarID, calendarName: home?.title ?? event.calendarName, cgColor: home?.cgColor ?? event.cgColor, isReadOnly: event.isReadOnly)
    }

    private var homes: [String: EventCalendar] = [:]
    func put(event id: String, start: Date, on calendarID: String) throws -> String {
        homes[id] = writableCalendars.first { $0.id == calendarID }
        return id
    }

    func copy(ofEvent id: String, start: Date) -> NewEvent? {
        events(from: start - 1, to: start + 1).first { $0.id == id && $0.start == start }.map {
            NewEvent(title: $0.title, slot: Slot(start: $0.start, end: $0.end, isAllDay: $0.isAllDay), location: $0.location,
                     calendarID: $0.calendarID ?? "", alerts: [10], notes: "Bring the plan")
        }
    }

    func grip(onEvent id: String, start: Date) -> Grip? { Grip(repeats: id == "standup", later: id == "standup" ? .atOtherHours : .no, hasGuests: id.hasPrefix("Design review"), calendars: writableCalendars) }

    /// Always just the one.
    func move(event id: String, start: Date, to slot: Slot, andLater: Bool) throws -> String {
        moves[moves.first { $0.key.hasPrefix(id + "#") && $0.value.start == start }?.key ?? key(id, start)] = slot
        return id
    }

    // MARK: - Weeks

    private static let work = CGColor(red: 0.16, green: 0.45, blue: 0.80, alpha: 1)
    private static let home = CGColor(red: 0.20, green: 0.60, blue: 0.36, alpha: 1)
    private static let family = CGColor(red: 0.62, green: 0.30, blue: 0.68, alpha: 1)

    private func events(inWeek week: Date) -> [SourceEvent] {
        switch (calendar.dateComponents([.weekOfYear], from: thisWeek, to: week).weekOfYear ?? 0) + offset {
        case 0: return typical(week)
        case 1: return busy(week)
        case 2: return []
        case -3: return standups(week) + work(week, [2, 5, 3, 6, 1]) + [timed(week, 3, "17:00", "26:00", "Christmas drinks", Self.home), allDay(week, 5, days: 1, "Nina's birthday", Self.family)]
        case -2: return standups(week) + work(week, [6, 3, 7, 2, 4]) + [timed(week, 4, "18:00", "67:00", "Turin", Self.family)]
        case -1: return standups(week) + work(week, [4, 2, 0, 0, 0]) + [allDay(week, 2, days: 9, "Christmas holidays", Self.family)]
        case 3: return standups(week) + work(week, [3, 6, 2, 0, 0]) + [allDay(week, 3, days: 8, "Ski week", Self.family), allDay(week, 1, days: 1, "Day off", Self.home)]
        case 4: return standups(week) + work(week, [0, 0, 0, 5, 7])
        default: return standups(week)
        }
    }

    private func standups(_ week: Date) -> [SourceEvent] {
        (0..<5).map { timed(week, $0, "09:00", "09:15", "Standup", Self.work, id: "standup") }    // one that repeats
    }

    /// That many hours a day, from ten on.
    private func work(_ week: Date, _ hours: [Int]) -> [SourceEvent] {
        hours.enumerated().filter { $1 > 0 }.map { timed(week, $0, "10:00", "\(10 + $1):00", "Workshop", Self.work) }
            + [timed(week, 1, "18:00", "19:30", "Choir", Self.home)]
    }

    private func typical(_ week: Date) -> [SourceEvent] {
        standups(week) + [
            timed(week, 0, "14:30", "15:15", "Dentist", Self.home, at: "12 High Street"),
            allDay(week, 1, days: 1, "Anna's birthday", Self.family),
            timed(week, 1, "19:30", "22:00", "Dinner with Luca", Self.home, at: "Trattoria Nove"),
            timed(week, 2, "11:00", "12:30", "Design review", Self.work, at: "Room 4"),
            timed(week, 2, "12:00", "12:45", "Lunch with Sam", Self.home),
            timed(week, 2, "13:00", "14:30", "All hands", Self.work, at: "Main hall"),
            timed(week, 2, "15:00", "15:30", "1:1", Self.work),
            timed(week, 2, "19:00", "21:00", "Pub quiz", Self.home),
            allDay(week, 3, days: 1, "Fire drill", Self.work),
            timed(week, 2, "15:30", "16:15", "Hiring debrief", Self.work),
            timed(week, 2, "16:15", "17:00", "School run", Self.family),
            timed(week, 2, "18:30", "19:45", "Climbing", Self.home, at: "The Arch"),
            timed(week, 3, "10:00", "13:00", "Ski trip packing", Self.home),
            timed(week, 3, "10:30", "11:00", "Call the bank", Self.work),
            timed(week, 3, "12:00", "14:00", "Lunch at Rosa's", Self.family),
            timed(week, 3, "21:00", "26:00", "New Year's Eve party", Self.family),
            allDay(week, 4, days: 1, "New Year's Day", Self.family),
            timed(week, 5, "09:30", "11:00",
                  "Parent and teacher planning meeting for the spring school trip", Self.family)
        ]
    }

    private func busy(_ week: Date) -> [SourceEvent] {
        let slots = [("09:00", "09:15", "Standup"), ("09:15", "10:15", "Hiring sync"),
                     ("10:30", "11:30", "Roadmap review"), ("11:00", "12:00", "Vendor call"),
                     ("13:00", "13:30", "1:1 with Priya"), ("14:00", "15:00", "Budget planning"),
                     ("15:30", "16:15", "Customer interview"), ("17:00", "17:30", "Wrap-up")]
        var result = [allDay(week, 0, days: 3, "Offsite", Self.work)]
        result += ["Ana OOO", "Ben - annual leave", "Chloe OOO 21 Dec - 3 Jan", "Dev PTO", "Ella OOTO", "Femi - vacation",
                   "Gus OOTO - Dec 16 - Jan 06", "Hana OOO - Time Off", "Ivo Marchetti | PTO | 12/19 - 1/3", "Jo OOO",
                   "Kai OOTO | 12/21 - 12/31", "Lea - OOO", "Max OOTO (cal safe)", "Noor OOO [Dec 14 - Jan 3]"]
            .map { allDay(week, 1, days: 3, $0, Self.work) }
        for day in 0..<5 {
            result += slots.map { timed(week, day, $0.0, $0.1, $0.2, Self.work, id: $0.2 == "Standup" ? "standup" : nil) }
        }
        result += [timed(week, 2, "19:00", "20:00",
                         "Quarterly planning follow-up with the platform, design and research teams (rescheduled from Monday)", Self.home,
                         at: "https://video.example.com/j/98765432101?pwd=abcdefghijklmnopqrstuvwxyz0123456789, "
                            + "Meeting Room Alexandria (12), 3rd floor, 100 Long Harbour Street, London"),
                   timed(week, 5, "10:00", "11:00", "Football", Self.family),
                   timed(week, 5, "20:00", "22:30", "Cinema", Self.home),
                   timed(week, 6, "12:30", "15:00", "Lunch at Nonna's", Self.family)]
        // The same again as a subscription that only shows availability.
        return result + result.map {
            SourceEvent(id: "mirror-\($0.id)", title: $0.isAllDay ? "Free" : "Busy", start: $0.start, end: $0.end,
                        isAllDay: $0.isAllDay, location: nil, calendarID: "Mirror", calendarName: "Mirror", cgColor: Self.home, isReadOnly: true)
        }
    }

    // MARK: - Builders

    private static func name(of color: CGColor) -> String {
        color == work ? "Work" : color == home ? "Home" : "Family"
    }

    /// `HH:mm` on the given day of the week; hours past 24 fall on the next day.
    private func date(_ week: Date, _ day: Int, _ time: String) -> Date {
        let parts = time.split(separator: ":").compactMap { Int($0) }
        let start = calendar.date(byAdding: .day, value: day + parts[0] / 24, to: week)!
        return calendar.date(bySettingHour: parts[0] % 24, minute: parts[1], second: 0, of: start)!
    }

    private func timed(_ week: Date, _ day: Int, _ start: String, _ end: String,
                       _ title: String, _ color: CGColor, at location: String? = nil, id: String? = nil) -> SourceEvent {
        let from = date(week, day, start)
        return SourceEvent(id: id ?? "\(title)-\(from.timeIntervalSince1970)", title: title,
                           start: from, end: date(week, day, end),
                           isAllDay: false, location: location, calendarID: Self.name(of: color), calendarName: Self.name(of: color), cgColor: color,
                           isReadOnly: false)
    }

    private func allDay(_ week: Date, _ day: Int, days: Int, _ title: String, _ color: CGColor) -> SourceEvent {
        let from = date(week, day, "00:00")
        return SourceEvent(id: "\(title)-\(from.timeIntervalSince1970)", title: title,
                           start: from, end: calendar.date(byAdding: .day, value: days, to: from)!,
                           isAllDay: true, location: nil, calendarID: Self.name(of: color), calendarName: Self.name(of: color), cgColor: color,
                           isReadOnly: false)
    }
}
#endif
