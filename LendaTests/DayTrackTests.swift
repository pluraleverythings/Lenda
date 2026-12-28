import XCTest
@testable import Lenda

final class DayTrackTests: XCTestCase {
    func testLensSpreadsOnlyTheDaysAroundIt() {
        let flat = Lens(y: 300), lens = Lens(zoom: 1, y: 300)
        XCTAssertEqual(flat.y(days: 3), 300 + 3 * Lens.spacing)
        XCTAssertEqual(lens.y(days: 0), 300)
        XCTAssertGreaterThan(lens.y(days: 1) - lens.y(days: 0), 24)
        XCTAssertEqual(lens.y(days: 11) - lens.y(days: 10), Lens.spacing, accuracy: 0.1)
        XCTAssertEqual(lens.edge(at: 300 + 120), YearDial.width)
    }

    /// Days -10...10 on a 700pt screen, with day 2 three screens tall.
    private var track: DayTrack = {
        var track = DayTrack(range: -10...10)
        track.viewport = 700
        track.measured(2, height: 2100)
        track.measured(3, height: 400)
        return track
    }()

    func test_offsetAndPosition_areInverse_andOnlyGrow() {
        var last = -1.0
        for position in stride(from: -10.0, through: 10, by: 0.05) {
            let offset = track.offset(for: position)
            XCTAssertGreaterThan(offset, last)
            XCTAssertEqual(track.position(at: offset), position, accuracy: 0.0001)
            last = offset
        }
    }

    func test_tallDay_scrollsAtTheSpeedOfTheFinger() {
        XCTAssertEqual(track.offset(for: 2.5) - track.offset(for: 2), 1050, accuracy: 0.001)
        XCTAssertEqual(track.offset(for: 4) - track.offset(for: 3), DayTrack.step)
    }

    func test_leavingATallDay_takesNoMoreTravelThanAnyOther() {
        let end = track.offset(for: track.rest(near: 2.7))
        XCTAssertEqual(track.offset(for: 3) - end, DayTrack.step, accuracy: 0.001)
        XCTAssertEqual(track.rest(near: track.position(at: end + DayTrack.step * 0.6)), 3)
        // One point too tall costs one point.
        track.measured(5, height: 701)
        XCTAssertEqual(track.offset(for: 6) - track.offset(for: 5), DayTrack.step + 1, accuracy: 0.001)
    }

    func test_oneSwipe_doesNotSkipTheUnreadEndOfATallDay() {
        let end = track.rest(near: 2.7)
        XCTAssertEqual(track.rest(near: 5, from: 2), end)
        XCTAssertEqual(track.rest(near: 5, from: end), 5)
        XCTAssertEqual(track.rest(near: 5, from: end - 0.05), 5, "hardly anything left to read")
        XCTAssertEqual(track.rest(near: 2.3, from: 2), 2.3)
        XCTAssertEqual(track.rest(near: 0, from: 2.3), 0)
        XCTAssertEqual(track.rest(near: 5, from: 1), 5)
    }

    func test_rest_isOnAWholeDay_orInsideATallOneUntilItsEndShows() {
        XCTAssertEqual(track.rest(near: 0.4), 0)
        XCTAssertEqual(track.rest(near: 0.6), 1)
        XCTAssertEqual(track.rest(near: 2.3), 2.3)
        XCTAssertEqual(track.rest(near: 2.7), 2 + 2.0 / 3, accuracy: 0.0001)
        XCTAssertEqual(track.rest(near: 2.95), 3)
        XCTAssertEqual(track.rest(near: -11), -10)
    }

    func test_topDay_staysOnATallDayToItsEnd() {
        XCTAssertEqual(track.topDay(at: 2.6), 2)
        XCTAssertEqual(track.topDay(at: 2.95), 3)
        XCTAssertEqual(track.topDay(at: 0.6), 1)
    }

    func test_stepping_reachesEveryPartOfATallDay_andSkipsNoDay() {
        var position = 1.0, stops = [position]
        while position < 4 { position = track.step(1, from: position); stops.append(position) }
        XCTAssertEqual(stops.map { ($0 * 100).rounded() / 100 }, [1, 2, 2.27, 2.53, 2.67, 3, 4])
        XCTAssertEqual(track.step(-1, from: 2.2), 2)
        XCTAssertEqual(track.step(-1, from: 2), 1)
    }

    func test_dayThatFitsAgain_isNoLongerTall() {
        track.measured(2, height: 600)
        XCTAssertEqual(track.offset(for: 3) - track.offset(for: 2), DayTrack.step)
    }

    func test_biggerScreen_forgetsDaysThatNowFit() {
        track.viewport = 2200
        XCTAssertEqual(track.rest(near: 2.4), 2)
    }
}

/// The scroll view on its own, with days measured while it moves.
@MainActor
final class DayScrollerTests: XCTestCase {
    private var window: UIWindow!
    private let reel = Reel(position: 0, range: -100...100)

    override func setUp() async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        window = UIWindow(windowScene: scene)
        window.rootViewController = DayScrollController(reel: reel, content: UIViewController())
        window.makeKeyAndVisible()
        window.layoutIfNeeded()
    }

    override func tearDown() async throws { window = nil }

    func test_animatedMove_arrives_whenATallDayTurnsUpOnTheWay() async throws {
        for (target, tall) in [(6.0, 3), (0.0, 2)] {
            reel.move(to: target, animated: true)
            try await Task.sleep(for: .milliseconds(80))
            reel.measured(tall, height: 3000)
            try await Task.sleep(for: .milliseconds(1200))
            XCTAssertEqual(reel.position, target, accuracy: 0.01)
        }
    }

    func test_restingInsideATallDay_settlesWhenItFitsAgain() async throws {
        reel.measured(0, height: 3000)
        reel.move(to: 0.4)
        XCTAssertEqual(reel.position, 0.4, accuracy: 0.01)
        reel.measured(0, height: 300)
        try await Task.sleep(for: .milliseconds(800))
        XCTAssertEqual(reel.position, 0, accuracy: 0.01)
    }
}
