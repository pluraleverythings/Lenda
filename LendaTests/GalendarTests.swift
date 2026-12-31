import XCTest
@testable import Lenda

/// Reference today is Monday 10 March 2025.
@MainActor
final class GalendarTests: XCTestCase {
    private var url: URL!
    private var settings: UserDefaults!
    private var clock = TestDate.referenceToday

    override func setUp() {
        url = .temporaryDirectory.appending(path: "\(UUID().uuidString).json")
        settings = UserDefaults(suiteName: "GalendarTests")
        settings.removePersistentDomain(forName: "GalendarTests")
    }
    override func tearDown() { try? FileManager.default.removeItem(at: url) }

    private func make(isOn: Bool = true) -> Galendar {
        settings.set(isOn, forKey: Galendar.key)
        return Galendar(url: url, settings: settings, calendar: TestDate.mondayCalendar, now: { [unowned self] in clock })
    }

    private func store(_ source: FakeCalendarSource, _ galendar: Galendar?) async -> CalendarStore {
        let store = CalendarStore(source: source, calendar: TestDate.mondayCalendar, now: { [unowned self] in clock }, settings: settings, galendar: galendar)
        await store.becameActive()
        return store
    }

    func test_off_everyDayIsAsWithoutIt_andNoFileIsMade() async {
        let source = FakeCalendarSource()
        source.events = [.make(id: "a", start: TestDate.date(day: 11, hour: 9), end: TestDate.date(day: 11, hour: 10))]
        let plain = await store(source, nil), off = await store(source, make(isOn: false))
        for week in -8...16 { XCTAssertEqual(plain.days(inWeek: week), off.days(inWeek: week)) }
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

    func test_logging_showsAtOnce_withoutReadingTheCalendarsAgain() async throws {
        let source = FakeCalendarSource(), galendar = make(), store = await store(source, galendar)
        _ = store.days(inWeek: 0)
        let reads = source.queryCount
        try galendar.toggle(galendar.today)
        XCTAssertEqual(store.days(inWeek: 0)[0].allDayEvents.map(\.title), ["Period"])
        XCTAssertEqual(store.days(inWeek: 0)[0].allDayEvents.first?.ink, 1)
        XCTAssertEqual(store.days(inWeek: 0)[1].allDayEvents.map(\.title), ["Period likely"])
        XCTAssertTrue(store.days(inWeek: 4).contains { $0.allDayEvents.contains { $0.ink.map { $0 < 1 } ?? false } })
        try galendar.toggle(galendar.today)
        XCTAssertTrue(store.days(inWeek: 0)[0].events.isEmpty)
        XCTAssertEqual(source.queryCount, reads)
        // It hides no calendar, and takes no time.
        XCTAssertEqual(store.knowledge, .all)
        XCTAssertFalse(store.calendars.contains { $0.id == Galendar.id })
    }

    func test_flyingWest_aDayLoggedAheadShowsOnce_andStays() throws {
        let galendar = make(), today = galendar.today
        try galendar.mark(Set([today - 1, today].map { TestDate.mondayCalendar.dateComponents([.calendar, .era, .year, .month, .day], from: galendar.date(of: $0)) }))
        clock = galendar.date(of: today - 1).addingTimeInterval(43_200)
        let starts = galendar.events(from: galendar.date(of: today - 3), to: galendar.date(of: today + 10)).map(\.start)
        XCTAssertEqual(starts.count, Set(starts).count)
        XCTAssertEqual(galendar.marked.count, 1)
        try galendar.mark([])
        XCTAssertEqual(galendar.days, [today])
    }

    func test_theKnobIsInked_onTheDaysThatHaveADrop_andNoOthers() throws {
        let galendar = make(), today = galendar.today
        for cycles in 1...4 {
            for day in 0..<3 { try galendar.toggle(today - 20 - cycles * 28 + day) }
            let drops = Dictionary(uniqueKeysWithValues: galendar.events(from: galendar.date(of: today - 150), to: galendar.date(of: today + 150)).map { (galendar.number(of: $0.start), $0.ink ?? 0) })
            XCTAssertTrue(drops.values.contains { $0 < 1 })
            for day in today - 150...today + 150 { XCTAssertEqual(galendar.ink(on: day), drops[day] ?? 0, "\(day - today)") }
        }
    }

    func test_theMonthsEnd_withTheLastDrop_andEveryDropHasWords() throws {
        let galendar = make(), today = galendar.today
        XCTAssertEqual(galendar.horizon, today)
        XCTAssertNil(galendar.nextNote)
        for cycle in 1...4 { try galendar.toggle(today - cycle * 28 + 10) }
        XCTAssertGreaterThan(galendar.horizon, today + 28)
        XCTAssertGreaterThan(galendar.ink(on: galendar.horizon), 0)
        XCTAssertNotNil(galendar.nextNote)
        for day in today + 1...today + 200 {
            XCTAssertEqual(galendar.meaning(of: day) != nil, galendar.ink(on: day) > 0)
            if day > galendar.horizon { XCTAssertEqual(galendar.ink(on: day), 0) }
        }
        try galendar.deleteAll()
        XCTAssertEqual(galendar.horizon, today)
    }

    func test_theRipple_readsNoCalendars() async throws {
        let source = FakeCalendarSource(), store = await store(source, make())
        _ = store.day(at: 0)
        let reads = source.queryCount
        for index in -100...100 { _ = store.dayIfRead(at: index) }
        XCTAssertEqual(source.queryCount, reads)
        XCTAssertNotNil(store.dayIfRead(at: 0))
        XCTAssertNil(store.dayIfRead(at: 100))
    }

    func test_whatHasYetToCome_isNeverLogged() throws {
        let galendar = make(), today = galendar.today
        try galendar.toggle(today + 5)
        XCTAssertEqual(galendar.days, [today])
        galendar.stroke = .init(origin: today - 1, end: today + 4)
        try galendar.letGo()
        XCTAssertEqual(galendar.days, [today - 1, today])
        XCTAssertEqual(galendar.ripples, 1)
        XCTAssertNil(galendar.stroke)
    }

    func test_marking_backfillsAndClears_butNothingToCome() throws {
        let galendar = make(), today = galendar.today
        try galendar.toggle(today)
        func day(_ number: Int) -> DateComponents { TestDate.mondayCalendar.dateComponents([.calendar, .era, .year, .month, .day], from: galendar.date(of: number)) }
        XCTAssertEqual(galendar.marked, [day(today)])
        try galendar.mark(galendar.marked.union([day(today - 400), day(today - 28), day(today + 1)]))
        XCTAssertEqual(galendar.days, [today - 400, today - 28, today])
        try galendar.mark(galendar.marked.subtracting([day(today)]))
        XCTAssertEqual(galendar.days, [today - 400, today - 28])
    }

    func test_ink_goesEitherWay_andOffTheKnobDoesNothing() throws {
        let galendar = make(), today = galendar.today
        galendar.stroke = .init(origin: today, end: today - 3)
        galendar.stroke?.isAway = true
        try galendar.letGo()
        XCTAssertEqual(galendar.days, [])
        galendar.stroke = .init(origin: today, end: today - 3)
        try galendar.letGo()
        XCTAssertEqual(galendar.days, Set(today - 3...today))
    }

    func test_aFingerOnTheRim_reachesFourDaysEitherWay() {
        XCTAssertEqual(InkKey.days(at: KnobZoom.needle), 0)
        XCTAssertEqual(InkKey.days(at: 0), -4)
        XCTAssertEqual(InkKey.days(at: Knob.quarter), 4)
    }

    func test_ink_spreadsAsFarAsThePeriodIsExpectedToGo() throws {
        let galendar = make(), today = galendar.today
        XCTAssertEqual(galendar.reach(from: today), today + 4)
        try galendar.toggle(today - 1)
        XCTAssertEqual(galendar.reach(from: today), today + 3)
    }

    func test_theNextDay_theForecastIsAnother() throws {
        let galendar = make()
        galendar.stroke = .init(origin: galendar.today - 32, end: galendar.today - 28)
        try galendar.letGo()
        clock += 5 * 86_400
        XCTAssertTrue(galendar.forecast!.periods[0].days.keys.allSatisfy { $0 >= galendar.today })
    }

    func test_switchedOff_itKeepsWhatWasLogged_andDeletedItIsGone() async throws {
        let galendar = make(), store = await store(FakeCalendarSource(), galendar)
        try galendar.toggle(galendar.today)
        galendar.turn(on: false)
        XCTAssertTrue(store.days(inWeek: 0)[0].events.isEmpty)
        galendar.turn(on: true)
        XCTAssertEqual(store.days(inWeek: 0)[0].events.count, 1)
        try galendar.deleteAll()
        XCTAssertTrue(store.days(inWeek: 0).allSatisfy(\.events.isEmpty))
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

    func test_siriAndSearch_neverHearOfIt() async throws {
        let galendar = make(), store = await store(FakeCalendarSource(), galendar)
        try galendar.toggle(galendar.today)
        let index = await store.readIndex()
        XCTAssertEqual(index?.hits(for: "period", at: clock).count, 0)
        XCTAssertNil(LendaApp.makeStore().galendar)
    }
}
