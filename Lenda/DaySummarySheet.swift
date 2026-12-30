import SwiftUI

/// Today in the words Siri says about it.
struct DaySummarySheet: View {
    @EnvironmentObject private var store: CalendarStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                // It says how long until the next event.
                TimelineView(.everyMinute) { _ in
                    if let report = store.report { summary(report) }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 24)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .navigationTitle(store.today.formatted(.dateTime.weekday(.wide).day().month(.abbreviated)))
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

    private func summary(_ report: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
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
}
