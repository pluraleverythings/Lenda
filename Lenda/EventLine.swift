import SwiftUI

/// Now, between two rows. The colours of events that carry on past it run through.
struct NowMarker: View {
    /// Its key among the `BadgeAnchors`.
    static let anchorID = "now"

    let now: Date
    /// The row below, if there is one.
    var row: EventRow?

    var body: some View {
        var lines = row?.underlying.map { (color: $0.event.color, level: $0.level) } ?? []
        if let row, let joined = row.joined { lines.append((joined.color, row.level)) }
        return HStack(spacing: 6) {
            ClockText(time: ClockTime(now), size: .plain)
                .foregroundStyle(DR.accentInk)
                .anchorPreference(key: BadgeAnchors.self, value: .leading) { [Self.anchorID: $0] }
                .padding(.leading, 8 + BadgeShape.step(lines.map(\.level).max() ?? 0))
            Rectangle().frame(height: 1.5)
        }
        .foregroundStyle(DR.accent)
        .background(alignment: .leading) {
            ForEach(lines, id: \.level) { line in
                line.color.frame(width: 4)
                    .padding(.bottom, -BadgeSize.featured.lineSpacing)
                    .offset(x: BadgeShape.step(line.level))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Now, \(now.formatted(.clockTime))")
    }
}

/// The whole-day events, side by side on one line however many there are. It scrolls
/// sideways, and runs to the edge of the screen so a cut-off title shows there is more.
struct WholeDayStrip: View {
    let events: [DayEvent]
    let size: BadgeSize
    let isPast: Bool
    /// Room to the left it may scroll through.
    var leading: CGFloat = 0

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: size == .featured ? 6 : 12) {
                ForEach(events) { event in
                    EventButton(event: event, gap: 8) {
                        if size == .featured {
                            title(of: event)
                                .padding(.leading, 10).padding(.trailing, 8).padding(.vertical, 5)
                                .background { BadgeShape(color: event.color, isPast: isPast, gap: 0) }
                        } else {
                            title(of: event)
                                .padding(.leading, 7)
                                .overlay(alignment: .leading) { event.color.opacity(isPast ? 0.5 : 1).frame(width: 3) }
                        }
                    }
                }
            }
            .padding(.bottom, 1)    // the shadow under a key
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .contentMargins(.leading, leading, for: .scrollContent)
        .contentMargins(.trailing, DR.horizontalPadding, for: .scrollContent)
        .padding(.leading, -leading)
        .padding(.trailing, -DR.horizontalPadding)
    }

    private func title(of event: DayEvent) -> some View {
        Text(event.title).font(DR.type(.footnote)).lineLimit(1)
            .foregroundStyle(isPast ? DR.inkSecondary : DR.ink)
    }
}

/// A timed event: badge and title, then when it ends and where it is.
struct EventLine: View {
    let row: EventRow
    let now: Date
    /// How far the second line is folded out, 0 to 1.
    let detailAmount: Double

    @Environment(\.dynamicTypeSize) private var typeSize

    private var event: DayEvent { row.event }
    private var stacked: Bool { typeSize.isAccessibilitySize }
    private var isPast: Bool { event.end <= now }

