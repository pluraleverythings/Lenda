import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var store: CalendarStore
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(Palette.key) private var palette = Palette.paper

    /// Midnight, or a new time zone.
    private let dayChanged = NotificationCenter.default
        .publisher(for: UIApplication.significantTimeChangeNotification)
        .receive(on: RunLoop.main)

    var body: some View {
        Group {
            switch store.access {
            case .unknown: ProgressView().controlSize(.large)
            case .denied: PermissionView()
            case .granted: AgendaView(store: store)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(DR.surface.ignoresSafeArea())
        .tint(DR.accentInk)
        .onChange(of: palette, initial: true) { palette.apply() }
        .onChange(of: scenePhase, initial: true) { _, phase in
            guard phase == .active else { return }
            Task { await store.becameActive() }
        }
        .onReceive(dayChanged) { _ in store.dayChanged() }
    }
}
