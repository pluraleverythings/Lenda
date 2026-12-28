import XCTest
@testable import Lenda

@MainActor
final class ClicksTests: XCTestCase {
    /// Weeks start every seventh day, months every thirtieth, and today is day 3.
    private func kind(_ day: Int) -> Notch { day == 3 ? .today : day % 30 == 0 ? .month : day % 7 == 0 ? .week : .day }

    func test_theMostImportantDayPassed_isTheOneFelt() {
        XCTAssertNil(Notch.passed(from: 5, to: 5, of: kind))
        XCTAssertEqual(Notch.passed(from: 4, to: 5, of: kind), .day)
        XCTAssertEqual(Notch.passed(from: 7, to: 8, of: kind), .day, "left, not passed")
        XCTAssertEqual(Notch.passed(from: 5, to: 9, of: kind), .week)
        XCTAssertEqual(Notch.passed(from: 33, to: 27, of: kind), .month)
        XCTAssertEqual(Notch.passed(from: 2, to: 8, of: kind), .today)
        XCTAssertEqual(Notch.passed(from: -200, to: 200, of: kind), .day, "a jump")
    }

    func test_atSpeed_onlyTheLargerOnesAreFelt() {
        let clicks = Clicks()
        XCTAssertEqual((0..<10).map { clicks.isHeard(.day, at: Double($0) * 0.02) }.filter { $0 }.count, 1)
        XCTAssertTrue(clicks.isHeard(.week, at: 0.19))
        XCTAssertTrue(clicks.isHeard(.day, at: 0.3), "slow again")
        XCTAssertTrue(clicks.isHeard(.today, at: 0.31))
        XCTAssertTrue(clicks.isHeard(.today, at: 0.32))
    }
}
