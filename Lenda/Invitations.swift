import SwiftUI

/// What still waits for an answer, soonest first, with the keys to give one. A tap opens it. What was
/// answered stays until the list is closed, to see what was said and to change it.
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
                // Lazily, because each has a screen of its own.
                LazyVStack(spacing: 0) {
                    ForEach(listed) { event in
                        Invitation(store: store, event: event, isOpen: isOpen(event)) { opened = event }
                    }
                }
                if store.invitations.isEmpty {
                    Text("Nothing left to answer.").font(DR.type(.subheadline)).foregroundStyle(DR.inkSecondary).padding(.vertical, 10)
                }
            }
            .padding(.horizontal, DR.horizontalPadding)
            .padding(.vertical, 12)
        }
        .buttonStyle(.plain)
        .presentationDetents([.medium, .large])
        .presentationBackground(DR.surface)
        .onAppear { store.forgetAnswers() }
        .sensoryFeedback(.success, trigger: store.answered.count) { $1 > $0 }
        .sheet(item: $opened) { event in EventSheet(store: store, event: event) { opened = nil } }
    }

    private func isOpen(_ event: DayEvent) -> Bool { store.invitations.contains { $0.id == event.id } }

    /// Always in the same order, or a second tap would answer another.
    private var listed: [DayEvent] {
        var ids = Set<String>()
        return (store.invitations + store.answered).filter { ids.insert($0.id).inserted }.sorted { ($0.start, $0.id) < ($1.start, $1.id) }
    }
}

private struct Invitation: View {
    let store: CalendarStore
    let event: DayEvent
    /// Not answered yet.
    let isOpen: Bool
    let open: () -> Void

    var body: some View {
        let status = isOpen ? event.invitation : String(localized: "Answered")
        VStack(spacing: 0) {
            Button(action: open) { line(status) }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel([event.title, event.spanWithDay, status, event.location, event.calendarName].compactMap { $0 }.joined(separator: ", "))
                .accessibilityHint(isOpen ? "Opens it to answer" : "Opens it")
                .accessibilityAddTraits(.isButton)
            // New ones after every answer, to show what was said.
            Replies(store: store, event: event).id(store.answered.count { $0.id == event.id })
        }
        .padding(.leading, 12)
        .overlay(alignment: .leading) { event.color.frame(width: 4) }
        .padding(.vertical, 10)
        .overlay(alignment: .top) { DR.rule.frame(height: DR.hairline) }
    }

    private func line(_ status: String?) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(event.title).font(DR.type(.subheadline, .medium)).foregroundStyle(DR.ink)
                Text(event.spanWithDay).font(DR.type(.footnote)).foregroundStyle(DR.ink)
                Text([status, event.location].compactMap { $0 }.joined(separator: " · "))
                    .font(DR.type(.caption)).foregroundStyle(DR.inkSecondary).lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "chevron.right").imageScale(.small).foregroundStyle(DR.accentInk)
        }
        .multilineTextAlignment(.leading)
        .contentShape(Rectangle())
    }
}

private struct Replies: View {
    let store: CalendarStore
    let event: DayEvent

    @State private var screen: EventScreen?

    var body: some View {
        Group { if let screen { ReplyKeys(screen: screen, title: event.title) } else { Color.clear.frame(height: 0) } }
            .onAppear { if screen == nil { screen = store.screen(for: event) {} as? EventScreen } }
    }
}

private extension DayEvent {
    /// With its date, which a list doesn't have around it.
    var spanWithDay: String {
        let time = spanText
        return time == timeText() ? "\(start.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))), \(time)" : time
    }
}
