import SwiftUI

/// The weeks side by side, one to a page. It shares its place with the days, so switching
/// between the two stays on the same date.
struct WeekReel: View, Equatable {
    @ObservedObject var store: CalendarStore
    let week: Int
    let showsWeekend: Bool
    /// Goes up each time the list has to return to now.
    let homing: Int
    /// To another week.
    let turn: (Int) -> Void
    let open: (DayBucket) -> Void

    nonisolated static func == (old: Self, new: Self) -> Bool {
        old.week == new.week && old.showsWeekend == new.showsWeekend && old.homing == new.homing
    }

    var body: some View {
        GeometryReader { proxy in
            TabView(selection: Binding { week } set: { if $0 != week { turn($0) } }) {
                ForEach(store.weekIndices, id: \.self) { index in
                    // The pager works out every page there is, seen or not, each time one changes,
                    // so only those near have content. That goes inside a page that stays: one
                    // that is swapped for another during a swipe makes the pager skip a week.
                    Color.clear.overlay {
                        if abs(index - week) <= 1 {
                            WeekPage(store: store, index: index, showsWeekend: showsWeekend, homing: homing,
                                     bottomInset: proxy.safeAreaInsets.bottom, open: open)
                        }
                    }
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .ignoresSafeArea(edges: .bottom)    // text runs on under the home indicator
        }
    }
}

/// A week at a glance: a dial for each day on one scale, which stays, over a list of
/// everything on them. This week's list opens at the present.
private struct WeekPage: View {
    @ObservedObject var store: CalendarStore
    let index: Int
    let showsWeekend: Bool
    let homing: Int
    let bottomInset: CGFloat
    let open: (DayBucket) -> Void

    @Environment(\.isInSight) private var isInSight
    @Environment(\.locale) private var locale
    @Environment(\.legibilityWeight) private var legibilityWeight
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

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
                // A phone on its side has no height to share, so there the list goes beside the dials.
                let isLow = proxy.size.height < DR.lowPage
                let layout = isLow ? AnyLayout(HStackLayout(alignment: .top, spacing: 0)) : AnyLayout(VStackLayout(spacing: 10))
                let inner = proxy.size.width / (isLow ? 2 : 1) - 2 * Self.padding
                let count = CGFloat(max(1, week.days.count))
                let track = (inner - DayDial.lettering - Self.gap * (count - 1)) / count
                layout {
                    dials(week, track: track, now: now)
                        .padding(.horizontal, Self.padding)
                        .frame(height: isLow ? proxy.size.height - bottomInset - 10 : min(360, max(230, proxy.size.height * 0.42)))
                        .padding(.top, isLow ? 10 : 0)
                    if !isLow { DR.rule.frame(height: DR.hairline).padding(.bottom, -10) }
                    list(week, now: now)
                }
            }
        }
        // Times read these settings directly, so they are built anew.
        .id("\(locale.uses24HourClock) \(String(describing: legibilityWeight))")
    }

    private func list(_ week: Week, now: Date) -> some View {
        ScrollViewReader { scroller in
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(Array(zip(week.days, week.entries)), id: \.0.id) { day, events in
                        WrittenDay(day: day, events: events, next: week.next, today: store.today, now: now) { open(day) }
                    }
                }
                .padding(.horizontal, Self.padding)
                .padding(.vertical, 12)
            }
            .safeAreaPadding(.bottom, Knob.outer)    // clear of the knob and the keys
            .scrollIndicators(.hidden)
            .accessibilityHidden(!isInSight)    // here, because set further out it would show the dials
            .onAppear { home(scroller, week) }
            .onChange(of: homing) { withAnimation(reduceMotion ? nil : .snappy) { home(scroller, week) } }
        }
    }

    /// With today out of sight, what comes next is the closest there is.
    private func home(_ scroller: ScrollViewProxy, _ week: Week) {
        if week.days.contains(where: { $0.date == store.today }) {
            scroller.scrollTo(NowMarker.anchorID, anchor: .center)
        } else if let next = week.next {
            scroller.scrollTo(next.id, anchor: .center)
        }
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

/// A day of the week as text: its date, then what starts on it.
private struct WrittenDay: View {
    let day: DayBucket
    let events: [DayEvent]
    /// What the week is waiting for, which may be on another day.
    let next: DayEvent?
    let today: Date
    let now: Date
    let open: () -> Void

    private static let gap: CGFloat = 8
    private var isToday: Bool { day.date == today }

    var body: some View {
        let wholeDay = events.filter(\.coversDay)
        let timed = events.filter { !$0.coversDay }
        // Written under an earlier day.
        let running = day.events.filter { !events.contains($0) }.map(\.title).joined(separator: ", ")
        VStack(alignment: .leading, spacing: Self.gap) {
            Button(action: open) {
                HStack(spacing: 4) {
                    Text(day.date.formatted(.dateTime.weekday(.abbreviated)).lowercased())
                        .foregroundStyle(isToday ? DR.accentInk : DR.inkSecondary)
                    Text(day.date.formatted(.dateTime.day())).fontWeight(.bold)
                        .foregroundStyle(isToday ? DR.accentInk : day.date < today ? DR.inkSecondary : DR.ink)
                    if day.events.isEmpty {
                        Text("Nothing on").foregroundStyle(DR.inkSecondary)
                    } else if events.isEmpty {
                        Text("→ \(running)").foregroundStyle(DR.inkSecondary).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .font(DR.type(.footnote))
                .contentShape(Rectangle().inset(by: -6))
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits([.isHeader, .isButton])
            .accessibilityLabel(day.date.formatted(date: .complete, time: .omitted))
            .accessibilityValue([isToday ? "Today" : nil, day.events.isEmpty ? "No events" : nil,
                                 running.isEmpty ? nil : "Continuing: \(running)"]
                .compactMap { $0 }.joined(separator: ", "))
            .accessibilityHint("Opens the day")

            if !wholeDay.isEmpty {
                WholeDayBadges(events: wholeDay, size: .plain) { $0.end <= now }
            }
            let upcoming = isToday ? timed.first { $0.start > now }?.id : nil
            ForEach(timed) { event in
                if event.id == upcoming { marker }
                line(event)
            }
            if isToday, upcoming == nil { marker }
        }
    }

    private var marker: some View { NowMarker(now: now).id(NowMarker.anchorID) }

    private func line(_ event: DayEvent) -> some View {
        let isPast = event.end <= now
        let isNext = event.id == next?.id
        return EventButton(event: event, relation: isNext ? String(localized: "next, \(event.wait(from: now))") : nil, gap: Self.gap) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                TimeBadge(event: event, size: .plain)
                VStack(alignment: .leading, spacing: 1) {
                    Text(event.title).font(DR.type(isNext ? .headline : .footnote)).lineLimit(2)
                    if isNext, let detail = event.detailText {
                        Text(detail).font(DR.type(.caption)).foregroundStyle(DR.inkSecondary).lineLimit(1)
                    }
                }
                if isNext {
                    Spacer(minLength: 4)
                    Text(event.wait(from: now)).font(DR.type(.footnote, .bold)).foregroundStyle(DR.accentInk).fixedSize()
                }
            }
            .foregroundStyle(isPast ? DR.inkSecondary : DR.ink)
            .multilineTextAlignment(.leading)
            .padding(.leading, 8)
            .padding(.trailing, isNext ? 10 : 0)
            .padding(.vertical, isNext ? 8 : 0)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .leading) { if !isNext { event.color.opacity(isPast ? 0.5 : 1).frame(width: 4) } }
            // On a key of its own, like the times in the day view.
            .background { if isNext { BadgeShape(color: event.color, gap: 0) } }
        }
        .id(event.id)
    }
}
