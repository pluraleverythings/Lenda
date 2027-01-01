import SwiftUI
import XCTest
@testable import Lenda

@MainActor
final class AgendaViewTests: XCTestCase {
    /// The whole range is twenty years. Reading that takes seconds on a phone.
    func test_aChange_readsOnlyTheWeeksInReach() async throws {
        let settings = UserDefaults(suiteName: "AgendaViewTests")!
        settings.removePersistentDomain(forName: "AgendaViewTests")
        let source = FakeCalendarSource()
        let store = CalendarStore(source: source, calendar: TestDate.mondayCalendar, now: { TestDate.referenceToday }, settings: settings)
        await store.becameActive()
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: AgendaView(store: store).defaultAppStorage(settings))
        window.makeKeyAndVisible()
        for page in AgendaPage.allCases + [.day, .week] {    // also with the month behind them
            settings.set(page.rawValue, forKey: "page")
            try await Task.sleep(for: .seconds(1))
            source.blockingCount = 0
            source.onChange?()
            try await Task.sleep(for: .milliseconds(500))
            XCTAssertGreaterThan(source.blockingCount, 0)
            XCTAssertLessThanOrEqual(source.blockingCount, 3, page.rawValue)
            source.blockingCount = 0
            store.toggle(source.calendars[0])
            try await Task.sleep(for: .milliseconds(500))
            XCTAssertEqual(source.blockingCount, 0, "what is shown changes, not what there is")
        }
    }

    /// The month moved towards the day, and the day didn't come.
    func test_aDayOpensEveryTime() async throws {
        let store = CalendarStore(source: FakeCalendarSource(), calendar: TestDate.mondayCalendar, now: { TestDate.referenceToday }, settings: UserDefaults(suiteName: "AgendaViewTests")!)
        await store.becameActive()
        let start = TestDate.date(hour: 10)
        store.outline = Outline(start: start, end: start + 3600, color: .red)
        let reel = Reel(position: Double(store.dayIndex(for: store.today)), range: store.dayIndices)
        func month(isOpen: Bool) -> some View {
            MonthReel(store: store, reel: reel, month: 0, isOpen: isOpen, nudged: false, turn: { _ in }, swiped: { _, _ in }, open: { _ in }, close: {}, leave: {}, stray: {})
                .equatable().environmentObject(store)
        }
        let host = UIHostingController(rootView: month(isOpen: false))
        let window = UIWindow(windowScene: try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene))
        window.rootViewController = host
        window.makeKeyAndVisible()
        for _ in 0..<3 {
            host.rootView = month(isOpen: false)
            try await Task.sleep(for: .milliseconds(700))
            store.places[.month] = nil
            host.rootView = month(isOpen: true)
            try await Task.sleep(for: .milliseconds(700))
            // What is being written is sketched on the day's own dial, which is narrower than a day in the month.
            XCTAssertLessThan(try XCTUnwrap(store.places[.month]?.width), 40)
            // And again while the last one is still on its way back.
            host.rootView = month(isOpen: false)
            try await Task.sleep(for: .milliseconds(100))
            host.rootView = month(isOpen: true)
            try await Task.sleep(for: .milliseconds(700))
            store.places[.month] = nil
            store.outline = Outline(start: start + 7200, end: start + 10_800, color: .red)
            try await Task.sleep(for: .milliseconds(200))
            XCTAssertNotNil(store.places[.month], "it went away with the last one")
            store.outline = Outline(start: start, end: start + 3600, color: .red)
        }
    }
}
