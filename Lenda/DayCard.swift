import SwiftUI

/// A day that has come out of its place in the month. It is laid out once, at its full size, and then
/// uncovered, while its small dial grows into the large one.
struct DayCard: View {
    @ObservedObject var store: CalendarStore
    let reel: Reel
    let month: Int
    /// Of the month's page, and how much of that is under the home indicator.
    let size: CGSize
    let bottomInset: CGFloat
    let isOpen: Bool
    let close: () -> Void
    /// It is back in its place.
    let gone: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// 0 in its place, 1 open.
    @State private var growth: CGFloat = 0
    @State private var pull = PullDown()
    @GestureState private var isPulled = false
    @State private var showingSummary = false
    /// What the day takes, and where on it the date and the dial are.
    @State private var height: CGFloat = 300
    @State private var date = CGRect.zero
    @State private var dial = CGRect.zero
    @AccessibilityFocusState private var isRead: Bool

    private static let margin: CGFloat = 8, handle: CGFloat = 16

    var body: some View {
        if let day = store.day(at: reel.topDay) {
            let isLow = size.height < DR.lowPage
            let shape = MonthPage.shape(store, month, in: size, bottomInset)
            let cell = shape.cell(of: day.date) ?? CGRect(x: size.width / 2, y: size.height / 3, width: 50, height: 90)
            let room = size.height - 4 - (isLow ? bottomInset + 8 : Knob.outer + 10)
            let tall = min(room, height + Self.handle)
            // As near to its place as there is room for.
            let place = CGRect(x: Self.margin, y: min(max(4, cell.midY - tall / 2), 4 + room - tall),
                               width: size.width - 2 * Self.margin - (isLow ? Knob.outer : 0), height: tall)
            ZStack(alignment: .topLeading) {
                Color.clear.contentShape(Rectangle())
                    .onTapGesture(perform: close)
                    .gesture(DragGesture(minimumDistance: 20).onEnded { if $0.translation.height > 40 { close() } })
                    .accessibilityHidden(true)
                content(day, room: room - Self.handle)
                    .modifier(Growing(growth: growth, pull: pull, cell: cell, place: place, ground: day.date == store.today ? DR.today : DR.surface,
                                      date: day.date, dateInk: day.date == store.today ? DR.accentInk : day.date < store.today ? DR.inkSecondary : DR.ink,
                                      dateFrame: date.offsetBy(dx: 0, dy: Self.handle), bands: marks(day, shape, cell)))
            }
            .background { Veil(growth: growth, pull: pull).ignoresSafeArea() }
            .allowsHitTesting(isOpen)    // on its way back, the month is there again
            .accessibilityHidden(!isOpen)
            .accessibilityAction(.escape, close)
            .onAppear {
                withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : .spring(duration: 0.42, bounce: 0.1)) { growth = 1 }
                isRead = true
            }
            .onChange(of: isOpen) {
                guard !isOpen else { return }
                withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : .spring(duration: 0.36, bounce: 0.06), completionCriteria: .logicallyComplete) { growth = 0 } completion: { gone() }
            }
            .sheet(isPresented: $showingSummary) { DaySummarySheet() }
        }
    }

    /// Each event's band on the small dial, and on the large one.
    private func marks(_ day: DayBucket, _ shape: MonthShape, _ cell: CGRect) -> [Growing.Band] {
        guard dial.height > 0 else { return [] }
        let now = store.now()
        let strip = DayStrip(day: day, calendar: store.calendar, now: day.date == store.today ? now : nil, outline: store.outline)
        let track = DayDial.track(1)
        let bands = DayDial.bands(of: day, on: strip, in: CGRect(x: dial.minX + track.lowerBound, y: dial.minY + Self.handle, width: track.upperBound - track.lowerBound, height: dial.height))
        let all = shape.marks(of: day, in: cell)
        return bands.compactMap { event, band in
            all.first { $0.event.id == event.id }.map { Growing.Band(event: event, isOver: event.isOver(at: now), from: $0.band.offsetBy(dx: -cell.minX, dy: -cell.minY), to: band) }
        }
    }

    private func content(_ day: DayBucket, room: CGFloat) -> some View {
        let isToday = day.date == store.today
        return VStack(spacing: 0) {
            Button(action: close) {
                Capsule().fill(DR.unlit).frame(width: 36, height: 4)
                    .frame(maxWidth: .infinity).frame(height: Self.handle).contentShape(Rectangle().inset(by: -8))
            }
            .buttonStyle(.plain)
            // It isn't in the scroll view, whose finger pulls the rest.
            .highPriorityGesture(DragGesture(minimumDistance: 10, coordinateSpace: .global)
                .updating($isPulled) { _, isPulled, _ in isPulled = true }
                .onChanged { pull.drag(to: $0.translation.height) }
                .onEnded { pull.letGo(speed: $0.velocity.height, height: height) })
            .onChange(of: isPulled) { if !$1 { Task { pull.letGo(speed: -.infinity, height: height) } } }    // taken over by the system, it ends without a word
            .accessibilityLabel("Close")
            .zIndex(1)
            ScrollView {
                FeaturedDay(day: day, today: store.today, clock: store.now, calendar: store.calendar, prominence: 1, lead: 1, room: room,
                            knowledge: store.knowledge, freeUntil: isToday ? store.freeUntil : nil,
                            outline: store.outline.flatMap { $0.start < day.interval.end && $0.end > day.interval.start ? $0 : nil },
                            place: .month, press: isToday ? { showingSummary = true } : nil)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
                    .onPreferenceChange(DayParts.self) { parts in
                        MainActor.assumeIsolated {
                            date = parts[.date] ?? .zero
                            dial = parts[.dial] ?? .zero
                        }
                    }
                    .coordinateSpace(.named(DayParts.space))
                    .pulls(pull, close: close)
            }
            .scrollIndicators(.hidden)
        }
        .accessibilityFocused($isRead)
    }
}

