import SwiftUI

/// Lies over the foot of the page, as high as what is in it, and can be pulled down and away.
struct Panel<Content: View, Footer: View>: View {
    let close: () -> Void
    @ViewBuilder let content: Content
    /// Stays in sight however long the rest is.
    @ViewBuilder let footer: Footer

    @State private var height: CGFloat = 230
    @State private var pull = PullDown()
    @GestureState private var isPulled = false

    var body: some View {
        // Longer than its room only when large type leaves too little above the keyboard.
        VStack(spacing: 0) {
            page
            footer
                .padding(.horizontal, DR.horizontalPadding)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
                // It isn't in the scroll view, whose finger pulls the rest.
                .highPriorityGesture(DragGesture(minimumDistance: 10, coordinateSpace: .global)
                    .updating($isPulled) { _, isPulled, _ in isPulled = true }
                    .onChanged { pull.drag(to: $0.translation.height) }
                    .onEnded { pull.letGo(speed: $0.velocity.height, height: 80) })    // the edge of the screen is close
                // Taken over by the system, it ends without a word.
                .onChange(of: isPulled) { if !$1 { Task { pull.letGo(speed: -.infinity, height: 80) } } }
        }
        .background {
            UnevenRoundedRectangle(topLeadingRadius: 18, topTrailingRadius: 18)
                .fill(DR.key)
                .shadow(color: .black.opacity(0.22), radius: 10, y: -2)
                .ignoresSafeArea()
        }
        .pulled(by: pull)
    }

    private var page: some View {
        ScrollView {
            content
                .padding(.horizontal, DR.horizontalPadding)
                .padding(.vertical, 14)
                .background {
                    GeometryReader { proxy in Color.clear.onChange(of: proxy.size.height, initial: true) { height = $1 } }
                }
                .pulls(pull, close: close)
        }
        .frame(maxHeight: height)
    }
}

/// When it is, by hand.
struct SlotPickers: View {
    @Binding var slot: Slot
    let calendar: Calendar
    /// Its hours before it was made a whole day, in case that is taken back.
    @State private var timed: Slot?

    var body: some View {
        VStack(spacing: 4) {
            Toggle("All day", isOn: Binding(get: { slot.isAllDay }, set: setAllDay))
            DatePicker("Starts", selection: Binding(get: { slot.start }, set: setStart),
                       displayedComponents: slot.isAllDay ? .date : [.date, .hourAndMinute])
            DatePicker("Ends", selection: Binding(get: { shownEnd }, set: setEnd), in: slot.start...,
                       displayedComponents: slot.isAllDay ? .date : [.date, .hourAndMinute])
        }
        .font(DR.type(.subheadline)).foregroundStyle(DR.ink)
        .tint(DR.accentInk)
    }

    /// A whole day ends at the midnight after it, but nobody would call it that.
    private var shownEnd: Date { slot.isAllDay ? max(slot.start, slot.end - 1) : slot.end }

    private func midnight(after date: Date) -> Date {
        calendar.startOfDay(for: calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: date)) ?? date)
    }

    private func setAllDay(_ isAllDay: Bool) {
        if isAllDay {
            timed = slot
            slot = slot.wholeDays(in: calendar)
        } else {
            slot = slot.timed(like: timed, in: calendar)
        }
    }

    /// Moves the whole event.
    private func setStart(_ date: Date) {
        if slot.isAllDay {
            let start = calendar.startOfDay(for: date)
            let days = calendar.dateComponents([.day], from: slot.start, to: slot.end).day ?? 1
            slot = Slot(start: start, end: calendar.date(byAdding: .day, value: max(1, days), to: start) ?? midnight(after: start), isAllDay: true)
        } else {
            slot = Slot(start: date, end: date + slot.end.timeIntervalSince(slot.start))
        }
    }

    private func setEnd(_ date: Date) {
        slot.end = slot.isAllDay ? midnight(after: date) : max(date, slot.start)
    }
}

/// Whether it repeats for ever, or up to a day.
struct LastDayPicker: View {
    @Binding var repeats: Repeats?
    let start: Date
    let calendar: Calendar

    /// Three months on, for a start.
    static func standard(from start: Date, in calendar: Calendar) -> Date {
        calendar.startOfDay(for: calendar.date(byAdding: .month, value: 3, to: start) ?? start)
    }

