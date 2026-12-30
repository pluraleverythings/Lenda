import XCTest
@testable import Lenda

final class DayReportTests: XCTestCase {
    private func at(_ hour: Int, _ minute: Int = 0, day: Int = 10) -> Date { TestDate.date(day: day, hour: hour, minute: minute) }

    private func event(_ title: String, _ start: Date, _ end: Date, allDay: Bool = false, at place: String? = nil) -> SourceEvent {
        .make(title: title, start: start, end: end, isAllDay: allDay, location: place)
    }

    /// At twenty past ten on Monday the 10th.
    private func report(_ events: [SourceEvent], knowledge: Knowledge = .all) -> String {
        func day(_ number: Int) -> DayBucket { DayBucket(interval: DateInterval(start: at(0, day: number), end: at(0, day: number + 1)), sources: events) }
        var clock = Date.FormatStyle(locale: Locale(identifier: "en_GB")).hour().minute()
        clock.timeZone = TestDate.calendar.timeZone
        return DayReport(today: day(10), tomorrow: day(11), now: at(10, 20), knowledge: knowledge, clock: clock).text
    }

    func test_whatIsToDo_isSaidApart_andTakesNoTime() {
        var milk = event("Buy milk", at(0), at(0, day: 11), allDay: true), late = event("Pay the bill", at(9), at(9)), call = event("Call Mum", at(12), at(12))
        milk.reminder = Reminder()
        call.reminder = Reminder()
        late.reminder = Reminder()
        XCTAssertEqual(report([milk, late, call, event("Offsite", at(0), at(0, day: 11), allDay: true)]),
                       "All day: Offsite. To do: Buy milk and Pay the bill. Next is Call Mum, in 1 hour, 40 minutes, at 12:00.")
    }

    func test_saysWhatIsLeft_inOrder() {
        XCTAssertEqual(report([
            event("Anna's birthday", at(0), at(0, day: 11), allDay: true),
            event("Standup", at(9), at(9, 15)),
            event("Planning", at(10), at(11)),
            event("Design review", at(11), at(12, 30), at: "Room 4, 1 High Street"),
            event("Lunch", at(12), at(12, 45)),
            event("One to one", at(15), at(15, 30)),
            event("Debrief", at(15, 30), at(16)),
            event("Call", at(16, 30), at(17), at: "https://zoom.us/j/1"),
            event("Standup", at(9, day: 11), at(9, 15, day: 11)),
        ]), "All day: Anna's birthday. Now: Planning, until 11:00. Next is Design review, in 40 minutes, at 11:00, Room 4. "
            + "Overlapping, at 12:00, Lunch. Free from 12:45 until 15:00, then One to one. Straight after, at 15:30, Debrief. "
            + "At 16:30, Call. First tomorrow is Standup, at 09:00.")
    }

    /// A conference with hours of its own takes all of the day between.
    func test_neverSaysFree_duringWhatRunsThroughTheDay() {
        let text = report([event("Conference", at(9, day: 9), at(17, day: 11)), event("A", at(11), at(12)), event("B", at(15), at(16))])
        XCTAssertEqual(text, "All day: Conference. Next is A, in 40 minutes, at 11:00. At 15:00, B.")
    }

    func test_whatIsOnAndWhatIsNext_canClash() {
        XCTAssertEqual(report([event("Workshop", at(10), at(12)), event("Call", at(11), at(11, 30), at: "Room 4, https://zoom.us/j/1")]),
                       "Now: Workshop, until 12:00. Next is Call, in 40 minutes, at 11:00, Room 4, before Workshop ends.")
    }

    func test_manyWholeDays_areCutShort() {
        XCTAssertEqual(report((1...5).map { event("B\($0)", at(0), at(0, day: 11), allDay: true) }),
                       "All day: B1, B2, B3 and 2 more. Nothing at a set time today.")
    }

    func test_neverSaysFree_whileACalendarIsHidden() {
        let events = [event("A", at(11), at(12)), event("B", at(15), at(16))]
        XCTAssertEqual(report(events, knowledge: .some), "Next is A, in 40 minutes, at 11:00. At 15:00, B. Hidden calendars are left out.")
    }

    func test_withNothingLeft() {
        XCTAssertEqual(report([]), "Nothing on today.")
        XCTAssertEqual(report([event("Standup", at(9), at(9, 15))]), "Nothing more today.")
        XCTAssertEqual(report([event("Night shift", at(9), at(6, day: 11))]), "Now: Night shift, until after midnight. Nothing after that today.")
    }

    func test_aLongDay_isCutShort() {
        let events = (11...19).map { event("E\($0)", at($0), at($0, 30)) }
        XCTAssertTrue(report(events).hasSuffix("At 16:00, E16. And 3 more, the last at 19:00."), report(events))
    }

    @MainActor
    func test_saysNothing_withoutAccess() async {
        let source = FakeCalendarSource()
        source.accessOutcome = .deny
        let store = CalendarStore(source: source, calendar: TestDate.calendar, now: { TestDate.referenceToday })
        await store.becameActive()
        XCTAssertNil(store.report)
        source.accessOutcome = .grant
        await store.becameActive()
        XCTAssertEqual(store.report, "Nothing on today.")
    }
}
