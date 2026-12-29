import SwiftUI

/// The day's events, and for today the words Siri says about it.
struct DaySummarySheet: View {
    let day: DayBucket

    @EnvironmentObject private var store: CalendarStore
    @Environment(\.dismiss) private var dismiss

    private static let titleFmt: DateFormatter = {
        let f = DateFormatter()
        f.setLocalizedDateFormatFromTemplate("EEEEMMMd")
        return f
    }()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if day.date == store.today {
                        // It says how long until the next event.
                        TimelineView(.everyMinute) { _ in
                            if let report = store.report { summary(report) }
                        }
                    }
                    // The summary has already said that today is empty.
                    if day.date != store.today || !day.events.isEmpty { eventsSection }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 24)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .navigationTitle(Self.titleFmt.string(from: day.date))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationBackground(DR.key)
    }

    // MARK: - Summary

    private func summary(_ report: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("summary")
                .font(DR.type(.caption2, .semibold))
                .foregroundStyle(DR.inkSecondary)
            Text(report)
                .font(DR.type(.subheadline))
                .foregroundStyle(DR.ink)
                .fixedSize(horizontal: false, vertical: true)
            // An app can't start Siri. It can only show what to say.
            Label("Hear it from Siri: “Tell me about my day in Lancetta.”", systemImage: "waveform")
                .font(DR.type(.footnote))
                .foregroundStyle(DR.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Events

    @ViewBuilder
    private var eventsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("events")
                .font(DR.type(.caption2, .semibold))
                .foregroundStyle(DR.inkSecondary)

            if day.events.isEmpty {
                Text("No events scheduled.")
                    .font(DR.type(.subheadline))
                    .foregroundStyle(DR.inkSecondary)
            }
            ForEach(day.events) { ev in
                eventRow(ev, subtitle: [ev.spanText, ev.location].compactMap { $0 }.joined(separator: " · "))
            }
        }
    }

    private func eventRow(_ ev: DayEvent, subtitle: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Rectangle().fill(ev.color).frame(width: 3)
            VStack(alignment: .leading, spacing: 0) {
                Text(ev.title).font(DR.type(.subheadline)).foregroundStyle(DR.ink)
                Text(subtitle)
                    .font(DR.type(.caption))
                    .foregroundStyle(DR.inkSecondary)
            }
            Spacer(minLength: 0)
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}