    var body: some View {
        VStack(spacing: 4) {
            Toggle("Repeats for ever", isOn: Binding { repeats?.until == nil } set: { repeats?.until = $0 ? nil : Self.standard(from: start, in: calendar) })
            if let until = repeats?.until {
                DatePicker("Until", selection: Binding { until } set: { repeats?.until = calendar.startOfDay(for: $0) },
                           in: calendar.startOfDay(for: start)..., displayedComponents: .date)
            }
        }
        .font(DR.type(.subheadline)).foregroundStyle(DR.ink)
        .tint(DR.accentInk)
    }
}

/// What is set for one thing, on a key to change it with.
struct SetKey: View {
    var symbol: String?
    let text: String
    let isOn: Bool

    var body: some View {
        HStack(spacing: 5) {
            if let symbol { Image(systemName: symbol).font(DR.type(.caption2, .semibold)).foregroundStyle(isOn ? DR.accentInk : DR.inkSecondary) }
            Text(text).font(DR.type(.footnote, .medium)).foregroundStyle(DR.ink).lineLimit(1)
        }
        .padding(.horizontal, 10).frame(minHeight: 32)
        .overlay { Capsule().strokeBorder(isOn ? DR.accentInk : DR.unlit) }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }
}

extension Repeats {
    /// "every week until 5 Mar"
    func text(in calendar: Calendar) -> String {
        let often: String
        if days == Self.weekdays, every == 1 {
            often = String(localized: "every weekday")
        } else if !days.isEmpty {
            // In the order of the week here.
            let names = calendar.shortWeekdaySymbols
            let list = days.sorted { ($0 - calendar.firstWeekday + 7) % 7 < ($1 - calendar.firstWeekday + 7) % 7 }.map { names[$0 - 1] }.formatted()
            often = every == 1 ? list : String(localized: "every \(every) weeks, \(list)")
        } else {
            often = switch unit {
            case .day: every == 1 ? String(localized: "every day") : String(localized: "every \(every) days")
            case .week: every == 1 ? String(localized: "every week") : String(localized: "every \(every) weeks")
            case .month: every == 1 ? String(localized: "every month") : String(localized: "every \(every) months")
            case .year: every == 1 ? String(localized: "every year") : String(localized: "every \(every) years")
            }
        }
        guard let until else { return often }
        let day = Date.FormatStyle.dateTime.day().month(.abbreviated)
        // The same day is there every year.
        return String(localized: "\(often) until \(until.formatted(until.timeIntervalSinceNow > 300 * 86_400 ? day.year() : day))")
    }
}

/// Which calendar it is in.
struct CalendarMenu: View {
    let calendars: [EventCalendar]
    @Binding var choice: EventCalendar?
    /// What to know before choosing.
    var notes: [String] = []

    var body: some View {
        Menu {
            ForEach(notes, id: \.self) { Text($0) }
            Picker("Calendar", selection: Binding(get: { choice?.id }, set: { id in choice = calendars.first { $0.id == id } })) {
                ForEach(calendars) { Text(calendars.name(of: $0)).tag(Optional($0.id)) }
            }
        } label: {
            HStack(spacing: 7) {
                Circle().fill(choice?.cgColor.map(Color.init(cgColor:)) ?? .gray).frame(width: 9, height: 9)
                Text(choice?.title ?? String(localized: "No calendar")).lineLimit(1)
                Image(systemName: "chevron.up.chevron.down").font(DR.type(.caption2)).foregroundStyle(DR.inkSecondary)
            }
            .font(DR.type(.subheadline)).foregroundStyle(DR.ink)
            .frame(minHeight: 44).contentShape(Rectangle())
        }
        .accessibilityLabel("Calendar")
        .accessibilityValue(choice?.title ?? String(localized: "No calendar"))
    }
}

/// The one key to press.
struct MainKeyStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(DR.type(.headline, .semibold))
            .foregroundStyle(isEnabled ? DR.onAccentKey : DR.inkSecondary)
            .padding(.horizontal, 22).frame(minHeight: 44)
            .background(isEnabled ? DR.accentKey : DR.rule, in: Capsule())
            .shadow(color: .black.opacity(0.3), radius: 0.5, y: 0.75)
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
    }
}
