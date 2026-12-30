import Combine
import XCTest
@testable import Lenda

final class DayTrackTests: XCTestCase {
    func testASwipe_pullsTheKnobOutOrIn_orFollowsItsRim() {
        func pull(_ x: CGFloat, _ y: CGFloat, at way: CGFloat) -> Bool? { Knob.pull(CGSize(width: x, height: y), from: Knob.point(way * Knob.quarter, 140)) }
        for way in [0.35, 0.5, 0.9] {
            XCTAssertEqual(pull(0, -20, at: way), true, "up at \(way)")
            XCTAssertEqual(pull(0, 20, at: way), false, "down at \(way)")
        }
        XCTAssertEqual(pull(-15, -15, at: 0.5), true)
        XCTAssertNil(pull(15, -15, at: 0.5))
        XCTAssertNil(pull(-15, 15, at: 0.5))
        XCTAssertNil(pull(20, 0, at: 0.95), "along the top")
        XCTAssertNil(pull(0, -20, at: 0.05), "along the side")
    }

    func testEnlarging_growsTheWholeKnob_andSpreadsItsDaysEvenly() {
        let rest = KnobZoom(at: 100), large = KnobZoom(amount: 1, at: 100)
        XCTAssertEqual(rest.at(days: 3), 100 + 3 * KnobZoom.spacing)
        XCTAssertEqual(large.at(days: 0), 100)
        XCTAssertEqual(large.at(days: -2), 100 - 2 * KnobZoom.largeSpacing)
        XCTAssertEqual(rest.outer, Knob.outer)
        XCTAssertEqual(large.outer, Knob.large)
        // A place on the rim is found back from where it is drawn, at any distance.
        XCTAssertEqual(Knob.along(Knob.point(60, 200)), 60, accuracy: 0.01)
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

    /// Today, pressed while the page is still on its way somewhere else.
    func test_aNewMove_endsTheOneBefore() async throws {
        for animated in [true, false] {
            reel.move(to: 0)
            reel.move(to: 14, animated: true)
            try await Task.sleep(for: .milliseconds(120))
            reel.move(to: 13, animated: true)
            try await Task.sleep(for: .milliseconds(60))
            reel.move(to: -8, animated: animated)
            var last = reel.position
            for _ in 0..<80 {
                try await Task.sleep(for: .milliseconds(10))
                XCTAssertLessThanOrEqual(reel.position, last + 0.01, "turned back")
                last = reel.position
            }
            XCTAssertEqual(reel.position, -8, accuracy: 0.01)
        }
    }

    func test_theKnob_keepsThePlaceInATallDay_andStopsAPageOnItsWay() async throws {
        reel.measured(3, height: 3000)
        reel.move(to: 3.6)
        reel.turn(to: 3)
        reel.endTurn()
        XCTAssertEqual(reel.position, 3.6, accuracy: 0.01)
        reel.move(to: 12, animated: true)
        try await Task.sleep(for: .milliseconds(150))
        let day = reel.topDay
        reel.turn(to: Double(day))
        reel.endTurn()
        try await Task.sleep(for: .milliseconds(600))
        XCTAssertEqual(reel.topDay, day)
    }

    func test_restingInsideATallDay_settlesWhenItFitsAgain() async throws {
        reel.measured(0, height: 3000)
        reel.move(to: 0.4)
        XCTAssertEqual(reel.position, 0.4, accuracy: 0.01)
        reel.measured(0, height: 300)
        try await Task.sleep(for: .milliseconds(800))
        XCTAssertEqual(reel.position, 0, accuracy: 0.01)
    }

    /// VoiceOver finds content that is only hidden.
    func test_daysOutOfSight_areTakenOut_alsoFromTheStart() {
        let content = UIViewController()
        let scroller = DayScrollController(reel: Reel(position: 0, range: 0...10), content: content)
        scroller.isShown = false
        scroller.loadViewIfNeeded()
        XCTAssertNil(content.view.superview)
        scroller.isShown = true
        XCTAssertNotNil(content.view.superview)
        scroller.isShown = false
        XCTAssertNil(content.view.superview)
    }
}

@MainActor
final class ReelTests: XCTestCase {
    func test_theKnobRunsAhead_andThePageFollowsOnce() async throws {
        let reel = Reel(position: 0, range: -100...100)
        var pages: [Double] = []
        for day in 1...20 { reel.turn(to: Double(day)) }
        XCTAssertEqual(reel.dialDay, 20)
        XCTAssertEqual(reel.position, 0)
        for _ in 0..<40 {
            try await Task.sleep(for: .milliseconds(10))
            if reel.position != pages.last ?? 0 { pages.append(reel.position) }
        }
        XCTAssertEqual(pages, [20])
        reel.turn(to: 23.4)
        reel.endTurn()
        XCTAssertEqual(reel.position, 23)
        XCTAssertEqual(reel.dial, 23)
        reel.turn(to: 23.2)
        reel.endTurn()
        XCTAssertEqual(reel.position, 23)
    }

    func test_aThrownWheel_runsAlone_andThePageTurnsAtTheEnd() async throws {
        let reel = Reel(position: 0, range: -100...100)
        reel.run(Coast(from: 0, speed: 60, in: reel.track.days))
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertGreaterThan(reel.dial, 3)
        XCTAssertEqual(reel.position, 0)
        try await Task.sleep(for: .milliseconds(1500))
        XCTAssertEqual(reel.position, 19)
        XCTAssertEqual(reel.dial, 19)
        XCTAssertFalse(reel.isHeld)
    }

    func test_goingSomewhereElse_endsTheRun() async throws {
        let reel = Reel(position: 0, range: -100...100)
        reel.run(Coast(from: 0, speed: 200, in: reel.track.days))
        try await Task.sleep(for: .milliseconds(100))
        reel.move(to: -5)
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(reel.dial, -5)
        XCTAssertFalse(reel.isHeld)
        reel.jump(to: 90, taking: 0.2)
        XCTAssertEqual(reel.position, 90, "the page is there at once")
        XCTAssertLessThan(reel.dial, 50)
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertEqual(reel.dial, 90)
        reel.jump(to: 0, taking: 1)
        try await Task.sleep(for: .milliseconds(100))
        reel.finishRun()
        XCTAssertEqual(reel.position, 0, "the page stays where it was sent")
        XCTAssertEqual(reel.dial, 0)
        XCTAssertFalse(reel.isHeld)
        reel.run(Coast(from: 0, speed: 200, in: reel.track.days))
        try await Task.sleep(for: .milliseconds(100))
        let day = reel.dialDay
        reel.finishRun()
        XCTAssertEqual(reel.position, Double(day), "the page goes to where the wheel is")
    }
}
