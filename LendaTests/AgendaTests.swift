import SwiftUI
import XCTest
@testable import Lenda

/// Hosts the real view in a window, for behaviour that depends on SwiftUI redrawing.
@MainActor
final class AgendaTests: XCTestCase {
    private var clock = TestDate.referenceToday
    private var window: UIWindow!
    private let source = FakeCalendarSource()
    /// Its own, so that the view last used in the simulator makes no difference.
    private let settings = UserDefaults(suiteName: "AgendaTests")!

    private func hostPlanner() async throws -> CalendarStore {
        let store = CalendarStore(source: source, calendar: TestDate.mondayCalendar,
                                  now: { [unowned self] in clock })
        await store.becameActive()
        // Without a scene the window never draws.
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: AgendaView(store: store).defaultAppStorage(settings))
        window.makeKeyAndVisible()
        await settle()
        return store
    }

    override func setUp() async throws { settings.removePersistentDomain(forName: "AgendaTests") }
    override func tearDown() async throws { window = nil }

    private func settle() async { try? await Task.sleep(for: .milliseconds(400)) }

    private func picture() -> Data {
        UIGraphicsImageRenderer(bounds: window.bounds).pngData { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
    }

    private func scroller() throws -> UIScrollView {
        func find(_ view: UIView) -> UIScrollView? {
            if let scroll = view as? UIScrollView, scroll.contentSize.height > 10_000 { return scroll }
            return view.subviews.lazy.compactMap(find).first
        }
        return try XCTUnwrap(find(window))
    }

    /// Days from the start of the launch week, a Monday, which is also "today".
    private func topDay() throws -> Double {
        Double(try scroller().contentOffset.y / DayTrack.step) - 3640
    }

    func test_opensOnToday() async throws {
        _ = try await hostPlanner()
        XCTAssertEqual(try topDay(), 0, accuracy: 0.01)
    }

    func test_scrolling_changesWhichDaysAreDrawnLarge() async throws {
        _ = try await hostPlanner()
        let before = picture()
        try scroller().contentOffset.y += DayTrack.step
        await settle()
        XCTAssertNotEqual(picture(), before)
    }

    /// A swipe through weeks takes the knob along, and nothing else that moves them does.
    func test_pages_tellHowFarTheyWereSwiped() async throws {
        final class Pages: UIScrollView {
            var isSwiped = false
            override var isDecelerating: Bool { isSwiped }
        }
        let pages = Pages(frame: CGRect(x: 0, y: 0, width: 100, height: 200)), probe = PageReader.Probe()
        pages.contentSize.height = 1000
        pages.addSubview(probe)
        window = UIWindow(frame: pages.frame)
        window.addSubview(pages)
        var told: [String] = []
        probe.swiped = { told.append("\($0) \($1)") }
        pages.contentOffset.y = 200
        XCTAssertEqual(told, [], "moved by itself")
        pages.isSwiped = true
        for y in [250, 300, 400.2] { pages.contentOffset.y = y }
        XCTAssertEqual(told, ["1.25 false", "1.5 false", "2.0 true"])
        pages.contentOffset.y = 500
        pages.isSwiped = false
        pages.contentOffset.y = 0
        XCTAssertEqual(told.suffix(2), ["2.5 false", "0.0 true"], "sent elsewhere on its way")
    }

    func test_theKnob_goesAlongWithASwipe_unlessItIsTurned() {
        let reel = Reel(position: 3, range: -70...70)
        reel.follow(swipe: 5.5)
        XCTAssertEqual(reel.dial, 5.5)
        XCTAssertEqual(reel.position, 3, "the page is still where it was")
        reel.move(to: 7)
        XCTAssertEqual(reel.dial, 5.5, "no jump when another week takes over")
        reel.follow(swipe: nil)
        XCTAssertEqual(reel.dial, 7)
        reel.isHeld = true
        reel.follow(swipe: 9)
        XCTAssertEqual(reel.dial, 7)
    }

    func test_thePageIsFeltUpToTheKnob() async throws {
        _ = try await hostPlanner()
        // Where the knob reaches only once it is large. Lower down is the key for the calendars.
        let corner = CGPoint(x: window.bounds.maxX, y: window.bounds.maxY)
        for degrees in stride(from: 30.0, through: 70, by: 10) {
            let angle = degrees * .pi / 180, reach = Knob.outer + 30
            let point = CGPoint(x: corner.x - reach * cos(angle), y: corner.y - reach * sin(angle))
            let hit = try XCTUnwrap(window.hitTest(point, with: nil))
            XCTAssertTrue(hit.isDescendant(of: try scroller()), "\(degrees)°: \(type(of: hit)) is in the way")
        }
    }

    func test_midnight_movesTheTodayLayoutToTheNewDay() async throws {
        let store = try await hostPlanner()
        let monday = picture()
        await settle()
        XCTAssertEqual(picture(), monday, "nothing should change on its own")
        clock = TestDate.date(day: 11, hour: 0, minute: 1)
        store.dayChanged()
        await settle()
        XCTAssertNotEqual(picture(), monday)
    }

    func test_newDay_isFollowedOnlyWhenTodayIsOnTop() async throws {
        let store = try await hostPlanner()
        clock = TestDate.date(day: 17, hour: 8)
        store.dayChanged()
        await settle()
        XCTAssertEqual(try topDay(), 7, accuracy: 0.01)

        try scroller().contentOffset.y += DayTrack.step * 3
        clock = TestDate.date(day: 18, hour: 8)
        store.dayChanged()
        await settle()
        XCTAssertEqual(try topDay(), 10, accuracy: 0.01)
    }

    func test_newWeek_isFollowedFromAnyDayOfThisWeek() async throws {
        let store = try await hostPlanner()
        try scroller().contentOffset.y += DayTrack.step * 4
        await settle()
        settings.set(true, forKey: "showsWeek")
        await settle()
        clock = TestDate.date(day: 11, hour: 8)
        store.dayChanged()
        await settle()
        settings.set(false, forKey: "showsWeek")
        await settle()
        XCTAssertEqual(try topDay(), 4, accuracy: 0.01, "still the same week")

        settings.set(true, forKey: "showsWeek")
        await settle()
        clock = TestDate.date(day: 17, hour: 8)
        store.dayChanged()
        await settle()
        settings.set(false, forKey: "showsWeek")
        await settle()
        XCTAssertEqual(try topDay(), 7, accuracy: 0.01)
    }

    func test_calendarChange_redraws() async throws {
        _ = try await hostPlanner()
        let before = picture()
        source.events = [.make(start: TestDate.date(day: 12, hour: 9), end: TestDate.date(day: 12, hour: 10))]
        source.onChange?()
        await settle()
        XCTAssertNotEqual(picture(), before)
    }
}
