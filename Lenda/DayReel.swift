import SwiftUI

/// The days on screen. The one on top is drawn large, and the others are plain text; a day
/// passes smoothly from one to the other as it moves up. Around today, tomorrow is large too.
struct DayReel: View {
    @ObservedObject var store: CalendarStore
    let reel: Reel

    @Environment(\.locale) private var locale
    @Environment(\.legibilityWeight) private var legibilityWeight
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let first = Int(reel.position.rounded(.down))
        let today = store.dayIndex(for: store.today)
        let progress = reel.position - Double(first)
        GeometryReader { proxy in
            let last = last(from: first, progress: progress, filling: proxy.size.height)
            ReelLayout(progress: progress) {
                ForEach(first...max(first, last), id: \.self) { index in
                    if let day = store.day(at: index) {
                        DayView(day: day, today: store.today, clock: store.now, calendar: store.calendar,
                                prominence: prominence(of: index), lead: focus(of: index),
                                room: reel.track.viewport,
                                knowledge: store.knowledge,
                                freeUntil: index == today ? store.freeUntil : nil,
                                outline: store.outline.flatMap { $0.start < day.interval.end && $0.end > day.interval.start ? $0 : nil }) {
                            reel.move(to: Double(index), animated: !reduceMotion)
                        }
                            .equatable()
                            .background {
                                if index == first {
                                    GeometryReader { top in
                                        Color.clear
                                            .onChange(of: top.size.height, initial: true) { reel.measured(first, height: $1) }
                                            .onChange(of: proxy.size.height) { reel.measured(first, height: top.size.height) }
                                    }
                                }
                            }
                    }
                }
            }
            // Badges read these settings directly, so they are built anew.
            .id("\(locale.uses24HourClock) \(String(describing: legibilityWeight))")
        }
        .clipped()
    }

    /// Enough days to fill the screen. Each is counted for the least it can take, because
    /// measuring those that don't fit is what makes turning the pages slow.
    private func last(from first: Int, progress: Double, filling height: CGFloat) -> Int {
        var filled = 230 * CGFloat(1 - progress)
        var index = first
        while filled < height, index < reel.track.range.upperBound {
            index += 1
            let day = store.day(at: index)
            let lines = (day?.timedEvents.count ?? 0) + (day?.allDayEvents.isEmpty == false ? 1 : 0)
            filled += 16 + 16 * CGFloat(max(1, lines))
        }
        return index
    }

    /// 1 on top, 0 from second place on.
    private func focus(of index: Int) -> Double {
        min(1, max(0, 1 - (Double(index) - reel.position)))
    }

    private func prominence(of index: Int) -> Double {
        let today = store.dayIndex(for: store.today)
        guard index == today + 1 else { return focus(of: index) }
        // Tomorrow stays large from today until it is on top itself.
        return min(1, max(0, 1 - (Double(today) - reel.position)))
    }
}

/// A column whose first view has moved off the top by `progress` of its own height.
private struct ReelLayout: Layout {
    let progress: Double

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let width = ProposedViewSize(width: bounds.width, height: nil)
        var y = bounds.minY
        for (index, view) in subviews.enumerated() {
            let height = view.sizeThatFits(width).height
            if index == 0 { y -= height * progress }
            view.place(at: CGPoint(x: bounds.minX, y: y), proposal: width)
            y += height
        }
    }
}

/// One day somewhere between plain text (`prominence` 0) and drawn large (1).
private struct DayView: View, Equatable {
    let day: DayBucket
    let today: Date
    let clock: () -> Date
    let calendar: Calendar
    let prominence: Double
    /// 1 on top, 0 in second place.
    let lead: Double
    /// Height of the screen it should fit on.
    let room: CGFloat
    let knowledge: Knowledge
    /// Set on today, for once nothing is left on it.
    let freeUntil: String?
    let outline: Outline?
    /// Brings it to the top.
    let focus: () -> Void

