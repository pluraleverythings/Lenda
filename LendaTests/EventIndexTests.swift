import XCTest
@testable import Lenda

/// Now is Monday 10 March 2025, 09:00.
final class EventIndexTests: XCTestCase {
    private let now = TestDate.referenceToday

    private func event(_ title: String, _ month: Int, _ day: Int, hour: Int = 12, id: String = UUID().uuidString,
                       at location: String? = nil, calendar: String? = nil) -> SourceEvent {
        let start = TestDate.date(month: month, day: day, hour: hour)
        return .make(id: id, title: title, start: start, end: start + 3600, location: location, calendar: calendar)
    }

    private func titles(_ query: String, in events: [SourceEvent]) -> [String] {
        let hits = EventIndex(events).hits(for: query, at: now)
        return (hits.coming + hits.past).map(\.event.title)
    }

    // MARK: - Matching

    func test_caseAndAccentsDontMatter_eitherWay() {
        let events = [event("Caffè con Zoë", 3, 11)]
        for query in ["caffe", "CAFFÈ", "zoe", "Zoë", "ffè c"] { XCTAssertEqual(titles(query, in: events).count, 1, query) }
        XCTAssertEqual(titles("tea", in: events), [])
    }

    func test_everyWordHasToMatch_inAnyOrderAndAnyPlace() {
        let events = [event("Dinner with Luca", 3, 11, at: "Trattoria Nove", calendar: "Home"), event("Dinner", 3, 12)]
        XCTAssertEqual(titles("luca dinner", in: events), ["Dinner with Luca"])
        XCTAssertEqual(titles("  nove   din ", in: events), ["Dinner with Luca"])
        XCTAssertEqual(titles("luca lunch", in: events), [])
    }

    /// Or "work" would list all there is in it.
    func test_theCalendarsName_isNotSearched() {
        XCTAssertEqual(titles("rossi", in: [event("Dentist", 3, 11, calendar: "ana.rossi@example.com")]), [])
    }

    func test_theKeyboardsCurlyApostrophe_findsAStraightOne() {
        XCTAssertEqual(titles("anna’s", in: [event("Anna's birthday", 3, 11)]), ["Anna's birthday"])
        XCTAssertEqual(titles("anna's", in: [event("Anna’s birthday", 3, 11)]), ["Anna’s birthday"])
    }

    func test_aLinkIsFoundByItsSite_notByWhatFollows() {
        let events = [event("Call", 3, 11, at: "https://video.example.com/j/987?pwd=abcdef")]
        XCTAssertEqual(titles("video.example", in: events), ["Call"])
        XCTAssertEqual(titles("abcdef", in: events), [])
    }

    func test_nothingTyped_findsNothing() {
        for query in ["", "  "] { XCTAssertEqual(titles(query, in: [event("Dinner", 3, 11)]), []) }
    }

    // MARK: - Order

    func test_comingNearestFirst_thenPastMostRecentFirst() {
        let events = [event("call D", 1, 5), event("call B", 5, 1), event("call C", 3, 9), event("call A", 3, 10)]
        let hits = EventIndex(events).hits(for: "call", at: now)
        XCTAssertEqual(hits.coming.map(\.event.title), ["call A", "call B"])
        XCTAssertEqual(hits.past.map(\.event.title), ["call C", "call D"])
    }

    func test_whatIsOnNowIsComing_andWhatJustEndedIsPast() {
        let hits = EventIndex([event("call on", 3, 10, hour: 9), event("call over", 3, 10, hour: 8)]).hits(for: "call", at: now)
        XCTAssertEqual(hits.coming.map(\.event.title), ["call on"])
        XCTAssertEqual(hits.past.map(\.event.title), ["call over"])
    }

    func test_whatIsOnNow_opensToday_andTheRestTheirOwnDay() {
        let holiday = SourceEvent.make(title: "call off", start: TestDate.date(day: 3), end: TestDate.date(day: 20), isAllDay: true)
        let hits = EventIndex([holiday, event("call later", 3, 12), event("call over", 3, 8)]).hits(for: "call", at: now)
        XCTAssertEqual(hits.coming.map { $0.date(at: now) }, [now, TestDate.date(day: 12, hour: 12)])
        XCTAssertEqual(hits.past.map { $0.date(at: now) }, [TestDate.date(day: 8, hour: 12)])
    }

    // MARK: - Repeats

    func test_aRepeatingEvent_isThereOnce_atItsNextTime() {
        let events = (1...28).reversed().map { event("Standup", 3, $0, hour: 8, id: "s") }
        let hits = EventIndex(events).hits(for: "stand", at: now)
        XCTAssertEqual(hits.coming.map(\.event.start), [TestDate.date(day: 11, hour: 8)])
        XCTAssertEqual(hits.past, [])
        XCTAssertEqual(hits.coming.first?.repeats, true)
    }

    func test_aRepeatingEventThatIsOver_isThereOnce_atItsLastTime() {
        let hits = EventIndex((1...7).map { event("Course", 3, $0, id: "c") }).hits(for: "course", at: now)
        XCTAssertEqual(hits.coming, [])
        XCTAssertEqual(hits.past.map(\.event.start), [TestDate.date(day: 7, hour: 12)])
    }

    func test_oneRenamedTime_isFoundByItsOwnName_andDoesntListTheSeriesTwice() {
        let events = [11, 12, 14].map { event("Standup", 3, $0, id: "s") } + [event("Standup with Ana", 3, 13, id: "s/RID=820629000")]
        XCTAssertEqual(titles("ana", in: events), ["Standup with Ana"])
        XCTAssertEqual(EventIndex(events).hits(for: "standup", at: now).coming.map(\.event.start), [TestDate.date(day: 11, hour: 12)])
    }

