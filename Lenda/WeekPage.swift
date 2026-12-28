import SwiftUI

/// How much air a week gets. A page uses the first one that fits its height.
enum Density {
    /// Body type, for a week with room to spare. Long titles wrap.
    case large
    /// A size down; long titles still wrap.
    case roomy
    /// Small type, one line per event.
    case compact
    /// As compact, with busy days in two columns.
    case columns

    var font: Font {
        switch self {
        case .large: DR.type(.body)
        case .roomy: DR.type(.subheadline)
        case .compact, .columns: DR.type(.footnote)
        }
    }
    /// Badge type: the hour a step above the text, the minutes well below it.
    var hourFont: Font {
        switch self {
        case .large: DR.type(.title3, .semibold)
        case .roomy: DR.type(.body, .semibold)
        case .compact, .columns: DR.type(.subheadline, .semibold)
        }
    }
    var minuteFont: Font { self == .large ? DR.type(.caption, .medium) : DR.type(.caption2, .medium) }
    /// Lines the tops of the minutes up with the top of the hour.
    var minuteRaise: CGFloat { self == .large ? 5.5 : isTight ? 3 : 4 }
    private var isTight: Bool { self == .compact || self == .columns }
    var titleLines: Int { isTight ? 1 : 2 }
    var rowPadding: CGFloat {
        switch self {
        case .large: 8
        case .roomy: 6
        case .compact: 3
        case .columns: 2
        }
    }
    var lineSpacing: CGFloat {
        switch self {
        case .large: 6
        case .roomy: 5
        case .compact: 3
        case .columns: 2
        }
    }
}

/// Seven days filling one screen. Each takes the height its events need; what is left
/// over is shared between the days that have something on.
struct WeekPage: View {
    let days: [DayBucket]
    /// Passed as a value: the page is only redrawn at midnight because this changes.
    let today: Date
    let clock: () -> Date
    let calendar: Calendar

    var body: some View {
        ViewThatFits(in: .vertical) {
            week(.large)
            week(.roomy)
            week(.compact)
            week(.columns)
            // Nothing is ever dropped: a week too full for the screen scrolls.
            ScrollView { week(.compact) }
        }
    }

    private func week(_ density: Density) -> some View {
        let isEmptyWeek = days.allSatisfy(\.events.isEmpty)
        return VStack(spacing: 0) {
            ForEach(days) { day in
                DaySection(day: day, density: density, today: today, clock: clock, calendar: calendar)
                if isEmptyWeek || !day.events.isEmpty || day.date == today {
                    Spacer(minLength: 0)
                }
                if day.id != days.last?.id {
                    Rectangle().fill(DR.rule).frame(height: DR.hairline)
                }
            }
        }
    }
}
