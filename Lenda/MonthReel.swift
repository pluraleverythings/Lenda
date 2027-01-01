import SwiftUI

/// The months below each other, one to a page. A day that is opened grows out of its place, and
/// lies over the month with all it can do in the day view.
struct MonthReel: View, Equatable {
    @ObservedObject var store: CalendarStore
    let reel: Reel
    let month: Int
    /// Whether the day the reel is at lies open.
    let isOpen: Bool
    /// Set while it shows that there is more below.
    let nudged: Bool
    /// To another month.
    let turn: (Int) -> Void
    /// To this far between two months, and whether it rests there.
    let swiped: (Double, Bool) -> Void
    let open: (DayBucket) -> Void
    let close: () -> Void
    /// Back to the weeks.
    let leave: () -> Void
    /// Swiped the way that has nothing.
    let stray: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isInSight) private var isInSight
    /// Counts the days opened, each of which is a card of its own.
    @State private var opened = 0
    /// Still there while it shrinks.
    @State private var hasCard = false

    nonisolated static func == (old: Self, new: Self) -> Bool { old.month == new.month && old.isOpen == new.isOpen && old.nudged == new.nudged }

    var body: some View {
        // Read out here: when only the reader below does so, a change of them can go unnoticed.
        let card = hasCard ? opened : nil
        return GeometryReader { proxy in
            let size = CGSize(width: proxy.size.width, height: proxy.size.height + proxy.safeAreaInsets.bottom)
            Pages(indices: store.monthIndices, page: month, nudged: nudged, turn: turn, swiped: swiped, leave: leave, stray: stray) { index, bottomInset in
                MonthPage(store: store, reel: reel, index: index, bottomInset: bottomInset, open: open).equatable()
                    // Closer to the day, as it comes closer itself. Only what is on the page, because
                    // the pages would be measured anew and lose their place.
                    .scaleEffect(isOpen && !reduceMotion ? 1.04 : 1, anchor: anchor(in: size, proxy.safeAreaInsets.bottom))
                    .animation(.spring(duration: 0.42, bounce: 0), value: isOpen)
            }
            .environment(\.isInSight, isInSight && !isOpen)
            .allowsHitTesting(!isOpen)
            .overlay(alignment: .topLeading) { if !isOpen { sketch(in: size, proxy.safeAreaInsets.bottom) } }
            .overlay(alignment: .topLeading) {
                if let card {
                    DayCard(store: store, reel: reel, month: month, size: size, bottomInset: proxy.safeAreaInsets.bottom, isOpen: isOpen, close: close) { if opened == card { hasCard = false } }    // by now there may be another
                        .frame(width: size.width, height: size.height)
                        .id(card)
                }
            }
        }
        .onChange(of: isOpen) { _, isOpen in
            guard isOpen else { return }
            opened += 1
            hasCard = true
        }
        .sensoryFeedback(.impact(flexibility: .soft), trigger: isOpen) { $1 }
    }

    /// An event being written, on its day.
    @ViewBuilder
    private func sketch(in size: CGSize, _ bottomInset: CGFloat) -> some View {
        if let outline = store.outline, let place = MonthPage.shape(store, month, in: size, bottomInset).place(of: Slot(start: outline.start, end: outline.end)) {
            RoundedRectangle(cornerRadius: 2).fill(outline.color.opacity(0.3))
                .overlay { RoundedRectangle(cornerRadius: 2).strokeBorder(outline.color, style: StrokeStyle(lineWidth: 1.5, dash: [4, 2.5])) }
                .background { PlaceMark(place: .month) }
                .frame(width: place.width, height: place.height)
                .offset(x: place.minX, y: place.minY)
                .allowsHitTesting(false)
        }
    }

    private func anchor(in size: CGSize, _ bottomInset: CGFloat) -> UnitPoint {
        guard isOpen, let cell = MonthPage.shape(store, month, in: size, bottomInset).cell(of: store.date(at: reel.topDay)) else { return .center }
        return UnitPoint(x: cell.midX / size.width, y: cell.midY / size.height)
    }
}

struct MonthPage: View, Equatable {
    @ObservedObject var store: CalendarStore
    let reel: Reel
    let index: Int
    let bottomInset: CGFloat
    let open: (DayBucket) -> Void

    @Environment(\.isInSight) private var isInSight
    @Environment(\.locale) private var locale
    @Environment(\.legibilityWeight) private var legibilityWeight

