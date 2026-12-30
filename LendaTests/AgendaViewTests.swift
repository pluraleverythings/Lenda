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
        for showsWeek in [false, true] {
            settings.set(showsWeek, forKey: "showsWeek")
            try await Task.sleep(for: .seconds(1))
            source.blockingCount = 0
            source.onChange?()
            try await Task.sleep(for: .milliseconds(500))
            XCTAssertGreaterThan(source.blockingCount, 0)
            XCTAssertLessThanOrEqual(source.blockingCount, 3, showsWeek ? "week" : "day")
            source.blockingCount = 0
            store.toggle(source.calendars[0])
            try await Task.sleep(for: .milliseconds(500))
            XCTAssertEqual(source.blockingCount, 0, "what is shown changes, not what there is")
        }
    }
}
