import SwiftUI
import XCTest
@testable import Lenda

final class MonthTests: XCTestCase {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Rome")!
        calendar.firstWeekday = 2
        return calendar
    }()

    /// Days from Monday 1 March 2027, a month of five weeks with a change of clocks on the 28th.
    private func at(_ day: Int, _ hour: Int = 0) -> Date {
        let first = calendar.date(from: DateComponents(year: 2027, month: 3, day: 1))!
        return calendar.date(bySettingHour: hour, minute: 0, second: 0, of: calendar.date(byAdding: .day, value: day, to: first)!)!
    }

    private func event(_ title: String, _ start: Date, _ end: Date, allDay: Bool = false, calendar: String? = nil, answer: Answer? = nil) -> SourceEvent {
        var event = SourceEvent.make(id: title, title: title, start: start, end: end, isAllDay: allDay, calendar: calendar)
        event.answer = answer
        return event
    }

    private func month(_ events: [SourceEvent]) -> Month {
        Month(interval: DateInterval(start: at(0), end: at(31)), weeks: (0..<5).map { week in
            (0..<7).map { DayBucket(interval: DateInterval(start: at(week * 7 + $0), end: at(week * 7 + $0 + 1)), sources: events) }
        }, calendar: calendar)
    }

    func testATravelAcrossTwoWeeks_isCutWhereTheWeekEnds() {
        let bands = month([event("Lisbon", at(4), at(10), allDay: true)]).bands
        XCTAssertEqual(bands.map(\.row), [0, 1])
        XCTAssertEqual(bands.map(\.span), [4...7, 0...3])
        XCTAssertEqual(bands.map(\.isCutBefore), [false, true])
        XCTAssertEqual(bands.map(\.isCutAfter), [true, false])
    }

    func testATravelWithHours_isDrawnToScale_alsoWhenTheClocksChange() {
        let bands = month([event("Weekend away", at(25, 18), at(27, 12))]).bands
        XCTAssertEqual(bands.map(\.span), [4.75...6 + 11.0 / 23])
    }

    func testAPartyPastMidnight_isNoBand_andStretchesTheHoursOfEveryDay() {
        XCTAssertEqual(month([]).hours, 8...20)
        let month = month([event("Party", at(0, 22), at(1, 2))])
        XCTAssertEqual(month.bands.count, 0)
        XCTAssertEqual(month.hours, 8...24)
    }

    /// The first of the other month, and a travel's hours, would only make the days shorter.
    func testWhatIsNotOfTheMonthOrNotOfADay_leavesTheHours() {
        XCTAssertEqual(month([event("Early", at(33, 5), at(33, 6)), event("Out", at(4, 18), at(6, 9))]).hours, 8...20)
    }

    func testLongOnesComeFirst_andShareALineWhereTheyDontMeet() {
        let bands = month([event("Birthday", at(1), at(2), allDay: true), event("Ski", at(1), at(4), allDay: true),
                           event("Out", at(4, 18), at(6, 9)), event("Declined", at(0), at(7), allDay: true, answer: .declined)]).bands
        XCTAssertEqual(bands.map(\.event.title), ["Ski", "Out", "Birthday", "Declined"])
        XCTAssertEqual(bands.map(\.line), [0, 0, 1, 2])
    }

    /// Morning is at the top and evening at the bottom, at the same height on every day.
    func testEventsAreAtTheirHours() throws {
        let shape = MonthShape(month: month([event("A", at(0, 8), at(0, 11)), event("B", at(9, 17), at(9, 20)), event("C", at(28, 8), at(28, 11))]), frame: CGRect(x: 0, y: 0, width: 298, height: 520))
        func mark(_ row: Int, _ column: Int) -> CGRect {
            let cell = shape.cell(row: row, column: column), track = shape.track(in: cell)
            let band = shape.marks(of: shape.month.weeks[row][column], in: cell)[0].band
            return CGRect(x: 0, y: (band.minY - track.minY) / track.height, width: 1, height: band.maxY - track.minY)
        }
        XCTAssertEqual(mark(0, 0).minY, 0, accuracy: 0.001)
        XCTAssertEqual(mark(1, 2).minY, 0.75, accuracy: 0.001)
        XCTAssertEqual(mark(4, 0), mark(0, 0), "also once the clocks have changed")
        XCTAssertEqual(try XCTUnwrap(shape.place(of: Slot(start: at(1, 14), end: at(1, 17)))).minY, shape.track(in: shape.cell(row: 0, column: 1)).midY, accuracy: 0.001)
    }

    /// Days of 40 with 3 between them, and 100 high with 5 between them.
    func testAFingerFindsADayAndWhatIsOnIt_andMovesItToAnother() throws {
        let shape = MonthShape(month: month([event("Trip", at(1), at(3), allDay: true), event("Work", at(8, 9), at(8, 17))]), frame: CGRect(x: 10, y: 20, width: 298, height: 520))
        XCTAssertEqual(shape.day(at: CGPoint(x: 60, y: 130))?.date, at(8))
        XCTAssertEqual(shape.day(at: CGPoint(x: 0, y: 0))?.date, at(0))
        XCTAssertEqual(shape.day(at: CGPoint(x: 999, y: 999))?.date, at(34))
        XCTAssertEqual(shape.find(CGPoint(x: 100, y: 45))?.event?.title, "Trip")
        XCTAssertEqual(shape.find(CGPoint(x: 70, y: 200))?.event?.title, "Work")
        XCTAssertNil(shape.find(CGPoint(x: 200, y: 400)))
        let work = try XCTUnwrap(shape.find(CGPoint(x: 70, y: 200))?.event)
        // The 30th, after the clocks have changed.
        guard case .moved(_, let slot, _) = shape.move(work, to: CGPoint(x: 70, y: 460)) else { return XCTFail() }
        XCTAssertEqual(slot, Slot(start: at(29, 9), end: at(29, 17)))
    }

    /// On the day the clocks go forward that is less than 24 hours.
    func testFromMidnightToMidnight_isABand_onTheShortestDayToo() {
        XCTAssertEqual(month([event("Market", at(27), at(28))]).bands.map(\.span), [6...7])
    }

    func testBandsThereIsNoRoomToWrite_areStillLines() {
        let shape = MonthShape(month: month([event("Ski", at(1), at(4), allDay: true)]), frame: CGRect(x: 0, y: 0, width: 600, height: 200))
        XCTAssertEqual(shape.bands.map(\.isWritten), [false])
    }

    /// Whole-day events of a whole team leave room for the day's colour.
    func testManyBandsStayInTheirHalf() {
        let team = (0..<20).map { event("Out \($0)", at(1), at(4), allDay: true) }
        let shape = MonthShape(month: month(team + [event("Work", at(1, 9), at(1, 17))]), frame: CGRect(x: 0, y: 0, width: 370, height: 580))
        let cell = shape.cell(row: 0, column: 1)
        XCTAssertGreaterThan(shape.bands.count, 3)
        XCTAssertGreaterThan(shape.track(in: cell).height, 30)
        XCTAssertLessThanOrEqual(shape.bands.map(\.frame.maxY).max() ?? 0, shape.track(in: cell).minY)
    }

    @MainActor
    func testMonthsAreCountedFromTheOneItIsNow() async {
        for start in [at(0), at(30, 23), calendar.date(from: DateComponents(year: 2027, month: 1, day: 31))!] {
            let store = CalendarStore(source: FakeCalendarSource(), calendar: calendar, now: { start }, settings: UserDefaults(suiteName: "MonthTests")!)
            await store.becameActive()
            XCTAssertEqual(store.monthIndex(for: start), 0)
            for index in [store.monthIndices.lowerBound, -12, -1, 0, 1, 2, 13, store.monthIndices.upperBound] {
                let month = store.month(at: index)
                XCTAssertEqual(store.monthIndex(for: month.interval.start), index)
                XCTAssertEqual(store.monthIndex(for: month.interval.end - 1), index)
                XCTAssertTrue((4...6).contains(month.weeks.count))
                XCTAssertLessThanOrEqual(month.weeks[0][0].date, month.interval.start)
                XCTAssertGreaterThanOrEqual(month.weeks.last![6].interval.end, month.interval.end)
                XCTAssertEqual(store.monthIndex(for: store.date(at: store.mainDay(inMonth: index))), index)
            }
        }
    }
}
