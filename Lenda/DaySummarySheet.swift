import SwiftUI

/// A sheet showing the day's events and an on-demand AI-generated summary.
struct DaySummarySheet: View {
    let day: DayBucket

    @State private var summary: String?
    @State private var loading = false
    @State private var errorMessage: String?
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
                    summarySection
                    eventsSection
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

    @ViewBuilder
    private var summarySection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "sparkles")
                    .font(DR.type(.caption))
                    .foregroundStyle(DR.accent)
                Text("summary")
                    .font(DR.type(.caption2, .semibold))
                    .foregroundStyle(DR.inkSecondary)
            }

            if let summary {
                Text(summary)
                    .font(DR.type(.subheadline))
                    .foregroundStyle(DR.ink)
                    .fixedSize(horizontal: false, vertical: true)
            } else if let errorMessage {
                Text(errorMessage)
                    .font(DR.type(.footnote))
                    .foregroundStyle(DR.error)
                    .fixedSize(horizontal: false, vertical: true)
            } else if loading {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Generating…")
                        .font(DR.type(.footnote))
                        .foregroundStyle(DR.inkSecondary)
                }
            } else {
                Button {
                    Task { await generate() }
                } label: {
                    Text("Generate summary")
                        .font(DR.type(.subheadline, .semibold))
                        .foregroundStyle(DR.onAccentKey)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(Capsule().fill(DR.accentKey))
                }
                .buttonStyle(.plain)
            }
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

    // MARK: - Generation

    private func generate() async {
        loading = true
        errorMessage = nil
        defer { loading = false }
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            do {
                let service = AppleFoundationSummaryService()
                summary = try await service.summarize(day: day)
            } catch {
                errorMessage = error.localizedDescription
            }
        } else {
            errorMessage = "Day summaries require iOS 26 or later."
        }
        #else
        errorMessage = "Day summaries require Xcode 26 with the FoundationModels SDK."
        #endif
    }
}
