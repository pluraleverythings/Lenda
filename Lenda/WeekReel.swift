import SwiftUI

/// The weeks side by side, one to a page. It shares its place with the days, so switching
/// between the two stays on the same date.
struct WeekReel: View {
    @ObservedObject var store: CalendarStore
    @ObservedObject var reel: Reel
    let showsWeekend: Bool
    let open: (DayBucket) -> Void

    var body: some View {
        GeometryReader { proxy in
            TabView(selection: page) {
                ForEach(store.weekIndices, id: \.self) { index in
                    WeekPage(store: store, index: index, showsWeekend: showsWeekend,
                             bottomInset: proxy.safeAreaInsets.bottom, open: open)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .ignoresSafeArea(edges: .bottom)    // text runs on under the home indicator
        }
    }

    private var page: Binding<Int> {
        Binding {
            store.weekIndex(for: store.date(at: reel.topDay))
        } set: { index in
            guard index != store.weekIndex(for: store.date(at: reel.topDay)) else { return }
            reel.move(to: Double(store.mainDay(inWeek: index, showsWeekend: showsWeekend)))
        }
    }
}

/// A week at a glance: a dial for each day on one scale, and everything on them in small
/// type below. The dials take the height the text leaves, so the page is full but fits; only
/// a very busy one scrolls.
private struct WeekPage: View {
    @ObservedObject var store: CalendarStore
    let index: Int
    let showsWeekend: Bool
    let bottomInset: CGFloat
    let open: (DayBucket) -> Void

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.locale) private var locale
    @Environment(\.legibilityWeight) private var legibilityWeight

    private static let padding: CGFloat = 10
    /// Between two dials, where the needle's tip fits.
    private static let gap: CGFloat = 7

    var body: some View {
        let days = store.days(inWeek: index)
        let isThisWeek = days.contains { $0.date == store.today }
        // Only this week depends on the time of day.
        TimelineView(.periodic(from: store.weekStart(at: index), by: isThisWeek ? 60 : 86_400)) { _ in
            let now = store.now()
            let week = Week(days: days, calendar: store.calendar, showsWeekend: showsWeekend, now: now, outline: store.outline)
            GeometryReader { proxy in
                let inner = proxy.size.width - 2 * Self.padding
                let count = CGFloat(max(1, week.days.count))
                let track = (inner - DayDial.lettering - Self.gap * (count - 1)) / count
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        dials(week, track: track, now: now)
                            .frame(minHeight: 230, maxHeight: 420)
                        Halves(columns: typeSize.isAccessibilitySize ? 1 : 2) {
                            ForEach(Array(zip(week.days, week.entries)), id: \.0.id) { day, events in
                                WrittenDay(day: day, events: events, today: store.today, now: now) { open(day) }
                            }
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, Self.padding)
                    .padding(.bottom, 68 + bottomInset)    // clear of the keys
                    .frame(minHeight: proxy.size.height)
                }
                .scrollBounceBehavior(.basedOnSize)
                .scrollIndicators(.hidden)
            }
        }
        // Times read these settings directly, so they are built anew.
        .id("\(locale.uses24HourClock) \(String(describing: legibilityWeight))")
    }

    /// Only for the eye and the finger: the text below says the same.
    private func dials(_ week: Week, track: CGFloat, now: Date) -> some View {
        VStack(spacing: 6) {
            columns(week, track: track) { day in head(day) }
            if let last = week.spans.map(\.line).max() {
                // Many get thinner, so that they don't push the dials down.
                let lineHeight = min(4.5, 36 / CGFloat(last + 1))
                Canvas { context, _ in
                    for span in week.spans {
                        func x(_ column: Int) -> CGFloat { DayDial.lettering + CGFloat(column) * (track + Self.gap) }
                        let bar = CGRect(x: x(span.columns.lowerBound), y: CGFloat(span.line) * lineHeight,
                                         width: x(span.columns.upperBound) + track - x(span.columns.lowerBound), height: lineHeight * 2 / 3)
                        context.fill(Path(roundedRect: bar, cornerRadius: 1), with: .color(span.event.color.opacity(span.event.end <= now ? 0.5 : 1)))
                    }
                }
                .frame(height: CGFloat(last + 1) * lineHeight)
            }
            HStack(spacing: 0) {
                ForEach(week.days) { day in
                    let gutter = day.id == week.days.first?.id ? DayDial.lettering : Self.gap
                    DayDial(day: day, strip: week.strip(for: day), calendar: store.calendar, now: now,
                            outline: store.outline.flatMap { $0.start < day.interval.end && $0.end > day.interval.start ? $0 : nil },
                            width: gutter + track, gutter: gutter)
                }
            }
        }
        .overlay {
            columns(week, track: track) { day in
                Button { open(day) } label: { Color.clear.contentShape(Rectangle()) }
            }
        }
        .accessibilityHidden(true)
    }