    func test_separateEventsOfOneName_areAllThere() {
        XCTAssertEqual(titles("dentist", in: [event("Dentist", 1, 5), event("Dentist", 2, 5), event("Dentist", 4, 5)]).count, 3)
    }

    /// The same event is read twice where two reads meet.
    func test_oneEventReadTwice_doesntRepeat() {
        let twice = event("Holiday", 3, 11, id: "h")
        XCTAssertEqual(EventIndex([twice, twice]).hits(for: "holiday", at: now).coming.map(\.repeats), [false])
    }

    // MARK: - From the store

    @MainActor
    func test_theStoreLeavesOut_whatTheDaysLeaveOut() async throws {
        let settings = UserDefaults(suiteName: "EventIndexTests")!
        settings.removePersistentDomain(forName: "EventIndexTests")
        let source = FakeCalendarSource()
        source.writableCalendars.append(EventCalendar(id: "work", title: "Work", cgColor: nil))
        var declined = event("call declined", 3, 11, calendar: "home")
        declined.answer = .declined
        source.events = [event("call home", 3, 11, calendar: "home"), event("call work", 3, 11, calendar: "work"), declined,
                         event("call too", 3, 11, calendar: "home")]
        let store = CalendarStore(source: source, calendar: TestDate.mondayCalendar, now: { TestDate.referenceToday }, settings: settings)
        await store.becameActive()
        store.toggle(source.calendars[1])
        let index = await store.readIndex()
        XCTAssertEqual(Set(try XCTUnwrap(index).hits(for: "call", at: now).coming.map(\.event.title)), ["call home", "call too"])
        store.showsDeclined = true
        let all = await store.readIndex()
        XCTAssertEqual(try XCTUnwrap(all).hits(for: "declined", at: now).count, 1)
        // The next of a series, and one after it.
        let later = event("call declined", 3, 18, calendar: "home")
        XCTAssertEqual(EventIndex([declined, later].map { SourceEvent(id: "s", title: $0.title, start: $0.start, end: $0.end, isAllDay: false, location: nil, calendarID: nil, calendarName: nil, cgColor: nil, isReadOnly: false, answer: $0.answer) })
            .hits(for: "declined", at: now).coming.map(\.event.start), [later.start])
    }

    @MainActor
    func test_theStoreReadsAYearBackAndTwoAhead_offTheMainThread_andSaysWhenToReadAgain() async throws {
        let source = FakeCalendarSource()
        source.events = [-13, -11, 23, 25].map { months in
            let start = TestDate.calendar.date(byAdding: .month, value: months, to: now)!
            return .make(title: "call \(months)", start: start, end: start + 3600)
        }
        let store = CalendarStore(source: source, calendar: TestDate.mondayCalendar, now: { TestDate.referenceToday })
        await store.becameActive()
        let index = await store.readIndex()
        let hits = try XCTUnwrap(index).hits(for: "call", at: now)
        XCTAssertEqual((hits.coming + hits.past).map(\.event.title), ["call 23", "call -11"])
        XCTAssertFalse(source.lastQueryWasOnMain)
        let before = store.revision
        source.onChange?()
        XCTAssertNotEqual(store.revision, before)
    }

    /// Today is where one read ends and the next begins.
    @MainActor
    func test_aMomentRightBetweenTwoReads_isFound() async throws {
        let source = FakeCalendarSource()
        source.events = [.make(title: "call", start: TestDate.date(day: 10), end: TestDate.date(day: 10))]
        let store = CalendarStore(source: source, calendar: TestDate.mondayCalendar, now: { TestDate.referenceToday })
        await store.becameActive()
        let index = await store.readIndex()
        XCTAssertEqual(try XCTUnwrap(index).hits(for: "call", at: now).past.count, 1)
    }

    @MainActor
    func test_closingSearch_stopsTheReading() async {
        let source = FakeCalendarSource()
        let store = CalendarStore(source: source, calendar: TestDate.mondayCalendar, now: { TestDate.referenceToday })
        await store.becameActive()
        let task = Task { await store.readIndex() }
        task.cancel()
        let index = await task.value
        XCTAssertNil(index)
        XCTAssertEqual(source.queryCount, 0)
    }

    // MARK: - Speed

    /// Three years of a full calendar: 130 events a week, half of them repeating.
    func test_aLetterOnAFullCalendar_isQuick() {
        let words = ["Budget", "Planning", "Dentist", "Lunch", "Review", "Call", "Ana", "Football"]
        let events = (0..<20_000).map { i in
            SourceEvent.make(id: i % 2 == 0 ? "series \(i % 80)" : "\(i)", title: "\(words[i % 8]) \(words[i / 8 % 8]) \(i % 2 == 0 ? i % 80 : i)",
                             start: now + Double(i - 6_000) * 4_700, end: now + Double(i - 6_000) * 4_700 + 3_600, location: "Room \(i % 9)", calendar: "Work")
        }
        let built = ContinuousClock().measure { _ = EventIndex(events) }
        let index = EventIndex(events)
        let found = ContinuousClock().measure { for query in ["a", "bu", "xyz", "ana lunch"] { _ = index.hits(for: query, at: now) } }
        print("SPEED index", built, "four searches", found)
        XCTAssertLessThan(found, .seconds(1))
    }
}
