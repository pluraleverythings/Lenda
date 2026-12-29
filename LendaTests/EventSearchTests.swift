import XCTest
@testable import Lenda

@MainActor
final class EventSearchTests: XCTestCase {
    private let source = FakeCalendarSource()
    private let now = TestDate.referenceToday

    private func makeStore() async -> CalendarStore {
        let store = CalendarStore(source: source, calendar: TestDate.mondayCalendar, now: { TestDate.referenceToday })
        await store.becameActive()
        return store
    }

    private func call(_ day: Int) -> SourceEvent { .make(title: "call", start: TestDate.date(day: day), end: TestDate.date(day: day, hour: 1)) }

    /// During a sync the calendars change all the time.
    func test_aChangeWhileReading_letsItFinish_andReadsOnceMore() async throws {
        let store = await makeStore(), search = EventSearch()
        source.events = [call(11)]
        var changes = 0
        source.onQuery = { [source] in
            guard changes < 5 else { return }
            changes += 1
            DispatchQueue.main.sync { source.onChange?() }
        }
        let reading = Task { await search.read(store, pause: .milliseconds(200)) }
        while search.readings == 0 { try await Task.sleep(for: .milliseconds(5)) }
        XCTAssertEqual(source.queryCount, 18, "the first reading wasn't started over")
        try await Task.sleep(for: .milliseconds(800))
        XCTAssertEqual(search.readings, 2)
        XCTAssertEqual(source.queryCount, 36)
        reading.cancel()
    }

    func test_theCountIsSaidOnce_untilItOrTheWordsChange() async {
        let store = await makeStore(), search = EventSearch()
        func read() async {
            let reading = Task { await search.read(store, pause: .seconds(60)) }
            let before = search.readings
            while search.readings == before { try? await Task.sleep(for: .milliseconds(5)) }
            reading.cancel()
            await search.find(at: now)
        }
        source.events = [call(11)]
        search.query = "call"
        await read()
        XCTAssertEqual(search.news(), "1 found")
        await read()
        XCTAssertNil(search.news(), "the same again")
        source.events.append(call(12))
        await read()
        XCTAssertEqual(search.news(), "2 found")
        search.query = "cal"
        await search.find(at: now)
        XCTAssertEqual(search.news(), "2 found")
        search.query = "x"
        await search.find(at: now)
        XCTAssertEqual(search.news(), "Nothing found")
        search.query = ""
        await search.find(at: now)
        XCTAssertNil(search.news())
    }
}