    private func columns(_ week: Week, track: CGFloat, @ViewBuilder content: @escaping (DayBucket) -> some View) -> some View {
        HStack(spacing: Self.gap) {
            ForEach(week.days) { content($0).frame(width: track) }
        }
        .padding(.leading, DayDial.lettering)
    }

    private func head(_ day: DayBucket) -> some View {
        let isPast = day.date < store.today, isToday = day.date == store.today
        return VStack(spacing: 0) {
            Text(day.date.formatted(.dateTime.weekday(.abbreviated)).lowercased())
                .font(DR.type(.caption)).foregroundStyle(DR.inkSecondary)
            Text(day.date.formatted(.dateTime.day()))
                .font(DR.type(.title3, .bold))
                .foregroundStyle(isToday ? DR.accentInk : isPast ? DR.inkSecondary : DR.ink)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }
}

/// A day of the week as text: date, then what starts on it.
private struct WrittenDay: View {
    let day: DayBucket
    let events: [DayEvent]
    let today: Date
    let now: Date
    let open: () -> Void

    var body: some View {
        let wholeDay = events.filter(\.coversDay)
        // Written under an earlier day.
        let running = day.events.filter { !events.contains($0) }.map(\.title).joined(separator: ", ")
        VStack(alignment: .leading, spacing: BadgeSize.small.lineSpacing) {
            Button(action: open) {
                HStack(spacing: 4) {
                    Text(day.date.formatted(.dateTime.weekday(.abbreviated)).lowercased())
                        .foregroundStyle(day.date == today ? DR.accentInk : DR.inkSecondary)
                    Text(day.date.formatted(.dateTime.day())).fontWeight(.bold)
                        .foregroundStyle(day.date == today ? DR.accentInk : day.date < today ? DR.inkSecondary : DR.ink)
                    if day.events.isEmpty {
                        Text("Nothing on").foregroundStyle(DR.inkSecondary)
                    } else if events.isEmpty {
                        Text("→ \(running)").foregroundStyle(DR.inkSecondary).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .font(DR.type(.caption))
                .contentShape(Rectangle().inset(by: -4))
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits([.isHeader, .isButton])
            .accessibilityLabel(day.date.formatted(date: .complete, time: .omitted))
            .accessibilityValue([day.date == today ? "Today" : nil, day.events.isEmpty ? "No events" : nil,
                                 running.isEmpty ? nil : "Continuing: \(running)"]
                .compactMap { $0 }.joined(separator: ", "))
            .accessibilityHint("Opens the day")

            if !wholeDay.isEmpty {
                WholeDayBadges(events: wholeDay, size: .small) { $0.end <= now }
            }
            ForEach(events.filter { !$0.coversDay }) { event in
                let isPast = event.end <= now
                EventButton(event: event, gap: BadgeSize.small.lineSpacing) {
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        TimeBadge(event: event, size: .small)
                        Text(event.title).font(DR.type(.caption)).lineLimit(2)
                    }
                    .foregroundStyle(isPast ? DR.inkSecondary : DR.ink)
                    .multilineTextAlignment(.leading)
                    .padding(.leading, 7)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .overlay(alignment: .leading) { event.color.opacity(isPast ? 0.5 : 1).frame(width: 3) }
                }
            }
        }
    }
}

/// Blocks in two columns, read down the first and then the second, divided where the page
/// comes out shortest.
struct Halves: Layout {
    let columns: Int
    private let gap: CGFloat = 14
    private let lineSpacing: CGFloat = 12

    /// How many go in the first column.
    static func split(_ heights: [CGFloat]) -> Int {
        let total = heights.reduce(0, +)
        var first: CGFloat = 0, best = (count: 0, height: total)
        for (index, height) in heights.enumerated() {
            first += height
            // On a tie the first column takes more.
            if max(first, total - first) <= best.height { best = (index + 1, max(first, total - first)) }
        }
        return best.count
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.replacingUnspecifiedDimensions().width
        return CGSize(width: width, height: frames(of: subviews, in: width).map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, frame) in zip(subviews, frames(of: subviews, in: bounds.width)) {
            view.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), proposal: ProposedViewSize(frame.size))
        }
    }

    private func frames(of subviews: Subviews, in width: CGFloat) -> [CGRect] {
        let column = (width - gap * CGFloat(columns - 1)) / CGFloat(columns)
        let heights = subviews.map { $0.sizeThatFits(ProposedViewSize(width: column, height: nil)).height }
        let split = columns == 1 ? heights.count : Self.split(heights.map { $0 + lineSpacing })
        var y: CGFloat = 0
        return heights.enumerated().map { index, height in
            if index == split { y = 0 }
            defer { y += height + lineSpacing }
            return CGRect(x: index < split ? 0 : column + gap, y: y, width: column, height: height)
        }
    }
}
