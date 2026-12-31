import XCTest
import Combine
import EventKit
@testable import Lenda

/// Treats the store as the boundary it is for views: after each call, what do `access`,
/// `today` and the weeks look like? Reference today is Monday 10 March 2025.
@MainActor
final class CalendarStoreTests: XCTestCase {

    private var clock = TestDate.referenceToday

    private func makeStore(_ source: FakeCalendarSource = FakeCalendarSource(),
                           calendar: Calendar = TestDate.mondayCalendar) -> CalendarStore {
        CalendarStore(source: source, calendar: calendar, now: { [unowned self] in clock })
    }

    // MARK: - Access

    func test_beforeAccess_thereAreNoDaysAndNoQueries() {
        let source = FakeCalendarSource()
        let store = makeStore(source)
        XCTAssertEqual(store.access, .unknown)
        XCTAssertTrue(store.days(inWeek: 0).isEmpty)
        XCTAssertEqual(source.queryCount, 0)
    }

    func test_theFirstTime_nothingIsAskedUntilTheKeyIsPressed() async {
        let source = FakeCalendarSource()
        source.hasToAsk = true
        let store = makeStore(source)
        await store.becameActive()
        XCTAssertEqual(store.access, .unasked)
        source.hasToAsk = false    // answered
        await store.connect()
        XCTAssertEqual(store.access, .granted)
    }

    func test_aHiddenCalendarThatIsGone_hidesNothing() async {
        let settings = UserDefaults(suiteName: "CalendarStoreTests.gone")!
        settings.removePersistentDomain(forName: "CalendarStoreTests.gone")
        let source = FakeCalendarSource()
        let store = CalendarStore(source: source, calendar: TestDate.mondayCalendar, now: { TestDate.referenceToday }, settings: settings)
        await store.becameActive()
        XCTAssertEqual(store.knowledge, .all)
        store.toggle(source.calendars[0])
        XCTAssertEqual(store.knowledge, .some)
        XCTAssertNil(store.freeUntil)
        source.writableCalendars = []
        source.onChange?()
        XCTAssertEqual(store.knowledge, .all)
    }

    func test_comingBackLater_tellsTheHandWhereItWas_once() async throws {
        let settings = UserDefaults(suiteName: "CalendarStoreTests.look")!
        settings.removePersistentDomain(forName: "CalendarStoreTests.look")
        var clock = TestDate.referenceToday
        let store = CalendarStore(source: FakeCalendarSource(), calendar: TestDate.mondayCalendar, now: { clock }, settings: settings)
        await store.becameActive()
        XCTAssertNil(store.lastLook)
        store.lookedAway()
        clock += 300
        await store.becameActive()
        XCTAssertNil(store.lastLook, "hardly moved")
        clock += 3600
        await store.becameActive()
        XCTAssertEqual(store.lastLook, TestDate.referenceToday)
        try await Task.sleep(for: .seconds(1.3))
        XCTAssertNil(store.lastLook)
    }

    func test_deniedThenGrantedInSettings_recoversOnNextActivation() async {
        let source = FakeCalendarSource()
        source.accessOutcome = .deny
        let store = makeStore(source)
        await store.becameActive()
        XCTAssertEqual(store.access, .denied)

        source.accessOutcome = .grant
        await store.becameActive()
        XCTAssertEqual(store.access, .granted)
        XCTAssertEqual(store.days(inWeek: 0).count, 7)
    }

    func test_accessThrowing_exposesTheError_untilItWorks() async {
        let source = FakeCalendarSource()
        source.accessOutcome = .throwError(NSError(domain: "T", code: 1))
        let store = makeStore(source)
        await store.becameActive()
        XCTAssertEqual(store.access, .denied)
        XCTAssertNotNil(store.lastError)

        source.accessOutcome = .grant
        await store.becameActive()
        XCTAssertNil(store.lastError)
    }

    // MARK: - Weeks

    func test_weekStartsOnTheCalendarsFirstWeekday() async {
        let monday = makeStore(calendar: TestDate.mondayCalendar)
        let sunday = makeStore(calendar: TestDate.calendar)
        await monday.becameActive()
        await sunday.becameActive()
        XCTAssertEqual(monday.days(inWeek: 0).first?.date, TestDate.date(day: 10))
        XCTAssertEqual(sunday.days(inWeek: 0).first?.date, TestDate.date(day: 9))
    }

