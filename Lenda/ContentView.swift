import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var store: CalendarStore
    @Environment(\.scenePhase) private var scenePhase

    private let dayChanged = NotificationCenter.default
        .publisher(for: .NSCalendarDayChanged)
        .receive(on: RunLoop.main)

    var body: some View {
        Group {
            switch store.access {
            case .unknown: ProgressView().controlSize(.large)
            case .denied: PermissionView()
            case .granted: WeekPlannerView(store: store)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(DR.surface.ignoresSafeArea())
        .tint(DR.accent)
        .onChange(of: scenePhase, initial: true) { _, phase in
            guard phase == .active else { return }
            Task { await store.becameActive() }
        }
        .onReceive(dayChanged) { _ in store.dayChanged() }
    }
}