/// The month behind it, paler the further the day is out.
private struct Veil: View, Animatable {
    var growth: CGFloat
    let pull: PullDown
    var animatableData: CGFloat { get { growth } set { growth = newValue } }

    var body: some View { DR.surface.opacity(0.62 * growth * (1 - min(1, pull.distance / 500))) }
}

/// Where the date and the dial are on a day drawn large.
struct DayParts: PreferenceKey {
    enum Part { case date, dial }
    static let space = "day"
    static let defaultValue: [Part: CGRect] = [:]
    static func reduce(value: inout [Part: CGRect], nextValue: () -> [Part: CGRect]) { value.merge(nextValue()) { $1 } }
}

extension View {
    func isPart(_ part: DayParts.Part) -> some View {
        background { GeometryReader { Color.clear.preference(key: DayParts.self, value: [part: $0.frame(in: .named(DayParts.space))]) } }
    }
}

private struct Growing: ViewModifier, Animatable {
    struct Band {
        let event: DayEvent
        let isOver: Bool
        /// Within the cell, and within the day.
        let from, to: CGRect
    }

    var growth: CGFloat
    let pull: PullDown
    let cell, place: CGRect
    let ground: Color
    let date: Date
    let dateInk: Color
    let dateFrame: CGRect
    let bands: [Band]

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var animatableData: CGFloat { get { growth } set { growth = newValue } }

    /// How far a part of the way has come that starts and ends somewhere along it.
    private func part(_ from: CGFloat, _ to: CGFloat) -> CGFloat { min(1, max(0, (growth - from) / (to - from))) }

    func body(content: Content) -> some View {
        let way = reduceMotion ? 1 : growth, pulled = pull.distance
        let frame = cell.towards(place, way), isThere = way > 0.995
        content
            .frame(width: place.width, height: place.height, alignment: .top)
            .opacity(reduceMotion ? growth : part(0.35, 0.85))
            // The date and the events are still on their way.
            .mask { if isThere || reduceMotion { Rectangle() } else { Arriving(gaps: [dateFrame.insetBy(dx: -4, dy: -8)] + bands.map(\.to)) } }
            .scaleEffect(0.9 + 0.1 * way, anchor: .topLeading)
            .frame(width: frame.width, height: frame.height, alignment: .topLeading)
            .background { ground.opacity(reduceMotion ? growth : 1) }
            .overlay(alignment: .topLeading) { if !isThere { flight(way, in: frame.size) } }
            .clipShape(RoundedRectangle(cornerRadius: 5 + 13 * way))
            .shadow(color: .black.opacity(0.28 * growth), radius: 14, y: 5)
            // Smaller the further it is pulled, and back to nothing of that on its way home.
            .scaleEffect(1 - 0.12 * min(1, pulled / 320) * way, anchor: .top)
            .offset(x: frame.minX, y: frame.minY + pulled * way)
    }

    private func flight(_ way: CGFloat, in size: CGSize) -> some View {
        Canvas { context, _ in
            for band in bands { context.fill(band.from.towards(band.to, way), as: band.event, isOver: band.isOver) }
            guard dateFrame.height > 0 else { return }
            // The large figures are four fifths of their size high, and start a little way in.
            let large = dateFrame.height / 0.8
            let from = CGRect(x: 5, y: 11, width: 0, height: 0), to = CGRect(x: dateFrame.minX - large * 0.03, y: dateFrame.midY, width: 0, height: 0)
            context.draw(DR.numeral(date, MonthShape.numeral + (large - MonthShape.numeral) * way).foregroundStyle(dateInk), at: from.towards(to, way).origin, anchor: .leading)
        }
        .frame(width: size.width, height: size.height)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// All but what is yet to come.
private struct Arriving: View {
    let gaps: [CGRect]
    var body: some View {
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.black))
            context.blendMode = .clear
            for gap in gaps { context.fill(Path(gap), with: .color(.black)) }
        }
    }
}

private extension CGRect {
    func towards(_ other: CGRect, _ way: CGFloat) -> CGRect {
        func between(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * way }
        return CGRect(x: between(minX, other.minX), y: between(minY, other.minY), width: max(0, between(width, other.width)), height: max(0, between(height, other.height)))
    }
}
