import SwiftUI

/// The whole app: one line of header, then the year dial beside the days, from the one in
/// focus down.
struct AgendaView: View {
    @ObservedObject var store: CalendarStore
    @StateObject private var reel: Reel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var pickingDate = false
    @State private var pickedDate = Date()

    init(store: CalendarStore) {
        self.store = store
        _reel = StateObject(wrappedValue: Reel(position: Double(store.dayIndex(for: store.today)),
                                               range: store.dayIndices))
    }

    private var todayIndex: Int { store.dayIndex(for: store.today) }
    private var isOnToday: Bool { abs(reel.position - Double(todayIndex)) < 0.1 }

    var body: some View {
        VStack(spacing: 0) {
            header
            HStack(spacing: 0) {
                YearDial(store: store, reel: reel)
                    .zIndex(1)    // its lens lies over the days
                DayScroller(reel: reel) { DayReel(store: store, reel: reel) }
            }
            .ignoresSafeArea(edges: .bottom)
        }
        // The index, not the date: a new time zone gives the same day another midnight.
        .onChange(of: todayIndex) { old, new in
            // Someone looking at today when it rolls over still wants today.
            if reel.topDay == old { reel.move(to: Double(new)) }
        }
        // A firm click per day under the lens, where each one is a choice.
        .sensoryFeedback(trigger: reel.topDay) { _, _ in
            reel.isZoomed ? .impact(flexibility: .rigid, intensity: 0.8) : .selection
        }
        .sensoryFeedback(.impact(weight: .medium), trigger: reel.isZoomed) { _, isZoomed in isZoomed }
    }

    // MARK: - Header

    private var header: some View {
        HStack {
            Button {
                pickedDate = store.date(at: reel.topDay)
                pickingDate = true
            } label: {
                HStack(spacing: 6) {
                    Text(store.date(at: reel.topDay).formatted(.dateTime.month(.wide).year()))
                        .font(DR.type(.headline)).foregroundStyle(DR.ink)
                    Image(systemName: "chevron.down")
                        .font(DR.type(.caption2, .semibold))
                        .foregroundStyle(DR.inkSecondary)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .accessibilityHint("Choose a date to jump to")
            .popover(isPresented: $pickingDate) { datePicker }

            Spacer()

            Button { show(store.today) } label: {
                HStack(spacing: 7) {
                    // Large type needs the width for the month; the key keeps its spoken label.
                    if !typeSize.isAccessibilitySize {
                        Text("today").font(DR.type(.footnote)).foregroundStyle(DR.inkSecondary)
                    }
                    todayKey
                }
                .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
                .contentShape(Rectangle())
            }
            .buttonStyle(KeyStyle())
            .disabled(isOnToday)
            .accessibilityLabel("Today")
            .accessibilityValue(isOnToday ? "Showing today" : "")
        }
        .buttonStyle(.plain)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .dynamicTypeSize(...DR.largestLabel)
        .padding(.horizontal, DR.horizontalPadding)
    }

    /// A round key: raised orange when it has somewhere to take you, and at rest with its
    /// lamp lit while today is on top.
    private var todayKey: some View {
        Circle()
            .fill(isOnToday ? DR.key : DR.accent)
            .overlay { if isOnToday { Circle().fill(DR.accent).frame(width: 6, height: 6) } }
            .frame(width: 24, height: 24)
            .shadow(color: .black.opacity(0.3), radius: 0.5, y: 0.75)
    }

    /// Stays open while the days behind it follow, because the month and year wheels
    /// change the date too and shouldn't close it halfway.
    private var datePicker: some View {
        DatePicker("Jump to date", selection: $pickedDate,
                   in: store.date(at: store.dayIndices.lowerBound)...store.date(at: store.dayIndices.upperBound),
                   displayedComponents: .date)
            .datePickerStyle(.graphical)
            .labelsHidden()
            .tint(DR.accentInk)
            .onChange(of: pickedDate) { _, date in show(date) }
            .frame(width: 320)
            .padding(12)
            .presentationCompactAdaptation(.popover)
            .presentationBackground(DR.key)
    }

    private func show(_ date: Date) {
        let target = store.dayIndex(for: date)
        // Rolling past hundreds of days is slow and shows nothing useful.
        reel.move(to: Double(target), animated: abs(target - reel.topDay) <= 14 && !reduceMotion)
    }
}

/// Gives a little when pressed. Unlike `.plain` it doesn't fade when disabled, which would
/// put out the lamp just when it should be lit.
private struct KeyStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed ? 0.96 : 1)
    }
}
