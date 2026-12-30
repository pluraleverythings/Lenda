import SwiftUI

/// What still waits for an answer, soonest first. Only the system's screen can give one, so a tap
/// opens that.
struct InvitationsSheet: View {
    @ObservedObject var store: CalendarStore

    @Environment(\.dismiss) private var dismiss
    @State private var opened: DayEvent?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("Invitations").font(DR.type(.title3, .bold)).foregroundStyle(DR.ink)
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    Button("Done") { dismiss() }
                        .font(DR.type(.body, .medium)).foregroundStyle(DR.accentInk)
                        .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
                }
                .padding(.bottom, 8)
                if store.invitations.isEmpty {
                    Text("All answered.").font(DR.type(.subheadline)).foregroundStyle(DR.inkSecondary)
                }
                ForEach(store.invitations) { event in
                    Button { opened = event } label: { line(event) }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel([event.title, event.spanWithDay, event.invitation, event.location, event.calendarName].compactMap { $0 }.joined(separator: ", "))
                        .accessibilityHint("Opens it to answer")
                        .accessibilityAddTraits(.isButton)
                }
            }
            .padding(.horizontal, DR.horizontalPadding)
            .padding(.vertical, 12)
        }
        .buttonStyle(.plain)
        .presentationDetents([.medium, .large])
        .presentationBackground(DR.surface)
        .sheet(item: $opened) { event in EventSheet(store: store, event: event) { opened = nil } }
    }

    private func line(_ event: DayEvent) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(event.title).font(DR.type(.subheadline, .medium)).foregroundStyle(DR.ink)
                Text(event.spanWithDay).font(DR.type(.footnote)).foregroundStyle(DR.ink)
                Text([event.invitation, event.location].compactMap { $0 }.joined(separator: " · "))
                    .font(DR.type(.caption)).foregroundStyle(DR.inkSecondary).lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "chevron.right").imageScale(.small).foregroundStyle(DR.accentInk)
        }
        .multilineTextAlignment(.leading)
        .padding(.leading, 12)
        .overlay(alignment: .leading) { event.color.frame(width: 4) }
        .padding(.vertical, 10)
        .overlay(alignment: .top) { DR.rule.frame(height: DR.hairline) }
        .contentShape(Rectangle())
    }
}

private extension DayEvent {
    /// With its date, which a list doesn't have around it.
    var spanWithDay: String {
        let time = spanText
        return time == timeText() ? "\(start.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))), \(time)" : time
    }
}