    func test_weekIndex_roundTrips_acrossYearsAndClampsToTheEnds() {
        let store = makeStore()
        XCTAssertEqual(store.weekIndex(for: TestDate.date(day: 16, hour: 23)), 0)
        XCTAssertEqual(store.weekIndex(for: TestDate.date(day: 17)), 1)
        XCTAssertEqual(store.weekIndex(for: TestDate.date(day: 9)), -1)
        for index in stride(from: -520, through: 520, by: 13) {
            XCTAssertEqual(store.weekIndex(for: store.weekStart(at: index)), index)
        }
        XCTAssertEqual(store.weekIndex(for: TestDate.date(year: 2099)), 520)
    }

    func test_eventsLandOnTheirDays_inReadingOrder() async {
        let source = FakeCalendarSource()
        source.events = [
            .make(title: "late", start: TestDate.date(day: 11, hour: 14), end: TestDate.date(day: 11, hour: 15)),
            .make(title: "early", start: TestDate.date(day: 11, hour: 9), end: TestDate.date(day: 11, hour: 10)),
            .make(title: "holiday", start: TestDate.date(day: 11), end: TestDate.date(day: 12), isAllDay: true),
            .make(title: "next week", start: TestDate.date(day: 18, hour: 9), end: TestDate.date(day: 18, hour: 10))
        ]
        let store = makeStore(source)
        await store.becameActive()
        let week = store.days(inWeek: 0)
        XCTAssertEqual(week[1].events.map(\.title), ["holiday", "early", "late"])
        XCTAssertEqual(week.flatMap(\.events).count, 3)
        XCTAssertEqual(store.days(inWeek: 1)[1].events.map(\.title), ["next week"])
    }

    func test_dstWeek_hasSevenDaysStartingAtMidnight() async {
        var london = TestDate.mondayCalendar
        london.timeZone = TimeZone(identifier: "Europe/London")!
        let store = makeStore(calendar: london)
        await store.becameActive()
        let week = store.days(inWeek: 2)    // 24–30 March
        XCTAssertEqual(week.count, 7)
        XCTAssertTrue(week.allSatisfy { london.startOfDay(for: $0.date) == $0.date })
        XCTAssertEqual(week.last?.interval.duration, 23 * 3600)
    }