    @State private var showingSummary = false

    /// Lets the plain days sit out the frames of a scroll. `clock` never changes.
    nonisolated static func == (a: DayView, b: DayView) -> Bool {
        a.day == b.day && a.today == b.today && a.calendar == b.calendar
            && a.prominence == b.prominence && a.lead == b.lead && a.room == b.room
            && a.outline == b.outline && a.knowledge == b.knowledge && a.freeUntil == b.freeUntil
    }

    var body: some View {
        Blend(amount: prominence) {
            if prominence < 1 {
                PlainDay(day: day, today: today, now: day.date == today ? clock() : today, calendar: calendar, knowledge: knowledge, focus: focus)
                    // The two fades overlap, so there is no moment with nothing to read.
                    .opacity(1.25 - prominence * 2.5)
                    .accessibilityHidden(prominence > 0.5)
            }
            if prominence > 0 {
                FeaturedDay(day: day, today: today, clock: clock, calendar: calendar,
                            prominence: prominence, lead: lead, room: room, knowledge: knowledge, freeUntil: freeUntil,
                            outline: outline, press: press)
                    .opacity(prominence * 2)
                    .accessibilityHidden(prominence <= 0.5)
            }
        }
        .clipped()
        .background { if day.date == today { DR.today } }
        .overlay(alignment: .bottom) { Rectangle().fill(DR.rule).frame(height: DR.hairline) }
        .sheet(isPresented: $showingSummary) { DaySummarySheet() }
    }

    /// Its heading. On top already, only today has more to say.
    private var press: (() -> Void)? {
        if lead < 1 { return focus }
        return day.date == today ? { showingSummary = true } : nil
    }
}

/// Two views in the same place, with a height in between theirs.
struct Blend: Layout {
    let amount: Double

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = subviews.map { $0.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil)) }
        guard let from = sizes.first, let to = sizes.last else { return .zero }
        return CGSize(width: proposal.width ?? max(from.width, to.width),
                      height: from.height + (to.height - from.height) * (sizes.count > 1 ? amount : 0))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for view in subviews {
            view.place(at: bounds.origin, proposal: ProposedViewSize(width: bounds.width, height: nil))
        }
    }
}

// MARK: - Plain

/// A day as written text: date, a thin line of what's on, hours and titles.
private struct PlainDay: View {
    let day: DayBucket
    let today: Date
    let now: Date
    let calendar: Calendar
    let knowledge: Knowledge
    let focus: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize
    /// As much as a time takes on a day drawn large, so that titles keep to one column.
    @ScaledMetric(relativeTo: .headline) private var timeWidth: CGFloat = 45

    var body: some View {
        HStack(alignment: .top, spacing: Columns.gap) {
            DayDial(day: day, strip: DayStrip(day: day, calendar: calendar), calendar: calendar, now: now, size: 0)
                .overlay(alignment: .topLeading) { if !typeSize.isAccessibilitySize { date } }
            VStack(alignment: .leading, spacing: 4) {
                if typeSize.isAccessibilitySize { date }
                if !day.allDayEvents.isEmpty {
                    WholeDayBadges(events: day.allDayEvents, size: .plain) { _ in day.date < today }
                        .padding(.bottom, 2)
                }
                ForEach(day.timedEvents) { event in
                    EventButton(event: event, gap: 4) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            TimeBadge(event: event, size: .plain, hangsArrow: true).padding(.leading, 8).frame(minWidth: timeWidth, alignment: .leading)
                            event.marked.font(DR.type(.footnote))
                        }
                        .foregroundStyle(event.isOver(at: now) || event.isDeclined ? DR.inkSecondary : DR.ink)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .overlay(alignment: .leading) { event.bar(isPast: event.isOver(at: now)).frame(width: 4) }
                    }
                }
            }
            .frame(maxWidth: .infinity, minHeight: 16, alignment: .topLeading)
        }
        .padding(.vertical, 8)
        .padding(.horizontal, DR.horizontalPadding)
        .fixedSize(horizontal: false, vertical: true)
        .contentShape(Rectangle())
        .onTapGesture(perform: focus)    // around its events, which have more of their own
    }

    private var date: some View {
        Button(action: focus) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(day.date.formatted(.dateTime.weekday(.abbreviated)).lowercased())
                    .foregroundStyle(DR.inkSecondary)
                Text(day.date.formatted(.dateTime.day()))
                    .fontWeight(.medium)
                    .foregroundStyle(day.date < today ? DR.inkSecondary : DR.ink)
            }
            .font(DR.type(.footnote))
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .frame(maxWidth: typeSize.isAccessibilitySize ? nil : DayDial.width - 10, alignment: .leading)
            .contentShape(Rectangle().inset(by: -8))
        }
        .buttonStyle(.plain)
        .dayLabel(day, today: today, knowledge: knowledge, hint: "Brings the day to the top")
    }
}

