import SwiftUI
import XCTest
@testable import Lenda

/// Hosts the real view in a window, for behaviour that depends on SwiftUI redrawing.
@MainActor
final class WeekPlannerTests: XCTestCase {
    private var clock = TestDate.referenceToday
    private var window: UIWindow!
    private let source = FakeCalendarSource()

    private func hostPlanner() async throws -> CalendarStore {
        let store = CalendarStore(source: source, calendar: TestDate.mondayCalendar,
                                  now: { [unowned self] in clock })
        await store.becameActive()
        // Without a scene the window never draws.
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: WeekPlannerView(store: store))
        window.makeKeyAndVisible()
        await settle()
        return store
    }

    override func tearDown() async throws { window = nil }

    private func settle() async { try? await Task.sleep(for: .milliseconds(400)) }

    private func picture() -> Data {
        UIGraphicsImageRenderer(bounds: window.bounds).pngData { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
    }

    private func pager() throws -> UIScrollView {
        func find(_ view: UIView) -> UIScrollView? {
            if let scroll = view as? UIScrollView, scroll.contentSize.width > 10_000 { return scroll }
            return view.subviews.lazy.compactMap(find).first
        }
        return try XCTUnwrap(find(window))
    }

    private func page() throws -> Int {
        let pager = try pager()
        return Int((pager.contentOffset.x / pager.bounds.width).rounded()) - 520
    }

    func test_opensOnThisWeek() async throws {
        _ = try await hostPlanner()
        XCTAssertEqual(try page(), 0)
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

    func test_newWeek_isFollowedWhenShowingThisWeek() async throws {
        let store = try await hostPlanner()
        clock = TestDate.date(day: 17, hour: 8)
        store.dayChanged()
        await settle()
        XCTAssertEqual(try page(), 1)
    }

    func test_calendarChange_redrawsTheWeek() async throws {
        _ = try await hostPlanner()
        let before = picture()
        source.events = [.make(start: TestDate.date(day: 12, hour: 9), end: TestDate.date(day: 12, hour: 10))]
        source.onChange?()
        await settle()
        XCTAssertNotEqual(picture(), before)
    }

    /// The promise the layout is built around: 46 entries on one iPhone 17 Pro screen.
    func test_veryBusyWeek_fitsWithoutScrolling() async throws {
        let now = TestDate.date(day: 12, hour: 10)
        let store = CalendarStore(source: SampleCalendarSource(now: now, offset: 1),
                                  calendar: .current, now: { now })
        await store.becameActive()
        let days = store.days(inWeek: 0)
        XCTAssertEqual(days.flatMap(\.events).count, 46)

        let host = UIHostingController(rootView: WeekPage(days: days, today: store.today,
                                                          clock: { now }, calendar: .current))
        host.safeAreaRegions = []
        // 874pt less the status bar, header, dial and home indicator.
        host.view.frame = CGRect(x: 0, y: 0, width: 402, height: 704)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        window = UIWindow(windowScene: scene)
        window.addSubview(host.view)
        window.isHidden = false
        await settle()
        func scrolls(_ view: UIView) -> Bool { view is UIScrollView || view.subviews.contains(where: scrolls) }
        XCTAssertFalse(scrolls(host.view))
    }
}
