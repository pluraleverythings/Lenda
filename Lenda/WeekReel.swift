import SwiftUI

/// The weeks below each other, one to a page. It shares its place with the days, so switching
/// between the two stays on the same date.
struct WeekReel: View, Equatable {
    @ObservedObject var store: CalendarStore
    let week: Int
    let showsWeekend: Bool
    /// Everything in writing too, under dials that make room for it.
    let showsList: Bool
    /// Goes up each time the list has to return to now.
    let homing: Int
    /// A day the list has to go to instead.
    let picked: Date?
    /// Set while it shows that there is more below.
    let nudged: Bool
    /// To another week.
    let turn: (Int) -> Void
    /// To this far between two weeks, and whether it rests there.
    let swiped: (Double, Bool) -> Void
    let open: (DayBucket) -> Void
    /// Back to the days.
    let leave: () -> Void
    /// Swiped the way that has nothing.
    let stray: () -> Void

    @Environment(\.isInSight) private var isInSight
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    nonisolated static func == (old: Self, new: Self) -> Bool {
        old.week == new.week && old.showsWeekend == new.showsWeekend && old.showsList == new.showsList && old.homing == new.homing && old.picked == new.picked && old.nudged == new.nudged
    }

    var body: some View {
        GeometryReader { proxy in
            let height = proxy.size.height + proxy.safeAreaInsets.bottom    // on under the home indicator
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(store.weekIndices, id: \.self) { index in
                        // Pages that were passed stay, so only those near have content.
                        Color.clear.frame(width: proxy.size.width, height: height).overlay {
                            if abs(index - week) <= 1 {
                                WeekPage(store: store, index: index, showsWeekend: showsWeekend, showsList: showsList, homing: homing,
                                         picked: picked, bottomInset: proxy.safeAreaInsets.bottom, open: open)
                            }
                        }
                        .clipped()
                        .environment(\.isInSight, isInSight && index == week)    // or VoiceOver would read on into the next
                    }
                }
                .scrollTargetLayout()
                .background { PageReader { swiped(Double(store.weekIndices.lowerBound) + $0, $1) } }
                .background { SwipeReader(edge: .trailing, action: leave) }
                .background { SwipeReader(edge: .leading, action: stray) }
                // Up a little and back, so that the next week looks in.
                .keyframeAnimator(initialValue: 0.0, trigger: nudged && !reduceMotion) { weeks, lift in
                    weeks.offset(y: -lift)
                } keyframes: { _ in
                    let lift = nudged && !reduceMotion ? 110.0 : 0
                    CubicKeyframe(lift, duration: 0.35)
                    LinearKeyframe(lift, duration: 0.35)
                    SpringKeyframe(0, duration: 0.6, spring: .bouncy)
                }
            }
            .scrollTargetBehavior(.paging)
            .scrollPosition(id: Binding { week } set: { if let next = $0, next != week { turn(next) } })
            .scrollIndicators(.hidden)
            .frame(height: height)
            .ignoresSafeArea(edges: .bottom)
        }
    }
}

/// A week at a glance: a dial for each day on one scale, with what is on it written there. If
/// asked, over a list of everything on them, which opens at the present.
private struct WeekPage: View {
    @ObservedObject var store: CalendarStore
    let index: Int
    let showsWeekend: Bool
    let showsList: Bool
    let homing: Int
    let picked: Date?
    let bottomInset: CGFloat
    let open: (DayBucket) -> Void

    @Environment(\.isInSight) private var isInSight
    @Environment(\.locale) private var locale
    @Environment(\.legibilityWeight) private var legibilityWeight
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Tapped on a dial, and where that is.
    @State private var opened: DayEvent?
    @State private var openedFrame = CGRect.zero

