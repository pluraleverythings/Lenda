import SwiftUI

/// Shown once access has been refused. iOS won't prompt a second time, so the only way
/// forward is Settings; the store checks again when the app comes back to the front.
struct PermissionView: View {
    @EnvironmentObject private var store: CalendarStore
    @Environment(\.openURL) private var openURL

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Calendar access")
                    .font(DR.type(.title3, .medium))
                    .foregroundStyle(DR.ink)

                Text("Lancetta needs your calendars to write out your days and to save what you add. It sends them to no one.")
                    .font(DR.type(.subheadline))
                    .foregroundStyle(DR.inkSecondary)

                Button {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                } label: {
                    Text("Open Settings")
                        .font(DR.type(.subheadline, .semibold))
                        .foregroundStyle(DR.onAccentKey)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .background(DR.accentKey)
                }
                .buttonStyle(.plain)

                Text("In Settings, find Lancetta, open Calendars and choose Full Access.")
                    .font(DR.type(.caption))
                    .foregroundStyle(DR.inkSecondary)

                if let error = store.lastError {
                    Text(error).font(DR.type(.footnote)).foregroundStyle(DR.error)
                }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .padding(.horizontal, DR.horizontalPadding)
            .padding(.vertical, 24)
        }
    }
}
