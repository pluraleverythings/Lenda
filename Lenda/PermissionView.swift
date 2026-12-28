import SwiftUI

/// Before there is access to the calendars: the app as it is, with an empty day and the hand at
/// now, and the one thing to press. Once refused iOS doesn't ask again, so then the way on is
/// Settings; the store checks when the app comes back to the front.
struct PermissionView: View {
    @EnvironmentObject private var store: CalendarStore
    @Environment(\.openURL) private var openURL
    @Environment(\.dynamicTypeSize) private var typeSize

    private var isRefused: Bool { store.access == .denied }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                // Large lettering needs the room to be read and pressed first.
                if typeSize.isAccessibilitySize { request; day } else { day; request }
            }
            .padding(.vertical, 24)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    private var day: some View {
        let start = store.today
        let end = store.calendar.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86_400)
        return FeaturedDay(day: DayBucket(interval: DateInterval(start: start, end: end), sources: []), today: start, clock: store.now,
                           calendar: store.calendar, prominence: 1, lead: 1, room: 0, knowledge: .none, freeUntil: nil,
                           outline: nil, minHeight: 320) {}
            .allowsHitTesting(false)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(start.formatted(date: .complete, time: .omitted))
            .accessibilityAddTraits(.isHeader)
    }

    private var request: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Your day, drawn to scale.").font(DR.type(.title)).foregroundStyle(DR.ink)
            Text(isRefused ? "Lancetta needs your calendars to write out your days. In Settings, open Calendars and choose Full Access."
                 : "Lancetta reads the calendars on this iPhone, saves what you add to them, and sends nothing to anyone.")
                .font(DR.type(.subheadline)).foregroundStyle(DR.inkSecondary)
            Button {
                if isRefused {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                } else {
                    Task { await store.connect() }
                }
            } label: {
                Text(isRefused ? "Open Settings" : "Continue")
                    .font(DR.type(.body, .medium)).foregroundStyle(DR.onAccentKey)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background { RoundedRectangle(cornerRadius: 4).fill(DR.accentKey) }
            }
            .buttonStyle(KeyStyle())
            if let error = store.lastError {
                Text(error).font(DR.type(.footnote)).foregroundStyle(DR.error)
            }
        }
        .padding(.horizontal, DR.horizontalPadding)
    }
}
