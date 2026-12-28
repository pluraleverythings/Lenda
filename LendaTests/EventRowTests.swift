import XCTest
@testable import Lenda

final class EventRowTests: XCTestCase {

    /// Events named a, b, c… from start and end times in minutes.
    private func rows(_ times: (Int, Int)...) -> [EventRow] {
        let start = TestDate.date(day: 10)
        let day = DateInterval(start: start, duration: 86_400)
        return EventRow.rows(for: times.enumerated().map { index, time in
            DayEvent.project(.make(title: String(UnicodeScalar(UInt8(97 + index))),
                                   start: start.addingTimeInterval(Double(time.0) * 60),
                                   end: start.addingTimeInterval(Double(time.1) * 60)), onto: day)!
        })
    }

    func test_separateEvents_haveNothingToShow() {
        for row in rows((60, 90), (120, 150)) {
            XCTAssertEqual(row.level, 0)
            XCTAssertTrue(row.underlying.isEmpty)
            XCTAssertNil(row.joined)
            XCTAssertFalse(row.continues)
        }
    }

    func test_backToBack_joinsInLine() {
        let rows = rows((60, 90), (90, 120))
        XCTAssertEqual(rows.map(\.level), [0, 0])
        XCTAssertEqual(rows.map { $0.joined?.title }, [nil, "a"])
        XCTAssertEqual(rows.map(\.continues), [true, false])
        XCTAssertTrue(rows[1].underlying.isEmpty)
    }

    func test_overlap_stepsOntoTheEarlierEvent() {
        let rows = rows((60, 120), (90, 150))
        XCTAssertEqual(rows.map(\.level), [0, 1])
        XCTAssertTrue(rows[0].continues)
        XCTAssertNil(rows[1].joined)
        XCTAssertEqual(rows[1].underlying.map(\.event.title), ["a"])
        XCTAssertFalse(rows[1].underlying[0].continues)
    }

    func test_longEvent_runsUnderEverythingItOverlaps_notJustItsNeighbour() {
        let rows = rows((60, 300), (90, 120), (180, 210), (330, 360))
        XCTAssertEqual(rows.map(\.level), [0, 1, 1, 0])
        XCTAssertEqual(rows[1].underlying.map(\.continues), [true])
        XCTAssertEqual(rows[2].underlying.map(\.event.title), ["a"])
        XCTAssertEqual(rows[2].underlying.map(\.continues), [false])
        XCTAssertFalse(rows[1].continues)
        XCTAssertTrue(rows[3].underlying.isEmpty)
    }

    func test_backToBackOnTopOfALongEvent_keepsItsStep() {
        let rows = rows((60, 300), (90, 120), (120, 150))
        XCTAssertEqual(rows.map(\.level), [0, 1, 1])
        XCTAssertEqual(rows[2].joined?.title, "b")
    }

    func test_joinedEvent_staysInLine_whenALowerStepIsFree() {
        let rows = rows((60, 100), (90, 120), (120, 150))
        XCTAssertEqual(rows.map(\.level), [0, 1, 1])
    }

    func test_freedStepIsReused() {
        let rows = rows((60, 120), (90, 180), (150, 210))
        XCTAssertEqual(rows.map(\.level), [0, 1, 0])
    }

    func test_sameStart_stacks() {
        XCTAssertEqual(rows((60, 90), (60, 90), (60, 120)).map(\.level), [0, 1, 2])
    }

    func test_join_reachesPastAnEventInBetween() {
        let rows = rows((60, 180), (120, 150), (180, 240))
        XCTAssertEqual(rows.map { $0.joined?.title }, [nil, nil, "a"])
        XCTAssertEqual(rows.map(\.level), [0, 1, 0])
        XCTAssertEqual(rows[1].underlying.map(\.continues), [true])
    }

    func test_join_skipsAReminderAtTheSameMinute() {
        let rows = rows((60, 90), (90, 90), (90, 120))
        XCTAssertEqual(rows.map { $0.joined?.title }, [nil, nil, "a"])
        XCTAssertEqual(rows.map(\.level), [0, 1, 0])
    }

    func test_twoEventsStartingAsOneEnds_onlyOneJoins_theOtherStacks() {
        let rows = rows((60, 90), (90, 120), (90, 150))
        XCTAssertEqual(rows.map { $0.joined?.title }, [nil, "a", nil])
        XCTAssertEqual(rows.map(\.level), [0, 0, 1])
    }

    func test_column_dropsEndsThatLedElsewhere() {
        let all = rows((60, 90), (90, 120), (120, 150))
        let column = EventRow.column(all[1...1])
        XCTAssertNil(column[0].joined)
        XCTAssertFalse(column[0].continues)
    }

    func test_relationText_saysWhatTheBadgesShow() {
        XCTAssertEqual(rows((60, 90), (90, 120)).map(\.relationText), [nil, "straight after a"])
        XCTAssertEqual(rows((60, 120), (90, 150)).map(\.relationText), [nil, "overlaps a"])
        XCTAssertEqual(rows((60, 90), (120, 150)).map(\.relationText), [nil, nil])
    }
}