    nonisolated static func == (old: Self, new: Self) -> Bool { old.index == new.index && old.bottomInset == new.bottomInset }

    /// Clear of the knob and the keys, which on a phone on its side are beside it.
    static func shape(_ store: CalendarStore, _ index: Int, in size: CGSize, _ bottomInset: CGFloat) -> MonthShape {
        let isLow = size.height < DR.lowPage, top: CGFloat = 22
        return MonthShape(month: store.month(at: index),
                          frame: CGRect(x: DR.horizontalPadding, y: top, width: size.width - 2 * DR.horizontalPadding - (isLow ? Knob.outer : 0),
                                        height: size.height - top - (isLow ? bottomInset + 60 : Knob.outer + 6)))
    }

    var body: some View {
        let isThisMonth = store.monthIndex(for: store.today) == index
        TimelineView(.periodic(from: store.today, by: isThisMonth ? 60 : 86_400)) { _ in
            let now = store.now()
            GeometryReader { proxy in
                let shape = Self.shape(store, index, in: proxy.size, bottomInset)
                Canvas { context, _ in
                    for (column, day) in (shape.month.weeks.first ?? []).enumerated() {
                        let cell = shape.cell(row: 0, column: column)
                        context.draw(Text(day.date.formatted(.dateTime.weekday(.abbreviated)).lowercased()).font(DR.type(.caption)).foregroundStyle(DR.inkSecondary),
                                     at: CGPoint(x: cell.midX, y: cell.minY - 12), anchor: .center)
                    }
                    context.draw(shape, today: store.today, now: now, titleSize: 10)
                }
                .dynamicTypeSize(...DynamicTypeSize.xLarge)    // as large as a day has room for
                .accessibilityHidden(true)
                .overlay { DialledDay(store: store, reel: reel, index: index, shape: shape) }
                .overlay {
                    EventFinder(tapped: { point, _ in if let day = shape.day(at: point) { open(day) } }) { point, _ in
                        shape.find(point)
                    } sketch: { _, _ in nil } move: { event, finger, _, _ in
                        shape.move(event, to: finger)
                    }
                    .accessibilityHidden(true)
                }
                .overlay { if isInSight { spoken(shape) } }
            }
        }
        .id("\(locale.identifier) \(String(describing: legibilityWeight))")
    }

    /// Each day in its place, for those who can't see what is drawn there.
    private func spoken(_ shape: MonthShape) -> some View {
        Color.clear.accessibilityChildren {
            ZStack(alignment: .topLeading) {
                ForEach(shape.month.weeks.joined().filter { shape.month.interval.start <= $0.date && $0.date < shape.month.interval.end }) { day in
                    let cell = shape.cell(of: day.date) ?? .zero
                    let (long, others) = (day.events.filter { Month.isBand($0) || $0.ink != nil }, day.events.filter { !Month.isBand($0) && $0.ink == nil })
                    Color.clear.frame(width: cell.width, height: cell.height).offset(x: cell.minX, y: cell.minY)
                        .accessibilityElement()
                        .accessibilityAddTraits(.isButton)
                        .accessibilityLabel(day.date.formatted(date: .complete, time: .omitted))
                        .accessibilityValue(([day.date == store.today ? String(localized: "Today") : nil, day.events.isEmpty ? store.knowledge.spoken : nil] + long.map(\.title)
                                             + [others.isEmpty ? nil : String(localized: "\(others.count) events")]).compactMap { $0 }.joined(separator: ", "))
                        .accessibilityHint("Opens the day")
                        .accessibilityAction { open(day) }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .allowsHitTesting(false)
    }
}

/// A ring round the day the knob is at, which goes along as that turns.
private struct DialledDay: View {
    let store: CalendarStore
    let reel: Reel
    let index: Int
    let shape: MonthShape
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let day = reel.dialDay, date = store.date(at: day)
        if store.monthIndex(for: date) == index, let cell = shape.cell(of: date) {
            RoundedRectangle(cornerRadius: 6).strokeBorder(date == store.today ? DR.accent : DR.ink, lineWidth: 1.5)
                .frame(width: cell.width + 3, height: cell.height + 3)
                .position(x: cell.midX, y: cell.midY)
                .animation(reduceMotion ? nil : .snappy(duration: 0.18), value: day)
                .allowsHitTesting(false)
        }
    }
}
