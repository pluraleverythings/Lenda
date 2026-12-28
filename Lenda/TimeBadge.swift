import SwiftUI

/// Hour large, minutes small and raised. Always as wide as the widest time.
struct ClockText: View {
    let time: ClockTime
    let density: Density
    var showsPeriod = true
    /// Nil keeps hours and minutes in columns, for times above each other. In a range each
    /// time is pushed towards the dash instead, so the pair reads as one.
    var pushed: Side?

    enum Side { case left, right }

    @ScaledMetric(relativeTo: .body) private var scale: CGFloat = 1

    var body: some View {
        Group {
            if let pushed {
                columns.hidden().overlay(
                    alignment: pushed == .left ? .leadingFirstTextBaseline : .trailingFirstTextBaseline
                ) {
                    HStack(alignment: .firstTextBaseline, spacing: 1) {
                        hour(time.hour)
                        if let minute = time.minute { small(minute).baselineOffset(density.minuteRaise * scale) }
                        period
                    }
                    .fixedSize()
                }
            } else {
                columns
            }
        }
        .monospacedDigit()
        .fixedSize()
    }

    private var columns: some View {
        HStack(alignment: .firstTextBaseline, spacing: 1) {
            hour("00").hidden().overlay(alignment: .trailing) { hour(time.hour).fixedSize() }
            small("00").hidden().overlay(alignment: .leading) { small(time.minute ?? "").fixedSize() }
                .baselineOffset(density.minuteRaise * scale)
            period
        }
    }

    @ViewBuilder
    private var period: some View {
        if showsPeriod, let period = time.period { small(period) }
    }

    private func hour(_ text: String) -> Text { Text(text).font(density.hourFont) }
    private func small(_ text: String) -> Text { Text(text).font(density.minuteFont) }
}

/// When an event happens. Shows the start, or start and end.
struct TimeBadge: View {
    let event: DayEvent
    let density: Density
    var showsEnd = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 2) {
            if event.startsEarlier {
                arrow
                ClockText(time: ClockTime(event.end), density: density)
            } else {
                let start = ClockTime(event.start), end = ClockTime(event.end)
                let hasEnd = showsEnd && event.end > event.start
                ClockText(time: start, density: density,
                          showsPeriod: !hasEnd || start.period != end.period,
                          pushed: hasEnd ? .right : nil)
                if hasEnd {
                    if event.end.timeIntervalSince(event.start) >= 86_400 {
                        arrow
                    } else {
                        Text("–").font(density.minuteFont).baselineOffset(1)
                        ClockText(time: end, density: density, pushed: .left)
                    }
                }
            }
        }
        .padding(.leading, 8)
        .padding(.trailing, 4)
        // Beyond this a start and end no longer fit across the screen.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    private var arrow: some View { Text("→").font(density.minuteFont) }
}

/// The key a badge is printed on, with its calendar's colour down the edge. Joined to a
/// neighbour it loses its corners on that side and reaches across the gap; back-to-back
/// events also get a dot on the seam, like a stop on a line. A badge on top of another gets
/// an outline to lift it off.
struct BadgeShape: View {
    let color: Color
    var isPast = false
    var joinsAbove = false
    var joinsBelow = false
    var isOnTop = false
    var showsDot = false
    let gap: CGFloat

    /// How far right a badge sits at an overlap level. Past the third they share a step.
    static func step(_ level: Int) -> CGFloat { CGFloat(min(level, 3)) * 10 }

    var body: some View {
        let top: CGFloat = joinsAbove ? 0 : 4, bottom: CGFloat = joinsBelow ? 0 : 4
        let outline = UnevenRoundedRectangle(topLeadingRadius: top, bottomLeadingRadius: bottom,
                                             bottomTrailingRadius: bottom, topTrailingRadius: top)
        DR.key.opacity(isPast ? 0.5 : 1)
            .overlay(alignment: .leading) { color.opacity(isPast ? 0.5 : 1).frame(width: 4) }
            .background(DR.surface)
            .clipShape(outline)
            // The lower edge of a key catching no light.
            .shadow(color: .black.opacity(isPast ? 0.08 : 0.28), radius: 0.5, y: 0.75)
            .background { if isOnTop { outline.fill(DR.surface).padding(-1.5) } }
            .padding(.bottom, joinsBelow ? -gap : 0)
            .overlay(alignment: .topLeading) {
                if showsDot {
                    Circle().fill(DR.surface)
                        .overlay { Circle().strokeBorder(color, lineWidth: 2) }
                        .frame(width: 8, height: 8)
                        .offset(x: -2.5, y: -4)
                }
            }
    }
}
