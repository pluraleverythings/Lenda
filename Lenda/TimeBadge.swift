import SwiftUI

/// Type sizes for a time: large beside a dial, or in plain text.
enum BadgeSize {
    case featured, plain

    var hourFont: Font {
        switch self {
        case .featured: DR.type(.headline, .semibold)
        case .plain: DR.type(.subheadline, .bold)
        }
    }
    var minuteFont: Font { DR.type(.caption2, self == .featured ? .medium : .semibold) }
    /// Lines the tops of the minutes up with the top of the hour.
    var minuteRaise: CGFloat { self == .featured ? 4 : 3 }
    var lineSpacing: CGFloat { self == .featured ? 6 : 4 }
}

/// Hour large, minutes small and raised. Always as wide as the widest time.
struct ClockText: View {
    let time: ClockTime
    let size: BadgeSize

    @ScaledMetric(relativeTo: .body) private var scale: CGFloat = 1

    var body: some View {
        // Hours and minutes keep to their columns, so times line up above each other.
        HStack(alignment: .firstTextBaseline, spacing: 1) {
            hour("00").hidden().overlay(alignment: .trailing) { hour(time.hour).fixedSize() }
            small("00").hidden().overlay(alignment: .leading) { small(time.minute ?? "").fixedSize() }
                .baselineOffset(size.minuteRaise * scale)
            period
        }
        .monospacedDigit()
        .fixedSize()
    }

    @ViewBuilder
    private var period: some View {
        if let period = time.period { small(period) }
    }

    private func hour(_ text: String) -> Text { Text(text).font(size.hourFont) }
    private func small(_ text: String) -> Text { Text(text).font(size.minuteFont) }
}

/// When an event starts or, on a later day, when it ends.
struct TimeBadge: View {
    let event: DayEvent
    let size: BadgeSize
    /// Puts the arrow of an event from an earlier day outside, before the bar in the calendar's
    /// colour, so that the hours line up.
    var hangsArrow = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 2) {
            if event.startsEarlier, !hangsArrow { arrow }
            ClockText(time: ClockTime(event.startsEarlier ? event.end : event.start), size: size)
        }
        .overlay(alignment: .leading) { if event.startsEarlier, hangsArrow { arrow.frame(width: 0, alignment: .trailing).offset(x: -10) } }
        .padding(.leading, size == .featured ? 8 : 0)
        .padding(.trailing, size == .featured ? 4 : 0)
        // The text beside it needs the width more.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    private var arrow: some View { Text("→").font(size.minuteFont).fixedSize() }
}

/// The key a badge is printed on, with its calendar's colour down the edge. Joined to a
/// neighbour it loses its corners on that side and reaches across the gap; back-to-back
/// events also get a dot on the seam, like a stop on a line. A badge on top of another gets
/// an outline to lift it off.
struct BadgeShape: View {
    let color: Color
    var answer: Answer?
    var isPast = false
    var joinsAbove = false
    var joinsBelow = false
    var isOnTop = false
    var showsDot = false
    let gap: CGFloat

    private var isFlat: Bool { isPast || answer == .declined }

    /// How far right a badge sits at an overlap level. Past the third they share a step.
    static func step(_ level: Int) -> CGFloat { CGFloat(min(level, 3)) * 10 }

    var body: some View {
        let top: CGFloat = joinsAbove ? 0 : 4, bottom: CGFloat = joinsBelow ? 0 : 4
        let outline = UnevenRoundedRectangle(topLeadingRadius: top, bottomLeadingRadius: bottom,
                                             bottomTrailingRadius: bottom, topTrailingRadius: top)
        DR.key.opacity(isFlat ? 0.5 : 1)
            .overlay(alignment: .leading) { EventBar(color: color, answer: answer, isPast: isPast).frame(width: 4) }
            .background(DR.surface)
            .clipShape(outline)
            // The lower edge of a key catching no light. What is over lies flat, like print.
            .shadow(color: .black.opacity(isFlat ? 0 : 0.28), radius: 0.5, y: 0.75)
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