    private static let padding = DR.horizontalPadding
    /// Between two dials, where the hand's tip fits.
    private static let gap: CGFloat = 5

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
                // By themselves the dials take all there is, clear of the knob and the keys.
                let width = showsList ? proxy.size.width / (isLow ? 2 : 1) : proxy.size.width - (isLow ? Knob.outer : 0)
                let height = isLow ? proxy.size.height - bottomInset - (showsList ? 10 : 60)
                    : showsList ? min(360, max(230, proxy.size.height * 0.42)) : proxy.size.height - Knob.outer - 6
                let inner = width - 2 * Self.padding
                let count = CGFloat(max(1, week.days.count))
                let track = (inner - DayDial.lettering - Self.gap * (count - 1)) / count
                layout {
                    dials(week, track: track, now: now)
                        .padding(.horizontal, Self.padding)
                        .frame(width: width, height: height)
                        .padding(.top, isLow ? 10 : 0)
                    if showsList {
                        if !isLow { DR.rule.frame(height: DR.hairline).padding(.bottom, -10) }
                        list(week, now: now)
                    }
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
                        WrittenDay(day: day, events: events, next: week.next, knowledge: store.knowledge, today: store.today, now: now) { open(day) }
                    }
                }
                .padding(.horizontal, Self.padding)
                .padding(.vertical, 12)
            }
            .safeAreaPadding(.bottom, Knob.outer)    // clear of the knob and the keys
            .scrollIndicators(.hidden)
            .accessibilityHidden(!isInSight)    // here, because set further out it would show the dials
            .onAppear { home(scroller, week) }
            .onChange(of: picked) { if picked != nil { home(scroller, week) } }
            .onChange(of: homing) { withAnimation(reduceMotion ? nil : .snappy) { home(scroller, week) } }
        }
    }

    /// With today out of sight, what comes next is the closest there is.
    private func home(_ scroller: ScrollViewProxy, _ week: Week) {
        if let picked, let day = week.days.first(where: { $0.date <= picked && picked < $0.interval.end }) {
            scroller.scrollTo(day.id, anchor: .top)
        } else if week.days.contains(where: { $0.date == store.today }) {
            scroller.scrollTo(NowMarker.anchorID, anchor: .center)
        } else if let next = week.next {
            scroller.scrollTo(next.id, anchor: .center)
        }
    }

    /// Whether the dials do. The list says the same, and more of it. What they say is only there
    /// then, because elements with a label of their own don't heed being hidden.
    private var speaks: Bool { isInSight && !showsList }

    private func dials(_ week: Week, track: CGFloat, now: Date) -> some View {
        let shape = WeekShape(week: week, left: DayDial.lettering, track: track, gap: Self.gap, hasTitles: !showsList)
        // One for the whole page, that has room for most words.
        let titleSize: CGFloat = track > 50 ? 10 : 9
        let minute = Date(timeIntervalSinceReferenceDate: (now.timeIntervalSinceReferenceDate / 60).rounded(.down) * 60)
        return VStack(spacing: 6) {
            columns(week, track: track) { day in
                Button { open(day) } label: { head(day).frame(maxWidth: .infinity).contentShape(Rectangle()) }
                    .buttonStyle(.plain)
            }
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)    // as large as a column has room for, like the titles
            .accessibilityHidden(true)
            .overlay { if speaks { columns(week, track: track, content: { spokenHead($0, week) }).allowsHitTesting(false) } }
            VStack(spacing: 0) {
                if !week.spans.isEmpty {
                    Canvas { context, _ in
                        for (event, bar) in shape.bars {
                            let isWritten = bar.height > WeekShape.thin
                            if let ink = event.ink, isWritten {
                                InkDrop.draw(ink, in: bar.insetBy(dx: 0, dy: 1), context)
                                continue
                            }
                            let line = isWritten ? CGRect(x: bar.minX, y: bar.maxY - 2, width: bar.width, height: 2) : bar
                            // Broken where it isn't sure, most of all until it is answered.
                            let dash: [CGFloat] = event.answer == .maybe ? [6, 3] : event.isUnsure ? [2, 3] : []
                            context.stroke(Path { $0.move(to: CGPoint(x: line.minX, y: line.midY)); $0.addLine(to: CGPoint(x: line.maxX, y: line.midY)) },
                                           with: .color(event.color.opacity(event.ink.map(Galendar.strength) ?? (event.isOver(at: now) ? 0.5 : 1))), style: StrokeStyle(lineWidth: line.height, dash: dash))
                            // In grey, because what has an hour comes first.
                            if isWritten { context.write(event.title, titleSize, in: CGRect(x: bar.minX + 1, y: bar.minY, width: bar.width - 1, height: bar.height - 2), DR.inkSecondary, isCrossedOut: event.isDeclined) }
                        }
                    }
                    .frame(height: shape.barsHeight)
                }
                HStack(spacing: 0) {
                    ForEach(week.days) { day in
                        let gutter = day.id == week.days.first?.id ? DayDial.lettering : Self.gap
                        DayDial(day: day, strip: week.strip(for: day), calendar: store.calendar, now: minute,
                                outline: store.outline.flatMap { $0.start < day.interval.end && $0.end > day.interval.start ? $0 : nil },
                                width: gutter + track, gutter: gutter, titleSize: titleSize, place: .week)
                            .equatable()    // or every turn of a page would draw three weeks again
                            .overlay {
                                if day.date == store.today {
                                    NowHand(now: now, place: week.strip(for: day).fraction, track: gutter...gutter + track, width: 4)
                                }
                            }
                    }
                }
            }
            // Any larger, and there would be one letter to a line. A finger that rests shows it all.
            .dynamicTypeSize(...(track > 50 ? DynamicTypeSize.xxLarge : .xLarge))
            .overlay {
                EventFinder(tapped: { point, height in
                    if let found = shape.find(point, height: height, now: now, knowledge: store.knowledge), let event = found.event {
                        openedFrame = found.frame
                        opened = event
                    } else if let day = shape.day(at: point) {
                        open(day)
                    }
                }) {
                    shape.find($0, height: $1, now: now, knowledge: store.knowledge)
                } sketch: {
                    shape.sketch(at: $0, height: $1)
                } move: {
                    shape.move($0, to: $1, grip: $2, height: $3)
                }
                .modifier(EventDetail(event: $opened, anchor: .rect(openedFrame)))
                .accessibilityHidden(true)
            }
            .overlay { if speaks { spoken(shape, now: now) } }
        }
        .background {
            columns(week, track: track) { day in
                if day.date == store.today {
                    RoundedRectangle(cornerRadius: 8).fill(DR.today).padding(.horizontal, -Self.gap / 2).padding(.vertical, -4)
                } else {
                    Color.clear
                }
            }
        }
    }

    private func spokenHead(_ day: DayBucket, _ week: Week) -> some View {
        // Spoken in full on the first of its days.
        let running = week.spans.map(\.event).filter { $0.day.start < day.date && $0.end > day.date }.map(\.title).joined(separator: ", ")
        return Color.clear.accessibilityElement()
            .accessibilityAddTraits([.isHeader, .isButton])
            .accessibilityLabel(day.date.formatted(date: .complete, time: .omitted))
            .accessibilityValue([day.date == store.today ? String(localized: "Today") : nil, day.events.isEmpty ? store.knowledge.spoken : nil,
                                 running.isEmpty ? nil : String(localized: "Continuing: \(running)")]
                .compactMap { $0 }.joined(separator: ", "))
            .accessibilityHint("Opens the day")
            .accessibilityAction { open(day) }
    }

    /// Each event in its place, for those who can't see what is drawn there.
    private func spoken(_ shape: WeekShape, now: Date) -> some View {
        GeometryReader { proxy in
            Color.clear.accessibilityChildren {
                ZStack(alignment: .topLeading) {
                    ForEach(shape.events(height: proxy.size.height), id: \.event.id) { event, frame in
                        Color.clear.frame(width: frame.width, height: frame.height).offset(x: frame.minX, y: frame.minY)
                            .accessibilityElement()
                            .accessibilityLabel(event.spoken(event.relation(to: now, next: shape.week.next)))
                            .accessibilityValue(event.day.start.formatted(.dateTime.weekday(.wide)))
                            .accessibilityAddTraits(.isButton)
                            .accessibilityAction { (openedFrame, opened) = (frame, event) }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .allowsHitTesting(false)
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
            ScaledDate(date: day.date)
                .foregroundStyle(isToday ? DR.accentInk : isPast ? DR.inkSecondary : DR.ink)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
    }
}

/// Scaled in here, so that it heeds the limit set around it.
private struct ScaledDate: View {
    let date: Date
    @ScaledMetric(relativeTo: .title3) private var size: CGFloat = 24
    var body: some View { DR.numeral(date, size) }
}

/// Where everything is on a week's dials, for drawing it and for finding it under a finger.
struct WeekShape {
    let week: Week
    /// Room before the first track.
    let left: CGFloat
    let track: CGFloat
    let gap: CGFloat
    /// Leaves room to write what the whole-day events are.
    var hasTitles = false

    /// The most a whole-day event takes that is only a line.
    static let thin: CGFloat = 4.5
    /// Of the lines, how many are written. Many would leave too little for the dials.
    private var written: Int { !hasTitles ? 0 : lines <= 5 ? lines : 3 }
    /// Many whole-day events get thinner, so that they don't push the dials down.
    private var thin: CGFloat { min(Self.thin, 36 / CGFloat(max(1, lines - written))) }
    private func top(ofLine line: Int) -> CGFloat { CGFloat(min(line, written)) * 17 + CGFloat(max(0, line - written)) * thin }
    private var lines: Int { (week.spans.map(\.line).max() ?? -1) + 1 }
    /// With the space under them.
    var barsHeight: CGFloat { week.spans.isEmpty ? 0 : top(ofLine: lines) + 6 }

    private func x(_ column: Int) -> CGFloat { left + CGFloat(column) * (track + gap) }

    var bars: [(event: DayEvent, bar: CGRect)] {
        week.spans.map { span in
            let start = x(span.columns.lowerBound)
            return (span.event, CGRect(x: start, y: top(ofLine: span.line),
                                       width: x(span.columns.upperBound) + track - start, height: span.line < written ? 16 : thin * 2 / 3))
        }
    }

    /// All there are and where, day by day.
    func events(height: CGFloat) -> [(event: DayEvent, frame: CGRect)] {
        let bars = bars
        return week.days.indices.flatMap { column in
            bars.filter { $0.event.day == week.days[column].interval }.map { ($0.event, $0.bar) }
                + dial(column, height: height).events.compactMap { found in found.event.map { ($0, found.frame) } }
        }
    }

    /// The day in the column at or nearest to a point.
    func day(at point: CGPoint) -> DayBucket? {
        guard !week.days.isEmpty else { return nil }
        return week.days[min(max(0, Int((point.x - left + gap / 2) / (track + gap))), week.days.count - 1)]
    }

    private func dial(_ column: Int, height: CGFloat) -> DialShape {
        let day = week.days[column]
        return DialShape(day: day, strip: week.strip(for: day),
                         frame: CGRect(x: x(column), y: barsHeight, width: track, height: height - barsHeight))
    }

    /// What is under a finger: an event, or else free time.
    func find(_ point: CGPoint, height: CGFloat, now: Date, knowledge: Knowledge) -> Found? {
        let dials = week.days.indices.map { dial($0, height: height) }
        if let event = Found.nearest(to: point, in: bars.map { .event($0.event, $0.bar) } + dials.flatMap(\.events)) { return event }
        guard knowledge == .all, let day = day(at: point) else { return nil }
        return dials.first { $0.day.id == day.id }?.freeTime(at: point, now: now)
    }

    func sketch(at point: CGPoint, height: CGFloat) -> Found? {
        let day = day(at: point)
        return week.days.firstIndex { $0.id == day?.id }.flatMap { dial($0, height: height).sketch(at: point) }
    }

    func move(_ event: DayEvent, to finger: CGPoint, grip: CGFloat, height: CGFloat) -> Found? {
        let day = day(at: finger)
        return week.days.firstIndex { $0.id == day?.id }.flatMap { dial($0, height: height).move(event, to: finger, grip: grip) }
    }
}

/// One dial of them, or the only one.
struct DialShape {
    let day: DayBucket
    let strip: DayStrip
    let frame: CGRect

    var events: [Found] { DayDial.bands(of: day, on: strip, in: frame).map { .event($0.event, $0.band) } }

    func freeTime(at point: CGPoint, now: Date) -> Found? {
        guard frame.minY...frame.maxY ~= point.y, let free = FreeTime(around: date(at: point), in: day, now: now) else { return nil }
        return .free(free, band(free.start, free.end))
    }

    /// An event of an hour from the nearest quarter on, or up to what comes next. Nil well off the
    /// dial, which is the way to think better of it.
    func sketch(at point: CGPoint) -> Found? {
        guard isNear(point) else { return nil }
        let start = quarter(at: point.y)
        let next = day.busy.map(\.start).filter { $0 > start }.min() ?? .distantFuture
        let end = max(start + Self.quarter, min(start + 3600, next))
        return .new(Slot(start: start, end: end), band(start, end))
    }

    /// An event under a finger that has hold of it that far from its top. In its own place it keeps
    /// its own time, which need not be on a quarter.
    func move(_ event: DayEvent, to finger: CGPoint, grip: CGFloat) -> Found? {
        guard isNear(finger) else { return nil }
        let isBack = abs(date(at: CGPoint(x: finger.x, y: finger.y - grip)).timeIntervalSince(event.start)) < Self.quarter / 2
        let start = isBack ? event.start : quarter(at: finger.y - grip)
        let slot = Slot(start: start, end: start + event.end.timeIntervalSince(event.start))
        var band = band(slot.start, slot.end)
        band.size.height = max(6, band.height)
        return .moved(event, slot, band)
    }

    private static let quarter = 900.0

    private func isNear(_ finger: CGPoint) -> Bool { frame.insetBy(dx: -44, dy: -24).contains(finger) }

    /// The nearest one on the dial.
    private func quarter(at y: CGFloat) -> Date {
        let nearest = (date(at: CGPoint(x: 0, y: y)).timeIntervalSinceReferenceDate / Self.quarter).rounded() * Self.quarter
        return min(strip.window.end - Self.quarter, max(strip.window.start, Date(timeIntervalSinceReferenceDate: nearest)))
    }

    private func date(at point: CGPoint) -> Date {
        strip.window.start + Double((point.y - frame.minY) / frame.height) * strip.window.duration
    }

    private func band(_ start: Date, _ end: Date) -> CGRect {
        let top = CGFloat(strip.fraction(start)) * frame.height, bottom = CGFloat(strip.fraction(end)) * frame.height
        return CGRect(x: frame.minX, y: frame.minY + top, width: frame.width, height: bottom - top)
    }
}

/// What a finger on a dial can be over.
enum Found {
    case event(DayEvent, CGRect)
    case free(FreeTime, CGRect)
    /// Not there yet.
    case new(Slot, CGRect)
    /// Picked up, and where it would go.
    case moved(DayEvent, Slot, CGRect)

    var frame: CGRect {
        switch self { case .event(_, let frame), .free(_, let frame), .new(_, let frame), .moved(_, _, let frame): frame }
    }

    var event: DayEvent? { if case .event(let event, _) = self { event } else { nil } }
    var slot: Slot? { if case .new(let slot, _) = self { slot } else { nil } }

    /// Tells one from another, for the click between them.
    var id: String {
        switch self {
        case .event(let event, _): event.id
        case .free(let free, _): "\(free.end)"    // the start of today's moves with now
        case .new(let slot, _): "new \(slot.start)"
        case .moved(_, let slot, _): "moved \(slot.start)"
        }
    }

    /// Or a near miss: a short event is thinner than a finger can aim.
    static func nearest(to point: CGPoint, in all: [Found]) -> Found? {
        func distance(_ frame: CGRect) -> CGFloat {
            hypot(max(frame.minX - point.x, 0, point.x - frame.maxX), max(frame.minY - point.y, 0, point.y - frame.maxY))
        }
        // The last of the nearest is the one on top, and what was declined is under the rest.
        let all = all.filter { $0.event?.isDeclined == true } + all.filter { $0.event?.isDeclined != true }
        return all.reversed().min { distance($0.frame) < distance($1.frame) }.flatMap { distance($0.frame) <= 8 ? $0 : nil }
    }
}

/// Names what is under a finger that rests on the dials or slides over them. One that keeps still
/// where it began to picks up the event there, to be dropped at another time. With nothing on
/// there it sketches a new one: it slides to its time and is written once the finger lifts.
struct EventFinder: View {
    /// Of the part that feels the finger, from the left. All of it by default.
    var width: CGFloat?
    /// All of these for a point, and the height there is.
    var tapped: (CGPoint, CGFloat) -> Void = { _, _ in }
    let find: (CGPoint, CGFloat) -> Found?
    let sketch: (CGPoint, CGFloat) -> Found?
    /// An event, the finger, how far that is from the event's top, and the height.
    let move: (DayEvent, CGPoint, CGFloat, CGFloat) -> Found?

    @EnvironmentObject private var store: CalendarStore
    @State private var finger: CGPoint?
    /// Where the hold began, until it moves from there.
    @State private var rest: CGPoint?
    @State private var isSketching = false
    /// What was picked up.
    @State private var held: Held?

    struct Held {
        let event: DayEvent, grip: Grip
        let from: CGPoint
        /// How far that is from the event's top.
        let offset: CGFloat
        /// It stays put until the finger clearly moves, or one that only reads its name would move it.
        private(set) var isLoose = false

        mutating func follow(_ finger: CGPoint) { if hypot(finger.x - from.x, finger.y - from.y) > 10 { isLoose = true } }
    }

    private func found(_ height: CGFloat) -> Found? {
        guard let finger else { return nil }
        if let held { return move(held.event, held.isLoose ? finger : held.from, held.offset, height) }
        return isSketching ? sketch(finger, height) : find(finger, height)
    }

    var body: some View {
        GeometryReader { proxy in
            let found = found(proxy.size.height)
            TouchReader(tapped: { tapped($0, proxy.size.height) }, held: { point in
                if finger == nil { rest = point }
                if let from = rest, point.map({ hypot($0.x - from.x, $0.y - from.y) > 8 }) ?? true { rest = nil }
                if let point { held?.follow(point) }
                finger = point
                if point == nil { (isSketching, held) = (false, nil) }
            }, lifted: {
                if let slot = found?.slot { store.wanted = slot }
                if let held, held.isLoose, case .moved(let event, let slot, _) = found { store.drop(event, at: slot, held.grip) }
            })
                .frame(width: width)
                .task(id: rest) {
                    guard let rest else { return }
                    try? await Task.sleep(for: .seconds(0.45))
                    guard self.rest == rest else { return }
                    guard case .event(let event, let frame) = find(rest, proxy.size.height) else { return isSketching = true }
                    if let grip = store.grip(on: event) { held = Held(event: event, grip: grip, from: rest, offset: rest.y - frame.minY) }
                }
                .overlay(alignment: .topLeading) {
                    if let found {
                        let isDashed = found.event == nil && held == nil, isNew = found.slot != nil
                        RoundedRectangle(cornerRadius: 2)
                            .stroke(isNew ? DR.accent : isDashed ? DR.inkSecondary : DR.ink, style: StrokeStyle(lineWidth: 2, dash: isDashed ? [4, 2.5] : []))
                            .background { if isNew { DR.key.opacity(0.85) } else if let held { held.event.color } }
                            .frame(width: found.frame.width, height: found.frame.height)
                            .offset(x: found.frame.minX, y: found.frame.minY)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(alignment: .topLeading) {
                    if let found, let finger {
                        // Above the finger that would cover it, but not off the page.
                        let top = found.event == nil ? finger.y - 28 : min(found.frame.minY, finger.y - 28)
                        Tip(found: found)
                            .visualEffect { tip, own in
                                tip.offset(x: min(max(0, finger.x - own.size.width / 2), proxy.size.width - own.size.width),
                                           y: max(-44, top - own.size.height - 8))
                            }
                            .allowsHitTesting(false)
                    }
                }
                .sensoryFeedback(trigger: found?.id) { _, new in
                    new == nil ? nil : found?.event != nil || isSketching || held != nil ? .selection : .impact(flexibility: .soft, intensity: 0.5)
                }
                .sensoryFeedback(.impact(weight: .medium), trigger: isSketching || held != nil) { $1 }
        }
    }
}

private struct Tip: View {
    let found: Found

    var body: some View {
        HStack(spacing: 8) {
            switch found {
            case .event(let event, _):
                Capsule().fill(event.color).frame(width: 4)
                lines(event.title, event.spanText)
            case .free(let free, _):
                lines(free.title, free.detail)
            case .new(let slot, _):
                lines("\(slot.start.formatted(.clockTime))–\(slot.end.formatted(.clockTime))", String(localized: "New event"))
            case .moved(let event, let slot, _):
                Capsule().fill(event.color).frame(width: 4)
                let day = event.day.contains(slot.start) ? "" : slot.start.formatted(.dateTime.weekday(.abbreviated).day()) + ", "
                let time = "\(day)\(slot.start.formatted(.clockTime))–\(slot.end.formatted(.clockTime))"
                // Picked up, or on its way.
                if slot.start == event.start { lines(String(localized: "Move \(event.title)"), time) } else { lines(String(localized: "Move to \(time)"), event.title) }
            }
        }
        .dynamicTypeSize(...DR.largestLabel)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background { RoundedRectangle(cornerRadius: 10).fill(DR.key).shadow(color: .black.opacity(0.3), radius: 5, y: 1) }
    }

    private func lines(_ title: String, _ detail: String?) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(DR.type(.subheadline, .bold)).foregroundStyle(DR.ink).lineLimit(2)
            if let detail { Text(detail).font(DR.type(.caption)).foregroundStyle(DR.inkSecondary).lineLimit(1) }
        }
    }
}

/// UIKit's recognisers, because they settle with the scroll view's which one a touch is for: a
/// swipe turns the page, and once a finger has rested the page stays.
private struct TouchReader: UIViewRepresentable {
    let tapped: (CGPoint) -> Void
    /// Where the finger is, and nil when it lifts.
    let held: (CGPoint?) -> Void
    /// By itself, before that. Not when something else took the touch away.
    let lifted: () -> Void

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.addGestureRecognizer(UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tap)))
        let hold = UILongPressGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.hold))
        hold.minimumPressDuration = 0.15
        hold.allowableMovement = .greatestFiniteMagnitude    // up or down at once is a hold too
        view.addGestureRecognizer(hold)
        return view
    }

    func updateUIView(_ view: UIView, context: Context) { context.coordinator.reader = self }
    func makeCoordinator() -> Coordinator { Coordinator(reader: self) }

    @MainActor
    final class Coordinator: NSObject {
        var reader: TouchReader
        init(reader: TouchReader) { self.reader = reader }

        @objc func tap(_ tap: UITapGestureRecognizer) { reader.tapped(tap.location(in: tap.view)) }

        @objc func hold(_ hold: UILongPressGestureRecognizer) {
            let isDown = hold.state == .began || hold.state == .changed
            if hold.state == .ended { reader.lifted() }
            reader.held(isDown ? hold.location(in: hold.view) : nil)
        }
    }
}

