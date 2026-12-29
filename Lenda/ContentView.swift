import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var store: CalendarStore
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(Palette.key) private var palette = Palette.paper
    @AppStorage(Appearance.key) private var appearance = Appearance.system

    /// Midnight, or a new time zone.
    private let dayChanged = NotificationCenter.default
        .publisher(for: UIApplication.significantTimeChangeNotification)
        .receive(on: RunLoop.main)

    var body: some View {
        Group {
            switch store.access {
            case .unknown: Color.clear    // for a moment
            case .unasked, .denied: PermissionView()
            case .granted: AgendaView(store: store)
            }
        }
        .transition(.opacity)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: store.access == .unasked || store.access == .denied)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(DR.surface.ignoresSafeArea())
        .tint(DR.accentInk)
        .environment(\.palette, palette)
        .onChange(of: palette, initial: true) { UIApplication.shared.wear(palette, appearance) }
        .onChange(of: appearance) { UIApplication.shared.wear(palette, appearance) }
        .onChange(of: scenePhase, initial: true) { old, phase in
            // On the way in it isn't active yet either.
            if old == .active, phase != .active { store.lookedAway() }
            guard phase == .active else { return }
            Task { await store.becameActive() }
        }
        .onReceive(dayChanged) { _ in store.dayChanged() }
    }
}