    /// Santiago skips midnight on Sunday 6 September 2026, the first day of its week.
    func test_weekStartingWithoutAMidnight_keepsLaterDaysAndWeeksRight() async {
        var santiago = TestDate.calendar
        santiago.timeZone = TimeZone(identifier: "America/Santiago")!
        func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
            santiago.date(from: DateComponents(year: 2026, month: 9, day: day, hour: hour, minute: minute))!
        }
        clock = date(8, 12)
        let source = FakeCalendarSource()
        source.events = [.make(title: "late", start: date(8, 0, 30), end: date(8, 0, 45))]
        let store = makeStore(source, calendar: santiago)
        await store.becameActive()
        let week = store.days(inWeek: 0)
        XCTAssertEqual(week.map(\.date), week.map { santiago.startOfDay(for: $0.date) })
        XCTAssertEqual(week[2].date, store.today)
        XCTAssertEqual(week[2].events.map(\.title), ["late"])
        XCTAssertEqual(store.weekIndex(for: date(14, 12)), 1)
        XCTAssertEqual(store.weekIndex(for: date(1, 12)), -1)
    }

    // MARK: - Staying current

    func test_comingBack_refreshesDayEventsAndAccounts() async {
        let source = FakeCalendarSource()
        let store = makeStore(source)
        await store.becameActive()
        _ = store.days(inWeek: 0)

        clock = TestDate.date(day: 11, hour: 8)
        source.events = [.make(start: TestDate.date(day: 11, hour: 9), end: TestDate.date(day: 11, hour: 10))]
        await store.becameActive()
        XCTAssertEqual(store.today, TestDate.date(day: 11))
        XCTAssertEqual(store.days(inWeek: 0)[1].events.count, 1)
        XCTAssertEqual(source.refreshCount, 2)
    }

    func test_errorAfterAccessWasGranted_keepsThePlanner() async {
        let source = FakeCalendarSource()
        let store = makeStore(source)
        await store.becameActive()
        source.accessOutcome = .throwError(NSError(domain: "T", code: 1))
        await store.becameActive()
        XCTAssertEqual(store.access, .granted)
    }

    func test_weeksAreCached_untilTheSourceChanges() async {
        let source = FakeCalendarSource()
        let store = makeStore(source)
        await store.becameActive()
        _ = store.days(inWeek: 0)
        _ = store.days(inWeek: 0)
        XCTAssertEqual(source.queryCount, 1)

        var announced = false
        let subscription = store.objectWillChange.sink { announced = true }
        source.events = [.make(start: TestDate.date(hour: 9), end: TestDate.date(hour: 10))]
        source.onChange?()
        XCTAssertTrue(announced)
        XCTAssertEqual(store.days(inWeek: 0)[0].events.count, 1)
        subscription.cancel()
    }

    func test_today_movesOnWhenTheDayChanges() {
        let store = makeStore()
        XCTAssertEqual(store.today, TestDate.date(day: 10))
        clock = TestDate.date(day: 17, hour: 8)
        store.dayChanged()
        XCTAssertEqual(store.today, TestDate.date(day: 17))
        XCTAssertEqual(store.weekIndex(for: store.today), 1)
    }

    func test_dayIndex_roundTrips_andMatchesTheDayServed() async {
        let store = makeStore()
        await store.becameActive()
        for index in [-3640, -400, -8, -7, -1, 0, 6, 7, 200, 3646] {
            XCTAssertEqual(store.dayIndex(for: store.date(at: index)), index)
            XCTAssertEqual(store.day(at: index)?.date, store.date(at: index))
        }
        XCTAssertEqual(store.dayIndex(for: .distantPast), -3640)
        XCTAssertEqual(store.dayIndex(for: .distantFuture), 3646)
    }

    func test_newTimeZone_keepsDaysAtTheirIndex() {
        let zone = NSTimeZone.default
        defer { NSTimeZone.default = zone }
        NSTimeZone.default = TimeZone(identifier: "Europe/Berlin")!
        // Monday 00:30 in Berlin is still Sunday, and the week before, in New York.
        var now = Calendar.current.date(from: DateComponents(year: 2026, month: 3, day: 9, hour: 0, minute: 30))!
        let store = CalendarStore(source: FakeCalendarSource(), now: { now })
        let index = store.dayIndex(for: now)

        NSTimeZone.default = TimeZone(identifier: "America/New_York")!
        store.dayChanged()
        XCTAssertEqual(store.dayIndex(for: now), index - 1)
        now += 86_400
        store.dayChanged()
        XCTAssertEqual(store.dayIndex(for: store.today), index)
    }

    /// Weeks are fetched eight at a time, and week 0 starts a block.
    func test_eventsAcrossTwoFetches_areOnBothSides_once() async {
        let source = FakeCalendarSource()
        source.events = [
            .make(title: "trip", start: TestDate.date(day: 9, hour: 20), end: TestDate.date(day: 10, hour: 6)),
            .make(title: "midnight", start: TestDate.date(day: 10), end: TestDate.date(day: 10)),
        ]
        let store = CalendarStore(source: source, calendar: TestDate.mondayCalendar, now: { TestDate.referenceToday })
        await store.becameActive()
        XCTAssertEqual(store.day(at: -1)?.events.map(\.title), ["trip"])
        XCTAssertEqual(store.day(at: 0)?.events.map(\.title), ["trip", "midnight"])
    }

    // MARK: - Adding

    private func dinner(allDay: Bool = false) -> NewEvent {
        let slot = allDay ? Slot(start: TestDate.date(day: 11), end: TestDate.date(day: 12), isAllDay: true)
            : Slot(start: TestDate.date(day: 11, hour: 19), end: TestDate.date(day: 11, hour: 20))
        return NewEvent(title: "Dinner", slot: slot, calendarID: "home")
    }

    func test_adding_showsOnItsDay_andUndoTakesOnlyThatAway() async throws {
        let source = FakeCalendarSource()
        source.events = [.make(title: "Dinner", start: dinner().slot.start, end: dinner().slot.end)]
        let store = makeStore(source)
        await store.becameActive()
        XCTAssertEqual(store.days(inWeek: 0)[1].events.count, 1)

        try store.add(dinner())
        XCTAssertEqual(store.days(inWeek: 0)[1].events.count, 2)    // the fake never calls onChange
        let kept = source.events[0].id
        try store.undo()
        XCTAssertEqual(source.events.map(\.id), [kept])
        XCTAssertEqual(store.days(inWeek: 0)[1].events.count, 1)
        try store.undo()
        XCTAssertEqual(source.events.count, 1)
    }

    func test_aWholeDay_isOnOneDayOnly() async throws {
        let store = makeStore()
        await store.becameActive()
        try store.add(dinner(allDay: true))
        XCTAssertEqual(store.days(inWeek: 0).map(\.allDayEvents.count), [0, 1, 0, 0, 0, 0, 0])
    }

    func test_hidingACalendar_leavesItOut_isRemembered_andEndsWhenAddingToIt() async throws {
        let settings = UserDefaults(suiteName: "CalendarStoreTests")!
        settings.removePersistentDomain(forName: "CalendarStoreTests")
        let source = FakeCalendarSource()
        let slot = dinner().slot
        source.events = [.make(title: "Plan", start: slot.start, end: slot.end, calendar: "home"),
                         .make(title: "Busy", start: slot.start, end: slot.end, isReadOnly: true, calendar: "copy")]
        func store() async -> CalendarStore {
            let store = CalendarStore(source: source, calendar: TestDate.mondayCalendar, now: { TestDate.referenceToday }, settings: settings)
            await store.becameActive()
            return store
        }
        func titles(_ store: CalendarStore) -> [String] { store.days(inWeek: 0)[1].events.map(\.title) }

        let first = await store()
        XCTAssertEqual(titles(first), ["Plan"])
        first.toggle(source.calendars[0])
        XCTAssertEqual(titles(first), [], "nor its availability copy")

        let second = await store()
        XCTAssertEqual(titles(second), [])
        XCTAssertEqual(second.quickCalendar, "home")
        try second.add(dinner())
        XCTAssertEqual(titles(second).count, 2)
        try second.undo()
        XCTAssertEqual(titles(second), [], "undoing hides it again")
    }

    func test_aWeeksMainDay_isTodayOrTheFirstShown() async {
        let store = CalendarStore(source: FakeCalendarSource(), calendar: TestDate.calendar,
                                  now: { TestDate.referenceToday })
        await store.becameActive()
        XCTAssertEqual(store.mainDay(inWeek: 0, showsWeekend: false), store.dayIndex(for: store.today))
        XCTAssertEqual(store.mainDay(inWeek: 1, showsWeekend: true), 7)
        XCTAssertEqual(store.mainDay(inWeek: 1, showsWeekend: false), 8)
    }

    func test_opening_asksForThatRepeatOnTheDayItIsSeenFrom_andEndsUndo() async throws {
        let source = FakeCalendarSource()
        let store = makeStore(source)
        await store.becameActive()
        try store.add(dinner())
        let event = store.days(inWeek: 0)[1].events[0]
        store.open(event)
        XCTAssertEqual(store.opened, event)
        XCTAssertNil(store.lastAdded)
        XCTAssertNotNil(store.screen(for: event) {})
        XCTAssertEqual(source.opened?.id, source.events[0].id)
        XCTAssertEqual(source.opened?.start, event.start)
    }

    func test_failedWrites_changeNothing_andUndoCanBeTriedAgain() async throws {
        let source = FakeCalendarSource()
        let store = makeStore(source)
        await store.becameActive()
        source.writeError = CalendarWriteError.noCalendar
        XCTAssertThrowsError(try store.add(dinner()))
        XCTAssertNil(store.lastAdded)
        XCTAssertTrue(source.events.isEmpty)

        source.writeError = nil
        try store.add(dinner())
        source.writeError = CalendarWriteError.notFound
        XCTAssertThrowsError(try store.undo())
        XCTAssertNotNil(store.lastAdded)
        XCTAssertEqual(source.events.count, 1)
    }

    func test_moving_isAtOnceAndCanBeUndone() async throws {
        let source = FakeCalendarSource()
        let store = makeStore(source)
        source.events = [.make(id: "a", start: TestDate.date(hour: 10), end: TestDate.date(hour: 11, minute: 30))]
        await store.becameActive()
        let event = store.days(inWeek: 0)[0].events[0]
        let slot = Slot(start: TestDate.date(day: 12, hour: 14), end: TestDate.date(day: 12, hour: 15, minute: 30))
        store.drop(event, at: slot, try XCTUnwrap(store.grip(on: event)))
        XCTAssertTrue(store.days(inWeek: 0)[0].events.isEmpty)
        XCTAssertEqual(store.days(inWeek: 0)[2].events.map(\.start), [slot.start])
        try store.undo()    // though it is called something else since
        XCTAssertEqual(store.days(inWeek: 0)[0].events.map(\.end), [event.end])
        XCTAssertNil(store.lastChange)
    }

    func test_anotherCalendar_takesAllOfASeries_andUndoPutsItBack() async throws {
        let source = FakeCalendarSource(), work = EventCalendar(id: "work", title: "Work", cgColor: nil)
        source.writableCalendars.append(work)
        let store = makeStore(source)
        source.events = [10, 11].map { .make(id: "a", start: TestDate.date(day: $0, hour: 10), end: TestDate.date(day: $0, hour: 11), calendar: "home") }
        await store.becameActive()
        store.toggle(work)
        let event = store.days(inWeek: 0)[0].events[0]
        func calendars() -> [String?] { store.days(inWeek: 0)[0...1].flatMap(\.events).map(\.calendarID) }
        store.put(event, on: work, repeats: true)
        XCTAssertEqual(calendars(), ["work", "work"], "in sight, though that calendar was hidden")
        try store.undo()    // though it is called something else since
        XCTAssertEqual(calendars(), ["home", "home"])
        XCTAssertEqual(store.hiddenCalendars, ["work"])
        XCTAssertNil(store.lastChange)
        source.writeError = CalendarWriteError.noCalendar
        store.put(store.days(inWeek: 0)[0].events[0], on: work, repeats: true)
        XCTAssertNotNil(store.problem)
        XCTAssertNil(store.lastChange)
        XCTAssertEqual(store.hiddenCalendars, ["work"])
        XCTAssertEqual(calendars(), ["home", "home"])
    }

    func test_calendarsOfTheSameName_areToldApartByTheirAccount() {
        let calendars = [("a", "Calendar", "iCloud"), ("b", "Calendar", "Outlook"), ("c", "Home", "iCloud")].map { EventCalendar(id: $0, title: $1, cgColor: nil, account: $2) }
        XCTAssertEqual(calendars.map(calendars.name), ["Calendar · iCloud", "Calendar · Outlook", "Home"])
    }

    func test_movingARepeatOrGuests_asksFirst_andAFailureSaysSo() async throws {
        let source = FakeCalendarSource()
        let store = makeStore(source)
        source.events = [.make(id: "a", start: TestDate.date(hour: 10), end: TestDate.date(hour: 11))]
        source.grip = Grip(repeats: true)
        await store.becameActive()
        let event = store.days(inWeek: 0)[0].events[0], slot = Slot(start: event.start + 900, end: event.end + 900)
        store.drop(event, at: slot, try XCTUnwrap(store.grip(on: event)))
        XCTAssertTrue(source.moves.isEmpty)
        source.writeError = CalendarWriteError.notFound
        store.carryOut(try XCTUnwrap(store.asking), andLater: true)
        XCTAssertNotNil(store.problem)
        XCTAssertNil(store.lastChange)
        source.writeError = nil
        store.carryOut(try XCTUnwrap(store.asking), andLater: true)
        try store.undo()
        XCTAssertEqual(source.moves.map(\.andLater), [true, true], "back with all that went along")
    }

    func test_nothingWithoutHoursOfItsOwn_isPickedUp() async throws {
        let source = FakeCalendarSource()
        let store = makeStore(source)
        source.events = [.make(id: "night", start: TestDate.date(hour: 22), end: TestDate.date(day: 11, hour: 2)),
                         .make(id: "whole", start: TestDate.date(), end: TestDate.date(day: 11), isAllDay: true)]
        await store.becameActive()
        let days = store.days(inWeek: 0)
        XCTAssertEqual((days[0].events + days[1].events).map { store.grip(on: $0) != nil }, [false, true, false], "only from the day it starts on")
    }

    func test_invitations_areThoseAhead_onceEach_withoutHiddenCalendars() async {
        let source = FakeCalendarSource()
        let store = makeStore(source)
        func ask(_ title: String, day: Int, id: String = UUID().uuidString, calendar: String = "home", _ answer: Answer? = .waiting(from: "Ana")) -> SourceEvent {
            var event = SourceEvent.make(id: id, title: title, start: TestDate.date(day: day, hour: 8), end: TestDate.date(day: day, hour: 9), calendar: calendar)
            event.answer = answer
            return event
        }
        clock = TestDate.date(hour: 9)
        source.events = [ask("Later", day: 20, .waiting(from: nil)), ask("Over", day: 10), ask("Weekly", day: 12, id: "w"), ask("Weekly", day: 19, id: "w"),
                         ask("Mine", day: 13, nil), ask("Hidden", day: 14, calendar: "work")]
        await store.becameActive()
        store.showAllCalendars()    // whatever was left hidden by another test
        await store.readInvitations()
        store.toggle(EventCalendar(id: "work", title: "", cgColor: nil))
        defer { store.showAllCalendars() }
        XCTAssertEqual(store.invitations.map(\.title), ["Weekly", "Later"])
        XCTAssertEqual(store.invitations.map(\.invitation), ["Ana invited you, not answered yet", "Not answered yet"])
        XCTAssertFalse(source.lastQueryWasOnMain)

        var closed = 0
        let weekly = store.invitations[0]
        _ = store.screen(for: weekly) { closed += 1 }
        source.closeOpened(false)
        XCTAssertEqual(store.invitations.count, 2, "only looked at")
        source.closeOpened(true)
        XCTAssertEqual(store.answered.map(\.answer), [nil], "the calendar doesn't know yet, but it was answered")
        _ = store.screen(for: weekly, giving: .declined) { closed += 1 }
        source.closeOpened(true)
        XCTAssertEqual(store.answered.map(\.answer), [.declined], "known from the key")
        source.events[2].answer = .maybe
        _ = store.screen(for: store.answered[0]) { closed += 1 }
        source.closeOpened(true)
        XCTAssertEqual(store.invitations.map(\.title), ["Later"], "at once")
        XCTAssertEqual(store.answered.map(\.answer), [.maybe])
        XCTAssertEqual(closed, 4)
        source.events[2].answer = .declined
        _ = store.screen(for: store.answered[0]) {}
        source.closeOpened(true)
        XCTAssertEqual(store.answered.map(\.answer), [.declined], "changed, still once")
        source.events[2].answer = .accepted
        await store.readInvitations()
        XCTAssertEqual(store.answered.map(\.answer), [.accepted], "as the calendar has it")
        source.events.removeAll { $0.title == "Later" }
        await store.readInvitations()
        XCTAssertEqual(store.answered.map(\.title), ["Weekly"], "gone is not answered")
    }

    func test_declinedEvents_showOnlyIfAskedFor_andTakeNoTime() async throws {
        let source = FakeCalendarSource()
        func event(_ title: String, _ hour: Int, _ answer: Answer?) -> SourceEvent {
            var event = SourceEvent.make(title: title, start: TestDate.date(hour: hour), end: TestDate.date(hour: hour + 1))
            event.answer = answer
            return event
        }
        clock = TestDate.date(hour: 9)
        source.events = [event("A no", 11, .declined), event("Maybe", 11, .maybe), event("Late no", 20, .declined)]
        let store = makeStore(source)
        await store.becameActive()
        defer { store.showsDeclined = false }
        func today() throws -> DayBucket { try XCTUnwrap(store.day(at: store.dayIndex(for: store.today))) }
        store.showsDeclined = false
        XCTAssertEqual(try today().timedEvents.map(\.title), ["Maybe"])
        let shares = try today().shares, report = store.report, queries = source.queryCount
        store.showsDeclined = true
        XCTAssertEqual(try today().timedEvents.map(\.title), ["Maybe", "A no", "Late no"], "behind one at the same time")
        XCTAssertEqual(source.queryCount, queries, "nothing is read again")
        XCTAssertEqual(try today().busy.map(\.title), ["Maybe"])
        XCTAssertEqual(try today().shares, shares)
        XCTAssertEqual(store.report, report)
        XCTAssertEqual(try today().timedEvents.map(\.invitation), ["You said maybe", "You declined", "You declined"])
        let week = Week(days: store.days(inWeek: 0), calendar: store.calendar, showsWeekend: true, now: TestDate.date(hour: 13))
        XCTAssertNil(week.next)
        XCTAssertTrue(makeStore(source).showsDeclined, "it is remembered")
    }

    func test_aReminder_isOnItsDay_orTodayOnceOverdue_andTakesNoTime() {
        let list = EventCalendar(id: "l", title: "Errands", cgColor: nil, isList: true)
        func make(_ day: Int, _ hour: Int = 0, hasTime: Bool) -> SourceEvent {
            SourceEvent(reminder: "r", title: "Milk", due: TestDate.date(day: day, hour: hour), hasTime: hasTime, list: list,
                        now: TestDate.date(hour: 12), calendar: TestDate.calendar)
        }
        let late = make(8, 9, hasTime: true), soon = make(12, 9, hasTime: true), today = make(10, 9, hasTime: true), whole = make(12, hasTime: false)
        XCTAssertEqual([late.start, late.end], [TestDate.date(), TestDate.date(day: 11)])
        XCTAssertTrue(late.isAllDay)
        XCTAssertEqual(late.reminder?.overdue, TestDate.date(day: 8, hour: 9))
        XCTAssertEqual([soon.start, soon.end], [TestDate.date(day: 12, hour: 9), TestDate.date(day: 12, hour: 9)])
        XCTAssertEqual(today.start, TestDate.date(hour: 9), "today it keeps its hour")
        XCTAssertNil(today.reminder?.overdue)
        XCTAssertTrue(whole.isAllDay)
        let day = DayBucket(interval: DateInterval(start: TestDate.date(day: 12), end: TestDate.date(day: 13)), sources: [soon, whole])
        XCTAssertEqual(day.events.count, 2)
        XCTAssertTrue(day.busy.isEmpty)
        XCTAssertTrue(day.shares.isEmpty)
    }

    func test_aBacklog_isOneEntry() {
        let list = EventCalendar(id: "l", title: "Errands", cgColor: nil, isList: true)
        func day(_ count: Int) -> DayBucket {
            DayBucket(interval: DateInterval(start: TestDate.date(), end: TestDate.date(day: 11)), sources: (0..<count).map {
                SourceEvent(reminder: "\($0)", title: "\($0)", due: TestDate.date(day: 9 - $0), hasTime: false, list: list, now: TestDate.date(hour: 12), calendar: TestDate.calendar)
            })
        }
        XCTAssertEqual(day(3).events.map(\.title), ["0", "1", "2"])
        XCTAssertEqual(day(5).events.map(\.title), ["5 overdue"])
        XCTAssertEqual(day(5).events[0].bundled.map(\.title), ["4", "3", "2", "1", "0"], "oldest first")
        XCTAssertFalse(day(5).events[0].isOver(at: TestDate.date(day: 12)))
    }

    func test_laterOnes_areKept_whereASeriesWouldLoseSome() {
        func rule(_ unit: EKRecurrenceFrequency, _ days: [EKWeekday] = [], end: EKRecurrenceEnd? = nil) -> [EKRecurrenceRule] {
            [EKRecurrenceRule(recurrenceWith: unit, interval: 1, daysOfTheWeek: days.isEmpty ? nil : days.map { EKRecurrenceDayOfWeek($0) }, daysOfTheMonth: nil,
                              monthsOfTheYear: nil, weeksOfTheYear: nil, daysOfTheYear: nil, setPositions: nil, end: end)]
        }
        func later(_ rules: [EKRecurrenceRule], isDetached: Bool = false, isHere: Bool = true) -> Grip.Later {
            EventKitCalendarSource.later(isDetached: isDetached, rules: rules, isHere: isHere)
        }
        XCTAssertEqual(later(rule(.weekly)), .anywhere)
        XCTAssertEqual(later(rule(.weekly, [.monday], end: EKRecurrenceEnd(occurrenceCount: 4))), .anywhere)
        XCTAssertEqual(later(rule(.weekly, [.monday, .friday])), .atOtherHours)
        XCTAssertEqual(later(rule(.daily)), .atOtherHours)
        XCTAssertEqual([later([]), later(rule(.weekly, end: EKRecurrenceEnd(end: .now))), later(rule(.weekly), isDetached: true), later(rule(.weekly), isHere: false)],
                       [.no, .no, .no, .no])
    }

    func test_aDayThatIsDue_isThatDayAnywhere() {
        var tokyo = Calendar(identifier: .gregorian)
        tokyo.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        var due = DateComponents(calendar: tokyo, timeZone: tokyo.timeZone, year: 2025, month: 3, day: 12)
        XCTAssertEqual(due.dueDate(in: TestDate.calendar), TestDate.date(day: 12))
        due.hour = 9
        XCTAssertEqual(due.dueDate(in: TestDate.calendar), TestDate.date(day: 12), "nine there is midnight here")
    }

    func test_nothingIsPickedUp_whileAnEventIsWritten() async {
        let source = FakeCalendarSource()
        let store = makeStore(source)
        source.events = [.make(start: TestDate.date(hour: 10), end: TestDate.date(hour: 11))]
        await store.becameActive()
        let event = store.days(inWeek: 0)[0].events[0]
        XCTAssertNotNil(store.grip(on: event))
        store.isWriting = true
        XCTAssertNil(store.grip(on: event))
    }

    func test_laterOnes_goAlong_onlyWhereThatIsSafe() {
        let slot = { Slot(start: TestDate.date(day: $0, hour: 12), end: TestDate.date(day: $0, hour: 13)) }
        let day = DateInterval(start: TestDate.date(), end: TestDate.date(day: 11))
        let event = DayEvent.project(.make(start: TestDate.date(hour: 9), end: TestDate.date(hour: 10)), onto: day)!
        func can(_ later: Grip.Later, _ to: Int) -> Bool {
            CalendarStore.Move(event: event, slot: slot(to), grip: Grip(repeats: true, later: later), id: "").canTakeLater(in: TestDate.calendar)
        }
        XCTAssertEqual([can(.no, 10), can(.atOtherHours, 10), can(.atOtherHours, 11), can(.anywhere, 11)], [false, true, false, true])
    }

    func test_reminders_areAskedForOnce_tickedAndUnticked() async throws {
        let source = FakeCalendarSource()
        let store = makeStore(source)
        UserDefaults.standard.removeObject(forKey: "showsReminders")
        await store.becameActive()
        XCTAssertFalse(store.showsReminders)
        source.allowsReminders = false
        var isDone = await store.showReminders(true)
        XCTAssertFalse(isDone)
        XCTAssertFalse(store.showsReminders)
        source.allowsReminders = true
        isDone = await store.showReminders(true)
        XCTAssertTrue(isDone)
        var milk = SourceEvent.make(id: "milk", start: TestDate.date(), end: TestDate.date(day: 11), isAllDay: true)
        milk.reminder = Reminder()
        source.events = [milk]
        source.onChange?()
        let event = store.days(inWeek: 0)[0].events[0]
        store.tick(event)
        XCTAssertEqual(source.ticked, ["milk"])
        XCTAssertEqual(store.lastChange, .ticked(event))
        try store.undo()
        XCTAssertEqual(source.ticked, [])
        let again = makeStore(source)
        await again.becameActive()
        XCTAssertTrue(again.showsReminders, "it is remembered")
        _ = await again.showReminders(false)
    }

    func test_wholeDay_takenBack_hasItsHoursAgain() {
        let calendar = TestDate.calendar
        let slot = Slot(start: TestDate.date(hour: 14), end: TestDate.date(hour: 16, minute: 30))
        let whole = slot.wholeDays(in: calendar)
        XCTAssertEqual(whole, Slot(start: TestDate.date(), end: TestDate.date(day: 11), isAllDay: true))
        XCTAssertEqual(whole.timed(like: slot, in: calendar), slot)
        XCTAssertEqual(whole.timed(like: nil, in: calendar), Slot(start: TestDate.date(hour: 9), end: TestDate.date(hour: 10)))
        XCTAssertEqual(Slot(start: TestDate.date(), end: TestDate.date()).wholeDays(in: calendar), whole, "even without a length")
    }
}