/// Dial and events keep to the same columns on every day.
private enum Columns {
    /// Between the dial and the events, crossed by the lines that join them.
    static let gap: CGFloat = 20
}

// MARK: - Featured

/// A day drawn large: its hours on a dial, and a line from each band to its event
/// and from the hand to the now marker.
struct FeaturedDay: View {
    let day: DayBucket
    let today: Date
    let clock: () -> Date
    let calendar: Calendar
    let prominence: Double
    let lead: Double
    let room: CGFloat
    let knowledge: Knowledge
    let freeUntil: String?
    let outline: Outline?
    var minHeight: CGFloat = 170
    /// Where it is that an event being written is sketched.
    var place = CalendarStore.Place.day
    /// What pressing the heading does, if anything.
    let press: (() -> Void)?

    /// Whether the day fits on the screen with a second line under each title.
    @State private var fitsDetails = false
    /// A little more than such a line takes, so that showing them can't undo the decision.
    @ScaledMetric(relativeTo: .caption) private var detailHeight: CGFloat = 16

    private var detailAmount: Double { fitsDetails ? lead : 0 }
    private var isToday: Bool { day.date == today }

    var body: some View {
        // Only today depends on the time of day.
        TimelineView(.periodic(from: day.date, by: isToday ? 60 : 86_400)) { _ in
            let now = clock()
            let strip = DayStrip(day: day, calendar: calendar, now: isToday ? now : nil, outline: outline)
            let rows = EventRow.rows(for: day.timedEvents)
            VStack(alignment: .leading, spacing: 10) {
                Button { press?() } label: { heading(now) }
                    .buttonStyle(.plain)
                    .allowsHitTesting(press != nil)
                    .dayLabel(day, today: today, knowledge: knowledge, status: isToday ? upNext(now).map { "\($0.when), \($0.event.title)" } ?? freeUntil.map { String(localized: "Free \($0)") } : nil,
                              hint: press == nil ? nil : lead < 1 ? "Brings the day to the top" : "Says the day in words")
                if !day.allDayEvents.isEmpty {
                    WholeDayBadges(events: day.allDayEvents, size: .featured) { _ in day.date < today }
                }
                HStack(alignment: .top, spacing: Columns.gap) {
                    DayDial(day: day, strip: strip, calendar: calendar, now: now, outline: outline, size: prominence, place: place).isPart(.dial)
                    // With nothing left today, now lies level with the hand.
                    EventColumn(spacing: BadgeSize.featured.lineSpacing, minHeight: minHeight,
                                level: isToday && !day.timedEvents.contains { $0.start > now } ? strip.fraction(now) : nil) { events(rows, now) }
                }
                .backgroundPreferenceValue(BadgeAnchors.self) { anchors in
                    GeometryReader { proxy in
                        Canvas { context, size in
                            func connect(_ date: Date, to end: CGPoint, _ color: Color) {
                                let start = CGPoint(x: DayDial.width, y: strip.fraction(date) * size.height + 1.5)
                                let middle = (start.x + end.x) / 2
                                var line = Path()
                                line.move(to: start)
                                line.addCurve(to: end, control1: CGPoint(x: middle, y: start.y),
                                              control2: CGPoint(x: middle, y: end.y))
                                context.stroke(line, with: .color(color), lineWidth: 1.5)
                            }
                            for row in rows {
                                guard let anchor = anchors[row.id] else { continue }
                                connect(row.event.start,
                                        to: CGPoint(x: proxy[anchor].x + BadgeShape.step(row.level), y: proxy[anchor].y),
                                        row.event.color.opacity(row.event.isOver(at: now) ? 0.5 : 1))
                            }
                        }
                    }
                }
                .overlayPreferenceValue(BadgeAnchors.self) { anchors in
                    if isToday {
                        GeometryReader { proxy in
                            NowHand(now: now, place: strip.fraction, track: DayDial.track(prominence),
                                    marker: anchors[NowMarker.anchorID].map { CGPoint(x: proxy[$0].x - 3, y: proxy[$0].y) })
                        }
                    }
                }
                .overlay {
                    let track = DayDial.track(1)
                    let shape = { DialShape(day: day, strip: strip, frame: CGRect(x: track.lowerBound, y: 0, width: track.upperBound - track.lowerBound, height: $0)) }
                    EventFinder(width: DayDial.width) { finger, height in
                        let shape = shape(height)
                        // Up and down is all that counts, also once the finger has strayed.
                        let point = CGPoint(x: min(max(finger.x, track.lowerBound), track.upperBound - 1), y: finger.y)
                        return Found.nearest(to: point, in: shape.events) ?? (knowledge == .all ? shape.freeTime(at: point, now: now) : nil)
                    } sketch: {
                        shape($1).sketch(at: $0)
                    } move: {
                        shape($3).move($0, to: $1, grip: $2)
                    }
                }
            }
        }
        .padding(.vertical, 12)
        .padding(.horizontal, DR.horizontalPadding)
        .fixedSize(horizontal: false, vertical: true)
        .background {
            GeometryReader { proxy in
                let details = CGFloat(day.timedEvents.count { $0.detailText != nil }) * detailHeight
                let fits = proxy.size.height + details * CGFloat(1 - detailAmount) <= room
                Color.clear.onChange(of: fits, initial: true) { fitsDetails = $1 }
            }
        }
    }

