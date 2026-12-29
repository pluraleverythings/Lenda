import SwiftUI

@main
struct LendaApp: App {
    @StateObject private var store = Self.makeStore()

    var body: some Scene {
        WindowGroup {
            ContentView().environmentObject(store)
        }
    }

    @MainActor static func makeStore() -> CalendarStore {
        #if DEBUG
        if SampleCalendarSource.isRequested {
            let now = SampleCalendarSource.requestedNow
            return CalendarStore(source: SampleCalendarSource(now: now ?? Date()),
                                 now: { now ?? Date() })
        }
        #endif
        return CalendarStore()
    }
}
