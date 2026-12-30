import SwiftUI

/// When to be told about an event, in minutes before it starts. A whole day starts at midnight,
/// so nine that morning is 540 minutes after: -540.
enum Alert {
    static func usual(isAllDay: Bool) -> [Int] {
        isAllDay ? [-540, 900, 2340, 9540] : [0, 5, 10, 15, 30, 60, 120, 1440, 2880, 10_080]
    }

    /// Said as a length: days before a whole day mean nine in the morning, and not midnight.
    static func said(_ minutes: Int, isAllDay: Bool) -> Int {
        isAllDay && minutes % 1440 == 0 ? minutes - 540 : minutes
    }

    /// "10 minutes before", or "1 day before at 09:00".
    static func text(_ minutes: Int, isAllDay: Bool, calendar: Calendar) -> String {
        guard isAllDay else {
            return minutes == 0 ? String(localized: "when it starts") : String(localized: "\(length(minutes, calendar)) before")
        }
        let days = Int((Double(minutes) / 1440).rounded(.up)), clock = days * 1440 - minutes
        // Any day without a clock change will do.
        let time = calendar.date(from: DateComponents(year: 2026, month: 1, day: 1, hour: clock / 60, minute: clock % 60))?
            .formatted(.clockTime) ?? ""
        return days == 0 ? String(localized: "on the day at \(time)") : String(localized: "\(length(days * 1440, calendar)) before at \(time)")
    }

    private static func length(_ minutes: Int, _ calendar: Calendar) -> String {
        let formatter = DateComponentsFormatter()
        formatter.unitsStyle = .full
        formatter.allowedUnits = minutes % 10_080 == 0 ? .weekOfMonth : [.day, .hour, .minute]
        return formatter.string(from: Double(minutes) * 60) ?? ""
    }
}

/// None, one or two alerts.
struct AlertMenu: View {
    let alerts: [Int]
    let isAllDay: Bool
    let calendar: Calendar
    let choose: ([Int]) -> Void

    private var text: String {
        alerts.isEmpty ? String(localized: "no alert") : alerts.map(text(for:)).formatted()
    }

    var body: some View {
        Menu {
            picker("Alert", at: 0)
            // Like the system's own: another one, once there is a first.
            if !alerts.isEmpty { Menu("Second alert") { picker("Second alert", at: 1) } }
        } label: {
            SetKey(symbol: alerts.isEmpty ? "bell" : "bell.fill", text: text, isOn: !alerts.isEmpty)
        }
        .accessibilityLabel("Alert: \(text)")
    }

    private func picker(_ title: LocalizedStringKey, at index: Int) -> some View {
        let now = alerts.indices.contains(index) ? alerts[index] : nil
        let others = alerts.enumerated().filter { $0.offset != index }.map(\.element)
        let choices = Set(Alert.usual(isAllDay: isAllDay) + (now.map { [$0] } ?? [])).subtracting(others).sorted()
        return Picker(title, selection: Binding { now } set: { new in
            choose(index == 0 ? (new.map { [$0] } ?? []) + others : others + (new.map { [$0] } ?? []))
        }) {
            Text("No alert").tag(Int?.none)
            ForEach(choices, id: \.self) { Text(text(for: $0)).tag(Optional($0)) }
        }
    }

    private func text(for minutes: Int) -> String { Alert.text(minutes, isAllDay: isAllDay, calendar: calendar) }
}