/// A day of the week as text: its date, then what starts on it.
private struct WrittenDay: View {
    let day: DayBucket
    let events: [DayEvent]
    /// What the week is waiting for, which may be on another day.
    let next: DayEvent?
    let knowledge: Knowledge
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
                        if day.date >= today, let note = knowledge.note { Text(note).foregroundStyle(DR.inkSecondary) }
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
            .accessibilityValue([isToday ? String(localized: "Today") : nil, day.events.isEmpty ? knowledge.spoken : nil,
                                 running.isEmpty ? nil : String(localized: "Continuing: \(running)")]
                .compactMap { $0 }.joined(separator: ", "))
            .accessibilityHint("Opens the day")

            if !wholeDay.isEmpty {
                WholeDayBadges(events: wholeDay, size: .plain) { $0.isOver(at: now) }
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
        let isPast = event.isOver(at: now)
        let isNext = event.id == next?.id
        return EventButton(event: event, relation: event.relation(to: now, next: next), gap: Self.gap) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                TimeBadge(event: event, size: .plain)
                VStack(alignment: .leading, spacing: 1) {
                    event.marked.font(DR.type(isNext ? .headline : .footnote)).lineLimit(2)
                    if isNext, let detail = event.detailText {
                        Text(detail).font(DR.type(.caption)).foregroundStyle(DR.inkSecondary).lineLimit(1)
                    }
                }
                if isNext {
                    Spacer(minLength: 4)
                    Text(event.wait(from: now)).font(DR.type(.footnote, .bold)).foregroundStyle(DR.accentInk).fixedSize()
                        .rolls(event.start.timeIntervalSince(now))
                }
            }
            .foregroundStyle(isPast || event.isDeclined ? DR.inkSecondary : DR.ink)
            .multilineTextAlignment(.leading)
            .padding(.leading, 8)
            .padding(.trailing, isNext ? 10 : 0)
            .padding(.vertical, isNext ? 8 : 0)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .leading) { if !isNext { event.bar(isPast: isPast).frame(width: 4) } }
            // On a key of its own, like the times in the day view.
            .background { if isNext { BadgeShape(color: event.color, answer: event.answer, gap: 0) } }
        }
        .id(event.id)
    }
}
