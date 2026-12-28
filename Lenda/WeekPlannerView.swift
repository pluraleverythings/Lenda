import SwiftUI

/// The whole app: one line of header, then one week per page.
struct WeekPlannerView: View {
    @ObservedObject var store: CalendarStore
    @State private var week: Int?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var pickingDate = false
    @State private var pickedDate = Date()

    init(store: CalendarStore) {
        self.store = store
        _week = State(initialValue: store.weekIndex(for: store.today))
    }

    private var currentWeek: Int { store.weekIndex(for: store.today) }
    private var shownWeek: Int { week ?? currentWeek }

    var body: some View {
        VStack(spacing: 0) {
            header
            WeekDial(store: store, shownWeek: shownWeek) { target in
                withAnimation(abs(target - shownWeek) == 1 && !reduceMotion ? .easeOut(duration: 0.2) : nil) { week = target }
            }
            pages
        }
        .onChange(of: store.today) { old, _ in
            // Someone looking at "this week" when it rolls over still wants this week.
            if shownWeek == store.weekIndex(for: old) { week = currentWeek }
        }
    }

    private var pages: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 0) {
                ForEach(store.weekIndices, id: \.self) { index in
                    WeekPage(days: store.days(inWeek: index), today: store.today, clock: store.now, calendar: store.calendar)
                        // Horizontal only: the vertical container includes the bottom safe
                        // area, which would push the top of the page under the header.
                        .containerRelativeFrame(.horizontal)
                        .frame(maxHeight: .infinity)
                        // The next page is built early; VoiceOver shouldn't stray onto it.
                        .accessibilityHidden(index != shownWeek)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $week)
        .scrollIndicators(.hidden)
    }

    // MARK: - Header

    private var header: some View {
        HStack {
            Button {
                pickedDate = shownWeek == currentWeek ? store.today : store.weekStart(at: shownWeek)
                pickingDate = true
            } label: {
                HStack(spacing: 6) {
                    Text(rangeText(.interval.day().month(.abbreviated).year()))
                        .font(DR.type(.headline)).foregroundStyle(DR.ink)
                    Image(systemName: "chevron.down")
                        .font(DR.type(.caption2, .semibold))
                        .foregroundStyle(DR.inkSecondary)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .accessibilityLabel(rangeText(.interval.day().month(.wide).year()))
            .accessibilityHint("Choose a date to jump to")
            .popover(isPresented: $pickingDate) { datePicker }

            Spacer()

            Button { show(store.today) } label: {
                HStack(spacing: 7) {
                    // Large type needs the width for the dates; the key keeps its spoken label.
                    if !typeSize.isAccessibilitySize {
                        Text("today").font(DR.type(.footnote)).foregroundStyle(DR.inkSecondary)
                    }
                    todayKey
                }
                .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
                .contentShape(Rectangle())
            }
            .buttonStyle(KeyStyle())
            .disabled(shownWeek == currentWeek)
            .accessibilityLabel("Today")
            .accessibilityValue(shownWeek == currentWeek ? "Showing this week" : "")
        }
        .buttonStyle(.plain)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .dynamicTypeSize(...DR.largestLabel)
        .padding(.horizontal, DR.horizontalPadding)
    }

    /// A round key: raised orange when it has somewhere to take you, and at rest with its
    /// lamp lit while this week is on show.
    private var todayKey: some View {
        let isHere = shownWeek == currentWeek
        return Circle()
            .fill(isHere ? DR.key : DR.accent)
            .overlay { if isHere { Circle().fill(DR.accent).frame(width: 6, height: 6) } }
            .frame(width: 24, height: 24)
            .shadow(color: .black.opacity(0.3), radius: 0.5, y: 0.75)
    }

    private func rangeText(_ style: Date.IntervalFormatStyle) -> String {
        let first = store.weekStart(at: shownWeek)
        let last = store.calendar.date(byAdding: .day, value: 6, to: first) ?? first
        return (first..<last).formatted(style)
    }

    /// Stays open while the week behind it follows, because the month and year wheels
    /// change the date too and shouldn't close it halfway.
    private var datePicker: some View {
        let last = store.weekStart(at: store.weekIndices.upperBound)
        return DatePicker("Jump to date", selection: $pickedDate,
                          in: store.weekStart(at: store.weekIndices.lowerBound)...last,
                          displayedComponents: .date)
            .datePickerStyle(.graphical)
            .labelsHidden()
            .onChange(of: pickedDate) { _, date in show(date) }
            .frame(width: 320)
            .padding(12)
            .presentationCompactAdaptation(.popover)
            .presentationBackground(DR.key)
    }

    private func show(_ date: Date) {
        let target = store.weekIndex(for: date)
        // Sliding past hundreds of weeks is slow and shows nothing useful.
        withAnimation(abs(target - shownWeek) <= 4 && !reduceMotion ? .easeInOut(duration: 0.25) : nil) {
            week = target
        }
    }
}

/// Gives a little when pressed. Unlike `.plain` it doesn't fade when disabled, which would
/// put out the lamp just when it should be lit.
private struct KeyStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed ? 0.96 : 1)
    }
}
