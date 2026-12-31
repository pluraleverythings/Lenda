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

/// The whole-day events, side by side over as few lines as they need. Printed small and grey with
/// no key under them, because what has an hour comes first.
struct WholeDayBadges: View {
    let events: [DayEvent]
    let size: BadgeSize
    let isPast: (DayEvent) -> Bool

    var body: some View {
        Wrap(spacing: 10, lineSpacing: size == .featured ? 4 : 2) {
            ForEach(events) { event in
                EventButton(event: event, gap: 5) {
                    if let ink = event.ink {
                        Text(verbatim: " ").font(DR.type(.footnote)).padding(.vertical, 1.5).frame(minWidth: 12).overlay { InkDrop(level: ink) }
                    } else {
                        event.marked.font(DR.type(.footnote)).lineLimit(1)
                            .foregroundStyle(DR.inkSecondary)
                            .padding(.leading, 7).padding(.vertical, 1.5)
                            .background(alignment: .leading) {
                                event.bar(isPast: isPast(event)).frame(width: event.isUnsure ? 4 : 2.5).clipShape(Capsule()).padding(.vertical, 2)
                            }
                    }
                }
            }
        }
    }
}

/// Lines of views, each on the first line with room for it, so short ones fill the gaps.
struct Wrap: Layout {
    let spacing: CGFloat
    let lineSpacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        let frames = frames(of: subviews, in: width)
        return CGSize(width: width.isFinite ? width : frames.map(\.maxX).max() ?? 0, height: frames.map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, frame) in zip(subviews, frames(of: subviews, in: bounds.width)) {
            view.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), proposal: ProposedViewSize(frame.size))
        }
    }

    /// They are single lines of one font, so all lines are the same height.
    private func frames(of subviews: Subviews, in width: CGFloat) -> [CGRect] {
        let sizes = subviews.map { $0.sizeThatFits(ProposedViewSize(width: width.isFinite ? width : nil, height: nil)) }
        let height = sizes.map(\.height).max() ?? 0
        var ends: [CGFloat] = []    // where each line has got to
        return sizes.map { size in
            let line = ends.firstIndex { $0 + spacing + size.width <= width } ?? ends.count
            if line == ends.count { ends.append(-spacing) }
            let x = ends[line] + spacing
            ends[line] = x + size.width
            return CGRect(x: x, y: CGFloat(line) * (height + lineSpacing), width: size.width, height: height)
        }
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
    private var isPast: Bool { event.isOver(at: now) }
    private var isPale: Bool { isPast || event.isDeclined }

    var body: some View {
        EventButton(event: event, relation: [isPast ? String(localized: "past") : nil, row.relationText].compactMap { $0 }.joined(separator: ", "), gap: BadgeSize.featured.lineSpacing) {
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
                        .foregroundStyle(isPale ? DR.inkSecondary : DR.ink)
                        .padding(.leading, BadgeShape.step(row.level))
                }
                .anchorPreference(key: BadgeAnchors.self, value: .leading) { [row.id: $0] }
                VStack(alignment: .leading, spacing: 0) {
                    event.marked.font(DR.type(.subheadline, .medium))
                        .foregroundStyle(isPale ? DR.inkSecondary : DR.ink)
                    if let detail = event.detailText {
                        Blend(amount: detailAmount) {
                            Color.clear.frame(height: 0)
                            Text(detail).font(DR.type(.caption)).foregroundStyle(DR.inkSecondary).lineLimit(1)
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
                      isPast: under.event.isOver(at: now),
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
                    BadgeShape(color: event.color, answer: event.answer, isPast: isPast, joinsAbove: joinsAbove,
                               joinsBelow: continues, isOnTop: isOnTop, showsDot: showsDot,
                               gap: BadgeSize.featured.lineSpacing)
                        .frame(height: proxy.size.height * (continues ? 1 : height))
                }
            }
            .padding(.leading, BadgeShape.step(level))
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

    @State private var opened: DayEvent?

    var body: some View {
        Button { opened = event } label: {
            label.contentShape(Rectangle().inset(by: -gap / 2))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(event.spoken(relation))
        .accessibilityAddTraits(.isButton)
        .modifier(EventDetail(event: $opened))
    }
}

/// What there is to know about an event, in a popover from the view or a part of it.
struct EventDetail: ViewModifier {
    @Binding var event: DayEvent?
    var anchor: Anchor<CGRect>.Source = .bounds

    @EnvironmentObject private var store: CalendarStore
    /// What was asked for in the popover, done once it is gone.
    @State private var next: (() -> Void)?

    func body(content: Content) -> some View {
        content.popover(item: $event, attachmentAnchor: .rect(anchor)) { event in
            detail(event).onDisappear {
                next?()
                next = nil
            }
        }
    }

    private var isWriting: Bool { store.isWriting }

    private func leave(for next: @escaping () -> Void) {
        self.next = next
        event = nil
    }

    private func openKey(_ event: DayEvent, canChange: Bool, _ open: @escaping () -> Void) -> some View {
        Button(action: open) {
            HStack {
                Text(canChange ? "Edit" : event.answer != nil ? "Details and reply" : "Details")
                Spacer(minLength: 8)
                Image(systemName: "chevron.right").imageScale(.small)
            }
            .fontWeight(.medium).foregroundStyle(DR.accentInk)
            .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .top) { DR.rule.frame(height: DR.hairline) }
    }

    private func key(_ title: LocalizedStringKey, press: @escaping () -> Void) -> some View {
        Button { leave(for: press) } label: {
            Text(title).fontWeight(.medium).foregroundStyle(DR.accentInk)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .top) { DR.rule.frame(height: DR.hairline) }
    }

    /// One of several, ticked by its circle.
    private func tickLine(_ event: DayEvent) -> some View {
        Button { leave { store.tick(event) } } label: {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: "circle").foregroundStyle(event.color)
                Text(event.title).foregroundStyle(DR.ink)
                Spacer(minLength: 8)
                if let due = event.reminder?.overdue { Text(due.formatted(.dateTime.day().month(.abbreviated))) }
            }
            .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isWriting)
        .overlay(alignment: .top) { DR.rule.frame(height: DR.hairline) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(event.spoken())
        .accessibilityHint("Marks it as done")
        .accessibilityAddTraits(.isButton)
    }

    private func detail(_ event: DayEvent) -> some View {
        let open = { leave { store.open(event) } }
        let grip = event.reminder == nil && event.ink == nil ? store.hold(on: event) : nil
        // Scrolls when there is more than the space beside the event can show.
        return ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Text(event.title).font(DR.type(.headline, .semibold)).foregroundStyle(DR.ink)
                if event.reminder == nil || !event.isAllDay { Text(event.spanText).foregroundStyle(DR.ink) }
                if let invitation = event.invitation { Text(invitation).foregroundStyle(event.answer?.isWaiting == true ? DR.accentInk : DR.ink) }
                if event.bundled.isEmpty, let due = event.dueText { Text(due).foregroundStyle(event.reminder?.overdue == nil ? DR.inkSecondary : DR.accentInk) }
                if let location = event.location { Text(location) }
                if let link = event.link, let site = DayEvent.site(link) {
                    Link("Open \(site)", destination: link).foregroundStyle(DR.accentInk).multilineTextAlignment(.leading)
                }
                if let grip, !isWriting, grip.calendars.count > 1, let calendar = grip.calendars.first(where: { $0.id == event.calendarID }) {
                    CalendarMenu(calendars: grip.calendars, choice: Binding { calendar } set: { new in
                        if let new, new != calendar { leave { store.put(event, on: new, repeats: grip.repeats) } }
                    }, notes: [grip.repeats ? String(localized: "Moves all its repeats") : nil, grip.hasGuests ? String(localized: "Its guests may be told") : nil].compactMap { $0 })
                    .padding(.vertical, -10)    // as close as the other lines
                } else if let calendar = event.calendarName {
                    HStack(spacing: 6) {
                        Circle().fill(event.color).frame(width: 8, height: 8)
                        Text(calendar)
                    }
                }
                if let ink = event.ink {
                    if ink < 1 { Text("An estimate from your logged days. Not for contraception.") }
                } else if !event.bundled.isEmpty {
                    VStack(spacing: 0) { ForEach(event.bundled) { tickLine($0) } }.padding(.bottom, -10)
                } else if event.reminder != nil {
                    if !isWriting { key("Mark as done") { store.tick(event) }.padding(.top, 4).padding(.bottom, -10) }
                } else {
                    openKey(event, canChange: grip != nil, open)
                        .accessibilityHint("Opens the whole event")
                        .padding(.top, 4).padding(.bottom, isWriting ? -10 : 0)
                    if !isWriting {
                        key("Duplicate") { store.duplicate(event) }
                            .accessibilityHint("Adds another event like it")
                            .padding(.top, -8).padding(.bottom, -10)
                    }
                }
            }
            .font(DR.type(.footnote)).foregroundStyle(DR.inkSecondary)
            .multilineTextAlignment(.leading)
            .padding(16)
            // A set width, or the popover makes room for the text as if it never wrapped.
            .frame(width: 300, alignment: .leading)
            // Anywhere on it will do; the button says so, and serves VoiceOver.
            .contentShape(Rectangle())
            .onTapGesture { if event.reminder == nil, event.ink == nil { open() } }
        }
        .scrollBounceBehavior(.basedOnSize)
        .presentationCompactAdaptation(.popover)
        .presentationBackground(DR.key)
    }
}
