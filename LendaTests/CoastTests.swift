import XCTest
@testable import Lenda

final class CoastTests: XCTestCase {
    private let range = -100.0...100.0

    func test_aThrow_startsAtTheFingersSpeed_neverTurnsBack_andEndsOnADay() {
        for (start, speed) in [(0.3, 200.0), (0.3, -200), (4.6, 13), (-7.2, 5000), (95, 300), (-92.2, -40)] {
            let coast = Coast(from: start, speed: speed, in: range)
            XCTAssertEqual(coast.target, coast.target.rounded())
            XCTAssertTrue(range.contains(coast.target))
            XCTAssertLessThanOrEqual(abs(coast.target - start), Coast.farthest + 0.5)
            var last = start, time = 0.0
            while let position = coast.position(after: time) {
                XCTAssertGreaterThanOrEqual((position - last) * speed, -1e-9, "turned back")
                XCTAssertLessThan(abs(position - last), max(1, abs(speed) / 100), "jumped")
                (last, time) = (position, time + 1.0 / 120)
            }
            XCTAssertEqual(last, coast.target, accuracy: 0.1)
            XCTAssertLessThan(time, 3)
            let early = (coast.position(after: 0.0005)! - start) / 0.0005
            XCTAssertEqual(early, speed, accuracy: abs(speed) * 0.05)
        }
    }

    func test_withLargeDays_aGentlerThrowCarries() {
        XCTAssertEqual(Coast(from: 0, speed: 8, in: range).target, 0)
        XCTAssertEqual(Coast(from: 0, speed: 8, in: range, isLarge: true).target, 5)
        XCTAssertEqual(Coast(from: 0, speed: 2, in: range, isLarge: true).target, 0)
    }

    func test_lettingGo_dropsIntoTheNearestDay() {
        XCTAssertEqual(Coast(from: 3.4, speed: 5, in: range).target, 3)
        XCTAssertEqual(Coast(from: 3.6, speed: 0, in: range).target, 4)
        XCTAssertEqual(Coast(from: 100, speed: 500, in: range).target, 100)
        XCTAssertNil(Coast(from: 3, speed: 0, in: range).position(after: 0))
    }
}