    /// Date, which day that is, and what it is waiting for.
    private func heading(_ now: Date) -> some View {
        let weekday = day.date.formatted(.dateTime.weekday(.wide))
        let relative = isToday ? String(localized: "Today")
            : calendar.date(byAdding: .day, value: 1, to: today) == day.date ? String(localized: "Tomorrow") : nil
        return HStack(alignment: .center, spacing: 10) {
            LargeDate(date: day.date, growth: prominence)
                .isPart(.date)
                .foregroundStyle(isToday ? DR.accentInk : day.date < today ? DR.inkSecondary : DR.ink)
                .frame(minWidth: DayDial.width, alignment: .leading)
            VStack(alignment: .leading, spacing: 0) {
                DR.heading(relative ?? weekday, .title)
                Text((relative == nil ? day.date.formatted(.dateTime.month(.wide)) : weekday).lowercased())
                    .font(DR.type(.footnote)).foregroundStyle(DR.inkSecondary)
            }
            Spacer(minLength: 0)
            if isToday, let next = upNext(now) {
                VStack(alignment: .trailing, spacing: 0) {
                    Text(next.when).font(DR.type(.headline, .medium)).foregroundStyle(DR.ink)
                        .rolls(next.event.start.timeIntervalSince(now))
                    Text(next.event.title).font(DR.type(.caption)).foregroundStyle(DR.inkSecondary).lineLimit(1)
                }
            } else if let freeUntil {
                VStack(alignment: .trailing, spacing: 0) {
                    Text("free").font(DR.type(.headline, .medium)).foregroundStyle(DR.ink)
                    Text(freeUntil).font(DR.type(.caption)).foregroundStyle(DR.inkSecondary).lineLimit(1)
                }
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private func events(_ rows: [EventRow], _ now: Date) -> some View {
        // One loop, so an event keeps its open popover when the marker passes it.
        let next = isToday ? day.timedEvents.first { $0.start > now }?.id : nil
        ForEach(rows) { row in
            if row.id == next { NowMarker(now: now, row: row) }
            EventLine(row: row, now: now, detailAmount: detailAmount)
        }
        if day.events.isEmpty, freeUntil == nil, day.date >= today, let note = knowledge.note {
            Text(note).font(DR.type(.subheadline)).foregroundStyle(DR.inkSecondary)
        }
        if isToday && next == nil { NowMarker(now: now) }
    }

    private func upNext(_ now: Date) -> (when: String, event: DayEvent)? {
        if let current = day.timedEvents.last(where: { !$0.isDeclined && $0.start <= now && $0.end > now }) {
            return (String(localized: "now"), current)
        }
        return day.timedEvents.first { !$0.isDeclined && $0.start > now }.map {
            ($0.wait(from: now), $0)
        }
    }
}

/// Scaled in here, so that it heeds the limit set around it.
private struct LargeDate: View {
    let date: Date
    /// From the small date (0) to its full size (1).
    let growth: Double

    @ScaledMetric(relativeTo: .largeTitle) private var size: CGFloat = 64
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        DR.numeral(date, size)
            .fixedSize()
            // Out of the small date and into it again, under the finger.
            .scaleEffect(reduceMotion ? 1 : 0.35 + 0.65 * growth, anchor: .topLeading)
            // Its own height is mostly air, and its stem starts a little way in.
            .frame(height: size * 0.8)
            .offset(x: size * -0.03)
    }
}

/// The events below each other, and the last of them, if asked, no higher than a place on the dial.
private struct EventColumn: Layout {
    let spacing: CGFloat
    let minHeight: CGFloat
    /// From 0 to 1.
    let level: Double?

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let heights = heights(of: subviews, width: proposal.width)
        return CGSize(width: proposal.width ?? 0, height: max(minHeight, heights.reduce(0, +) + spacing * CGFloat(max(0, heights.count - 1))))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for (index, height) in heights(of: subviews, width: bounds.width).enumerated() {
            if let level, index == subviews.count - 1 {
                y = max(y, min(bounds.minY + CGFloat(level) * bounds.height - height / 2, bounds.maxY - height))
            }
            subviews[index].place(at: CGPoint(x: bounds.minX, y: y), proposal: ProposedViewSize(width: bounds.width, height: nil))
            y += height + spacing
        }
    }

    private func heights(of subviews: Subviews, width: CGFloat?) -> [CGFloat] {
        subviews.map { $0.sizeThatFits(ProposedViewSize(width: width, height: nil)).height }
    }
}

private extension View {
    /// Spoken label for the button that stands for a whole day.
    func dayLabel(_ day: DayBucket, today: Date, knowledge: Knowledge, status: String? = nil, hint: LocalizedStringKey?) -> some View {
        accessibilityElement(children: .ignore)
            .accessibilityAddTraits(hint == nil ? .isHeader : [.isHeader, .isButton])
            .accessibilityRemoveTraits(hint == nil ? .isButton : [])
            .accessibilityLabel(day.date.formatted(date: .complete, time: .omitted))
            .accessibilityValue([day.date == today ? String(localized: "Today") : nil, status, day.events.isEmpty ? knowledge.spoken : nil]
                .compactMap { $0 }.joined(separator: ", "))
            .accessibilityHint(hint ?? "")
    }
}
