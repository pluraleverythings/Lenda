import XCTest
import Combine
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
}
