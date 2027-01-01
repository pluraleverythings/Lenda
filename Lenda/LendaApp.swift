import SwiftUI

@main
struct LendaApp: App {
    @StateObject private var store = Self.makeStore(with: Self.makeGalendar())

    var body: some Scene {
        WindowGroup {
            ContentView().environmentObject(store)
        }
    }

    @MainActor static func makeStore(with galendar: Galendar? = nil) -> CalendarStore {
        #if DEBUG
        if SampleCalendarSource.isRequested {
            let now = SampleCalendarSource.requestedNow
            return CalendarStore(source: SampleCalendarSource(now: now ?? Date()),
                                 now: { now ?? Date() }, galendar: galendar)
        }
        #endif
        return CalendarStore(galendar: galendar)
    }

    /// Not in the App Store build. A build for one's own phone asks for it with the condition GALENDAR.
    @MainActor private static func makeGalendar() -> Galendar? {
        #if DEBUG
        if SampleCalendarSource.isRequested {
            let now = SampleCalendarSource.requestedNow ?? Date()
            return Galendar(url: SampleCalendarSource.periods(before: now), now: { now })
        }
        #endif
        #if DEBUG || GALENDAR
        return Galendar()
        #else
        return nil
        #endif
    }
}
