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

    func test_aDeclinedEvent_changesNothingForTheOthers() {
        let times = [(60, 120), (60, 90), (90, 100), (120, 180), (150, 200)], start = TestDate.date(day: 10)
        func rows(_ answers: [Answer?]) -> [EventRow] {
            EventRow.rows(for: zip(times, answers).filter { $0.1 != .accepted }.map { time, answer in
                var event = SourceEvent.make(id: "\(time)", start: start + Double(time.0) * 60, end: start + Double(time.1) * 60)
                event.answer = answer
                return DayEvent.project(event, onto: DateInterval(start: start, duration: 86_400))!
            })
        }
        let real = rows([nil, .accepted, .accepted, nil, nil]), all = rows([nil, .declined, .declined, nil, nil])
        XCTAssertEqual(all.filter { !$0.event.isDeclined }, real)
        XCTAssertEqual(all.map(\.level), [0, 1, 1, 0, 1], "aside where it is in the way")
        XCTAssertEqual(all.map(\.continues), [true, false, false, true, false])
        XCTAssertEqual(all[2].underlying.map(\.continues), [true], "what is behind it goes on")
    }

    func test_aFinger_findsTheRealEvent_underADeclinedOne() {
        let day = DateInterval(start: TestDate.date(day: 10), duration: 86_400)
        func found(_ answer: Answer?, _ frame: CGRect) -> Found {
            var event = SourceEvent.make(id: "\(frame)", start: day.start, end: day.start + 3600)
            event.answer = answer
            return .event(DayEvent.project(event, onto: day)!, frame)
        }
        let real = found(nil, CGRect(x: 0, y: 0, width: 40, height: 80)), no = found(.declined, CGRect(x: 10, y: 20, width: 30, height: 90))
        XCTAssertEqual(Found.nearest(to: CGPoint(x: 20, y: 40), in: [real, no])?.id, real.id)
        XCTAssertEqual(Found.nearest(to: CGPoint(x: 20, y: 100), in: [real, no])?.id, no.id)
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

    func test_relationText_saysWhatTheBadgesShow() {
        XCTAssertEqual(rows((60, 90), (90, 120)).map(\.relationText), [nil, "straight after a"])
        XCTAssertEqual(rows((60, 120), (90, 150)).map(\.relationText), [nil, "overlaps a"])
        XCTAssertEqual(rows((60, 90), (120, 150)).map(\.relationText), [nil, nil])
    }
}
