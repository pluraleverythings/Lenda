import XCTest
@testable import Lenda

final class PullDownTests: XCTestCase {
    func testGoesWhenPulledFarOrFlicked() {
        XCTAssertTrue(PullDown.isAway(distance: 120, speed: 0, height: 200))
        XCTAssertTrue(PullDown.isAway(distance: 20, speed: 900, height: 200))
        XCTAssertTrue(PullDown.isAway(distance: 130, speed: 0, height: 600), "no further on a tall panel")
    }

    func testStaysWhenBarelyMovedOrPushedBack() {
        XCTAssertFalse(PullDown.isAway(distance: 40, speed: 0, height: 200))
        XCTAssertFalse(PullDown.isAway(distance: 120, speed: -400, height: 200))
        XCTAssertFalse(PullDown.isAway(distance: 0, speed: 3000, height: 200), "a scroll that never got to the top")
    }
}
