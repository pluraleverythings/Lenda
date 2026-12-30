import XCTest
@testable import Lenda

final class NudgeTests: XCTestCase {
    func test_takeTurns_untilLearntOrSaidOftenEnough() throws {
        let settings = try XCTUnwrap(UserDefaults(suiteName: "nudges"))
        settings.removePersistentDomain(forName: "nudges")
        func next(inWeek: Bool = false) -> Nudge? { Nudge.next(inWeek: inWeek, speaks: true, in: settings) }
        XCTAssertEqual(next(inWeek: true), .week)
        XCTAssertEqual(next(), .add)
        Nudge.add.said(in: settings)
        XCTAssertEqual(next(), .calendars)
        Nudge.calendars.learnt(in: settings)
        XCTAssertEqual(next(), .add)
        Nudge.add.said(in: settings)
        Nudge.add.said(in: settings)
        XCTAssertNil(next())
        XCTAssertEqual(next(inWeek: true), .week)
        XCTAssertNil(Nudge.next(inWeek: false, speaks: false, in: settings))
    }
}