    var body: some View {
        EventButton(event: event, relation: row.relationText, gap: BadgeSize.featured.lineSpacing) {
            // At accessibility sizes the times alone fill a line, so the title goes below.
            let layout = stacked
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
                : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
            // Keeps text below the badge clear of its coloured edge.
            let indent: CGFloat = stacked ? BadgeShape.step(row.level) + 8 : 0
            layout {
                // The badges behind count towards the width, so a title clears all of them.
                ZStack(alignment: Alignment(horizontal: .leading, vertical: .firstTextBaseline)) {
                    ForEach(row.underlying) { under in
                        badge(under.event).hidden().padding(.leading, BadgeShape.step(under.level))
                    }
                    badge(event)
                        .foregroundStyle(isPast ? DR.inkSecondary : DR.ink)
                        .padding(.leading, BadgeShape.step(row.level))
                }
                .anchorPreference(key: BadgeAnchors.self, value: .leading) { [row.id: $0] }
                VStack(alignment: .leading, spacing: 0) {
                    Text(event.title).font(DR.type(.subheadline, .medium))
                        .foregroundStyle(isPast ? DR.inkSecondary : DR.ink)
                    if !detail.isEmpty {
                        Blend(amount: detailAmount) {
                            Color.clear.frame(height: 0)
                            Text(detail).font(DR.type(.caption)).foregroundStyle(DR.inkSecondary)
                                .opacity(detailAmount * 2 - 1)
                        }
                    }
                }
                .padding(.leading, indent)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .multilineTextAlignment(.leading)
            .background(alignment: .topLeading) { shapes }
        }
    }

    private func badge(_ event: DayEvent) -> some View {
        TimeBadge(event: event, size: .featured)
    }

    /// Drawn behind the whole line rather than behind the badge, so that shapes reaching
    /// the next line still do when a title wraps.
    private var shapes: some View {
        ZStack(alignment: .topLeading) {
            ForEach(row.underlying) { under in
                shape(under.event, level: under.level, joinsAbove: true, continues: under.continues,
                      isPast: under.event.end <= now,
                      // Stops short when it ends first, so the badge on top hangs over it.
                      height: under.event.end < event.end ? 0.6 : 1)
            }
            shape(event, level: row.level, joinsAbove: row.joined != nil, continues: row.continues,
                  isPast: isPast, isOnTop: !row.underlying.isEmpty, showsDot: row.joined != nil)
        }
    }

    private func shape(_ event: DayEvent, level: Int, joinsAbove: Bool, continues: Bool, isPast: Bool,
                       height: CGFloat = 1, isOnTop: Bool = false, showsDot: Bool = false) -> some View {
        badge(event).hidden()
            .frame(maxHeight: continues ? .infinity : nil)
            .background {
                GeometryReader { proxy in
                    BadgeShape(color: event.color, isPast: isPast, joinsAbove: joinsAbove,
                               joinsBelow: continues, isOnTop: isOnTop, showsDot: showsDot,
                               gap: BadgeSize.featured.lineSpacing)
                        .frame(height: proxy.size.height * (continues ? 1 : height))
                }
            }
            .padding(.leading, BadgeShape.step(level))
    }

    private var detail: String {
        [event.endText, event.location].compactMap { $0 }.joined(separator: " · ")
    }
}

/// Where the badges are, by event, and the now marker, so lines can be drawn to them from the dial.
struct BadgeAnchors: PreferenceKey {
    static let defaultValue: [String: Anchor<CGPoint>] = [:]
    static func reduce(value: inout [String: Anchor<CGPoint>], nextValue: () -> [String: Anchor<CGPoint>]) {
        value.merge(nextValue()) { $1 }
    }
}

/// Makes a line tappable for its event's details, and reads it out as one element.
struct EventButton<Label: View>: View {
    let event: DayEvent
    var relation: String?
    /// Space between lines, shared out so there are no dead strips between targets.
    let gap: CGFloat
    @ViewBuilder let label: Label

    @State private var showingDetail = false

    var body: some View {
        Button { showingDetail = true } label: {
            label.contentShape(Rectangle().inset(by: -gap / 2))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([event.title, event.timeText(), relation, event.location, event.calendarName]
            .compactMap { $0 }.joined(separator: ", "))
        .accessibilityAddTraits(.isButton)
        .popover(isPresented: $showingDetail) { detail }
    }

    private var detail: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Circle().fill(event.color).frame(width: 8, height: 8)
                Text(event.title).font(DR.type(.subheadline, .semibold)).foregroundStyle(DR.ink)
            }
            Text(event.spanText).font(DR.type(.footnote)).foregroundStyle(DR.inkSecondary)
            Text([event.location, event.calendarName].compactMap { $0 }.joined(separator: "\n"))
                .font(DR.type(.footnote)).foregroundStyle(DR.inkSecondary)
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: 300, alignment: .leading)
        .padding(12)
        .presentationCompactAdaptation(.popover)
        .presentationBackground(DR.key)
    }
}
