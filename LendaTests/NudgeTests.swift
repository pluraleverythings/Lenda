import XCTest
@testable import Lenda

final class NudgeTests: XCTestCase {
    private var settings: UserDefaults!

    override func setUp() {
        settings = UserDefaults(suiteName: "nudges")
        settings.removePersistentDomain(forName: "nudges")
    }

    private func next(on page: AgendaPage = .day, speaks: Bool = true, besides said: Set<Nudge> = []) -> Nudge? {
        Nudge.next(on: page, speaks: speaks, besides: said, in: settings)
    }

    func test_whatMattersMostComesFirst_andOnlyWhereItIsOfUse() {
        XCTAssertEqual(next(), .dial)
        XCTAssertEqual(next(besides: [.dial]), .add)
        XCTAssertEqual(next(speaks: false, besides: [.dial]), .calendars)
        XCTAssertEqual(next(on: .week, besides: [.dial]), .weekend)
        XCTAssertEqual(next(on: .week, besides: [.dial, .weekend]), .week)
        XCTAssertEqual(next(on: .month, besides: [.dial]), .month)
        XCTAssertNil(next(besides: Set(Nudge.allCases)))
    }

    func test_takeTurns_untilLearntOrSaidOftenEnough() {
        Nudge.dial.learnt(in: settings)
        XCTAssertEqual(next(), .add)
        Nudge.add.said(in: settings)
        XCTAssertEqual(next(), .calendars)
        Nudge.calendars.learnt(in: settings)
        XCTAssertEqual(next(), .add)
        Nudge.add.said(in: settings)
        Nudge.add.said(in: settings)
        XCTAssertNil(next())
        XCTAssertEqual(next(on: .week), .weekend)
        Nudge.startOver(in: settings)
        XCTAssertEqual(next(), .dial)
    }
}
